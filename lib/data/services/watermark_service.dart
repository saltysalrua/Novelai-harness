import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/prompt_image_probe.dart';
import 'package:novelai_harness/data/services/rgba_pixel_ops.dart';
import 'package:novelai_harness/data/services/skia_image_codec.dart';

part 'watermark_blind_dct.dart';

/// 水印合成与盲水印服务
///
/// 职责：
/// 1. 可见水印合成 (2D 位置/缩放/不透明度/边距，支持自动对比度与智能低信息区域选位)；
/// 2. 智能选位算法 (基于梯度能量积分图，挑选信息量最低的放置区域)；
/// 3. 盲水印 (Koch-Zhao DCT 频域隐形水印，肉眼不可见，可带载荷提取)；
/// 4. 统一导出处理管道 (水印 -> 元数据抹除 -> 盲水印嵌入)。
///
/// 架构：Skia 编解码只发生在根 isolate (`decodeToRawRgba`/`encodeRawRgbaToPng`)，
/// 纯像素运算 (缩放/选位/合成/DCT) 在 compute isolate 内以 flat RGBA 字节执行。
class WatermarkService {
  // ==================== 1. 可见水印合成 ====================

  /// 合成可见水印，返回合成后的 PNG 字节
  ///
  /// 根 isolate Skia 解码 → compute 纯像素合成 → 根 isolate Skia 编码；
  /// 任一图片解码失败时原样返回。
  static Future<Uint8List> applyWatermarkAsync({
    required Uint8List imageBytes,
    required Uint8List watermarkBytes,
    required WatermarkConfig config,
  }) async {
    final baseImage = await decodeToRawRgba(imageBytes);
    final watermarkImage = await decodeToRawRgba(watermarkBytes);

    if (baseImage == null || watermarkImage == null) {
      return imageBytes;
    }

    final outRgba = await runIsolated(
      _applyWatermarkIsolate,
      _WatermarkTaskArgs(
        base: IsolateBytes(baseImage.rgba),
        baseWidth: baseImage.width,
        baseHeight: baseImage.height,
        wm: IsolateBytes(watermarkImage.rgba),
        wmWidth: watermarkImage.width,
        wmHeight: watermarkImage.height,
        config: config,
      ),
    );
    return encodeRawRgbaToPng(outRgba, baseImage.width, baseImage.height);
  }

  /// 可见水印纯像素合成 (compute isolate 内执行)：
  /// 缩放水印 (预乘插值防光晕) → 选位 (固定/智能) → 自动对比度 → 不透明度 → alpha 混合
  static Uint8List _applyWatermarkPixels(
    _WatermarkTaskArgs args, {
    Uint8List? base,
  }) {
    final baseRgba = base ?? args.base.materialize();
    final wmRgba = args.wm.materialize();
    final config = args.config;
    final imgW = args.baseWidth;
    final imgH = args.baseHeight;
    final shortSide = math.min(imgW, imgH);

    // 边距与水印目标尺寸计算 (与画板交互层算法一致)
    final marginPx = (shortSide * config.marginPercent) / 100.0;
    final targetWmW = math
        .max(1, ((shortSide * config.scalePercent) / 100.0).round())
        .clamp(1, imgW);
    final wmAspect = args.wmHeight / args.wmWidth;
    // 高度做 contain 钳制，避免超高水印溢出底图 (与画板预览一致)
    var targetWmH = math.max(1, (targetWmW * wmAspect).round());
    var fittedWmW = targetWmW;
    if (targetWmH > imgH) {
      targetWmH = imgH;
      fittedWmW = math.min(targetWmW, math.max(1, (imgH / wmAspect).round()));
    }

    // 缩放水印 (预乘 alpha 后插值，避免透明底 RGB 垃圾值渗入边缘形成光晕)
    final resizedWmRgba = resizeRgbaCubicAlphaAware(
      wmRgba,
      args.wmWidth,
      args.wmHeight,
      fittedWmW,
      targetWmH,
    );

    // 计算放置坐标 (posX/posY 为 0.0~1.0；智能选位时由算法决定)
    final availW = math.max(0.0, imgW - 2 * marginPx - fittedWmW);
    final availH = math.max(0.0, imgH - 2 * marginPx - targetWmH);
    double posX = config.posX.clamp(0.0, 1.0);
    double posY = config.posY.clamp(0.0, 1.0);
    if (config.autoPosition) {
      final smart = findLowInformationPosition(
        RawRgbaImage(rgba: baseRgba, width: imgW, height: imgH),
        wmW: fittedWmW,
        wmH: targetWmH,
        marginPx: marginPx,
      );
      posX = smart.$1;
      posY = smart.$2;
    }
    final dstX = (marginPx + availW * posX).round();
    final dstY = (marginPx + availH * posY).round();

    // 自动对比度：按水印下方背景亮度自动加深/提亮水印，保证可见性
    if (config.autoContrast) {
      _applyAutoContrast(
        baseRgba,
        imgW,
        imgH,
        resizedWmRgba,
        fittedWmW,
        targetWmH,
        dstX: dstX,
        dstY: dstY,
      );
    }

    // 支持不透明度调节
    if (config.opacity < 1.0) {
      final alphaFactor = config.opacity.clamp(0.0, 1.0);
      for (var i = 3; i < resizedWmRgba.length; i += 4) {
        resizedWmRgba[i] = (resizedWmRgba[i] * alphaFactor).round().clamp(
          0,
          255,
        );
      }
    }

    final out = baseRgba;
    // 合成水印 (BlendMode.alpha 语义，透明底与原图正常混合，不会盖掉背景)
    blendAlphaRect(
      out,
      imgW,
      imgH,
      resizedWmRgba,
      fittedWmW,
      targetWmH,
      dstX: dstX,
      dstY: dstY,
    );
    return out;
  }

