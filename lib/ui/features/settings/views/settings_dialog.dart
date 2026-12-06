import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/harness/presets/agent_preset.dart';
import '../../../../data/models/llm_models.dart';
import '../../../../data/services/config_service.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_icon_label.dart';
import '../../../core/widgets/app_nav_tile.dart';
import '../../../core/widgets/app_page_stack.dart';
import '../../../core/widgets/app_segmented_controls.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_transitions.dart';
import '../../../core/widgets/custom_title_bar.dart';
import '../../../../l10n/app_localizations.dart';
import '../../studio/view_models/studio_view_model.dart';
import '../widgets/bill_settings_tab.dart';
import '../widgets/cloud_sync_settings_tab.dart';
import '../widgets/defaults_settings_tab.dart';
import '../widgets/extensions_settings_tab.dart';
import '../widgets/general_settings_tab.dart';
import '../widgets/image_save_template_settings.dart';
import '../widgets/models_settings_tab.dart';
import '../widgets/presets_settings_tab.dart';
import '../widgets/settings_shared.dart';

/// 全局设置整页视图：柔和圆润画布 + 左侧无框导航 + 右侧圆角卡片详情 + 按需悬浮保存坞
///
/// 各标签页持有独立的草稿状态 (Draft)，由本壳统一创建、装配与聚合保存；
/// AppPageStack 首次激活时懒构建标签页，轻量过渡并保留输入与滚动状态；
/// 仅在检测到未保存更改时于右下角浮现「放弃更改 / 保存设置」胶囊条。
class SettingsDialog extends StatefulWidget {
  static const int cloudSyncTabIndex = 6;

  final StudioViewModel viewModel;
  final int initialTabIndex;

  const SettingsDialog({
    super.key,
    required this.viewModel,
    this.initialTabIndex = 0,
  });

  static Future<void> show(
    BuildContext context,
    StudioViewModel viewModel, {
    int initialTabIndex = 0,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: navigator.context,
    );
    final route = AppModalPageRoute<AppConfig>(
      opaque: true,
      barrierDismissible: false,
      barrierColor: null,
      startScale: 0.985,
      builder: (ctx) => capturedThemes.wrap(
        SettingsDialog(
          viewModel: viewModel,
          initialTabIndex: initialTabIndex,
        ),
      ),
    );
    final config = await navigator.push<AppConfig>(route);
    // pop completes before the outgoing page is removed. Applying locale or
    // zoom changes during that transition can crash the macOS semantics bridge.
    await route.completed;
    if (config != null) await viewModel.updateConfig(config);
  }

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  /// 设置分类单一事实源 (图标)：桌面侧栏与窄屏顶部胶囊栏共用，
  /// 避免两处各抄一份导致新增分类漏改；文案经 [_settingsTabLabel] 接入 l10n。
  static const List<IconData> _settingsTabIcons = [
    Icons.tune_outlined,
    Icons.smart_toy_outlined,
    Icons.psychology_outlined,
    Icons.extension_outlined,
    Icons.layers_outlined,
    Icons.receipt_long_outlined,
    Icons.cloud_sync_outlined,
  ];

  /// 分类文案 l10n 取词 (索引与 [_settingsTabIcons] 严格对齐)
  static String _settingsTabLabel(AppLocalizations l10n, int index) =>
      switch (index) {
        0 => l10n.settingsTabGeneral,
        1 => l10n.settingsTabModels,
        2 => l10n.settingsTabPresets,
        3 => l10n.settingsTabExtensions,
        4 => l10n.settingsTabDefaults,
        5 => l10n.settingsTabBill,
        6 => l10n.settingsTabCloudSync,
        _ => l10n.settings,
      };

  int _activeTabIndex = 0;
  int _draftGeneration = 0;
  int _syncedDraftGeneration = 0;
  int _lastSyncedConfigEpoch = 0;
  Listenable? _attachedCloudSyncNotifier;
  final List<VoidCallback> _deferredDisposers = [];
  final ValueNotifier<bool> _hasUnsavedChangesNotifier = ValueNotifier<bool>(
    false,
  );

  late GeneralSettingsDraft _generalDraft;
  late ModelsSettingsDraft _modelsDraft;
  late PresetsSettingsDraft _presetsDraft;
  late DefaultsSettingsDraft _defaultsDraft;
  late CloudSyncSettingsDraft _cloudSyncDraft;

