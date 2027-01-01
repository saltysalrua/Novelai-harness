import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'core.navigation',
  category: DevStoryCategory.core,
  title: 'Segmented Controls & Page Stack',
  subtitle: 'ui/core/widgets/app_{segmented,nav_tile,page_stack}*',
  icon: Icons.view_carousel_outlined,
  estimatedHeight: 680,
  order: 40,
)
Widget buildCoreNavigationStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperNavigationShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 节点 4：分段控制器、滑块轨道与切页堆栈动效
class DeveloperNavigationShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperNavigationShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperNavigationShowcase> createState() =>
      _DeveloperNavigationShowcaseState();
}

class _DeveloperNavigationShowcaseState
    extends State<DeveloperNavigationShowcase> {
  int _pillSolid = 0;
  int _pillSoft = 1;
  int _pillUnderline = 0;
  int _cardSeg = 0;
  int _formSeg = 1;
  int _optionCard = 0;
  int _slidingIndex = 0;
  int _stackIndex = 0;

  @override
  void didUpdateWidget(covariant DeveloperNavigationShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _pillSolid = (_pillSolid + 1) % 3;
        _pillSoft = (_pillSoft + 1) % 3;
        _pillUnderline = (_pillUnderline + 1) % 3;
        _cardSeg = (_cardSeg + 1) % 3;
        _formSeg = (_formSeg + 1) % 3;
        _optionCard = (_optionCard + 1) % 2;
        _slidingIndex = (_slidingIndex + 1) % 3;
        _stackIndex = (_stackIndex + 1) % 3;
      });
    }
  }

  static const List<AppSegmentedItem<int>> _demoItems = [
    AppSegmentedItem(value: 0, label: 'Alpha', icon: Icons.layers_outlined),
    AppSegmentedItem(value: 1, label: 'Beta', icon: Icons.palette_outlined),
    AppSegmentedItem(value: 2, label: 'Gamma', icon: Icons.tune_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'AppSegmentedPillBar (Solid / Soft / Underline)',
        ),
        AppSegmentedPillBar<int>(
          items: _demoItems,
          selectedValue: _pillSolid,
          variant: AppPillVariant.solid,
          onValueChanged: (v) => setState(() => _pillSolid = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSegmentedPillBar<int>(
          items: _demoItems,
          selectedValue: _pillSoft,
          variant: AppPillVariant.soft,
          onValueChanged: (v) => setState(() => _pillSoft = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSegmentedPillBar<int>(
          items: _demoItems,
          selectedValue: _pillUnderline,
          variant: AppPillVariant.underline,
          onValueChanged: (v) => setState(() => _pillUnderline = v),
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(
          title: 'AppSegmentedCardBar & AppFormSegmentedControl',
        ),
        AppSegmentedCardBar<int>(
          items: _demoItems,
          selectedValue: _cardSeg,
          highlightSelectedIcon: true,
          expand: true,
          onValueChanged: (v) => setState(() => _cardSeg = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppFormSegmentedControl<int>(
          selectedValue: _formSeg,
          items: [
            AppSegmentedItem(
              value: 0,
              label: context.l10n.devBoardSegmentSystem,
            ),
            AppSegmentedItem(
              value: 1,
              label: context.l10n.devBoardSegmentLight,
            ),
            AppSegmentedItem(value: 2, label: context.l10n.devBoardSegmentDark),
          ],
          onValueChanged: (v) => setState(() => _formSeg = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppOptionCard & AppSlidingSelectionBar',
        ),
        Row(
          children: [
            Expanded(
              child: AppOptionCard<int>(
                value: 0,
                isSelected: _optionCard == 0,
                title: 'Standard',
                subtitle: 'Balanced speed',
                icon: Icons.bolt_outlined,
                onSelected: (v) => setState(() => _optionCard = v),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppOptionCard<int>(
                value: 1,
                isSelected: _optionCard == 1,
                title: 'Quality',
                subtitle: 'Higher detail',
                icon: Icons.high_quality_outlined,
                onSelected: (v) => setState(() => _optionCard = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          padding: const EdgeInsets.all(AppSpacing.xxs),
          decoration: BoxDecoration(
            color: colors.mutedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
            boxShadow: context.shadowControl,
          ),
          child: AppSlidingSelectionBar(
            selectedIndex: _slidingIndex,
            expand: true,
            indicatorDecorationBuilder: (ctx, _) => BoxDecoration(
              color: ctx.colors.primary,
              borderRadius: BorderRadius.circular(AppRadius.smMd),
            ),
            children: [
              for (var i = 0; i < 3; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _slidingIndex = i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xsSm,
                    ),
                    child: Center(
                      child: Text(
                        'Tab ${i + 1}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: _slidingIndex == i
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _slidingIndex == i
                              ? colors.onPrimary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        DeveloperSectionLabel(
          title: 'AppPageStack & AppPageSideBySide',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconButton(
                icon: Icons.chevron_left_rounded,
                tooltip: context.l10n.devBoardPrevPage,
                size: 24,
                variant: AppIconButtonVariant.outlined,
                onPressed: () =>
                    setState(() => _stackIndex = (_stackIndex + 2) % 3),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.chevron_right_rounded,
                tooltip: context.l10n.devBoardNextPage,
                size: 24,
                variant: AppIconButtonVariant.outlined,
                onPressed: () =>
                    setState(() => _stackIndex = (_stackIndex + 1) % 3),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 76,
          child: AppPageStack(
            index: _stackIndex,
            itemCount: 3,
            itemBuilder: (context, index) {
              final accent = switch (index) {
                0 => colors.primary,
                1 => colors.success,
                _ => colors.warning,
              };
              return Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: context.tintSurface(
                    accent,
                    alpha: AppOpacity.tintSubtle,
                    surface: colors.cardBackground,
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: context.showSurfaceBorders
                      ? Border.all(
                          color: accent.withValues(
                            alpha: AppOpacity.borderSubtle,
                          ),
                        )
                      : null,
                ),
                child: Row(
                  children: [
                    AppBadge(
                      label: 'Page ${index + 1}',
                      shape: AppBadgeShape.pill,
                      customBackgroundColor: accent.withValues(
                        alpha: AppOpacity.tintMedium,
                      ),
                      customForegroundColor: accent,
                      animate: false,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppPageSideBySide(
                        index: _stackIndex,
                        child: Text(
                          context.l10n.devBoardDirectionalSlideItem(index + 1),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
