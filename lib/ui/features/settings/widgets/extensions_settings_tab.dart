import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/mcp_server_editor_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/presets_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_editor_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_settings_actions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

part 'extensions/extensions_cards_and_dialogs.dart';

enum ExtensionsSettingsSegment { skills, mcp }

enum _SkillFilterMode { all, builtin, custom, packaged }

/// 设置页「技能与 MCP」独立标签页：
/// - 技能库：拖拽导入压缩包/文件夹、多技能批量导入、筛选搜索、编辑与资源预览、内置恢复默认
/// - MCP 服务：HTTP/SSE 与 Stdio 配置、mcpServers JSON 一键导入、状态监控与 CodeMode 工具清单
class ExtensionsSettingsTab extends StatefulWidget {
  final StudioViewModel viewModel;
  final PresetsSettingsDraft presetsDraft;
  final ValueNotifier<ExtensionsSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const ExtensionsSettingsTab({
    super.key,
    required this.viewModel,
    required this.presetsDraft,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  static List<AppSegmentedItem<ExtensionsSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n, {
    required int skillCount,
    required int mcpCount,
  }) => [
    AppSegmentedItem(
      value: ExtensionsSettingsSegment.skills,
      icon: Icons.auto_stories_outlined,
      label: l10n.extensionsSegmentSkills,
      badgeLabel: '$skillCount',
    ),
    AppSegmentedItem(
      value: ExtensionsSettingsSegment.mcp,
      icon: Icons.hub_outlined,
      label: l10n.extensionsSegmentMcp,
      badgeLabel: '$mcpCount',
    ),
  ];

  @override
  State<ExtensionsSettingsTab> createState() => _ExtensionsSettingsTabState();
}

class _ExtensionsSettingsTabState extends State<ExtensionsSettingsTab>
    with
        SettingsSegmentStateMixin<
          ExtensionsSettingsTab,
          ExtensionsSettingsSegment
        > {
  late final SmoothWheelScrollController _skillsScrollController;
  late final SmoothWheelScrollController _mcpScrollController;
  final TextEditingController _skillSearchController = TextEditingController();
  final ValueNotifier<String> _skillSearchQueryNotifier = ValueNotifier<String>(
    '',
  );
  final ValueNotifier<bool> _isDraggingFileNotifier = ValueNotifier<bool>(
    false,
  );
  _SkillFilterMode _skillFilter = _SkillFilterMode.all;

  @override
  ExtensionsSettingsSegment get initialSegment =>
      ExtensionsSettingsSegment.skills;

  @override
  ValueNotifier<ExtensionsSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  bool get _isDesktop => SkillSettingsActions.isDesktop;

  bool get _isMobile => SkillSettingsActions.isMobile;

  @override
  void initState() {
    super.initState();
    _skillsScrollController = SmoothWheelScrollController();
    _mcpScrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    _skillsScrollController.dispose();
    _mcpScrollController.dispose();
    _skillSearchController.dispose();
    _skillSearchQueryNotifier.dispose();
    _isDraggingFileNotifier.dispose();
    super.dispose();
  }

  void _showSkillError(Object error) =>
      SkillSettingsActions.showSkillError(context, error);

  Future<void> _enableImportedSkills(List<String> ids) async {
    if (ids.isEmpty || !mounted) return;
    final draft = widget.presetsDraft;
    final l10n = context.l10n;
    if (!draft.currentPreset.isBuiltin) {
      for (final id in ids) {
        draft.toggleSkill(id, true, l10n.presetDefaultCustomName);
      }
      setState(() {});
      return;
    }

    // 当前预设为内置只读时，提供一键「复制预设并启用」
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.skillDuplicateAndEnable,
      message: l10n.skillImportedEnableHint,
      confirmLabel: l10n.skillDuplicateAndEnable,
    );
    if (confirmed == true && mounted) {
      draft.duplicatePreset(
        draft.currentPreset,
        duplicateName: l10n.presetDuplicateName(draft.currentPreset.name),
        fallbackName: l10n.presetDefaultCustomName,
      );
      draft.setActivePreset(draft.currentPreset.id);
      for (final id in ids) {
        draft.toggleSkill(id, true, l10n.presetDefaultCustomName);
      }
      setState(() {});
    }
  }

