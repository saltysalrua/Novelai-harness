import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 发送给多模态模型的图片压缩上限：最长边 (像素)
const int kVisionImageMaxSide = 1024;

/// 视觉图片 JPEG 压缩质量（兼顾二次元线条细节与极小请求体）
const int kVisionImageJpegQuality = 85;

/// 压缩产物：字节 + 实际 MIME (编码失败或原图更小时保持原字节与原 MIME)
class VisionImagePayload {
  final Uint8List bytes;
  final String mimeType;

  const VisionImagePayload({required this.bytes, required this.mimeType});
}

/// 嗅探图片字节的真实 MIME 类型 (PNG / JPEG / WebP / GIF，其余按 PNG 处理)
String sniffImageMimeType(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return 'image/jpeg';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'image/gif';
  }
  return 'image/png';
}

/// 压缩发给多模态模型的图片附件：最长边超过 [maxSide] 时等比缩小，
/// 透明底统一合成纯白底并重编码为 JPEG（默认质量 [kVisionImageJpegQuality]）。
///
/// 相比无损 PNG，1024px 插画转 JPEG 85 可将单图体积与 Base64 传输量降低约 8~12 倍，
/// 显著缓解多图请求在反代/网关侧触发 HTTP 524 超时的问题；若原图未超分辨率且已比
/// 编码产物更小，则直接透传原字节避免负优化。解码失败时安全回退原字节。
Future<VisionImagePayload> compressVisionImage(
  Uint8List bytes, {
  int maxSide = kVisionImageMaxSide,
  int jpegQuality = kVisionImageJpegQuality,
}) async {
  if (bytes.isEmpty) {
    return VisionImagePayload(
      bytes: bytes,
      mimeType: sniffImageMimeType(bytes),
    );
  }
  try {
    return await Isolate.run(
      () => _compressVisionImageSync(
        bytes,
        maxSide: maxSide,
        jpegQuality: jpegQuality,
      ),
    );
  } catch (_) {
    return _compressVisionImageSync(
      bytes,
      maxSide: maxSide,
      jpegQuality: jpegQuality,
    );
  }
}

VisionImagePayload _compressVisionImageSync(
  Uint8List bytes, {
  required int maxSide,
  required int jpegQuality,
}) {
  final originalMime = sniffImageMimeType(bytes);
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      return VisionImagePayload(bytes: bytes, mimeType: originalMime);
    }

    final longSide = math.max(decoded.width, decoded.height);
    final needsResize = longSide > maxSide && maxSide > 0;
    final img.Image resized;
    if (needsResize) {
      final scale = maxSide / longSide;
      final outW = math.max(1, (decoded.width * scale).round());
      final outH = math.max(1, (decoded.height * scale).round());
      resized = img.copyResize(
        decoded,
        width: outW,
        height: outH,
        interpolation: img.Interpolation.linear,
      );
    } else {
      resized = decoded;
    }

    // 透明底涂白：视觉模型多数忽略 alpha 或将透明渲染为黑块，统一合成白底后再编码 JPEG
    final img.Image flattened;
    if (resized.hasAlpha) {
      final canvas = img.Image(
        width: resized.width,
        height: resized.height,
        numChannels: 3,
      );
      canvas.clear(img.ColorRgb8(255, 255, 255));
      flattened = img.compositeImage(canvas, resized);
    } else {
      flattened = resized;
    }

    final encoded = Uint8List.fromList(
      img.encodeJpg(flattened, quality: jpegQuality.clamp(40, 95)),
    );
    if (encoded.isEmpty) {
      return VisionImagePayload(bytes: bytes, mimeType: originalMime);
    }
    // 未缩放且原图本身就是受支持格式且更小时，保留原图避免二次压缩膨胀
    if (!needsResize &&
        (originalMime == 'image/jpeg' || originalMime == 'image/png') &&
        encoded.length >= bytes.length) {
      return VisionImagePayload(bytes: bytes, mimeType: originalMime);
    }
    return VisionImagePayload(bytes: encoded, mimeType: 'image/jpeg');
  } catch (_) {
    return VisionImagePayload(bytes: bytes, mimeType: originalMime);
  }
}
