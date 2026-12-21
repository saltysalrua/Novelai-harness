import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/cloud_sync_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/defaults_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/extensions_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/general_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/image_save_template_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/models_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/presets_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

part 'settings_dialog_layout.dart';

/// 全局设置整页视图：柔和圆润画布 + 左侧无框导航 + 右侧圆角卡片详情 + 按需悬浮保存坞
///
/// 各标签页持有独立的草稿状态 (Draft)，由本壳统一创建、装配与聚合保存；
/// AppPageStack 首次激活时懒构建标签页，轻量过渡并保留输入与滚动状态；
/// 仅在检测到未保存更改时于右下角浮现「放弃更改 / 保存设置」胶囊条。
class SettingsDialog extends StatefulWidget {
  static const int cloudSyncTabIndex = 6;
  static const double _expandedStudioCardLeftInset = 68.0;
  static const double _collapsedStudioCardLeftInset = 8.0;

  final StudioViewModel viewModel;
  final int initialTabIndex;
  final SettingsController? controller;

  /// 由同构过渡路由注入的路由进度动画；直接挂载组件时默认静止在完成态。
  final Animation<double>? transitionAnimation;

  /// 宽屏进入设置时右侧圆角卡片左缘的起始位置 (对齐主界面工作台卡片左缘)。
  final double startLeftInset;

  const SettingsDialog({
    super.key,
    required this.viewModel,
    this.initialTabIndex = 0,
    this.controller,
    this.transitionAnimation,
    this.startLeftInset = _expandedStudioCardLeftInset,
  });