  Future<void> _handleDecodedPackages(List<SkillPackage> packages) async {
    if (packages.isEmpty || !mounted) return;
    if (packages.length == 1) {
      final imported = packages.single;
      final result = await AppDialogScaffold.show<Skill>(
        context: context,
        builder: (ctx) => SkillEditorDialog(
          skill: imported.skill,
          isImportMode: true,
          // 导入压缩包/文件时直接展示直观的结构化预览与可点击资源文件清单
          initialRawMode: false,
          previewFiles: imported.files,
          onSave: (skill) =>
              widget.viewModel.importSkillPackage(imported, skill),
        ),
      );
      if (result != null && mounted) {
        setState(() {});
        await _enableImportedSkills([result.id]);
      }
      return;
    }

    // 多技能压缩包：弹出批量勾选对话框
    final existingIds = widget.viewModel.availableSkills
        .map((s) => s.id.toLowerCase())
        .toSet();
    final selectedPackages = await AppDialogScaffold.show<List<SkillPackage>>(
      context: context,
      builder: (ctx) => _BatchSkillImportDialog(
        packages: packages,
        existingIdsLower: existingIds,
      ),
    );
    if (selectedPackages == null || selectedPackages.isEmpty || !mounted) {
      return;
    }

    final importedIds = <String>[];
    for (final pkg in selectedPackages) {
      try {
        final saved = await widget.viewModel.importSkillPackage(pkg, pkg.skill);
        importedIds.add(saved.id);
      } catch (error) {
        _showSkillError(error);
      }
    }
    if (!mounted) return;
    setState(() {});
    if (importedIds.isNotEmpty) {
      showAppToast(
        context,
        message: context.l10n.skillBatchImportSuccess(importedIds.length),
        tone: AppToastTone.success,
      );
      await _enableImportedSkills(importedIds);
    }
  }

  Future<void> _importFromArchiveOrFile() async {
    try {
      final file = await widget.viewModel.pickLocalFile(
        type: _isMobile ? PickedFileKind.any : PickedFileKind.custom,
        loadBytes: _isMobile,
        allowedExtensions: _isMobile ? null : const ['zip', 'skill', 'md'],
      );
      if (file == null || !mounted) return;
      final bytes = file.bytes;
      final List<SkillPackage> packages;
      if (bytes != null && bytes.isNotEmpty) {
        packages = await widget.viewModel.readSkillImportBytesAll(
          bytes,
          file.name,
        );
      } else {
        final path = file.path;
        if (path == null || path.isEmpty) {
          throw FormatException(context.l10n.skillFileUnreadable);
        }
        packages = await widget.viewModel.readSkillImportFileAll(
          path,
          filename: file.name,
        );
      }
      await _handleDecodedPackages(packages);
    } catch (error) {
      _showSkillError(error);
    }
  }

  Future<void> _importFromFolder() async {
    try {
      final path = await widget.viewModel.pickLocalDirectory();
      if (path == null || !mounted) return;
      final packages = await widget.viewModel.readSkillImportDirectoryAll(path);
      await _handleDecodedPackages(packages);
    } catch (error) {
      _showSkillError(error);
    }
  }

  Future<void> _importFromPaste() async {
    final result = await AppDialogScaffold.show<Skill>(
      context: context,
      builder: (ctx) => SkillEditorDialog(
        isImportMode: true,
        initialRawMode: true,
        onSave: (skill) =>
            widget.viewModel.saveCustomSkill(skill, requireNew: true),
      ),
    );
    if (result != null && mounted) {
      setState(() {});
      await _enableImportedSkills([result.id]);
    }
  }

  Future<void> _openNewSkillDialog() async {
    final result = await SkillSettingsActions.openNewSkillDialog(
      context,
      widget.viewModel,
    );
    if (result != null && mounted) {
      setState(() {});
      await _enableImportedSkills([result.id]);
    }
  }

  Future<void> _handleDroppedPaths(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;
    final allPackages = <SkillPackage>[];
    for (final path in paths) {
      try {
        allPackages.addAll(await widget.viewModel.readSkillImportPathAll(path));
      } catch (error) {
        _showSkillError(error);
      }
    }
    if (allPackages.isNotEmpty && mounted) {
      await _handleDecodedPackages(allPackages);
    }
  }

