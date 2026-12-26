import 'dart:io';

import 'package:flutter/widgets.dart';

/// Shared UI image helper for creating a local file [ImageProvider] (with
/// optional decode-time resizing) without requiring feature widgets to import
/// `dart:io`.
ImageProvider localFileImageProvider(
  String path, {
  int? cacheWidth,
  int? cacheHeight,
  ResizeImagePolicy policy = ResizeImagePolicy.exact,
}) {
  final base = FileImage(File(path));
  if (cacheWidth == null && cacheHeight == null) return base;
  if (policy == ResizeImagePolicy.exact) {
    return ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, base);
  }
  return ResizeImage(
    base,
    width: cacheWidth,
    height: cacheHeight,
    policy: policy,
  );
}

/// Shared local file [Image] widget wrapper isolating `dart:io` in `ui/core/`.
///
/// 当启用 [gaplessPlayback] 且提供 [frameBuilder] 时，组件会记住当前 [path]
/// 是否已完成首帧渲染；后续仅因 [cacheWidth]/[cacheHeight] 换档或父级
/// `TickerMode` 切换触发流重新解析时，避免 `frame == null` 把仍保留旧纹理的
/// `child` 替换回骨架屏或缩略图占位，彻底消除重排与切页闪烁。
class LocalFileImage extends StatefulWidget {
  final String path;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final int? cacheHeight;
  final FilterQuality filterQuality;
  final bool gaplessPlayback;
  final ImageFrameBuilder? frameBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;

  const LocalFileImage({
    super.key,
    required this.path,
    this.fit,
    this.alignment = Alignment.center,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.filterQuality = FilterQuality.medium,
    this.gaplessPlayback = false,
    this.frameBuilder,
    this.errorBuilder,
  });

  @override
  State<LocalFileImage> createState() => _LocalFileImageState();
}

class _LocalFileImageState extends State<LocalFileImage> {
  late ImageProvider _provider;
  bool _hasRenderedCurrentPath = false;

  ImageProvider _createProvider() => localFileImageProvider(
    widget.path,
    cacheWidth: widget.cacheWidth,
    cacheHeight: widget.cacheHeight,
  );

  @override
  void initState() {
    super.initState();
    _provider = _createProvider();
  }

  @override
  void didUpdateWidget(covariant LocalFileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _hasRenderedCurrentPath = false;
      _provider = _createProvider();
    } else if (oldWidget.cacheWidth != widget.cacheWidth ||
        oldWidget.cacheHeight != widget.cacheHeight) {
      _provider = _createProvider();
    }
  }

  @override
  Widget build(BuildContext context) {
    final externalFrameBuilder = widget.frameBuilder;
    return Image(
      image: _provider,
      fit: widget.fit,
      alignment: widget.alignment,
      width: widget.width,
      height: widget.height,
      filterQuality: widget.filterQuality,
      gaplessPlayback: widget.gaplessPlayback,
      frameBuilder: externalFrameBuilder == null
          ? null
          : (context, child, frame, wasSynchronouslyLoaded) {
              final hasNewFrame = wasSynchronouslyLoaded || frame != null;
              if (hasNewFrame) {
                _hasRenderedCurrentPath = true;
              }
              final holdGaplessFrame =
                  widget.gaplessPlayback &&
                  !hasNewFrame &&
                  _hasRenderedCurrentPath;
              return externalFrameBuilder(
                context,
                child,
                holdGaplessFrame ? 0 : frame,
                wasSynchronouslyLoaded || holdGaplessFrame,
              );
            },
      errorBuilder: widget.errorBuilder,
    );
  }
}
