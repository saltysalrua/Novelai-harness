import 'dart:typed_data';

import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/services/engine_image_codec.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_geometry.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_latent_blur.dart';
import 'package:novelai_harness/data/services/inpaint/inpaint_mask_rasterizer.dart';
import 'package:novelai_harness/data/services/rgba_pixel_ops.dart';

typedef _FocusedPixelSpec = ({
  InpaintBounds focusBounds,
  InpaintBounds contextCrop,
  int requestWidth,
  int requestHeight,
});

// 仅传输 RGBA 与小参数；引擎对象始终留在根 isolate。
typedef _RequestPixelTask = ({
  IsolateBytes source,
  int sourceWidth,
  int sourceHeight,
  IsolateBytes? mask,
  int maskWidth,
  int maskHeight,
  int width,
  int height,
  _FocusedPixelSpec? focused,
});

/// 准备焦点特写请求所需的裁剪原图与遮罩数据 (PNG 字节流)
Future<({Uint8List sourceBytes, Uint8List maskBytes})>
prepareFocusedInpaintRequestData({
  required Uint8List sourceImageBytes,
  required InpaintBounds focusBounds,
  required InpaintBounds contextCrop,
  required int requestWidth,
  required int requestHeight,
  RawRgbaImage? sourceMask,
}) async {
  final decodedSource = await decodeToRawRgba(sourceImageBytes);
  if (decodedSource == null) {
    throw StateError('无法解码原图进行焦点裁剪。');
  }

  return _prepareRequestInBackground(
    decodedSource,
    requestWidth,
    requestHeight,
    sourceMask: sourceMask,
    focused: (
      focusBounds: focusBounds,
      contextCrop: contextCrop,
      requestWidth: requestWidth,
      requestHeight: requestHeight,
    ),
  );
}

/// 准备常规全图 Inpaint 请求数据
Future<({Uint8List sourceBytes, Uint8List maskBytes})>
prepareStandardInpaintRequestData({
  required Uint8List sourceImageBytes,
  required int requestWidth,
  required int requestHeight,
  RawRgbaImage? sourceMask,
}) async {
  final decodedSource = await decodeToRawRgba(sourceImageBytes);
  if (decodedSource == null) {
    throw StateError('无法解码原图进行常规重绘。');
  }

  return _prepareRequestInBackground(
    decodedSource,
    requestWidth,
    requestHeight,
    sourceMask: sourceMask,
  );
}

Future<({Uint8List sourceBytes, Uint8List maskBytes})>
_prepareRequestInBackground(
  RawRgbaImage source,
  int width,
  int height, {
  RawRgbaImage? sourceMask,
  _FocusedPixelSpec? focused,
}) async {
  final result = await runIsolated(_prepareRequestPixels, (
    source: IsolateBytes(source.rgba),
    sourceWidth: source.width,
    sourceHeight: source.height,
    mask: sourceMask == null ? null : IsolateBytes(sourceMask.rgba),
    maskWidth: sourceMask?.width ?? 0,
    maskHeight: sourceMask?.height ?? 0,
    width: width,
    height: height,
    focused: focused,
  ));
  return (
    sourceBytes: await encodeRawRgbaToPng(result.source, width, height),
    maskBytes: await encodeRawRgbaToPng(result.mask, width, height),
  );
}

({Uint8List source, Uint8List mask}) _prepareRequestPixels(
  _RequestPixelTask task,
) {
  final source = RawRgbaImage(
    rgba: task.source.materialize(),
    width: task.sourceWidth,
    height: task.sourceHeight,
  );
  final mask = task.mask == null
      ? null
      : RawRgbaImage(
          rgba: task.mask!.materialize(),
          width: task.maskWidth,
          height: task.maskHeight,
        );
  if (task.focused case final focused?) {
    return _focusedRequestPixels(source, focused, mask);
  }
  return _standardRequestPixels(source, task.width, task.height, mask);
}

