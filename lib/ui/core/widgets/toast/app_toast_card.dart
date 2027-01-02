part of '../app_toast.dart';

/// 统一的轻量化 Toast / Banner 卡片外观组件
class AppToastCard extends StatelessWidget {
  /// 主提示文案
  final String message;

  /// 可选标题 (多用于堆叠横幅)
  final String? title;

  /// 语义色调，默认 [AppToastTone.info]
  final AppToastTone tone;

  /// 自定义图标；为空时按 [tone] 自动选取
  final IconData? icon;

  /// 自定义图标强调色；为空时按 [tone] 自动选取
  final Color? accentColorOverride;

  /// 可选右侧操作按钮文案
  final String? actionLabel;

  /// 操作按钮回调
  final VoidCallback? onAction;

  /// 关闭按钮回调；非空时显示关闭按钮
  final VoidCallback? onDismiss;

  /// 最大宽度限制
  final double maxWidth;

  /// 可选底部 2px 线性倒计时进度 (`0.0..1.0`，非空时显示)
  final double? countdownProgress;

  /// 可选底部 2px 线性倒计时动画驱动器（独立重绘，避免每帧重建整张卡片）
  final Animation<double>? countdownListenable;

  const AppToastCard({
    super.key,
    required this.message,
    this.title,
    this.tone = AppToastTone.info,
    this.icon,
    this.accentColorOverride,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.maxWidth = 420,
    this.countdownProgress,
    this.countdownListenable,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (Color defaultAccent, IconData defaultIcon) = switch (tone) {
      AppToastTone.info => (colors.info, Icons.info_outline_rounded),
      AppToastTone.success => (
        colors.success,
        Icons.check_circle_outline_rounded,
      ),
      AppToastTone.warning => (colors.warning, Icons.warning_amber_rounded),
      AppToastTone.error => (colors.error, Icons.error_outline_rounded),
    };
    final accentColor = accentColorOverride ?? defaultAccent;

    final hasCountdown =
        countdownListenable != null || countdownProgress != null;
    final rowContent = Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm + 2,
        AppSpacing.md,
        hasCountdown ? AppSpacing.sm + 3 : AppSpacing.sm + 2,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: title != null
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(top: title != null ? 1 : 0),
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: AppOpacity.tintMedium),
                borderRadius: BorderRadius.circular(AppRadius.sm + 2),
              ),
              child: Icon(icon ?? defaultIcon, size: 15, color: accentColor),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null && title!.isNotEmpty) ...[
                  Text(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                ],
                Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: title != null
                        ? colors.textSecondary
                        : colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: AppSpacing.sm),
            AppTactileSurface(
              tier: AppTactileTier.button,
              hapticTier: AppHapticTier.light,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              hoverColor: colors.primary.withValues(
                alpha: AppOpacity.tintMedium,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              semanticContainer: true,
              semanticButton: true,
              semanticLabel: actionLabel,
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ),
          ],
          if (onDismiss != null) ...[
            const SizedBox(width: AppSpacing.xs),
            AppIconButton(
              icon: Icons.close_rounded,
              variant: AppIconButtonVariant.ghost,
              size: 24,
              iconSize: 15,
              iconColor: colors.textMuted,
              semanticsLabel: context.maybeL10n?.close ?? 'Close',
              onPressed: onDismiss,
            ),
          ],
        ],
      ),
    );

    return Semantics(
      liveRegion: true,
      container: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Material(
          color: Colors.transparent,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: colors.borderDefault),
              boxShadow: context.shadowElevated,
            ),
            child: !hasCountdown
                ? rowContent
                : Stack(
                    children: [
                      rowContent,
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 2,
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: countdownListenable != null
                                ? AnimatedBuilder(
                                    animation: countdownListenable!,
                                    builder: (context, child) {
                                      final progress = countdownListenable!
                                          .value
                                          .clamp(0.0, 1.0);
                                      return Transform(
                                        alignment: Alignment.centerLeft,
                                        transform: Matrix4.diagonal3Values(
                                          progress,
                                          1.0,
                                          1.0,
                                        ),
                                        child: child,
                                      );
                                    },
                                    child: ColoredBox(
                                      color: accentColor.withValues(
                                        alpha: AppOpacity.mutedHoverStrong,
                                      ),
                                    ),
                                  )
                                : Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: countdownProgress!.clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      child: ColoredBox(
                                        color: accentColor.withValues(
                                          alpha: AppOpacity.mutedHoverStrong,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
