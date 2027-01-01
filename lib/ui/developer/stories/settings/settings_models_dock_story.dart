import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/mobile_dock_config.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_bottom_sheet.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/settings/widgets/mobile_dock_settings_section.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_card.dart';
import 'package:novelai_harness/ui/features/settings/widgets/model_profile_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/shared/settings_master_rail.dart';

@DevStory(
  id: 'settings.models_rail_dock',
  category: DevStoryCategory.settings,
  title: 'ModelCard, Rail & Mobile Dock',
  subtitle: 'settings/widgets/{model_card,mobile_dock,master_rail}',
  icon: Icons.tune_rounded,
  estimatedHeight: 820,
  order: 20,
)
Widget buildSettingsModelsDockStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _SettingsModelsDockStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _SettingsModelsDockStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _SettingsModelsDockStory({required this.triggerAllEpoch});

  @override
  State<_SettingsModelsDockStory> createState() =>
      _SettingsModelsDockStoryState();
}

class _SettingsModelsDockStoryState extends State<_SettingsModelsDockStory> {
  String _selectedModelId = 'claude-sonnet-4';
  String _selectedRailId = 'anthropic';
  int _addedProviderSeq = 0;
  MobileDockConfig _mobileDockConfig = const MobileDockConfig();

  List<String> _railProviders = <String>[
    'anthropic',
    'openai',
    'google',
    'deepseek',
    'openrouter',
    'local-vllm',
  ];

  List<LlmModelConfig> _demoModels = <LlmModelConfig>[
    const LlmModelConfig(
      id: 'claude-sonnet-4',
      name: 'Claude Sonnet 4',
      reasoning: true,
      input: <String>['text', 'image'],
      contextWindow: 200000,
    ),
    const LlmModelConfig(
      id: 'gpt-4o-mini',
      name: 'GPT-4o Mini',
      input: <String>['text', 'image'],
      contextWindow: 128000,
    ),
  ];

  void _addDemoProvider() {
    setState(() {
      _addedProviderSeq++;
      final nextId = 'custom-provider-$_addedProviderSeq';
      _railProviders = <String>[..._railProviders, nextId];
      _selectedRailId = nextId;
    });
  }

  Future<void> _editDemoModel(int index) async {
    if (index < 0 || index >= _demoModels.length) return;
    final current = _demoModels[index];
    final result = await ModelProfileDialog.show(
      context,
      model: current,
      canDelete: _demoModels.length > 1,
    );
    if (!mounted || result == null) return;
    setState(() {
      final updated = List<LlmModelConfig>.of(_demoModels);
      if (result.delete) {
        if (updated.length > 1) {
          updated.removeAt(index);
          if (_selectedModelId == current.id) {
            _selectedModelId = updated.first.id;
          }
        }
      } else if (result.model != null) {
        updated[index] = result.model!;
        if (_selectedModelId == current.id) {
          _selectedModelId = result.model!.id;
        }
      }
      _demoModels = updated;
    });
  }

  @override
  void didUpdateWidget(covariant _SettingsModelsDockStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _selectedModelId = _selectedModelId == 'claude-sonnet-4'
            ? 'gpt-4o-mini'
            : 'claude-sonnet-4';
        final nextRailIdx =
            (_railProviders.indexOf(_selectedRailId) + 1) %
            _railProviders.length;
        _selectedRailId = _railProviders[nextRailIdx];
        final nextComposerMode =
            _mobileDockConfig.composerMode == MobileDockComposerMode.merged
            ? MobileDockComposerMode.expanded
            : MobileDockComposerMode.merged;
        _mobileDockConfig = MobileDockConfig(
          composerMode: nextComposerMode,
          items: _mobileDockConfig.items,
        ).normalized();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'ModelCard & ModelProfileDialog'),
        for (var i = 0; i < _demoModels.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          ModelCard(
            model: _demoModels[i],
            isSelected: _selectedModelId == _demoModels[i].id,
            onSelect: (m) => setState(() => _selectedModelId = m.id),
            onEdit: (_) => unawaited(_editDemoModel(i)),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'SettingsMasterRail & SwitchBottomSheet',
          trailing: AppActionButton(
            label: 'Sheet',
            variant: AppActionButtonVariant.outlined,
            onPressed: () => unawaited(
              showAppBottomSheet<void>(
                context: context,
                builder: (ctx) => Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: SettingsSwitchBottomSheet<String>(
                    items: _railProviders,
                    isSelected: (p) => p == _selectedRailId,
                    searchHintText: 'Filter providers…',
                    matchesQuery: (p, q) =>
                        p.toLowerCase().contains(q.toLowerCase()),
                    titleOf: (p) => p,
                    onSelect: (p) {
                      setState(() => _selectedRailId = p);
                      Navigator.of(ctx).pop();
                    },
                    onAddNew: () {
                      _addDemoProvider();
                      Navigator.of(ctx).pop();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 184,
          child: SettingsMasterRail(
            width: double.infinity,
            topMargin: 0,
            title: 'Providers',
            newButtonLabel: 'Add',
            onAddNew: _addDemoProvider,
            itemCount: _railProviders.length,
            itemBuilder: (ctx, i) {
              final id = _railProviders[i];
              return SettingsMasterRailRow(
                title: id,
                isSelected: _selectedRailId == id,
                onTap: () => setState(() => _selectedRailId = id),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'MobileDockSettingsSection'),
        MobileDockSettingsSection(
          config: _mobileDockConfig,
          onChanged: (next) => setState(() => _mobileDockConfig = next),
        ),
      ],
    );
  }
}
