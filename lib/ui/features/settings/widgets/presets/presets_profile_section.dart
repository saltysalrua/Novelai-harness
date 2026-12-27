part of '../presets_settings_tab.dart';

extension _PresetsProfileSections on _PresetsSettingsTabState {
  Widget _buildPresetSelectionSection(
    BuildContext context,
    AgentPreset currentPreset,
  ) {
    final l10n = context.l10n;
    final colors = context.colors;
    return AppSettingGroup(
      title: l10n.settingsSectionPresetSelection,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            icon: Icons.copy_rounded,
            size: 30,
            iconSize: 15,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.tonal,
            tooltip: l10n.copy,
            onPressed: () => _mutateState(
              () => _draft.duplicatePreset(
                currentPreset,
                duplicateName: l10n.presetDuplicateName(currentPreset.name),
                fallbackName: l10n.presetDefaultCustomName,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          AppIconButton(
            icon: Icons.file_open_outlined,
            size: 30,
            iconSize: 15,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.tonal,
            tooltip: l10n.presetImportButton,
            onPressed: _importPresets,
          ),
          const SizedBox(width: AppSpacing.xs),
          AppIconButton(
            icon: Icons.download_outlined,
            size: 30,
            iconSize: 15,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.tonal,
            tooltip: l10n.presetExportButton,
            onPressed: _exportPreset,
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
            tooltip: l10n.commonNew,
            onPressed: () => _mutateState(
              () => _draft.addNewPreset(
                widget.viewModel.availableTools.map((t) => t.name).toList(),
                defaultName: l10n.presetNewName(_draft.presets.length + 1),
                defaultDescription: l10n.presetNewDescription,
                defaultPrompt: l10n.presetNewSystemPrompt,
                fallbackName: l10n.presetDefaultCustomName,
              ),
            ),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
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
                onTap: () => _mutateState(
                  () => _draft.switchPreset(p.id, l10n.presetDefaultCustomName),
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
