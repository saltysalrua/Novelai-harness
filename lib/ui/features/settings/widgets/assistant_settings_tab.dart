import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 助手设置页内子分段
enum AssistantSettingsSegment { presets, runtime }

/// 助手运行与上下文草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)：
/// - 助手循环 (最大工具调用轮数)
/// - 上下文管理 (自动压缩 / 后台压缩 / 摘要服务商与模型 / 历史图片保留策略)
/// - 网络搜索 (AnySearch API Key)
class AssistantRuntimeDraft implements NotifiableSettingsDraft {
  AssistantRuntimeDraft(AppConfig config, {this.onChanged})
    : agentMaxTurns = config.agentMaxTurns,
      compactionEnabled = config.agentCompactionEnabled,
      backgroundCompaction = config.agentBackgroundCompaction,
      persistentImages = config.agentPersistentImages,
      retainedHistoryImages = config.agentRetainedHistoryImages,
      compactionProviderId = config.compactionProviderId,
      compactionModelId = config.compactionModelId,
      anySearchKeyController = TextEditingController(
        text: config.anySearchApiKey,
      ) {
    anySearchKeyController.addListener(notifyChanged);
  }

  final VoidCallback? onChanged;

  @override
  void notifyChanged() => onChanged?.call();

  /// Agent 单次对话最大工具调用轮数 (1..100)
  int agentMaxTurns;
  bool compactionEnabled;
  bool backgroundCompaction;
  bool persistentImages;
  int retainedHistoryImages;
  String compactionProviderId;
  String compactionModelId;

  /// AnySearch 网络搜索 API Key (可选，空 = 匿名访问)
  final TextEditingController anySearchKeyController;

  void dispose() {
    anySearchKeyController.removeListener(notifyChanged);
    anySearchKeyController.dispose();
  }
}

enum _ImageRetentionMode { perTurn, recentCache, always }

/// 助手设置页：
/// - 预设：通过 [presetsTabBuilder] 嵌入既有 PresetsSettingsTab
/// - 运行与上下文：助手循环、上下文压缩、历史图片保留与联网搜索
class AssistantSettingsTab extends StatefulWidget {
  final AssistantRuntimeDraft runtimeDraft;
  final WidgetBuilder presetsTabBuilder;
  final List<LlmProviderConfig> Function()? getProviders;
  final AssistantSettingsSegment initialSegment;
  final ValueNotifier<AssistantSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const AssistantSettingsTab({
    super.key,
    required this.runtimeDraft,
    required this.presetsTabBuilder,
    this.getProviders,
    this.initialSegment = AssistantSettingsSegment.presets,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  @override
  State<AssistantSettingsTab> createState() => _AssistantSettingsTabState();
}

class _AssistantSettingsTabState extends State<AssistantSettingsTab> {
  late final SmoothWheelScrollController _runtimeScrollController =
      SmoothWheelScrollController();
  late AssistantSettingsSegment _segment;

  @override
  void initState() {
    super.initState();
    _segment = widget.segmentNotifier?.value ?? widget.initialSegment;
    widget.segmentNotifier?.addListener(_onExternalSegmentChanged);
  }

  @override
  void didUpdateWidget(covariant AssistantSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.segmentNotifier != widget.segmentNotifier) {
      oldWidget.segmentNotifier?.removeListener(_onExternalSegmentChanged);
      widget.segmentNotifier?.addListener(_onExternalSegmentChanged);
      if (widget.segmentNotifier != null) {
        _segment = widget.segmentNotifier!.value;
      }
    }
  }

  void _onExternalSegmentChanged() {
    final next = widget.segmentNotifier?.value;
    if (next == null || next == _segment || !mounted) return;
    setState(() => _segment = next);
  }

  void _selectSegment(AssistantSettingsSegment seg) {
    if (_segment == seg) return;
    setState(() => _segment = seg);
    if (widget.segmentNotifier != null &&
        widget.segmentNotifier!.value != seg) {
      widget.segmentNotifier!.value = seg;
    }
  }

  @override
  void dispose() {
    widget.segmentNotifier?.removeListener(_onExternalSegmentChanged);
    _runtimeScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final providers =
        widget.getProviders?.call() ?? const <LlmProviderConfig>[];

    return LayoutBuilder(
      builder: (context, constraints) {
        final segmentHPad = constraints.maxWidth > 1264
            ? (constraints.maxWidth - 1200) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        // 运行与上下文属于常规单列表单页，与其他表单页统一按 920px 居中对齐
        final runtimeHPad = constraints.maxWidth > 984
            ? (constraints.maxWidth - 920) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        final topPad = widget.showSegmentBar ? 2.0 : 16.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  segmentHPad,
                  AppSpacing.md,
                  segmentHPad,
                  14,
                ),
                child: AppSegmentedCardBar<AssistantSettingsSegment>(
                  highlightSelectedIcon: true,
                  scrollable: true,
                  items: [
                    AppSegmentedItem(
                      value: AssistantSettingsSegment.presets,
                      icon: Icons.psychology_outlined,
                      label: l10n.assistantSegmentPresets,
                    ),
                    AppSegmentedItem(
                      value: AssistantSettingsSegment.runtime,
                      icon: Icons.settings_suggest_outlined,
                      label: l10n.assistantSegmentRuntime,
                    ),
                  ],
                  selectedValue: _segment,
                  onValueChanged: _selectSegment,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: _segment.index,
                itemCount: AssistantSettingsSegment.values.length,
                itemBuilder: (context, index) =>
                    switch (AssistantSettingsSegment.values[index]) {
                      AssistantSettingsSegment.presets =>
                        widget.presetsTabBuilder(context),
                      AssistantSettingsSegment.runtime => SingleChildScrollView(
                        controller: _runtimeScrollController,
                        padding: EdgeInsets.fromLTRB(
                          runtimeHPad,
                          topPad,
                          runtimeHPad,
                          76,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _AgentRuntimeSection(
                              draft: widget.runtimeDraft,
                              providers: providers,
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            _WebSearchSection(draft: widget.runtimeDraft),
                          ],
                        ),
                      ),
                    },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 1. Agent 循环与上下文管理区块
class _AgentRuntimeSection extends StatefulWidget {
  final AssistantRuntimeDraft draft;
  final List<LlmProviderConfig> providers;

  const _AgentRuntimeSection({required this.draft, required this.providers});

  @override
  State<_AgentRuntimeSection> createState() => _AgentRuntimeSectionState();
}

class _AgentRuntimeSectionState extends State<_AgentRuntimeSection>
    with SettingsDraftMutateMixin<_AgentRuntimeSection> {
  AssistantRuntimeDraft get _draft => widget.draft;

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

/// 2. 网络搜索区块 (AnySearch)
class _WebSearchSection extends StatelessWidget {
  final AssistantRuntimeDraft draft;

  const _WebSearchSection({required this.draft});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionWebSearch),
        AppSettingTile(
          title: l10n.settingsAnySearchKeyTitle,
          control: SettingsKeyField(
            controller: draft.anySearchKeyController,
            hintText: 'as_sk-...',
            fillColor: context.colors.cardBackground,
          ),
        ),
      ],
    );
  }
}
