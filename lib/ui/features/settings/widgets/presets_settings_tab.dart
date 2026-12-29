import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/preset_transfer_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_copy_feedback_mixin.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/settings/widgets/shared/settings_master_rail.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_editor_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_settings_actions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_editor_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

part 'presets/presets_params_section.dart';
part 'presets/presets_profile_section.dart';
part 'presets/presets_settings_actions.dart';
part 'presets/presets_settings_draft.dart';
part 'presets/presets_skills_tools_section.dart';

/// Presets 页：预设选择、系统提示词、技能库与工具权限管理
class PresetsSettingsTab extends StatefulWidget {
  final StudioViewModel viewModel;
  final PresetsSettingsDraft draft;
  final SettingsController? controller;
  final VoidCallback? onOpenExtensionsTab;
  final double topPadding;

  const PresetsSettingsTab({
    super.key,
    required this.viewModel,
    required this.draft,
    this.controller,
    this.onOpenExtensionsTab,
    this.topPadding = 16,
  });

  @override
  State<PresetsSettingsTab> createState() => _PresetsSettingsTabState();
}

enum _SkillImportSource { file, folder, paste }

class _PresetsSettingsTabState extends State<PresetsSettingsTab>
    with AppCopyFeedbackMixin {
  PresetsSettingsDraft get _draft => widget.draft;
  late final SmoothWheelScrollController _scrollController;
  final TextEditingController _skillSearchController = TextEditingController();
  final TextEditingController _toolSearchController = TextEditingController();
  final ValueNotifier<String> _skillSearchQueryNotifier = ValueNotifier<String>(
    '',
  );
  final ValueNotifier<String> _toolSearchQueryNotifier = ValueNotifier<String>(
    '',
  );

  @override
  void initState() {
    super.initState();
    _scrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _skillSearchController.dispose();
    _toolSearchController.dispose();
    _skillSearchQueryNotifier.dispose();
    _toolSearchQueryNotifier.dispose();
    super.dispose();
  }

  bool get _isDesktop => SkillSettingsActions.isDesktop;

  bool get _isMobile => SkillSettingsActions.isMobile;

  void _showSkillError(Object error) =>
      SkillSettingsActions.showSkillError(context, error);

  void _mutateState(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final currentPreset = _draft.currentPreset;
    final isSelectedActive = currentPreset.id == _draft.activePresetId;

    final availableSkills = widget.viewModel.availableSkills;
    // MCP 工具归入「技能与 MCP」独立管理并通过 CodeMode 按需索引，不挤占预设静态工具网格
    final availableTools = widget.viewModel.availableTools
        .where((t) => !t.name.startsWith('mcp_'))
        .toList();

    final enabledSkillCount = availableSkills
        .where((s) => currentPreset.enabledSkillIds.contains(s.id))
        .length;
    final enabledToolCount = availableTools
        .where((t) => currentPreset.isToolEnabled(t.name))
        .length;
    final enabledParamCount = PresetParamKeys.all
        .where(currentPreset.isParamModifiable)
        .length;

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final useMasterDetail = outerConstraints.maxWidth >= 680;
        final hPad = useMasterDetail
            ? AppSpacing.xl
            : (outerConstraints.maxWidth < 560 ? AppSpacing.lg : AppSpacing.xl);
        final detailScroll = SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            hPad,
            widget.topPadding,
            hPad,
            SettingsPageMetrics.bottomScrollPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!useMasterDetail) ...[
                _buildNarrowPresetSelectorBar(context, currentPreset),
                const SizedBox(height: AppSpacing.md),
              ],
              _buildPresetProfileSection(
                context,
                currentPreset,
                isSelectedActive,
                showDeleteButton: useMasterDetail,
              ),
              const SizedBox(height: AppSpacing.lg),
              _buildSkillsSection(
                context,
                currentPreset: currentPreset,
                availableSkills: availableSkills,
                enabledSkillCount: enabledSkillCount,
              ),
              const SizedBox(height: AppSpacing.lg),
              _buildToolsSection(
                context,
                currentPreset: currentPreset,
                availableTools: availableTools,
                enabledToolCount: enabledToolCount,
              ),
              const SizedBox(height: AppSpacing.lg),
              _buildModifiableParamsSection(
                context,
                currentPreset: currentPreset,
                enabledParamCount: enabledParamCount,
              ),
            ],
          ),
        );

        if (!useMasterDetail) {
          return detailScroll;
        }

        final colors = context.colors;
        final l10n = context.l10n;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsMasterRail(
              title: l10n.assistantSegmentPresets,
              newButtonLabel: l10n.commonNew,
              onAddNew: _addNewPreset,
              topMargin: widget.topPadding,
              itemCount: _draft.presets.length,
              itemBuilder: (context, index) {
                final preset = _draft.presets[index];
                final isSelected = preset.id == _draft.selectedPresetId;
                final isActiveDefault = preset.id == _draft.activePresetId;
                final leading = preset.isBuiltin
                    ? Icon(
                        Icons.lock_outline_rounded,
                        size: 12.5,
                        color: isSelected ? colors.primary : colors.textMuted,
                      )
                    : null;
                final trailing = isActiveDefault
                    ? AppTooltip(
                        message: l10n.presetBadgeActiveDefault,
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 13.5,
                          color: colors.primary,
                        ),
                      )
                    : null;
                if (!isSelected || preset.isBuiltin) {
                  return SettingsMasterRailRow(
                    title: preset.name,
                    isSelected: isSelected,
                    leading: leading,
                    trailing: trailing,
                    onTap: () => _mutateState(
                      () => _draft.switchPreset(
                        preset.id,
                        l10n.presetDefaultCustomName,
                      ),
                    ),
                  );
                }
                return ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _draft.nameController,
                  builder: (context, value, _) {
                    final liveName = value.text.trim().isEmpty
                        ? l10n.presetDefaultCustomName
                        : value.text.trim();
                    return SettingsMasterRailRow(
                      title: liveName,
                      isSelected: true,
                      trailing: trailing,
                      onTap: () {},
                    );
                  },
                );
              },
              footer: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: _PresetRailActionButton(
                        icon: Icons.copy_rounded,
                        tooltip: l10n.copy,
                        onTap: () => _duplicateCurrentPreset(currentPreset),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: _PresetRailActionButton(
                        icon: Icons.file_open_outlined,
                        tooltip: l10n.presetImportButton,
                        onTap: _importPresets,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: _PresetRailActionButton(
                        icon: Icons.download_outlined,
                        tooltip: l10n.presetExportButton,
                        onTap: _exportPreset,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: detailScroll),
          ],
        );
      },
    );
  }
}
