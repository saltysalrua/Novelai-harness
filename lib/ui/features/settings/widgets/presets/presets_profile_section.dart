part of '../presets_settings_tab.dart';

extension _PresetsProfileSections on _PresetsSettingsTabState {
  Widget _buildPresetSelectionSection(
    BuildContext context,
    AgentPreset currentPreset,
  ) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.settingsSectionPresetSelection,
          trailing: AppControlFlow(
            spacing: 6,
            children: [
              AppActionButton(
                icon: Icons.add_rounded,
                label: l10n.commonNew,
                variant: AppActionButtonVariant.primary,
                height: AppFormMetrics.toolbarHeight,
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
              AppActionButton(
                icon: Icons.copy_rounded,
                label: l10n.copy,
                iconSize: 14,
                height: AppFormMetrics.toolbarHeight,
                onPressed: () => _mutateState(
                  () => _draft.duplicatePreset(
                    currentPreset,
                    duplicateName: l10n.presetDuplicateName(currentPreset.name),
                    fallbackName: l10n.presetDefaultCustomName,
                  ),
                ),
              ),
              AppActionButton(
                icon: Icons.file_open_outlined,
                label: l10n.presetImportButton,
                height: AppFormMetrics.toolbarHeight,
                onPressed: _importPresets,
              ),
              AppActionButton(
                icon: Icons.download_outlined,
                label: l10n.presetExportButton,
                height: AppFormMetrics.toolbarHeight,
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                  variant: AppActionButtonVariant.tonal,
                  iconSize: 14,
                  height: AppFormMetrics.toolbarHeight,
                  onPressed: () => _mutateState(
                    () => _draft.setActivePreset(currentPreset.id),
                  ),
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
        ),
        AppPanelReveal(
          visible: currentPreset.isBuiltin,
          enableBlur: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppSoftContainer(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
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
                  AppInlineLink(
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
                  ),
                ],
              ),
            ),
          ),
        ),
        AppCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          radius: AppRadius.lg,
          backgroundColor: colors.elevatedBackground,
          borderWidth: 0,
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
        ),
      ],
    );
  }
}
