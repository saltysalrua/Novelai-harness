import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';

/// 画板浮层通用白底徽章装饰 (兼容外部调用；桌面悬浮件优先使用毛玻璃药丸)
BoxDecoration canvasBadgeDecoration([BuildContext? context]) {
  final bg = context != null
      ? context.colors.cardBackground
      : AppColorsExtension.light.cardBackground;
  final border = context != null
      ? context.colors.borderDefault
      : AppColorsExtension.light.borderDefault;
  final shadows = context != null
      ? context.shadowSubtle
      : AppShadows.subtle(AppChromeColors.black, brightness: Brightness.light);

  return BoxDecoration(
    color: bg,
    borderRadius: BorderRadius.circular(AppRadius.pill),
    border: Border.all(color: border),
    boxShadow: shadows,
  );
}

/// 左下角悬浮参数徽章：尺寸 + 种子 (种子点击复制) + 批注按钮 (L1 轻质毛玻璃胶囊)
class CanvasParamBadges extends StatelessWidget {
  final NaiGeneratedImage image;
  final StudioViewModel? viewModel;

  const CanvasParamBadges({super.key, required this.image, this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppCardResize(
      duration: AppMotionDurations.fast,
      curve: AppMotionCurves.smoothOut,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.mdLg,
              vertical: 0,
            ),
            child: SizedBox(
              height: 36,
              child: Center(
                child: Text(
                  '${image.params.width}  ×  ${image.params.height}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (!image.isImportedReference) ...[
            _SeedCopyBadge(seed: image.seed, compact: false),
            const SizedBox(width: AppSpacing.sm),
          ],
          if (viewModel != null)
            AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
              message: l10n.canvasEnterAnnotationTooltip,
              child: AppTactilePressable(
                tier: AppTactileTier.button,
                hapticTier: AppHapticTier.light,
                focusBorderRadius: BorderRadius.circular(AppRadius.pill),
                onTap: () => viewModel!.board.setAnnotatingImage(
                  true,
                  targetImageId: image.id,
                ),
                child: AppFloatingDock(
                  surface: AppFloatingDockSurface.glassPill,
                  radius: AppRadius.pill,
                  padding: EdgeInsets.zero,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_note_rounded,
                          size: 16.5,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 5),
                        AppTextSwap(
                          text: image.annotations.isEmpty
                              ? l10n.canvasAnnotate
                              : l10n.canvasAnnotateWithCount(
                                  image.annotations.length,
                                ),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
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

/// 可复用种子复制徽章：点击复制后图标平滑切换为绿色勾 (`09` + `10`)
class _SeedCopyBadge extends StatefulWidget {
  final int seed;
  final bool compact;

  const _SeedCopyBadge({required this.seed, required this.compact});

  @override
  State<_SeedCopyBadge> createState() => _SeedCopyBadgeState();
}

class _SeedCopyBadgeState extends State<_SeedCopyBadge> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  void _handleCopy() {
    copyTextWithSnackBar(
      context,
      '${widget.seed}',
      context.l10n.canvasCopiedSeed,
    );
    _resetTimer?.cancel();
    if (!_copied) {
      setState(() => _copied = true);
    }
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final iconSize = widget.compact ? 12.0 : 15.5;

    final innerRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconSwap(
          swapKey: _copied,
          child: _copied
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
        SizedBox(width: widget.compact ? 4 : 6),
        Text(
          '${widget.seed}',
          style: TextStyle(
            fontSize: widget.compact ? 11 : 12.5,
            fontFamily: AppTheme.monoFontFamily,
            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
            fontWeight: FontWeight.w600,
            color: widget.compact ? colors.textSecondary : colors.textPrimary,
          ),
        ),
      ],
    );

    if (widget.compact) {
      return AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: l10n.canvasCopySeedTooltip,
        child: AppTactilePressable(
          tier: AppTactileTier.button,
          hapticTier: AppHapticTier.light,
          focusBorderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: _handleCopy,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: colors.mutedBackground,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: innerRow,
          ),
        ),
      );
    }

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: l10n.canvasCopySeedTooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.button,
        hapticTier: AppHapticTier.light,
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: _handleCopy,
        child: AppFloatingDock(
          surface: AppFloatingDockSurface.glassPill,
          radius: AppRadius.pill,
          padding: EdgeInsets.zero,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: innerRow,
          ),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.mdLg,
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
                                  alpha: 0.28,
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
    return AppTactilePressable(
      tier: AppTactileTier.button,
      hapticTier: AppHapticTier.light,
      focusBorderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: onViewLatest,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.mdLg,
          vertical: 7,
        ),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: colors.primary.withValues(alpha: 0.5),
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
            AppTactilePressable(
              tier: AppTactileTier.micro,
              pressScale: 0.80,
              hapticTier: AppHapticTier.light,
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
