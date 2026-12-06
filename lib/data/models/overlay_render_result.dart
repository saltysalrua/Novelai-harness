import 'dart:typed_data';

/// 角色位置覆盖层离屏渲染结果（纯数据契约，供 Data 渲染服务与 Core 视觉工具共享）。
class OverlayRenderResult {
  final Uint8List bytes;
  final int width;
  final int height;
  final bool overlayApplied;

  const OverlayRenderResult({
    required this.bytes,
    required this.width,
    required this.height,
    required this.overlayApplied,
  });
}

/// 批注覆盖层离屏渲染结果（纯数据契约，供 Data 渲染服务与 Core 批注工具共享）。
class AnnotationOverlayRenderResult {
  final Uint8List bytes;
  final int width;
  final int height;
  final bool overlayApplied;

  const AnnotationOverlayRenderResult({
    required this.bytes,
    required this.width,
    required this.height,
    required this.overlayApplied,
  });
}
