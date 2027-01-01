import 'dart:math' as math;
import 'dart:typed_data';

import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_geometry.dart';

/// 黑底不透明蒙版缓冲 (RGB=0, A=255)
Uint8List newBlackMaskBuffer(int width, int height) {
  final buf = Uint8List(width * height * 4);
  for (var i = 3; i < buf.length; i += 4) {
    buf[i] = 255;
  }
  return buf;
}

/// 全白不透明蒙版缓冲 (RGB=255, A=255)
Uint8List newWhiteMaskBuffer(int width, int height) {
  final buf = newBlackMaskBuffer(width, height);
  for (var i = 0; i < buf.length; i += 4) {
    buf[i] = 255;
    buf[i + 1] = 255;
    buf[i + 2] = 255;
  }
  return buf;
}

/// 在蒙版缓冲上涂白矩形 (x/y/w/h，边界由调用方钳制)
void fillRectWhite(Uint8List buf, int bufWidth, int x, int y, int w, int h) {
  for (var row = y; row < y + h; row++) {
    final start = (row * bufWidth + x) * 4;
    final end = start + w * 4;
    for (var i = start; i < end; i += 4) {
      buf[i] = 255;
      buf[i + 1] = 255;
      buf[i + 2] = 255;
    }
  }
}

/// 按修复参数构建源图尺寸的二值蒙版 (白 = 待重绘区域，黑 = 保留区域)
///
/// 画笔描边非空时栅格化描边；否则按归一化矩形选区绘制；
/// 两者皆无时返回全白蒙版 (整图重绘)。
RawRgbaImage buildInpaintSourceMask({
  required int sourceWidth,
  required int sourceHeight,
  List<InpaintBrushStroke> brushStrokes = const [],
  InpaintBounds? selectionBounds,
}) {
  final buf = newBlackMaskBuffer(sourceWidth, sourceHeight);

  // 仅当存在非橡皮描边 (正向蒙版) 时才走描边栅格化；全部描边都被
  // 橡皮抵消时回退到矩形选区，避免拿着全黑蒙版自欺欺人地请求一次
  // 什么都不重绘的生成
  if (brushStrokes.any((s) => !s.isEraser && s.points.isNotEmpty)) {
    _paintStrokes(buf, sourceWidth, sourceHeight, brushStrokes);
    return RawRgbaImage(rgba: buf, width: sourceWidth, height: sourceHeight);
  }

  if (selectionBounds == null) {
    // 整图重绘 (常规模式默认行为)
    fillRectWhite(buf, sourceWidth, 0, 0, sourceWidth, sourceHeight);
    return RawRgbaImage(rgba: buf, width: sourceWidth, height: sourceHeight);
  }

  final l = (selectionBounds.left * sourceWidth).round().clamp(
    0,
    sourceWidth - 1,
  );
  final t = (selectionBounds.top * sourceHeight).round().clamp(
    0,
    sourceHeight - 1,
  );
  final w = (selectionBounds.width * sourceWidth).round().clamp(
    1,
    sourceWidth - l,
  );
  final h = (selectionBounds.height * sourceHeight).round().clamp(
    1,
    sourceHeight - t,
  );
  fillRectWhite(buf, sourceWidth, l, t, w, h);
  return RawRgbaImage(rgba: buf, width: sourceWidth, height: sourceHeight);
}

Future<RawRgbaImage> buildInpaintSourceMaskAsync({
  required int sourceWidth,
  required int sourceHeight,
  List<InpaintBrushStroke> brushStrokes = const [],
  InpaintBounds? selectionBounds,
}) => runIsolated(_buildSourceMaskTask, (
  width: sourceWidth,
  height: sourceHeight,
  strokes: brushStrokes,
  bounds: selectionBounds,
));

RawRgbaImage _buildSourceMaskTask(
  ({
    int width,
    int height,
    List<InpaintBrushStroke> strokes,
    InpaintBounds? bounds,
  })
  task,
) => buildInpaintSourceMask(
  sourceWidth: task.width,
  sourceHeight: task.height,
  brushStrokes: task.strokes,
  selectionBounds: task.bounds,
);

/// 栅格化描边并计算剩余白色蒙版的归一化包围盒。
///
/// 返回值：无正向描边返回 null；有正向描边但全被橡皮擦掉返回 [kZeroInpaintBounds]。
InpaintBounds? computeInpaintStrokeMaskBounds(
  List<InpaintBrushStroke> strokes,
) {
  if (!strokes.any((s) => !s.isEraser && s.points.isNotEmpty)) {
    return null;
  }
  const size = 256;
  final buf = newBlackMaskBuffer(size, size);
  _paintStrokes(buf, size, size, strokes);

  var minX = size;
  var minY = size;
  var maxX = -1;
  var maxY = -1;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (buf[(y * size + x) * 4] > 127) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return kZeroInpaintBounds;
  return (
    left: minX / size,
    top: minY / size,
    width: (maxX - minX + 1) / size,
    height: (maxY - minY + 1) / size,
  );
}

/// 将画笔描边按提交顺序栅格化进蒙版：正向描边盖章白色 (待重绘)，
/// 反向橡皮描边盖章黑色 (抵消先前笔迹，后画优先)。
void _paintStrokes(
  Uint8List buf,
  int width,
  int height,
  List<InpaintBrushStroke> strokes,
) {
  final shortSide = math.min(width, height).toDouble();
  for (final stroke in strokes) {
    if (stroke.points.isEmpty) continue;
    final white = !stroke.isEraser;
    final r = (stroke.radius * shortSide).round().clamp(1, 512);
    final first = stroke.points.first;
    var prevX = first.dx * width;
    var prevY = first.dy * height;
    _stampCircle(
      buf,
      width,
      height,
      cx: prevX.round(),
      cy: prevY.round(),
      radius: r,
      white: white,
    );
    final stepSpacing = math.max(1.0, r * 0.35);
    for (final p in stroke.points.skip(1)) {
      final nextX = p.dx * width;
      final nextY = p.dy * height;
      final dx = nextX - prevX;
      final dy = nextY - prevY;
      final dist = math.sqrt(dx * dx + dy * dy);
      final steps = math.max(1, (dist / stepSpacing).ceil());
      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        _stampCircle(
          buf,
          width,
          height,
          cx: (prevX + dx * t).round(),
          cy: (prevY + dy * t).round(),
          radius: r,
          white: white,
        );
      }
      prevX = nextX;
      prevY = nextY;
    }
  }
}

void _stampCircle(
  Uint8List buf,
  int width,
  int height, {
  required int cx,
  required int cy,
  required int radius,
  required bool white,
}) {
  final rSq = radius * radius;
  final x0 = (cx - radius).clamp(0, width - 1);
  final x1 = (cx + radius).clamp(0, width - 1);
  final y0 = (cy - radius).clamp(0, height - 1);
  final y1 = (cy + radius).clamp(0, height - 1);
  final v = white ? 255 : 0;
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      final dx = x - cx;
      final dy = y - cy;
      if (dx * dx + dy * dy <= rSq) {
        final i = (y * width + x) * 4;
        buf[i] = v;
        buf[i + 1] = v;
        buf[i + 2] = v;
        // alpha 恒为 255，不参与蒙版语义
      }
    }
  }
}
