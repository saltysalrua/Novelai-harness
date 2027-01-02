import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_drop_target_overlay.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/mcp_server_editor_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/presets_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_settings_actions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_editor_dialog.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';

part 'extensions/extensions_cards_and_dialogs.dart';
part 'extensions/local_mcp_server_section.dart';

enum ExtensionsSettingsSegment { skills, mcp, localMcp }

enum _SkillFilterMode { all, builtin, custom, packaged }

/// 设置页「技能与 MCP」独立标签页：
/// - 技能库：拖拽导入压缩包/文件夹、多技能批量导入、筛选搜索、编辑与资源预览、内置恢复默认
/// - MCP 服务：HTTP/SSE 与 Stdio 配置、mcpServers JSON 一键导入、状态监控与 CodeMode 工具清单
class ExtensionsSettingsTab extends StatefulWidget {
  final SettingsStudioHost viewModel;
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
    bool localMcpRunning = false,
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
    AppSegmentedItem(
      value: ExtensionsSettingsSegment.localMcp,
      icon: Icons.dns_outlined,
      label: l10n.extensionsSegmentLocalMcp,
      badgeLabel: localMcpRunning ? 'ON' : null,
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
  late final SmoothWheelScrollController _localMcpScrollController;
  final TextEditingController _skillSearchController = TextEditingController();
  final ValueNotifier<String> _skillSearchQueryNotifier = ValueNotifier<String>(
    '',
  );
  final ValueNotifier<bool> _isDraggingFileNotifier = ValueNotifier<bool>(
    false,
  );
  static const String _kAllSkillCategory = '__all__';
  static const String _kUncategorizedSkillCategory = '__uncategorized__';

  _SkillFilterMode _skillFilter = _SkillFilterMode.all;
  String _selectedSkillCategory = _kAllSkillCategory;
  bool _isSelectingSkills = false;
  final Set<String> _selectedSkillIds = <String>{};

  @override
  ExtensionsSettingsSegment get initialSegment =>
      ExtensionsSettingsSegment.skills;

  @override
  ValueNotifier<ExtensionsSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  @override
  void onSegmentSelected(ExtensionsSettingsSegment next) {
    if (next != ExtensionsSettingsSegment.skills) {
      if (_isDraggingFileNotifier.value) {
        _isDraggingFileNotifier.value = false;
      }
      if (_isSelectingSkills) {
        _isSelectingSkills = false;
        _selectedSkillIds.clear();
      }
    }
  }

  bool get _isDesktop => context.isDesktopPlatform;

  @override
  void initState() {
    super.initState();
    _skillsScrollController = SmoothWheelScrollController();
    _mcpScrollController = SmoothWheelScrollController();
    _localMcpScrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    _skillsScrollController.dispose();
    _mcpScrollController.dispose();
    _localMcpScrollController.dispose();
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
      final result = await SkillSettingsActions.openSinglePackageImportDialog(
        context,
        widget.viewModel,
        packages.single,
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
      final packages = await SkillSettingsActions.pickArchiveOrFilePackages(
        context,
        widget.viewModel,
      );
      if (packages != null && mounted) {
        await _handleDecodedPackages(packages);
      }
    } catch (error) {
      _showSkillError(error);
    }
  }

  Future<void> _importFromFolder() async {
    try {
      final packages = await SkillSettingsActions.pickDirectoryPackages(
        context,
        widget.viewModel,
      );
      if (packages != null && mounted) {
        await _handleDecodedPackages(packages);
      }
    } catch (error) {
      _showSkillError(error);
    }
  }

  Future<void> _importFromPaste() async {
    final result = await SkillSettingsActions.openPasteImportDialog(
      context,
      widget.viewModel,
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
        _selectedSkillIds.remove(skill.id);
        widget.presetsDraft.replaceSkillReferences(skill.id, null);
      });
    }
  }

  void _toggleSkillSelectionMode() {
    setState(() {
      _isSelectingSkills = !_isSelectingSkills;
      _selectedSkillIds.clear();
    });
  }

  void _toggleSkillSelected(String skillId) {
    setState(() {
      if (!_selectedSkillIds.add(skillId)) {
        _selectedSkillIds.remove(skillId);
      }
    });
  }

  void _toggleSelectAllFilteredSkills(List<Skill> filtered, bool selectAll) {
    setState(() {
      final ids = filtered.map((s) => s.id);
      if (selectAll) {
        _selectedSkillIds.addAll(ids);
      } else {
        _selectedSkillIds.removeAll(ids);
      }
    });
  }

  Future<void> _batchSetSkillsCategory() async {
    if (_selectedSkillIds.isEmpty) return;
    final selectedSkills = widget.viewModel.availableSkills
        .where((s) => _selectedSkillIds.contains(s.id))
        .toList();
    if (selectedSkills.isEmpty) return;
    final uniqueCats = selectedSkills.map((s) => s.category.trim()).toSet();
    final initialCat = uniqueCats.length == 1 ? uniqueCats.first : '';

    final nextCategory = await AppDialogScaffold.show<String>(
      context: context,
      builder: (_) => _SkillBatchCategoryDialog(
        selectedCount: selectedSkills.length,
        existingCategories: widget.viewModel.skillCategories,
        initialCategory: initialCat,
      ),
    );
    if (nextCategory == null || !mounted) return;
    try {
      final updated = await widget.viewModel.updateSkillsCategory(
        selectedSkills.map((s) => s.id),
        nextCategory,
      );
      if (!mounted) return;
      setState(() {
        _isSelectingSkills = false;
        _selectedSkillIds.clear();
      });
      if (updated > 0) {
        showAppToast(
          context,
          message: context.l10n.skillBatchSetCategorySuccess(updated),
          tone: AppToastTone.success,
        );
      }
    } catch (error) {
      _showSkillError(error);
    }
  }

  Future<void> _batchDeleteSelectedSkills() async {
    if (_selectedSkillIds.isEmpty) return;
    final l10n = context.l10n;
    final deletableIds = widget.viewModel.availableSkills
        .where((s) => _selectedSkillIds.contains(s.id) && !s.isBuiltin)
        .map((s) => s.id)
        .toList(growable: false);
    if (deletableIds.isEmpty) {
      showAppToast(
        context,
        message: l10n.skillBatchDeleteNoDeletable,
        tone: AppToastTone.warning,
      );
      return;
    }

    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.skillBatchDeleteConfirmTitle,
      message: l10n.skillBatchDeleteConfirmMessage(deletableIds.length),
      confirmLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    try {
      final deletedCount = await widget.viewModel.deleteCustomSkills(
        deletableIds,
      );
      if (!mounted) return;
      setState(() {
        for (final id in deletableIds) {
          widget.presetsDraft.replaceSkillReferences(id, null);
        }
        _selectedSkillIds.removeAll(deletableIds);
        if (_selectedSkillIds.isEmpty) {
          _isSelectingSkills = false;
        }
      });
      if (deletedCount > 0) {
        showAppToast(
          context,
          message: l10n.skillBatchDeleteSuccess(deletedCount),
          tone: AppToastTone.success,
        );
      }
    } catch (error) {
      _showSkillError(error);
    }
  }

  // ------------------------- MCP 操作 -------------------------

  static SettingsMcpServerInput _toMcpServerInput(McpServerConfig server) =>
      SettingsMcpServerInput(
        id: server.id,
        name: server.name,
        transportId: mcpTransportTypeStorage(server.transport),
        enabled: server.enabled,
        url: server.url,
        headers: server.headers,
        command: server.command,
        args: server.args,
        env: server.env,
        timeoutSeconds: server.timeoutSeconds,
      );

  static McpServerRuntimeState _toMcpRuntimeState(
    SettingsMcpServerState state,
  ) => McpServerRuntimeState(
    serverId: state.serverId,
    status: switch (state.status) {
      SettingsMcpConnectionStatus.disconnected =>
        McpConnectionStatus.disconnected,
      SettingsMcpConnectionStatus.connecting => McpConnectionStatus.connecting,
      SettingsMcpConnectionStatus.connected => McpConnectionStatus.connected,
      SettingsMcpConnectionStatus.error => McpConnectionStatus.error,
    },
    tools: [
      for (final tool in state.tools)
        McpToolDescriptor(
          serverId: state.serverId,
          serverName: '',
          originalName: tool.exposedName,
          exposedName: tool.exposedName,
          description: tool.description,
          inputSchema: const {},
        ),
    ],
    errorMessage: state.errorMessage,
  );

  Future<void> _openNewMcpServerDialog() async {
    final created = await AppDialogScaffold.show<McpServerConfig>(
      context: context,
      builder: (_) => const McpServerEditorDialog(),
    );
    if (created != null && mounted) {
      await widget.viewModel.saveMcpServerInput(_toMcpServerInput(created));
      if (mounted) setState(() {});
    }
  }

  Future<void> _openEditMcpServerDialog(McpServerConfig server) async {
    final updated = await AppDialogScaffold.show<McpServerConfig>(
      context: context,
      builder: (_) => McpServerEditorDialog(server: server),
    );
    if (updated != null && mounted) {
      await widget.viewModel.saveMcpServerInput(
        _toMcpServerInput(updated),
        originalId: server.id,
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _openImportMcpJsonDialog() async {
    final parsed = await AppDialogScaffold.show<List<McpServerConfig>>(
      context: context,
      builder: (_) => const McpJsonImportDialog(),
    );
    if (parsed == null || parsed.isEmpty || !mounted) return;
    final count = await widget.viewModel.importMcpServerInputs(
      parsed.map(_toMcpServerInput).toList(growable: false),
    );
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
      widget.viewModel.config.mcpServers,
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
    final mcpCount = widget.viewModel.config.mcpServers.length;
    final localMcpRunning = widget.viewModel.isLocalMcpServerRunning;

    return SettingsSegmentedTabScaffold<ExtensionsSettingsSegment>(
      showSegmentBar: widget.showSegmentBar,
      maxContentWidth: SettingsPageMetrics.gridMaxWidth,
      scrollableSegmentBar: true,
      items: ExtensionsSettingsTab.buildSegmentItems(
        l10n,
        skillCount: skillCount,
        mcpCount: mcpCount,
        localMcpRunning: localMcpRunning,
      ),
      selectedValue: activeSegment,
      onValueChanged: selectSegment,
      itemCount: 3,
      itemBuilder: (context, index, hPad, topPad) {
        final scrollView = SingleChildScrollView(
          controller: switch (index) {
            0 => _skillsScrollController,
            1 => _mcpScrollController,
            _ => _localMcpScrollController,
          },
          padding: EdgeInsets.fromLTRB(
            hPad,
            topPad,
            hPad,
            SettingsPageMetrics.bottomScrollPadding,
          ),
          child: switch (index) {
            0 => _buildSkillsSection(context),
            1 => _buildMcpSection(context),
            _ => _LocalMcpServerSection(viewModel: widget.viewModel),
          },
        );
        if (index != 0 || !_isDesktop) {
          return scrollView;
        }
        return Builder(
          builder: (dropContext) {
            final canAcceptDrop =
                (ModalRoute.of(dropContext)?.isCurrent ?? true) &&
                TickerMode.valuesOf(dropContext).enabled;
            if (!canAcceptDrop && _isDraggingFileNotifier.value) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _isDraggingFileNotifier.value) {
                  _isDraggingFileNotifier.value = false;
                }
              });
            }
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
                  _handleDroppedPaths(detail.files.map((f) => f.path).toList()),
                );
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  scrollView,
                  ValueListenableBuilder<bool>(
                    valueListenable: _isDraggingFileNotifier,
                    builder: (context, isDragging, _) => AppDropTargetOverlay(
                      isDragging: canAcceptDrop && isDragging,
                      icon: Icons.folder_zip_outlined,
                      title: l10n.skillDropActiveTitle,
                      subtitle: l10n.skillDropHintTitle,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showImportSkillMenu(BuildContext anchorContext) {
    final l10n = context.l10n;
    final box = anchorContext.findRenderObject() as RenderBox?;
    final position = box != null && box.hasSize
        ? box.localToGlobal(Offset(0, box.size.height + AppSpacing.xs))
        : Offset.zero;
    showAppContextMenu(
      context,
      position: position,
      actions: [
        ContextMenuItem(
          icon: Icons.folder_zip_outlined,
          label: l10n.skillImportArchive,
          onTap: _importFromArchiveOrFile,
        ),
        if (_isDesktop)
          ContextMenuItem(
            icon: Icons.folder_open_outlined,
            label: l10n.skillImportFolder,
            onTap: _importFromFolder,
          ),
        ContextMenuItem(
          icon: Icons.content_paste_outlined,
          label: l10n.skillImportPaste,
          onTap: _importFromPaste,
        ),
      ],
    );
  }

  Widget _buildSkillsSection(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final allSkills = widget.viewModel.availableSkills;
    final categories = widget.viewModel.skillCategories;
    final existingIds = allSkills.map((s) => s.id).toSet();
    _selectedSkillIds.removeWhere((id) => !existingIds.contains(id));

    final hasUncategorized = allSkills.any((s) => s.category.trim().isEmpty);
    final validCategoryKeys = <String>{
      _kAllSkillCategory,
      ...categories,
      if (hasUncategorized) _kUncategorizedSkillCategory,
    };
    final effectiveCategory = validCategoryKeys.contains(_selectedSkillCategory)
        ? _selectedSkillCategory
        : _kAllSkillCategory;

    final filterItems = [
      AppSegmentedItem(value: _SkillFilterMode.all, label: l10n.commonAll),
      AppSegmentedItem(
        value: _SkillFilterMode.builtin,
        label: l10n.settingsBadgeBuiltin,
      ),
      AppSegmentedItem(
        value: _SkillFilterMode.custom,
        label: l10n.commonCustom,
      ),
      AppSegmentedItem(
        value: _SkillFilterMode.packaged,
        label: l10n.skillFilterPackaged,
      ),
    ];

    final categoryItems = <AppSegmentedItem<String>>[
      AppSegmentedItem<String>(
        value: _kAllSkillCategory,
        label: l10n.commonAll,
        badgeLabel: '${allSkills.length}',
      ),
      for (final cat in categories)
        AppSegmentedItem<String>(
          value: cat,
          icon: Icons.folder_outlined,
          label: cat,
          badgeLabel:
              '${allSkills.where((s) => s.category.trim() == cat).length}',
        ),
      if (hasUncategorized)
        AppSegmentedItem<String>(
          value: _kUncategorizedSkillCategory,
          label: l10n.skillCategoryUncategorized,
          badgeLabel:
              '${allSkills.where((s) => s.category.trim().isEmpty).length}',
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final isWide = maxW >= 820;
            final isCompact = maxW < 540;

            final filterExpand = isCompact && maxW >= 340;
            final filterScrollable = isCompact && maxW < 340;
            final filterBar = AppSegmentedCardBar<_SkillFilterMode>(
              items: filterItems,
              selectedValue: _skillFilter,
              minHeight: 28,
              fontSize: isCompact ? 11.5 : 12,
              itemPadding: isCompact
                  ? const EdgeInsets.symmetric(horizontal: AppSpacing.xsSm)
                  : const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
              expand: filterExpand,
              scrollable: filterScrollable,
              onValueChanged: (value) => setState(() => _skillFilter = value),
            );

            final searchField = AppSearchField(
              controller: _skillSearchController,
              hintText: l10n.skillSearchHint,
              height: AppFormMetrics.toolbarHeight,
              fontSize: 12,
              onChanged: (val) => _skillSearchQueryNotifier.value = val,
              onClear: () => _skillSearchQueryNotifier.value = '',
            );

            final selectButton = isCompact
                ? AppIconButton(
                    icon: _isSelectingSkills
                        ? Icons.close_rounded
                        : Icons.checklist_rounded,
                    size: AppFormMetrics.toolbarHeight,
                    iconSize: 16,
                    variant: _isSelectingSkills
                        ? AppIconButtonVariant.tonal
                        : AppIconButtonVariant.outlined,
                    tooltip: _isSelectingSkills
                        ? l10n.cancel
                        : l10n.skillBatchManage,
                    onPressed: allSkills.isEmpty
                        ? null
                        : _toggleSkillSelectionMode,
                  )
                : AppActionButton(
                    icon: _isSelectingSkills
                        ? Icons.close_rounded
                        : Icons.checklist_rounded,
                    label: _isSelectingSkills
                        ? l10n.cancel
                        : l10n.skillBatchManage,
                    variant: _isSelectingSkills
                        ? AppActionButtonVariant.tonal
                        : AppActionButtonVariant.outlined,
                    height: AppFormMetrics.toolbarHeight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                    ),
                    onPressed: allSkills.isEmpty
                        ? null
                        : _toggleSkillSelectionMode,
                  );

            final importButton = Builder(
              builder: (btnCtx) => isCompact
                  ? AppIconButton(
                      icon: Icons.file_upload_outlined,
                      size: AppFormMetrics.toolbarHeight,
                      iconSize: 16,
                      variant: AppIconButtonVariant.outlined,
                      tooltip: l10n.skillDialogImportTitle,
                      onPressed: () => _showImportSkillMenu(btnCtx),
                    )
                  : AppActionButton(
                      icon: Icons.file_upload_outlined,
                      label: l10n.skillDialogImportTitle,
                      variant: AppActionButtonVariant.outlined,
                      height: AppFormMetrics.toolbarHeight,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                      ),
                      onPressed: () => _showImportSkillMenu(btnCtx),
                    ),
            );

            final newButton = isCompact
                ? AppIconButton(
                    icon: Icons.add_rounded,
                    size: AppFormMetrics.toolbarHeight,
                    iconSize: 17,
                    variant: AppIconButtonVariant.primary,
                    tooltip: l10n.skillDialogNewTitle,
                    onPressed: _openNewSkillDialog,
                  )
                : AppActionButton(
                    icon: Icons.add_rounded,
                    label: l10n.skillDialogNewTitle,
                    variant: AppActionButtonVariant.primary,
                    height: AppFormMetrics.toolbarHeight,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                    ),
                    onPressed: _openNewSkillDialog,
                  );

            if (isWide) {
              return Row(
                children: [
                  filterBar,
                  const Spacer(),
                  SizedBox(width: 190, child: searchField),
                  const SizedBox(width: AppSpacing.sm),
                  selectButton,
                  const SizedBox(width: AppSpacing.xsSm),
                  importButton,
                  const SizedBox(width: AppSpacing.xsSm),
                  newButton,
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: searchField),
                    const SizedBox(width: AppSpacing.xsSm),
                    selectButton,
                    const SizedBox(width: AppSpacing.xsSm),
                    importButton,
                    const SizedBox(width: AppSpacing.xsSm),
                    newButton,
                  ],
                ),
                const SizedBox(height: AppSpacing.smMd),
                filterExpand
                    ? filterBar
                    : Align(alignment: Alignment.centerLeft, child: filterBar),
              ],
            );
          },
        ),
        if (categories.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.smMd),
          AppSegmentedPillBar<String>(
            items: categoryItems,
            selectedValue: effectiveCategory,
            variant: AppPillVariant.soft,
            scrollable: true,
            onValueChanged: (value) =>
                setState(() => _selectedSkillCategory = value),
          ),
        ],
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
              final cat = s.category.trim();
              final passCategory = switch (effectiveCategory) {
                _kAllSkillCategory => true,
                _kUncategorizedSkillCategory => cat.isEmpty,
                _ => cat == effectiveCategory,
              };
              if (!passCategory) return false;
              if (query.isEmpty) return true;
              return s.name.toLowerCase().contains(query) ||
                  s.id.toLowerCase().contains(query) ||
                  cat.toLowerCase().contains(query) ||
                  s.description.toLowerCase().contains(query);
            }).toList();

            final allFilteredSelected =
                filtered.isNotEmpty &&
                filtered.every((s) => _selectedSkillIds.contains(s.id));
            final selectedDeletableCount = allSkills
                .where((s) => _selectedSkillIds.contains(s.id) && !s.isBuiltin)
                .length;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isSelectingSkills) ...[
                  AppSoftContainer(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    radius: AppRadius.lg,
                    backgroundColor: colors.elevatedBackground,
                    elevation: AppSurfaceElevation.control,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.skillBatchSelectedCount(
                                _selectedSkillIds.length,
                              ),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            AppActionButton(
                              label: allFilteredSelected
                                  ? l10n.skillBatchDeselectAll
                                  : l10n.skillBatchSelectAll,
                              variant: AppActionButtonVariant.ghost,
                              height: 28,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                              ),
                              onPressed: filtered.isEmpty
                                  ? null
                                  : () => _toggleSelectAllFilteredSkills(
                                      filtered,
                                      !allFilteredSelected,
                                    ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: AppSpacing.xsSm,
                          runSpacing: AppSpacing.xsSm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            AppActionButton(
                              icon: Icons.drive_file_move_outlined,
                              label: l10n.skillBatchSetCategory,
                              variant: AppActionButtonVariant.outlined,
                              height: 30,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.smMd,
                              ),
                              onPressed: _selectedSkillIds.isEmpty
                                  ? null
                                  : _batchSetSkillsCategory,
                            ),
                            AppActionButton(
                              icon: Icons.delete_outline_rounded,
                              label: selectedDeletableCount > 0
                                  ? '${l10n.delete} ($selectedDeletableCount)'
                                  : l10n.delete,
                              variant: AppActionButtonVariant.danger,
                              height: 30,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.smMd,
                              ),
                              onPressed: _selectedSkillIds.isEmpty
                                  ? null
                                  : _batchDeleteSelectedSkills,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (filtered.isEmpty)
                  AppEmptyState(
                    icon: Icons.search_off_rounded,
                    title: l10n.skillNoMatching,
                    isCompact: true,
                  )
                else
                  AppResponsiveGrid(
                    itemCount: filtered.length,
                    itemBuilder: (index, cardWidth) {
                      final skill = filtered[index];
                      final isSelected = _selectedSkillIds.contains(skill.id);
                      return SkillCard(
                        width: cardWidth,
                        skill: skill,
                        isEnabled: _isSelectingSkills && isSelected,
                        showToggleCheckbox: _isSelectingSkills,
                        hideActions: _isSelectingSkills,
                        isOverridden: widget.viewModel.isBuiltinSkillOverridden(
                          skill.id,
                        ),
                        onToggle: _isSelectingSkills
                            ? (_) => _toggleSkillSelected(skill.id)
                            : null,
                        onEdit: _openEditSkillDialog,
                        onExport: _exportSkillPackage,
                        onResetDefault:
                            widget.viewModel.isBuiltinSkillOverridden(skill.id)
                            ? () => _resetBuiltinSkill(skill)
                            : null,
                        onDelete: !skill.isBuiltin
                            ? () => _deleteSkill(skill)
                            : null,
                      );
                    },
                  ),
              ],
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
        final servers = widget.viewModel.config.mcpServers;
        final totalTools = widget.viewModel.discoveredMcpToolCount;
        final isAnyConnecting = servers.any(
          (server) =>
              widget.viewModel.settingsMcpServerState(server.id).status ==
              SettingsMcpConnectionStatus.connecting,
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
                      variant: AppIconButtonVariant.outlined,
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
                      variant: AppIconButtonVariant.outlined,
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
                    variant: AppIconButtonVariant.outlined,
                    tooltip: l10n.mcpImportJson,
                    onPressed: _openImportMcpJsonDialog,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.add_rounded,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.outlined,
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
                      state: _toMcpRuntimeState(
                        widget.viewModel.settingsMcpServerState(server.id),
                      ),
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
