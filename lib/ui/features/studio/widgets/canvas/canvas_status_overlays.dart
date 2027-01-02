import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_copy_feedback_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';

/// 左下角一体化悬浮参数状态条：尺寸 | 种子 (点击复制) | 批注入口 (L1 轻质毛玻璃条)
class CanvasParamBadges extends StatelessWidget {
  final NaiGeneratedImage image;
  final StudioViewModel? viewModel;

  const CanvasParamBadges({super.key, required this.image, this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasSeed = !image.isImportedReference;
    final hasAnnotate = viewModel != null;

    Widget segmentDivider() => Container(
      width: 1,
      height: 14,
      color: colors.borderDefault.withValues(alpha: AppOpacity.borderActive),
    );

    return AppCardResize(
      duration: AppMotionDurations.fast,
      curve: AppMotionCurves.smoothOut,
      alignment: Alignment.centerLeft,
      child: AppFloatingDock(
        surface: AppFloatingDockSurface.glassPill,
        radius: AppRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: SizedBox(
          height: 36,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                ),
                child: Text(
                  '${image.params.width} × ${image.params.height}',
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (hasSeed) ...[
                segmentDivider(),
                _SeedCopySegment(seed: image.seed),
              ],
              if (hasAnnotate) ...[
                segmentDivider(),
                AppTooltip(
                  triggerMode: TooltipTriggerMode.longPress,
                  message: l10n.canvasEnterAnnotationTooltip,
                  child: AppTactileSurface(
                    tier: AppTactileTier.micro,
                    hapticTier: AppHapticTier.light,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    hoverColor: colors.mutedBackground.withValues(
                      alpha: AppOpacity.mutedHover,
                    ),
                    padding: AppPillMetrics.paddingForContent(
                      fontSize: 12.0,
                      vertical: AppSpacing.xsSm,
                      normalHorizontal: AppSpacing.sm,
                      leadingIconSize: 16.0,
                    ),
                    semanticButton: true,
                    onTap: () => viewModel!.board.setAnnotatingImage(
                      true,
                      targetImageId: image.id,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_note_rounded,
                          size: 16,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        AppTextSwap(
                          text: image.annotations.isEmpty
                              ? l10n.canvasAnnotate
                              : l10n.canvasAnnotateWithCount(
                                  image.annotations.length,
                                ),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 一体化状态条内嵌种子复制段：点击复制后图标平滑切换为绿色勾 (`09` + `10`)
class _SeedCopySegment extends StatefulWidget {
  final int seed;

  const _SeedCopySegment({required this.seed});

  @override
  State<_SeedCopySegment> createState() => _SeedCopySegmentState();
}

class _SeedCopySegmentState extends State<_SeedCopySegment>
    with AppCopyFeedbackMixin<_SeedCopySegment> {
  void _handleCopy() {
    copyTextWithSnackBar(
      context,
      '${widget.seed}',
      context.l10n.canvasCopiedSeed,
    );
    triggerCopyFeedback();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    const iconSize = 14.5;

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: l10n.canvasCopySeedTooltip,
      child: AppTactileSurface(
        tier: AppTactileTier.micro,
        hapticTier: AppHapticTier.light,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        hoverColor: colors.mutedBackground.withValues(
          alpha: AppOpacity.mutedHover,
        ),
        padding: AppPillMetrics.paddingForContent(
          fontSize: 12.0,
          vertical: AppSpacing.xsSm,
          normalHorizontal: AppSpacing.sm,
          leadingIconSize: iconSize,
        ),
        semanticButton: true,
        onTap: _handleCopy,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIconSwap(
              swapKey: isCopied,
              child: isCopied
                  ? AppSuccessCheck(
                      key: const ValueKey<String>('seed-copied'),
                      size: iconSize,
                      color: colors.success,
                    )
                  : Icon(
                      Icons.eco_rounded,
                      key: const ValueKey<String>('seed-icon'),
                      size: iconSize,
                      color: colors.primary,
                    ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              '${widget.seed}',
              style: TextStyle(
                fontSize: 12,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右下角手动保存按钮 (自动保存关闭且当前图为未保存缓存图时展示，L1 毛玻璃胶囊)
class CanvasSaveButton extends StatelessWidget {
  final StudioViewModel viewModel;

  const CanvasSaveButton({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return ValueListenableBuilder<Set<String>>(
      valueListenable: viewModel.canvas.savingImageIdsNotifier,
      builder: (context, saving, _) {
        final busy = saving.contains(viewModel.canvas.selectedImage?.id);
        return AppTooltip(
          triggerMode: TooltipTriggerMode.longPress,
          message: l10n.canvasSaveButtonTooltip,
          child: AppTactilePressable(
            tier: AppTactileTier.button,
            hapticTier: AppHapticTier.light,
            focusBorderRadius: BorderRadius.circular(AppRadius.pill),
            enabled: !busy,
            onTap: busy
                ? null
                : () => saveOrExportSelectedCanvasImage(context, viewModel),
            child: AppFloatingDock(
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: EdgeInsets.zero,
              child: Container(
                height: 36,
                padding: AppPillMetrics.padding(
                  height: 36.0,
                  normalHorizontal: AppSpacing.smMd,
                  leadingIconSize: 16.5,
                ),
                child: AppIconLabel(
                  leading: AppIconSwap(
                    swapKey: busy,
                    duration: AppMotionDurations.fast,
                    enableBlur: false,
                    child: busy
                        ? SizedBox.square(
                            key: const ValueKey<String>('canvas-save-loading'),
                            dimension: 16.5,
                            child: Center(
                              child: AppMatrixDotLoader(
                                variant: AppMatrixDotVariant.orbit,
                                rounded: true,
                                dotSize: (16.5 * 0.15).clamp(1.2, 3.0),
                                gap: (16.5 * 0.10).clamp(0.8, 2.0),
                                activeColor: colors.primary,
                                baseColor: colors.primary.withValues(
                                  alpha: AppOpacity.borderSubtle,
                                ),
                              ),
                            ),
                          )
                        : Icon(
                            Icons.save_rounded,
                            key: const ValueKey<String>('canvas-save-icon'),
                            size: 16.5,
                            color: colors.primary,
                          ),
                  ),
                  label: l10n.canvasSaveImage,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 顶部浮动提示：有新图片生成且用户正在浏览历史时显示，点击回到最新
class UnseenLatestBanner extends StatelessWidget {
  final VoidCallback onViewLatest;
  final VoidCallback onDismiss;

  const UnseenLatestBanner({
    super.key,
    required this.onViewLatest,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      hapticTier: AppHapticTier.light,
      focusBorderRadius: BorderRadius.circular(AppRadius.pill),
      semanticContainer: true,
      semanticButton: true,
      onTap: onViewLatest,
      builder: (context, isHovered) => AnimatedContainer(
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        curve: AppMotionCurves.smoothOut,
        padding: AppPillMetrics.paddingForContent(
          fontSize: 12.0,
          vertical: 7.0,
          normalHorizontal: AppSpacing.smMd,
          leadingIconSize: 20.0,
          trailingIconSize: 24.0,
          clampIconToNormal: false,
        ),
        decoration: BoxDecoration(
          color: isHovered
              ? context.controlHoverOver(colors.cardBackground)
              : colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: colors.primary.withValues(alpha: AppOpacity.half),
            width: 1.2,
          ),
          boxShadow: context.isDarkMode
              ? context.shadowElevated
              : AppShadows.accentFloating(
                  colors.primary,
                  scale: colors.shadowScale,
                ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: colors.primaryTint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.arrow_upward_rounded,
                size: 13,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              context.l10n.canvasUnseenLatestBanner,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.xsSm),
            AppMinHitTarget(
              minWidth: 24.0,
              minHeight: 24.0,
              child: AppTactilePressable(
                tier: AppTactileTier.micro,
                pressScale: 0.80,
                hapticTier: AppHapticTier.light,
                focusBorderRadius: BorderRadius.circular(AppRadius.pill),
                semanticButton: true,
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xxs),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右上角浮动 History 展开按键 (仅在侧边栏收回状态时显示，L2 正圆形单图标原子动作)
class HistoryToggleButton extends StatelessWidget {
  final VoidCallback onTap;

  const HistoryToggleButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      key: const Key('canvas_open_history_button'),
      icon: Icons.history_rounded,
      size: 36,
      iconSize: 19,
      radius: AppRadius.pill,
      variant: AppIconButtonVariant.glass,
      tooltip: context.l10n.canvasOpenHistoryTooltip,
      onPressed: () {
        AppTooltipCoordinator.dismissAll();
        onTap();
      },
    );
  }
}

/// 画板空状态占位 (无历史图且未在生成时展示)
class CanvasEmptyState extends StatelessWidget {
  final StudioViewModel? viewModel;

  const CanvasEmptyState({super.key, this.viewModel});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppEmptyState(
      icon: Icons.palette_outlined,
      title: l10n.canvasEmptyTitle,
      description: l10n.canvasEmptyDescription,
      iconSize: 54,
      actionLabel: viewModel != null ? l10n.canvasActionReadMetadata : null,
      actionIcon: viewModel != null ? Icons.image_search_outlined : null,
      onActionPressed: viewModel != null
          ? () => pickAndInspectImageMetadata(context, viewModel!)
          : null,
    );
  }
}
