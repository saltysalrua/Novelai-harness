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
  late Listenable _pickerListenable;

  Listenable _buildPickerListenable() =>
      Listenable.merge([widget.viewModel, widget.viewModel.chat]);

  @override
  void initState() {
    super.initState();
    _pickerListenable = _buildPickerListenable();
  }

  @override
  void didUpdateWidget(covariant _ModelThinkingPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _pickerListenable = _buildPickerListenable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: _pickerListenable,
      builder: (context, _) {
        final activeProvider = widget.viewModel.config.activeLlmProvider;
        final activeModel = activeProvider.activeModel;
        final currentEffort = widget.viewModel.currentThinkingEffort;
        final availableLevels = activeModel.availableThinkingLevels;
        final presets = widget.viewModel.presets;
        final currentPreset = widget.viewModel.chat.currentPreset;
        final showSectionTabs = widget.showPresets && presets.isNotEmpty;
        final isPresetsSection =
            showSectionTabs && _section == _ChatPickerSection.presets;

        final filteredModels = _query.isEmpty
            ? activeProvider.models
            : activeProvider.models
                  .where(
                    (m) =>
                        m.name.toLowerCase().contains(_query) ||
                        m.id.toLowerCase().contains(_query),
                  )
                  .toList();
        final filteredPresets = _query.isEmpty
            ? presets
            : presets
                  .where(
                    (p) =>
                        p.name.toLowerCase().contains(_query) ||
                        p.description.toLowerCase().contains(_query),
                  )
                  .toList();

        return Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showSectionTabs) ...[
                _ModelPickerSectionTabs(
                  section: _section,
                  onSectionChanged: (next) => setState(() => _section = next),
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
                          ? l10n.settingsTabPresets
                          : l10n.settingsSearchModelHint,
                      debounceDuration: const Duration(milliseconds: 150),
                      onChanged: (q) =>
                          setState(() => _query = q.trim().toLowerCase()),
                    ),
                  ),
                  if (!showSectionTabs) ...[
                    const SizedBox(width: 6),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      size: 32,
                      iconSize: 16,
                      variant: AppIconButtonVariant.ghost,
                      tooltip: l10n.close,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),
              if (!isPresetsSection &&
                  activeModel.supportsThinking &&
                  availableLevels.isNotEmpty) ...[
                const SizedBox(height: 10),
                _ModelPickerThinkingBar(
                  availableLevels: availableLevels,
                  currentEffort: currentEffort,
                  onEffortChanged: widget.viewModel.setThinkingEffort,
                ),
              ],
              const SizedBox(height: 10),
              Flexible(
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
                        models: filteredModels,
                        activeModelId: activeModel.id,
                        onSelectModel: widget.viewModel.switchActiveModel,
                      ),
              ),
            ],
          ),
        );
      },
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
        Expanded(
          child: AppSegmentedCardBar<_ChatPickerSection>(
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
                label: l10n.settingsTabPresets,
              ),
            ],
            selectedValue: section,
            expand: true,
            radius: AppRadius.pill,
            itemPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 5,
            ),
            fontSize: 12.5,
            onValueChanged: onSectionChanged,
          ),
        ),
        const SizedBox(width: 6),
        AppIconButton(
          icon: Icons.close_rounded,
          size: 32,
          iconSize: 16,
          radius: AppRadius.pill,
          variant: AppIconButtonVariant.ghost,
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
        horizontal: AppSpacing.sm,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(Icons.psychology_outlined, size: 15, color: colors.primary),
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
              itemPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              onValueChanged: onEffortChanged,
            ),
          ),
        ],
      ),
    );
  }
}
