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
      builder: (sheetContext) => SettingsSwitchBottomSheet<AgentPreset>(
        items: presets,
        isSelected: (preset) => preset.id == _draft.selectedPresetId,
        searchHintText: l10n.settingsSearchPresetHint,
        matchesQuery: (preset, query) =>
            preset.name.toLowerCase().contains(query) ||
            preset.description.toLowerCase().contains(query),
        titleOf: (preset) => preset.name,
        leadingBuilder: (context, preset, isSelected) {
          if (!preset.isBuiltin) return null;
          final sheetColors = context.colors;
          return Icon(
            Icons.lock_outline_rounded,
            size: 13.5,
            color: isSelected ? sheetColors.primary : sheetColors.textMuted,
          );
        },
        subtitleBuilder: (context, preset, isSelected) {
          final isActiveDefault = preset.id == _draft.activePresetId;
          final desc = preset.description.trim();
          if (!isActiveDefault && desc.isEmpty) return null;
          final sheetColors = context.colors;
          return Row(
            children: [
              if (isActiveDefault) ...[
                AppBadge(
                  label: l10n.presetBadgeActiveDefault,
                  shape: AppBadgeShape.rounded,
                  variant: isSelected
                      ? AppBadgeVariant.primary
                      : AppBadgeVariant.neutral,
                  fontSize: 10,
                ),
                if (desc.isNotEmpty) const SizedBox(width: AppSpacing.sm),
              ],
              if (desc.isNotEmpty)
                Expanded(
                  child: Text(
                    desc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: sheetColors.textMuted,
                    ),
                  ),
                ),
            ],
          );
        },
        onSelect: (preset) {
          Navigator.of(sheetContext).pop();
          _mutateState(
            () => _draft.switchPreset(preset.id, l10n.presetDefaultCustomName),
          );
        },
        onAddNew: () {
          Navigator.of(sheetContext).pop();
          _addNewPreset();
        },
      ),
    );
  }

  /// 窄屏弹出预设管理菜单（复制 / 导入 / 导出 / 删除）
  void _openNarrowPresetActionsMenu(
    BuildContext buttonContext,
    AgentPreset currentPreset,
  ) {
    final l10n = context.l10n;
    final renderObj = buttonContext.findRenderObject();
    if (renderObj is! RenderBox) return;
    final bottomRight = renderObj.localToGlobal(
      Offset(renderObj.size.width, renderObj.size.height + AppSpacing.xsSm),
    );
    final canDelete = _draft.presets.length > 1 && !currentPreset.isBuiltin;
    showAppContextMenu(
      buttonContext,
      position: bottomRight,
      actions: [
        ContextMenuItem(
          icon: Icons.copy_rounded,
          label: l10n.copy,
          onTap: () => _duplicateCurrentPreset(currentPreset),
        ),
        ContextMenuItem(
          icon: Icons.file_open_outlined,
          label: l10n.presetImportButton,
          onTap: _importPresets,
        ),
        ContextMenuItem(
          icon: Icons.download_outlined,
          label: l10n.presetExportButton,
          onTap: _exportPreset,
        ),
        if (canDelete) ...[
          const ContextMenuDivider(),
          ContextMenuItem(
            icon: Icons.delete_outline_rounded,
            label: l10n.presetDeleteTooltip,
            isDestructive: true,
            onTap: () => _confirmDeletePreset(currentPreset),
          ),
        ],
      ],
    );
  }

  /// 窄屏顶部单行预设控制条 (`当前预设 ⌄` + `+` + `⋯`)
  Widget _buildNarrowPresetSelectorBar(
    BuildContext context,
    AgentPreset currentPreset,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;

    Widget buildSelectorCard(String displayName) {
      return SizedBox(
        height: 38,
        child: AppTactileSurface(
          key: const ValueKey('presets_narrow_preset_selector'),
          tier: AppTactileTier.button,
          onTap: _openPresetPickerSheet,
          borderRadius: BorderRadius.circular(AppRadius.md),
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          backgroundColor: colors.elevatedBackground,
          hoverColor: colors.mutedBackground,
          borderColor: context.flatFallbackBorderColor,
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
                const SizedBox(width: AppSpacing.xsSm),
              ],
              Expanded(
                child: Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      );
    }

    return Row(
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
        const SizedBox(width: AppSpacing.xsSm),
        AppIconButton(
          icon: Icons.add_rounded,
          size: 38,
          iconSize: 18,
          radius: AppRadius.md,
          variant: AppIconButtonVariant.tonal,
          tooltip: l10n.commonNew,
          onPressed: _addNewPreset,
        ),
        const SizedBox(width: AppSpacing.xsSm),
        Builder(
          builder: (buttonContext) => AppIconButton(
            icon: Icons.more_horiz_rounded,
            size: 38,
            iconSize: 18,
            radius: AppRadius.md,
            variant: AppIconButtonVariant.tonal,
            tooltip: l10n.sessionMoreActions,
            onPressed: () =>
                _openNarrowPresetActionsMenu(buttonContext, currentPreset),
          ),
        ),
      ],
    );
  }

  Widget _buildPresetProfileSection(
    BuildContext context,
    AgentPreset currentPreset,
    bool isSelectedActive, {
    required bool showDeleteButton,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.settingsSectionPresetProfile,
      trailing: AppControlFlow(
        spacing: AppSpacing.xsSm,
        children: [
          if (isSelectedActive)
            AppBadge(
              icon: Icons.check_circle_outline_rounded,
              label: l10n.presetBadgeActiveDefault,
              variant: AppBadgeVariant.primary,
              fontSize: 11,
              animate: false,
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
          if (showDeleteButton &&
              _draft.presets.length > 1 &&
              !currentPreset.isBuiltin)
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
      spacing: 0,
      children: [
        AppPanelReveal(
          visible: currentPreset.isBuiltin,
          enableBlur: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: AppSoftContainer(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              radius: AppRadius.md,
              backgroundColor: colors.cardBackground,
              elevation: AppSurfaceElevation.control,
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
                  const SizedBox(height: AppSpacing.smMd),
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
                      vertical: AppSpacing.xxs,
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
                const SizedBox(height: AppSpacing.xsSm),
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