  /// 自动对比度：统计水印覆盖区域的背景平均亮度，把水印向反色方向偏移
  static void _applyAutoContrast(
    Uint8List baseRgba,
    int baseWidth,
    int baseHeight,
    Uint8List wmRgba,
    int wmW,
    int wmH, {
    required int dstX,
    required int dstY,
  }) {
    // 1. 统计背景区域平均亮度
    var lumaSum = 0.0;
    var sampleCount = 0;
    for (var y = dstY; y < dstY + wmH; y += 2) {
      if (y < 0 || y >= baseHeight) continue;
      for (var x = dstX; x < dstX + wmW; x += 2) {
        if (x < 0 || x >= baseWidth) continue;
        final i = (y * baseWidth + x) * 4;
        lumaSum +=
            0.299 * baseRgba[i] +
            0.587 * baseRgba[i + 1] +
            0.114 * baseRgba[i + 2];
        sampleCount++;
      }
    }
    if (sampleCount == 0) return;
    final meanLuma = (lumaSum / sampleCount) / 255.0;

    // 2. 背景偏亮 -> 水印压暗；背景偏暗 -> 水印提亮
    const strength = 0.65;
    final target = meanLuma > 0.55 ? 0.0 : 1.0;
    final targetChannel = target * 255.0;
    for (var i = 0; i < wmRgba.length; i += 4) {
      if (wmRgba[i + 3] == 0) continue;
      for (var c = 0; c < 3; c++) {
        wmRgba[i +
            c] = (wmRgba[i + c] * (1 - strength) + targetChannel * strength)
            .round()
            .clamp(0, 255);
      }
    }
  }

  // ==================== 2. 智能低信息区域选位 ====================

