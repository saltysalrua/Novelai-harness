import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:novelai_harness/data/services/png_isolate_codec.dart';

/// 在导出 isolate 中解码底图或水印。调色板、交错、16 位 PNG 以及
/// JPEG/WebP 等走通用解码器，统一为 8 位非预乘 RGBA。
ExportPixels decodeExportPixels(Uint8List bytes) {
  final png = PngIsolateCodec.tryDecode(bytes);
  if (png != null) return png;
  final decoded = img.decodeImage(bytes, frame: 0);
  if (decoded == null) throw const FormatException('Cannot decode image');
  final image = (decoded.exif.imageIfd.orientation ?? 1) > 1
      ? img.bakeOrientation(decoded)
      : decoded;
  final rgba = image.convert(
    format: img.Format.uint8,
    numChannels: 4,
    noAnimation: true,
  );
  return (width: rgba.width, height: rgba.height, rgba: rgba.toUint8List());
}
