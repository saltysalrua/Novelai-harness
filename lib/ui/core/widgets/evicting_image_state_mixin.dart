import 'dart:async';

import 'package:flutter/widgets.dart';

/// 共享图像缓存驱逐与无缝换档生命周期混入（[AppBoundedImage] 与 [LocalFileImage] 共用）。
///
/// 统一封装：
/// - 旧 [ImageProvider] 在新帧落地（`frame != null`）后再经 post-frame callback 驱逐，
///   避免过早驱逐导致画面闪烁或无效驱逐；
/// - `dispose` 时同步驱逐挂起队列与当前 provider（当 [evictOnDispose] 为 true）；
/// - 同源图片首帧落地后，仅因解码尺寸换档或依赖变化导致 `frame == null` 时，
///   在启用 [holdGaplessPlayback] 时保留旧纹理，避免回退占位闪烁。
mixin EvictingImageStateMixin<T extends StatefulWidget> on State<T> {
  late ImageProvider _provider;
  final Set<ImageProvider> _pendingEvictions = <ImageProvider>{};
  bool _evictionScheduled = false;
  bool _hasRenderedCurrentSource = false;

  ImageProvider get imageProvider => _provider;

  bool get evictOnDispose;

  bool get holdGaplessPlayback;

  ImageProvider createImageProvider();

  bool hasImageSourceChanged(covariant T oldWidget);

  bool hasImageDecodeSizeChanged(covariant T oldWidget);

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
    _provider = createImageProvider();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!evictOnDispose) {
      _pendingEvictions.clear();
    }
    final sourceChanged = hasImageSourceChanged(oldWidget);
    final sizeChanged = hasImageDecodeSizeChanged(oldWidget);
    if (sourceChanged || sizeChanged) {
      if (sourceChanged) {
        _hasRenderedCurrentSource = false;
      }
      final stale = _provider;
      _provider = createImageProvider();
      if (evictOnDispose) {
        _pendingEvictions.remove(_provider);
        if (_provider != stale) {
          _pendingEvictions.add(stale);
        }
      }
    }
  }

  @override
  void dispose() {
    if (evictOnDispose) {
      _evictPendingNow();
      unawaited(_provider.evict());
    } else {
      _pendingEvictions.clear();
    }
    super.dispose();
  }

  ImageFrameBuilder buildEvictingFrameBuilder(
    ImageFrameBuilder? externalBuilder,
  ) {
    return (context, child, frame, wasSynchronouslyLoaded) {
      final hasNewFrame = wasSynchronouslyLoaded || frame != null;
      if (hasNewFrame) {
        _hasRenderedCurrentSource = true;
        if (evictOnDispose && _pendingEvictions.isNotEmpty) {
          _scheduleEvictPending();
        }
      }
      if (externalBuilder != null) {
        final holdGaplessFrame =
            holdGaplessPlayback && !hasNewFrame && _hasRenderedCurrentSource;
        return externalBuilder(
          context,
          child,
          holdGaplessFrame ? 0 : frame,
          wasSynchronouslyLoaded || holdGaplessFrame,
        );
      }
      return child;
    };
  }
}
