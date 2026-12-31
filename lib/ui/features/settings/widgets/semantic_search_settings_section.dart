import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/picked_file_payload.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/danbooru_vector_pack_dialog.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 语义检索与重排草稿状态（由 GeneralSettingsDraft 持有并在保存时聚合）
class SemanticSearchDraft implements NotifiableSettingsDraft {
  SemanticSearchDraft(SemanticSearchConfig config, {this.onChanged})
    : embeddingEnabled = config.embeddingEnabled,
      embeddingProvider = config.embeddingProvider,
      embeddingBaseUrlController = TextEditingController(
        text: config.embeddingBaseUrl,
      ),
      embeddingApiKeyController = TextEditingController(
        text: config.embeddingApiKey,
      ),
      embeddingModelController = TextEditingController(
        text: config.embeddingModel,
      ),
      embeddingDimController = TextEditingController(
        text: config.embeddingDimensions > 0
            ? config.embeddingDimensions.toString()
            : '',
      ),
      rerankEnabled = config.rerankEnabled,
      rerankBaseUrlController = TextEditingController(
        text: config.rerankBaseUrl,
      ),
      rerankApiKeyController = TextEditingController(text: config.rerankApiKey),
      rerankModelController = TextEditingController(text: config.rerankModel),
      rerankTopK = config.rerankTopK,
      danbooruRemoteUrlController = TextEditingController(
        text: config.danbooruRemoteUrl,
      ),
      danbooruVectorIndexUrlController = TextEditingController(
        text: config.danbooruVectorIndexUrl,
      ),
      enableAutocompleteOnlineSemantic =
          config.enableAutocompleteOnlineSemantic {
    for (final c in _controllers) {
      c.addListener(notifyChanged);
    }
  }

  final VoidCallback? onChanged;

  /// 路由状态版本：Embedding 配置或本地向量包安装状态变更时自增，
  /// 供标签补全与 Danbooru 搜索地址实时展示当前实际走的路由。
  final ValueNotifier<int> routeStateVersion = ValueNotifier<int>(0);
  bool hasInstalledDanbooruPack = false;

  /// 与 DanbooruSearchService.searchTags 一致的实时路由判定：
  /// 仅当 Embedding 就绪且已安装本地向量包时，Danbooru 语义搜词走本地优先。
  bool get usesLocalDanbooruVectorRoute =>
      hasInstalledDanbooruPack && toConfig().isEmbeddingReady;

  @override
  void notifyChanged() {
    routeStateVersion.value++;
    onChanged?.call();
  }

  void setInstalledDanbooruPack(bool installed) {
    if (hasInstalledDanbooruPack == installed) return;
    hasInstalledDanbooruPack = installed;
    routeStateVersion.value++;
  }

  bool embeddingEnabled;
  EmbeddingProviderType embeddingProvider;
  final TextEditingController embeddingBaseUrlController;
  final TextEditingController embeddingApiKeyController;
  final TextEditingController embeddingModelController;
  final TextEditingController embeddingDimController;

  bool rerankEnabled;
  final TextEditingController rerankBaseUrlController;
  final TextEditingController rerankApiKeyController;
  final TextEditingController rerankModelController;
  int rerankTopK;

  final TextEditingController danbooruRemoteUrlController;
  final TextEditingController danbooruVectorIndexUrlController;
  bool enableAutocompleteOnlineSemantic;

  List<TextEditingController> get _controllers => [
    embeddingBaseUrlController,
    embeddingApiKeyController,
    embeddingModelController,
    embeddingDimController,
    rerankBaseUrlController,
    rerankApiKeyController,
    rerankModelController,
    danbooruRemoteUrlController,
    danbooruVectorIndexUrlController,
  ];

