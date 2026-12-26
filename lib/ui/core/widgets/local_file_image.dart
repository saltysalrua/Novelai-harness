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
class LocalFileImage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Image(
      image: localFileImageProvider(
        path,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
      ),
      fit: fit,
      alignment: alignment,
      width: width,
      height: height,
      filterQuality: filterQuality,
      gaplessPlayback: gaplessPlayback,
      frameBuilder: frameBuilder,
      errorBuilder: errorBuilder,
    );
  }
}
