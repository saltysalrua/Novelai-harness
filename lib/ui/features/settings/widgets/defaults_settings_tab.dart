import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_inbox_organizer_panel.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// Defaults 页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)
class DefaultsSettingsDraft implements NotifiableSettingsDraft {
  DefaultsSettingsDraft(AppConfig config, {this.onChanged})
    : model = config.defaultModel,
      sampler = config.defaultSampler,
      noiseSchedule = config.defaultNoiseSchedule,
      steps = config.defaultSteps,
      scale = config.defaultScale,
      agentMaxTurns = config.agentMaxTurns,
      compactionEnabled = config.agentCompactionEnabled,
      backgroundCompaction = config.agentBackgroundCompaction,
      persistentImages = config.agentPersistentImages,
      retainedHistoryImages = config.agentRetainedHistoryImages,
      compactionProviderId = config.compactionProviderId,
      compactionModelId = config.compactionModelId,
      inboxOrganizerProviderId = config.inboxOrganizerProviderId,
      inboxOrganizerModelId = config.inboxOrganizerModelId,
      inboxOrganizerThinkingEffort = config.inboxOrganizerThinkingEffort,
      inboxAutoRerunPreview = config.inboxAutoRerunPreview,
      inboxOrganizerExcludedCategories = List<String>.from(
        config.inboxOrganizerExcludedCategories,
      ),
      inboxOrganizerPresetId = config.inboxOrganizerPresetId,
      inboxOrganizerCustomInstructions =
          config.inboxOrganizerCustomInstructions;

  final VoidCallback? onChanged;

  @override
  void notifyChanged() => onChanged?.call();

  NaiModel model;
  NaiSampler sampler;
  NoiseSchedule noiseSchedule;
  int steps;
  double scale;

  /// Agent 单次对话最大工具调用轮数 (1..100)
  int agentMaxTurns;
  bool compactionEnabled;
  bool backgroundCompaction;
  bool persistentImages;
  int retainedHistoryImages;
  String compactionProviderId;
  String compactionModelId;
  String inboxOrganizerProviderId;
  String inboxOrganizerModelId;
  String inboxOrganizerThinkingEffort;
  bool inboxAutoRerunPreview;
  List<String> inboxOrganizerExcludedCategories;
  String inboxOrganizerPresetId;
  String inboxOrganizerCustomInstructions;
}

enum _ImageRetentionMode { perTurn, recentCache, always }

/// Defaults 页：按三大逻辑域拆分为独立状态子区块，避免滑块拖动或输入触发整页重建：
/// 1. 默认生图参数 (模型/采样器/噪声调度 + 默认步数/CFG)
/// 2. Agent 运行与上下文 (最大工具轮数 + 自动压缩及其子项 + 历史图片保留策略)
/// 3. 词库后台整理 (服务商/模型/思考强度 + 预设/自动重跑/分类/指令)
class DefaultsSettingsTab extends StatefulWidget {
  final DefaultsSettingsDraft draft;

  final List<LlmProviderConfig> Function()? getProviders;
  final String Function()? getActiveProviderId;
  final List<AgentPreset> Function()? getPresets;

  const DefaultsSettingsTab({
    super.key,
    required this.draft,
    this.getProviders,
    this.getActiveProviderId,
    this.getPresets,
  });

  @override
  State<DefaultsSettingsTab> createState() => _DefaultsSettingsTabState();
}

