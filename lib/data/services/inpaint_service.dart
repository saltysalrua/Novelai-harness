import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_geometry.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_latent_blur.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_mask_rasterizer.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_request_preparer.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_result_compositor.dart';
import 'package:novelai_harness/data/services/skia_image_codec.dart';

/// Inpaint 与 Focus Inpaint 图像处理服务引擎
///
/// 包含：
/// 1. 焦点特写外延几何计算 (对齐 1MP 潜空间与 64 步长网格)
/// 2. 画笔描边 / 矩形选区 → 源图尺寸二值蒙版栅格化
/// 3. 请求裁剪与等比超采样重编码
/// 4. 生成补丁按蒙版无损回贴合成流水线 (外延上下文环保留原图像素)
abstract final class InpaintService {
  /// 官方对齐尺寸步长 (64 像素对齐)
  static const int dimensionStep = kInpaintDimensionStep;

  /// 焦点重绘默认潜空间像素预算 (1048576 像素 = 1024x1024，100% 享受 Opus 免费)
  static const int focusedTargetAreaPixels = kInpaintFocusedTargetAreaPixels;

  /// 请求区域最大像素上限 (3145728 像素)
  static const int maxRequestAreaPixels = kInpaintMaxRequestAreaPixels;

  /// 潜空间网格尺寸 (8px 对应一个 latent 单元，请求尺寸为 64 倍数必然整除)
  static const int latentGridSize = kInpaintLatentGridSize;

  /// 回贴合成蒙版的潜空间膨胀迭代数 (官方 4 格，覆盖服务端量化后的重绘区)
  static const int latentDilationIterations = kInpaintLatentDilationIterations;

  /// 合成蒙版羽化模糊半径与迭代 (官方 stack blur 20px × 2)
  static const int compositeBlurRadius = kInpaintCompositeBlurRadius;
  static const int compositeBlurIterations = kInpaintCompositeBlurIterations;

  static InpaintBounds _rectToBounds(Rect rect) =>
      (left: rect.left, top: rect.top, width: rect.width, height: rect.height);

  static Rect _boundsToRect(InpaintBounds b) =>
      Rect.fromLTWH(b.left, b.top, b.width, b.height);

  // ---------------------------------------------------------------------------
  // 几何计算
  // ---------------------------------------------------------------------------

  /// 计算指定选区的焦点重绘几何信息 (Focus Bounds -> Context Crop -> Request Size)
  static InpaintGeometry resolveGeometry({
    required int sourceWidth,
    required int sourceHeight,
    required Rect selectionRect,
    double contextPadding = 64.0,
  }) {
    final data = resolveFocusedGeometry(
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      selectionLeft: selectionRect.left,
      selectionTop: selectionRect.top,
      selectionRight: selectionRect.right,
      selectionBottom: selectionRect.bottom,
      contextPadding: contextPadding,
    );
    return InpaintGeometry(
      focusBounds: _boundsToRect(data.focusBounds),
      contextCrop: _boundsToRect(data.contextCrop),
      requestWidth: data.requestWidth,
      requestHeight: data.requestHeight,
      scale: data.scale,
      wasDynamicallyConstrained: data.wasDynamicallyConstrained,
    );
  }

  /// 常规整图重绘的请求尺寸：对齐源图实际分辨率到 64 步长网格，
  /// 并在最大像素上限内等比收敛 (避免用工作台生成参数的宽高去拉伸任意源图)
  static ({int width, int height}) resolveStandardRequestSize(
    int sourceWidth,
    int sourceHeight,
  ) => resolveStandardInpaintSize(sourceWidth, sourceHeight);

  // ---------------------------------------------------------------------------
  // 蒙版构建 (源图尺寸)
  // ---------------------------------------------------------------------------

  /// 按修复参数构建源图尺寸的二值蒙版 (白 = 待重绘区域，黑 = 保留区域)
  static RawRgbaImage buildSourceMask({
    required int sourceWidth,
    required int sourceHeight,
    List<InpaintBrushStroke> brushStrokes = const [],
    Rect? selectionRect,
  }) => buildInpaintSourceMask(
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    brushStrokes: brushStrokes,
    selectionBounds: selectionRect == null
        ? null
        : _rectToBounds(selectionRect),
  );