  /// 在图像中寻找信息量最低的水印放置位置 (归一化 posX/posY，语义同 WatermarkConfig)
  ///
  /// 算法：把图像降采样后计算亮度梯度能量积分图，滑窗评估每个候选矩形
  /// (水印实际尺寸 + 边距约束) 的梯度总能量，取能量最低者——即细节/边缘
  /// 最少、对画面内容干扰最小的区域。
  ///
  /// 纯像素计算，可在 compute isolate 执行。
  static (double, double) findLowInformationPosition(
    RawRgbaImage image, {
    required int wmW,
    required int wmH,
    required double marginPx,
  }) {
    final imgW = image.width;
    final imgH = image.height;
    if (imgW < 8 || imgH < 8) return (1.0, 1.0);

    // 1. 降采样 (最长边不超过 480，选位不需要全分辨率精度；面积平均亮度)
    const maxSide = 480;
    final scale = math.min(1.0, maxSide / math.max(imgW, imgH));
    final w = math.max(8, (imgW * scale).round());
    final h = math.max(8, (imgH * scale).round());
    final luma = List<double>.filled(w * h, 0.0);
    for (var y = 0; y < h; y++) {
      final y0 = (y * imgH) ~/ h;
      final y1 = math.max(y0 + 1, ((y + 1) * imgH) ~/ h);
      for (var x = 0; x < w; x++) {
        final x0 = (x * imgW) ~/ w;
        final x1 = math.max(x0 + 1, ((x + 1) * imgW) ~/ w);
        var sum = 0.0;
        var cnt = 0;
        for (var sy = y0; sy < y1; sy++) {
          for (var sx = x0; sx < x1; sx++) {
            final i = (sy * imgW + sx) * 4;
            sum +=
                0.299 * image.rgba[i] +
                0.587 * image.rgba[i + 1] +
                0.114 * image.rgba[i + 2];
            cnt++;
          }
        }
        luma[y * w + x] = sum / cnt;
      }
    }

    // 2. 亮度梯度能量 + 积分图
    final integral = List<double>.filled((w + 1) * (h + 1), 0.0);
    for (var y = 0; y < h; y++) {
      var rowSum = 0.0;
      for (var x = 0; x < w; x++) {
        final gx = x + 1 < w
            ? (luma[y * w + x + 1] - luma[y * w + x]).abs()
            : 0.0;
        final gy = y + 1 < h
            ? (luma[(y + 1) * w + x] - luma[y * w + x]).abs()
            : 0.0;
        rowSum += gx + gy;
        integral[(y + 1) * (w + 1) + (x + 1)] =
            integral[y * (w + 1) + (x + 1)] + rowSum;
      }
    }

    double rectSum(int x0, int y0, int x1, int y1) {
      x0 = x0.clamp(0, w);
      x1 = x1.clamp(0, w);
      y0 = y0.clamp(0, h);
      y1 = y1.clamp(0, h);
      if (x1 <= x0 || y1 <= y0) return 0.0;
      return integral[y1 * (w + 1) + x1] -
          integral[y0 * (w + 1) + x1] -
          integral[y1 * (w + 1) + x0] +
          integral[y0 * (w + 1) + x0];
    }

    // 3. 候选窗口尺寸 (随降采样比例缩放)
    final sWmW = math.max(1, (wmW * scale).round());
    final sWmH = math.max(1, (wmH * scale).round());
    final sMargin = marginPx * scale;

    final availW = (w - 2 * sMargin - sWmW).floor();
    final availH = (h - 2 * sMargin - sWmH).floor();
    if (availW < 0 || availH < 0) return (1.0, 1.0);

    // 4. 网格滑窗搜索最低能量候选 (32x32 采样足够精细)
    const steps = 32;
    var bestScore = double.infinity;
    var bestLeft = sMargin;
    var bestTop = sMargin;
    for (var iy = 0; iy <= steps; iy++) {
      final top = sMargin + availH * iy / steps;
      for (var ix = 0; ix <= steps; ix++) {
        final left = sMargin + availW * ix / steps;
        final score = rectSum(
          left.round(),
          top.round(),
          (left + sWmW).round(),
          (top + sWmH).round(),
        );
        if (score < bestScore) {
          bestScore = score;
          bestLeft = left;
          bestTop = top;
        }
      }
    }

    // 5. 反解归一化坐标 (与合成公式 left = margin + avail * pos 互逆)
    final posBaseX = availW > 0 ? (bestLeft - sMargin) / availW : 0.0;
    final posBaseY = availH > 0 ? (bestTop - sMargin) / availH : 0.0;
    return (posBaseX.clamp(0.0, 1.0), posBaseY.clamp(0.0, 1.0));
  }

