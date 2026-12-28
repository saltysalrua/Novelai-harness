import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/tag_dictionary_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/semantic_search_settings_section.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/shared/widgets/prompt_organizer_category_selector.dart';

/// 词库与检索页内子分段
enum LibrarySearchSettingsSegment { tagsAndSemantic, organizer }

/// 预设下拉项轻量表示（解耦 settings 与 core/harness 的直接依赖）
typedef SettingsPresetOption = ({String id, String name});

/// 词库与检索页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)：
/// - Danbooru 标签补全与词库更新
/// - 语义检索与重排 (Embedding / Rerank / 向量索引与本地向量包)
/// - 词库后台整理 (服务商 / 模型 / 思考强度 / 预设 / 分类 / 指令)
class LibrarySearchSettingsDraft implements NotifiableSettingsDraft {
  LibrarySearchSettingsDraft(AppConfig config, {this.onChanged})
    : enableTagAutocomplete = config.enableTagAutocomplete,
      showTagTranslations = config.showTagTranslations,
      showTagCategoryColors = config.showTagCategoryColors,
      enableTagDictionaryAutoUpdate = config.enableTagDictionaryAutoUpdate,
      semanticSearch = SemanticSearchDraft(
        config.semanticSearch,
        onChanged: onChanged,
      ),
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

  bool enableTagAutocomplete;
  bool showTagTranslations;
  bool showTagCategoryColors;
  bool enableTagDictionaryAutoUpdate;

  final SemanticSearchDraft semanticSearch;

  String inboxOrganizerProviderId;
  String inboxOrganizerModelId;
  String inboxOrganizerThinkingEffort;
  bool inboxAutoRerunPreview;
  List<String> inboxOrganizerExcludedCategories;
  String inboxOrganizerPresetId;
  String inboxOrganizerCustomInstructions;

  void dispose() {
    semanticSearch.dispose();
  }
}

/// 词库与检索设置页：
/// - 标签与语义：Danbooru 标签补全 + 语义检索与重排
/// - 词库整理：词库后台整理配置
class LibrarySearchSettingsTab extends StatefulWidget {
  final LibrarySearchSettingsDraft draft;
  final SettingsController? controller;
  final Future<PromptLibraryVectorStats> Function(SemanticSearchConfig config)?
  loadLibraryVectorStats;
  final Future<PromptLibraryVectorSyncResult> Function(
    SemanticSearchConfig config,
    void Function(int completed, int total) onProgress,
  )?
  syncLibraryVectors;
  final List<LlmProviderConfig> Function()? getProviders;
  final String Function()? getActiveProviderId;
  final List<SettingsPresetOption> Function()? getPresetOptions;
  final LibrarySearchSettingsSegment initialSegment;
  final ValueNotifier<LibrarySearchSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const LibrarySearchSettingsTab({
    super.key,
    required this.draft,
    this.controller,
    this.loadLibraryVectorStats,
    this.syncLibraryVectors,
    this.getProviders,
    this.getActiveProviderId,
    this.getPresetOptions,
    this.initialSegment = LibrarySearchSettingsSegment.tagsAndSemantic,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  static List<AppSegmentedItem<LibrarySearchSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n,
  ) => [
    AppSegmentedItem(
      value: LibrarySearchSettingsSegment.tagsAndSemantic,
      icon: Icons.manage_search_rounded,
      label: l10n.librarySegmentTagsAndSemantic,
    ),
    AppSegmentedItem(
      value: LibrarySearchSettingsSegment.organizer,
      icon: Icons.auto_awesome_mosaic_outlined,
      label: l10n.librarySegmentOrganizer,
    ),
  ];

  @override
  State<LibrarySearchSettingsTab> createState() =>
      _LibrarySearchSettingsTabState();
}

class _LibrarySearchSettingsTabState extends State<LibrarySearchSettingsTab>
    with
        SettingsSegmentStateMixin<
          LibrarySearchSettingsTab,
          LibrarySearchSettingsSegment
        > {
  late final SettingsController _controller;
  late final bool _ownsController;
  late final SmoothWheelScrollController _tagsScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _organizerScrollController =
      SmoothWheelScrollController();

  @override
  LibrarySearchSettingsSegment get initialSegment => widget.initialSegment;

  @override
  ValueNotifier<LibrarySearchSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
  }

