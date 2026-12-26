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
    _copyPromptTimer?.cancel();
    _mutateState(() => _copiedPrompt = true);
    _copyPromptTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) _mutateState(() => _copiedPrompt = false);
    });
    showAppToast(
      context,
      message: context.l10n.presetCopiedPrompt,
      tone: AppToastTone.success,
      duration: const Duration(milliseconds: 1400),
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
        type: PickedFileKind.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
        isMobile: _isMobile,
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
    final l10n = context.l10n;
    final source = await AppDialogScaffold.show<_SkillImportSource>(
      context: context,
      builder: (ctx) => AppDialogScaffold(
        minimalChrome: true,
        title: l10n.skillDialogImportTitle,
        width: 460,
        body: Padding(
          padding: const EdgeInsets.fromLTRB(
            22,
            AppSpacing.sm,
            22,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ImportOptionCard(
                icon: Icons.file_open_outlined,
                title: l10n.skillImportFile,
                onTap: () => Navigator.of(ctx).pop(_SkillImportSource.file),
              ),
              if (_isDesktop) ...[
                const SizedBox(height: AppSpacing.sm),
                _ImportOptionCard(
                  icon: Icons.folder_open_outlined,
                  title: l10n.skillImportFolder,
                  onTap: () => Navigator.of(ctx).pop(_SkillImportSource.folder),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              _ImportOptionCard(
                icon: Icons.content_paste_outlined,
                title: l10n.skillImportPaste,
                onTap: () => Navigator.of(ctx).pop(_SkillImportSource.paste),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      SkillPackage? package;
      if (source == _SkillImportSource.file) {
        // 移动端 .skill 无标准 MIME，且部分 SAF 文档不暴露本地路径，需同时拉取 bytes 并保留原始文件名。
        final file = await widget.viewModel.pickLocalFile(
          type: _isMobile ? PickedFileKind.any : PickedFileKind.custom,
          allowedExtensions: _isMobile ? null : const ['zip', 'skill', 'md'],
          loadBytes: _isMobile,
        );
        if (file == null || !mounted) return;
        final bytes = file.bytes;
        if (bytes != null && bytes.isNotEmpty) {
          package = await widget.viewModel.readSkillImportBytes(
            bytes,
            file.name,
          );
        } else {
          final path = file.path;
          if (path == null || path.isEmpty) {
            throw FormatException(l10n.skillFileUnreadable);
          }
          package = await widget.viewModel.readSkillImportFile(
            path,
            filename: file.name,
          );
        }
      } else if (source == _SkillImportSource.folder) {
        final path = await widget.viewModel.pickLocalDirectory();
        if (path == null || !mounted) return;
        package = await widget.viewModel.readSkillImportDirectory(path);
      }
      if (!mounted) return;
      final imported = package;
      final result = await AppDialogScaffold.show<Skill>(
        context: context,
        builder: (ctx) => SkillEditorDialog(
          skill: imported?.skill,
          isImportMode: true,
          initialRawMode: imported == null,
          previewFiles: imported?.files,
          onSave: (skill) async {
            if (imported == null) {
              await widget.viewModel.saveCustomSkill(skill, requireNew: true);
            } else {
              await widget.viewModel.importSkillPackage(imported, skill);
            }
          },
        ),
      );
      if (result != null && mounted) _enableImportedSkill(result.id);
    } catch (error) {
      _showSkillError(error);
    }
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
            height: SettingsMetrics.toolbarHeight,
            fontSize: 12,
            onChanged: onSearchChanged,
            onClear: onSearchClear,
          ),
        );
        final bulkActions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsInlineLink(label: l10n.presetEnableAll, onTap: onEnableAll),
            const SizedBox(width: 6),
            SettingsInlineLink(
              label: l10n.presetDisableAll,
              onTap: onDisableAll,
            ),
          ],
        );

        if (showSearch && showBulkActions && constraints.maxWidth >= 520) {
          return Row(children: [searchField, const Spacer(), bulkActions]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showSearch) searchField,
            if (showSearch && showBulkActions) const SizedBox(height: 6),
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
  }) => SettingsResponsiveGrid(itemCount: itemCount, itemBuilder: itemBuilder);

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
        SettingsFieldLabel(label: label),
        const SizedBox(height: 6),
        SettingsTextField(
          controller: controller,
          hintText: hintText,
          readOnly: readOnly,
        ),
      ],
    );
  }
}

/// 顶部预设快捷切换胶囊
class _PresetPill extends StatelessWidget {
  final AgentPreset preset;
  final bool isSelected;
  final bool isActiveDefault;
  final String defaultBadgeLabel;
  final VoidCallback onTap;

  const _PresetPill({
    required this.preset,
    required this.isSelected,
    required this.isActiveDefault,
    required this.defaultBadgeLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SettingsSelectionPill(
      label: preset.name,
      isSelected: isSelected,
      leading: preset.isBuiltin
          ? Icon(
              Icons.lock_outline_rounded,
              size: 12.5,
              color: isSelected ? colors.primary : colors.textMuted,
            )
          : null,
      trailing: isActiveDefault
          ? AppBadge(
              label: defaultBadgeLabel,
              variant: isSelected
                  ? AppBadgeVariant.primary
                  : AppBadgeVariant.neutral,
              fontSize: 9.5,
            )
          : null,
      onTap: onTap,
    );
  }
}

/// 技能导入方式选择卡片 (Notion 风格可点击选项行)
class _ImportOptionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _ImportOptionCard({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: AppSpacing.md,
      ),
      radius: AppRadius.md,
      backgroundColor: colors.elevatedBackground,
      borderColor: colors.borderDefault,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.primaryTint,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(icon, size: 17, color: colors.primary),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(Icons.chevron_right_rounded, size: 18, color: colors.textMuted),
        ],
      ),
    );
  }
}