  /// 页面缓存、隐藏页焦点/Ticker 隔离统一由 AppPageStack 管理。
  late List<Widget Function()> _tabBuilders;

  AppConfig? _cachedBaseConfig;
  List<LlmProviderConfig> _cachedBaseProviders = const [];
  List<AgentPreset> _cachedBasePresets = const [];
  String _cachedBaseActiveProviderId = '';
  String _cachedBaseActivePresetId = '';

  bool _generalDirty = false;
  bool _modelsDirty = false;
  bool _presetsDirty = false;
  bool _defaultsDirty = false;
  bool _cloudSyncDirty = false;

  @override
  void initState() {
    super.initState();
    _activeTabIndex = widget.initialTabIndex.clamp(
      0,
      _settingsTabIcons.length - 1,
    );
    try {
      _lastSyncedConfigEpoch = widget.viewModel.cloudSync.remoteConfigApplyEpoch;
      final notifier = widget.viewModel.cloudSyncNotifier;
      notifier.addListener(_onCloudSyncStateChanged);
      _attachedCloudSyncNotifier = notifier;
    } on NoSuchMethodError {
      // 极简测试替身未实现 cloudSync 时安全跳过监听
    }
    _initDrafts();
  }

  /// 云同步拉取远端配置落盘后，立即刷新其余设置页草稿，
  /// 防止切回“模型/预设/常规”页仍看到同步前的旧缓存，或在点击“保存设置”时用旧草稿覆盖同步产物。
  void _onCloudSyncStateChanged() {
    if (!mounted) return;
    final epoch = widget.viewModel.cloudSync.remoteConfigApplyEpoch;
    if (epoch == _lastSyncedConfigEpoch) return;
    _lastSyncedConfigEpoch = epoch;
    _reloadSyncedDrafts();
  }

  void _reloadSyncedDrafts() {
    if (!mounted) return;
    final cfg = widget.viewModel.config;
    _ensureBaseCache(cfg);
    // 隐藏在 IndexedStack 中的旧页签仍可能持有旧 TextEditingController 引用，延后至弹窗关闭时统一释放
    final oldGeneral = _generalDraft;
    final oldModels = _modelsDraft;
    final oldPresets = _presetsDraft;
    _deferredDisposers.add(() {
      oldGeneral.dispose();
      oldModels.dispose();
      oldPresets.dispose();
    });
    _generalDirty = false;
    _modelsDirty = false;
    _presetsDirty = false;
    _defaultsDirty = false;
    _generalDraft = GeneralSettingsDraft(
      cfg,
      onChanged: _onGeneralDraftChanged,
    );
    _modelsDraft = ModelsSettingsDraft(cfg, onChanged: _onModelsDraftChanged);
    _presetsDraft = PresetsSettingsDraft(
      cfg,
      onChanged: _onPresetsDraftChanged,
    );
    _defaultsDraft = DefaultsSettingsDraft(
      cfg,
      onChanged: _onDefaultsDraftChanged,
    );
    _cloudSyncDirty = _cloudSyncDraft.isDirtyAgainst(cfg);
    _syncUnsavedNotifier();
    _syncedDraftGeneration++;
    setState(() {});
  }