  Future<void> _openEditSkillDialog(Skill skill) async {
    final result = await SkillSettingsActions.openEditSkillDialog(
      context,
      widget.viewModel,
      skill,
      onAfterResetDefault: () {
        if (mounted) setState(() {});
      },
    );
    if (result != null && mounted) {
      setState(() {
        widget.presetsDraft.replaceSkillReferences(skill.id, result.id);
      });
    }
  }

  Future<void> _resetBuiltinSkill(Skill skill) async {
    final reset = await SkillSettingsActions.resetBuiltinSkill(
      context,
      widget.viewModel,
      skill,
    );
    if (reset && mounted) setState(() {});
  }

  Future<void> _exportSkillPackage(Skill skill) =>
      SkillSettingsActions.exportSkillPackage(context, widget.viewModel, skill);

  Future<void> _deleteSkill(Skill skill) async {
    final deleted = await SkillSettingsActions.deleteSkill(
      context,
      widget.viewModel,
      skill,
    );
    if (deleted && mounted) {
      setState(() {
        widget.presetsDraft.replaceSkillReferences(skill.id, null);
      });
    }
  }

  // ------------------------- MCP 操作 -------------------------

  Future<void> _openNewMcpServerDialog() async {
    final created = await AppDialogScaffold.show<McpServerConfig>(
      context: context,
      builder: (_) => const McpServerEditorDialog(),
    );
    if (created != null && mounted) {
      await widget.viewModel.saveMcpServer(created);
      if (mounted) setState(() {});
    }
  }