class _DefaultsSettingsTabState extends State<DefaultsSettingsTab> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final providers =
        widget.getProviders?.call() ?? const <LlmProviderConfig>[];
    final presets = widget.getPresets?.call() ?? const <AgentPreset>[];
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth > 984
            ? (constraints.maxWidth - 920) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        return SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 76),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DefaultGenerationSection(draft: widget.draft),
              const SizedBox(height: AppSpacing.lg),
              _AgentRuntimeSection(draft: widget.draft, providers: providers),
              const SizedBox(height: AppSpacing.lg),
              _InboxOrganizerSection(
                draft: widget.draft,
                providers: providers,
                presets: presets,
                getActiveProviderId: widget.getActiveProviderId,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 1. 出厂默认生图参数区块
class _DefaultGenerationSection extends StatefulWidget {
  final DefaultsSettingsDraft draft;

  const _DefaultGenerationSection({required this.draft});

  @override
  State<_DefaultGenerationSection> createState() =>
      _DefaultGenerationSectionState();
}

class _DefaultGenerationSectionState extends State<_DefaultGenerationSection>
    with SettingsDraftMutateMixin<_DefaultGenerationSection> {
  DefaultsSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionModelAndSampler),
        AppSettingTile(
          title: l10n.settingsDefaultModelTitle,
          control: AppDropdown.simple(
            value: _draft.model,
            items: NaiModel.values,
            labelOf: (m) => m.label,
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (m) => mutateDraft(() => _draft.model = m),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsDefaultSamplerTitle,
          control: AppDropdown.simple(
            value: _draft.sampler,
            items: NaiSampler.values,
            labelOf: (s) => s.label,
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (s) => mutateDraft(() => _draft.sampler = s),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsDefaultNoiseScheduleTitle,
          control: AppDropdown.simple(
            value: _draft.noiseSchedule,
            items: NoiseSchedule.values,
            labelOf: (n) => n.label,
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (n) => mutateDraft(() => _draft.noiseSchedule = n),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionHeader(title: l10n.settingsSectionDefaultStepsAndScale),
        AppSettingTile(
          title: l10n.settingsDefaultStepsTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppNumberSlider.integer(
            value: _draft.steps,
            min: 1,
            max: 50,
            onChanged: (v) => mutateDraft(() => _draft.steps = v),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsDefaultScaleTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppNumberSlider(
            value: _draft.scale,
            min: 1.0,
            max: 20.0,
            fractionDigits: 1,
            step: 0.5,
            onChanged: (v) => mutateDraft(() => _draft.scale = v),
          ),
        ),
      ],
    );
  }
}

/// 2. Agent 循环与上下文管理区块：
/// 压缩开关下统一嵌套「后台压缩 + 摘要服务商 + 摘要模型」，
/// 历史图片保留策略独立排列，逻辑关系一目了然。
class _AgentRuntimeSection extends StatefulWidget {
  final DefaultsSettingsDraft draft;
  final List<LlmProviderConfig> providers;

  const _AgentRuntimeSection({required this.draft, required this.providers});

  @override
  State<_AgentRuntimeSection> createState() => _AgentRuntimeSectionState();
}

class _AgentRuntimeSectionState extends State<_AgentRuntimeSection>
    with SettingsDraftMutateMixin<_AgentRuntimeSection> {
  DefaultsSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final providers = widget.providers;
    final summaryProvider = providers
        .where((p) => p.id == _draft.compactionProviderId)
        .firstOrNull;
    final models = summaryProvider?.models ?? const <LlmModelConfig>[];

    final retentionMode = _draft.persistentImages
        ? _ImageRetentionMode.always
        : (_draft.retainedHistoryImages > 0
              ? _ImageRetentionMode.recentCache
              : _ImageRetentionMode.perTurn);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionAgentLoop),
        AppSettingTile(
          title: l10n.settingsAgentMaxTurnsTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppNumberSlider.integer(
            value: _draft.agentMaxTurns,
            min: 1,
            max: 100,
            onChanged: (v) => mutateDraft(() => _draft.agentMaxTurns = v),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionHeader(title: l10n.settingsSectionContextManagement),
        AppSettingTile.switchTile(
          title: l10n.settingsAutoCompaction,
          value: _draft.compactionEnabled,
          onChanged: (v) => mutateDraft(() => _draft.compactionEnabled = v),
        ),
        AppPanelReveal(
          visible: _draft.compactionEnabled,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: Column(
              children: [
                AppSettingTile.switchTile(
                  title: l10n.settingsBackgroundCompaction,
                  value: _draft.backgroundCompaction,
                  onChanged: (v) =>
                      mutateDraft(() => _draft.backgroundCompaction = v),
                ),
                AppSettingTile(
                  title: l10n.settingsCompactionProvider,
                  control: AppDropdown.simple(
                    value: summaryProvider?.id ?? '',
                    items: ['', ...providers.map((p) => p.id)],
                    width: SettingsMetrics.dropdownWidth,
                    height: SettingsMetrics.controlHeight,
                    labelOf: (id) => id.isEmpty
                        ? l10n.settingsFollowMainModel
                        : providers.firstWhere((p) => p.id == id).name,
                    onChanged: (id) => mutateDraft(() {
                      _draft.compactionProviderId = id;
                      _draft.compactionModelId = '';
                    }),
                  ),
                ),
                AppPanelReveal(
                  visible: summaryProvider != null,
                  enableBlur: false,
                  child: SettingsNestedGroup(
                    child: AppSettingTile(
                      title: l10n.settingsCompactionModel,
                      control: AppDropdown.simple(
                        value:
                            models.any((m) => m.id == _draft.compactionModelId)
                            ? _draft.compactionModelId
                            : '',
                        items: ['', ...models.map((m) => m.id)],
                        width: SettingsMetrics.dropdownWidth,
                        height: SettingsMetrics.controlHeight,
                        labelOf: (id) => id.isEmpty
                            ? l10n.settingsFollowMainModel
                            : models.firstWhere((m) => m.id == id).name,
                        onChanged: (id) =>
                            mutateDraft(() => _draft.compactionModelId = id),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsAgentImageRetentionTitle,
          control: SettingsSegmentedControl<_ImageRetentionMode>(
            selectedValue: retentionMode,
            items: [
              AppSegmentedItem(
                value: _ImageRetentionMode.perTurn,
                label: l10n.settingsAgentImageRetentionPerTurn,
              ),
              AppSegmentedItem(
                value: _ImageRetentionMode.recentCache,
                label: l10n.settingsAgentImageRetentionRecentCache,
              ),
              AppSegmentedItem(
                value: _ImageRetentionMode.always,
                label: l10n.settingsAgentImageRetentionAlways,
              ),
            ],
            onValueChanged: (mode) => mutateDraft(() {
              switch (mode) {
                case _ImageRetentionMode.perTurn:
                  _draft.persistentImages = false;
                  _draft.retainedHistoryImages = 0;
                case _ImageRetentionMode.recentCache:
                  _draft.persistentImages = false;
                  if (_draft.retainedHistoryImages <= 0) {
                    _draft.retainedHistoryImages = 3;
                  }
                case _ImageRetentionMode.always:
                  _draft.persistentImages = true;
              }
            }),
          ),
        ),
        AppPanelReveal(
          visible: !_draft.persistentImages && _draft.retainedHistoryImages > 0,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: AppSettingTile(
              title: l10n.settingsAgentRetainedImageCountTitle,
              control: const SizedBox.shrink(),
              bottomChild: AppNumberSlider.integer(
                value: _draft.retainedHistoryImages.clamp(1, 10),
                min: 1,
                max: 10,
                onChanged: (v) =>
                    mutateDraft(() => _draft.retainedHistoryImages = v),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 3. 词库后台整理区块
class _InboxOrganizerSection extends StatefulWidget {
  final DefaultsSettingsDraft draft;
  final List<LlmProviderConfig> providers;
  final List<AgentPreset> presets;
  final String Function()? getActiveProviderId;

  const _InboxOrganizerSection({
    required this.draft,
    required this.providers,
    required this.presets,
    this.getActiveProviderId,
  });

  @override
  State<_InboxOrganizerSection> createState() => _InboxOrganizerSectionState();
}

class _InboxOrganizerSectionState extends State<_InboxOrganizerSection>
    with SettingsDraftMutateMixin<_InboxOrganizerSection> {
  DefaultsSettingsDraft get _draft => widget.draft;
  late final TextEditingController _instructionsController =
      TextEditingController(text: _draft.inboxOrganizerCustomInstructions);

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void dispose() {
    _instructionsController.dispose();
    super.dispose();
  }

  LlmModelConfig? _resolveEffectiveOrganizerModel(
    List<LlmProviderConfig> providers,
  ) {
    if (providers.isEmpty) return null;
    final providerId = _draft.inboxOrganizerProviderId.trim();
    final modelId = _draft.inboxOrganizerModelId.trim();
    if (providerId.isNotEmpty && modelId.isNotEmpty) {
      final matchedProvider = providers
          .where((p) => p.id == providerId)
          .firstOrNull;
      final matchedModel = matchedProvider?.models
          .where((m) => m.id == modelId)
          .firstOrNull;
      if (matchedModel != null) return matchedModel;
    }
    final activeProviderId = widget.getActiveProviderId?.call() ?? '';
    final activeProvider =
        providers.where((p) => p.id == activeProviderId).firstOrNull ??
        providers.first;
    return activeProvider.activeModel;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final providers = widget.providers;
    final presets = widget.presets;
    final validOrganizerPresetId =
        presets.any((p) => p.id == _draft.inboxOrganizerPresetId)
        ? _draft.inboxOrganizerPresetId
        : '';
    final organizerProvider = providers
        .where((p) => p.id == _draft.inboxOrganizerProviderId)
        .firstOrNull;
    final organizerModels =
        organizerProvider?.models ?? const <LlmModelConfig>[];
    final effectiveOrganizerModel = _resolveEffectiveOrganizerModel(providers);
    final organizerThinkingLevels =
        effectiveOrganizerModel?.availableThinkingLevels ??
        const <ThinkingEffort>[];
    final validOrganizerEffortId =
        organizerThinkingLevels.any(
          (level) => level.id == _draft.inboxOrganizerThinkingEffort,
        )
        ? _draft.inboxOrganizerThinkingEffort
        : '';
    final defaultEffortLabel =
        effectiveOrganizerModel != null &&
            effectiveOrganizerModel.supportsThinking
        ? '${l10n.libraryInboxOrganizerThinkingEffortDefault} (${thinkingEffortLabelOf(l10n, effectiveOrganizerModel.defaultThinkingEffort)})'
        : l10n.libraryInboxOrganizerThinkingEffortDefault;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionInboxOrganizer),
        AppSettingTile(
          title: l10n.libraryInboxOrganizerProviderTitle,
          control: AppDropdown.simple(
            value: organizerProvider?.id ?? '',
            items: ['', ...providers.map((p) => p.id)],
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            labelOf: (id) => id.isEmpty
                ? l10n.settingsFollowMainModel
                : providers.firstWhere((p) => p.id == id).name,
            onChanged: (id) => mutateDraft(() {
              _draft.inboxOrganizerProviderId = id;
              _draft.inboxOrganizerModelId = '';
              _draft.inboxOrganizerThinkingEffort = '';
            }),
          ),
        ),
        AppPanelReveal(
          visible: organizerProvider != null,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: AppSettingTile(
              title: l10n.libraryInboxOrganizerModelTitle,
              control: AppDropdown.simple(
                value:
                    organizerModels.any(
                      (m) => m.id == _draft.inboxOrganizerModelId,
                    )
                    ? _draft.inboxOrganizerModelId
                    : '',
                items: ['', ...organizerModels.map((m) => m.id)],
                width: SettingsMetrics.dropdownWidth,
                height: SettingsMetrics.controlHeight,
                labelOf: (id) => id.isEmpty
                    ? l10n.settingsFollowMainModel
                    : organizerModels.firstWhere((m) => m.id == id).name,
                onChanged: (id) => mutateDraft(() {
                  _draft.inboxOrganizerModelId = id;
                  final nextModel = _resolveEffectiveOrganizerModel(providers);
                  if (nextModel == null ||
                      !nextModel.availableThinkingLevels.any(
                        (e) => e.id == _draft.inboxOrganizerThinkingEffort,
                      )) {
                    _draft.inboxOrganizerThinkingEffort = '';
                  }
                }),
              ),
            ),
          ),
        ),
        AppPanelReveal(
          visible: organizerThinkingLevels.isNotEmpty,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: AppSettingTile(
              title: l10n.libraryInboxOrganizerThinkingEffortTitle,
              control: AppDropdown<String>.simple(
                value: validOrganizerEffortId,
                items: ['', ...organizerThinkingLevels.map((e) => e.id)],
                width: SettingsMetrics.dropdownWidth,
                height: SettingsMetrics.controlHeight,
                labelOf: (id) => id.isEmpty
                    ? defaultEffortLabel
                    : thinkingEffortLabelOf(l10n, ThinkingEffort.fromId(id)),
                onChanged: (id) =>
                    mutateDraft(() => _draft.inboxOrganizerThinkingEffort = id),
              ),
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.libraryInboxOrganizerPresetTitle,
          control: AppDropdown.simple(
            value: validOrganizerPresetId,
            items: ['', ...presets.map((p) => p.id)],
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            labelOf: (id) => id.isEmpty
                ? l10n.libraryInboxOrganizerPresetDefault
                : presets.firstWhere((p) => p.id == id).name,
            onChanged: (id) =>
                mutateDraft(() => _draft.inboxOrganizerPresetId = id),
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.libraryInboxOrganizerAutoRerunTitle,
          subtitle: l10n.libraryInboxOrganizerAutoRerunSubtitle,
          value: _draft.inboxAutoRerunPreview,
          onChanged: (v) => mutateDraft(() => _draft.inboxAutoRerunPreview = v),
        ),
        AppSettingTile(
          title: l10n.libraryInboxOrganizerCategoriesTitle,
          subtitle: l10n.libraryInboxOrganizerCategoriesHint,
          control: const SizedBox.shrink(),
          bottomChild: PromptOrganizerCategorySelector(
            excludedCategories: _draft.inboxOrganizerExcludedCategories.toSet(),
            onToggleCategory: (category) {
              final next = _draft.inboxOrganizerExcludedCategories.toSet();
              if (next.contains(category)) {
                next.remove(category);
              } else {
                final remaining = PromptComboCategories.defaults
                    .where((c) => !next.contains(c) && c != category)
                    .length;
                if (remaining == 0) {
                  showAppToast(
                    context,
                    message: l10n.libraryInboxOrganizerAtLeastOneCategory,
                    tone: AppToastTone.warning,
                  );
                  return;
                }
                next.add(category);
              }
              mutateDraft(
                () => _draft.inboxOrganizerExcludedCategories = next.toList(
                  growable: false,
                ),
              );
            },
          ),
        ),
        AppSettingTile(
          title: l10n.libraryInboxOrganizerCustomInstructionsTitle,
          control: const SizedBox.shrink(),
          bottomChild: SettingsTextField(
            controller: _instructionsController,
            minLines: 2,
            maxLines: 5,
            hintText: l10n.libraryInboxOrganizerCustomInstructionsHint,
            fillColor: colors.cardBackground,
            onChanged: (val) {
              _draft.inboxOrganizerCustomInstructions = val.trim();
              _draft.notifyChanged();
            },
          ),
        ),
      ],
    );
  }
}
