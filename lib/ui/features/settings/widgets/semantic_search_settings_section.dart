import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../data/models/semantic_search_models.dart';
import '../../../../data/services/danbooru_vector_index_service.dart';
import '../../../../data/services/embedding_service.dart';
import '../../../../data/services/prompt_library_vector_service.dart';
import '../../../../data/services/rerank_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/app_setting_tile.dart';
import '../../../core/widgets/app_transitions.dart';
import 'danbooru_vector_pack_dialog.dart';
import 'settings_shared.dart';

/// 语义检索与重排草稿状态（由 GeneralSettingsDraft 持有并在保存时聚合）
class SemanticSearchDraft {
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

  void notifyChanged() => onChanged?.call();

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
    for (final c in _controllers) {
      c.removeListener(notifyChanged);
      c.dispose();
    }
  }
}

/// 语义检索、个人词库向量化与 Rerank 重排设置区块（纯回调驱动，不耦合 ViewModel）
class SemanticSearchSettingsSection extends StatefulWidget {
  final SemanticSearchDraft draft;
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
    this.loadVectorStats,
    this.syncLibraryVectors,
  });

  @override
  State<SemanticSearchSettingsSection> createState() =>
      _SemanticSearchSettingsSectionState();
}

class _SemanticSearchSettingsSectionState
    extends State<SemanticSearchSettingsSection> {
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
  void initState() {
    super.initState();
    _refreshVectorStats();
    _refreshDanbooruIndexInfo();
  }

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

  Future<void> _refreshDanbooruIndexInfo() async {
    try {
      final info = await DanbooruVectorIndexService.instance.getInstalledInfo();
      if (!mounted) return;
      setState(() => _danbooruIndexInfo = info);
    } catch (_) {}
  }

  Future<void> _importDanbooruVectorPack() async {
    if (_danbooruIndexBusy) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['nhvec', 'gz'],
    );
    final filePath = picked?.files.single.path;
    if (filePath == null || filePath.isEmpty || !mounted) return;
    setState(() {
      _danbooruIndexBusy = true;
      _danbooruIndexStatus = '';
      _danbooruIndexError = false;
    });
    try {
      final info = await DanbooruVectorIndexService.instance
          .installFromLocalFile(filePath);
      if (!mounted) return;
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
    );
    if (!mounted || installed == null) return;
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
      await DanbooruVectorIndexService.instance.deleteInstalledIndex();
      if (!mounted) return;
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
    } catch (_) {}
  }

  Future<void> _testEmbedding() async {
    if (_testingEmbed) return;
    final l10n = context.l10n;
    setState(() {
      _testingEmbed = true;
      _embedTestMsg = '';
    });
    try {
      final dim = await EmbeddingService.instance.testConnection(
        _draft.toConfig(),
      );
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
      final score = await RerankService.instance.testConnection(
        _draft.toConfig(),
      );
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

  Widget _buildStatusLine(BuildContext context, bool ok, String msg) {
    final color = ok ? context.colors.success : context.colors.error;
    return Row(
      children: [
        Icon(
          ok
              ? Icons.check_circle_outline_rounded
              : Icons.error_outline_rounded,
          size: 14,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            msg,
            style: TextStyle(fontSize: 12, color: color),
          ),
        ),
      ],
    );
  }

  Widget _buildTextField(
    BuildContext context,
    TextEditingController controller, {
    required String hintText,
    double maxWidth = 260,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(
        height: 36,
        child: TextField(
          controller: controller,
          inputFormatters: inputFormatters,
          style: const TextStyle(fontSize: 12),
          decoration: settingsSoftInputDecoration(
            context,
            hintText: hintText,
            fillColor: context.colors.cardBackground,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(title: l10n.settingsSectionSemanticSearch),
        AppSettingTile.switchTile(
          title: l10n.settingsSemanticEmbeddingEnable,
          value: _draft.embeddingEnabled,
          onChanged: (val) {
            _mutate(() => _draft.embeddingEnabled = val);
            if (val) _refreshVectorStats();
          },
        ),
        AppPanelReveal(
          visible: _draft.embeddingEnabled,
          enableBlur: false,
          child: Column(
            children: [
              AppSettingTile(
                title: l10n.settingsSemanticPresetTitle,
                control: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in SemanticSearchPreset.all)
                      AppActionButton(
                        label: preset.label,
                        variant: AppActionButtonVariant.outlined,
                        onPressed: () {
                          _mutate(() => _draft.applyPreset(preset));
                          _refreshVectorStats();
                        },
                      ),
                  ],
                ),
              ),
              AppSettingTile(
                title: l10n.settingsSemanticProviderTitle,
                control: AppDropdown<EmbeddingProviderType>.simple(
                  value: _draft.embeddingProvider,
                  items: EmbeddingProviderType.values,
                  labelOf: (p) => _providerLabel(l10n, p),
                  variant: AppDropdownVariant.compact,
                  width: 180,
                  isExpanded: false,
                  onChanged: (val) {
                    _mutate(() => _draft.embeddingProvider = val);
                    _refreshVectorStats();
                  },
                ),
              ),
              AppSettingTile(
                title: l10n.settingsSemanticBaseUrlTitle,
                control: _buildTextField(
                  context,
                  _draft.embeddingBaseUrlController,
                  hintText: 'https://api.siliconflow.cn/v1',
                ),
              ),
              AppSettingTile(
                title: l10n.settingsSemanticApiKeyTitle,
                control: SettingsKeyField(
                  controller: _draft.embeddingApiKeyController,
                  hintText: 'sk-...',
                  width: 260,
                  soft: true,
                  fillColor: context.colors.cardBackground,
                ),
              ),
              AppSettingTile(
                title: l10n.settingsSemanticModelTitle,
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTextField(
                      context,
                      _draft.embeddingModelController,
                      hintText: 'BAAI/bge-m3',
                      maxWidth: 180,
                    ),
                    const SizedBox(width: 8),
                    AppActionButton(
                      icon: _embedTestOk && _embedTestMsg.isNotEmpty
                          ? Icons.check_circle_outline_rounded
                          : Icons.network_check_rounded,
                      label: _testingEmbed
                          ? l10n.settingsSemanticTesting
                          : l10n.settingsSemanticTestButton,
                      isLoading: _testingEmbed,
                      onPressed: _testingEmbed ? null : _testEmbedding,
                    ),
                  ],
                ),
                bottomChild: _embedTestMsg.isNotEmpty
                    ? _buildStatusLine(context, _embedTestOk, _embedTestMsg)
                    : null,
              ),
              AppSettingTile(
                title: l10n.settingsSemanticDimTitle,
                control: _buildTextField(
                  context,
                  _draft.embeddingDimController,
                  hintText: l10n.settingsSemanticDimHint,
                  maxWidth: 110,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
              ),
              if (widget.syncLibraryVectors != null)
                AppSettingTile(
                  title: l10n.settingsSemanticLibraryIndexTitle,
                  subtitle: indexSubtitle,
                  control: AppActionButton(
                    icon: Icons.sync_rounded,
                    label: _syncingVectors
                        ? l10n.settingsSemanticSyncing
                        : l10n.settingsSemanticSyncNow,
                    isLoading: _syncingVectors,
                    onPressed: _syncingVectors ? null : _syncLibraryVectors,
                  ),
                ),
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
                  children: [
                    AppActionButton(
                      icon: Icons.cloud_download_rounded,
                      label: l10n.settingsDanbooruVectorPackSelectButton,
                      variant: AppActionButtonVariant.primary,
                      onPressed: _danbooruIndexBusy
                          ? null
                          : _openDanbooruVectorPackDialog,
                    ),
                    AppActionButton(
                      icon: Icons.folder_open_rounded,
                      label: l10n.settingsDanbooruVectorIndexImport,
                      isLoading: _danbooruIndexBusy,
                      onPressed: _danbooruIndexBusy
                          ? null
                          : _importDanbooruVectorPack,
                    ),
                    if (_danbooruIndexInfo != null)
                      AppActionButton(
                        icon: Icons.delete_outline_rounded,
                        label: l10n.settingsDanbooruVectorIndexRemove,
                        variant: AppActionButtonVariant.danger,
                        onPressed: _danbooruIndexBusy
                            ? null
                            : _removeDanbooruVectorPack,
                      ),
                  ],
                ),
                bottomChild: _danbooruIndexError && _danbooruIndexStatus.isNotEmpty
                    ? _buildStatusLine(context, false, _danbooruIndexStatus)
                    : null,
              ),
            ],
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsSemanticRerankEnable,
          value: _draft.rerankEnabled,
          onChanged: (val) => _mutate(() => _draft.rerankEnabled = val),
        ),
        AppPanelReveal(
          visible: _draft.rerankEnabled,
          enableBlur: false,
          child: Column(
            children: [
              AppSettingTile(
                title: l10n.settingsSemanticRerankBaseUrlTitle,
                control: _buildTextField(
                  context,
                  _draft.rerankBaseUrlController,
                  hintText: 'https://api.siliconflow.cn/v1/rerank',
                ),
              ),
              AppSettingTile(
                title: l10n.settingsSemanticRerankApiKeyTitle,
                control: SettingsKeyField(
                  controller: _draft.rerankApiKeyController,
                  hintText: l10n.settingsSemanticRerankApiKeyHint,
                  width: 260,
                  soft: true,
                  fillColor: context.colors.cardBackground,
                ),
              ),
              AppSettingTile(
                title: l10n.settingsSemanticRerankModelTitle,
                control: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTextField(
                      context,
                      _draft.rerankModelController,
                      hintText: 'BAAI/bge-reranker-v2-m3',
                      maxWidth: 180,
                    ),
                    const SizedBox(width: 8),
                    AppActionButton(
                      icon: _rerankTestOk && _rerankTestMsg.isNotEmpty
                          ? Icons.check_circle_outline_rounded
                          : Icons.network_check_rounded,
                      label: _testingRerank
                          ? l10n.settingsSemanticTesting
                          : l10n.settingsSemanticTestButton,
                      isLoading: _testingRerank,
                      onPressed: _testingRerank ? null : _testRerank,
                    ),
                  ],
                ),
                bottomChild: _rerankTestMsg.isNotEmpty
                    ? _buildStatusLine(context, _rerankTestOk, _rerankTestMsg)
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