  SemanticSearchConfig toConfig() {
    final parsedDim = int.tryParse(embeddingDimController.text.trim()) ?? 0;
    return SemanticSearchConfig(
      embeddingEnabled: embeddingEnabled,
      embeddingProvider: embeddingProvider,
      embeddingBaseUrl: embeddingBaseUrlController.text.trim(),
      embeddingApiKey: embeddingApiKeyController.text.trim(),
      embeddingModel: embeddingModelController.text.trim(),
      embeddingDimensions: parsedDim < 0 ? 0 : parsedDim.clamp(0, 4096),
      rerankEnabled: rerankEnabled,
      rerankBaseUrl: rerankBaseUrlController.text.trim(),
      rerankApiKey: rerankApiKeyController.text.trim(),
      rerankModel: rerankModelController.text.trim(),
      rerankTopK: rerankTopK.clamp(5, 100),
      danbooruRemoteUrl: danbooruRemoteUrlController.text.trim().isEmpty
          ? SemanticSearchConfig.defaultDanbooruRemoteUrl
          : danbooruRemoteUrlController.text.trim(),
      danbooruVectorIndexUrl: danbooruVectorIndexUrlController.text.trim(),
      enableAutocompleteOnlineSemantic: enableAutocompleteOnlineSemantic,
    );
  }

  void applyPreset(SemanticSearchPreset preset) {
    embeddingEnabled = true;
    embeddingProvider = preset.embeddingProvider;
    embeddingBaseUrlController.text = preset.embeddingBaseUrl;
    embeddingModelController.text = preset.embeddingModel;
    embeddingDimController.text = preset.embeddingDimensions > 0
        ? preset.embeddingDimensions.toString()
        : '';
    rerankEnabled = preset.enableRerank;
    if (preset.enableRerank) {
      rerankBaseUrlController.text = preset.rerankBaseUrl;
      rerankModelController.text = preset.rerankModel;
    }
    notifyChanged();
  }

  void dispose() {
    routeStateVersion.dispose();
    for (final c in _controllers) {
      c.removeListener(notifyChanged);
      c.dispose();
    }
  }
}

/// 语义检索、个人词库向量化与 Rerank 重排设置区块（纯回调驱动，不耦合 ViewModel）
class SemanticSearchSettingsSection extends StatefulWidget {
  final SemanticSearchDraft draft;
  final SettingsController? controller;
  final Future<PromptLibraryVectorStats> Function(SemanticSearchConfig config)?
  loadVectorStats;
  final Future<PromptLibraryVectorSyncResult> Function(
    SemanticSearchConfig config,
    void Function(int completed, int total) onProgress,
  )?
  syncLibraryVectors;

  const SemanticSearchSettingsSection({
    super.key,
    required this.draft,
    this.controller,
    this.loadVectorStats,
    this.syncLibraryVectors,
  });

  @override
  State<SemanticSearchSettingsSection> createState() =>
      _SemanticSearchSettingsSectionState();
}

