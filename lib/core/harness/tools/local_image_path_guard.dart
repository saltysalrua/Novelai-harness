import 'dart:io';
import 'dart:typed_data';

import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';

/// 本地图片安全加载结果（成功携带字节与真实尺寸，失败返回不泄露外部路径的通用提示）。
class LocalImageLoadResult {
  final Uint8List? bytes;
  final String? canonicalPath;
  final int? width;
  final int? height;
  final String? errorMessage;

  const LocalImageLoadResult._({
    this.bytes,
    this.canonicalPath,
    this.width,
    this.height,
    this.errorMessage,
  });

  bool get isValid =>
      bytes != null &&
      canonicalPath != null &&
      width != null &&
      height != null &&
      errorMessage == null;

  factory LocalImageLoadResult.ok({
    required Uint8List bytes,
    required String canonicalPath,
    required int width,
    required int height,
  }) => LocalImageLoadResult._(
    bytes: bytes,
    canonicalPath: canonicalPath,
    width: width,
    height: height,
  );

  factory LocalImageLoadResult.error(String message) =>
      LocalImageLoadResult._(errorMessage: message);
}

/// LLM 工具读取本地图片时的共享路径约束与图像格式校验守卫。
///
/// 1. 仅允许读取位于已配置允许目录（如 saveDirectory）内的常规文件，展开符号链接后校验；
/// 2. 读取前与流式读取中均强制字节大小上限；
/// 3. 校验图像文件头魔数并解码真实宽高，拒绝非图像文件；
/// 4. 对越界或不存在路径返回统一错误，避免成为探测宿主文件存在性的侧信道。
class LocalImagePathGuard {
  const LocalImagePathGuard._();

  /// 单张本地输入图片默认上限 (32 MiB)
  static const int defaultMaxBytes = 32 * 1024 * 1024;

  static const String _genericAccessError =
      '错误：本地图片路径不可访问或不在允许的图片目录内，请改用 image_index 或使用保存目录内的有效图片文件。';
  static const String _unconfiguredRootError =
      '错误：未配置有效的本地图片保存目录，无法按 image_path 读取文件，请改用 image_index。';
  static const String _invalidImageError =
      '错误：目标文件不是受支持的有效图片格式（仅支持 PNG / JPEG / WebP / GIF / BMP）。';
  static const String _fileTooLargeError = '错误：本地图片文件超过大小限制，无法读取。';

  /// 校验并读取位于 [allowedRoots] 内的本地图片文件。
  static Future<LocalImageLoadResult> loadValidatedImage({
    required String rawPath,
    required Iterable<String> allowedRoots,
    int maxBytes = defaultMaxBytes,
  }) async {
    final canonicalRoots = PathConfinement.canonicalizeExistingDirs(
      allowedRoots,
    );
    if (canonicalRoots.isEmpty) {
      return LocalImageLoadResult.error(_unconfiguredRootError);
    }

    final file = PathConfinement.resolveConfinedFile(rawPath, canonicalRoots);
    if (file == null) {
      return LocalImageLoadResult.error(_genericAccessError);
    }

    final Uint8List bytes;
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        return LocalImageLoadResult.error(_genericAccessError);
      }
      if (stat.size <= 0) {
        return LocalImageLoadResult.error(_invalidImageError);
      }
      if (stat.size > maxBytes) {
        return LocalImageLoadResult.error(_fileTooLargeError);
      }
      bytes = await _readBoundedBytes(file, maxBytes);
    } on DecompressionLimitExceededException {
      return LocalImageLoadResult.error(_fileTooLargeError);
    } catch (_) {
      return LocalImageLoadResult.error(_genericAccessError);
    }

    if (!hasSupportedImageMagic(bytes)) {
      return LocalImageLoadResult.error(_invalidImageError);
    }

    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (dims == null || dims.width <= 0 || dims.height <= 0) {
      return LocalImageLoadResult.error(_invalidImageError);
    }

    return LocalImageLoadResult.ok(
      bytes: bytes,
      canonicalPath: file.path,
      width: dims.width,
      height: dims.height,
    );
  }

  /// 校验常见光栅图片文件头魔数 (PNG / JPEG / WebP / GIF / BMP)。
  static bool hasSupportedImageMagic(Uint8List bytes) {
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return true;
    }
    // JPEG: FF D8 FF
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return true;
    }
    // WebP: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // GIF: GIF87a / GIF89a
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61) {
      return true;
    }
    // BMP: BM
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return true;
    }
    return false;
  }

  static Future<Uint8List> _readBoundedBytes(File file, int maxBytes) async {
    final sink = LimitedByteSink(maxBytes);
    try {
      await for (final chunk in file.openRead()) {
        sink.add(chunk);
      }
      return sink.bytes.takeBytes();
    } finally {
      sink.close();
    }
  }
}
