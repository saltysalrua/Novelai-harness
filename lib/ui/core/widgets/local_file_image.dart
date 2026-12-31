import 'dart:io';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/widgets.dart';
import 'package:novelai_harness/ui/core/widgets/evicting_image_state_mixin.dart';

/// Lightweight file version stamp (modification time + byte length) for
/// cache invalidation without requiring feature widgets to import `dart:io`.
typedef LocalFileVersion = ({int modifiedMicros, int length});

/// Returns the current [LocalFileVersion] for [path], or `null` if [path]
/// does not exist, is not a regular file, or is empty.
Future<LocalFileVersion?> readLocalFileVersion(String path) async {
  final stat = await File(path).stat();
  if (stat.type != FileSystemEntityType.file || stat.size <= 0) return null;
  return (
    modifiedMicros: stat.modified.microsecondsSinceEpoch,
    length: stat.size,
  );
}

/// Reads up to [maxBytes] from the beginning of a local file without requiring
/// feature widgets to import `dart:io`. Returns `null` if the file does not
/// exist or cannot be read.
Future<Uint8List?> readLocalFileHeaderBytes(
  String path, {
  int maxBytes = 4096,
}) async {
  final file = File(path);
  if (!await file.exists()) return null;
  final chunks = <int>[];
  await for (final chunk in file.openRead(0, maxBytes)) {
    chunks.addAll(chunk);
    if (chunks.length >= maxBytes) break;
  }
  if (chunks.isEmpty) return null;
  return Uint8List.fromList(chunks);
}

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
  final bool evictOnDispose;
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
    this.evictOnDispose = false,
    this.frameBuilder,
    this.errorBuilder,
  });

  @override
  State<LocalFileImage> createState() => _LocalFileImageState();
}

class _LocalFileImageState extends State<LocalFileImage>
    with EvictingImageStateMixin<LocalFileImage> {
  @override
  bool get evictOnDispose => widget.evictOnDispose;

  @override
  bool get holdGaplessPlayback => widget.gaplessPlayback;

  @override
  ImageProvider createImageProvider() => localFileImageProvider(
    widget.path,
    cacheWidth: widget.cacheWidth,
    cacheHeight: widget.cacheHeight,
    policy: widget.cacheWidth != null && widget.cacheHeight != null
        ? ResizeImagePolicy.fit
        : ResizeImagePolicy.exact,
  );

  @override
  bool hasImageSourceChanged(covariant LocalFileImage oldWidget) =>
      oldWidget.path != widget.path;

  @override
  bool hasImageDecodeSizeChanged(covariant LocalFileImage oldWidget) =>
      oldWidget.cacheWidth != widget.cacheWidth ||
      oldWidget.cacheHeight != widget.cacheHeight;

  @override
  Widget build(BuildContext context) {
    return Image(
      image: imageProvider,
      fit: widget.fit,
      alignment: widget.alignment,
      width: widget.width,
      height: widget.height,
      filterQuality: widget.filterQuality,
      gaplessPlayback: widget.gaplessPlayback,
      frameBuilder: buildEvictingFrameBuilder(widget.frameBuilder),
      errorBuilder: widget.errorBuilder,
    );
  }
}