  @override
  void dispose() {
    _tagsScrollController.dispose();
    _organizerScrollController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final providers =
        widget.getProviders?.call() ?? const <LlmProviderConfig>[];
    final presetOptions =
        widget.getPresetOptions?.call() ?? const <SettingsPresetOption>[];

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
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
                  hPad,
                  AppSpacing.md,
                  hPad,
                  AppSpacing.mdLg,
                ),
                child: AppSegmentedCardBar<LibrarySearchSettingsSegment>(
                  highlightSelectedIcon: true,
                  scrollable: true,
                  items: LibrarySearchSettingsTab.buildSegmentItems(l10n),
                  selectedValue: activeSegment,
                  onValueChanged: selectSegment,
                ),
              ),
            Expanded(
              child: AppPageStack(
                index: activeSegment.index,
                itemCount: LibrarySearchSettingsSegment.values.length,
                itemBuilder: (context, index) =>
                    switch (LibrarySearchSettingsSegment.values[index]) {
                      LibrarySearchSettingsSegment.tagsAndSemantic =>
                        SingleChildScrollView(
                          controller: _tagsScrollController,
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            topPad,
                            hPad,
                            SettingsPageMetrics.bottomScrollPadding,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SettingsResponsiveTwoColumn(
                                left: _TagAutocompleteSection(
                                  draft: widget.draft,
                                ),
                                right: _TagDictionarySection(
                                  draft: widget.draft,
                                  controller: _controller,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              SemanticSearchSettingsSection(
                                draft: widget.draft.semanticSearch,
                                controller: _controller,
                                loadVectorStats: widget.loadLibraryVectorStats,
                                syncLibraryVectors: widget.syncLibraryVectors,
                              ),
                            ],
                          ),
                        ),
                      LibrarySearchSettingsSegment.organizer =>
                        SingleChildScrollView(
                          controller: _organizerScrollController,
                          padding: EdgeInsets.fromLTRB(
                            hPad,
                            topPad,
                            hPad,
                            SettingsPageMetrics.bottomScrollPadding,
                          ),
                          child: _InboxOrganizerSection(
                            draft: widget.draft,
                            providers: providers,
                            presets: presetOptions,
                            getActiveProviderId: widget.getActiveProviderId,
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

/// 1A. Danbooru 标签补全区块（与右侧离线词库卡在宽屏双列对称排布）
class _TagAutocompleteSection extends StatefulWidget {
  final LibrarySearchSettingsDraft draft;

  const _TagAutocompleteSection({required this.draft});

  @override
  State<_TagAutocompleteSection> createState() =>
      _TagAutocompleteSectionState();
}

class _TagAutocompleteSectionState extends State<_TagAutocompleteSection>
    with SettingsDraftMutateMixin<_TagAutocompleteSection> {
  LibrarySearchSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return AppSettingGroup(
      title: l10n.settingsSectionTagAutocomplete,
      children: [
        AppSettingTile.switchTile(
          title: l10n.settingsTagAutocompleteTitle,
          value: _draft.enableTagAutocomplete,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableTagAutocomplete = val),
        ),
        AppPanelReveal(
          visible: _draft.enableTagAutocomplete,
          enableBlur: false,
          child: AppNestedGroup(
            child: ValueListenableBuilder<int>(
              valueListenable: _draft.semanticSearch.routeStateVersion,
              builder: (context, _, _) {
                final semanticOn =
                    _draft.semanticSearch.enableAutocompleteOnlineSemantic;
                final usesLocal =
                    _draft.semanticSearch.usesLocalDanbooruVectorRoute;
                return AppSettingTile.switchTile(
                  title: l10n.settingsTagAutocompleteOnlineTitle,
                  subtitle: semanticOn
                      ? (usesLocal
                            ? l10n.settingsTagAutocompleteSemanticRouteLocal
                            : l10n.settingsTagAutocompleteSemanticRouteRemote)
                      : null,
                  value: semanticOn,
                  onChanged: (val) => mutateDraft(
                    () =>
                        _draft.semanticSearch.enableAutocompleteOnlineSemantic =
                            val,
                  ),
                );
              },
            ),
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsTagTranslationsTitle,
          value: _draft.showTagTranslations,
          onChanged: (val) =>
              mutateDraft(() => _draft.showTagTranslations = val),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsTagColorsTitle,
          value: _draft.showTagCategoryColors,
          onChanged: (val) =>
              mutateDraft(() => _draft.showTagCategoryColors = val),
        ),
      ],
    );
  }
}

/// 1B. 标签词库更新区块
class _TagDictionarySection extends StatefulWidget {
  final LibrarySearchSettingsDraft draft;
  final SettingsController controller;

  const _TagDictionarySection({required this.draft, required this.controller});

  @override
  State<_TagDictionarySection> createState() => _TagDictionarySectionState();
}

class _TagDictionarySectionState extends State<_TagDictionarySection>
    with SettingsDraftMutateMixin<_TagDictionarySection> {
  LibrarySearchSettingsDraft get _draft => widget.draft;
  TagDictMeta? _dictMeta;
  bool _dictUpdating = false;
  String _dictStatus = '';
  bool _dictStatusIsError = false;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDictInfo());
  }

  Future<void> _refreshDictInfo() async {
    final meta = await widget.controller.loadTagDictionaryMeta();
    if (!mounted) return;
    setState(() => _dictMeta = meta);
  }

  Future<void> _updateDictionary() async {
    if (_dictUpdating) return;
    setState(() {
      _dictUpdating = true;
      _dictStatus = '';
      _dictStatusIsError = false;
    });
    try {
      final result = await widget.controller.updateTagDictionaryNow(
        onStatus: (stage) {
          if (mounted) {
            setState(() {
              _dictStatus = stage;
              _dictStatusIsError = false;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _dictStatus = result.message;
        _dictStatusIsError = false;
      });
      await _refreshDictInfo();
    } catch (e) {
      if (mounted) {
        setState(() {
          _dictStatus = context.l10n.dictUpdateFailed(e.toString());
          _dictStatusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _dictUpdating = false);
    }
  }

  String _dictInfoText(AppLocalizations l10n) {
    final count = widget.controller.tagDictionaryCount;
    final meta = _dictMeta;
    if (meta != null) {
      final date = DateFormat('yyyy-MM-dd HH:mm').format(meta.installedAt);
      return l10n.dictOnlineInfo(meta.entryCount, date);
    }
    return count > 0 ? l10n.dictBuiltinInfo(count) : l10n.dictBuiltinLoading;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return AppSettingGroup(
      title: l10n.settingsSectionTagDictionary,
      children: [
        AppSettingTile(
          title: l10n.settingsDictUpdateTitle,
          subtitle: _dictStatus.isNotEmpty ? _dictStatus : _dictInfoText(l10n),
          subtitleColor: _dictStatusIsError ? context.colors.error : null,
          keepInline: true,
          control: AppActionButton(
            icon: Icons.cloud_download_rounded,
            label: l10n.settingsDictUpdateNowButton,
            height: AppFormMetrics.controlHeight,
            isLoading: _dictUpdating,
            onPressed: _dictUpdating ? null : _updateDictionary,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsDictAutoCheckTitle,
          value: _draft.enableTagDictionaryAutoUpdate,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableTagDictionaryAutoUpdate = val),
        ),
      ],
    );
  }
}

/// 2. 词库后台整理区块
class _InboxOrganizerSection extends StatefulWidget {
  final LibrarySearchSettingsDraft draft;
  final List<LlmProviderConfig> providers;
  final List<SettingsPresetOption> presets;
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
  LibrarySearchSettingsDraft get _draft => widget.draft;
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
        ? '${l10n.commonDefault} (${thinkingEffortLabelOf(l10n, effectiveOrganizerModel.defaultThinkingEffort)})'
        : l10n.commonDefault;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsResponsiveTwoColumn(
          left: AppSettingGroup(
            title: l10n.settingsSectionInboxModel,
            children: [
              AppDropdownRowTile.simple(
                title: l10n.libraryInboxOrganizerProviderTitle,
                value: organizerProvider?.id ?? '',
                valueMonospace: false,
                items: ['', ...providers.map((p) => p.id)],
                labelOf: (id) => id.isEmpty
                    ? l10n.settingsFollowMainModel
                    : providers.firstWhere((p) => p.id == id).name,
                onChanged: (id) => mutateDraft(() {
                  _draft.inboxOrganizerProviderId = id;
                  _draft.inboxOrganizerModelId = '';
                  _draft.inboxOrganizerThinkingEffort = '';
                }),
              ),
              AppPanelReveal(
                visible: organizerProvider != null,
                enableBlur: false,
                child: AppNestedGroup(
                  child: AppDropdownRowTile.simple(
                    title: l10n.libraryInboxOrganizerModelTitle,
                    value:
                        organizerModels.any(
                          (m) => m.id == _draft.inboxOrganizerModelId,
                        )
                        ? _draft.inboxOrganizerModelId
                        : '',
                    valueMonospace: false,
                    items: ['', ...organizerModels.map((m) => m.id)],
                    labelOf: (id) => id.isEmpty
                        ? l10n.settingsFollowMainModel
                        : organizerModels.firstWhere((m) => m.id == id).name,
                    onChanged: (id) => mutateDraft(() {
                      _draft.inboxOrganizerModelId = id;
                      final nextModel = _resolveEffectiveOrganizerModel(
                        providers,
                      );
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
              AppPanelReveal(
                visible: organizerThinkingLevels.isNotEmpty,
                enableBlur: false,
                child: AppNestedGroup(
                  child: AppDropdownRowTile<String>.simple(
                    title: l10n.libraryInboxOrganizerThinkingEffortTitle,
                    value: validOrganizerEffortId,
                    valueMonospace: false,
                    items: ['', ...organizerThinkingLevels.map((e) => e.id)],
                    labelOf: (id) => id.isEmpty
                        ? defaultEffortLabel
                        : thinkingEffortLabelOf(
                            l10n,
                            ThinkingEffort.fromId(id),
                          ),
                    onChanged: (id) => mutateDraft(
                      () => _draft.inboxOrganizerThinkingEffort = id,
                    ),
                  ),
                ),
              ),
            ],
          ),
          right: AppSettingGroup(
            title: l10n.settingsSectionInboxPresetAndTrigger,
            children: [
              AppDropdownRowTile.simple(
                title: l10n.libraryInboxOrganizerPresetTitle,
                value: validOrganizerPresetId,
                valueMonospace: false,
                items: ['', ...presets.map((p) => p.id)],
                labelOf: (id) => id.isEmpty
                    ? l10n.libraryInboxOrganizerPresetDefault
                    : presets.firstWhere((p) => p.id == id).name,
                onChanged: (id) =>
                    mutateDraft(() => _draft.inboxOrganizerPresetId = id),
              ),
              AppSettingTile.switchTile(
                title: l10n.libraryInboxOrganizerAutoRerunTitle,
                subtitle: l10n.libraryInboxOrganizerAutoRerunSubtitle,
                value: _draft.inboxAutoRerunPreview,
                onChanged: (v) =>
                    mutateDraft(() => _draft.inboxAutoRerunPreview = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSettingGroup(
          title: l10n.settingsSectionInboxCategories,
          children: [
            AppSettingTile(
              title: l10n.libraryInboxOrganizerCategoriesTitle,
              subtitle: l10n.libraryInboxOrganizerCategoriesHint,
              control: const SizedBox.shrink(),
              bottomChild: PromptOrganizerCategorySelector(
                excludedCategories: _draft.inboxOrganizerExcludedCategories
                    .toSet(),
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
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSettingGroup(
          title: l10n.settingsSectionInboxInstructions,
          children: [
            AppSettingTile(
              title: l10n.libraryInboxOrganizerCustomInstructionsTitle,
              control: const SizedBox.shrink(),
              bottomChild: AppTextField(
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
        ),
      ],
    );
  }
}
