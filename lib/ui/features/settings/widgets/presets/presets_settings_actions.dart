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
            const SizedBox(width: 6),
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
        const SizedBox(height: 6),
        AppTextField(
          controller: controller,
          hintText: hintText,
          readOnly: readOnly,
        ),
      ],
    );
  }
}

/// 桌面左侧无框预设列表行
class _PresetRailRow extends StatelessWidget {
  final String name;
  final bool isBuiltin;
  final bool isSelected;
  final bool isActiveDefault;
  final String defaultBadgeLabel;
  final VoidCallback onTap;

  const _PresetRailRow({
    required this.name,
    required this.isBuiltin,
    required this.isSelected,
    required this.isActiveDefault,
    required this.defaultBadgeLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      backgroundColor: isSelected ? colors.primaryTint : Colors.transparent,
      hoverColor: isSelected ? colors.primaryTint : colors.cardBackground,
      semanticButton: true,
      semanticSelected: isSelected,
      child: Row(
        children: [
          if (isBuiltin) ...[
            Icon(
              Icons.lock_outline_rounded,
              size: 12.5,
              color: isSelected ? colors.primary : colors.textMuted,
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.textPrimary,
              ),
            ),
          ),
          if (isActiveDefault) ...[
            const SizedBox(width: AppSpacing.xs),
            AppTooltip(
              message: defaultBadgeLabel,
              child: Icon(
                Icons.check_circle_rounded,
                size: 13.5,
                color: colors.primary,
              ),
            ),
          ],
        ],
      ),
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

/// 窄屏切换预设底栏 Sheet（带搜索、内置锁、默认徽标与上下渐隐）
class _PresetSwitchBottomSheet extends StatefulWidget {
  final List<AgentPreset> presets;
  final String selectedPresetId;
  final String activePresetId;
  final ValueChanged<String> onSelect;

  const _PresetSwitchBottomSheet({
    required this.presets,
    required this.selectedPresetId,
    required this.activePresetId,
    required this.onSelect,
  });

  @override
  State<_PresetSwitchBottomSheet> createState() =>
      _PresetSwitchBottomSheetState();
}

class _PresetSwitchBottomSheetState extends State<_PresetSwitchBottomSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final filtered = _query.isEmpty
        ? widget.presets
        : widget.presets
              .where(
                (p) =>
                    p.name.toLowerCase().contains(_query) ||
                    p.description.toLowerCase().contains(_query),
              )
              .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.settingsSwitchPresetTitle,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Text(
                '${widget.presets.length}',
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          AppSearchField(
            hintText: l10n.settingsSearchPresetHint,
            debounceDuration: const Duration(milliseconds: 120),
            onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
          ),
          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: AppScrollFadeEdge(
              scrimColor: colors.cardBackground,
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: filtered.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.xs),
                itemBuilder: (context, index) {
                  final preset = filtered[index];
                  final isSelected = preset.id == widget.selectedPresetId;
                  final isActiveDefault = preset.id == widget.activePresetId;
                  return AppTactileSurface(
                    tier: AppTactileTier.row,
                    onTap: () => widget.onSelect(preset.id),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    backgroundColor: isSelected
                        ? colors.primaryTint
                        : colors.elevatedBackground,
                    hoverColor: isSelected
                        ? colors.primaryTint
                        : colors.mutedBackground,
                    semanticButton: true,
                    semanticSelected: isSelected,
                    child: Row(
                      children: [
                        if (preset.isBuiltin) ...[
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: isSelected
                                ? colors.primary
                                : colors.textMuted,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Expanded(
                          child: Text(
                            preset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isSelected
                                  ? colors.primary
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                        if (isActiveDefault) ...[
                          const SizedBox(width: AppSpacing.sm),
                          AppBadge(
                            label: l10n.presetBadgeActiveDefault,
                            variant: isSelected
                                ? AppBadgeVariant.primary
                                : AppBadgeVariant.neutral,
                            fontSize: 10,
                          ),
                        ],
                        if (isSelected) ...[
                          const SizedBox(width: AppSpacing.sm),
                          Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: colors.primary,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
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
      borderWidth: 0,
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
