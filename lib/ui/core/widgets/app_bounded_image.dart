import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/widgets/evicting_image_state_mixin.dart';

/// 带滞回死区的离散 2 的幂缩放 LOD 计算：
/// - 升档阈值：scale >= currentLod * 1.25（避免 1.0 -> 1.01 首帧即跳档）
/// - 降档阈值：scale <= currentLod * 0.55（在档位边界提供滞回死区，同时确保双击复位 1.0 可回落至 1.0）
double computeHysteresisImageLod(
  double scale, {
  required double currentLod,
  double minLod = 1.0,
  double maxLod = 8.0,
}) {
  var lod = currentLod.clamp(minLod, maxLod);
  if (!scale.isFinite || scale <= 0) return lod;
  while (lod < maxLod && scale >= lod * 1.25) {
    lod = math.min(maxLod, lod * 2.0);
  }
  while (lod > minLod && scale <= lod * 0.55) {
    lod = math.max(minLod, lod / 2.0);
  }
  return lod;
}

/// 受平台分辨率上限约束的共享图像解码组件（灯箱与局部修复共用）：
/// - 使用 [ResizeImage] (`ResizeImagePolicy.fit`) 按目标像素盒等比解码；
/// - 切换 LOD 或图片来源时保留旧纹理直至新帧落地（`frame != null`）后再经
///   [ImageProvider.evict] 解析真实 `_SizeAwareCacheKey` 驱逐旧缓存，避免过早驱逐与无效驱逐；
/// - 当 [evictOnDispose] 为 true（默认，适用于单实例大图弹窗/局部修复/流式预览）时，
///   切换 LOD 或销毁组件会驱逐旧纹理，防止大图退出后滞留全局 `ImageCache`；
///   列表/画板卡片可设为 false 以复用全局 `ImageCache` LRU。
class AppBoundedImage extends StatefulWidget {
  final String? filePath;
  final Uint8List? bytes;
  final int? cacheWidth;
  final int? cacheHeight;
  final BoxFit fit;
  final FilterQuality filterQuality;
  final bool evictOnDispose;
  final ImageFrameBuilder? frameBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;

  const AppBoundedImage({
    super.key,
    this.filePath,
    this.bytes,
    this.cacheWidth,
    this.cacheHeight,
    this.fit = BoxFit.contain,
    this.filterQuality = FilterQuality.low,
    this.evictOnDispose = true,
    this.frameBuilder,
    this.errorBuilder,
  }) : assert(filePath != null || bytes != null);

  @override
  State<AppBoundedImage> createState() => _AppBoundedImageState();
}

class _AppBoundedImageState extends State<AppBoundedImage>
    with EvictingImageStateMixin<AppBoundedImage> {
  @override
  bool get evictOnDispose => widget.evictOnDispose;

  @override
  bool get holdGaplessPlayback => true;

  @override
  ImageProvider createImageProvider() {
    final path = widget.filePath;
    final ImageProvider base = path != null
        ? FileImage(File(path))
        : MemoryImage(widget.bytes!);
    if (widget.cacheWidth == null && widget.cacheHeight == null) {
      return base;
    }
    return ResizeImage(
      base,
      width: widget.cacheWidth,
      height: widget.cacheHeight,
      policy: widget.cacheWidth != null && widget.cacheHeight != null
          ? ResizeImagePolicy.fit
          : ResizeImagePolicy.exact,
    );
  }

  @override
  bool hasImageSourceChanged(covariant AppBoundedImage oldWidget) =>
      oldWidget.filePath != widget.filePath ||
      !identical(oldWidget.bytes, widget.bytes);

  @override
  bool hasImageDecodeSizeChanged(covariant AppBoundedImage oldWidget) =>
      oldWidget.cacheWidth != widget.cacheWidth ||
      oldWidget.cacheHeight != widget.cacheHeight;

  @override
  Widget build(BuildContext context) {
    return Image(
      image: imageProvider,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: widget.filterQuality,
      frameBuilder: buildEvictingFrameBuilder(widget.frameBuilder),
      errorBuilder: widget.errorBuilder,
    );
  }
}
