import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';

/// 从动图或视频中采样得到的单帧图像与时间信息。
class ExtractedMediaFrame {
  final int index;
  final double timestampSec;
  final String label;
  final Uint8List bytes;
  final String mimeType;

  const ExtractedMediaFrame({
    required this.index,
    required this.timestampSec,
    required this.label,
    required this.bytes,
    this.mimeType = 'image/jpeg',
  });
}

/// 纯 Dart 动图（GIF / 动态 WebP）分帧与拼图解析结果。
class AnimatedImageExtractionResult {
  final int width;
  final int height;
  final int totalFrames;
  final double durationSec;
  final double fps;
  final bool isAnimated;
  final List<ExtractedMediaFrame> frames;
  final VisionImagePayload? storyboard;

  const AnimatedImageExtractionResult({
    required this.width,
    required this.height,
    required this.totalFrames,
    required this.durationSec,
    required this.fps,
    required this.isAnimated,
    this.frames = const [],
    this.storyboard,
  });
}

/// 将秒数格式化为紧凑可读时间戳（`00:01.2` / `01:23.4`）。
String formatStoryboardTimestamp(double seconds) {
  final safe = seconds.isFinite && seconds > 0 ? seconds : 0.0;
  final totalTenths = (safe * 10).round();
  final tenths = totalTenths % 10;
  final totalSeconds = totalTenths ~/ 10;
  final secs = totalSeconds % 60;
  final mins = totalSeconds ~/ 60;
  final mm = mins.toString().padLeft(2, '0');
  final ss = secs.toString().padLeft(2, '0');
  return '$mm:$ss.$tenths';
}

/// 在后台 Isolate 解析 GIF / 动态 WebP 的全部帧，按需抽帧并合成带帧号与时间戳的分帧拼图。
///
/// 若为单帧静态图，返回 `isAnimated == false`；若解码失败则返回 `null`。
Future<AnimatedImageExtractionResult?> extractAnimatedImageStoryboard(
  Uint8List bytes, {
  int maxFrames = 6,
  double? startSec,
  double? endSec,
  List<double>? timestamps,
  List<int>? frameIndices,
  int maxStoryboardSide = 1280,
  int maxFrameSide = kVisionImageMaxSide,
  int jpegQuality = kVisionImageJpegQuality,
}) async {
  if (bytes.isEmpty) return null;
  final safeMaxFrames = maxFrames.clamp(1, 16);
  try {
    return await Isolate.run(
      () => _extractAnimatedImageSync(
        bytes,
        maxFrames: safeMaxFrames,
        startSec: startSec,
        endSec: endSec,
        timestamps: timestamps,
        frameIndices: frameIndices,
        maxStoryboardSide: maxStoryboardSide,
        maxFrameSide: maxFrameSide,
        jpegQuality: jpegQuality,
      ),
    );
  } catch (_) {
    return _extractAnimatedImageSync(
      bytes,
      maxFrames: safeMaxFrames,
      startSec: startSec,
      endSec: endSec,
      timestamps: timestamps,
      frameIndices: frameIndices,
      maxStoryboardSide: maxStoryboardSide,
      maxFrameSide: maxFrameSide,
      jpegQuality: jpegQuality,
    );
  }
}

/// 将多张图像帧合成为紧凑、带标签的分帧拼图（Storyboard Contact Sheet，JPEG 编码）。
Future<VisionImagePayload?> composeStoryboardGrid(
  List<({Uint8List bytes, String label})> frames, {
  int maxSide = 1280,
  int jpegQuality = kVisionImageJpegQuality,
}) async {
  if (frames.isEmpty) return null;
  try {
    return await Isolate.run(
      () => _composeStoryboardGridSync(
        frames,
        maxSide: maxSide,
        jpegQuality: jpegQuality,
      ),
    );
  } catch (_) {
    return _composeStoryboardGridSync(
      frames,
      maxSide: maxSide,
      jpegQuality: jpegQuality,
    );
  }
}

