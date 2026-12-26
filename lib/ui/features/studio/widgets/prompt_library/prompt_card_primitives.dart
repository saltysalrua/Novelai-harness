import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';

/// 词库/待整理区共用的自然比例预览图：零留白、零裁切，缺失时静默收起。
class PromptNaturalPreviewImage extends StatefulWidget {
  final String path;
  final int decodeMaxSide;
  final bool loadImage;

  const PromptNaturalPreviewImage({
    super.key,
    required this.path,
    required this.decodeMaxSide,
    required this.loadImage,
  });

  @override
  State<PromptNaturalPreviewImage> createState() =>
      _PromptNaturalPreviewImageState();
}

class _PromptNaturalPreviewImageState extends State<PromptNaturalPreviewImage> {
  double? _aspectRatio;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _syncProbe();
  }

  @override
  void didUpdateWidget(covariant PromptNaturalPreviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _failed = false;
      _syncProbe();
    }
  }

  void _syncProbe() {
    if (PromptImageProbe.isKnownMissing(widget.path)) {
      _aspectRatio = null;
      _failed = true;
      return;
    }
    final cached = PromptImageProbe.getCachedAspectRatio(widget.path);
    if (cached != null) {
      _aspectRatio = cached;
      return;
    }
    _aspectRatio = null;
    final targetPath = widget.path;
    unawaited(
      PromptImageProbe.probeFile(targetPath).then((ratio) {
        if (!mounted || widget.path != targetPath) return;
        if (ratio == null) {
          setState(() => _failed = true);
        } else if (_aspectRatio != ratio) {
          setState(() => _aspectRatio = ratio);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const SizedBox.shrink();
    final ratio = (_aspectRatio ?? 1.0).clamp(0.45, 2.2);

    if (!widget.loadImage || _aspectRatio == null) {
      return AspectRatio(
        aspectRatio: ratio,
        child: const AppSkeletonBox(
          width: double.infinity,
          height: double.infinity,
          radius: 0,
          animate: false,
        ),
      );
    }

    return AspectRatio(
      aspectRatio: ratio,
      child: Image(
        image: localFileImageProvider(
          widget.path,
          cacheWidth: widget.decodeMaxSide,
          cacheHeight: widget.decodeMaxSide,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        alignment: Alignment.center,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return const AppSkeletonBox(
            width: double.infinity,
            height: double.infinity,
            radius: 0,
            animate: false,
          );
        },
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }
}

/// 词库/待整理区共用的无边框柔和动作胶囊 (支持图文模式与纯图标方形模式)
class PromptSoftActionPill extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String? tooltip;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool compact;
  final VoidCallback onTap;

  const PromptSoftActionPill({
    super.key,
    required this.icon,
    this.label,
    this.tooltip,
    required this.backgroundColor,
    required this.foregroundColor,
    this.compact = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseBg = Color.alphaBlend(backgroundColor, colors.cardBackground);
    final hoverBg = Color.alphaBlend(
      foregroundColor.withValues(alpha: isDark ? 0.12 : 0.08),
      baseBg,
    );
    final isIconOnly = label == null || label!.isEmpty;

    Widget pill = AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      width: isIconOnly ? 26 : null,
      height: 26,
      alignment: isIconOnly ? Alignment.center : null,
      padding: isIconOnly
          ? null
          : EdgeInsets.symmetric(horizontal: compact ? 6 : 7),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      backgroundColor: baseBg,
      hoverColor: hoverBg,
      semanticButton: true,
      child: isIconOnly
          ? Icon(icon, size: 13.5, color: foregroundColor)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: compact ? 11.5 : 12.5, color: foregroundColor),
                SizedBox(width: compact ? 2.5 : 3.5),
                Flexible(
                  child: Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 10.5 : 11,
                      fontWeight: FontWeight.w600,
                      color: foregroundColor,
                    ),
                  ),
                ),
              ],
            ),
    );

    if (tooltip != null) {
      pill = Tooltip(
        message: tooltip!,
        waitDuration: AppMotionDurations.verySlow,
        child: pill,
      );
    }
    return pill;
  }
}

/// 词库卡片紧凑无框小徽章 (系列 / 角色 / 参考图 / 关联词条)
class PromptQuietBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool compact;

  const PromptQuietBadge({
    super.key,
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      waitDuration: AppMotionDurations.verySlow,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 6,
          vertical: compact ? 1.5 : 2,
        ),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 10 : 11, color: foregroundColor),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 9.5 : 10,
                  fontWeight: FontWeight.w600,
                  color: foregroundColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 带短暂成功勾反馈的紧凑复制图标按钮
class PromptCopyIconButton extends StatefulWidget {
  final String tooltip;
  final double size;
  final double iconSize;
  final VoidCallback onCopy;

  const PromptCopyIconButton({
    super.key,
    required this.tooltip,
    this.size = 24.0,
    this.iconSize = 14.0,
    required this.onCopy,
  });

  @override
  State<PromptCopyIconButton> createState() => _PromptCopyIconButtonState();
}

class _PromptCopyIconButtonState extends State<PromptCopyIconButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  void _handleTap() {
    widget.onCopy();
    _resetTimer?.cancel();
    setState(() => _copied = true);
    _resetTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final copiedBg = Color.alphaBlend(
      colors.success.withValues(alpha: 0.14),
      colors.cardBackground,
    );
    return Tooltip(
      message: widget.tooltip,
      waitDuration: AppMotionDurations.verySlow,
      child: AppTactileSurface(
        tier: AppTactileTier.micro,
        onTap: _handleTap,
        width: widget.size,
        height: widget.size,
        alignment: Alignment.center,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        backgroundColor: _copied ? copiedBg : null,
        hoverColor: _copied ? copiedBg : colors.mutedBackground,
        semanticButton: true,
        child: AppIconSwap(
          swapKey: _copied,
          enableBlur: false,
          child: _copied
              ? AppSuccessCheck(size: widget.iconSize, color: colors.success)
              : Icon(
                  Icons.copy_outlined,
                  size: widget.iconSize,
                  color: colors.textSecondary,
                ),
        ),
      ),
    );
  }
}
