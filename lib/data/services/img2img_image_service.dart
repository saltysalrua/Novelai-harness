/// NovelAI 图生图 (img2img) 图像预处理与分辨率对齐服务。
///
/// 对齐 NovelAI Web 生产实现：
/// 1. 发送 img2img 请求前确保 `image` 字节宽高与请求参数的 `width`/`height`
///    完全一致，并输出纯 Base64 PNG；
/// 2. 清理 NovelAI 隐写残留 alpha=254/1，避免半透明边缘噪点；
/// 3. 提供与官网同构的 64 像素网格导入分辨率计算，供工作台一键匹配原图尺寸。
///
/// 所有解码、缩放与 PNG 编码均通过 [runIsolated] 在后台 Isolate 执行。
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:novelai_harness/data/services/isolated_compute.dart';
import 'package:novelai_harness/data/services/prompt_image_probe.dart';

class Img2ImgImageService {
  Img2ImgImageService._();

  static const int _gridSize = 64;
  static const int _maxPixels = 3145728;
  static const int _targetLongSide = 1216;
  static const int _targetShortSide = 896;

  /// 计算原图在 NovelAI 64 像素网格下的推荐目标尺寸 (对齐官网导入规则)：
  /// - 若原图宽高均已是 64 的倍数且总像素 <= 3MP，直接沿用原尺寸；
  /// - 否则在 1216 长边 / 896 短边两个基准之间择宽高比误差更小的 64 网格组合。
  static ({int width, int height}) resolveTargetResolution(
    int sourceWidth,
    int sourceHeight,
  ) {
    final safeW = math.max(sourceWidth, 1);
    final safeH = math.max(sourceHeight, 1);

    final isCompatible =
        safeW >= _gridSize &&
        safeH >= _gridSize &&
        safeW % _gridSize == 0 &&
        safeH % _gridSize == 0 &&
        safeW * safeH <= _maxPixels;
    if (isCompatible) {
      return (width: safeW, height: safeH);
    }

    final isLandscape = safeW > safeH;
    var orientedW = isLandscape ? safeH : safeW;
    var orientedH = isLandscape ? safeW : safeH;
    final orientedAspect = orientedW / orientedH;

    final widthFromLongSide = _nearestGrid(_targetLongSide * orientedAspect);
    final heightFromShortSide = _nearestGrid(_targetShortSide / orientedAspect);

    final longSideError = (widthFromLongSide / _targetLongSide - orientedAspect)
        .abs();
    final shortSideError =
        (_targetShortSide / heightFromShortSide - orientedAspect).abs();

    if (longSideError < shortSideError &&
        widthFromLongSide * _targetLongSide <= _maxPixels) {
      orientedW = widthFromLongSide;
      orientedH = _targetLongSide;
    } else if (_targetShortSide * heightFromShortSide <= _maxPixels) {
      orientedW = _targetShortSide;
      orientedH = heightFromShortSide;
    } else {
      orientedW = 832;
      orientedH = 1216;
    }

    return isLandscape
        ? (width: orientedH, height: orientedW)
        : (width: orientedW, height: orientedH);
  }

  static int _nearestGrid(double value) {
    final snapped = (value / _gridSize).round() * _gridSize;
    return snapped < _gridSize ? _gridSize : snapped;
  }

  /// 在后台 Isolate 中将底图规范化为指定 `(targetWidth, targetHeight)` 的 Base64 PNG。
  static Future<String> prepareImageForRequest({
    required Uint8List imageBytes,
    required int targetWidth,
    required int targetHeight,
  }) {
    return runIsolated(
      _prepareImg2ImgIsolate,
      _Img2ImgPrepareTask(
        bytes: IsolateBytes(imageBytes),
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      ),
    );
  }

  /// 同步纯字节处理入口 (供 Isolate 与单元测试共用)
  static Uint8List processImageBytes(
    Uint8List inputBytes, {
    required int targetWidth,
    required int targetHeight,
  }) {
    if (inputBytes.isEmpty || targetWidth <= 0 || targetHeight <= 0) {
      return inputBytes;
    }

    // 快速通道：已是目标尺寸的 PNG 且不含 alpha=254 隐写噪点时直接透传，避免无谓重编
    if (_isPng(inputBytes)) {
      final probed = PromptImageProbe.probeDimensions(inputBytes);
      if (probed != null &&
          probed.$1 == targetWidth &&
          probed.$2 == targetHeight) {
        final decoded = img.decodePng(inputBytes);
        if (decoded == null) return inputBytes;
        final cleaned = _normalizeAlphaIfNeeded(decoded);
        if (identical(cleaned, decoded)) {
          return inputBytes;
        }
        return Uint8List.fromList(img.encodePng(cleaned, level: 1));
      }
    }

    final decoded = img.decodeImage(inputBytes);
    if (decoded == null) return inputBytes;

    final normalized = _normalizeAlphaIfNeeded(decoded);
    final resized =
        (normalized.width == targetWidth && normalized.height == targetHeight)
        ? normalized
        : img.copyResize(
            normalized,
            width: targetWidth,
            height: targetHeight,
            interpolation: img.Interpolation.cubic,
          );

    return Uint8List.fromList(img.encodePng(resized, level: 1));
  }

  static bool _isPng(Uint8List bytes) {
    if (bytes.length < 8) return false;
    return bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71 &&
        bytes[4] == 13 &&
        bytes[5] == 10 &&
        bytes[6] == 26 &&
        bytes[7] == 10;
  }

  static img.Image _normalizeAlphaIfNeeded(img.Image image) {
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
}

class _Img2ImgPrepareTask {
  final IsolateBytes bytes;
  final int targetWidth;
  final int targetHeight;

  const _Img2ImgPrepareTask({
    required this.bytes,
    required this.targetWidth,
    required this.targetHeight,
  });
}

String _prepareImg2ImgIsolate(_Img2ImgPrepareTask task) {
  final raw = task.bytes.materialize();
  final processed = Img2ImgImageService.processImageBytes(
    raw,
    targetWidth: task.targetWidth,
    targetHeight: task.targetHeight,
  );
  return base64Encode(processed);
}
