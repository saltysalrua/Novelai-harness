import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/preset_transfer_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_editor_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_settings_actions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_editor_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

part 'presets/presets_settings_actions.dart';
part 'presets/presets_settings_draft.dart';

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

class _PresetsSettingsTabState extends State<PresetsSettingsTab> {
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
  bool _copiedPrompt = false;
  Timer? _copyPromptTimer;

  @override
  void initState() {
    super.initState();
    _scrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    _copyPromptTimer?.cancel();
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
    final colors = context.colors;
    final l10n = context.l10n;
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
        final hPad = outerConstraints.maxWidth > 1264
            ? (outerConstraints.maxWidth - 1200) / 2
            : (outerConstraints.maxWidth < 560 ? 16.0 : 32.0);
        return SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(hPad, widget.topPadding, hPad, 76),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. 预设快捷选择条 + 管理操作坞
              AppSectionHeader(
                title: l10n.settingsSectionPresetSelection,
                trailing: AppControlFlow(
                  spacing: 6,
                  children: [
                    AppActionButton(
                      icon: Icons.add_rounded,
                      label: l10n.presetNewButton,
                      variant: AppActionButtonVariant.primary,
                      height: SettingsMetrics.toolbarHeight,
                      onPressed: () => setState(
                        () => _draft.addNewPreset(
                          widget.viewModel.availableTools
                              .map((t) => t.name)
                              .toList(),
                          defaultName: l10n.presetNewName(
                            _draft.presets.length + 1,
                          ),
                          defaultDescription: l10n.presetNewDescription,
                          defaultPrompt: l10n.presetNewSystemPrompt,
                          fallbackName: l10n.presetDefaultCustomName,
                        ),
                      ),
                    ),
                    AppActionButton(
                      icon: Icons.copy_rounded,
                      label: l10n.copy,
                      iconSize: 14,
                      height: SettingsMetrics.toolbarHeight,
                      onPressed: () => setState(
                        () => _draft.duplicatePreset(
                          currentPreset,
                          duplicateName: l10n.presetDuplicateName(
                            currentPreset.name,
                          ),
                          fallbackName: l10n.presetDefaultCustomName,
                        ),
                      ),
                    ),
                    AppActionButton(
                      icon: Icons.file_open_outlined,
                      label: l10n.presetImportButton,
                      height: SettingsMetrics.toolbarHeight,
                      onPressed: _importPresets,
                    ),
                    AppActionButton(
                      icon: Icons.download_outlined,
                      label: l10n.presetExportButton,
                      height: SettingsMetrics.toolbarHeight,
                      onPressed: _exportPreset,
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _draft.presets.map((p) {
                  final isSelected = p.id == _draft.selectedPresetId;
                  if (!isSelected || p.isBuiltin) {
                    return _PresetPill(
                      preset: p,
                      isSelected: isSelected,
                      isActiveDefault: p.id == _draft.activePresetId,
                      defaultBadgeLabel: l10n.presetBadgeActiveDefault,
                      onTap: () => setState(
                        () => _draft.switchPreset(
                          p.id,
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
                          : value.text;
                      return _PresetPill(
                        preset: p.copyWith(name: liveName),
                        isSelected: true,
                        isActiveDefault: p.id == _draft.activePresetId,
                        defaultBadgeLabel: l10n.presetBadgeActiveDefault,
                        onTap: () {},
                      );
                    },
                  );
                }).toList(),
              ),

              const SizedBox(height: 18),

              // 2. 预设基础信息与系统提示词
              AppSectionHeader(
                title: l10n.settingsSectionPresetProfile,
                trailing: AppControlFlow(
                  spacing: 6,
                  children: [
                    if (isSelectedActive)
                      AppBadge(
                        icon: Icons.check_circle_outline_rounded,
                        label: l10n.presetBadgeActiveDefault,
                        variant: AppBadgeVariant.primary,
                        fontSize: 11,
                      )
                    else
                      AppActionButton(
                        icon: Icons.check_circle_outline_rounded,
                        label: l10n.presetSetAsActiveDefault,
                        iconSize: 14,
                        height: SettingsMetrics.toolbarHeight,
                        onPressed: () => setState(
                          () => _draft.setActivePreset(currentPreset.id),
                        ),
                      ),
                    if (_draft.presets.length > 1 && !currentPreset.isBuiltin)
                      AppIconButton(
                        icon: Icons.delete_outline_rounded,
                        iconSize: 17,
                        size: SettingsMetrics.toolbarHeight,
                        variant: AppIconButtonVariant.ghost,
                        iconColor: colors.error,
                        tooltip: l10n.presetDeleteTooltip,
                        onPressed: () => _confirmDeletePreset(currentPreset),
                      ),
                  ],
                ),
              ),
              AppPanelReveal(
                visible: currentPreset.isBuiltin,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SettingsSoftContainer(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 15,
                          color: colors.textMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.presetBuiltinNotice,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SettingsInlineLink(
                          label: l10n.presetDuplicateToEdit,
                          icon: Icons.copy_rounded,
                          onTap: () => setState(
                            () => _draft.duplicatePreset(
                              currentPreset,
                              duplicateName: l10n.presetDuplicateName(
                                currentPreset.name,
                              ),
                              fallbackName: l10n.presetDefaultCustomName,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.all(16),
                radius: AppRadius.lg,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final twoCol = constraints.maxWidth >= 480;
                    final nameField = _buildLabeledField(
                      label: l10n.presetDisplayName,
                      controller: _draft.nameController,
                      hintText: l10n.presetDisplayNameHint,
                      readOnly: currentPreset.isBuiltin,
                    );
                    final descField = _buildLabeledField(
                      label: l10n.presetDescription,
                      controller: _draft.descController,
                      hintText: l10n.presetDescriptionHint,
                      readOnly: currentPreset.isBuiltin,
                    );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (twoCol)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 4, child: nameField),
                              const SizedBox(width: 12),
                              Expanded(flex: 6, child: descField),
                            ],
                          )
                        else ...[
                          nameField,
                          const SizedBox(height: 10),
                          descField,
                        ],
                        const SizedBox(height: 12),
                        SettingsFieldLabel(
                          label: l10n.presetSystemPrompt,
                          trailing: AppTactileSurface(
                            tier: AppTactileTier.button,
                            onTap: _copySystemPrompt,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            semanticButton: true,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIconSwap(
                                  swapKey: _copiedPrompt,
                                  enableBlur: false,
                                  child: _copiedPrompt
                                      ? AppSuccessCheck(
                                          key: const ValueKey<bool>(true),
                                          size: 13,
                                          color: colors.success,
                                        )
                                      : Icon(
                                          Icons.copy_rounded,
                                          key: const ValueKey<bool>(false),
                                          size: 13,
                                          color: colors.primary,
                                        ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  l10n.presetCopyPrompt,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: _copiedPrompt
                                        ? colors.success
                                        : colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SettingsTextField(
                          controller: _draft.promptController,
                          minLines: 7,
                          maxLines: 7,
                          monospace: true,
                          readOnly: currentPreset.isBuiltin,
                          hintText: l10n.presetSystemPromptHint,
                        ),
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 20),

              // 3. 可用 Skill 库
              AppSectionHeader(
                title:
                    '${l10n.settingsSectionAvailableSkills} ($enabledSkillCount/${availableSkills.length})',
                trailing: AppControlFlow(
                  spacing: 6,
                  children: [
                    if (widget.onOpenExtensionsTab != null)
                      AppActionButton(
                        icon: Icons.extension_outlined,
                        label: l10n.skillManageLibraryButton,
                        iconSize: 14,
                        height: SettingsMetrics.toolbarHeight,
                        onPressed: widget.onOpenExtensionsTab,
                      ),
                    AppActionButton(
                      icon: Icons.file_upload_outlined,
                      label: l10n.presetImportSkill,
                      iconSize: 14,
                      height: SettingsMetrics.toolbarHeight,
                      onPressed: _openImportSkillDialog,
                    ),
                    AppActionButton(
                      icon: Icons.add_rounded,
                      label: l10n.presetNewSkill,
                      height: SettingsMetrics.toolbarHeight,
                      onPressed: _openNewSkillDialog,
                    ),
                  ],
                ),
              ),
              if (availableSkills.length > 4 || !currentPreset.isBuiltin) ...[
                _buildFilterStrip(
                  controller: _skillSearchController,
                  searchHint: l10n.skillSearchHint,
                  showSearch: availableSkills.length > 4,
                  showBulkActions: !currentPreset.isBuiltin,
                  onSearchChanged: (val) =>
                      _skillSearchQueryNotifier.value = val,
                  onSearchClear: () => _skillSearchQueryNotifier.value = '',
                  onEnableAll: () => setState(
                    () => _draft.setAllSkills(
                      availableSkills.map((s) => s.id).toList(),
                      l10n.presetDefaultCustomName,
                    ),
                  ),
                  onDisableAll: () => setState(
                    () => _draft.setAllSkills(
                      const [],
                      l10n.presetDefaultCustomName,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              ValueListenableBuilder<String>(
                valueListenable: _skillSearchQueryNotifier,
                builder: (context, rawQuery, _) {
                  final skillQuery = rawQuery.trim().toLowerCase();
                  final filteredSkills = skillQuery.isEmpty
                      ? availableSkills
                      : availableSkills
                            .where(
                              (s) =>
                                  s.name.toLowerCase().contains(skillQuery) ||
                                  s.id.toLowerCase().contains(skillQuery) ||
                                  s.description.toLowerCase().contains(
                                    skillQuery,
                                  ),
                            )
                            .toList();
                  if (filteredSkills.isEmpty) {
                    return AppEmptyState(
                      icon: Icons.search_off_rounded,
                      title: l10n.skillNoMatching,
                      isCompact: true,
                    );
                  }
                  return _buildResponsiveGrid(
                    itemCount: filteredSkills.length,
                    itemBuilder: (index, cardWidth) {
                      final skill = filteredSkills[index];
                      final isEnabled = currentPreset.enabledSkillIds.contains(
                        skill.id,
                      );
                      final isPinned = currentPreset.pinnedSkillIds.contains(
                        skill.id,
                      );
                      final isOverridden = widget.viewModel
                          .isBuiltinSkillOverridden(skill.id);
                      return SkillCard(
                        width: cardWidth,
                        skill: skill,
                        isEnabled: isEnabled,
                        isPinned: isPinned,
                        isOverridden: isOverridden,
                        onToggle: currentPreset.isBuiltin
                            ? null
                            : (val) => setState(
                                () => _draft.toggleSkill(
                                  skill.id,
                                  val,
                                  l10n.presetDefaultCustomName,
                                ),
                              ),
                        onTogglePin: currentPreset.isBuiltin
                            ? null
                            : (val) => setState(
                                () => _draft.togglePinnedSkill(
                                  skill.id,
                                  val,
                                  l10n.presetDefaultCustomName,
                                ),
                              ),
                        onEdit: _openEditSkillDialog,
                        onExport: _exportSkillPackage,
                        onResetDefault: isOverridden
                            ? () => _resetBuiltinSkill(skill)
                            : null,
                        onDelete: !skill.isBuiltin
                            ? () => _deleteSkill(skill)
                            : null,
                      );
                    },
                  );
                },
              ),

              const SizedBox(height: 22),

              // 4. 开放工具库
              AppSectionHeader(
                title:
                    '${l10n.settingsSectionEnabledTools} ($enabledToolCount/${availableTools.length})',
                trailing: AppActionButton(
                  icon: Icons.add_rounded,
                  label: l10n.presetNewCustomTool,
                  height: SettingsMetrics.toolbarHeight,
                  onPressed: _openNewToolDialog,
                ),
              ),
              SettingsSoftContainer(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.hub_outlined,
                      size: 16,
                      color: currentPreset.allowMcpTools
                          ? colors.primary
                          : colors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        l10n.presetAllowMcpTools,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    AppSwitch(
                      value: currentPreset.allowMcpTools,
                      onChanged: currentPreset.isBuiltin
                          ? null
                          : (val) => setState(
                              () => _draft.setAllowMcpTools(
                                val,
                                l10n.presetDefaultCustomName,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _buildFilterStrip(
                controller: _toolSearchController,
                searchHint: l10n.toolSearchHint,
                showSearch: availableTools.length > 4,
                showBulkActions: !currentPreset.isBuiltin,
                onSearchChanged: (val) => _toolSearchQueryNotifier.value = val,
                onSearchClear: () => _toolSearchQueryNotifier.value = '',
                onEnableAll: () => setState(
                  () => _draft.setAllTools(
                    availableTools.map((t) => t.name).toList(),
                    l10n.presetDefaultCustomName,
                  ),
                ),
                onDisableAll: () => setState(
                  () => _draft.setAllTools(
                    const [],
                    l10n.presetDefaultCustomName,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<String>(
                valueListenable: _toolSearchQueryNotifier,
                builder: (context, rawQuery, _) {
                  final toolQuery = rawQuery.trim().toLowerCase();
                  final filteredTools = toolQuery.isEmpty
                      ? availableTools
                      : availableTools
                            .where(
                              (t) =>
                                  t.label.toLowerCase().contains(toolQuery) ||
                                  t.name.toLowerCase().contains(toolQuery) ||
                                  t.description.toLowerCase().contains(
                                    toolQuery,
                                  ),
                            )
                            .toList();
                  if (filteredTools.isEmpty) {
                    return AppEmptyState(
                      icon: Icons.search_off_rounded,
                      title: l10n.toolNoMatching,
                      isCompact: true,
                    );
                  }
                  return _buildResponsiveGrid(
                    itemCount: filteredTools.length,
                    itemBuilder: (index, cardWidth) {
                      final tool = filteredTools[index];
                      final isEnabled = currentPreset.isToolEnabled(tool.name);
                      return ToolCard(
                        width: cardWidth,
                        tool: tool,
                        isEnabled: isEnabled,
                        onToggle: currentPreset.isBuiltin
                            ? null
                            : (val) => setState(
                                () => _draft.toggleTool(
                                  tool.name,
                                  val,
                                  l10n.presetDefaultCustomName,
                                ),
                              ),
                        onInspectSchema: _openInspectToolSchemaDialog,
                        onEditCustomTool: tool is CustomAgentTool
                            ? _openEditToolDialog
                            : null,
                        onDelete: !tool.isBuiltin
                            ? () => _deleteTool(tool)
                            : null,
                      );
                    },
                  );
                },
              ),

              const SizedBox(height: 22),

              // 5. 生图参数控制权限 (Notion 柔底无框胶囊组，对齐元数据弹窗筛选区)
              AppSectionHeader(
                title:
                    '${l10n.settingsSectionModifiableParams} ($enabledParamCount/${PresetParamKeys.all.length})',
                trailing: !currentPreset.isBuiltin
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SettingsInlineLink(
                            label: l10n.presetEnableAll,
                            onTap: () => setState(
                              () => _draft.setAllParams(
                                PresetParamKeys.all,
                                l10n.presetDefaultCustomName,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          SettingsInlineLink(
                            label: l10n.presetDisableAll,
                            onTap: () => setState(
                              () => _draft.setAllParams(
                                const [],
                                l10n.presetDefaultCustomName,
                              ),
                            ),
                          ),
                        ],
                      )
                    : null,
              ),
              SettingsSoftContainer(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PresetParamKeys.all.map((key) {
                    final isAllowed = currentPreset.isParamModifiable(key);
                    final label = switch (key) {
                      PresetParamKeys.prompt => l10n.presetParamPrompt,
                      PresetParamKeys.negativePrompt =>
                        l10n.presetParamNegativePrompt,
                      PresetParamKeys.model => l10n.presetParamModel,
                      PresetParamKeys.resolution => l10n.presetParamResolution,
                      PresetParamKeys.width => l10n.presetParamWidth,
                      PresetParamKeys.height => l10n.presetParamHeight,
                      PresetParamKeys.steps => l10n.presetParamSteps,
                      PresetParamKeys.scale => l10n.presetParamScale,
                      PresetParamKeys.cfgRescale => l10n.presetParamCfgRescale,
                      PresetParamKeys.sampler => l10n.presetParamSampler,
                      PresetParamKeys.noiseSchedule =>
                        l10n.presetParamNoiseSchedule,
                      PresetParamKeys.qualityPreset =>
                        l10n.presetParamQualityPreset,
                      PresetParamKeys.characterAiPosition =>
                        l10n.presetParamCharacterAiPosition,
                      _ => PresetParamKeys.getLabel(key),
                    };
                    return AppToolChip(
                      label: label,
                      isSelected: isAllowed,
                      variant: AppToolChipVariant.tinted,
                      unselectedBackgroundColor: colors.cardBackground,
                      onTap: currentPreset.isBuiltin
                          ? null
                          : () => setState(
                              () => _draft.toggleParam(
                                key,
                                !isAllowed,
                                l10n.presetDefaultCustomName,
                              ),
                            ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
