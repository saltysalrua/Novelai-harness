import 'dart:math' as math;

/// 官方对齐尺寸步长 (64 像素对齐)
const int kInpaintDimensionStep = 64;

/// 焦点重绘默认潜空间像素预算 (1048576 像素 = 1024x1024，100% 享受 Opus 免费)
const int kInpaintFocusedTargetAreaPixels = 1048576;

/// 请求区域最大像素上限 (3145728 像素)
const int kInpaintMaxRequestAreaPixels = 3145728;

/// 纯 Dart 矩形边界（避免在非 UI 辅助库中引入 `dart:ui`）
typedef InpaintBounds = ({
  double left,
  double top,
  double width,
  double height,
});

/// 焦点重绘几何计算结果（纯 Dart 数据结构）
class InpaintGeometryData {
  final InpaintBounds focusBounds;
  final InpaintBounds contextCrop;
  final int requestWidth;
  final int requestHeight;
  final double scale;
  final bool wasDynamicallyConstrained;

  const InpaintGeometryData({
    required this.focusBounds,
    required this.contextCrop,
    required this.requestWidth,
    required this.requestHeight,
    required this.scale,
    this.wasDynamicallyConstrained = false,
  });
}

const InpaintBounds kZeroInpaintBounds = (
  left: 0.0,
  top: 0.0,
  width: 0.0,
  height: 0.0,
);

/// 计算指定选区的焦点重绘几何信息 (Focus Bounds -> Context Crop -> Request Size)
InpaintGeometryData resolveFocusedGeometry({
  required int sourceWidth,
  required int sourceHeight,
  required double selectionLeft,
  required double selectionTop,
  required double selectionRight,
  required double selectionBottom,
  double contextPadding = 64.0,
}) {
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    return const InpaintGeometryData(
      focusBounds: kZeroInpaintBounds,
      contextCrop: kZeroInpaintBounds,
      requestWidth: 1024,
      requestHeight: 1024,
      scale: 1.0,
    );
  }

  // 1. 限制并量化选区边界
  final left = selectionLeft.clamp(0.0, sourceWidth.toDouble());
  final top = selectionTop.clamp(0.0, sourceHeight.toDouble());
  final right = selectionRight.clamp(left, sourceWidth.toDouble());
  final bottom = selectionBottom.clamp(top, sourceHeight.toDouble());

  final focusW = math.max(1.0, right - left);
  final focusH = math.max(1.0, bottom - top);
  final focusBounds = (
    left: left.floorToDouble(),
    top: top.floorToDouble(),
    width: focusW.ceilToDouble(),
    height: focusH.ceilToDouble(),
  );

  // 2. 计算包含外延上下文 (Context Padding) 的扩展裁剪框
  final padding = contextPadding.clamp(16.0, 192.0);
  final cx = focusBounds.left + focusBounds.width / 2.0;
  final cy = focusBounds.top + focusBounds.height / 2.0;

  final cropW = (focusBounds.width + padding * 2.0).clamp(
    1.0,
    sourceWidth.toDouble(),
  );
  final cropH = (focusBounds.height + padding * 2.0).clamp(
    1.0,
    sourceHeight.toDouble(),
  );

  final cropX = (cx - cropW / 2.0).floorToDouble().clamp(
    0.0,
    sourceWidth - cropW,
  );
  final cropY = (cy - cropH / 2.0).floorToDouble().clamp(
    0.0,
    sourceHeight - cropH,
  );
  final contextCrop = (left: cropX, top: cropY, width: cropW, height: cropH);

  // 3. 计算发送给 API 的请求尺寸 (等比放大至 1MP 潜空间，对齐 64 网格)
  final cropArea = contextCrop.width * contextCrop.height;
  final scale = cropArea <= kInpaintFocusedTargetAreaPixels
      ? math.sqrt(kInpaintFocusedTargetAreaPixels / cropArea)
      : 1.0;

  var reqW = floorToInpaintGrid((contextCrop.width * scale).round());
  var reqH = floorToInpaintGrid((contextCrop.height * scale).round());

  // 面积超限收敛
  final areaLimit = cropArea <= kInpaintFocusedTargetAreaPixels
      ? kInpaintFocusedTargetAreaPixels
      : kInpaintMaxRequestAreaPixels;

  if (reqW * reqH > areaLimit) {
    if (reqW >= reqH) {
      reqW = _largestGridDimensionForArea(areaLimit, reqH);
    } else {
      reqH = _largestGridDimensionForArea(areaLimit, reqW);
    }
  }

  return InpaintGeometryData(
    focusBounds: focusBounds,
    contextCrop: contextCrop,
    requestWidth: math.max(kInpaintDimensionStep, reqW),
    requestHeight: math.max(kInpaintDimensionStep, reqH),
    scale: scale,
    wasDynamicallyConstrained: reqW * reqH > areaLimit,
  );
}

/// 常规整图重绘的请求尺寸：对齐源图实际分辨率到 64 步长网格，
/// 并在最大像素上限内等比收敛 (避免用工作台生成参数的宽高去拉伸任意源图)
({int width, int height}) resolveStandardInpaintSize(
  int sourceWidth,
  int sourceHeight,
) {
  if (sourceWidth <= 0 || sourceHeight <= 0) {
    return (width: 1024, height: 1024);
  }

  var w = roundToInpaintGrid(sourceWidth);
  var h = roundToInpaintGrid(sourceHeight);

  if (w * h > kInpaintMaxRequestAreaPixels) {
    final shrink = math.sqrt(kInpaintMaxRequestAreaPixels / (w * h));
    w = floorToInpaintGrid((w * shrink).round());
    h = floorToInpaintGrid((h * shrink).round());
  }

  return (
    width: math.max(kInpaintDimensionStep, w),
    height: math.max(kInpaintDimensionStep, h),
  );
}

/// 把 contextCrop 钳制到解码图实际尺寸并取整 (解码图可能小于几何假设)
({int x, int y, int width, int height}) cropRectForBounds(
  int decodedWidth,
  int decodedHeight,
  InpaintBounds cropRect,
) {
  final x = cropRect.left.round().clamp(0, decodedWidth - 1);
  final y = cropRect.top.round().clamp(0, decodedHeight - 1);
  final w = cropRect.width.round().clamp(1, decodedWidth - x);
  final h = cropRect.height.round().clamp(1, decodedHeight - y);
  return (x: x, y: y, width: w, height: h);
}

int floorToInpaintGrid(int value) {
  return math.max(
    kInpaintDimensionStep,
    (value ~/ kInpaintDimensionStep) * kInpaintDimensionStep,
  );
}

int roundToInpaintGrid(int value) {
  return math.max(
    kInpaintDimensionStep,
    ((value + kInpaintDimensionStep ~/ 2) ~/ kInpaintDimensionStep) *
        kInpaintDimensionStep,
  );
}

int _largestGridDimensionForArea(int areaLimit, int otherDimension) {
  if (otherDimension <= 0) return kInpaintDimensionStep;
  final gridUnits = areaLimit ~/ otherDimension ~/ kInpaintDimensionStep;
  return math.max(kInpaintDimensionStep, gridUnits * kInpaintDimensionStep);
}
