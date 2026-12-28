/// 纯 Dart 图像二进制辅助模块（零 Flutter 依赖）。
///
/// 集中管理：
/// 1. PNG 魔数检测与受支持光栅图像 MIME 嗅探/格式校验；
/// 2. NovelAI 隐写残留 alpha=254/1 归整；
/// 3. PNG / GIF / JPEG / WebP 文件头零解码尺寸解析；
/// 4. 黑底居中 Letterbox 缩放与 PNG 编码；
/// 5. 内联 `data:` URL 解析与前缀剥离。
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 判断字节序列是否以标准 8 字节 PNG 魔数开头。
bool isPngBytes(Uint8List bytes) {
  if (bytes.length < 8) return false;
  return bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;
}

/// 清理 NovelAI `stealth_pngcomp` 隐写残留的 alpha=254/1 噪点。
///
/// 仅检测首像素快速短路；无需清理时原样返回入参引用（保持 `identical` 语义）。
img.Image normalizeNovelAiStealthAlpha(img.Image image) {
  if (image.numChannels < 4) return image;
  final first = image.getPixel(0, 0);
  if (first.a.toInt() != 254) return image;
  final copy = image.clone();
  for (final pixel in copy) {
    final a = pixel.a.toInt();
    if (a == 254) {
      pixel.a = 255;
    } else if (a == 1) {
      pixel.a = 0;
    }
  }
  return copy;
}

/// 根据文件头魔数探测受支持位图的 MIME 类型 (PNG / JPEG / WebP / GIF / 可选 BMP)。
///
/// 无法识别时返回 null。[strict] 为 true 时对 JPEG 要求 3 字节 `FF D8 FF`、
/// 对 GIF 要求 4 字节 `GIF8`、对 PNG 允许最短 4 字节前缀（可用 [minPngLength] 覆盖）。
/// [strictPngSignature] 为 true 时要求完整 8 字节 PNG 签名；
/// [strictGifVersion] 为 true 时要求完整 6 字节 `GIF87a` / `GIF89a`；
/// [allowGif] 为 false 时跳过 GIF 嗅探；[allowBmp] 为 true 时支持 2 字节 `BM`。
String? detectSupportedImageMimeType(
  Uint8List bytes, {
  bool strict = false,
  bool strictPngSignature = false,
  bool strictGifVersion = false,
  bool allowGif = true,
  bool allowBmp = false,
  int? minPngLength,
}) {
  if (strictPngSignature) {
    if (isPngBytes(bytes)) return 'image/png';
  } else {
    final pngMinLength = minPngLength ?? (strict ? 4 : 8);
    if (bytes.length >= pngMinLength &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
  }
  if (strict) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
  } else {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return 'image/jpeg';
    }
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
  if (allowGif) {
    if (strictGifVersion) {
      if (bytes.length >= 6 &&
          bytes[0] == 0x47 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x38 &&
          (bytes[4] == 0x37 || bytes[4] == 0x39) &&
          bytes[5] == 0x61) {
        return 'image/gif';
      }
    } else if (strict) {
      if (bytes.length >= 4 &&
          bytes[0] == 0x47 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x38) {
        return 'image/gif';
      }
    } else {
      if (bytes.length >= 6 &&
          bytes[0] == 0x47 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46) {
        return 'image/gif';
      }
    }
  }
  if (allowBmp && bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
    return 'image/bmp';
  }
  return null;
}

/// 根据常见光栅图像 MIME 类型映射文件扩展名（不含前导点）。
String imageExtensionFromMimeType(String mimeType, {String fallback = 'png'}) =>
    switch (mimeType.trim().toLowerCase()) {
      'image/jpeg' || 'image/jpg' => 'jpg',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      'image/png' => 'png',
      _ => fallback,
    };

/// 根据常见光栅图像扩展名映射 MIME 类型；未匹配时返回 null。
String? tryImageMimeFromExtension(String ext, {bool includeGif = true}) =>
    switch (ext.trim().toLowerCase()) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'gif' when includeGif => 'image/gif',
      _ => null,
    };

