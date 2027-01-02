import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/features/studio/view_models/inpaint/inpaint_controller.dart'
    show InpaintCompareViewMode;

/// 修复结果对比/应用浮条（桌面 + 手机共用，纯参数驱动）
class InpaintResultReviewPill extends StatelessWidget {
  final bool isReviewingResult;
  final int resultCount;
  final int activeResultIndex;
  final InpaintCompareViewMode compareViewMode;
  final bool compact;
  final bool isAiEdit;
  final bool glass;
  final VoidCallback onEnterReview;
  final VoidCallback onDismissResults;
  final VoidCallback onSelectPrevious;
  final VoidCallback onSelectNext;
  final ValueChanged<InpaintCompareViewMode> onSelectCompareMode;
  final VoidCallback onEditMask;
  final VoidCallback onAdoptAsSource;

  const InpaintResultReviewPill({
    super.key,
    required this.isReviewingResult,
    required this.resultCount,
    required this.activeResultIndex,
    required this.compareViewMode,
    required this.compact,
    required this.isAiEdit,
    required this.glass,
    required this.onEnterReview,
    required this.onDismissResults,
    required this.onSelectPrevious,
    required this.onSelectNext,
    required this.onSelectCompareMode,
    required this.onEditMask,
    required this.onAdoptAsSource,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final surface = glass
        ? AppFloatingDockSurface.glassDock
        : AppFloatingDockSurface.card;

    if (!isReviewingResult) {
      final label = resultCount > 1
          ? '${l10n.inpaintViewResult} ($resultCount)'
          : l10n.inpaintViewResult;
      return AppFloatingDock(
        key: const ValueKey('inpaint-result-resume-pill'),
        surface: surface,
        radius: AppRadius.pill,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xsSm,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppToolChip(
              key: const Key('inpaint_view_result_button'),
              icon: Icons.compare_rounded,
              label: label,
              isSelected: true,
              variant: AppToolChipVariant.tinted,
              fontSize: 11.5,
              iconSize: 14,
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
              radius: AppRadius.pill,
              onTap: onEnterReview,
            ),
            const SizedBox(width: AppSpacing.xxs),
            AppIconButton(
              key: const Key('inpaint_dismiss_results_button'),
              icon: Icons.close_rounded,
              tooltip: l10n.inpaintDiscardResults,
              size: 26,
              iconSize: 14,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              onPressed: onDismissResults,
            ),
          ],
        ),
      );
    }

    Widget modeChip({
      required Key key,
      required InpaintCompareViewMode mode,
      required String label,
    }) {
      final selected = compareViewMode == mode;
      final labelStyle = TextStyle(
        fontSize: 11.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: selected ? colors.primary : colors.textSecondary,
      );
      final lockedLabelWidth = AppIconLabel.measureMaxTextWidth(
        context,
        labels: <String>[label],
        style: labelStyle,
        maxFontWeight: FontWeight.w700,
      );
      return AppTactileSurface(
        key: key,
        tier: AppTactileTier.micro,
        hapticTier: AppHapticTier.light,
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        semanticContainer: true,
        semanticButton: true,
        semanticSelected: selected,
        onTap: () => onSelectCompareMode(mode),
        builder: (context, isHovered) => AnimatedContainer(
          duration: AppMotion.resolveDuration(context, AppMotionDurations.fast),
          curve: AppMotionCurves.smoothOut,
          height: 28,
          padding: AppPillMetrics.padding(
            height: 28.0,
            normalHorizontal: AppSpacing.xsSm,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // 保持同色相零透明起点，避免与 Colors.transparent (透明黑) 插值产生发灰闪烁
            color: selected
                ? colors.primaryTint
                : (isHovered
                      ? colors.primaryTint.withValues(
                          alpha: AppOpacity.tintSubtle,
                        )
                      : colors.primaryTint.withValues(alpha: 0)),
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: lockedLabelWidth),
            child: Text(
              label,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: labelStyle,
            ),
          ),
        ),
      );
    }

    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Container(width: 1, height: 16, color: colors.borderDefault),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scrollableControls = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (resultCount > 1) ...[
              AppIconButton(
                key: const Key('inpaint_prev_result_button'),
                icon: Icons.chevron_left_rounded,
                tooltip: l10n.inpaintPrevResult,
                size: 26,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                onPressed: onSelectPrevious,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Text(
                  '${activeResultIndex + 1}/$resultCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textSecondary,
                  ),
                ),
              ),
              AppIconButton(
                key: const Key('inpaint_next_result_button'),
                icon: Icons.chevron_right_rounded,
                tooltip: l10n.inpaintNextResult,
                size: 26,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                onPressed: onSelectNext,
              ),
              divider(),
            ],
            modeChip(
              key: const Key('inpaint_compare_original_button'),
              mode: InpaintCompareViewMode.original,
              label: l10n.inpaintCompareOriginal,
            ),
            modeChip(
              key: const Key('inpaint_compare_split_button'),
              mode: InpaintCompareViewMode.split,
              label: l10n.inpaintCompareSplit,
            ),
            modeChip(
              key: const Key('inpaint_compare_result_button'),
              mode: InpaintCompareViewMode.result,
              label: l10n.inpaintCompareResult,
            ),
            if (!compact && !isAiEdit) ...[
              divider(),
              AppToolChip(
                key: const Key('inpaint_edit_mask_button'),
                icon: Icons.brush_outlined,
                label: l10n.inpaintEditMask,
                variant: AppToolChipVariant.tinted,
                fontSize: 11.5,
                iconSize: 13.5,
                height: 28,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                ),
                radius: AppRadius.pill,
                onTap: onEditMask,
              ),
            ],
          ],
        );

        final dock = AppFloatingDock(
          key: const ValueKey('inpaint-result-review-pill'),
          surface: surface,
          radius: AppRadius.pill,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xsSm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: scrollableControls,
                ),
              ),
              divider(),
              AppActionButton(
                key: const Key('inpaint_adopt_result_button'),
                icon: Icons.check_rounded,
                label: l10n.inpaintAdoptAsSource,
                variant: AppActionButtonVariant.primary,
                iconSize: 14,
                height: 28,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                ),
                onPressed: onAdoptAsSource,
              ),
            ],
          ),
        );

        if (constraints.hasBoundedWidth) {
          return ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: dock,
          );
        }
        return dock;
      },
    );
  }
}
