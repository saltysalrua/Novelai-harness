part of '../agent_chat_input_bar.dart';

/// 合并的预设、模型与思考档位选择弹窗：含实时搜索框、可选预设条、思考强度分段控制与模型列表
class _ModelThinkingPickerSheet extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool showPresets;

  const _ModelThinkingPickerSheet({
    required this.viewModel,
    this.showPresets = false,
  });

  @override
  State<_ModelThinkingPickerSheet> createState() =>
      _ModelThinkingPickerSheetState();
}

enum _ChatPickerSection { models, presets }

class _ModelThinkingPickerSheetState extends State<_ModelThinkingPickerSheet> {
  String _query = '';
  _ChatPickerSection _section = _ChatPickerSection.models;
  String? _selectedProviderId;
  String? _providerBeforeSearch;
  late Listenable _pickerListenable;

  Listenable _buildPickerListenable() =>
      Listenable.merge([widget.viewModel, widget.viewModel.chat]);

  @override
  void initState() {
    super.initState();
    _pickerListenable = _buildPickerListenable();
    _selectedProviderId = widget.viewModel.config.activeLlmProvider.id;
  }

  @override
  void didUpdateWidget(covariant _ModelThinkingPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _pickerListenable = _buildPickerListenable();
      _selectedProviderId = widget.viewModel.config.activeLlmProvider.id;
      _providerBeforeSearch = null;
    }
  }

  void _handleQueryChanged(String raw) {
    final nextQuery = raw.trim().toLowerCase();
    setState(() {
      final wasEmpty = _query.isEmpty;
      final isNowEmpty = nextQuery.isEmpty;
      _query = nextQuery;
      if (_section == _ChatPickerSection.models &&
          widget.viewModel.config.llmProviders.length > 1) {
        if (wasEmpty && !isNowEmpty) {
          _providerBeforeSearch = _selectedProviderId;
          _selectedProviderId = null;
        } else if (!wasEmpty && isNowEmpty && _selectedProviderId == null) {
          _selectedProviderId = _providerBeforeSearch;
          _providerBeforeSearch = null;
        }
      }
    });
  }

  void _handleProviderFilterChanged(String? providerId) {
    setState(() {
      _selectedProviderId = providerId;
      _providerBeforeSearch = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: _pickerListenable,
      builder: (context, _) {
        final providers = widget.viewModel.config.llmProviders;
        final activeProvider = widget.viewModel.config.activeLlmProvider;
        final activeModel = activeProvider.activeModel;
        final currentEffort = widget.viewModel.currentThinkingEffort;
        final availableLevels = activeModel.availableThinkingLevels;
        final presets = widget.viewModel.presets;
        final currentPreset = widget.viewModel.chat.currentPreset;
        final showSectionTabs = widget.showPresets && presets.isNotEmpty;
        final isPresetsSection =
            showSectionTabs && _section == _ChatPickerSection.presets;
        final hasMultipleProviders = providers.length > 1;

        final effectiveProviderId = !hasMultipleProviders
            ? activeProvider.id
            : (_selectedProviderId != null &&
                      providers.any((p) => p.id == _selectedProviderId)
                  ? _selectedProviderId
                  : (_selectedProviderId == null ? null : activeProvider.id));

        final LlmProviderConfig? browsingProvider = effectiveProviderId == null
            ? null
            : providers.firstWhere((p) => p.id == effectiveProviderId);

        final targetProviders = browsingProvider != null
            ? <LlmProviderConfig>[browsingProvider]
            : providers;

        final providerGroups = <_PickerProviderGroup>[];
        for (final provider in targetProviders) {
          final providerMatched =
              _query.isNotEmpty && provider.name.toLowerCase().contains(_query);
          final matchedModels = _query.isEmpty || providerMatched
              ? provider.models
              : provider.models
                    .where(
                      (m) =>
                          m.name.toLowerCase().contains(_query) ||
                          m.id.toLowerCase().contains(_query),
                    )
                    .toList();
          if (matchedModels.isNotEmpty) {
            providerGroups.add((provider: provider, models: matchedModels));
          }
        }

        final showGroupHeaders =
            hasMultipleProviders &&
            (effectiveProviderId == null || _query.isNotEmpty);

        final showQuickSwitchProviderBar =
            !isPresetsSection &&
            hasMultipleProviders &&
            _query.isEmpty &&
            browsingProvider != null &&
            browsingProvider.id != activeProvider.id &&
            browsingProvider.models.isNotEmpty;

        final filteredPresets = _query.isEmpty
            ? presets
            : presets
                  .where(
                    (p) =>
                        p.name.toLowerCase().contains(_query) ||
                        p.description.toLowerCase().contains(_query),
                  )
                  .toList();

        final showThinkingFooter =
            !isPresetsSection &&
            activeModel.supportsThinking &&
            availableLevels.isNotEmpty;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showSectionTabs) ...[
                    _ModelPickerSectionTabs(
                      section: _section,
                      onSectionChanged: (next) =>
                          setState(() => _section = next),
                      onClose: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: AppSearchField(
                          key: const ValueKey('chat_model_search_field'),
                          hintText: isPresetsSection
                              ? l10n.assistantSegmentPresets
                              : l10n.settingsSearchModelHint,
                          debounceDuration: const Duration(milliseconds: 150),
                          onChanged: _handleQueryChanged,
                        ),
                      ),
                      if (!isPresetsSection && hasMultipleProviders) ...[
                        const SizedBox(width: AppSpacing.sm),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 118),
                          child: AppDropdown<String?>(
                            key: const ValueKey('chat_provider_filter_bar'),
                            value: effectiveProviderId,
                            variant: AppDropdownVariant.tonal,
                            height: 34,
                            isExpanded: false,
                            menuWidth: 184,
                            searchable: providers.length >= 8,
                            onChanged: _handleProviderFilterChanged,
                            items: [
                              AppDropdownItem<String?>(
                                value: null,
                                label: l10n.commonAll,
                              ),
                              for (final provider in providers)
                                AppDropdownItem<String?>(
                                  value: provider.id,
                                  label: provider.name,
                                  trailing: provider.id == activeProvider.id
                                      ? Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: context.colors.primary,
                                            shape: BoxShape.circle,
                                          ),
                                        )
                                      : null,
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (!showSectionTabs) ...[
                        const SizedBox(width: 6),
                        AppIconButton(
                          icon: Icons.close_rounded,
                          size: 32,
                          iconSize: 16,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.tonal,
                          tooltip: l10n.close,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ],
                  ),
                  if (showQuickSwitchProviderBar) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _QuickUseProviderRow(
                      provider: browsingProvider,
                      onTap: () => widget.viewModel.switchActiveProvider(
                        browsingProvider.id,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Flexible(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  showThinkingFooter ? AppSpacing.sm : AppSpacing.md,
                ),
                child: isPresetsSection
                    ? _ModelPickerPresetList(
                        presets: filteredPresets
                            .map(
                              (p) => (
                                id: p.id,
                                name: p.name,
                                description: p.description,
                              ),
                            )
                            .toList(),
                        currentPresetId: currentPreset.id,
                        onSelectPresetId: (id) {
                          final preset = filteredPresets.firstWhere(
                            (p) => p.id == id,
                          );
                          widget.viewModel.selectPreset(preset);
                        },
                      )
                    : _ModelPickerModelList(
                        groups: providerGroups,
                        activeProviderId: activeProvider.id,
                        activeModelId: activeModel.id,
                        showGroupHeaders: showGroupHeaders,
                        onSelectModel: (providerId, modelId) => widget.viewModel
                            .switchActiveProviderAndModel(providerId, modelId),
                      ),
              ),
            ),
            if (showThinkingFooter)
              _ModelPickerThinkingBar(
                availableLevels: availableLevels,
                currentEffort: currentEffort,
                onEffortChanged: widget.viewModel.setThinkingEffort,
              ),
          ],
        );
      },
    );
  }
}

