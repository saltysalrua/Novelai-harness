part of '../presets_settings_tab.dart';

extension _PresetsProfileSections on _PresetsSettingsTabState {
  void _addNewPreset() {
    final l10n = context.l10n;
    _mutateState(
      () => _draft.addNewPreset(
        widget.viewModel.availableTools.map((t) => t.name).toList(),
        defaultName: l10n.presetNewName(_draft.presets.length + 1),
        defaultDescription: l10n.presetNewDescription,
        defaultPrompt: l10n.presetNewSystemPrompt,
        fallbackName: l10n.presetDefaultCustomName,
      ),
    );
  }

  void _duplicateCurrentPreset(AgentPreset currentPreset) {
    final l10n = context.l10n;
    _mutateState(
      () => _draft.duplicatePreset(
        currentPreset,
        duplicateName: l10n.presetDuplicateName(currentPreset.name),
        fallbackName: l10n.presetDefaultCustomName,
      ),
    );
  }

  /// 窄屏弹出切换预设 Bottom Sheet（参考账号切换抽屉：图标标题栏、无块感轻盈行与底部新建动作）
  Future<void> _openPresetPickerSheet() async {
    final l10n = context.l10n;
    final colors = context.colors;
    final presets = _draft.snapshotPresets(l10n.presetDefaultCustomName);
    await showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      maxHeightFactor: 0.65,
      header: Row(
        children: [
          Expanded(
            child: AppIconLabel(
              leading: Icon(
                Icons.tune_rounded,
                size: 17,
                color: colors.primary,
              ),
              label: l10n.settingsSwitchPresetTitle,
              gap: 8,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          Text(
            '${presets.length}',
            style: AppTheme.monoStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: colors.textMuted,
            ),
          ),
        ],
      ),
      builder: (sheetContext) => _PresetSwitchBottomSheet(
        presets: presets,
        selectedPresetId: _draft.selectedPresetId,
        activePresetId: _draft.activePresetId,
        onSelect: (presetId) {
          Navigator.of(sheetContext).pop();
          _mutateState(
            () => _draft.switchPreset(presetId, l10n.presetDefaultCustomName),
          );
        },
        onAddNew: () {
          Navigator.of(sheetContext).pop();
          _addNewPreset();
        },
      ),
    );
  }

