import 'dart:math' as math;
import 'dart:typed_data';

import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_geometry.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_latent_blur.dart';
import 'package:novelai_harness/data/services/rgba_pixel_ops.dart';

/// 焦点特写与标准局部修复结果无损回贴合成器
abstract final class InpaintResultCompositor {
  /// 解码蒙版 PNG 字节，失败时返回 null (调用方回退整块回贴)
  static Future<RawRgbaImage?> decodeMaskOrNull(Uint8List bytes) =>
      decodeToRawRgba(bytes);

  /// 将 NovelAI infill 生成的焦点特写补丁等比缩放并按合成蒙版无损贴回原图
  static Future<Uint8List> compositeFocusedResult({
    required Uint8List originalSourceBytes,
    required Uint8List generatedPatchBytes,
    required InpaintBounds contextCrop,
    required int requestWidth,
    required int requestHeight,
    RawRgbaImage? sourceMask,
  }) async {
    final originalSource = await decodeToRawRgba(originalSourceBytes);
    final generatedPatch = await decodeToRawRgba(generatedPatchBytes);
    if (originalSource == null || generatedPatch == null) {
      return generatedPatchBytes;
    }

    final crop = cropRectForBounds(
      originalSource.width,
      originalSource.height,
      contextCrop,
    );
    final outRgba = await runIsolated(
      _compositeFocusedIsolate,
      _FocusedCompositeTask(
        orig: IsolateBytes(originalSource.rgba),
        origWidth: originalSource.width,
        origHeight: originalSource.height,
        patch: IsolateBytes(generatedPatch.rgba),
        patchWidth: generatedPatch.width,
        patchHeight: generatedPatch.height,
        requestWidth: requestWidth,
        requestHeight: requestHeight,
        cropX: crop.x,
        cropY: crop.y,
        cropWidth: crop.width,
        cropHeight: crop.height,
        mask:
            (sourceMask != null &&
                sourceMask.width == originalSource.width &&
                sourceMask.height == originalSource.height)
            ? IsolateBytes(sourceMask.rgba)
            : null,
        maskWidth: sourceMask?.width,
        maskHeight: sourceMask?.height,
      ),
    );
    return encodeRawRgbaToPng(
      outRgba,
      originalSource.width,
      originalSource.height,
    );
  }

  /// 将常规 Inpaint 生成结果按蒙版与原图混合
  static Future<Uint8List> compositeStandardResult({
    required Uint8List originalSourceBytes,
    required Uint8List generatedImageBytes,
    required Uint8List maskBytes,
  }) async {
    final originalSource = await decodeToRawRgba(originalSourceBytes);
    final generated = await decodeToRawRgba(generatedImageBytes);
    final mask = await decodeToRawRgba(maskBytes);

    if (originalSource == null || generated == null || mask == null) {
      return generatedImageBytes;
    }

    final outRgba = await runIsolated(
      _compositeStandardIsolate,
      _StandardCompositeTask(
        orig: IsolateBytes(originalSource.rgba),
        width: originalSource.width,
        height: originalSource.height,
        gen: IsolateBytes(generated.rgba),
        genWidth: generated.width,
        genHeight: generated.height,
        mask: IsolateBytes(mask.rgba),
        maskWidth: mask.width,
        maskHeight: mask.height,
      ),
    );
    return encodeRawRgbaToPng(
      outRgba,
      originalSource.width,
      originalSource.height,
    );
  }
}

/// 焦点回贴纯像素合成 (compute isolate 执行)：
/// 蒙版量化 → 膨胀 → 羽化 → alpha 混合盖回原图
Uint8List _compositeFocusedIsolate(_FocusedCompositeTask task) {
  final origRgba = task.orig.materialize();
  final patchRgba = task.patch.materialize();
  final maskRgba = task.mask?.materialize();
  final origW = task.origWidth;
  final origH = task.origHeight;
  final reqW = task.requestWidth;
  final reqH = task.requestHeight;

  final cropX = task.cropX.clamp(0, math.max(0, origW - 1)).toInt();
  final cropY = task.cropY.clamp(0, math.max(0, origH - 1)).toInt();
  // 必须与请求准备使用同一个裁剪矩形，不能扩展到原图右下边界。
  final targetW = task.cropWidth.clamp(1, origW - cropX);
  final targetH = task.cropHeight.clamp(1, origH - cropY);

  // 1. 生成补丁归一到请求尺寸 (服务端一般原尺寸返回，此处仅兜底)
  final requestPatchRgba = (task.patchWidth == reqW && task.patchHeight == reqH)
      ? patchRgba
      : resizeRgbaCubic(
          patchRgba,
          task.patchWidth,
          task.patchHeight,
          reqW,
          reqH,
        );

  // origRgba 由 task.orig.materialize() 独占取得，原地合成省去一整帧 RGBA 拷贝
  final out = origRgba;

  final maskValid =
      maskRgba != null && task.maskWidth == origW && task.maskHeight == origH;

  if (maskValid) {
    _blendFocusedWithMask(
      out: out,
      origW: origW,
      origH: origH,
      requestPatchRgba: requestPatchRgba,
      maskRgba: maskRgba,
      maskWidth: task.maskWidth!,
      cropX: cropX,
      cropY: cropY,
      targetW: targetW,
      targetH: targetH,
      reqW: reqW,
      reqH: reqH,
    );
  } else {
    // 无蒙版：整块裁剪区域回贴 (保持旧行为兜底，direct 整像素替换)
    final resizedPatchRgba = resizeRgbaCubicAlphaAware(
      requestPatchRgba,
      reqW,
      reqH,
      targetW,
      targetH,
    );
    copyRect(
      out,
      origW,
      origH,
      resizedPatchRgba,
      targetW,
      targetH,
      dstX: cropX,
      dstY: cropY,
    );
  }

  return out;
}