  static Future<void> show(
    BuildContext context,
    StudioViewModel viewModel, {
    int initialTabIndex = 0,
  }) async {
    Tooltip.dismissAllToolTips();
    bool isStudioLeftCollapsed = false;
    try {
      isStudioLeftCollapsed = viewModel.layout.isLeftSidebarCollapsed;
    } on NoSuchMethodError {
      // 极简测试替身未实现 layout 时保持默认展开位置
    }
    final startLeftInset = isStudioLeftCollapsed
        ? _collapsedStudioCardLeftInset
        : _expandedStudioCardLeftInset;

    final navigator = Navigator.of(context, rootNavigator: true);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: navigator.context,
    );
    final route = _SettingsMorphPageRoute<AppConfig>(
      builder: (ctx, animation) => capturedThemes.wrap(
        SettingsDialog(
          viewModel: viewModel,
          initialTabIndex: initialTabIndex,
          transitionAnimation: animation,
          startLeftInset: startLeftInset,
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

/// 设置页专属同构形变路由：不缩放或淡化顶部标题栏，把动画进度直接交给 [SettingsDialog]
/// 驱动标题栏下方的画布底幕、左侧导航展开与右侧圆角卡片同步形变。
class _SettingsMorphPageRoute<T> extends PageRoute<T> {
  static const Duration _openDuration = AppMotionDurations.dialogMorphOpen;
  static const Duration _closeDuration = AppMotionDurations.dialogMorphClose;

  final Widget Function(BuildContext context, Animation<double> animation)
  builder;

  _SettingsMorphPageRoute({required this.builder});

  bool get _reduceMotion {
    final navContext = navigator?.context;
    return navContext != null && MediaQuery.disableAnimationsOf(navContext);
  }

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      _reduceMotion ? Duration.zero : _openDuration;

  @override
  Duration get reverseTransitionDuration =>
      _reduceMotion ? Duration.zero : _closeDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context, animation);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

class _SettingsDialogState extends State<SettingsDialog> {
  static const double _desktopSidebarWidth = 212.0;

  /// 桌面端大面积空间形变曲线 (对齐 macOS / iPadOS 原生导航形变节奏，
  /// 中段舒展可清晰感知卡片左缘被左侧栏推挤与回弹，而非两帧瞬移)。
  static const Curve _morphCurve = Cubic(0.32, 0.72, 0.0, 1.0);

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

  late final SettingsController _settingsController;
  late final bool _ownsSettingsController;

  int _activeTabIndex = 0;
  int _draftGeneration = 0;
  int _syncedDraftGeneration = 0;
  int _lastSyncedConfigEpoch = 0;
  CurvedAnimation? _routeCurve;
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

  void _bindRouteCurve(Animation<double>? animation) {
    _routeCurve?.dispose();
    _routeCurve = animation == null
        ? null
        : CurvedAnimation(
            parent: animation,
            curve: _morphCurve,
            reverseCurve: _morphCurve.flipped,
          );
  }

  @override
  void initState() {
    super.initState();
    _ownsSettingsController = widget.controller == null;
    _settingsController = widget.controller ?? SettingsController();
    _activeTabIndex = widget.initialTabIndex.clamp(
      0,
      _settingsTabIcons.length - 1,
    );
    _bindRouteCurve(widget.transitionAnimation);
    try {
      _lastSyncedConfigEpoch =
          widget.viewModel.cloudSync.remoteConfigApplyEpoch;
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
        controller: _settingsController,
        loadLibraryVectorStats: (cfg) =>
            widget.viewModel.library.getVectorIndexStats(overrideConfig: cfg),
        syncLibraryVectors: (cfg, onProgress) => widget.viewModel.library
            .syncVectorIndexNow(overrideConfig: cfg, onProgress: onProgress),
      ),
      () => ModelsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        draft: _modelsDraft,
        controller: _settingsController,
      ),
      () => PresetsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        draft: _presetsDraft,
        controller: _settingsController,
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
      () => BillSettingsTab(
        viewModel: widget.viewModel,
        controller: _settingsController,
      ),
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
        _generalDraft.mobileDockConfig != base.mobileDockConfig ||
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
          ma.pricing != mb.pricing ||
          !listEquals(ma.input, mb.input) ||
          !listEquals(ma.supportedThinkingLevels, mb.supportedThinkingLevels)) {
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
  void didUpdateWidget(covariant SettingsDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transitionAnimation != widget.transitionAnimation) {
      _bindRouteCurve(widget.transitionAnimation);
    }
  }

  @override
  void dispose() {
    _routeCurve?.dispose();
    _attachedCloudSyncNotifier?.removeListener(_onCloudSyncStateChanged);
    _hasUnsavedChangesNotifier.dispose();
    _disposeDrafts();
    if (_ownsSettingsController) {
      _settingsController.dispose();
    }
    super.dispose();
  }

  void _handleSave() {
    final templateError = ImageSaveTemplateSettings.errorTextOf(
      context,
      _generalDraft.saveTemplateError,
    );
    if (templateError != null) {
      setState(() => _activeTabIndex = 0);
      showAppToast(context, message: templateError, tone: AppToastTone.error);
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
      mobileDockConfig: _generalDraft.mobileDockConfig,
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
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final routeAnimation = _routeCurve ?? kAlwaysCompleteAnimation;

    final Widget? narrowBody = isNarrow
        ? Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildContentHeader(context, isNarrow: true),
                  _buildHorizontalTabs(context),
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      decoration: BoxDecoration(
                        color: colors.cardBackground,
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: AppPageStack(
                        key: ValueKey<int>(_draftGeneration),
                        index: _activeTabIndex,
                        itemCount: _tabBuilders.length,
                        itemBuilder: (context, index) => _tabBuilders[index](),
                      ),
                    ),
                  ),
                ],
              ),
              _buildFloatingSaveBar(context, isNarrow: true),
            ],
          )
        : null;

