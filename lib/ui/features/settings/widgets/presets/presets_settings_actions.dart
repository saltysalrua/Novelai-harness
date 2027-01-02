part of '../presets_settings_tab.dart';

extension _PresetsSettingsActionsExt on _PresetsSettingsTabState {
  void _enableImportedSkill(String id) {
    if (_draft.currentPreset.isBuiltin) {
      _mutateState(() {});
      showAppToast(
        context,
        message: context.l10n.skillImportedEnableHint,
        tone: AppToastTone.info,
      );
    } else {
      _mutateState(() => _draft.toggleSkill(id, true));
    }
  }

  void _showPresetError(Object error) {
    if (!mounted) return;
    final l10n = context.l10n;
    final message = switch (error) {
      PresetImportException(code: PresetImportError.invalidJson) =>
        l10n.presetImportInvalidJson,
      PresetImportException(
        code: PresetImportError.invalidField,
        :final detail,
      ) =>
        l10n.presetImportInvalidField(detail),
      PresetImportException(
        code: PresetImportError.unknownTool,
        :final detail,
      ) =>
        l10n.presetImportUnknownTool(detail),
      PresetImportException(
        code: PresetImportError.unknownParameter,
        :final detail,
      ) =>
        l10n.presetImportUnknownParameter(detail),
      _ => l10n.presetTransferFailed(error.toString()),
    };
    showAppToast(context, message: message, tone: AppToastTone.error);
  }

  void _copySystemPrompt() {
    unawaited(
      Clipboard.setData(ClipboardData(text: _draft.promptController.text)),
    );
    triggerCopyFeedback();
    showAppToast(
      context,
      message: context.l10n.presetCopiedPrompt,
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  Future<void> _confirmDeletePreset(AgentPreset preset) async {
    if (_draft.presets.length <= 1 || preset.isBuiltin) return;
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.presetConfirmDeleteTitle,
      message: l10n.presetConfirmDeleteMessage(preset.name),
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (confirmed == true && mounted) {
      _mutateState(
        () => _draft.deletePreset(preset.id, l10n.presetDefaultCustomName),
      );
    }
  }

  Future<void> _importPresets() async {
    final controller = widget.controller ?? SettingsController();
    try {
      final file = await controller.pickLocalFile(
        type: PickedFileKind.custom,
        allowedExtensions: const ['json'],
        loadBytes: true,
      );
      if (file == null || !mounted) return;
      final source = file.bytes != null
          ? utf8.decode(file.bytes!)
          : file.path != null
          ? await controller.readLocalFileString(file.path!)
          : null;
      if (!mounted) return;
      if (source == null) {
        throw const PresetImportException(PresetImportError.invalidJson);
      }
      final imported = controller.decodePresets(
        source,
        existing: _draft.presets,
        availableToolNames: widget.viewModel.availableTools.map((t) => t.name),
      );
      _mutateState(
        () => _draft.appendImportedPresets(
          imported,
          context.l10n.presetDefaultCustomName,
        ),
      );
      showAppToast(
        context,
        message: context.l10n.presetImportedDraft(imported.length),
        tone: AppToastTone.success,
      );
    } catch (error) {
      _showPresetError(error);
    } finally {
      if (widget.controller == null) controller.dispose();
    }
  }

  Future<void> _exportPreset() async {
    final controller = widget.controller ?? SettingsController();
    try {
      _draft.syncFromForm(context.l10n.presetDefaultCustomName);
      final encoded = controller.encodePreset(_draft.currentPreset);
      final bytes = Uint8List.fromList(utf8.encode(encoded));
      await controller.saveLocalFileBytes(
        dialogTitle: context.l10n.presetExportButton,
        fileName: 'agent-preset.json',
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
    } catch (error) {
      _showPresetError(error);
    } finally {
      if (widget.controller == null) controller.dispose();
    }
  }

  Future<void> _openNewSkillDialog() async {
    final result = await SkillSettingsActions.openNewSkillDialog(
      context,
      widget.viewModel,
    );
    if (result != null && mounted) _enableImportedSkill(result.id);
  }

  Future<void> _openImportSkillDialog() async {
    final result = await SkillSettingsActions.runInteractiveImportDialog(
      context,
      widget.viewModel,
    );
    if (result != null && mounted) _enableImportedSkill(result.id);
  }

  Future<void> _openEditSkillDialog(Skill skill) async {
    final result = await SkillSettingsActions.openEditSkillDialog(
      context,
      widget.viewModel,
      skill,
      onAfterResetDefault: () {
        if (mounted) _mutateState(() {});
      },
    );
    if (result != null && mounted) {
      _mutateState(() => _draft.replaceSkillReferences(skill.id, result.id));
    }
  }

  Future<void> _resetBuiltinSkill(Skill skill) async {
    final reset = await SkillSettingsActions.resetBuiltinSkill(
      context,
      widget.viewModel,
      skill,
    );
    if (reset && mounted) _mutateState(() {});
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
      _mutateState(() => _draft.replaceSkillReferences(skill.id, null));
    }
  }

  Future<void> _openNewToolDialog() async {
    final result = await AppDialogScaffold.show<CustomAgentTool>(
      context: context,
      builder: (ctx) => const ToolEditorDialog(),
    );
    if (result != null && mounted) {
      await widget.viewModel.saveCustomTool(result);
      _mutateState(() => _draft.toggleTool(result.name, true));
    }
  }

  void _openInspectToolSchemaDialog(AgentTool tool) {
    unawaited(
      AppDialogScaffold.show<void>(
        context: context,
        builder: (ctx) =>
            ToolEditorDialog(tool: tool, isReadOnlySchemaView: true),
      ),
    );
  }

  Future<void> _openEditToolDialog(CustomAgentTool tool) async {
    final result = await AppDialogScaffold.show<CustomAgentTool>(
      context: context,
      builder: (ctx) => ToolEditorDialog(tool: tool),
    );
    if (result != null && mounted) {
      await widget.viewModel.saveCustomTool(result);
      _mutateState(() {});
    }
  }

  Future<void> _deleteTool(AgentTool tool) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.toolConfirmDeleteTitle,
      message: l10n.toolConfirmDeleteMessage(tool.label),
      confirmLabel: l10n.delete,
      isDestructive: true,
    );
    if (confirmed != true || !mounted) return;
    await widget.viewModel.deleteCustomTool(tool.name);
    if (mounted) _mutateState(() => _draft.toggleTool(tool.name, false));
  }

