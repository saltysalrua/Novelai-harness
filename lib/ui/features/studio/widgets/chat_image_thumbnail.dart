import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_thumbnail_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';

/// 对话图片附件缩略图：输入栏待发送预览与用户消息历史渲染共用。
/// 传入 [onRemove] 时右上角叠加关闭按钮；传入 [onTap] 时可点击 (历史消息中放大查看)。
class ChatImageThumbnail extends StatelessWidget {
  final Uint8List? bytes;

  /// 外置附件文件路径：非空时优先走 LocalFileImage，避免整张 PNG 字节常驻 RAM
  final String? filePath;

  /// 点击右上角关闭按钮移除附件 (仅输入栏待发送预览使用)
  final VoidCallback? onRemove;

  /// 点击缩略图本体 (历史消息中点开全屏大图)
  final VoidCallback? onTap;

  final double size;

  /// 可选角标文案（如 `GIF` / `VIDEO`）
  final String? badgeLabel;

  const ChatImageThumbnail({
    super.key,
    this.bytes,
    this.filePath,
    this.onRemove,
    this.onTap,
    this.size = 64,
    this.badgeLabel,
  });

  @override
  Widget build(BuildContext context) {
    final path = filePath;
    final isGif =
        badgeLabel == 'GIF' ||
        (path != null && path.toLowerCase().endsWith('.gif'));
    // 按显示尺寸解码：缩略图 64~72px 却按附件原图 (最长边 1024px) 解码
    // 会白白占用成倍纹理内存，多图消息滚动时明显卡顿；GIF 跳过 cacheWidth 保留动图帧。
    final int? thumbCacheWidth = isGif
        ? null
        : (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(
            32,
            512,
          );
    final badge = badgeLabel?.trim() ?? '';
    final Widget baseThumb = SizedBox(
      width: size,
      height: size,
      child: AppThumbnailCard(
        imageBytes: (path == null || path.isEmpty) ? bytes : null,
        imageWidget: (path != null && path.isNotEmpty)
            ? LocalFileImage(
                path: path,
                fit: BoxFit.cover,
                cacheWidth: thumbCacheWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const ChatBrokenImageFallback(
                  iconSize: 20,
                  borderRadius: BorderRadius.all(Radius.circular(AppRadius.sm)),
                ),
              )
            : null,
        radius: AppRadius.sm,
        cacheWidth: thumbCacheWidth,
        onTap: onTap,
      ),
    );
    final Widget thumb = badge.isEmpty
        ? baseThumb
        : Stack(
            children: [
              baseThumb,
              Positioned(
                left: AppSpacing.xs,
                bottom: AppSpacing.xs,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: AppChromeColors.black.withValues(
                        alpha: AppOpacity.mutedHoverStrong,
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        color: AppChromeColors.white,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
            ],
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
            child: AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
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
                    color: AppChromeColors.black87,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 12,
                    color: AppChromeColors.white,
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

/// 图片加载失败或文件缺失时的统一语义兜底容器（缩略图与聊天媒体预览共用）
class ChatBrokenImageFallback extends StatelessWidget {
  final double iconSize;
  final double? width;
  final double? height;
  final BorderRadiusGeometry? borderRadius;

  const ChatBrokenImageFallback({
    super.key,
    this.iconSize = 24,
    this.width,
    this.height,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.mutedBackground,
        borderRadius: borderRadius,
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.broken_image_outlined,
        size: iconSize,
        color: colors.textMuted,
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

/// 对话文本/代码文件附件卡片：输入栏待发送预览与用户消息气泡共用。
class ChatFileAttachmentChip extends StatelessWidget {
  final String fileName;
  final String sizeLabel;
  final VoidCallback? onRemove;
  final VoidCallback? onTap;

  const ChatFileAttachmentChip({
    super.key,
    required this.fileName,
    required this.sizeLabel,
    this.onRemove,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final card = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 112, maxWidth: 196),
      child: AppTactileSurface(
        tier: AppTactileTier.micro,
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        backgroundColor: colors.cardBackground,
        hoverColor: colors.mutedBackground.withValues(
          alpha: AppOpacity.mutedHover,
        ),
        borderColor: colors.borderDefault,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.smMd,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.description_outlined, size: 16, color: colors.primary),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    sizeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: colors.textMuted,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final remove = onRemove;
    if (remove == null) return card;

    return _PendingThumbAppear(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          card,
          Positioned(
            top: -6,
            right: -6,
            child: AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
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
                    color: AppChromeColors.black87,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 12,
                    color: AppChromeColors.white,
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
