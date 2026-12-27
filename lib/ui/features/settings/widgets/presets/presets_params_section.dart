part of '../presets_settings_tab.dart';

extension _PresetsParamsSection on _PresetsSettingsTabState {
  Widget _buildModifiableParamsSection(
    BuildContext context, {
    required AgentPreset currentPreset,
    required int enabledParamCount,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title:
              '${l10n.settingsSectionModifiableParams} ($enabledParamCount/${PresetParamKeys.all.length})',
          trailing: !currentPreset.isBuiltin
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppInlineLink(
                      label: l10n.presetEnableAll,
                      onTap: () => _mutateState(
                        () => _draft.setAllParams(
                          PresetParamKeys.all,
                          l10n.presetDefaultCustomName,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppInlineLink(
                      label: l10n.presetDisableAll,
                      onTap: () => _mutateState(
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
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: PresetParamKeys.all.map((key) {
              final isAllowed = currentPreset.isParamModifiable(key);
              final label = switch (key) {
                PresetParamKeys.prompt => l10n.presetParamPrompt,
                PresetParamKeys.negativePrompt =>
                  l10n.metadataNegativePromptTitle,
                PresetParamKeys.model => l10n.paramsSectionModel,
                PresetParamKeys.resolution => l10n.resolutionTitle,
                PresetParamKeys.width => l10n.presetParamWidth,
                PresetParamKeys.height => l10n.presetParamHeight,
                PresetParamKeys.steps => l10n.paramsSteps,
                PresetParamKeys.scale => l10n.presetParamScale,
                PresetParamKeys.cfgRescale => l10n.presetParamCfgRescale,
                PresetParamKeys.sampler => l10n.paramsSectionSampler,
                PresetParamKeys.noiseSchedule =>
                  l10n.paramsSectionNoiseSchedule,
                PresetParamKeys.qualityPreset => l10n.presetParamQualityPreset,
                PresetParamKeys.characterAiPosition =>
                  l10n.presetParamCharacterAiPosition,
                _ => PresetParamKeys.getLabel(key),
              };
              return AppToolChip(
                label: label,
                isSelected: isAllowed,
                variant: AppToolChipVariant.tinted,
                unselectedBackgroundColor: colors.cardBackground,
                borderColor: context.flatFallbackBorderColor,
                onTap: currentPreset.isBuiltin
                    ? null
                    : () => _mutateState(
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
    );
  }
}