/// 根据常见光栅图像扩展名映射 MIME 类型；未匹配时回退 [fallback]。
String imageMimeFromExtension(
  String ext, {
  String fallback = 'image/png',
  bool includeGif = true,
}) => tryImageMimeFromExtension(ext, includeGif: includeGif) ?? fallback;

/// 嗅探位图真实 MIME 类型，无法识别时回退 [fallback]（默认 `'image/png'`）。
String sniffSupportedImageMimeType(
  Uint8List bytes, {
  String fallback = 'image/png',
  bool strict = false,
}) => detectSupportedImageMimeType(bytes, strict: strict) ?? fallback;

/// 校验字节是否为受支持的位图格式 (PNG / JPEG / WebP / GIF)。
bool looksLikeSupportedRasterImage(Uint8List bytes, {int minLength = 12}) {
  if (bytes.length < minLength) return false;
  return detectSupportedImageMimeType(bytes, strict: true) != null;
}

/// 同步解析图片文件头中的画布宽高 (PNG / GIF / WebP / JPEG)，不解码像素。
///
/// 解析失败或宽高非正数时返回 null。
({int width, int height})? parseImageHeaderDimensions(Uint8List bytes) {
  // 1. PNG: 8 字节签名 + IHDR 块，width/height 为大端 32 位
  if (bytes.length >= 24 && isPngBytes(bytes)) {
    final w =
        (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
    final h =
        (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    return (w > 0 && h > 0) ? (width: w, height: h) : null;
  }

  // 2. GIF: 'GIF' + 版本 3 字节 + 小端 16 位 width/height
  if (bytes.length >= 10 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    final w = bytes[6] | (bytes[7] << 8);
    final h = bytes[8] | (bytes[9] << 8);
    return (w > 0 && h > 0) ? (width: w, height: h) : null;
  }

  // 3. WebP: 'RIFF' + 长度 + 'WEBP' + VP8X / VP8L / VP8 数据块
  if (bytes.length >= 25 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50 &&
      bytes[12] == 0x56 &&
      bytes[13] == 0x50 &&
      bytes[14] == 0x38) {
    final kind = bytes[15];
    if (kind == 0x58 && bytes.length >= 30) {
      // VP8X: 24 位小端 width-1 / height-1
      final w = (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16)) + 1;
      final h = (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16)) + 1;
      return (w > 0 && h > 0) ? (width: w, height: h) : null;
    }
    if (kind == 0x4C && bytes[20] == 0x2F) {
      // VP8L: 签名 0x2F + 14 位 width-1 / 14 位 height-1
      final bits =
          bytes[21] | (bytes[22] << 8) | (bytes[23] << 16) | (bytes[24] << 24);
      final w = (bits & 0x3FFF) + 1;
      final h = ((bits >> 14) & 0x3FFF) + 1;
      return (w > 0 && h > 0) ? (width: w, height: h) : null;
    }
    if (kind == 0x20 &&
        bytes.length >= 30 &&
        bytes[23] == 0x9D &&
        bytes[24] == 0x01 &&
        bytes[25] == 0x2A) {
      // VP8 (有损关键帧): 同步码 9D 01 2A + 14 位宽高
      final w = (bytes[26] | (bytes[27] << 8)) & 0x3FFF;
      final h = (bytes[28] | (bytes[29] << 8)) & 0x3FFF;
      return (w > 0 && h > 0) ? (width: w, height: h) : null;
    }
  }

  // 4. JPEG: FF D8 后逐段扫描 SOF0~SOF15 (DHT/JPG/DAC 除外)
  if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    var offset = 2;
    while (offset + 1 < bytes.length) {
      if (bytes[offset] != 0xFF) {
        offset++;
        continue;
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) break;
      final marker = bytes[offset++];
      if (marker == 0xD9 || marker == 0xDA) break;
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
      if (offset + 1 >= bytes.length) break;
      final segLen = (bytes[offset] << 8) | bytes[offset + 1];
      if (segLen < 2) break;
      if (marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC) {
        if (offset + 6 < bytes.length) {
          final h = (bytes[offset + 3] << 8) | bytes[offset + 4];
          final w = (bytes[offset + 5] << 8) | bytes[offset + 6];
          return (w > 0 && h > 0) ? (width: w, height: h) : null;
        }
        break;
      }
      offset += segLen;
    }
  }

  return null;
}