({Uint8List source, Uint8List mask}) _focusedRequestPixels(
  RawRgbaImage decodedSource,
  _FocusedPixelSpec focused,
  RawRgbaImage? sourceMask,
) {
  final crop = cropRectForBounds(
    decodedSource.width,
    decodedSource.height,
    focused.contextCrop,
  );

  // 1. 裁剪原图上下文区域并放大至请求尺寸
  final croppedRgba = cropRgba(
    decodedSource.rgba,
    decodedSource.width,
    crop.x,
    crop.y,
    crop.width,
    crop.height,
  );
  final resizedRgba = resizeRgbaCubic(
    croppedRgba,
    crop.width,
    crop.height,
    focused.requestWidth,
    focused.requestHeight,
  );

  // 2. 遮罩：源图蒙版裁剪缩放至请求尺寸；缺省时按几何选区绘制
  final Uint8List requestMaskRgba;
  if (sourceMask != null &&
      sourceMask.width == decodedSource.width &&
      sourceMask.height == decodedSource.height) {
    final croppedMask = cropRgba(
      sourceMask.rgba,
      sourceMask.width,
      crop.x,
      crop.y,
      crop.width,
      crop.height,
    );
    requestMaskRgba = resizeRgbaNearest(
      croppedMask,
      crop.width,
      crop.height,
      focused.requestWidth,
      focused.requestHeight,
    );
  } else {
    requestMaskRgba = _defaultFocusMaskRgba(focused);
  }

  // 发给官方 API 的蒙版必须量化到 8px 潜空间网格 (与网页端一致)
  final quantizedMask = quantizeInpaintMaskToLatentGrid(
    RawRgbaImage(
      rgba: requestMaskRgba,
      width: focused.requestWidth,
      height: focused.requestHeight,
    ),
  );

  return (source: resizedRgba, mask: quantizedMask.rgba);
}

/// 构建焦点选区对应的二值遮罩 (黑底白块)
Uint8List _defaultFocusMaskRgba(_FocusedPixelSpec focused) {
  final buf = newBlackMaskBuffer(focused.requestWidth, focused.requestHeight);

  final relLeft =
      (focused.focusBounds.left - focused.contextCrop.left) /
      focused.contextCrop.width;
  final relTop =
      (focused.focusBounds.top - focused.contextCrop.top) /
      focused.contextCrop.height;
  final relW = focused.focusBounds.width / focused.contextCrop.width;
  final relH = focused.focusBounds.height / focused.contextCrop.height;

  final maskX = (relLeft * focused.requestWidth).round().clamp(
    0,
    focused.requestWidth - 1,
  );
  final maskY = (relTop * focused.requestHeight).round().clamp(
    0,
    focused.requestHeight - 1,
  );
  final maskW = (relW * focused.requestWidth).round().clamp(
    1,
    focused.requestWidth - maskX,
  );
  final maskH = (relH * focused.requestHeight).round().clamp(
    1,
    focused.requestHeight - maskY,
  );

  fillRectWhite(buf, focused.requestWidth, maskX, maskY, maskW, maskH);
  return buf;
}

({Uint8List source, Uint8List mask}) _standardRequestPixels(
  RawRgbaImage decodedSource,
  int requestWidth,
  int requestHeight,
  RawRgbaImage? sourceMask,
) {
  final resizedRgba =
      (decodedSource.width == requestWidth &&
          decodedSource.height == requestHeight)
      ? decodedSource.rgba
      : resizeRgbaCubic(
          decodedSource.rgba,
          decodedSource.width,
          decodedSource.height,
          requestWidth,
          requestHeight,
        );

  final Uint8List requestMaskRgba;
  if (sourceMask != null &&
      sourceMask.width == decodedSource.width &&
      sourceMask.height == decodedSource.height) {
    requestMaskRgba = resizeRgbaNearest(
      sourceMask.rgba,
      sourceMask.width,
      sourceMask.height,
      requestWidth,
      requestHeight,
    );
  } else {
    requestMaskRgba = newWhiteMaskBuffer(requestWidth, requestHeight);
  }

  // 发给官方 API 的蒙版必须量化到 8px 潜空间网格 (与网页端一致)
  final quantizedMask = quantizeInpaintMaskToLatentGrid(
    RawRgbaImage(
      rgba: requestMaskRgba,
      width: requestWidth,
      height: requestHeight,
    ),
  );

  return (source: resizedRgba, mask: quantizedMask.rgba);
}
