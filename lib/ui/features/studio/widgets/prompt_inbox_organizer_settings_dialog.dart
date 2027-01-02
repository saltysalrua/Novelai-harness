import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/shared/widgets/prompt_organizer_category_selector.dart';

/// 待整理区后台整理配置弹窗（模型选择 + 分离后自动重跑预览图开关）
class PromptInboxOrganizerSettingsDialog extends StatefulWidget {
  final StudioViewModel viewModel;

  const PromptInboxOrganizerSettingsDialog({
    super.key,
    required this.viewModel,
  });

  static Future<void> show(
    BuildContext context, {
    required StudioViewModel viewModel,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      builder: (ctx) =>
          PromptInboxOrganizerSettingsDialog(viewModel: viewModel),
    );
  }

  @override
  State<PromptInboxOrganizerSettingsDialog> createState() =>
      _PromptInboxOrganizerSettingsDialogState();
}

class _PromptInboxOrganizerSettingsDialogState
    extends State<PromptInboxOrganizerSettingsDialog> {
  late String _providerId;
  late String _modelId;
  late String _thinkingEffort;
  late bool _autoRerunPreview;
  late Set<String> _excludedCategories;
  late String _presetId;
  late final TextEditingController _customInstructionsController;
  late final SmoothWheelScrollController _scrollController;
  Timer? _instructionsSaveTimer;

  @override
  void initState() {
    super.initState();
    _providerId = widget.viewModel.inboxOrganizer.providerId;
    _modelId = widget.viewModel.inboxOrganizer.modelId;
    _thinkingEffort = widget.viewModel.inboxOrganizer.thinkingEffort;
    _autoRerunPreview = widget.viewModel.inboxOrganizer.autoRerunPreview;
    _excludedCategories = widget.viewModel.inboxOrganizer.excludedCategories
        .toSet();
    _presetId = widget.viewModel.inboxOrganizer.presetId;
    _customInstructionsController = TextEditingController(
      text: widget.viewModel.inboxOrganizer.customInstructions,
    );
    _scrollController = SmoothWheelScrollController();
  }

  @override
  void dispose() {
    if (_instructionsSaveTimer != null) {
      _instructionsSaveTimer!.cancel();
      _instructionsSaveTimer = null;
      unawaited(_persist());
    }
    _scrollController.dispose();
    _customInstructionsController.dispose();
    super.dispose();
  }

  LlmModelConfig? _resolveEffectiveModel(List<LlmProviderConfig> providers) {
    if (_providerId.isNotEmpty && _modelId.isNotEmpty) {
      final matchedProvider = providers
          .where((p) => p.id == _providerId)
          .firstOrNull;
      final matchedModel = matchedProvider?.models
          .where((m) => m.id == _modelId)
          .firstOrNull;
      if (matchedModel != null) return matchedModel;
    }
    return widget.viewModel.config.activeLlmProvider.activeModel;
  }

  Future<void> _persist() async {
    await widget.viewModel.inboxOrganizer.updateSettings(
      providerId: _providerId,
      modelId: _modelId,
      thinkingEffort: _thinkingEffort,
      autoRerunPreview: _autoRerunPreview,
      excludedCategories: _excludedCategories.toList(growable: false),
      presetId: _presetId,
      customInstructions: _customInstructionsController.text.trim(),
    );
  }

  void _scheduleInstructionsPersist() {
    _instructionsSaveTimer?.cancel();
    _instructionsSaveTimer = Timer(AppMotionDurations.cardResize, () {
      _instructionsSaveTimer = null;
      if (mounted) unawaited(_persist());
    });
  }

  void _toggleCategory(String category) {
    final next = Set<String>.from(_excludedCategories);
    if (next.contains(category)) {
      next.remove(category);
    } else {
      final remaining = PromptComboCategories.defaults
          .where((c) => !next.contains(c) && c != category)
          .length;
      if (remaining == 0) {
        showAppToast(
          context,
          message: context.l10n.libraryInboxOrganizerAtLeastOneCategory,
          tone: AppToastTone.warning,
        );
        return;
      }
      next.add(category);
    }
    setState(() => _excludedCategories = next);
    unawaited(_persist());
  }

  Widget _buildResponsiveDropdownRow({
    required String label,
    required TextStyle labelStyle,
    required Widget Function(bool isNarrow) dropdownBuilder,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 340;
        if (isNarrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: labelStyle),
              const SizedBox(height: AppSpacing.xsSm),
              dropdownBuilder(true),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: Text(label, style: labelStyle)),
            const SizedBox(width: AppSpacing.smMd),
            dropdownBuilder(false),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final providers = widget.viewModel.config.llmProviders;
    final presets = widget.viewModel.config.presets;
    final selectedProvider = providers
        .where((p) => p.id == _providerId)
        .firstOrNull;
    final models = selectedProvider?.models ?? const <LlmModelConfig>[];
    final effectiveModel = _resolveEffectiveModel(providers);
    final thinkingLevels =
        effectiveModel?.availableThinkingLevels ?? const <ThinkingEffort>[];
    final validThinkingEffortId =
        thinkingLevels.any((level) => level.id == _thinkingEffort)
        ? _thinkingEffort
        : '';
    final defaultEffortLabel =
        effectiveModel != null && effectiveModel.supportsThinking
        ? '${l10n.commonDefault} (${thinkingEffortLabelOf(l10n, effectiveModel.defaultThinkingEffort)})'
        : l10n.commonDefault;
    final validPresetId = presets.any((p) => p.id == _presetId)
        ? _presetId
        : '';

    return AppDialogScaffold(
      title: l10n.libraryInboxOrganizerSettings,
      width: 480,
      minimalChrome: true,
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSoftContainer(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildResponsiveDropdownRow(
                    label: l10n.libraryInboxOrganizerProviderTitle,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                    dropdownBuilder: (isNarrow) => AppDropdown<String>.simple(
                      value: selectedProvider?.id ?? '',
                      items: ['', ...providers.map((p) => p.id)],
                      labelOf: (id) => id.isEmpty
                          ? l10n.settingsFollowMainModel
                          : providers.firstWhere((p) => p.id == id).name,
                      variant: AppDropdownVariant.compact,
                      width: isNarrow ? null : 190,
                      isExpanded: isNarrow,
                      onChanged: (id) {
                        setState(() {
                          _providerId = id;
                          _modelId = '';
                          _thinkingEffort = '';
                        });
                        unawaited(_persist());
                      },
                    ),
                  ),
                  AppPanelReveal(
                    visible: selectedProvider != null,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.smMd),
                      child: _buildResponsiveDropdownRow(
                        label: l10n.libraryInboxOrganizerModelTitle,
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textSecondary,
                        ),
                        dropdownBuilder: (isNarrow) =>
                            AppDropdown<String>.simple(
                              value: models.any((m) => m.id == _modelId)
                                  ? _modelId
                                  : '',
                              items: ['', ...models.map((m) => m.id)],
                              labelOf: (id) => id.isEmpty
                                  ? l10n.settingsFollowMainModel
                                  : models.firstWhere((m) => m.id == id).name,
                              variant: AppDropdownVariant.compact,
                              width: isNarrow ? null : 190,
                              isExpanded: isNarrow,
                              onChanged: (id) {
                                setState(() {
                                  _modelId = id;
                                  final nextModel = _resolveEffectiveModel(
                                    providers,
                                  );
                                  if (nextModel == null ||
                                      !nextModel.availableThinkingLevels.any(
                                        (e) => e.id == _thinkingEffort,
                                      )) {
                                    _thinkingEffort = '';
                                  }
                                });
                                unawaited(_persist());
                              },
                            ),
                      ),
                    ),
                  ),
                  AppPanelReveal(
                    visible: thinkingLevels.isNotEmpty,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.smMd),
                      child: _buildResponsiveDropdownRow(
                        label: l10n.libraryInboxOrganizerThinkingEffortTitle,
                        labelStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textSecondary,
                        ),
                        dropdownBuilder: (isNarrow) =>
                            AppDropdown<String>.simple(
                              key: const Key(
                                'inbox_organizer_thinking_effort_dropdown',
                              ),
                              value: validThinkingEffortId,
                              items: ['', ...thinkingLevels.map((e) => e.id)],
                              labelOf: (id) => id.isEmpty
                                  ? defaultEffortLabel
                                  : thinkingEffortLabelOf(
                                      l10n,
                                      ThinkingEffort.fromId(id),
                                    ),
                              variant: AppDropdownVariant.compact,
                              width: isNarrow ? null : 190,
                              isExpanded: isNarrow,
                              onChanged: (id) {
                                setState(() => _thinkingEffort = id);
                                unawaited(_persist());
                              },
                            ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppSoftContainer(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.libraryInboxOrganizerAutoRerunTitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          l10n.libraryInboxOrganizerAutoRerunSubtitle,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  AppSwitch(
                    key: const Key('inbox_auto_rerun_preview_switch'),
                    value: _autoRerunPreview,
                    onChanged: (v) {
                      setState(() => _autoRerunPreview = v);
                      unawaited(_persist());
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppSoftContainer(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.libraryInboxOrganizerCategoriesTitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    l10n.libraryInboxOrganizerCategoriesHint,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.smMd),
                  PromptOrganizerCategorySelector(
                    excludedCategories: _excludedCategories,
                    onToggleCategory: _toggleCategory,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppSoftContainer(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildResponsiveDropdownRow(
                    label: l10n.libraryInboxOrganizerPresetTitle,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                    dropdownBuilder: (isNarrow) => AppDropdown<String>.simple(
                      value: validPresetId,
                      items: ['', ...presets.map((p) => p.id)],
                      labelOf: (id) => id.isEmpty
                          ? l10n.libraryInboxOrganizerPresetDefault
                          : presets
                                .firstWhere(
                                  (p) => p.id == id,
                                  orElse: () => AgentPreset(
                                    id: id,
                                    name: id,
                                    description: '',
                                    systemPrompt: '',
                                  ),
                                )
                                .name,
                      variant: AppDropdownVariant.compact,
                      width: isNarrow ? null : 190,
                      isExpanded: isNarrow,
                      onChanged: (id) {
                        setState(() => _presetId = id);
                        unawaited(_persist());
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.smMd),
                  Text(
                    l10n.libraryInboxOrganizerCustomInstructionsTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    fieldKey: const Key(
                      'inbox_organizer_custom_instructions_field',
                    ),
                    controller: _customInstructionsController,
                    minLines: 2,
                    maxLines: 5,
                    hintText: l10n.libraryInboxOrganizerCustomInstructionsHint,
                    onChanged: (_) => _scheduleInstructionsPersist(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        AppActionButton(
          label: l10n.close,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.outlined,
          onPressed: () {
            _instructionsSaveTimer?.cancel();
            _instructionsSaveTimer = null;
            unawaited(_persist());
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