AnimatedImageExtractionResult? _extractAnimatedImageSync(
  Uint8List bytes, {
  required int maxFrames,
  double? startSec,
  double? endSec,
  List<double>? timestamps,
  List<int>? frameIndices,
  required int maxStoryboardSide,
  required int maxFrameSide,
  required int jpegQuality,
}) {
  final mime = sniffImageMimeType(bytes);
  img.Image? decoded;
  if (mime == 'image/gif') {
    decoded = img.decodeGif(bytes);
  } else if (mime == 'image/webp') {
    decoded = img.decodeWebP(bytes);
  } else {
    decoded = img.decodeImage(bytes);
  }
  if (decoded == null) return null;

  final totalFrames = decoded.numFrames;
  if (totalFrames <= 1) {
    return AnimatedImageExtractionResult(
      width: decoded.width,
      height: decoded.height,
      totalFrames: totalFrames,
      durationSec: 0,
      fps: 0,
      isAnimated: false,
    );
  }

  // 计算每帧起始时间（ms -> sec）
  final frameStartsSec = <double>[];
  var accMs = 0;
  for (var i = 0; i < totalFrames; i++) {
    frameStartsSec.add(accMs / 1000.0);
    final rawDuration = decoded.frames[i].frameDuration;
    accMs += rawDuration > 0 ? rawDuration : 100;
  }
  final durationSec = accMs / 1000.0;
  final fps = durationSec > 0 ? totalFrames / durationSec : 0.0;

  final selectedIndices = _selectFrameIndices(
    totalFrames: totalFrames,
    frameStartsSec: frameStartsSec,
    maxFrames: maxFrames,
    startSec: startSec,
    endSec: endSec,
    timestamps: timestamps,
    frameIndices: frameIndices,
  );

  final extracted = <ExtractedMediaFrame>[];
  final decodedFramesForGrid = <({img.Image image, String label})>[];
  for (final idx in selectedIndices) {
    final frameImg = _flattenFrameToRgb(decoded.frames[idx]);
    final ts = frameStartsSec[idx];
    final label = '#${idx + 1} ${formatStoryboardTimestamp(ts)}';
    final frameJpg = _encodeBoundedJpeg(
      frameImg,
      maxSide: maxFrameSide,
      jpegQuality: jpegQuality,
    );
    extracted.add(
      ExtractedMediaFrame(
        index: idx,
        timestampSec: ts,
        label: label,
        bytes: frameJpg,
      ),
    );
    decodedFramesForGrid.add((image: frameImg, label: label));
  }

  final storyboard = _composeDecodedFramesToStoryboard(
    decodedFramesForGrid,
    maxSide: maxStoryboardSide,
    jpegQuality: jpegQuality,
  );

  return AnimatedImageExtractionResult(
    width: decoded.width,
    height: decoded.height,
    totalFrames: totalFrames,
    durationSec: durationSec,
    fps: fps,
    isAnimated: true,
    frames: extracted,
    storyboard: storyboard,
  );
}

List<int> _selectFrameIndices({
  required int totalFrames,
  required List<double> frameStartsSec,
  required int maxFrames,
  double? startSec,
  double? endSec,
  List<double>? timestamps,
  List<int>? frameIndices,
}) {
  if (frameIndices != null && frameIndices.isNotEmpty) {
    final seen = <int>{};
    final result = <int>[];
    for (final raw in frameIndices) {
      final clamped = raw.clamp(0, totalFrames - 1);
      if (seen.add(clamped)) {
        result.add(clamped);
        if (result.length >= maxFrames) break;
      }
    }
    if (result.isNotEmpty) return result;
  }

  if (timestamps != null && timestamps.isNotEmpty) {
    final seen = <int>{};
    final result = <int>[];
    for (final ts in timestamps) {
      final bestIdx = _nearestFrameIndexForTime(frameStartsSec, ts);
      if (seen.add(bestIdx)) {
        result.add(bestIdx);
        if (result.length >= maxFrames) break;
      }
    }
    if (result.isNotEmpty) return result;
  }

  var rangeStart = 0;
  var rangeEnd = totalFrames - 1;
  if (startSec != null && startSec > 0) {
    rangeStart = _nearestFrameIndexForTime(frameStartsSec, startSec);
  }
  if (endSec != null && endSec > 0) {
    rangeEnd = _nearestFrameIndexForTime(frameStartsSec, endSec);
  }
  if (rangeEnd < rangeStart) {
    rangeEnd = rangeStart;
  }

  final spanCount = rangeEnd - rangeStart + 1;
  if (spanCount <= maxFrames) {
    return [for (var i = rangeStart; i <= rangeEnd; i++) i];
  }
  if (maxFrames <= 1) {
    return [rangeStart];
  }

  final result = <int>[];
  final seen = <int>{};
  for (var i = 0; i < maxFrames; i++) {
    final ratio = i / (maxFrames - 1);
    final idx = (rangeStart + ratio * (rangeEnd - rangeStart)).round().clamp(
      rangeStart,
      rangeEnd,
    );
    if (seen.add(idx)) {
      result.add(idx);
    }
  }
  return result;
}

int _nearestFrameIndexForTime(List<double> starts, double targetSec) {
  var bestIdx = 0;
  var bestDiff = (starts[0] - targetSec).abs();
  for (var i = 1; i < starts.length; i++) {
    final diff = (starts[i] - targetSec).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      bestIdx = i;
    }
  }
  return bestIdx;
}

VisionImagePayload? _composeStoryboardGridSync(
  List<({Uint8List bytes, String label})> frames, {
  required int maxSide,
  required int jpegQuality,
}) {
  final decoded = <({img.Image image, String label})>[];
  for (final item in frames) {
    final image = img.decodeImage(item.bytes);
    if (image == null) continue;
    decoded.add((image: _flattenFrameToRgb(image), label: item.label));
  }
  if (decoded.isEmpty) return null;
  return _composeDecodedFramesToStoryboard(
    decoded,
    maxSide: maxSide,
    jpegQuality: jpegQuality,
  );
}