  Widget _buildFilterStrip({
    required TextEditingController controller,
    required String searchHint,
    required bool showSearch,
    required bool showBulkActions,
    required ValueChanged<String> onSearchChanged,
    VoidCallback? onSearchClear,
    required VoidCallback onEnableAll,
    required VoidCallback onDisableAll,
  }) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final searchField = SizedBox(
          width: constraints.maxWidth >= 520 ? 260 : double.infinity,
          child: AppSearchField(
            controller: controller,
            hintText: searchHint,
            height: AppFormMetrics.toolbarHeight,
            fontSize: 12,
            onChanged: onSearchChanged,
            onClear: onSearchClear,
          ),
        );
        final bulkActions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppInlineLink(label: l10n.presetEnableAll, onTap: onEnableAll),
            const SizedBox(width: AppSpacing.xsSm),
            AppInlineLink(label: l10n.presetDisableAll, onTap: onDisableAll),
          ],
        );

        if (showSearch && showBulkActions && constraints.maxWidth >= 520) {
          return Row(children: [searchField, const Spacer(), bulkActions]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showSearch) searchField,
            if (showSearch && showBulkActions)
              const SizedBox(height: AppSpacing.xsSm),
            if (showBulkActions)
              Align(alignment: Alignment.centerRight, child: bulkActions),
          ],
        );
      },
    );
  }

  Widget _buildResponsiveGrid({
    required int itemCount,
    required Widget Function(int index, double cardWidth) itemBuilder,
  }) => AppResponsiveGrid(itemCount: itemCount, itemBuilder: itemBuilder);

  /// 预设表单内带标签的单行输入框
  Widget _buildLabeledField({
    required String label,
    required TextEditingController controller,
    required String hintText,
    bool readOnly = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppFieldLabel(label: label),
        const SizedBox(height: AppSpacing.xsSm),
        AppTextField(
          controller: controller,
          hintText: hintText,
          readOnly: readOnly,
        ),
      ],
    );
  }
}

/// 桌面左侧预设主轨底部轻质图标动作按钮
class _PresetRailActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _PresetRailActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);
    return AppTooltip(
      message: tooltip,
      child: AppTactileSurface(
        tier: AppTactileTier.button,
        onTap: onTap,
        constraints: const BoxConstraints(minHeight: 30),
        borderRadius: radius,
        focusBorderRadius: radius,
        backgroundColor: colors.cardBackground,
        hoverColor: colors.mutedBackground,
        semanticButton: true,
        child: Center(child: Icon(icon, size: 15, color: colors.textSecondary)),
      ),
    );
  }
}