class _QuickUseProviderRow extends StatelessWidget {
  final LlmProviderConfig provider;
  final VoidCallback onTap;

  const _QuickUseProviderRow({required this.provider, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final lastModel = provider.activeModel;
    return AppTactileSurface(
      key: ValueKey('chat_provider_quick_use_${provider.id}'),
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      backgroundColor: colors.primaryTint.withValues(alpha: 0.72),
      hoverColor: colors.primaryTint,
      semanticButton: true,
      child: Row(
        children: [
          Icon(Icons.bolt_rounded, size: 14, color: colors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.chatProviderUseLastModel(lastModel.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.primary,
              ),
            ),
          ),
          Icon(Icons.arrow_forward_rounded, size: 14, color: colors.primary),
        ],
      ),
    );
  }
}

class _ModelPickerSectionTabs extends StatelessWidget {
  final _ChatPickerSection section;
  final ValueChanged<_ChatPickerSection> onSectionChanged;
  final VoidCallback onClose;

  const _ModelPickerSectionTabs({
    required this.section,
    required this.onSectionChanged,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      children: [
        AppSegmentedCardBar<_ChatPickerSection>(
          key: const ValueKey('chat_preset_selector'),
          items: [
            AppSegmentedItem<_ChatPickerSection>(
              key: const ValueKey('chat_picker_tab_models'),
              value: _ChatPickerSection.models,
              label: l10n.settingsTabModels,
            ),
            AppSegmentedItem<_ChatPickerSection>(
              key: const ValueKey('chat_picker_tab_presets'),
              value: _ChatPickerSection.presets,
              label: l10n.assistantSegmentPresets,
            ),
          ],
          selectedValue: section,
          expand: false,
          radius: AppRadius.md,
          itemPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          fontSize: 12.5,
          onValueChanged: onSectionChanged,
        ),
        const Spacer(),
        AppIconButton(
          icon: Icons.close_rounded,
          size: 30,
          iconSize: 16,
          radius: AppRadius.pill,
          variant: AppIconButtonVariant.tonal,
          tooltip: l10n.close,
          onPressed: onClose,
        ),
      ],
    );
  }
}

class _ModelPickerThinkingBar extends StatelessWidget {
  final List<ThinkingEffort> availableLevels;
  final ThinkingEffort currentEffort;
  final ValueChanged<ThinkingEffort> onEffortChanged;

  const _ModelPickerThinkingBar({
    required this.availableLevels,
    required this.currentEffort,
    required this.onEffortChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('chat_thinking_selector'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(AppRadius.lg),
        ),
        boxShadow: AppShadows.upwardPopover(context.themeBrightness),
      ),
      child: Row(
        children: [
          Icon(Icons.psychology_outlined, size: 15, color: colors.primary),
          const SizedBox(width: 6),
          Text(
            l10n.settingsModelThinkingEffort,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: AppSegmentedCardBar<ThinkingEffort>(
              items: [
                for (final effort in availableLevels)
                  AppSegmentedItem<ThinkingEffort>(
                    value: effort,
                    label: _localizedEffortLabel(l10n, effort),
                  ),
              ],
              selectedValue: currentEffort,
              expand: true,
              fontSize: 11.5,
              itemPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 5,
              ),
              onValueChanged: onEffortChanged,
            ),
          ),
        ],
      ),
    );
  }
}