  static Future<RawRgbaImage> buildSourceMaskAsync({
    required int sourceWidth,
    required int sourceHeight,
    List<InpaintBrushStroke> brushStrokes = const [],
    Rect? selectionRect,
  }) => buildInpaintSourceMaskAsync(
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    brushStrokes: brushStrokes,
    selectionBounds: selectionRect == null
        ? null
        : _rectToBounds(selectionRect),
  );

  /// 栅格化描边并计算剩余白色蒙版的归一化包围盒。
  static Rect? computeStrokeMaskBounds(List<InpaintBrushStroke> strokes) {
    final bounds = computeInpaintStrokeMaskBounds(strokes);
    if (bounds == null) return null;
    if (bounds.width == 0 && bounds.height == 0) return Rect.zero;
    return _boundsToRect(bounds);
  }

  // ---------------------------------------------------------------------------
  // 潜空间蒙版协议
  // ---------------------------------------------------------------------------

  /// 把请求尺寸蒙版量化到潜空间网格后重建 (发给官方 API 的最终蒙版)
  static RawRgbaImage quantizeMaskToLatentGrid(
    RawRgbaImage requestMask, {
    int gridSize = latentGridSize,
  }) => quantizeInpaintMaskToLatentGrid(requestMask, gridSize: gridSize);

  // ---------------------------------------------------------------------------
  // 请求准备
  // ---------------------------------------------------------------------------

  /// 准备焦点特写请求所需的裁剪原图与遮罩数据 (PNG 字节流)
  static Future<({Uint8List sourceBytes, Uint8List maskBytes})>
  prepareFocusedRequestData({
    required Uint8List sourceImageBytes,
    required InpaintGeometry geometry,
    RawRgbaImage? sourceMask,
  }) => prepareFocusedInpaintRequestData(
    sourceImageBytes: sourceImageBytes,
    focusBounds: _rectToBounds(geometry.focusBounds),
    contextCrop: _rectToBounds(geometry.contextCrop),
    requestWidth: geometry.requestWidth,
    requestHeight: geometry.requestHeight,
    sourceMask: sourceMask,
  );

  /// 准备常规全图 Inpaint 请求数据
  static Future<({Uint8List sourceBytes, Uint8List maskBytes})>
  prepareStandardRequestData({
    required Uint8List sourceImageBytes,
    required int requestWidth,
    required int requestHeight,
    RawRgbaImage? sourceMask,
  }) => prepareStandardInpaintRequestData(
    sourceImageBytes: sourceImageBytes,
    requestWidth: requestWidth,
    requestHeight: requestHeight,
    sourceMask: sourceMask,
  );

  // ---------------------------------------------------------------------------
  // 结果回贴合成
  // ---------------------------------------------------------------------------

  static Future<RawRgbaImage?> decodeMaskOrNull(Uint8List bytes) =>
      InpaintResultCompositor.decodeMaskOrNull(bytes);

  static Future<Uint8List> compositeFocusedResult({
    required Uint8List originalSourceBytes,
    required Uint8List generatedPatchBytes,
    required InpaintGeometry geometry,
    RawRgbaImage? sourceMask,
  }) => InpaintResultCompositor.compositeFocusedResult(
    originalSourceBytes: originalSourceBytes,
    generatedPatchBytes: generatedPatchBytes,
    contextCrop: _rectToBounds(geometry.contextCrop),
    requestWidth: geometry.requestWidth,
    requestHeight: geometry.requestHeight,
    sourceMask: sourceMask,
  );

  static Future<Uint8List> compositeStandardResult({
    required Uint8List originalSourceBytes,
    required Uint8List generatedImageBytes,
    required Uint8List maskBytes,
  }) => InpaintResultCompositor.compositeStandardResult(
    originalSourceBytes: originalSourceBytes,
    generatedImageBytes: generatedImageBytes,
    maskBytes: maskBytes,
  );
}