  /// 智能选位异步入口：基于图像字节计算低信息区域位置 (compute 后台执行)
  ///
  /// [watermarkBytes] 用于计算水印长宽比；为空时按 1:1 处理。
  static Future<(double, double)> findLowInformationPositionAsync(
    Uint8List imageBytes, {
    required double scalePercent,
    required double marginPercent,
    Uint8List? watermarkBytes,
  }) async {
    // 选位算法本身仅需 480px 精度：先在解码阶段一步降采样，避免 Impeller 下 4K 纹理全量 GPU 回读
    final image = await decodeToRawRgbaResized(imageBytes, maxSide: 480);
    if (image == null) return (1.0, 1.0);
    var aspect = 1.0;
    if (watermarkBytes != null) {
      // 优先仅读文件头获取水印宽高比，避免整图解码
      final ratio = PromptImageProbe.probeBytes(watermarkBytes);
      if (ratio != null && ratio > 0) {
        aspect = 1.0 / ratio;
      } else {
        final wm = await decodeToRawRgba(watermarkBytes);
        if (wm != null && wm.width > 0) {
          aspect = wm.height / wm.width;
        }
      }
    }
    final shortSide = math.min(image.width, image.height).toDouble();
    final marginPx = (shortSide * marginPercent) / 100.0;
    var wmW = math.max(1, ((shortSide * scalePercent) / 100.0).round());
    var wmH = math.max(1, (wmW * aspect).round());
    if (wmH > image.height) {
      wmH = image.height;
      wmW = math.max(1, (wmH / aspect).round());
    }
    return runIsolated(
      _findPositionIsolate,
      _SmartPositionArgs(
        base: IsolateBytes(image.rgba),
        baseWidth: image.width,
        baseHeight: image.height,
        wmW: wmW,
        wmH: wmH,
        marginPx: marginPx,
      ),
    );
  }

  // ==================== 3. 盲水印 (Koch-Zhao DCT) ====================

  /// 嵌入盲水印，返回嵌入后的 PNG 字节
  ///
  /// 载荷为 [text]；[strength] 1~5 控制频域扰动幅度 (越高越抗压缩)。
  /// 图像容量不足或解码失败时原样返回。
  /// 根 isolate Skia 解码 → compute 纯像素 DCT 嵌入 → 根 isolate Skia 编码。
  static Future<Uint8List> embedBlindWatermarkAsync(
    Uint8List imageBytes, {
    required String text,
    int strength = 3,
  }) async {
    if (text.isEmpty) return imageBytes;
    final image = await decodeToRawRgba(imageBytes);
    if (image == null) return imageBytes;

    final payload = _WatermarkBlindCodec._buildBlindPayload(text);
    if (payload == null) return imageBytes;

    final outRgba = await runIsolated(
      _embedBlindIsolate,
      _BlindEmbedTask(
        image: IsolateBytes(image.rgba),
        width: image.width,
        height: image.height,
        payload: payload,
        strength: strength.clamp(1, 5),
      ),
    );
    if (outRgba == null) return imageBytes;
    return encodeRawRgbaToPng(outRgba, image.width, image.height);
  }

  /// 从图像字节提取盲水印文本，无水印或校验失败返回 null
  static Future<String?> extractBlindWatermarkAsync(
    Uint8List imageBytes,
  ) async {
    final image = await decodeToRawRgba(imageBytes);
    if (image == null) return null;
    return runIsolated(
      _extractBlindIsolate,
      _BlindExtractTask(
        image: IsolateBytes(image.rgba),
        width: image.width,
        height: image.height,
      ),
    );
  }

  // ==================== 4. 统一导出处理管道 ====================

