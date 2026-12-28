import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';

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
  }) : assert(filePath != null || bytes != null),
       assert(cacheWidth != null || cacheHeight != null);

  @override
  State<AppBoundedImage> createState() => _AppBoundedImageState();
}

class _AppBoundedImageState extends State<AppBoundedImage> {
  late ImageProvider _provider;
  final Set<ImageProvider> _pendingEvictions = <ImageProvider>{};
  bool _evictionScheduled = false;
  bool _hasRenderedCurrentSource = false;

  ImageProvider _createProvider() {
    final path = widget.filePath;
    final ImageProvider base = path != null
        ? FileImage(File(path))
        : MemoryImage(widget.bytes!);
    return ResizeImage(
      base,
      width: widget.cacheWidth,
      height: widget.cacheHeight,
      policy: widget.cacheWidth != null && widget.cacheHeight != null
          ? ResizeImagePolicy.fit
          : ResizeImagePolicy.exact,
    );
  }

  void _evictPendingNow() {
    if (_pendingEvictions.isEmpty) return;
    final toEvict = _pendingEvictions.toList(growable: false);
    _pendingEvictions.clear();
    for (final stale in toEvict) {
      unawaited(stale.evict());
    }
  }

  void _scheduleEvictPending() {
    if (_evictionScheduled || _pendingEvictions.isEmpty) return;
    _evictionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _evictionScheduled = false;
      _evictPendingNow();
    });
  }

  @override
  void initState() {
    super.initState();
    _provider = _createProvider();
  }

  @override
  void didUpdateWidget(covariant AppBoundedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.evictOnDispose) {
      _pendingEvictions.clear();
    }
    final sourceChanged =
        oldWidget.filePath != widget.filePath ||
        !identical(oldWidget.bytes, widget.bytes);
    if (sourceChanged ||
        oldWidget.cacheWidth != widget.cacheWidth ||
        oldWidget.cacheHeight != widget.cacheHeight) {
      if (sourceChanged) {
        _hasRenderedCurrentSource = false;
      }
      final stale = _provider;
      _provider = _createProvider();
      if (widget.evictOnDispose) {
        _pendingEvictions.remove(_provider);
        if (_provider != stale) {
          _pendingEvictions.add(stale);
        }
      }
    }
  }

  @override
  void dispose() {
    if (widget.evictOnDispose) {
      _evictPendingNow();
      unawaited(_provider.evict());
    } else {
      _pendingEvictions.clear();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      image: _provider,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: widget.filterQuality,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        final hasNewFrame = wasSynchronouslyLoaded || frame != null;
        if (hasNewFrame) {
          _hasRenderedCurrentSource = true;
          if (widget.evictOnDispose && _pendingEvictions.isNotEmpty) {
            _scheduleEvictPending();
          }
        }
        final externalBuilder = widget.frameBuilder;
        if (externalBuilder != null) {
          // 同源图片首帧落地后，gaplessPlayback 已在 child (RawImage) 内无缝保留旧纹理，
          // 仅因 cacheWidth/cacheHeight 换档或依赖变化导致 frame 瞬时为 null 时不再回退占位，消除闪烁。
          final holdGaplessFrame = !hasNewFrame && _hasRenderedCurrentSource;
          return externalBuilder(
            context,
            child,
            holdGaplessFrame ? 0 : frame,
            wasSynchronouslyLoaded || holdGaplessFrame,
          );
        }
        return child;
      },
      errorBuilder: widget.errorBuilder,
    );
  }
}
