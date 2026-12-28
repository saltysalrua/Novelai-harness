import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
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
      agentMaxRetries = config.agentMaxRetries,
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

  /// Agent 遇到错误/429 时的自动重试次数 (0..20)
  int agentMaxRetries;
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

  static List<AppSegmentedItem<AssistantSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n,
  ) => [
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
  ];

  @override
  State<AssistantSettingsTab> createState() => _AssistantSettingsTabState();
}

class _AssistantSettingsTabState extends State<AssistantSettingsTab>
    with
        SettingsSegmentStateMixin<
          AssistantSettingsTab,
          AssistantSettingsSegment
        > {
  late final SmoothWheelScrollController _runtimeScrollController =
      SmoothWheelScrollController();

  @override
  AssistantSettingsSegment get initialSegment => widget.initialSegment;

  @override
  ValueNotifier<AssistantSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  @override
  void dispose() {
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
        final segmentHPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
          maxContentWidth: SettingsPageMetrics.gridMaxWidth,
        );
        // 运行与上下文属于常规表单页，与其他表单页统一按 920px 居中对齐
        final runtimeHPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
        );
        final topPad = SettingsPageMetrics.topPadding(
          showSegmentBar: widget.showSegmentBar,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.showSegmentBar)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  segmentHPad,
                  AppSpacing.md,
                  segmentHPad,
                  AppSpacing.mdLg,
                ),
                child: AppSegmentedCardBar<AssistantSettingsSegment>(
                  highlightSelectedIcon: true,
                  scrollable: true,
                  items: AssistantSettingsTab.buildSegmentItems(l10n),
                  selectedValue: activeSegment,
                  onValueChanged: selectSegment,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: activeSegment.index,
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
                          SettingsPageMetrics.bottomScrollPadding,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SettingsResponsiveTwoColumn(
                              left: _AgentLoopSection(
                                draft: widget.runtimeDraft,
                              ),
                              right: _WebSearchSection(
                                draft: widget.runtimeDraft,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            SettingsResponsiveTwoColumn(
                              left: _ContextCompactionSection(
                                draft: widget.runtimeDraft,
                                providers: providers,
                              ),
                              right: _HistoryImageRetentionSection(
                                draft: widget.runtimeDraft,
                              ),
                            ),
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

/// 1A. Agent 执行限制区块
class _AgentLoopSection extends StatefulWidget {
  final AssistantRuntimeDraft draft;

  const _AgentLoopSection({required this.draft});

  @override
  State<_AgentLoopSection> createState() => _AgentLoopSectionState();
}

class _AgentLoopSectionState extends State<_AgentLoopSection>
    with SettingsDraftMutateMixin<_AgentLoopSection> {
  AssistantRuntimeDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.settingsSectionAgentLoop,
      children: [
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
        AppSettingTile(
          title: l10n.settingsAgentMaxRetriesTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppNumberSlider.integer(
            value: _draft.agentMaxRetries,
            min: 0,
            max: 20,
            onChanged: (v) => mutateDraft(() => _draft.agentMaxRetries = v),
          ),
        ),
      ],
    );
  }
}

/// 1B. 网络搜索区块 (AnySearch，与执行限制宽屏双列对称排布)
class _WebSearchSection extends StatelessWidget {
  final AssistantRuntimeDraft draft;

  const _WebSearchSection({required this.draft});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.settingsSectionWebSearch,
      children: [
        AppSettingTile(
          title: l10n.settingsAnySearchKeyTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppKeyField(
            controller: draft.anySearchKeyController,
            hintText: 'as_sk-...',
            width: null,
            fillColor: context.colors.cardBackground,
          ),
        ),
      ],
    );
  }
}

/// 2A. 上下文压缩独立小分组
class _ContextCompactionSection extends StatefulWidget {
  final AssistantRuntimeDraft draft;
  final List<LlmProviderConfig> providers;

  const _ContextCompactionSection({
    required this.draft,
    required this.providers,
  });

  @override
  State<_ContextCompactionSection> createState() =>
      _ContextCompactionSectionState();
}

class _ContextCompactionSectionState extends State<_ContextCompactionSection>
    with SettingsDraftMutateMixin<_ContextCompactionSection> {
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

    return AppSettingGroup(
      title: l10n.settingsSectionContextCompaction,
      children: [
        AppSettingTile.switchTile(
          title: l10n.settingsAutoCompaction,
          value: _draft.compactionEnabled,
          onChanged: (v) => mutateDraft(() => _draft.compactionEnabled = v),
        ),
        AppPanelReveal(
          visible: _draft.compactionEnabled,
          enableBlur: false,
          child: AppNestedGroup(
            child: Column(
              spacing: AppSpacing.xs,
              children: [
                AppSettingTile.switchTile(
                  title: l10n.settingsBackgroundCompaction,
                  value: _draft.backgroundCompaction,
                  onChanged: (v) =>
                      mutateDraft(() => _draft.backgroundCompaction = v),
                ),
                AppDropdownRowTile.simple(
                  title: l10n.settingsCompactionProvider,
                  value: summaryProvider?.id ?? '',
                  valueMonospace: false,
                  items: ['', ...providers.map((p) => p.id)],
                  labelOf: (id) => id.isEmpty
                      ? l10n.settingsFollowMainModel
                      : providers.firstWhere((p) => p.id == id).name,
                  onChanged: (id) => mutateDraft(() {
                    _draft.compactionProviderId = id;
                    _draft.compactionModelId = '';
                  }),
                ),
                AppPanelReveal(
                  visible: summaryProvider != null,
                  enableBlur: false,
                  child: AppNestedGroup(
                    child: AppDropdownRowTile.simple(
                      title: l10n.settingsCompactionModel,
                      value: models.any((m) => m.id == _draft.compactionModelId)
                          ? _draft.compactionModelId
                          : '',
                      valueMonospace: false,
                      items: ['', ...models.map((m) => m.id)],
                      labelOf: (id) => id.isEmpty
                          ? l10n.settingsFollowMainModel
                          : models.firstWhere((m) => m.id == id).name,
                      onChanged: (id) =>
                          mutateDraft(() => _draft.compactionModelId = id),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 2B. 历史图片保留独立小分组
class _HistoryImageRetentionSection extends StatefulWidget {
  final AssistantRuntimeDraft draft;

  const _HistoryImageRetentionSection({required this.draft});

  @override
  State<_HistoryImageRetentionSection> createState() =>
      _HistoryImageRetentionSectionState();
}

class _HistoryImageRetentionSectionState
    extends State<_HistoryImageRetentionSection>
    with SettingsDraftMutateMixin<_HistoryImageRetentionSection> {
  AssistantRuntimeDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final retentionMode = _draft.persistentImages
        ? _ImageRetentionMode.always
        : (_draft.retainedHistoryImages > 0
              ? _ImageRetentionMode.recentCache
              : _ImageRetentionMode.perTurn);

    return AppSettingGroup(
      title: l10n.settingsSectionHistoryImages,
      children: [
        AppSettingTile(
          title: l10n.settingsAgentImageRetentionTitle,
          control: AppFormSegmentedControl<_ImageRetentionMode>(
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
          child: AppNestedGroup(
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