    final Widget? wideSidebar = isNarrow
        ? null
        : RepaintBoundary(child: _buildSidebar(context));
    final Widget? wideCardContent = isNarrow
        ? null
        : RepaintBoundary(
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildContentHeader(context, isNarrow: false),
                    Expanded(
                      child: AppPageStack(
                        key: ValueKey<int>(_draftGeneration),
                        index: _activeTabIndex,
                        itemCount: _tabBuilders.length,
                        itemBuilder: (context, index) => _tabBuilders[index](),
                      ),
                    ),
                  ],
                ),
                _buildFloatingSaveBar(context, isNarrow: false),
              ],
            ),
          );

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
        backgroundColor: Colors.transparent,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部共享窗口标题栏纹丝不动，不参与页面形变或缩放
            if (showCustomTitleBar)
              CustomTitleBar(onCloseWindow: widget.viewModel.closeWindow),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // 锁定宽屏右侧卡片最终内宽 (扣除 212px 导航、右侧 8px 边距与左右各 1px 描边)，
                  // 让卡片外壳形变期间内部设置表单零重排零重绘。
                  final finalCardInnerWidth = math.max(
                    0.0,
                    constraints.maxWidth - _desktopSidebarWidth - 8.0 - 2.0,
                  );

                  return AnimatedBuilder(
                    animation: routeAnimation,
                    builder: (context, _) {
                      final t = reduceMotion
                          ? 1.0
                          : routeAnimation.value.clamp(0.0, 1.0);
                      final isClosing =
                          !reduceMotion &&
                          widget.transitionAnimation?.status ==
                              AnimationStatus.reverse;
                      final backdropOpacity = isNarrow
                          ? const Interval(
                              0.0,
                              0.60,
                              curve: AppMotionCurves.out,
                            ).transform(t)
                          : (isClosing
                                ? const Interval(
                                    0.0,
                                    0.42,
                                    curve: AppMotionCurves.inEase,
                                  ).transform(t)
                                : const Interval(
                                    0.0,
                                    0.28,
                                    curve: AppMotionCurves.out,
                                  ).transform(t));

                      final Widget foreground;
                      if (isNarrow) {
                        foreground = Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(18.0 * (1.0 - t), 0),
                            child: narrowBody!,
                          ),
                        );
                      } else {
                        final sidebarSlotWidth = ui.lerpDouble(
                          widget.startLeftInset,
                          _desktopSidebarWidth,
                          t,
                        )!;
                        // 打开时：卡片实体壳极速成型并被左侧栏稳稳推挤形变，内容原地浮现不飘移；
                        // 关闭时：卡片内文字先安静收走，保留 100% 实体白卡片壳向左铺展回主界面再无缝交棒。
                        final sidebarOpacity = isClosing
                            ? const Interval(
                                0.28,
                                0.85,
                                curve: AppMotionCurves.out,
                              ).transform(t)
                            : const Interval(
                                0.14,
                                0.78,
                                curve: AppMotionCurves.out,
                              ).transform(t);
                        final cardOpacity = isClosing
                            ? const Interval(
                                0.0,
                                0.36,
                                curve: AppMotionCurves.inEase,
                              ).transform(t)
                            : const Interval(
                                0.0,
                                0.24,
                                curve: AppMotionCurves.out,
                              ).transform(t);
                        final contentOpacity = isClosing
                            ? const Interval(
                                0.52,
                                0.96,
                                curve: AppMotionCurves.out,
                              ).transform(t)
                            : const Interval(
                                0.26,
                                0.88,
                                curve: AppMotionCurves.out,
                              ).transform(t);
                        final cardRadius = ui.lerpDouble(
                          AppRadius.lg,
                          AppRadius.xl,
                          t,
                        )!;
                        final cardBorderColor = Color.lerp(
                          colors.borderDefault,
                          colors.borderSubtle,
                          t,
                        )!;

                        foreground = Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. 左侧无框画布导航栏：从主界面窄轨宽平滑展开到 212px
                            SizedBox(
                              width: sidebarSlotWidth,
                              child: ClipRect(
                                child: OverflowBox(
                                  minWidth: _desktopSidebarWidth,
                                  maxWidth: _desktopSidebarWidth,
                                  alignment: Alignment.centerRight,
                                  child: Opacity(
                                    opacity: sidebarOpacity,
                                    child: wideSidebar!,
                                  ),
                                ),
                              ),
                            ),

                            // 2. 右侧圆角主卡片：右缘锚定不动、左缘随左侧导航栏物理推挤伸缩；
                            //    内部表单以 topRight 锁定最终坐标，彻底消除文字随左缘左右漂移的错觉。
                            Expanded(
                              child: Opacity(
                                opacity: cardOpacity,
                                child: Container(
                                  margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                                  decoration: BoxDecoration(
                                    color: colors.cardBackground,
                                    borderRadius: BorderRadius.circular(
                                      cardRadius,
                                    ),
                                    border: Border.all(color: cardBorderColor),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: OverflowBox(
                                    minWidth: finalCardInnerWidth,
                                    maxWidth: finalCardInnerWidth,
                                    alignment: Alignment.topRight,
                                    child: Opacity(
                                      opacity: contentOpacity,
                                      child: wideCardContent!,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      }

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned.fill(
                            child: Opacity(
                              opacity: backdropOpacity,
                              child: ColoredBox(color: colors.canvasBackground),
                            ),
                          ),
                          SafeArea(
                            top: !showCustomTitleBar,
                            bottom: isNarrow,
                            child: foreground,
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);
}