class _SemanticSearchSettingsSectionState
    extends State<SemanticSearchSettingsSection>
    with SettingsDraftMutateMixin<SemanticSearchSettingsSection> {
  late final SettingsController _controller;
  late final bool _ownsController;
  bool _testingEmbed = false;
  String _embedTestMsg = '';
  bool _embedTestOk = false;

  bool _testingRerank = false;
  String _rerankTestMsg = '';
  bool _rerankTestOk = false;

  bool _syncingVectors = false;
  String _vectorStatus = '';
  PromptLibraryVectorStats? _vectorStats;

  DanbooruVectorIndexInfo? _danbooruIndexInfo;
  bool _danbooruIndexBusy = false;
  String _danbooruIndexStatus = '';
  bool _danbooruIndexError = false;

  SemanticSearchDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
    unawaited(_refreshVectorStats());
    unawaited(_refreshDanbooruIndexInfo());
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _refreshDanbooruIndexInfo() async {
    try {
      final info = await _controller.getInstalledDanbooruVectorInfo();
      if (!mounted) return;
      _draft.setInstalledDanbooruPack(info != null);
      setState(() => _danbooruIndexInfo = info);
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'SemanticSearchSettingsSection',
        operation: 'refreshDanbooruIndexInfo',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> _importDanbooruVectorPack() async {
    if (_danbooruIndexBusy) return;
    final picked = await _controller.pickLocalFile(
      type: PickedFileKind.custom,
      allowedExtensions: const ['nhvec', 'gz'],
      loadBytes: false,
    );
    final filePath = picked?.path;
    if (filePath == null || filePath.isEmpty || !mounted) return;
    setState(() {
      _danbooruIndexBusy = true;
      _danbooruIndexStatus = '';
      _danbooruIndexError = false;
    });
    try {
      final info = await _controller.installDanbooruVectorFromLocalFile(
        filePath,
      );
      if (!mounted) return;
      _draft.setInstalledDanbooruPack(true);
      setState(() {
        _danbooruIndexInfo = info;
        _danbooruIndexStatus = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _danbooruIndexError = true;
        _danbooruIndexStatus = e.toString();
      });
    } finally {
      if (mounted) setState(() => _danbooruIndexBusy = false);
    }
  }

  Future<void> _openDanbooruVectorPackDialog() async {
    if (_danbooruIndexBusy) return;
    final installed = await DanbooruVectorPackDialog.show(
      context,
      installedInfo: _danbooruIndexInfo,
      initialCustomUrl: _draft.danbooruVectorIndexUrlController.text.trim(),
      controller: _controller,
    );
    if (!mounted || installed == null) return;
    _draft.setInstalledDanbooruPack(true);
    setState(() {
      _danbooruIndexInfo = installed;
      _danbooruIndexError = false;
      _danbooruIndexStatus = '';
    });
  }

  Future<void> _removeDanbooruVectorPack() async {
    if (_danbooruIndexBusy) return;
    setState(() {
      _danbooruIndexBusy = true;
      _danbooruIndexStatus = '';
      _danbooruIndexError = false;
    });
    try {
      await _controller.deleteInstalledDanbooruVectorIndex();
      if (!mounted) return;
      _draft.setInstalledDanbooruPack(false);
      setState(() => _danbooruIndexInfo = null);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _danbooruIndexError = true;
        _danbooruIndexStatus = e.toString();
      });
    } finally {
      if (mounted) setState(() => _danbooruIndexBusy = false);
    }
  }

  Future<void> _refreshVectorStats() async {
    final loader = widget.loadVectorStats;
    if (loader == null) return;
    try {
      final stats = await loader(_draft.toConfig());
      if (!mounted) return;
      setState(() => _vectorStats = stats);
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'SemanticSearchSettingsSection',
        operation: 'refreshVectorStats',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> _testEmbedding() async {
    if (_testingEmbed) return;
    final l10n = context.l10n;
    setState(() {
      _testingEmbed = true;
      _embedTestMsg = '';
    });
    try {
      final dim = await _controller.testEmbeddingConnection(_draft.toConfig());
      if (!mounted) return;
      setState(() {
        _embedTestOk = true;
        _embedTestMsg = l10n.settingsSemanticTestOk(dim);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _embedTestOk = false;
        _embedTestMsg = e.toString();
      });
    } finally {
      if (mounted) setState(() => _testingEmbed = false);
    }
  }

  Future<void> _testRerank() async {
    if (_testingRerank) return;
    final l10n = context.l10n;
    setState(() {
      _testingRerank = true;
      _rerankTestMsg = '';
    });
    try {
      final score = await _controller.testRerankConnection(_draft.toConfig());
      if (!mounted) return;
      setState(() {
        _rerankTestOk = true;
        _rerankTestMsg = l10n.settingsSemanticRerankTestOk(
          score.toStringAsFixed(2),
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _rerankTestOk = false;
        _rerankTestMsg = e.toString();
      });
    } finally {
      if (mounted) setState(() => _testingRerank = false);
    }
  }

  Future<void> _syncLibraryVectors() async {
    final syncer = widget.syncLibraryVectors;
    if (_syncingVectors || syncer == null) return;
    final l10n = context.l10n;
    setState(() {
      _syncingVectors = true;
      _vectorStatus = l10n.settingsSemanticSyncing;
    });
    try {
      final cfg = _draft.toConfig().copyWith(embeddingEnabled: true);
      final res = await syncer(cfg, (done, total) {
        if (mounted) {
          setState(() => _vectorStatus = '$done / $total');
        }
      });
      if (!mounted) return;
      setState(() {
        _vectorStatus = l10n.settingsSemanticSyncDone(
          res.updatedCount,
          res.removedCount,
        );
      });
      await _refreshVectorStats();
    } catch (e) {
      if (!mounted) return;
      setState(() => _vectorStatus = e.toString());
    } finally {
      if (mounted) setState(() => _syncingVectors = false);
    }
  }

  String _providerLabel(AppLocalizations l10n, EmbeddingProviderType type) =>
      switch (type) {
        EmbeddingProviderType.openaiCompatible =>
          l10n.settingsSemanticProviderOpenAi,
        EmbeddingProviderType.gemini => l10n.settingsSemanticProviderGemini,
        EmbeddingProviderType.cohere => l10n.settingsSemanticProviderCohere,
      };

  bool _matchesPreset(SemanticSearchPreset preset) {
    return _draft.embeddingProvider == preset.embeddingProvider &&
        _draft.embeddingBaseUrlController.text.trim() ==
            preset.embeddingBaseUrl &&
        _draft.embeddingModelController.text.trim() == preset.embeddingModel;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final stats = _vectorStats;
    final indexSubtitle = _vectorStatus.isNotEmpty
        ? _vectorStatus
        : (stats != null
              ? l10n.settingsSemanticLibraryIndexStats(
                  stats.indexedEntries,
                  stats.totalEntries,
                )
              : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. 语义检索 Embedding 服务（独立小分组）
        AppSettingGroup(
          title: l10n.settingsSectionSemanticSearch,
          children: [
            AppSettingTile.switchTile(
              title: l10n.settingsSemanticEmbeddingEnable,
              value: _draft.embeddingEnabled,
              onChanged: (val) {
                mutateDraft(() => _draft.embeddingEnabled = val);
                if (val) unawaited(_refreshVectorStats());
              },
            ),
            AppPanelReveal(
              visible: _draft.embeddingEnabled,
              enableBlur: false,
              child: AppNestedGroup(
                child: Column(
                  spacing: AppSpacing.xs,
                  children: [
                    AppSettingTile(
                      title: l10n.settingsSemanticPresetTitle,
                      control: Builder(
                        builder: (ctx) => Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: AppFormStackedScope.isStacked(ctx)
                              ? WrapAlignment.start
                              : WrapAlignment.end,
                          children: [
                            for (final preset in SemanticSearchPreset.all)
                              AppToolChip(
                                label: preset.label,
                                isSelected: _matchesPreset(preset),
                                variant: AppToolChipVariant.tinted,
                                height: AppFormMetrics.toolbarHeight,
                                radius: AppRadius.md,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.smMd,
                                ),
                                unselectedBackgroundColor:
                                    colors.cardBackground,
                                onTap: () {
                                  mutateDraft(() => _draft.applyPreset(preset));
                                  unawaited(_refreshVectorStats());
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    AppDropdownRowTile<EmbeddingProviderType>.simple(
                      title: l10n.settingsSemanticProviderTitle,
                      value: _draft.embeddingProvider,
                      valueMonospace: false,
                      items: EmbeddingProviderType.values,
                      labelOf: (p) => _providerLabel(l10n, p),
                      onChanged: (val) {
                        mutateDraft(() => _draft.embeddingProvider = val);
                        unawaited(_refreshVectorStats());
                      },
                    ),
                    AppSettingTile(
                      title: l10n.settingsSemanticBaseUrlTitle,
                      control: AppTextField(
                        controller: _draft.embeddingBaseUrlController,
                        hintText: 'https://api.siliconflow.cn/v1',
                        maxWidth: AppFormMetrics.fieldWidth,
                        fillColor: colors.cardBackground,
                      ),
                    ),
                    AppSettingTile(
                      title: l10n.settingsSemanticApiKeyTitle,
                      control: AppKeyField(
                        controller: _draft.embeddingApiKeyController,
                        hintText: 'sk-...',
                        width: AppFormMetrics.fieldWidth,
                        fillColor: colors.cardBackground,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppSettingTile(
                          title: l10n.settingsSemanticModelTitle,
                          control: AppInputActionRow(
                            controller: _draft.embeddingModelController,
                            hintText: 'BAAI/bge-m3',
                            fillColor: colors.cardBackground,
                            actionIcon: _embedTestOk && _embedTestMsg.isNotEmpty
                                ? Icons.check_circle_outline_rounded
                                : Icons.network_check_rounded,
                            actionLabel: _testingEmbed
                                ? l10n.settingsSemanticTesting
                                : l10n.settingsSemanticTestButton,
                            actionStableLabels: <String>[
                              l10n.settingsSemanticTestButton,
                              l10n.settingsSemanticTesting,
                            ],
                            actionLoading: _testingEmbed,
                            onActionPressed: _testingEmbed
                                ? null
                                : _testEmbedding,
                          ),
                        ),
                        AppPanelReveal(
                          visible: _embedTestMsg.isNotEmpty,
                          enableBlur: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              0,
                              AppSpacing.md,
                              AppSpacing.sm,
                            ),
                            child: AppStatusBanner(
                              isSuccess: _embedTestOk,
                              message: _embedTestMsg,
                            ),
                          ),
                        ),
                      ],
                    ),
                    AppSettingTile(
                      title: l10n.settingsSemanticDimTitle,
                      control: AppTextField(
                        controller: _draft.embeddingDimController,
                        hintText: l10n.settingsSemanticDimHint,
                        width: AppFormMetrics.fieldWidthCompact,
                        fillColor: colors.cardBackground,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        // 2. 本地向量索引（开启 Embedding 时独立拆分为精巧小分组）
        AppPanelReveal(
          visible: _draft.embeddingEnabled,
          enableBlur: false,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.lg),
            child: AppSettingGroup(
              title: l10n.settingsSectionLocalVectorIndex,
              children: [
                if (widget.syncLibraryVectors != null)
                  AppSettingTile(
                    title: l10n.settingsSemanticLibraryIndexTitle,
                    subtitle: indexSubtitle,
                    keepInline: true,
                    control: AppActionButton(
                      icon: Icons.sync_rounded,
                      label: _syncingVectors
                          ? l10n.settingsSemanticSyncing
                          : l10n.cloudSyncQuickSyncNow,
                      stableLabels: <String>[
                        l10n.cloudSyncQuickSyncNow,
                        l10n.settingsSemanticSyncing,
                      ],
                      height: AppFormMetrics.controlHeight,
                      isLoading: _syncingVectors,
                      onPressed: _syncingVectors ? null : _syncLibraryVectors,
                    ),
                  ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSettingTile(
                      title: l10n.settingsDanbooruVectorIndexTitle,
                      subtitle: _danbooruIndexStatus.isNotEmpty
                          ? _danbooruIndexStatus
                          : (_danbooruIndexInfo != null
                                ? l10n.settingsDanbooruVectorIndexInfo(
                                    _danbooruIndexInfo!.count,
                                    _danbooruIndexInfo!.dimensions,
                                    _danbooruIndexInfo!.quantLabel,
                                    (_danbooruIndexInfo!.fileSizeBytes /
                                            (1024 * 1024))
                                        .toStringAsFixed(1),
                                  )
                                : l10n.settingsDanbooruVectorIndexNone),
                      control: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AppActionButton(
                            icon: Icons.cloud_download_rounded,
                            label: l10n.settingsDanbooruVectorPackSelectButton,
                            variant: AppActionButtonVariant.primary,
                            height: AppFormMetrics.controlHeight,
                            onPressed: _danbooruIndexBusy
                                ? null
                                : _openDanbooruVectorPackDialog,
                          ),
                          AppActionButton(
                            icon: Icons.folder_open_rounded,
                            label: l10n.settingsDanbooruVectorIndexImport,
                            height: AppFormMetrics.controlHeight,
                            isLoading: _danbooruIndexBusy,
                            onPressed: _danbooruIndexBusy
                                ? null
                                : _importDanbooruVectorPack,
                          ),
                          if (_danbooruIndexInfo != null)
                            AppIconButton(
                              icon: Icons.delete_outline_rounded,
                              size: AppFormMetrics.controlHeight,
                              iconSize: 16,
                              radius: AppRadius.md,
                              variant: AppIconButtonVariant.outlined,
                              iconColor: colors.error,
                              tooltip: l10n.settingsDanbooruVectorIndexRemove,
                              onPressed: _danbooruIndexBusy
                                  ? null
                                  : _removeDanbooruVectorPack,
                            ),
                        ],
                      ),
                    ),
                    AppPanelReveal(
                      visible:
                          _danbooruIndexError &&
                          _danbooruIndexStatus.isNotEmpty,
                      enableBlur: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          0,
                          AppSpacing.md,
                          AppSpacing.sm,
                        ),
                        child: AppStatusBanner(
                          isSuccess: false,
                          message: _danbooruIndexStatus,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: AppSpacing.lg),

        // 3. 语义重排 Rerank（独立小分组）
        AppSettingGroup(
          title: l10n.settingsSectionSemanticRerank,
          children: [
            AppSettingTile.switchTile(
              title: l10n.settingsSemanticRerankEnable,
              value: _draft.rerankEnabled,
              onChanged: (val) => mutateDraft(() => _draft.rerankEnabled = val),
            ),
            AppPanelReveal(
              visible: _draft.rerankEnabled,
              enableBlur: false,
              child: AppNestedGroup(
                child: Column(
                  spacing: AppSpacing.xs,
                  children: [
                    AppSettingTile(
                      title: l10n.settingsSemanticRerankBaseUrlTitle,
                      control: AppTextField(
                        controller: _draft.rerankBaseUrlController,
                        hintText: 'https://api.siliconflow.cn/v1/rerank',
                        maxWidth: AppFormMetrics.fieldWidth,
                        fillColor: colors.cardBackground,
                      ),
                    ),
                    AppSettingTile(
                      title: l10n.settingsSemanticRerankApiKeyTitle,
                      control: AppKeyField(
                        controller: _draft.rerankApiKeyController,
                        hintText: l10n.settingsSemanticRerankApiKeyHint,
                        width: AppFormMetrics.fieldWidth,
                        fillColor: colors.cardBackground,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppSettingTile(
                          title: l10n.settingsSemanticRerankModelTitle,
                          control: AppInputActionRow(
                            controller: _draft.rerankModelController,
                            hintText: 'BAAI/bge-reranker-v2-m3',
                            fillColor: colors.cardBackground,
                            actionIcon:
                                _rerankTestOk && _rerankTestMsg.isNotEmpty
                                ? Icons.check_circle_outline_rounded
                                : Icons.network_check_rounded,
                            actionLabel: _testingRerank
                                ? l10n.settingsSemanticTesting
                                : l10n.settingsSemanticTestButton,
                            actionStableLabels: <String>[
                              l10n.settingsSemanticTestButton,
                              l10n.settingsSemanticTesting,
                            ],
                            actionLoading: _testingRerank,
                            onActionPressed: _testingRerank
                                ? null
                                : _testRerank,
                          ),
                        ),
                        AppPanelReveal(
                          visible: _rerankTestMsg.isNotEmpty,
                          enableBlur: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              0,
                              AppSpacing.md,
                              AppSpacing.sm,
                            ),
                            child: AppStatusBanner(
                              isSuccess: _rerankTestOk,
                              message: _rerankTestMsg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.lg),

        // 4. 远程标签源（独立小分组）
        AppSettingGroup(
          title: l10n.settingsSectionRemoteTagSource,
          children: [
            ValueListenableBuilder<int>(
              valueListenable: _draft.routeStateVersion,
              builder: (context, _, _) {
                final localFirst = _draft.usesLocalDanbooruVectorRoute;
                return AppSettingTile(
                  title: l10n.settingsDanbooruRemoteUrlTitle,
                  subtitle: localFirst
                      ? l10n.settingsDanbooruRemoteUrlSubtitleLocalFirst
                      : l10n.settingsDanbooruRemoteUrlSubtitleRemote,
                  control: AppTextField(
                    controller: _draft.danbooruRemoteUrlController,
                    hintText: SemanticSearchConfig.defaultDanbooruRemoteUrl,
                    maxWidth: AppFormMetrics.fieldWidth,
                    fillColor: colors.cardBackground,
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