void _blendFocusedWithMask({
  required Uint8List out,
  required int origW,
  required int origH,
  required Uint8List requestPatchRgba,
  required Uint8List maskRgba,
  required int maskWidth,
  required int cropX,
  required int cropY,
  required int targetW,
  required int targetH,
  required int reqW,
  required int reqH,
}) {
  // 2. 与请求准备同口径：源图蒙版裁剪缩放到请求尺寸
  final croppedMask = cropRgba(
    maskRgba,
    maskWidth,
    cropX,
    cropY,
    targetW,
    targetH,
  );
  final requestMaskRgba = resizeRgbaNearest(
    croppedMask,
    targetW,
    targetH,
    reqW,
    reqH,
  );

  // 3. 量化到潜空间网格 → 膨胀 4 格 → 模糊羽化 → alpha 即混合强度
  final grid = latentGridOf(
    RawRgbaImage(rgba: requestMaskRgba, width: reqW, height: reqH),
    kInpaintLatentGridSize,
  );
  final dilated = dilateLatentGrid(grid, kInpaintLatentDilationIterations);
  final compositeMask = compositeMaskFromGrid(
    dilated,
    kInpaintLatentGridSize,
    reqW,
    reqH,
  );

  // 4. 请求尺寸补丁：RGB 取生成图，alpha 取合成蒙版
  final maskedPatch = Uint8List(reqW * reqH * 4);
  for (var i = 0; i < maskedPatch.length; i += 4) {
    maskedPatch[i] = requestPatchRgba[i];
    maskedPatch[i + 1] = requestPatchRgba[i + 1];
    maskedPatch[i + 2] = requestPatchRgba[i + 2];
    maskedPatch[i + 3] =
        (requestPatchRgba[i + 3] * compositeMask.rgba[i + 3] + 127) ~/ 255;
  }

  // 5. 缩回裁剪框尺寸后以 alpha 混合盖回原图
  final cropPatchRgba = (reqW == targetW && reqH == targetH)
      ? maskedPatch
      : resizeRgbaCubicAlphaAware(maskedPatch, reqW, reqH, targetW, targetH);
  blendAlphaRect(
    out,
    origW,
    origH,
    cropPatchRgba,
    targetW,
    targetH,
    dstX: cropX,
    dstY: cropY,
  );
}

/// 常规回贴纯像素合成 (compute isolate 执行)：
/// 按蒙版亮度做 alpha 混合 (m==1 整像素替换，0<m<1 线性 lerp)
Uint8List _compositeStandardIsolate(_StandardCompositeTask task) {
  final origRgba = task.orig.materialize();
  final genRgba = task.gen.materialize();
  final maskRgba = task.mask.materialize();
  final w = task.width;
  final h = task.height;

  final resizedGen = (task.genWidth == w && task.genHeight == h)
      ? genRgba
      : resizeRgbaCubic(genRgba, task.genWidth, task.genHeight, w, h);

  final resizedMask = (task.maskWidth == w && task.maskHeight == h)
      ? maskRgba
      : resizeRgbaNearest(maskRgba, task.maskWidth, task.maskHeight, w, h);

  // origRgba 由 task.orig.materialize() 独占取得，原地合成省去一整帧 RGBA 拷贝
  final out = origRgba;
  for (var i = 0; i < w * h * 4; i += 4) {
    final m =
        (0.299 * resizedMask[i] +
            0.587 * resizedMask[i + 1] +
            0.114 * resizedMask[i + 2]) /
        255.0;
    if (m <= 0) continue;
    if (m >= 1.0) {
      out[i] = resizedGen[i];
      out[i + 1] = resizedGen[i + 1];
      out[i + 2] = resizedGen[i + 2];
      out[i + 3] = resizedGen[i + 3];
      continue;
    }
    for (var c = 0; c < 4; c++) {
      out[i + c] = (out[i + c] * (1 - m) + resizedGen[i + c] * m).round().clamp(
        0,
        255,
      );
    }
  }
  return out;
}

/// 焦点回贴合成任务 (纯数据，大字节块经 IsolateBytes 零拷贝跨 isolate)
class _FocusedCompositeTask {
  final IsolateBytes orig;
  final int origWidth;
  final int origHeight;
  final IsolateBytes patch;
  final int patchWidth;
  final int patchHeight;
  final int requestWidth;
  final int requestHeight;
  final int cropX;
  final int cropY;
  final int cropWidth;
  final int cropHeight;
  final IsolateBytes? mask;
  final int? maskWidth;
  final int? maskHeight;

  const _FocusedCompositeTask({
    required this.orig,
    required this.origWidth,
    required this.origHeight,
    required this.patch,
    required this.patchWidth,
    required this.patchHeight,
    required this.requestWidth,
    required this.requestHeight,
    required this.cropX,
    required this.cropY,
    required this.cropWidth,
    required this.cropHeight,
    this.mask,
    this.maskWidth,
    this.maskHeight,
  });
}

/// 常规回贴合成任务 (纯数据，大字节块经 IsolateBytes 零拷贝跨 isolate)
class _StandardCompositeTask {
  final IsolateBytes orig;
  final int width;
  final int height;
  final IsolateBytes gen;
  final int genWidth;
  final int genHeight;
  final IsolateBytes mask;
  final int maskWidth;
  final int maskHeight;

  const _StandardCompositeTask({
    required this.orig,
    required this.width,
    required this.height,
    required this.gen,
    required this.genWidth,
    required this.genHeight,
    required this.mask,
    required this.maskWidth,
    required this.maskHeight,
  });
}
