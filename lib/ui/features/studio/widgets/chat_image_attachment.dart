import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_thumbnail_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 对话图片附件上传上限 (一次最多随消息发送的图片数)
const int kMaxChatImageAttachments = 4;

/// 附件归一化后的最长边像素 (粘贴/上传的图统一缩到此上限内，控制请求体大小)
const int kChatImageMaxSide = 1024;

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

/// 同步解析图片文件头里的画布尺寸 (PNG / JPEG / GIF / WebP)。
///
/// 图片 Widget 异步解码完成前没有内在尺寸，宽高未知时布局高度先按 0
/// 再突然撑开，滚动历史消息会一跳一跳；用本函数在 build 阶段同步读出
/// 宽高后以 AspectRatio 预留空间即可彻底消除跳动。解析失败 (格式不支持
/// 或数据损坏) 返回 null，调用方回退到不预留布局的旧行为。
({int width, int height})? probeImageHeaderSize(Uint8List bytes) =>
    parseImageHeaderDimensions(bytes);

/// 对话图片附件缩略图：输入栏待发送预览与用户消息历史渲染共用。
/// 传入 [onRemove] 时右上角叠加关闭按钮；传入 [onTap] 时可点击 (历史消息中放大查看)。
class ChatImageThumbnail extends StatelessWidget {
  final Uint8List? bytes;

  /// 外置附件文件路径：非空时优先走 Image.file，避免整张 PNG 字节常驻 RAM
  final String? filePath;

  /// 点击右上角关闭按钮移除附件 (仅输入栏待发送预览使用)
  final VoidCallback? onRemove;

  /// 点击缩略图本体 (历史消息中点开全屏大图)
  final VoidCallback? onTap;

  final double size;

  const ChatImageThumbnail({
    super.key,
    this.bytes,
    this.filePath,
    this.onRemove,
    this.onTap,
    this.size = 64,
  });

  @override
  Widget build(BuildContext context) {
    // 按显示尺寸解码：缩略图 64~72px 却按附件原图 (最长边 1024px) 解码
    // 会白白占用成倍纹理内存，多图消息滚动时明显卡顿
    final thumbCacheWidth = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(32, 512);
    final path = filePath;
    final Widget thumb = SizedBox(
      width: size,
      height: size,
      child: AppThumbnailCard(
        imageBytes: (path == null || path.isEmpty) ? bytes : null,
        imageWidget: (path != null && path.isNotEmpty)
            ? Image.file(
                File(path),
                fit: BoxFit.cover,
                cacheWidth: thumbCacheWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              )
            : null,
        radius: AppRadius.sm,
        cacheWidth: thumbCacheWidth,
        onTap: onTap,
      ),
    );
    final remove = onRemove;
    if (remove == null) return thumb;

    return _PendingThumbAppear(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          thumb,
          Positioned(
            top: -6,
            right: -6,
            child: Tooltip(
              message: context.l10n.chatRemoveAttachmentTooltip,
              child: AppHoverLift(
                lift: -1.5,
                hoverScale: 1.08,
                duration: AppMotionDurations.quick,
                onTap: remove,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: Colors.black87,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 12,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 待发送附件缩略图入场轻弹缩放+淡入；完成后自动卸载 Opacity/Transform。
class _PendingThumbAppear extends StatefulWidget {
  final Widget child;

  const _PendingThumbAppear({required this.child});

  @override
  State<_PendingThumbAppear> createState() => _PendingThumbAppearState();
}

class _PendingThumbAppearState extends State<_PendingThumbAppear>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && !_completed) {
        setState(() => _completed = true);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_completed) return;
    if (AppMotion.shouldReduceMotion(context)) {
      _controller.value = 1.0;
      _completed = true;
    } else if (!_controller.isAnimating && _controller.value == 0.0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) return widget.child;
    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (context, child) {
        final t = _curved.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
        );
      },
    );
  }
}