  Future<void> _openEditMcpServerDialog(McpServerConfig server) async {
    final updated = await AppDialogScaffold.show<McpServerConfig>(
      context: context,
      builder: (_) => McpServerEditorDialog(server: server),
    );
    if (updated != null && mounted) {
      await widget.viewModel.saveMcpServer(updated, originalId: server.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _openImportMcpJsonDialog() async {
    final parsed = await AppDialogScaffold.show<List<McpServerConfig>>(
      context: context,
      builder: (_) => const McpJsonImportDialog(),
    );
    if (parsed == null || parsed.isEmpty || !mounted) return;
    final count = await widget.viewModel.importMcpServers(parsed);
    if (!mounted) return;
    setState(() {});
    showAppToast(
      context,
      message: context.l10n.mcpImportJsonSuccess(count),
      tone: AppToastTone.success,
    );
  }

  void _copyMcpJson() {
    final json = McpServerConfig.encodeMcpServersJson(
      widget.viewModel.mcpServers,
    );
    unawaited(Clipboard.setData(ClipboardData(text: json)));
    showAppToast(
      context,
      message: context.l10n.mcpExportJsonCopied,
      tone: AppToastTone.success,
    );
  }

  Future<void> _deleteMcpServer(McpServerConfig server) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.mcpConfirmDeleteTitle,
      message: l10n.mcpConfirmDeleteMessage(server.name),
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    await widget.viewModel.deleteMcpServer(server.id);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final skillCount = widget.viewModel.availableSkills.length;
    final mcpCount = widget.viewModel.mcpServers.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
          maxContentWidth: SettingsPageMetrics.gridMaxWidth,
        );
        final topPad = SettingsPageMetrics.topPadding(
          showSegmentBar: widget.showSegmentBar,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpacing.md,
                  hPad,
                  AppSpacing.mdLg,
                ),
                child: AppSegmentedCardBar<ExtensionsSettingsSegment>(
                  highlightSelectedIcon: true,
                  items: ExtensionsSettingsTab.buildSegmentItems(
                    l10n,
                    skillCount: skillCount,
                    mcpCount: mcpCount,
                  ),
                  selectedValue: activeSegment,
                  onValueChanged: selectSegment,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: activeSegment.index,
                itemCount: 2,
                itemBuilder: (context, index) => SingleChildScrollView(
                  controller: index == 0
                      ? _skillsScrollController
                      : _mcpScrollController,
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    topPad,
                    hPad,
                    SettingsPageMetrics.bottomScrollPadding,
                  ),
                  child: index == 0
                      ? _buildSkillsSection(context)
                      : _buildMcpSection(context),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSkillsSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final allSkills = widget.viewModel.availableSkills;

    final actionButtons = AppControlFlow(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        AppActionButton(
          icon: Icons.folder_zip_outlined,
          label: l10n.skillImportArchive,
          variant: AppActionButtonVariant.primary,
          height: AppFormMetrics.controlHeight,
          onPressed: _importFromArchiveOrFile,
        ),
        if (_isDesktop)
          AppActionButton(
            icon: Icons.folder_open_outlined,
            label: l10n.skillImportFolder,
            height: AppFormMetrics.controlHeight,
            onPressed: _importFromFolder,
          ),
        AppActionButton(
          icon: Icons.content_paste_outlined,
          label: l10n.skillImportPaste,
          height: AppFormMetrics.controlHeight,
          onPressed: _importFromPaste,
        ),
        AppActionButton(
          icon: Icons.add_rounded,
          label: l10n.skillDialogNewTitle,
          variant: AppActionButtonVariant.tonal,
          height: AppFormMetrics.controlHeight,
          onPressed: _openNewSkillDialog,
        ),
      ],
    );

    final dropArea = _isDesktop
        ? ValueListenableBuilder<bool>(
            valueListenable: _isDraggingFileNotifier,
            builder: (context, isDraggingFile, _) {
              return AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: isDraggingFile
                      ? colors.primaryTint
                      : colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: isDraggingFile
                      ? Border.all(color: colors.primary, width: 1.5)
                      : context.flatFallbackBorder,
                  boxShadow: context.shadowSurface,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: colors.primaryTint,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: Icon(
                            isDraggingFile
                                ? Icons.file_download_done_rounded
                                : Icons.folder_zip_outlined,
                            size: 18,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            isDraggingFile
                                ? l10n.skillDropActiveTitle
                                : l10n.skillDropHintTitle,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isDraggingFile
                                  ? colors.primary
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    actionButtons,
                  ],
                ),
              );
            },
          )
        : AppSettingGroup(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [actionButtons],
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isDesktop)
          Builder(
            builder: (dropContext) {
              final canAcceptDrop =
                  (ModalRoute.of(dropContext)?.isCurrent ?? true) &&
                  TickerMode.valuesOf(dropContext).enabled;
              return DropTarget(
                enable: canAcceptDrop,
                onDragEntered: (_) {
                  if (!canAcceptDrop) return;
                  _isDraggingFileNotifier.value = true;
                },
                onDragExited: (_) => _isDraggingFileNotifier.value = false,
                onDragDone: (detail) {
                  _isDraggingFileNotifier.value = false;
                  if (!canAcceptDrop) return;
                  unawaited(
                    _handleDroppedPaths(
                      detail.files.map((f) => f.path).toList(),
                    ),
                  );
                },
                child: dropArea,
              );
            },
          )
        else
          dropArea,
        const SizedBox(height: AppSpacing.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final filters = Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (_SkillFilterMode.all, l10n.commonAll),
                  (_SkillFilterMode.builtin, l10n.settingsBadgeBuiltin),
                  (_SkillFilterMode.custom, l10n.commonCustom),
                  (_SkillFilterMode.packaged, l10n.skillFilterPackaged),
                ])
                  AppToolChip(
                    label: entry.$2,
                    isSelected: _skillFilter == entry.$1,
                    variant: AppToolChipVariant.tinted,
                    height: AppFormMetrics.toolbarHeight,
                    radius: AppRadius.md,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                    ),
                    unselectedBackgroundColor: colors.elevatedBackground,
                    borderColor: context.flatFallbackBorderColor,
                    onTap: () => setState(() => _skillFilter = entry.$1),
                  ),
              ],
            );
            final search = SizedBox(
              width: constraints.maxWidth >= 560 ? 240 : double.infinity,
              child: AppSearchField(
                controller: _skillSearchController,
                hintText: l10n.skillSearchHint,
                height: AppFormMetrics.toolbarHeight,
                fontSize: 12,
                onChanged: (val) => _skillSearchQueryNotifier.value = val,
                onClear: () => _skillSearchQueryNotifier.value = '',
              ),
            );
            if (constraints.maxWidth >= 560) {
              return Row(
                children: [
                  Expanded(child: filters),
                  const SizedBox(width: AppSpacing.md),
                  search,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                search,
                const SizedBox(height: AppSpacing.sm),
                filters,
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        ValueListenableBuilder<String>(
          valueListenable: _skillSearchQueryNotifier,
          builder: (context, rawQuery, _) {
            final query = rawQuery.trim().toLowerCase();
            final filtered = allSkills.where((s) {
              final passFilter = switch (_skillFilter) {
                _SkillFilterMode.all => true,
                _SkillFilterMode.builtin => s.isBuiltin,
                _SkillFilterMode.custom => !s.isBuiltin,
                _SkillFilterMode.packaged => s.resourcePaths.isNotEmpty,
              };
              if (!passFilter) return false;
              if (query.isEmpty) return true;
              return s.name.toLowerCase().contains(query) ||
                  s.id.toLowerCase().contains(query) ||
                  s.description.toLowerCase().contains(query);
            }).toList();

            if (filtered.isEmpty) {
              return AppEmptyState(
                icon: Icons.search_off_rounded,
                title: l10n.skillNoMatching,
                isCompact: true,
              );
            }
            return AppResponsiveGrid(
              itemCount: filtered.length,
              itemBuilder: (index, cardWidth) {
                final skill = filtered[index];
                return SkillCard(
                  width: cardWidth,
                  skill: skill,
                  isEnabled: false,
                  showToggleCheckbox: false,
                  isOverridden: widget.viewModel.isBuiltinSkillOverridden(
                    skill.id,
                  ),
                  onEdit: _openEditSkillDialog,
                  onExport: _exportSkillPackage,
                  onResetDefault:
                      widget.viewModel.isBuiltinSkillOverridden(skill.id)
                      ? () => _resetBuiltinSkill(skill)
                      : null,
                  onDelete: !skill.isBuiltin ? () => _deleteSkill(skill) : null,
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildMcpSection(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ValueListenableBuilder<int>(
      valueListenable: widget.viewModel.mcpStateNotifier,
      builder: (context, _, _) {
        final servers = widget.viewModel.mcpServers;
        final totalTools = widget.viewModel.discoveredMcpTools.length;
        final isAnyConnecting = servers.any(
          (server) =>
              widget.viewModel.mcpServerState(server.id).status ==
              McpConnectionStatus.connecting,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${l10n.extensionsSegmentMcp} (${servers.length} · ${l10n.mcpToolsCount(totalTools)})',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  if (servers.isNotEmpty) ...[
                    AppAsyncIconButton(
                      isLoading: isAnyConnecting,
                      icon: Icons.refresh_rounded,
                      size: 30,
                      iconSize: 15,
                      loadingIndicatorSize: 14,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.tonal,
                      tooltip: l10n.mcpReconnectAll,
                      onPressed: isAnyConnecting
                          ? null
                          : () => widget.viewModel.reconnectAllMcpServers(),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    AppIconButton(
                      icon: Icons.copy_rounded,
                      size: 30,
                      iconSize: 15,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.tonal,
                      tooltip: l10n.mcpExportJson,
                      onPressed: _copyMcpJson,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  AppIconButton(
                    icon: Icons.data_object_rounded,
                    size: 30,
                    iconSize: 15,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.tonal,
                    tooltip: l10n.mcpImportJson,
                    onPressed: _openImportMcpJsonDialog,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.add_rounded,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.tonal,
                    backgroundColor: colors.primaryTint,
                    iconColor: colors.primary,
                    tooltip: l10n.mcpAddServer,
                    onPressed: _openNewMcpServerDialog,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (servers.isEmpty)
              AppSettingGroup(
                children: [
                  AppEmptyState(
                    icon: Icons.extension_outlined,
                    title: l10n.mcpEmptyTitle,
                    isCompact: true,
                  ),
                ],
              )
            else
              Column(
                spacing: AppSpacing.sm,
                children: [
                  for (final server in servers)
                    _McpServerCard(
                      server: server,
                      state: widget.viewModel.mcpServerState(server.id),
                      onToggle: (enabled) =>
                          widget.viewModel.toggleMcpServer(server.id, enabled),
                      onReconnect: () =>
                          widget.viewModel.reconnectMcpServer(server.id),
                      onEdit: () => _openEditMcpServerDialog(server),
                      onDelete: () => _deleteMcpServer(server),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