  /// 宽屏左侧无框预设主轨 (Master Rail，带上下边缘渐隐与底部快捷动作)
  Widget _buildDesktopPresetRail(
    BuildContext context,
    AgentPreset currentPreset,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: 212,
      margin: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        widget.topPadding,
        0,
        AppSpacing.xxl * 3,
      ),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: context.shadowSurface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.assistantSegmentPresets,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                AppActionButton(
                  icon: Icons.add_rounded,
                  label: l10n.commonNew,
                  iconSize: 13,
                  height: 28,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  variant: AppActionButtonVariant.tonal,
                  onPressed: _addNewPreset,
                ),
              ],
            ),
          ),
          Expanded(
            child: AppScrollFadeEdge(
              scrimColor: colors.elevatedBackground,
              child: ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: _draft.presets.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.xs),
                itemBuilder: (context, index) {
                  final preset = _draft.presets[index];
                  final isSelected = preset.id == _draft.selectedPresetId;
                  final isActiveDefault = preset.id == _draft.activePresetId;
                  if (!isSelected || preset.isBuiltin) {
                    return _PresetRailRow(
                      name: preset.name,
                      isBuiltin: preset.isBuiltin,
                      isSelected: isSelected,
                      isActiveDefault: isActiveDefault,
                      defaultBadgeLabel: l10n.presetBadgeActiveDefault,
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
                      return _PresetRailRow(
                        name: liveName,
                        isBuiltin: false,
                        isSelected: true,
                        isActiveDefault: isActiveDefault,
                        defaultBadgeLabel: l10n.presetBadgeActiveDefault,
                        onTap: () {},
                      );
                    },
                  );
                },
              ),
            ),
          ),
          Padding(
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
        ],
      ),
    );
  }

  /// 窄屏顶部折叠预设选择器条 (`当前预设 ⌄` + `新建` + 快捷操作行)
  Widget _buildNarrowPresetSelectorBar(
    BuildContext context,
    AgentPreset currentPreset,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isActiveDefault = currentPreset.id == _draft.activePresetId;

    Widget buildSelectorCard(String displayName) {
      return AppTactileSurface(
        key: const ValueKey('presets_narrow_preset_selector'),
        tier: AppTactileTier.button,
        onTap: _openPresetPickerSheet,
        borderRadius: BorderRadius.circular(AppRadius.md),
        focusBorderRadius: BorderRadius.circular(AppRadius.md),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        backgroundColor: colors.elevatedBackground,
        hoverColor: colors.mutedBackground,
        boxShadow: context.shadowControl,
        semanticButton: true,
        child: Row(
          children: [
            if (currentPreset.isBuiltin) ...[
              Icon(
                Icons.lock_outline_rounded,
                size: 14,
                color: colors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            Expanded(
              child: Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (isActiveDefault) ...[
              const SizedBox(width: AppSpacing.xs),
              AppBadge(
                label: l10n.presetBadgeActiveDefault,
                variant: AppBadgeVariant.primary,
                fontSize: 10,
              ),
            ],
            const SizedBox(width: AppSpacing.xs),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: colors.textSecondary,
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: currentPreset.isBuiltin
                  ? buildSelectorCard(currentPreset.name)
                  : ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _draft.nameController,
                      builder: (context, value, _) {
                        final liveName = value.text.trim().isEmpty
                            ? l10n.presetDefaultCustomName
                            : value.text.trim();
                        return buildSelectorCard(liveName);
                      },
                    ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppActionButton(
              icon: Icons.add_rounded,
              label: l10n.commonNew,
              height: 38,
              variant: AppActionButtonVariant.tonal,
              onPressed: _addNewPreset,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AppControlFlow(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            AppActionButton(
              icon: Icons.copy_rounded,
              label: l10n.copy,
              iconSize: 14,
              height: 30,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => _duplicateCurrentPreset(currentPreset),
            ),
            AppActionButton(
              icon: Icons.file_open_outlined,
              label: l10n.presetImportButton,
              iconSize: 14,
              height: 30,
              variant: AppActionButtonVariant.tonal,
              onPressed: _importPresets,
            ),
            AppActionButton(
              icon: Icons.download_outlined,
              label: l10n.presetExportButton,
              iconSize: 14,
              height: 30,
              variant: AppActionButtonVariant.tonal,
              onPressed: _exportPreset,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPresetProfileSection(
    BuildContext context,
    AgentPreset currentPreset,
    bool isSelectedActive,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppSettingGroup(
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
              variant: AppActionButtonVariant.tonal,
              iconSize: 14,
              height: AppFormMetrics.toolbarHeight,
              onPressed: () =>
                  _mutateState(() => _draft.setActivePreset(currentPreset.id)),
            ),
          if (_draft.presets.length > 1 && !currentPreset.isBuiltin)
            AppIconButton(
              icon: Icons.delete_outline_rounded,
              iconSize: 17,
              size: AppFormMetrics.toolbarHeight,
              variant: AppIconButtonVariant.ghost,
              iconColor: colors.error,
              tooltip: l10n.presetDeleteTooltip,
              onPressed: () => _confirmDeletePreset(currentPreset),
            ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      spacing: AppSpacing.md,
      children: [
        AppPanelReveal(
          visible: currentPreset.isBuiltin,
          enableBlur: false,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              boxShadow: context.shadowControl,
            ),
            child: LayoutBuilder(
              builder: (context, boxConstraints) {
                final actionLink = AppInlineLink(
                  label: l10n.presetDuplicateToEdit,
                  icon: Icons.copy_rounded,
                  onTap: () => _mutateState(
                    () => _draft.duplicatePreset(
                      currentPreset,
                      duplicateName: l10n.presetDuplicateName(
                        currentPreset.name,
                      ),
                      fallbackName: l10n.presetDefaultCustomName,
                    ),
                  ),
                );
                if (boxConstraints.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 15,
                            color: colors.textMuted,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              l10n.presetBuiltinNotice,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Align(
                        alignment: Alignment.centerRight,
                        child: actionLink,
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 15,
                      color: colors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        l10n.presetBuiltinNotice,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    actionLink,
                  ],
                );
              },
            ),
          ),
        ),
        LayoutBuilder(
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
                      const SizedBox(width: AppSpacing.md),
                      Expanded(flex: 6, child: descField),
                    ],
                  )
                else ...[
                  nameField,
                  const SizedBox(height: 10),
                  descField,
                ],
                const SizedBox(height: AppSpacing.md),
                AppFieldLabel(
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
                          swapKey: isCopied,
                          enableBlur: false,
                          child: isCopied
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
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          l10n.canvasActionCopyPrompt,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: isCopied ? colors.success : colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                AppTextField(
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
      ],
    );
  }
}