  void _initDrafts() {
    final cfg = widget.viewModel.config;
    _ensureBaseCache(cfg);
    _generalDirty = false;
    _modelsDirty = false;
    _presetsDirty = false;
    _defaultsDirty = false;
    _cloudSyncDirty = false;
    _generalDraft = GeneralSettingsDraft(
      cfg,
      onChanged: _onGeneralDraftChanged,
    );
    _modelsDraft = ModelsSettingsDraft(cfg, onChanged: _onModelsDraftChanged);
    _presetsDraft = PresetsSettingsDraft(
      cfg,
      onChanged: _onPresetsDraftChanged,
    );
    _defaultsDraft = DefaultsSettingsDraft(
      cfg,
      onChanged: _onDefaultsDraftChanged,
    );
    _cloudSyncDraft = CloudSyncSettingsDraft(
      cfg,
      onChanged: _onCloudSyncDraftChanged,
    );
    _hasUnsavedChangesNotifier.value = false;

    // 每页自行包裹滚动容器，弹窗壳不再统一包 SingleChildScrollView
    _tabBuilders = [
      () => GeneralSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        draft: _generalDraft,
        loadLibraryVectorStats: (cfg) =>
            widget.viewModel.library.getVectorIndexStats(overrideConfig: cfg),
        syncLibraryVectors: (cfg, onProgress) =>
            widget.viewModel.library.syncVectorIndexNow(
              overrideConfig: cfg,
              onProgress: onProgress,
            ),
      ),
      () => ModelsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        draft: _modelsDraft,
      ),
      () => PresetsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        draft: _presetsDraft,
        onOpenExtensionsTab: () => setState(() => _activeTabIndex = 3),
      ),
      () => ExtensionsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        presetsDraft: _presetsDraft,
      ),
      () => DefaultsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        draft: _defaultsDraft,
        getProviders: () => _modelsDraft.providers,
        getActiveProviderId: () => _modelsDraft.selectedProviderId,
        getPresets: () => _presetsDraft.presets,
      ),
      () => BillSettingsTab(viewModel: widget.viewModel),
      () => CloudSyncSettingsTab(
        viewModel: widget.viewModel,
        draft: _cloudSyncDraft,
      ),
    ];
  }

  void _disposeDrafts() {
    _generalDraft.dispose();
    _modelsDraft.dispose();
    _presetsDraft.dispose();
    _cloudSyncDraft.dispose();
    for (final fn in _deferredDisposers) {
      fn();
    }
    _deferredDisposers.clear();
  }

  void _syncUnsavedNotifier() {
    final next =
        _generalDirty ||
        _modelsDirty ||
        _presetsDirty ||
        _defaultsDirty ||
        _cloudSyncDirty;
    if (_hasUnsavedChangesNotifier.value != next) {
      _hasUnsavedChangesNotifier.value = next;
    }
  }

  void _onGeneralDraftChanged() {
    if (!mounted) return;
    _generalDirty = _isGeneralDirty(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _onModelsDraftChanged() {
    if (!mounted) return;
    _modelsDirty = _isModelsDirty(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _onPresetsDraftChanged() {
    if (!mounted) return;
    _presetsDirty = _isPresetsDirty(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _onDefaultsDraftChanged() {
    if (!mounted) return;
    _defaultsDirty = _isDefaultsDirty(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _onCloudSyncDraftChanged() {
    if (!mounted) return;
    _cloudSyncDirty = _cloudSyncDraft.isDirtyAgainst(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _handleDiscardChanges() {
    FocusManager.instance.primaryFocus?.unfocus();
    _disposeDrafts();
    _draftGeneration++;
    _initDrafts();
    setState(() {});
  }

  void _ensureBaseCache(AppConfig base) {
    if (identical(_cachedBaseConfig, base)) return;
    _cachedBaseConfig = base;
    _cachedBaseProviders = base.llmProviders.isNotEmpty
        ? base.llmProviders
        : LlmProviderConfig.defaultProviders;
    _cachedBaseActiveProviderId =
        _cachedBaseProviders.any((p) => p.id == base.activeLlmProviderId)
        ? base.activeLlmProviderId
        : _cachedBaseProviders.first.id;
    _cachedBasePresets = base.presets.isNotEmpty
        ? base.presets
        : BuiltinPresets.all;
    _cachedBaseActivePresetId =
        _cachedBasePresets.any((p) => p.id == base.activePresetId)
        ? base.activePresetId
        : _cachedBasePresets.first.id;
  }

  bool _isGeneralDirty(AppConfig base) {
    return _generalDraft.naiKeyController.text.trim() !=
            base.novelAiKey.trim() ||
        _generalDraft.anySearchKeyController.text.trim() !=
            base.anySearchApiKey.trim() ||
        _generalDraft.saveDirController.text.trim() !=
            base.saveDirectory.trim() ||
        _generalDraft.saveTemplateController.text.trim() !=
            base.imageSaveTemplate.trim() ||
        _generalDraft.opusFreeMode != base.opusFreeMode ||
        _generalDraft.themeMode != base.themeMode ||
        _generalDraft.accentMode != base.accentMode ||
        _generalDraft.accentVariant != base.accentVariant ||
        (_generalDraft.accentSeedColor ?? base.accentSeedColor) !=
            base.accentSeedColor ||
        _generalDraft.backgroundMode != base.backgroundMode ||
        _generalDraft.customLightBackgroundColor !=
            base.customLightBackgroundColor ||
        _generalDraft.customDarkBackgroundColor !=
            base.customDarkBackgroundColor ||
        _generalDraft.localePreference != base.localePreference ||
        _generalDraft.uiZoom != base.uiZoom ||
        _generalDraft.maxFrameRate != base.maxFrameRate ||
        _generalDraft.enableStreamPreview != base.enableStreamPreview ||
        _generalDraft.enableTagAutocomplete != base.enableTagAutocomplete ||
        _generalDraft.showTagTranslations != base.showTagTranslations ||
        _generalDraft.showTagCategoryColors != base.showTagCategoryColors ||
        _generalDraft.enableTagDictionaryAutoUpdate !=
            base.enableTagDictionaryAutoUpdate ||
        _generalDraft.enableImagePersistence != base.enableImagePersistence ||
        _generalDraft.maxPersistentImages != base.maxPersistentImages ||
        _generalDraft.autoSaveImages != base.autoSaveImages ||
        _generalDraft.androidGalleryExport != base.androidGalleryExport ||
        _generalDraft.androidExportTreeUri != base.androidExportTreeUri ||
        _generalDraft.rtxUpscaleScale != base.rtxUpscaleScale ||
        _generalDraft.comfyUiEnabled != base.comfyUiEnabled ||
        _generalDraft.comfyBaseUrlController.text.trim() !=
            base.comfyUiBaseUrl.trim() ||
        _generalDraft.comfyPromptNodeController.text.trim() !=
            base.comfyUiPromptNodeId.trim() ||
        _generalDraft.comfyResolutionNodeController.text.trim() !=
            base.comfyUiResolutionNodeId.trim() ||
        _generalDraft.comfyParamsNodeController.text.trim() !=
            base.comfyUiParamsNodeId.trim() ||
        _generalDraft.semanticSearch.toConfig() != base.semanticSearch;
  }

  bool _isDefaultsDirty(AppConfig base) {
    return _defaultsDraft.model != base.defaultModel ||
        _defaultsDraft.sampler != base.defaultSampler ||
        _defaultsDraft.noiseSchedule != base.defaultNoiseSchedule ||
        _defaultsDraft.steps != base.defaultSteps ||
        _defaultsDraft.scale != base.defaultScale ||
        _defaultsDraft.agentMaxTurns.clamp(1, 100) !=
            base.agentMaxTurns.clamp(1, 100) ||
        _defaultsDraft.compactionEnabled != base.agentCompactionEnabled ||
        _defaultsDraft.backgroundCompaction != base.agentBackgroundCompaction ||
        _defaultsDraft.persistentImages != base.agentPersistentImages ||
        _defaultsDraft.retainedHistoryImages.clamp(0, 10) !=
            base.agentRetainedHistoryImages.clamp(0, 10) ||
        _defaultsDraft.compactionProviderId != base.compactionProviderId ||
        _defaultsDraft.compactionModelId != base.compactionModelId ||
        _defaultsDraft.inboxOrganizerProviderId !=
            base.inboxOrganizerProviderId ||
        _defaultsDraft.inboxOrganizerModelId != base.inboxOrganizerModelId ||
        _defaultsDraft.inboxOrganizerThinkingEffort !=
            base.inboxOrganizerThinkingEffort ||
        _defaultsDraft.inboxAutoRerunPreview != base.inboxAutoRerunPreview ||
        !listEquals(
          _defaultsDraft.inboxOrganizerExcludedCategories,
          base.inboxOrganizerExcludedCategories,
        ) ||
        _defaultsDraft.inboxOrganizerPresetId != base.inboxOrganizerPresetId ||
        _defaultsDraft.inboxOrganizerCustomInstructions !=
            base.inboxOrganizerCustomInstructions;
  }

  bool _isModelsDirty(AppConfig base) {
    _ensureBaseCache(base);
    if (_modelsDraft.selectedProviderId != _cachedBaseActiveProviderId ||
        _modelsDraft.imageEditProviderId != base.imageEditProviderId ||
        _modelsDraft.imageEditModelId != base.imageEditModelId) {
      return true;
    }
    return !_providersEqual(
      _modelsDraft.snapshotProviders(),
      _cachedBaseProviders,
    );
  }

  bool _isPresetsDirty(AppConfig base) {
    _ensureBaseCache(base);
    if (_presetsDraft.activePresetId != _cachedBaseActivePresetId) {
      return true;
    }
    return !_presetsEqual(_presetsDraft.snapshotPresets(), _cachedBasePresets);
  }

  static bool _modelsEqual(List<LlmModelConfig> a, List<LlmModelConfig> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final ma = a[i];
      final mb = b[i];
      if (identical(ma, mb)) continue;
      if (ma.id != mb.id ||
          ma.name != mb.name ||
          ma.reasoning != mb.reasoning ||
          ma.preferredThinkingEffort != mb.preferredThinkingEffort ||
          ma.supportsThinkingOff != mb.supportsThinkingOff ||
          ma.contextWindow != mb.contextWindow ||
          ma.maxTokens != mb.maxTokens ||
          ma.temperature != mb.temperature ||
          ma.imageOutput != mb.imageOutput ||
          ma.cacheConfig != mb.cacheConfig ||
          !listEquals(ma.input, mb.input) ||
          !listEquals(
            ma.supportedThinkingLevels,
            mb.supportedThinkingLevels,
          )) {
        return false;
      }
    }
    return true;
  }

  static bool _providersEqual(
    List<LlmProviderConfig> a,
    List<LlmProviderConfig> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (identical(pa, pb)) continue;
      if (pa.id != pb.id ||
          pa.name != pb.name ||
          pa.baseUrl != pb.baseUrl ||
          pa.protocol != pb.protocol ||
          pa.apiKey != pb.apiKey ||
          pa.activeModelId != pb.activeModelId ||
          pa.thinkingParamFormat != pb.thinkingParamFormat ||
          pa.promptToolUse != pb.promptToolUse ||
          pa.streaming != pb.streaming ||
          pa.defaultCacheConfig != pb.defaultCacheConfig ||
          !_modelsEqual(pa.models, pb.models)) {
        return false;
      }
    }
    return true;
  }

  static bool _presetsEqual(List<AgentPreset> a, List<AgentPreset> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (identical(pa, pb)) continue;
      if (pa.id != pb.id ||
          pa.name != pb.name ||
          pa.description != pb.description ||
          pa.systemPrompt != pb.systemPrompt ||
          pa.allowMcpTools != pb.allowMcpTools ||
          pa.isBuiltin != pb.isBuiltin ||
          !listEquals(pa.enabledSkillIds, pb.enabledSkillIds) ||
          !listEquals(pa.pinnedSkillIds, pb.pinnedSkillIds) ||
          !listEquals(pa.enabledToolNames, pb.enabledToolNames) ||
          !listEquals(pa.allowedModifiableParams, pb.allowedModifiableParams)) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _attachedCloudSyncNotifier?.removeListener(_onCloudSyncStateChanged);
    _hasUnsavedChangesNotifier.dispose();
    _disposeDrafts();
    super.dispose();
  }

  void _handleSave() {
    final templateError = ImageSaveTemplateSettings.errorTextOf(
      context,
      _generalDraft.saveTemplateError,
    );
    if (templateError != null) {
      setState(() => _activeTabIndex = 0);
      showAppToast(
        context,
        message: templateError,
        tone: AppToastTone.error,
      );
      return;
    }
    _modelsDraft.syncFromForm();
    _presetsDraft.syncFromForm();

    final newConfig = widget.viewModel.config.copyWith(
      novelAiKey: _generalDraft.naiKeyController.text.trim(),
      anySearchApiKey: _generalDraft.anySearchKeyController.text.trim(),
      saveDirectory: _generalDraft.saveDirController.text.trim(),
      imageSaveTemplate: _generalDraft.saveTemplateController.text.trim(),
      opusFreeMode: _generalDraft.opusFreeMode,
      themeMode: _generalDraft.themeMode,
      accentMode: _generalDraft.accentMode,
      accentVariant: _generalDraft.accentVariant,
      accentSeedColor:
          _generalDraft.accentSeedColor ??
          widget.viewModel.config.accentSeedColor,
      backgroundMode: _generalDraft.backgroundMode,
      customLightBackgroundColor: _generalDraft.customLightBackgroundColor,
      clearCustomLightBackgroundColor:
          _generalDraft.customLightBackgroundColor == null,
      customDarkBackgroundColor: _generalDraft.customDarkBackgroundColor,
      clearCustomDarkBackgroundColor:
          _generalDraft.customDarkBackgroundColor == null,
      localePreference: _generalDraft.localePreference,
      uiZoom: _generalDraft.uiZoom,
      maxFrameRate: _generalDraft.maxFrameRate,
      enableStreamPreview: _generalDraft.enableStreamPreview,
      enableTagAutocomplete: _generalDraft.enableTagAutocomplete,
      showTagTranslations: _generalDraft.showTagTranslations,
      showTagCategoryColors: _generalDraft.showTagCategoryColors,
      enableTagDictionaryAutoUpdate:
          _generalDraft.enableTagDictionaryAutoUpdate,
      enableImagePersistence: _generalDraft.enableImagePersistence,
      maxPersistentImages: _generalDraft.maxPersistentImages,
      autoSaveImages: _generalDraft.autoSaveImages,
      androidGalleryExport: _generalDraft.androidGalleryExport,
      androidExportTreeUri: _generalDraft.androidExportTreeUri,
      rtxUpscaleScale: _generalDraft.rtxUpscaleScale,
      comfyUiEnabled: _generalDraft.comfyUiEnabled,
      comfyUiBaseUrl: _generalDraft.comfyBaseUrlController.text.trim(),
      comfyUiPromptNodeId: _generalDraft.comfyPromptNodeController.text.trim(),
      comfyUiResolutionNodeId: _generalDraft.comfyResolutionNodeController.text
          .trim(),
      comfyUiParamsNodeId: _generalDraft.comfyParamsNodeController.text.trim(),
      promptSyncEndpoint: _cloudSyncDraft.endpointController.text.trim(),
      promptSyncToken: _cloudSyncDraft.tokenController.text.trim(),
      promptSyncNamespace:
          _cloudSyncDraft.namespaceController.text.trim().isEmpty
          ? 'default'
          : _cloudSyncDraft.namespaceController.text.trim(),
      promptSyncAutoEnabled: _cloudSyncDraft.autoEnabled,
      promptSyncAutoIntervalMinutes: _cloudSyncDraft.autoIntervalMinutes,
      cloudSyncEnabledScopes: CloudSyncScope.toIdList(
        _cloudSyncDraft.enabledScopes,
      ),
      cloudSyncSecretsE2ee: _cloudSyncDraft.secretsE2ee,
      cloudSyncE2eePassphrase: _cloudSyncDraft.e2eePassphraseController.text
          .trim(),
      cloudSyncIncludeSessionImages: _cloudSyncDraft.includeSessionImages,
      cloudSyncDailyRequestBudget: _cloudSyncDraft.dailyRequestBudget,
      semanticSearch: _generalDraft.semanticSearch.toConfig(),
      llmProviders: _modelsDraft.providers,
      activeLlmProviderId: _modelsDraft.selectedProviderId,
      imageEditProviderId: _modelsDraft.imageEditProviderId,
      imageEditModelId: _modelsDraft.imageEditModelId,
      presets: _presetsDraft.presets,
      activePresetId: _presetsDraft.activePresetId,
      defaultModel: _defaultsDraft.model,
      defaultSampler: _defaultsDraft.sampler,
      defaultNoiseSchedule: _defaultsDraft.noiseSchedule,
      defaultSteps: _defaultsDraft.steps,
      defaultScale: _defaultsDraft.scale,
      agentMaxTurns: _defaultsDraft.agentMaxTurns.clamp(1, 100),
      agentCompactionEnabled: _defaultsDraft.compactionEnabled,
      agentBackgroundCompaction: _defaultsDraft.backgroundCompaction,
      agentPersistentImages: _defaultsDraft.persistentImages,
      agentRetainedHistoryImages: _defaultsDraft.retainedHistoryImages.clamp(
        0,
        10,
      ),
      compactionProviderId: _defaultsDraft.compactionProviderId,
      compactionModelId: _defaultsDraft.compactionModelId,
      inboxOrganizerProviderId: _defaultsDraft.inboxOrganizerProviderId,
      inboxOrganizerModelId: _defaultsDraft.inboxOrganizerModelId,
      inboxOrganizerThinkingEffort: _defaultsDraft.inboxOrganizerThinkingEffort,
      inboxAutoRerunPreview: _defaultsDraft.inboxAutoRerunPreview,
      inboxOrganizerExcludedCategories:
          _defaultsDraft.inboxOrganizerExcludedCategories,
      inboxOrganizerPresetId: _defaultsDraft.inboxOrganizerPresetId,
      inboxOrganizerCustomInstructions:
          _defaultsDraft.inboxOrganizerCustomInstructions,
    );

    Navigator.of(context).pop(newConfig);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final screenSize = MediaQuery.sizeOf(context);
    final isNarrow = screenSize.width < 768;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        // 内部输入框聚焦时首次 ESC 只退焦，不直接退出丢草稿
        final primary = FocusManager.instance.primaryFocus;
        final primaryContext = primary?.context;
        final bool editingText =
            primaryContext?.findAncestorStateOfType<EditableTextState>() !=
            null;
        if (editingText) {
          // 将焦点收回设置页根 Focus，既退出文本输入又保证再次按 ESC 可稳定返回
          node.requestFocus();
          return KeyEventResult.handled;
        }
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      },
      child: Scaffold(
        backgroundColor: colors.canvasBackground,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showCustomTitleBar) const CustomTitleBar(),
            Expanded(
              child: SafeArea(
                top: !showCustomTitleBar,
                bottom: isNarrow,
                child: isNarrow
                    ? Stack(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildContentHeader(context, isNarrow: true),
                              _buildHorizontalTabs(context),
                              Expanded(
                                child: Container(
                                  margin: const EdgeInsets.fromLTRB(
                                    8,
                                    4,
                                    8,
                                    8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.cardBackground,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.xl,
                                    ),
                                    border: Border.all(
                                      color: colors.borderSubtle,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: AppPageStack(
                                    key: ValueKey<int>(_draftGeneration),
                                    index: _activeTabIndex,
                                    itemCount: _tabBuilders.length,
                                    itemBuilder: (context, index) =>
                                        _tabBuilders[index](),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          _buildFloatingSaveBar(context, isNarrow: true),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. 左侧无框画布导航栏 (零竖向硬分隔线)
                          _buildSidebar(context),

                          // 2. 右侧圆润白底主卡片 (与主工作台圆润视觉统一)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                              decoration: BoxDecoration(
                                color: colors.cardBackground,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.xl,
                                ),
                                border: Border.all(color: colors.borderSubtle),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _buildContentHeader(
                                        context,
                                        isNarrow: false,
                                      ),
                                      Expanded(
                                        child: AppPageStack(
                                          key: ValueKey<int>(_draftGeneration),
                                          index: _activeTabIndex,
                                          itemCount: _tabBuilders.length,
                                          itemBuilder: (context, index) =>
                                              _tabBuilders[index](),
                                        ),
                                      ),
                                    ],
                                  ),
                                  _buildFloatingSaveBar(
                                    context,
                                    isNarrow: false,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 窄屏顶部横向滚动分类胶囊栏 (无分隔线，直接融入柔和画布底)
  Widget _buildHorizontalTabs(BuildContext context) {
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: AppSegmentedPillBar<int>(
        scrollable: true,
        variant: AppPillVariant.soft,
        selectedValue: _activeTabIndex,
        onValueChanged: (index) => setState(() => _activeTabIndex = index),
        items: [
          for (var i = 0; i < _settingsTabIcons.length; i++)
            AppSegmentedItem<int>(
              value: i,
              label: _settingsTabLabel(l10n, i),
              icon: _settingsTabIcons[i],
            ),
        ],
      ),
    );
  }

  /// 左侧导航栏 (融入 canvasBackground，无硬分隔线与边框)
  Widget _buildSidebar(BuildContext context) {
    final l10n = context.l10n;
    return SizedBox(
      width: 212,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
            child: _SettingsBackBar(
              title: l10n.settings,
              tooltip: l10n.close,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),

          // 导航选项卡 (与窄屏顶部胶囊栏共用同一份分类清单)
          for (var i = 0; i < _settingsTabIcons.length; i++)
            _buildSidebarItem(
              index: i,
              icon: _settingsTabIcons[i],
              label: _settingsTabLabel(l10n, i),
            ),
        ],
      ),
    );
  }

  Widget _buildSidebarItem({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: AppNavTile(
        title: label,
        icon: icon,
        isSelected: _activeTabIndex == index,
        radius: AppRadius.lg,
        activeBackgroundColor: colors.primaryTint,
        activeBorderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        onTap: () => setState(() => _activeTabIndex = index),
      ),
    );
  }

  /// 右侧顶部开放式标头 (零底部分隔线，移除重复的右上角关闭按钮)
  Widget _buildContentHeader(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final title = _settingsTabLabel(l10n, _activeTabIndex);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isNarrow ? 12 : 32,
        isNarrow ? 10 : 22,
        isNarrow ? 12 : 32,
        isNarrow ? 8 : 10,
      ),
      child: Row(
        children: [
          if (isNarrow)
            Expanded(
              child: _SettingsBackBar(
                title: title,
                tooltip: l10n.close,
                fontSize: 18,
                iconSize: 18,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                onTap: () => Navigator.of(context).pop(),
              ),
            )
          else
            Expanded(
              child: AppTextSwap(
                text: title,
                distance: AppMotionDistances.micro,
                enableBlur: false,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 按需浮现的右下角悬浮保存胶囊：仅存在未保存更改时平滑弹出，无更改时彻底隐藏。
  Widget _buildFloatingSaveBar(BuildContext context, {required bool isNarrow}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.fast,
    );

    return Positioned(
      right: isNarrow ? 20 : 28,
      bottom: isNarrow ? 20 : 22,
      child: ValueListenableBuilder<bool>(
        valueListenable: _hasUnsavedChangesNotifier,
        builder: (context, hasChanges, _) {
          return IgnorePointer(
            ignoring: !hasChanges,
            child: AnimatedSlide(
              duration: duration,
              curve: AppMotionCurves.smoothOut,
              offset: hasChanges ? Offset.zero : const Offset(0, 0.35),
              child: AnimatedOpacity(
                duration: duration,
                curve: AppMotionCurves.smoothOut,
                opacity: hasChanges ? 1.0 : 0.0,
                child: Container(
                  key: const ValueKey('settings_floating_save_bar'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.cardBackground,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: colors.borderDefault),
                    boxShadow: context.shadowElevated,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppActionButton(
                        label: l10n.settingsDiscardChanges,
                        variant: AppActionButtonVariant.ghost,
                        radius: AppRadius.pill,
                        height: SettingsMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onPressed: hasChanges ? _handleDiscardChanges : null,
                      ),
                      const SizedBox(width: 6),
                      AppActionButton(
                        label: l10n.settingsSaveButton,
                        variant: AppActionButtonVariant.primary,
                        radius: AppRadius.pill,
                        height: SettingsMetrics.controlHeight,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        onPressed: hasChanges ? _handleSave : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 整行可点击的设置页返回标题条：热区覆盖箭头与文字整条区域，图标与中文字形视觉居中对齐
class _SettingsBackBar extends StatefulWidget {
  final String title;
  final String tooltip;
  final VoidCallback onTap;
  final double fontSize;
  final double iconSize;
  final EdgeInsetsGeometry padding;

  const _SettingsBackBar({
    required this.title,
    required this.tooltip,
    required this.onTap,
    this.fontSize = 15,
    this.iconSize = 17,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
  });

  @override
  State<_SettingsBackBar> createState() => _SettingsBackBarState();
}

class _SettingsBackBarState extends State<_SettingsBackBar> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Semantics(
      container: true,
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              hoverColor: Colors.transparent,
              splashColor: colors.primaryTint.withValues(alpha: 0.3),
              child: Container(
                padding: widget.padding,
                decoration: BoxDecoration(
                  color: _isHovered
                      ? colors.mutedBackground.withValues(alpha: 0.7)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: AppIconLabel(
                  leading: Icon(
                    Icons.arrow_back_rounded,
                    size: widget.iconSize,
                    color: _isHovered
                        ? colors.textPrimary
                        : colors.textSecondary,
                  ),
                  label: widget.title,
                  gap: 10,
                  style: TextStyle(
                    fontSize: widget.fontSize,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
