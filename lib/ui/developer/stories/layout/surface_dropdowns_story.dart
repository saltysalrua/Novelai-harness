import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'layout.surface_dropdowns',
  category: DevStoryCategory.layout,
  title: 'Surface Tones, Dropdowns & Popovers',
  subtitle:
      'ui/core/widgets/app_{surface_tone_scope,dropdown,popover_list_view}*',
  icon: Icons.palette_outlined,
  estimatedHeight: 760,
  order: 40,
)
Widget buildLayoutSurfaceDropdownsStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperSurfaceDropdownsShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 扩展原子节点 4：AppSurfaceToneScope 对比矩阵、全部 6 种 AppDropdownVariant 与 AppPopoverListView
class DeveloperSurfaceDropdownsShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperSurfaceDropdownsShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperSurfaceDropdownsShowcase> createState() =>
      _DeveloperSurfaceDropdownsShowcaseState();
}

class _DeveloperSurfaceDropdownsShowcaseState
    extends State<DeveloperSurfaceDropdownsShowcase> {
  final TextEditingController _cardSearch = TextEditingController();
  final TextEditingController _elevatedSearch = TextEditingController();
  String _toneCardValue = 'euler';
  String _toneElevatedValue = 'euler';
  String _variantValue = 'euler';
  String _searchableValue = 'k_euler_ancestral';
  int _popoverMode = 0;

  static const List<AppDropdownItem<String>> _shortItems = [
    AppDropdownItem(value: 'euler', label: 'Euler'),
    AppDropdownItem(value: 'dpmpp', label: 'DPM++'),
    AppDropdownItem(value: 'ddim', label: 'DDIM'),
  ];

  static const List<AppDropdownItem<String>> _searchableItems = [
    AppDropdownItem(value: 'k_euler_ancestral', label: 'Euler Ancestral'),
    AppDropdownItem(value: 'k_euler', label: 'Euler'),
    AppDropdownItem(value: 'k_dpmpp_2s_ancestral', label: 'DPM++ 2S Ancestral'),
    AppDropdownItem(value: 'k_dpmpp_2m', label: 'DPM++ 2M'),
    AppDropdownItem(value: 'k_dpmpp_2m_sde', label: 'DPM++ 2M SDE'),
    AppDropdownItem(value: 'k_dpmpp_sde', label: 'DPM++ SDE'),
    AppDropdownItem(value: 'ddim_v3', label: 'DDIM v3'),
    AppDropdownItem(value: 'uni_pc', label: 'UniPC'),
    AppDropdownItem(value: 'lcm', label: 'LCM'),
  ];

  @override
  void didUpdateWidget(covariant DeveloperSurfaceDropdownsShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _variantValue = _variantValue == 'euler'
            ? 'dpmpp'
            : (_variantValue == 'dpmpp' ? 'ddim' : 'euler');
        _popoverMode = (_popoverMode + 1) % 3;
      });
    }
  }

  @override
  void dispose() {
    _cardSearch.dispose();
    _elevatedSearch.dispose();
    super.dispose();
  }

  Future<void> _openAnchoredPopoverDemo(BuildContext anchorContext) async {
    final l10n = context.l10n;
    final options = <({IconData icon, String label})>[
      (
        icon: Icons.analytics_outlined,
        label: l10n.devBoardAnchoredPopoverOptionInspect,
      ),
      (
        icon: Icons.copy_all_rounded,
        label: l10n.devBoardAnchoredPopoverOptionDuplicate,
      ),
      (
        icon: Icons.restart_alt_rounded,
        label: l10n.devBoardAnchoredPopoverOptionReset,
      ),
    ];
    final picked = await showAnchoredPopover<String>(
      context: anchorContext,
      preferAbove: false,
      minWidth: 210,
      maxWidth: 256,
      maxHeight: 220,
      builder: (popoverCtx) {
        final popoverColors = popoverCtx.colors;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Text(
                  l10n.devBoardAnchoredPopoverHeader,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: popoverColors.textMuted,
                  ),
                ),
              ),
              for (final opt in options)
                InkWell(
                  onTap: () => Navigator.of(popoverCtx).pop(opt.label),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xsSm,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          opt.icon,
                          size: 14,
                          color: popoverColors.textSecondary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 12,
                              color: popoverColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
    if (!mounted || picked == null) return;
    showAppToast(context, message: picked, tone: AppToastTone.info);
  }

  Widget _buildToneColumn({
    required BuildContext context,
    required AppSurfaceTone tone,
    required String title,
    required TextEditingController searchController,
    required String dropdownValue,
    required ValueChanged<String> onDropdownChanged,
  }) {
    final colors = context.colors;
    return Expanded(
      child: AppSurfaceToneScope(
        tone: tone,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: tone == AppSurfaceTone.elevated
                ? colors.elevatedBackground
                : colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: AppTheme.monoStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: AppActionButton(
                      label: 'Tonal',
                      variant: AppActionButtonVariant.tonal,
                      onPressed: () {},
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.tune_rounded,
                    size: 30,
                    variant: AppIconButtonVariant.outlined,
                    tooltip: title,
                    onPressed: () {},
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              AppSearchField(controller: searchController, hintText: 'Filter…'),
              const SizedBox(height: AppSpacing.xs),
              AppDropdown<String>(
                value: dropdownValue,
                variant: AppDropdownVariant.compact,
                items: _shortItems,
                onChanged: onDropdownChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final useFixedExtent = _popoverMode == 0;
    final itemCount = _popoverMode == 1 ? 3 : 8;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'AppSurfaceToneScope (card vs elevated)',
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildToneColumn(
              context: context,
              tone: AppSurfaceTone.card,
              title: 'tone: card',
              searchController: _cardSearch,
              dropdownValue: _toneCardValue,
              onDropdownChanged: (v) => setState(() => _toneCardValue = v),
            ),
            const SizedBox(width: AppSpacing.sm),
            _buildToneColumn(
              context: context,
              tone: AppSurfaceTone.elevated,
              title: 'tone: elevated',
              searchController: _elevatedSearch,
              dropdownValue: _toneElevatedValue,
              onDropdownChanged: (v) => setState(() => _toneElevatedValue = v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppDropdownVariant (all 6) & Searchable',
        ),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final variant in AppDropdownVariant.values)
              AppDropdown<String>(
                value: _variantValue,
                variant: variant,
                width: 118,
                items: [
                  for (final item in _shortItems)
                    AppDropdownItem(
                      value: item.value,
                      label: '${variant.name}:${item.label}',
                    ),
                ],
                onChanged: (v) => setState(() => _variantValue = v),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AppDropdown<String>(
          value: _searchableValue,
          variant: AppDropdownVariant.standard,
          items: _searchableItems,
          onChanged: (v) => setState(() => _searchableValue = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppPopoverListView (fixed vs shrinkWrapThreshold)',
        ),
        AppSegmentedPillBar<int>(
          selectedValue: _popoverMode,
          variant: AppPillVariant.soft,
          scrollable: true,
          items: const [
            AppSegmentedItem(value: 0, label: 'Fixed 32px'),
            AppSegmentedItem(value: 1, label: 'Var (3≤4)'),
            AppSegmentedItem(value: 2, label: 'Var (8>4)'),
          ],
          onValueChanged: (v) => setState(() => _popoverMode = v),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        Container(
          constraints: const BoxConstraints(maxHeight: 112),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: AppPopoverListView(
            itemCount: itemCount,
            itemExtent: useFixedExtent ? 32.0 : null,
            shrinkWrapThreshold: 4,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      useFixedExtent
                          ? 'Fixed Row #${index + 1}'
                          : 'Variable Row #${index + 1}${index.isOdd ? "\nSecond line preview" : ""}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    useFixedExtent ? '32px' : 'auto',
                    style: AppTheme.monoStyle(
                      fontSize: 10,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: context.l10n.devBoardAnchoredPopoverDemo,
          trailing: Builder(
            builder: (anchorCtx) => AppActionButton(
              label: context.l10n.devBoardAnchoredPopoverTrigger,
              icon: Icons.open_in_new_rounded,
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openAnchoredPopoverDemo(anchorCtx)),
            ),
          ),
        ),
      ],
    );
  }
}
