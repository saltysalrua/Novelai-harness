import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show Canvas, Paint, Rect;
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';

/// 对话图片附件上传上限 (一次最多随消息发送的图片数)
const int kMaxChatImageAttachments = 4;

/// 附件归一化后的最长边像素 (粘贴/上传的图统一缩到此上限内，控制请求体大小)
const int kChatImageMaxSide = 1024;

/// 同步解析图片文件头里的画布尺寸 (PNG / JPEG / GIF / WebP)。
///
/// 图片 Widget 异步解码完成前没有内在尺寸，宽高未知时布局高度先按 0
/// 再突然撑开，滚动历史消息会一跳一跳；用本函数在 build 阶段同步读出
/// 宽高后以 AspectRatio 预留空间即可彻底消除跳动。解析失败 (格式不支持
/// 或数据损坏) 返回 null，调用方回退到不预留布局的旧行为。
({int width, int height})? probeImageHeaderSize(Uint8List bytes) =>
    parseImageHeaderDimensions(bytes);

/// 把剪贴板/文件选择得到的原始图片字节 (PNG/JPEG/BMP 等) 归一化为
/// Chat 附件：最长边超过 [kChatImageMaxSide] 时等比缩小，统一重编码为 PNG，
/// 返回 base64 形态的 [AgentMessageImage]；解码失败返回 null。
Future<AgentMessageImage?> processImageAttachment(Uint8List rawBytes) async {
  if (rawBytes.isEmpty) return null;
  if (probeImageHeaderSize(rawBytes) != null) {
    final compressed = await compressVisionImage(
      rawBytes,
      maxSide: kChatImageMaxSide,
    );
    if (compressed.bytes.isNotEmpty) {
      return AgentMessageImage.fromBytesAsync(
        bytes: compressed.bytes,
        mimeType: compressed.mimeType,
      );
    }
  }
  ui.Codec? codec;
  ui.Image? source;
  ui.Picture? picture;
  ui.Image? target;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rawBytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (intrinsicWidth, intrinsicHeight) {
        final longest = intrinsicWidth > intrinsicHeight
            ? intrinsicWidth
            : intrinsicHeight;
        if (longest <= kChatImageMaxSide || longest <= 0) {
          return ui.TargetImageSize(
            width: intrinsicWidth,
            height: intrinsicHeight,
          );
        }
        final scale = kChatImageMaxSide / longest;
        return ui.TargetImageSize(
          width: (intrinsicWidth * scale).round().clamp(1, kChatImageMaxSide),
          height: (intrinsicHeight * scale).round().clamp(1, kChatImageMaxSide),
        );
      },
    );
    final frame = await codec.getNextFrame();
    source = frame.image;

    target = source;
    final srcW = source.width;
    final srcH = source.height;
    final longestSide = srcW > srcH ? srcW : srcH;
    if (longestSide > kChatImageMaxSide) {
      final scale = kChatImageMaxSide / longestSide;
      final newW = (srcW * scale).round().clamp(1, kChatImageMaxSide);
      final newH = (srcH * scale).round().clamp(1, kChatImageMaxSide);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        source,
        Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        Rect.fromLTWH(0, 0, newW.toDouble(), newH.toDouble()),
        Paint()..filterQuality = ui.FilterQuality.medium,
      );
      picture = recorder.endRecording();
      target = await picture.toImage(newW, newH);
    }

    final data = await target.toByteData(format: ui.ImageByteFormat.png);
    final pngBytes = data?.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (pngBytes == null || pngBytes.isEmpty) return null;
    final compressed = await compressVisionImage(
      pngBytes,
      maxSide: kChatImageMaxSide,
    );
    return await AgentMessageImage.fromBytesAsync(
      bytes: compressed.bytes,
      mimeType: compressed.mimeType,
    );
  } catch (_) {
    return null;
  } finally {
    if (target != null && !identical(target, source)) {
      target.dispose();
    }
    picture?.dispose();
    source?.dispose();
    codec?.dispose();
  }
}
