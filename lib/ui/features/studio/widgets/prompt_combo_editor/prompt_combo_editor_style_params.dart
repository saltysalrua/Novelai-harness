part of '../prompt_combo_edit_dialog.dart';

/// 词组合编辑弹窗：画风专属「模型参数与官方预设」配置区块。
extension _PromptComboEditorStyleParams on _PromptComboEditDialogState {
  static const String _followSentinel = '__follow__';

  Widget _buildStyleParamsSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = _styleParams;
    final count = params.fieldCount;
    final title = count > 0
        ? '${l10n.libraryEditStyleParamsTitle} ($count)'
        : l10n.libraryEditStyleParamsTitle;

    return AppCollapsibleSection(
      title: title,
      isExpanded: _styleParamsExpanded,
      onExpansionChanged: (v) => _mutateState(() => _styleParamsExpanded = v),
      isCard: true,
      outlined: false,
      backgroundColor: colors.elevatedBackground,
      radius: AppRadius.md,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.sm,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.smMd,
        AppSpacing.xs,
        AppSpacing.smMd,
        AppSpacing.smMd,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppToolChip(
            icon: Icons.input_rounded,
            label: l10n.libraryEditFillStyleParamsFromWorkbench,
            variant: AppToolChipVariant.tinted,
            fontSize: 11,
            iconSize: 12.5,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            onTap: _fillStyleParamsFromCurrentWorkspace,
          ),
          AppMorphVisibility(
            visible: params.isNotEmpty,
            leadingGap: AppSpacing.xs,
            child: AppIconButton(
              icon: Icons.close_rounded,
              size: 24,
              iconSize: 14,
              iconColor: colors.textMuted,
              variant: AppIconButtonVariant.ghost,
              tooltip: l10n.clear,
              onPressed: () => _mutateState(
                () => _styleParams = const PromptLibraryStyleParams(),
              ),
            ),
          ),
        ],
      ),
      child: _buildStyleParamsBody(context),
    );
  }

  Widget _buildStyleParamsBody(BuildContext context) {
    final l10n = context.l10n;
    final params = _styleParams;
    final followLabel = l10n.libraryEditStyleParamsFollowWorkbench;

    final qualityOptions = params.model != null
        ? NovelAiQualityTagsHelper.getAvailablePresets(params.model!)
        : const ['Standard', 'Light', 'None'];
    final ucValue = params.ucPresetKey ?? _followSentinel;
    final qualityValue =
        (params.qualityPreset != null &&
            qualityOptions.contains(params.qualityPreset))
        ? params.qualityPreset!
        : _followSentinel;
    final modelValue = params.model?.id ?? _followSentinel;
    final effortValue = params.effort?.id ?? _followSentinel;
    final samplerValue = params.sampler?.id ?? _followSentinel;
    final scheduleValue = params.noiseSchedule?.id ?? _followSentinel;
    final showEffort = params.model == null || params.model == NaiModel.v5Full;
    final isMediumEffort = showEffort && params.effort == NaiEffort.medium;

    Widget buildDropdownField({
      required String label,
      required String value,
      required List<AppDropdownItem<String>> items,
      required ValueChanged<String> onChanged,
      bool enabled = true,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StyleParamFieldCaption(text: label),
          const SizedBox(height: AppSpacing.xs),
          AppDropdown<String>(
            value: value,
            items: items,
            variant: AppDropdownVariant.compact,
            enabled: enabled,
            onChanged: onChanged,
          ),
        ],
      );
    }

    final ucField = buildDropdownField(
      label: l10n.promptsUcPreset,
      value: ucValue,
      items: [
        AppDropdownItem(value: _followSentinel, label: followLabel),
        for (final preset in NovelAiUndesiredContentHelper.availablePresets)
          AppDropdownItem(
            value: preset,
            label: promptPresetLabel(context, preset),
          ),
      ],
      onChanged: (v) => _mutateState(() {
        _styleParams = v == _followSentinel
            ? _styleParams.copyWith(clearUcPresetKey: true)
            : _styleParams.copyWith(ucPresetKey: v);
      }),
    );

    final qualityField = buildDropdownField(
      label: l10n.promptsQualityTags,
      value: qualityValue,
      items: [
        AppDropdownItem(value: _followSentinel, label: followLabel),
        for (final preset in qualityOptions)
          AppDropdownItem(
            value: preset,
            label: promptPresetLabel(context, preset),
          ),
      ],
      onChanged: (v) => _mutateState(() {
        _styleParams = v == _followSentinel
            ? _styleParams.copyWith(clearQualityPreset: true)
            : _styleParams.copyWith(qualityPreset: v);
      }),
    );

    final modelField = buildDropdownField(
      label: l10n.paramsSectionModel,
      value: modelValue,
      items: [
        AppDropdownItem(value: _followSentinel, label: followLabel),
        for (final m in NaiModel.values)
          AppDropdownItem(
            value: m.id,
            label: m.label.replaceFirst('NAI-Diffusion-', ''),
          ),
      ],
      onChanged: (v) => _mutateState(() {
        if (v == _followSentinel) {
          _styleParams = _styleParams.copyWith(clearModel: true);
        } else {
          final parsed = PromptLibraryStyleParams.parseModelOrNull(v);
          _styleParams = _styleParams.copyWith(model: parsed);
        }
      }),
    );

    final effortField = buildDropdownField(
      label: l10n.paramsEffort,
      value: effortValue,
      items: [
        AppDropdownItem(value: _followSentinel, label: followLabel),
        AppDropdownItem(value: NaiEffort.high.id, label: l10n.paramsEffortHigh),
        AppDropdownItem(
          value: NaiEffort.medium.id,
          label: l10n.paramsEffortMedium,
        ),
      ],
      onChanged: (v) => _mutateState(() {
        if (v == _followSentinel) {
          _styleParams = _styleParams.copyWith(clearEffort: true);
        } else {
          _styleParams = _styleParams.copyWith(
            effort: PromptLibraryStyleParams.parseEffortOrNull(v),
          );
        }
      }),
    );

    final samplerField = buildDropdownField(
      label: l10n.paramsSectionSampler,
      value: samplerValue,
      enabled: !isMediumEffort,
      items: [
        AppDropdownItem(value: _followSentinel, label: followLabel),
        for (final s in NaiSampler.values)
          AppDropdownItem(value: s.id, label: s.label),
      ],
      onChanged: (v) => _mutateState(() {
        if (v == _followSentinel) {
          _styleParams = _styleParams.copyWith(clearSampler: true);
        } else {
          _styleParams = _styleParams.copyWith(
            sampler: PromptLibraryStyleParams.parseSamplerOrNull(v),
          );
        }
      }),
    );

    final scheduleField = buildDropdownField(
      label: l10n.paramsSectionNoiseSchedule,
      value: scheduleValue,
      items: [
        AppDropdownItem(value: _followSentinel, label: followLabel),
        for (final n in NoiseSchedule.values)
          AppDropdownItem(value: n.id, label: n.label),
      ],
      onChanged: (v) => _mutateState(() {
        if (v == _followSentinel) {
          _styleParams = _styleParams.copyWith(clearNoiseSchedule: true);
        } else {
          _styleParams = _styleParams.copyWith(
            noiseSchedule: PromptLibraryStyleParams.parseNoiseScheduleOrNull(v),
          );
        }
      }),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCols = constraints.maxWidth >= 340;

        Widget pairRow(Widget left, Widget right) {
          if (!twoCols) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                left,
                const SizedBox(height: AppSpacing.sm),
                right,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: AppSpacing.smMd),
              Expanded(child: right),
            ],
          );
        }

        final halfWidth = ((constraints.maxWidth - AppSpacing.smMd) / 2).clamp(
          0.0,
          double.infinity,
        );
        final modelAndEffort = twoCols
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: modelField),
                  AppPanelReveal(
                    visible: showEffort,
                    axis: Axis.horizontal,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.micro,
                    enableBlur: false,
                    child: SizedBox(
                      width: halfWidth + AppSpacing.smMd,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(width: AppSpacing.smMd),
                          Expanded(child: effortField),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  modelField,
                  AppPanelReveal(
                    visible: showEffort,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.micro,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: effortField,
                    ),
                  ),
                ],
              );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pairRow(ucField, qualityField),
            const SizedBox(height: AppSpacing.smMd),
            modelAndEffort,
            AppPanelReveal(
              visible: isMediumEffort,
              alignment: Alignment.topLeft,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  l10n.paramsEffortMediumHint,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.smMd),
            pairRow(samplerField, scheduleField),
            const SizedBox(height: AppSpacing.smMd),
            ValueListenableBuilder<PromptLibraryStyleParams>(
              valueListenable: _styleParamsNotifier,
              builder: (context, liveParams, _) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _OptionalNumericParamRow(
                      label: l10n.paramsSteps,
                      enabled: liveParams.steps != null,
                      followLabel: followLabel,
                      onToggle: (checked) => _mutateState(() {
                        _styleParams = checked
                            ? _styleParams.copyWith(
                                steps: widget.viewModel.params.steps.clamp(
                                  1,
                                  50,
                                ),
                              )
                            : _styleParams.copyWith(clearSteps: true);
                      }),
                      slider: AppNumberSlider.integer(
                        title: l10n.paramsSteps,
                        value:
                            liveParams.steps ??
                            widget.viewModel.params.steps.clamp(1, 50),
                        min: 1,
                        max: 50,
                        enabled: !isMediumEffort,
                        onChanged: (v) {
                          _styleParamsNotifier.value = _styleParams.copyWith(
                            steps: v,
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xsSm),
                    _OptionalNumericParamRow(
                      label: l10n.paramsPromptGuidance,
                      enabled: liveParams.scale != null,
                      followLabel: followLabel,
                      onToggle: (checked) => _mutateState(() {
                        _styleParams = checked
                            ? _styleParams.copyWith(
                                scale: widget.viewModel.params.scale
                                    .clamp(1.0, 15.0)
                                    .toDouble(),
                              )
                            : _styleParams.copyWith(clearScale: true);
                      }),
                      slider: AppNumberSlider(
                        title: l10n.paramsPromptGuidance,
                        value:
                            liveParams.scale ??
                            widget.viewModel.params.scale
                                .clamp(1.0, 15.0)
                                .toDouble(),
                        min: 1.0,
                        max: 15.0,
                        fractionDigits: 1,
                        onChanged: (v) {
                          _styleParamsNotifier.value = _styleParams.copyWith(
                            scale: v,
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xsSm),
                    _OptionalNumericParamRow(
                      label: l10n.paramsPromptGuidanceRescale,
                      enabled: liveParams.cfgRescale != null,
                      followLabel: followLabel,
                      onToggle: (checked) => _mutateState(() {
                        _styleParams = checked
                            ? _styleParams.copyWith(
                                cfgRescale: widget.viewModel.params.cfgRescale
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                              )
                            : _styleParams.copyWith(clearCfgRescale: true);
                      }),
                      slider: AppNumberSlider(
                        title: l10n.paramsPromptGuidanceRescale,
                        value:
                            liveParams.cfgRescale ??
                            widget.viewModel.params.cfgRescale
                                .clamp(0.0, 1.0)
                                .toDouble(),
                        min: 0.0,
                        max: 1.0,
                        fractionDigits: 2,
                        enabled: !isMediumEffort,
                        onChanged: (v) {
                          _styleParamsNotifier.value = _styleParams.copyWith(
                            cfgRescale: v,
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _StyleParamFieldCaption extends StatelessWidget {
  final String text;

  const _StyleParamFieldCaption({required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: context.colors.textMuted,
      ),
    );
  }
}

class _OptionalNumericParamRow extends StatelessWidget {
  final String label;
  final bool enabled;
  final String followLabel;
  final ValueChanged<bool> onToggle;
  final Widget slider;

  const _OptionalNumericParamRow({
    required this.label,
    required this.enabled,
    required this.followLabel,
    required this.onToggle,
    required this.slider,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xsSm,
      ),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTactileSurface(
            tier: AppTactileTier.row,
            onTap: () => onToggle(!enabled),
            borderRadius: BorderRadius.circular(AppRadius.xs),
            semanticLabel: label,
            semanticToggled: enabled,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: IgnorePointer(
                    child: AppCheckbox(value: enabled, onChanged: (_) {}),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: enabled
                          ? colors.textPrimary
                          : colors.textSecondary,
                    ),
                  ),
                ),
                AppMorphVisibility(
                  visible: !enabled,
                  leadingGap: AppSpacing.xs,
                  child: Text(
                    followLabel,
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                ),
              ],
            ),
          ),
          AppPanelReveal(
            visible: enabled,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xsSm),
              child: slider,
            ),
          ),
        ],
      ),
    );
  }
}