  /// 根据全局配置处理用于复制或下载的图片字节
  ///
  /// 顺序：可见水印合成 -> 元数据抹除 -> 盲水印嵌入 (盲水印始终最后，确保不被后续处理破坏)
  static Future<Uint8List> processExportImage({
    required Uint8List rawBytes,
    required bool stripMetadata,
    required bool enableWatermark,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
  }) async {
    final visible =
        enableWatermark &&
        watermarkBytes != null &&
        watermarkBytes.isNotEmpty &&
        watermarkConfig != null;
    final blindText = watermarkConfig?.blindText.trim() ?? '';
    final payload = watermarkConfig?.blindEnabled == true
        ? _WatermarkBlindCodec._buildBlindPayload(blindText)
        : null;
    if (!visible && payload == null) {
      return stripMetadata
          ? ImageMetadataService.stripPngMetadataAsync(rawBytes)
          : rawBytes;
    }
    final base = await decodeToRawRgba(rawBytes);
    if (base == null) return rawBytes;
    final wm = visible ? await decodeToRawRgba(watermarkBytes) : null;
    final transfer = IsolateBytes(base.rgba);
    final result = await runIsolated(
      _processExportPixels,
      _ExportPixelTask(
        base: transfer,
        width: base.width,
        height: base.height,
        visible: wm == null
            ? null
            : _WatermarkTaskArgs(
                base: transfer,
                baseWidth: base.width,
                baseHeight: base.height,
                wm: IsolateBytes(wm.rgba),
                wmWidth: wm.width,
                wmHeight: wm.height,
                config: watermarkConfig!,
              ),
        stripMetadata: stripMetadata,
        clearAlpha: ImageMetadataService.pngMayHaveAlpha(rawBytes),
        payload: payload,
        strength: (watermarkConfig?.blindStrength ?? 3).clamp(1, 5),
      ),
    );
    // 一次解码、一次像素任务、一次编码；每个阶段的语义顺序不变。
    return result == null
        ? rawBytes
        : encodeRawRgbaToPng(result, base.width, base.height);
  }
}

class _ExportPixelTask {
  final IsolateBytes base;
  final int width, height, strength;
  final _WatermarkTaskArgs? visible;
  final bool stripMetadata, clearAlpha;
  final Uint8List? payload;
  const _ExportPixelTask({
    required this.base,
    required this.width,
    required this.height,
    required this.visible,
    required this.stripMetadata,
    required this.clearAlpha,
    required this.payload,
    required this.strength,
  });
}

Uint8List? _processExportPixels(_ExportPixelTask task) {
  var rgba = task.base.materialize();
  var changed = false;
  if (task.visible case final visible?) {
    try {
      rgba = WatermarkService._applyWatermarkPixels(visible, base: rgba);
      changed = true;
    } catch (e, st) {
      /* 与原管线相同：可见水印失败不阻断后续处理 */
      DiagnosticLogger.logError(
        scope: 'WatermarkService',
        operation: 'processExportPixels.visibleWatermark',
        error: e,
        stackTrace: st,
      );
    }
  }
  if (task.stripMetadata) {
    if (changed || task.clearAlpha) {
      ImageMetadataService.clearAlphaLsbInPlace(rgba);
    }
    changed = true; // 最终编码同时清除所有元数据块。
  }
  if (task.payload case final payload?) {
    try {
      changed =
          _WatermarkBlindCodec._embedBlindBits(
            rgba,
            task.width,
            task.height,
            payload,
            task.strength,
          ) ||
          changed;
    } catch (e, st) {
      /* 容量不足/处理失败不影响已有结果 */
      DiagnosticLogger.logError(
        scope: 'WatermarkService',
        operation: 'processExportPixels.blindWatermark',
        error: e,
        stackTrace: st,
      );
    }
  }
  return changed ? rgba : null;
}

// ==================== Isolate 入口与参数对象 ====================

class _WatermarkTaskArgs {
  final IsolateBytes base;
  final int baseWidth;
  final int baseHeight;
  final IsolateBytes wm;
  final int wmWidth;
  final int wmHeight;
  final WatermarkConfig config;

  const _WatermarkTaskArgs({
    required this.base,
    required this.baseWidth,
    required this.baseHeight,
    required this.wm,
    required this.wmWidth,
    required this.wmHeight,
    required this.config,
  });
}

Uint8List _applyWatermarkIsolate(_WatermarkTaskArgs args) =>
    WatermarkService._applyWatermarkPixels(args);

class _SmartPositionArgs {
  final IsolateBytes base;
  final int baseWidth;
  final int baseHeight;
  final int wmW;
  final int wmH;
  final double marginPx;

  const _SmartPositionArgs({
    required this.base,
    required this.baseWidth,
    required this.baseHeight,
    required this.wmW,
    required this.wmH,
    required this.marginPx,
  });
}

(double, double) _findPositionIsolate(_SmartPositionArgs args) {
  return WatermarkService.findLowInformationPosition(
    RawRgbaImage(
      rgba: args.base.materialize(),
      width: args.baseWidth,
      height: args.baseHeight,
    ),
    wmW: args.wmW,
    wmH: args.wmH,
    marginPx: args.marginPx,
  );
}