/// 将 [source] 等比缩放并居中合成到指定尺寸的纯黑 RGBA 画布上，输出 PNG 字节。
///
/// 未传入 [drawWidth]/[drawHeight] 时自动按 Contain 策略计算目标绘制宽高；
/// 未传入 [offsetX]/[offsetY] 时自动居中。
Uint8List encodeLetterboxedBlackCanvasPng(
  img.Image source, {
  required int canvasWidth,
  required int canvasHeight,
  int? drawWidth,
  int? drawHeight,
  int? offsetX,
  int? offsetY,
}) {
  final int targetDrawW;
  final int targetDrawH;
  if (drawWidth != null && drawHeight != null) {
    targetDrawW = drawWidth;
    targetDrawH = drawHeight;
  } else {
    final srcRatio = source.width / source.height;
    final canvasRatio = canvasWidth / canvasHeight;
    if (srcRatio > canvasRatio) {
      targetDrawW = canvasWidth;
      targetDrawH = (canvasWidth / srcRatio).round().clamp(1, canvasHeight);
    } else {
      targetDrawH = canvasHeight;
      targetDrawW = (canvasHeight * srcRatio).round().clamp(1, canvasWidth);
    }
  }

  final resized = (source.width == targetDrawW && source.height == targetDrawH)
      ? source
      : img.copyResize(
          source,
          width: targetDrawW,
          height: targetDrawH,
          interpolation: img.Interpolation.cubic,
        );

  final canvas = img.Image(
    width: canvasWidth,
    height: canvasHeight,
    numChannels: 4,
  );
  img.fill(canvas, color: img.ColorRgba8(0, 0, 0, 255));
  img.compositeImage(
    canvas,
    resized,
    dstX: offsetX ?? ((canvasWidth - targetDrawW) / 2).round(),
    dstY: offsetY ?? ((canvasHeight - targetDrawH) / 2).round(),
  );
  return Uint8List.fromList(img.encodePng(canvas));
}

/// 解析内联 `data:` URL，提取 MIME 类型、原始头信息、是否 `;base64` 以及负载字符串。
///
/// 非 `data:` URL 或缺少逗号分隔符时返回 `null`。
/// - [defaultMimeType]：头中未声明 MIME 类型时的回退值（默认 `'image/png'`）；
/// - [trimMimeType]：是否对解析出的 MIME 类型做首尾去空白；
/// - [requireNonEmptyHeader]：为 `true` 时拒绝 `data:,...` 这类空头格式；
/// - [allowEmptyPayload]：为 `false` 时拒绝逗号后负载为空的 URL。
({String mimeType, String header, bool isBase64, String payload})? parseDataUrl(
  String? rawUrl, {
  String defaultMimeType = 'image/png',
  bool trimMimeType = false,
  bool requireNonEmptyHeader = false,
  bool allowEmptyPayload = true,
}) {
  if (rawUrl == null || !rawUrl.startsWith('data:')) return null;
  final commaIdx = rawUrl.indexOf(',');
  if (commaIdx < 0) return null;
  if (requireNonEmptyHeader && commaIdx <= 5) return null;
  final header = rawUrl.substring(5, commaIdx);
  final payload = rawUrl.substring(commaIdx + 1);
  if (!allowEmptyPayload && payload.isEmpty) return null;
  final semiIdx = header.indexOf(';');
  var mime = semiIdx >= 0 ? header.substring(0, semiIdx) : header;
  if (trimMimeType) {
    mime = mime.trim();
  }
  return (
    mimeType: mime.isEmpty ? defaultMimeType : mime,
    header: header,
    isBase64: header.toLowerCase().contains(';base64'),
    payload: payload,
  );
}

/// 剥离可选的 `data:`（或指定 [prefix]）URL 头，仅保留逗号后的原始负载。
///
/// 若首尾去空白后不以 [prefix] 开头或不包含逗号，则原样返回去空白后的字符串。
String stripDataUrlPrefix(String raw, {String prefix = 'data:'}) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith(prefix)) return trimmed;
  final commaIdx = trimmed.indexOf(',');
  if (commaIdx < 0) return trimmed;
  return trimmed.substring(commaIdx + 1);
}
