import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:novelai_harness/core/utils/image_binary_helpers.dart';

/// 裸 RGBA 像素图：编解码与像素运算之间的统一数据容器。
///
/// - 像素下标恒为 `(y * width + x) * 4`，无任何隐式 alpha 或通道序语义；
/// - 所有通道为 8bit 非预乘 RGBA (与 `ui.PixelFormat.rgba8888` 一致)；
/// - 只承载数据，不含解码器状态，可安全传入 compute isolate。
class RawRgbaImage {
  final Uint8List rgba;
  final int width;
  final int height;

  const RawRgbaImage({
    required this.rgba,
    required this.width,
    required this.height,
  });

  /// 像素 (x, y) 的首字节下标
  int offsetOf(int x, int y) => (y * width + x) * 4;

  bool get isValid =>
      width > 0 && height > 0 && rgba.length == width * height * 4;
}

/// 用 Flutter 引擎（Impeller `dart:ui`）解码图片字节 → 裸 RGBA（内部走 IO 线程，不卡 UI）。
///
/// 仅限根 isolate 调用：`ui.Image` 不能跨 isolate 传递，需要进 compute 的
/// 像素运算请传 [RawRgbaImage.rgba] 字节。解码失败返回 null。
Future<RawRgbaImage?> decodeToRawRgba(Uint8List bytes) async {
  if (bytes.isEmpty) return null;
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (data == null || data.lengthInBytes == 0) return null;
      return RawRgbaImage(
        rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        width: frame.image.width,
        height: frame.image.height,
      );
    } finally {
      frame.image.dispose();
    }
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}

ui.TargetImageSize _computeTargetImageSize(int width, int height, int maxSide) {
  final longest = width > height ? width : height;
  if (longest <= maxSide) {
    return ui.TargetImageSize(width: width, height: height);
  }
  final scale = maxSide / longest;
  return ui.TargetImageSize(
    width: (width * scale).round().clamp(1, maxSide),
    height: (height * scale).round().clamp(1, maxSide),
  );
}

/// 解码图片并在解码阶段将最长边降采样到不超过 [maxSide]，返回 [ui.Image]。
///
/// 在 Impeller 下通过 `ui.instantiateImageCodecWithSize` 直接按目标尺寸解码，
/// 避免先将 2K/4K 原图上传成超大 GPU 纹理再缩绘。调用方负责 `dispose()` 返回的图像。
/// 输入为空、[maxSide] 非法或解码失败返回 null。
Future<ui.Image?> decodeResizedImage(
  Uint8List bytes, {
  required int maxSide,
}) async {
  if (bytes.isEmpty || maxSide <= 0) return null;
  ui.Codec? codec;
  try {
    // instantiateImageCodecWithSize 内部通过 ImageDescriptor.encoded 接管并释放 buffer，
    // 不可重复调用 buffer.dispose()。
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) =>
          _computeTargetImageSize(width, height, maxSide),
    );
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}

/// 解码图片并一步缩放到最长边不超过 [maxSide] 的裸 RGBA。
///
/// 在 Impeller 下通过 `ui.instantiateImageCodecWithSize` 先在解码阶段降采样，
/// 避免把 4K 原图上传成 64MB GPU 纹理后再整帧回读到 CPU。
Future<RawRgbaImage?> decodeToRawRgbaResized(
  Uint8List bytes, {
  required int maxSide,
}) async {
  final image = await decodeResizedImage(bytes, maxSide: maxSide);
  if (image == null) return null;
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null || data.lengthInBytes == 0) return null;
    return RawRgbaImage(
      rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width: image.width,
      height: image.height,
    );
  } catch (_) {
    return null;
  } finally {
    image.dispose();
  }
}

/// 把裸 RGBA 编码为 PNG 字节 (无损编码)。
///
/// 仅限根 isolate 调用。内部输入恒为有效像素缓冲 (调用方保证长度匹配)，
/// 编码失败抛 [StateError]。
Future<Uint8List> encodeRawRgbaToPng(
  Uint8List rgba,
  int width,
  int height,
) async {
  final image = await _imageFromRgba(rgba, width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null || data.lengthInBytes == 0) {
      throw StateError('PNG 编码失败：toByteData 返回空数据。');
    }
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
  }
}

Future<ui.Image> _imageFromRgba(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0 || rgba.length != width * height * 4) {
    throw StateError('非法 RGBA 缓冲: ${rgba.length} bytes / ${width}x$height');
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// 预览图最大长边 (超过则等比压缩，控制词库画廊的磁盘与内存占用)
const int kPromptPreviewMaxDimension = 1024;

/// 用 Flutter 引擎（Impeller `dart:ui`）解码图片字节获取真实宽高（作为纯文件头探测失败时的回退）。
Future<({int width, int height})?> decodeImageDimensionsWithEngine(
  Uint8List bytes,
) async {
  if (bytes.isEmpty) return null;
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    image = frame.image;
    return (width: image.width, height: image.height);
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// 将图片字节等比压缩到最长边不超过 [maxDimension] 的 PNG。
///
/// 解码失败或尺寸本就不超限时原样返回原始字节。
Future<Uint8List> downscalePreviewBytes(
  Uint8List bytes, {
  int maxDimension = kPromptPreviewMaxDimension,
}) async {
  if (bytes.isEmpty || maxDimension <= 0) return bytes;

  final header = parseImageHeaderDimensions(bytes);
  if (header != null && math.max(header.width, header.height) <= maxDimension) {
    return bytes;
  }

  ui.Codec? codec;
  ui.Image? source;
  ui.Picture? picture;
  ui.Image? rendered;
  try {
    int? nativeLongSide;
    // instantiateImageCodecWithSize 内部接管并释放 ImmutableBuffer，不可重复 dispose。
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final longest = math.max(width, height);
        nativeLongSide = longest;
        return _computeTargetImageSize(width, height, maxDimension);
      },
    );
    if (nativeLongSide != null && nativeLongSide! <= maxDimension) {
      return bytes;
    }

    final frame = await codec.getNextFrame();
    source = frame.image;

    final decodedLongSide = math.max(source.width, source.height);
    if (decodedLongSide <= maxDimension) {
      final data = await source.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes == 0) return bytes;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }

    final scale = maxDimension / decodedLongSide;
    final outW = math.max(1, (source.width * scale).round());
    final outH = math.max(1, (source.height * scale).round());

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    );
    canvas.drawImageRect(
      source,
      ui.Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    picture = recorder.endRecording();
    rendered = await picture.toImage(outW, outH);
    final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
    if (data == null || data.lengthInBytes == 0) return bytes;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } catch (_) {
    return bytes;
  } finally {
    rendered?.dispose();
    picture?.dispose();
    source?.dispose();
    codec?.dispose();
  }
}
