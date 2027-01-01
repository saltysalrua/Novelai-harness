import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_copyable_box.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_key_value_row.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'core.containers',
  category: DevStoryCategory.core,
  title: 'Containers, Cards & Empty States',
  subtitle: 'ui/core/widgets/app_{card,collapsible,setting_tile,empty_state}*',
  icon: Icons.dashboard_outlined,
  estimatedHeight: 760,
  order: 50,
)
Widget buildCoreContainersStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperContainersShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 节点 5：卡片、阴影容器、折叠区、设置行、键值行、复制块与空状态
class DeveloperContainersShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperContainersShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperContainersShowcase> createState() =>
      _DeveloperContainersShowcaseState();
}

class _DeveloperContainersShowcaseState
    extends State<DeveloperContainersShowcase> {
  bool _selectedCard = true;
  bool _expanded = false;
  bool _settingSwitch = true;
  bool _selectableItem = true;

  @override
  void didUpdateWidget(covariant DeveloperContainersShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _selectedCard = !_selectedCard;
        _expanded = !_expanded;
        _settingSwitch = !_settingSwitch;
        _selectableItem = !_selectableItem;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'AppCard & AppSoftContainer'),
        Row(
          children: [
            Expanded(
              child: AppCard(
                isSelected: _selectedCard,
                padding: const EdgeInsets.all(AppSpacing.md),
                onTap: () => setState(() => _selectedCard = !_selectedCard),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AppCard',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _selectedCard
                            ? colors.primary
                            : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      _selectedCard ? 'Selected' : 'Default',
                      style: TextStyle(
                        fontSize: 11,
                        color: _selectedCard
                            ? colors.primary
                            : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppSoftContainer(
                padding: const EdgeInsets.all(AppSpacing.md),
                elevation: AppSurfaceElevation.surface,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AppSoftContainer',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'Elevation.surface',
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppCollapsibleSection (21-accordion)',
        ),
        AppCollapsibleSection(
          title: context.l10n.devBoardCollapsibleTitle,
          isExpanded: _expanded,
          onExpansionChanged: (v) => setState(() => _expanded = v),
          child: const Column(
            children: [
              AppKeyValueRow(
                label: 'Seed',
                value: '1844674407',
                isMonospace: true,
                copyable: true,
              ),
              AppKeyValueRow(
                label: 'Resolution',
                value: '832 × 1216',
                isMonospace: true,
                isPrimaryHighlight: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppSettingGroup, AppSettingTile & AppNestedGroup',
        ),
        AppSettingGroup(
          padding: const EdgeInsets.all(AppSpacing.xs),
          children: [
            AppGroupedRowTile(
              title: context.l10n.devBoardGroupedSettingTitle,
              leadingIcon: Icons.tune_rounded,
              showChevron: false,
              trailing: const AppBadge(
                label: 'v2',
                variant: AppBadgeVariant.neutral,
                shape: AppBadgeShape.pill,
                animate: false,
              ),
              onTap: () {},
            ),
            AppNestedGroup(
              child: AppSettingTile.switchTile(
                title: 'AppSettingTile',
                subtitle: 'Grouped switch tile',
                value: _settingSwitch,
                onChanged: (v) => setState(() => _settingSwitch = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppResponsiveGrid & AppSelectableItemCard',
        ),
        AppResponsiveGrid(
          itemCount: 2,
          minCardWidth: 160,
          maxColumns: 2,
          spacing: AppSpacing.sm,
          itemBuilder: (index, cardWidth) => AppSelectableItemCard(
            width: cardWidth,
            title: index == 0 ? 'Selectable A' : 'Selectable B',
            subtitle: index == 0 ? 'preset.core' : 'preset.extra',
            description: 'Compact selectable item card.',
            isSelected: index == 0 ? _selectableItem : !_selectableItem,
            onTap: () => setState(() => _selectableItem = !_selectableItem),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppCopyableBox'),
        const AppCopyableBox(
          title: 'Prompt Snippet',
          icon: Icons.code_rounded,
          prefixBadge: 'UC',
          content: 'lowres, bad anatomy, worst quality',
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppEmptyState'),
        AppSoftContainer(
          elevation: AppSurfaceElevation.surface,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: AppEmptyState(
            icon: Icons.inbox_outlined,
            title: context.l10n.devBoardEmptyStateTitle,
            isCompact: true,
          ),
        ),
      ],
    );
  }
}