VisionImagePayload _composeDecodedFramesToStoryboard(
  List<({img.Image image, String label})> frames, {
  required int maxSide,
  required int jpegQuality,
}) {
  final count = frames.length;
  final cols = switch (count) {
    1 => 1,
    2 => 2,
    3 => 3,
    4 => 2,
    <= 6 => 3,
    <= 9 => 3,
    _ => 4,
  };
  final rows = (count / cols).ceil();

  final first = frames.first.image;
  final srcAspect = first.width / math.max(1, first.height);
  const gap = 8;
  const padding = 8;

  // 按总边长上限反推单格宽高，保持清晰度且不超出 maxSide
  final maxGridW = maxSide - padding * 2 - gap * (cols - 1);
  final maxGridH = maxSide - padding * 2 - gap * (rows - 1);
  var cellW = (maxGridW / cols).floor();
  var cellH = (cellW / srcAspect).round();
  if (cellH * rows > maxGridH) {
    cellH = (maxGridH / rows).floor();
    cellW = (cellH * srcAspect).round();
  }
  // 单格不放大超过原图分辨率太多，且保留足够高度绘制标签
  cellW = cellW.clamp(120, math.max(120, first.width));
  cellH = cellH.clamp(90, math.max(90, first.height));

  final canvasW = padding * 2 + cols * cellW + (cols - 1) * gap;
  final canvasH = padding * 2 + rows * cellH + (rows - 1) * gap;
  final canvas = img.Image(width: canvasW, height: canvasH, numChannels: 3);
  canvas.clear(img.ColorRgb8(24, 24, 28));

  for (var i = 0; i < count; i++) {
    final col = i % cols;
    final row = i ~/ cols;
    final dstX = padding + col * (cellW + gap);
    final dstY = padding + row * (cellH + gap);

    final src = frames[i].image;
    final fit = _fitContain(src.width, src.height, cellW, cellH);
    final resized = (src.width == fit.w && src.height == fit.h)
        ? src
        : img.copyResize(
            src,
            width: fit.w,
            height: fit.h,
            interpolation: img.Interpolation.linear,
          );

    // 单格底色
    img.fillRect(
      canvas,
      x1: dstX,
      y1: dstY,
      x2: dstX + cellW - 1,
      y2: dstY + cellH - 1,
      color: img.ColorRgb8(14, 14, 17),
    );
    img.compositeImage(
      canvas,
      resized,
      dstX: dstX + (cellW - fit.w) ~/ 2,
      dstY: dstY + (cellH - fit.h) ~/ 2,
    );

    final label = _asciiOnlyLabel(frames[i].label);
    if (label.isNotEmpty) {
      final pillW = math.min(cellW - 8, label.length * 8 + 12);
      const pillH = 20;
      img.fillRect(
        canvas,
        x1: dstX + 4,
        y1: dstY + 4,
        x2: dstX + 4 + pillW,
        y2: dstY + 4 + pillH,
        color: img.ColorRgba8(12, 12, 16, 200),
      );
      img.drawString(
        canvas,
        label,
        font: img.arial14,
        x: dstX + 10,
        y: dstY + 7,
        color: img.ColorRgb8(245, 245, 248),
      );
    }
  }

  final encoded = Uint8List.fromList(
    img.encodeJpg(canvas, quality: jpegQuality.clamp(50, 95)),
  );
  return VisionImagePayload(bytes: encoded, mimeType: 'image/jpeg');
}

img.Image _flattenFrameToRgb(img.Image frame) {
  if (!frame.hasAlpha && frame.numChannels == 3) return frame;
  final canvas = img.Image(
    width: frame.width,
    height: frame.height,
    numChannels: 3,
  );
  canvas.clear(img.ColorRgb8(255, 255, 255));
  return img.compositeImage(canvas, frame);
}

Uint8List _encodeBoundedJpeg(
  img.Image source, {
  required int maxSide,
  required int jpegQuality,
}) {
  final longSide = math.max(source.width, source.height);
  final img.Image target;
  if (maxSide > 0 && longSide > maxSide) {
    final scale = maxSide / longSide;
    target = img.copyResize(
      source,
      width: math.max(1, (source.width * scale).round()),
      height: math.max(1, (source.height * scale).round()),
      interpolation: img.Interpolation.linear,
    );
  } else {
    target = source;
  }
  return Uint8List.fromList(
    img.encodeJpg(target, quality: jpegQuality.clamp(50, 95)),
  );
}

({int w, int h}) _fitContain(int srcW, int srcH, int boxW, int boxH) {
  if (srcW <= 0 || srcH <= 0) return (w: boxW, h: boxH);
  final scale = math.min(boxW / srcW, boxH / srcH);
  return (
    w: (srcW * scale).round().clamp(1, boxW),
    h: (srcH * scale).round().clamp(1, boxH),
  );
}

String _asciiOnlyLabel(String raw) {
  final buf = StringBuffer();
  for (final code in raw.codeUnits) {
    if (code >= 32 && code <= 126) {
      buf.writeCharCode(code);
    }
  }
  return buf.toString().trim();
}
