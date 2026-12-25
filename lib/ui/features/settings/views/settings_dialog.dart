import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/appearance_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/assistant_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/bill_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/cloud_sync_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/drawing_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/extensions_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/image_save_template_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/library_search_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/models_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/presets_settings_tab.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

part 'settings_dialog_layout.dart';

/// 全局设置整页视图：柔和圆润画布 + 左侧无框分组导航 + 右侧圆角卡片详情 + 按需悬浮保存坞
///
/// 各领域标签页持有独立的草稿状态 (Draft)，由本壳统一创建、装配与聚合保存；
/// AppPageStack 首次激活时懒构建标签页，轻量过渡并保留输入与滚动状态；
/// 仅在检测到未保存更改时于右下角浮现「放弃更改 / 保存设置」胶囊条。
class SettingsDialog extends StatefulWidget {
  static const int drawingTabIndex = 0;
  static const int librarySearchTabIndex = 1;
  static const int modelsTabIndex = 2;
  static const int assistantTabIndex = 3;
  static const int extensionsTabIndex = 4;
  static const int appearanceTabIndex = 5;
  static const int billTabIndex = 6;
  static const int cloudSyncTabIndex = 7;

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
    this.initialTabIndex = drawingTabIndex,
    this.controller,
    this.transitionAnimation,
    this.startLeftInset = _expandedStudioCardLeftInset,
  });

  static Future<void> show(
    BuildContext context,
    StudioViewModel viewModel, {
    int initialTabIndex = drawingTabIndex,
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
  static const Duration _openDuration = AppMotionDurations.segmentGlide;
  static const Duration _closeDuration = AppMotionDurations.cardResize;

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

class _SettingsNavGroup {
  final String Function(AppLocalizations l10n) labelOf;
  final List<int> tabIndices;

  const _SettingsNavGroup({required this.labelOf, required this.tabIndices});
}

class _SettingsDialogState extends State<SettingsDialog> {
  static const double _desktopSidebarWidth = 212.0;

  /// 桌面端大面积空间形变曲线 (对齐 macOS / iPadOS 原生导航形变节奏，
  /// 中段舒展可清晰感知卡片左缘被左侧栏推挤与回弹，而非两帧瞬移)。
  static const Curve _morphCurve = Cubic(0.32, 0.72, 0.0, 1.0);

  /// 设置分类单一事实源 (图标)：桌面侧栏与窄屏顶部胶囊栏共用，
  /// 避免两处各抄一份导致新增分类漏改；文案经 [_settingsTabLabel] 接入 l10n。
  static const List<IconData> _settingsTabIcons = [
    Icons.brush_outlined,
    Icons.manage_search_rounded,
    Icons.smart_toy_outlined,
    Icons.psychology_outlined,
    Icons.extension_outlined,
    Icons.palette_outlined,
    Icons.receipt_long_outlined,
    Icons.cloud_sync_outlined,
  ];

  /// 桌面侧栏视觉分组 (2 / 3 / 3)，与 [_settingsTabIcons] 顺序严格一致
  static final List<_SettingsNavGroup> _desktopNavGroups = [
    _SettingsNavGroup(
      labelOf: (l10n) => l10n.settingsGroupCreation,
      tabIndices: const [
        SettingsDialog.drawingTabIndex,
        SettingsDialog.librarySearchTabIndex,
      ],
    ),
    _SettingsNavGroup(
      labelOf: (l10n) => l10n.settingsGroupAssistant,
      tabIndices: const [
        SettingsDialog.modelsTabIndex,
        SettingsDialog.assistantTabIndex,
        SettingsDialog.extensionsTabIndex,
      ],
    ),
    _SettingsNavGroup(
      labelOf: (l10n) => l10n.settingsGroupApp,
      tabIndices: const [
        SettingsDialog.appearanceTabIndex,
        SettingsDialog.billTabIndex,
        SettingsDialog.cloudSyncTabIndex,
      ],
    ),
  ];

  /// 分类文案 l10n 取词 (索引与 [_settingsTabIcons] 严格对齐)
  static String _settingsTabLabel(AppLocalizations l10n, int index) =>
      switch (index) {
        SettingsDialog.drawingTabIndex => l10n.settingsTabDrawing,
        SettingsDialog.librarySearchTabIndex => l10n.settingsTabLibrarySearch,
        SettingsDialog.modelsTabIndex => l10n.settingsTabModels,
        SettingsDialog.assistantTabIndex => l10n.settingsTabAssistant,
        SettingsDialog.extensionsTabIndex => l10n.settingsTabExtensions,
        SettingsDialog.appearanceTabIndex => l10n.settingsTabAppearance,
        SettingsDialog.billTabIndex => l10n.settingsTabBill,
        SettingsDialog.cloudSyncTabIndex => l10n.settingsTabCloudSync,
        _ => l10n.settings,
      };

  late final SettingsController _settingsController;
  late final bool _ownsSettingsController;

  int _activeTabIndex = SettingsDialog.drawingTabIndex;
  int _draftGeneration = 0;
  int _syncedDraftGeneration = 0;
  int _lastSyncedConfigEpoch = 0;
  CurvedAnimation? _routeCurve;
  Listenable? _attachedCloudSyncNotifier;
  final List<VoidCallback> _deferredDisposers = [];
  final ValueNotifier<bool> _hasUnsavedChangesNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<DrawingSettingsSegment> _drawingSegmentNotifier =
      ValueNotifier<DrawingSettingsSegment>(DrawingSettingsSegment.engine);
  final ValueNotifier<LibrarySearchSettingsSegment> _librarySegmentNotifier =
      ValueNotifier<LibrarySearchSettingsSegment>(
        LibrarySearchSettingsSegment.tagsAndSemantic,
      );
  final ValueNotifier<AssistantSettingsSegment> _assistantSegmentNotifier =
      ValueNotifier<AssistantSettingsSegment>(AssistantSettingsSegment.presets);
  final ValueNotifier<ExtensionsSettingsSegment> _extensionsSegmentNotifier =
      ValueNotifier<ExtensionsSettingsSegment>(
        ExtensionsSettingsSegment.skills,
      );

  late DrawingSettingsDraft _drawingDraft;
  late LibrarySearchSettingsDraft _librarySearchDraft;
  late ModelsSettingsDraft _modelsDraft;
  late PresetsSettingsDraft _presetsDraft;
  late AssistantRuntimeDraft _assistantRuntimeDraft;
  late AppearanceSettingsDraft _appearanceDraft;
  late CloudSyncSettingsDraft _cloudSyncDraft;

  /// 页面缓存、隐藏页焦点/Ticker 隔离统一由 AppPageStack 管理。
  late List<Widget Function()> _tabBuilders;

  AppConfig? _cachedBaseConfig;
  List<LlmProviderConfig> _cachedBaseProviders = const [];
  List<AgentPreset> _cachedBasePresets = const [];
  String _cachedBaseActiveProviderId = '';
  String _cachedBaseActivePresetId = '';

  bool _drawingDirty = false;
  bool _librarySearchDirty = false;
  bool _modelsDirty = false;
  bool _presetsDirty = false;
  bool _assistantRuntimeDirty = false;
  bool _appearanceDirty = false;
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
  /// 防止切回其他设置页仍看到同步前的旧缓存，或在点击“保存设置”时用旧草稿覆盖同步产物。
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
    final oldDrawing = _drawingDraft;
    final oldLibrarySearch = _librarySearchDraft;
    final oldModels = _modelsDraft;
    final oldPresets = _presetsDraft;
    final oldAssistantRuntime = _assistantRuntimeDraft;
    _deferredDisposers.add(() {
      oldDrawing.dispose();
      oldLibrarySearch.dispose();
      oldModels.dispose();
      oldPresets.dispose();
      oldAssistantRuntime.dispose();
    });
    _drawingDirty = false;
    _librarySearchDirty = false;
    _modelsDirty = false;
    _presetsDirty = false;
    _assistantRuntimeDirty = false;
    _appearanceDirty = false;
    _drawingDraft = DrawingSettingsDraft(
      cfg,
      onChanged: _onDrawingDraftChanged,
    );
    _librarySearchDraft = LibrarySearchSettingsDraft(
      cfg,
      onChanged: _onLibrarySearchDraftChanged,
    );
    _modelsDraft = ModelsSettingsDraft(cfg, onChanged: _onModelsDraftChanged);
    _presetsDraft = PresetsSettingsDraft(
      cfg,
      onChanged: _onPresetsDraftChanged,
    );
    _assistantRuntimeDraft = AssistantRuntimeDraft(
      cfg,
      onChanged: _onAssistantRuntimeDraftChanged,
    );
    _appearanceDraft = AppearanceSettingsDraft(
      cfg,
      onChanged: _onAppearanceDraftChanged,
    );
    _cloudSyncDirty = _cloudSyncDraft.isDirtyAgainst(cfg);
    _syncUnsavedNotifier();
    _syncedDraftGeneration++;
    setState(() {});
  }

  void _initDrafts() {
    final cfg = widget.viewModel.config;
    _ensureBaseCache(cfg);
    _drawingDirty = false;
    _librarySearchDirty = false;
    _modelsDirty = false;
    _presetsDirty = false;
    _assistantRuntimeDirty = false;
    _appearanceDirty = false;
    _cloudSyncDirty = false;
    _drawingDraft = DrawingSettingsDraft(
      cfg,
      onChanged: _onDrawingDraftChanged,
    );
    _librarySearchDraft = LibrarySearchSettingsDraft(
      cfg,
      onChanged: _onLibrarySearchDraftChanged,
    );
    _modelsDraft = ModelsSettingsDraft(cfg, onChanged: _onModelsDraftChanged);
    _presetsDraft = PresetsSettingsDraft(
      cfg,
      onChanged: _onPresetsDraftChanged,
    );
    _assistantRuntimeDraft = AssistantRuntimeDraft(
      cfg,
      onChanged: _onAssistantRuntimeDraftChanged,
    );
    _appearanceDraft = AppearanceSettingsDraft(
      cfg,
      onChanged: _onAppearanceDraftChanged,
    );
    _cloudSyncDraft = CloudSyncSettingsDraft(
      cfg,
      onChanged: _onCloudSyncDraftChanged,
    );
    _hasUnsavedChangesNotifier.value = false;

    // 每页自行包裹滚动容器，弹窗壳不再统一包 SingleChildScrollView
    _tabBuilders = [
      () => DrawingSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        draft: _drawingDraft,
        controller: _settingsController,
        segmentNotifier: _drawingSegmentNotifier,
        showSegmentBar: false,
      ),
      () => LibrarySearchSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        draft: _librarySearchDraft,
        controller: _settingsController,
        loadLibraryVectorStats: (cfg) =>
            widget.viewModel.library.getVectorIndexStats(overrideConfig: cfg),
        syncLibraryVectors: (cfg, onProgress) => widget.viewModel.library
            .syncVectorIndexNow(overrideConfig: cfg, onProgress: onProgress),
        getProviders: () => _modelsDraft.providers,
        getActiveProviderId: () => _modelsDraft.selectedProviderId,
        getPresetOptions: () => _presetsDraft.presets
            .map((p) => (id: p.id, name: p.name))
            .toList(growable: false),
        segmentNotifier: _librarySegmentNotifier,
        showSegmentBar: false,
      ),
      () => ModelsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        draft: _modelsDraft,
        controller: _settingsController,
      ),
      () => AssistantSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        runtimeDraft: _assistantRuntimeDraft,
        getProviders: () => _modelsDraft.providers,
        segmentNotifier: _assistantSegmentNotifier,
        showSegmentBar: false,
        presetsTabBuilder: (_) => PresetsSettingsTab(
          key: ValueKey<int>(_syncedDraftGeneration),
          viewModel: widget.viewModel,
          draft: _presetsDraft,
          controller: _settingsController,
          topPadding: 16,
          onOpenExtensionsTab: () => setState(
            () => _activeTabIndex = SettingsDialog.extensionsTabIndex,
          ),
        ),
      ),
      () => ExtensionsSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        viewModel: widget.viewModel,
        presetsDraft: _presetsDraft,
        segmentNotifier: _extensionsSegmentNotifier,
        showSegmentBar: false,
      ),
      () => AppearanceSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        draft: _appearanceDraft,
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
    _drawingDraft.dispose();
    _librarySearchDraft.dispose();
    _modelsDraft.dispose();
    _presetsDraft.dispose();
    _assistantRuntimeDraft.dispose();
    _cloudSyncDraft.dispose();
    for (final fn in _deferredDisposers) {
      fn();
    }
    _deferredDisposers.clear();
  }

  void _syncUnsavedNotifier() {
    final next =
        _drawingDirty ||
        _librarySearchDirty ||
        _modelsDirty ||
        _presetsDirty ||
        _assistantRuntimeDirty ||
        _appearanceDirty ||
        _cloudSyncDirty;
    if (_hasUnsavedChangesNotifier.value != next) {
      _hasUnsavedChangesNotifier.value = next;
    }
  }

  void _onDrawingDraftChanged() {
    if (!mounted) return;
    _drawingDirty = _isDrawingDirty(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _onLibrarySearchDraftChanged() {
    if (!mounted) return;
    _librarySearchDirty = _isLibrarySearchDirty(widget.viewModel.config);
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

  void _onAssistantRuntimeDraftChanged() {
    if (!mounted) return;
    _assistantRuntimeDirty = _isAssistantRuntimeDirty(widget.viewModel.config);
    _syncUnsavedNotifier();
  }

  void _onAppearanceDraftChanged() {
    if (!mounted) return;
    _appearanceDirty = _isAppearanceDirty(widget.viewModel.config);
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

  bool _isDrawingDirty(AppConfig base) {
    return _drawingDraft.isNovelAiKeysDirty(base) ||
        _drawingDraft.saveDirController.text.trim() !=
            base.saveDirectory.trim() ||
        _drawingDraft.saveTemplateController.text.trim() !=
            base.imageSaveTemplate.trim() ||
        _drawingDraft.opusFreeMode != base.opusFreeMode ||
        _drawingDraft.enableStreamPreview != base.enableStreamPreview ||
        _drawingDraft.model != base.defaultModel ||
        _drawingDraft.sampler != base.defaultSampler ||
        _drawingDraft.noiseSchedule != base.defaultNoiseSchedule ||
        _drawingDraft.steps != base.defaultSteps ||
        _drawingDraft.scale != base.defaultScale ||
        _drawingDraft.enableImagePersistence != base.enableImagePersistence ||
        _drawingDraft.maxPersistentImages != base.maxPersistentImages ||
        _drawingDraft.autoSaveImages != base.autoSaveImages ||
        _drawingDraft.androidGalleryExport != base.androidGalleryExport ||
        _drawingDraft.androidExportTreeUri != base.androidExportTreeUri ||
        _drawingDraft.rtxUpscaleScale != base.rtxUpscaleScale ||
        _drawingDraft.comfyUiEnabled != base.comfyUiEnabled ||
        _drawingDraft.comfyBaseUrlController.text.trim() !=
            base.comfyUiBaseUrl.trim() ||
        _drawingDraft.comfyPromptNodeController.text.trim() !=
            base.comfyUiPromptNodeId.trim() ||
        _drawingDraft.comfyResolutionNodeController.text.trim() !=
            base.comfyUiResolutionNodeId.trim() ||
        _drawingDraft.comfyParamsNodeController.text.trim() !=
            base.comfyUiParamsNodeId.trim();
  }

  bool _isLibrarySearchDirty(AppConfig base) {
    return _librarySearchDraft.enableTagAutocomplete !=
            base.enableTagAutocomplete ||
        _librarySearchDraft.showTagTranslations != base.showTagTranslations ||
        _librarySearchDraft.showTagCategoryColors !=
            base.showTagCategoryColors ||
        _librarySearchDraft.enableTagDictionaryAutoUpdate !=
            base.enableTagDictionaryAutoUpdate ||
        _librarySearchDraft.semanticSearch.toConfig() != base.semanticSearch ||
        _librarySearchDraft.inboxOrganizerProviderId !=
            base.inboxOrganizerProviderId ||
        _librarySearchDraft.inboxOrganizerModelId !=
            base.inboxOrganizerModelId ||
        _librarySearchDraft.inboxOrganizerThinkingEffort !=
            base.inboxOrganizerThinkingEffort ||
        _librarySearchDraft.inboxAutoRerunPreview !=
            base.inboxAutoRerunPreview ||
        !listEquals(
          _librarySearchDraft.inboxOrganizerExcludedCategories,
          base.inboxOrganizerExcludedCategories,
        ) ||
        _librarySearchDraft.inboxOrganizerPresetId !=
            base.inboxOrganizerPresetId ||
        _librarySearchDraft.inboxOrganizerCustomInstructions !=
            base.inboxOrganizerCustomInstructions;
  }

  bool _isAssistantRuntimeDirty(AppConfig base) {
    return _assistantRuntimeDraft.agentMaxTurns.clamp(1, 100) !=
            base.agentMaxTurns.clamp(1, 100) ||
        _assistantRuntimeDraft.compactionEnabled !=
            base.agentCompactionEnabled ||
        _assistantRuntimeDraft.backgroundCompaction !=
            base.agentBackgroundCompaction ||
        _assistantRuntimeDraft.persistentImages != base.agentPersistentImages ||
        _assistantRuntimeDraft.retainedHistoryImages.clamp(0, 10) !=
            base.agentRetainedHistoryImages.clamp(0, 10) ||
        _assistantRuntimeDraft.compactionProviderId !=
            base.compactionProviderId ||
        _assistantRuntimeDraft.compactionModelId != base.compactionModelId ||
        _assistantRuntimeDraft.anySearchKeyController.text.trim() !=
            base.anySearchApiKey.trim();
  }

  bool _isAppearanceDirty(AppConfig base) {
    return _appearanceDraft.themeMode != base.themeMode ||
        _appearanceDraft.accentMode != base.accentMode ||
        _appearanceDraft.accentVariant != base.accentVariant ||
        (_appearanceDraft.accentSeedColor ?? base.accentSeedColor) !=
            base.accentSeedColor ||
        _appearanceDraft.backgroundMode != base.backgroundMode ||
        _appearanceDraft.customLightBackgroundColor !=
            base.customLightBackgroundColor ||
        _appearanceDraft.customDarkBackgroundColor !=
            base.customDarkBackgroundColor ||
        _appearanceDraft.localePreference != base.localePreference ||
        _appearanceDraft.uiZoom != base.uiZoom ||
        _appearanceDraft.mobileDockConfig != base.mobileDockConfig ||
        _appearanceDraft.maxFrameRate != base.maxFrameRate;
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
    _drawingSegmentNotifier.dispose();
    _librarySegmentNotifier.dispose();
    _assistantSegmentNotifier.dispose();
    _extensionsSegmentNotifier.dispose();
    _disposeDrafts();
    if (_ownsSettingsController) {
      _settingsController.dispose();
    }
    super.dispose();
  }

  void _handleSave() {
    final templateError = ImageSaveTemplateSettings.errorTextOf(
      context,
      _drawingDraft.saveTemplateError,
    );
    if (templateError != null) {
      _drawingSegmentNotifier.value = DrawingSettingsSegment.storage;
      setState(() => _activeTabIndex = SettingsDialog.drawingTabIndex);
      showAppToast(context, message: templateError, tone: AppToastTone.error);
      return;
    }
    _modelsDraft.syncFromForm();
    _presetsDraft.syncFromForm();

    final naiKeySnap = _drawingDraft.buildNovelAiKeySnapshot();
    final newConfig = widget.viewModel.config.copyWith(
      novelAiKey: naiKeySnap.activeKey,
      novelAiKeys: naiKeySnap.profiles,
      activeNovelAiKeyId: naiKeySnap.activeId,
      anySearchApiKey: _assistantRuntimeDraft.anySearchKeyController.text
          .trim(),
      saveDirectory: _drawingDraft.saveDirController.text.trim(),
      imageSaveTemplate: _drawingDraft.saveTemplateController.text.trim(),
      opusFreeMode: _drawingDraft.opusFreeMode,
      themeMode: _appearanceDraft.themeMode,
      accentMode: _appearanceDraft.accentMode,
      accentVariant: _appearanceDraft.accentVariant,
      accentSeedColor:
          _appearanceDraft.accentSeedColor ??
          widget.viewModel.config.accentSeedColor,
      backgroundMode: _appearanceDraft.backgroundMode,
      customLightBackgroundColor: _appearanceDraft.customLightBackgroundColor,
      clearCustomLightBackgroundColor:
          _appearanceDraft.customLightBackgroundColor == null,
      customDarkBackgroundColor: _appearanceDraft.customDarkBackgroundColor,
      clearCustomDarkBackgroundColor:
          _appearanceDraft.customDarkBackgroundColor == null,
      localePreference: _appearanceDraft.localePreference,
      uiZoom: _appearanceDraft.uiZoom,
      mobileDockConfig: _appearanceDraft.mobileDockConfig,
      maxFrameRate: _appearanceDraft.maxFrameRate,
      enableStreamPreview: _drawingDraft.enableStreamPreview,
      enableTagAutocomplete: _librarySearchDraft.enableTagAutocomplete,
      showTagTranslations: _librarySearchDraft.showTagTranslations,
      showTagCategoryColors: _librarySearchDraft.showTagCategoryColors,
      enableTagDictionaryAutoUpdate:
          _librarySearchDraft.enableTagDictionaryAutoUpdate,
      enableImagePersistence: _drawingDraft.enableImagePersistence,
      maxPersistentImages: _drawingDraft.maxPersistentImages,
      autoSaveImages: _drawingDraft.autoSaveImages,
      androidGalleryExport: _drawingDraft.androidGalleryExport,
      androidExportTreeUri: _drawingDraft.androidExportTreeUri,
      rtxUpscaleScale: _drawingDraft.rtxUpscaleScale,
      comfyUiEnabled: _drawingDraft.comfyUiEnabled,
      comfyUiBaseUrl: _drawingDraft.comfyBaseUrlController.text.trim(),
      comfyUiPromptNodeId: _drawingDraft.comfyPromptNodeController.text.trim(),
      comfyUiResolutionNodeId: _drawingDraft.comfyResolutionNodeController.text
          .trim(),
      comfyUiParamsNodeId: _drawingDraft.comfyParamsNodeController.text.trim(),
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
      semanticSearch: _librarySearchDraft.semanticSearch.toConfig(),
      llmProviders: _modelsDraft.providers,
      activeLlmProviderId: _modelsDraft.selectedProviderId,
      imageEditProviderId: _modelsDraft.imageEditProviderId,
      imageEditModelId: _modelsDraft.imageEditModelId,
      presets: _presetsDraft.presets,
      activePresetId: _presetsDraft.activePresetId,
      defaultModel: _drawingDraft.model,
      defaultSampler: _drawingDraft.sampler,
      defaultNoiseSchedule: _drawingDraft.noiseSchedule,
      defaultSteps: _drawingDraft.steps,
      defaultScale: _drawingDraft.scale,
      agentMaxTurns: _assistantRuntimeDraft.agentMaxTurns.clamp(1, 100),
      agentCompactionEnabled: _assistantRuntimeDraft.compactionEnabled,
      agentBackgroundCompaction: _assistantRuntimeDraft.backgroundCompaction,
      agentPersistentImages: _assistantRuntimeDraft.persistentImages,
      agentRetainedHistoryImages: _assistantRuntimeDraft.retainedHistoryImages
          .clamp(0, 10),
      compactionProviderId: _assistantRuntimeDraft.compactionProviderId,
      compactionModelId: _assistantRuntimeDraft.compactionModelId,
      inboxOrganizerProviderId: _librarySearchDraft.inboxOrganizerProviderId,
      inboxOrganizerModelId: _librarySearchDraft.inboxOrganizerModelId,
      inboxOrganizerThinkingEffort:
          _librarySearchDraft.inboxOrganizerThinkingEffort,
      inboxAutoRerunPreview: _librarySearchDraft.inboxAutoRerunPreview,
      inboxOrganizerExcludedCategories:
          _librarySearchDraft.inboxOrganizerExcludedCategories,
      inboxOrganizerPresetId: _librarySearchDraft.inboxOrganizerPresetId,
      inboxOrganizerCustomInstructions:
          _librarySearchDraft.inboxOrganizerCustomInstructions,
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

    const topScrollFadeScrim = Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: AppEdgeScrim(
        side: AppEdgeScrimSide.top,
        height: 20,
        stops: [0.0, 0.25, 0.55, 0.82, 1.0],
        alphas: [1.0, 0.72, 0.35, 0.10, 0.0],
      ),
    );
    final narrowSegmentBar = isNarrow ? _buildHeaderSegmentBar(context) : null;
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (narrowSegmentBar != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: narrowSegmentBar,
                              ),
                            ),
                          Expanded(
                            child: Stack(
                              children: [
                                AppPageStack(
                                  key: ValueKey<int>(_draftGeneration),
                                  index: _activeTabIndex,
                                  itemCount: _tabBuilders.length,
                                  itemBuilder: (context, index) =>
                                      _tabBuilders[index](),
                                ),
                                topScrollFadeScrim,
                              ],
                            ),
                          ),
                        ],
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
                      child: Stack(
                        children: [
                          AppPageStack(
                            key: ValueKey<int>(_draftGeneration),
                            index: _activeTabIndex,
                            itemCount: _tabBuilders.length,
                            itemBuilder: (context, index) =>
                                _tabBuilders[index](),
                          ),
                          topScrollFadeScrim,
                        ],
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
