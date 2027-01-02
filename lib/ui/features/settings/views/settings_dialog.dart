import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_confirm_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog_morph_body.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_morph_page_route.dart';
import 'package:novelai_harness/ui/features/settings/widgets/about_settings_tab.dart';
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
import 'package:novelai_harness/ui/features/settings/widgets/workspace_settings_tab.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_launcher.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';

part 'settings_dialog_dirty_checks.dart';
part 'settings_dialog_layout.dart';

/// 全局设置整页视图：柔和圆润画布 + 左侧无框分组导航 + 右侧圆角卡片详情 + 按需悬浮保存坞
///
/// 各领域标签页持有独立的草稿状态 (Draft)，由本壳统一创建、装配与聚合保存；
/// AppPageStack 首次激活时懒构建标签页，轻量过渡并保留输入与滚动状态；
/// 仅在检测到未保存更改时于右下角浮现「放弃更改 / 保存设置」胶囊条。
class SettingsDialog extends StatefulWidget {
  static const int drawingTabIndex = SettingsTabIndex.drawing;
  static const int librarySearchTabIndex = SettingsTabIndex.librarySearch;
  static const int modelsTabIndex = SettingsTabIndex.models;
  static const int assistantTabIndex = SettingsTabIndex.assistant;
  static const int workspaceTabIndex = SettingsTabIndex.workspace;
  static const int extensionsTabIndex = SettingsTabIndex.extensions;
  static const int appearanceTabIndex = SettingsTabIndex.appearance;
  static const int billTabIndex = SettingsTabIndex.bill;
  static const int cloudSyncTabIndex = SettingsTabIndex.cloudSync;
  static const int aboutTabIndex = SettingsTabIndex.about;

  static const double _expandedStudioCardLeftInset = 68.0;
  static const double _collapsedStudioCardLeftInset = 8.0;

  final SettingsStudioHost viewModel;
  final int initialTabIndex;
  final SettingsController? controller;

  /// 由同构过渡路由注入的路由进度动画；直接挂载组件时默认静止在完成态。
  final Animation<double>? transitionAnimation;

  /// 宽屏进入设置时右侧圆角卡片左缘的起始位置 (对齐主界面工作台卡片左缘)。
  final double startLeftInset;

  /// 只读导览预览模式：禁用返退键拦截与自动抢焦，供工作台导览安全内嵌展示真实设置页。
  final bool previewMode;

  const SettingsDialog({
    super.key,
    required this.viewModel,
    this.initialTabIndex = drawingTabIndex,
    this.controller,
    this.transitionAnimation,
    this.startLeftInset = _expandedStudioCardLeftInset,
    this.previewMode = false,
  });

  static Future<void> show(
    BuildContext context,
    SettingsStudioHost viewModel, {
    int initialTabIndex = drawingTabIndex,
  }) async {
    AppTooltipCoordinator.dismissAll();
    bool isStudioLeftCollapsed = false;
    try {
      isStudioLeftCollapsed = viewModel.isLeftSidebarCollapsed;
    } on NoSuchMethodError catch (error, stackTrace) {
      // 极简测试替身未实现 layout 时保持默认展开位置
      DiagnosticLogger.logError(
        scope: 'SettingsDialog',
        operation: 'readLeftSidebarCollapsed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    final startLeftInset = isStudioLeftCollapsed
        ? _collapsedStudioCardLeftInset
        : _expandedStudioCardLeftInset;

    final navigator = Navigator.of(context, rootNavigator: true);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: navigator.context,
    );
    final route = SettingsMorphPageRoute<AppConfig>(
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

class _SettingsNavGroup {
  final String Function(AppLocalizations l10n) labelOf;
  final List<int> tabIndices;

  const _SettingsNavGroup({required this.labelOf, required this.tabIndices});
}

class _SettingsDialogState extends State<SettingsDialog> {
  static const double _desktopSidebarWidth = 212.0;

  /// 设置分类单一事实源 (图标)：桌面侧栏与窄屏顶部胶囊栏共用，
  /// 避免两处各抄一份导致新增分类漏改；文案经 [_settingsTabLabel] 接入 l10n。
  static const List<IconData> _settingsTabIcons = [
    Icons.brush_outlined,
    Icons.manage_search_rounded,
    Icons.smart_toy_outlined,
    Icons.psychology_outlined,
    Icons.terminal_rounded,
    Icons.extension_outlined,
    Icons.palette_outlined,
    Icons.receipt_long_outlined,
    Icons.cloud_sync_outlined,
    Icons.info_outline_rounded,
  ];

  /// 桌面侧栏视觉分组 (2 / 4 / 4)，与 [_settingsTabIcons] 顺序严格一致
  static final List<_SettingsNavGroup> _desktopNavGroups = [
    _SettingsNavGroup(
      labelOf: (l10n) => l10n.settingsGroupCreation,
      tabIndices: const [
        SettingsDialog.drawingTabIndex,
        SettingsDialog.librarySearchTabIndex,
      ],
    ),
    _SettingsNavGroup(
      labelOf: (l10n) => l10n.settingsTabAssistant,
      tabIndices: const [
        SettingsDialog.modelsTabIndex,
        SettingsDialog.assistantTabIndex,
        SettingsDialog.workspaceTabIndex,
        SettingsDialog.extensionsTabIndex,
      ],
    ),
    _SettingsNavGroup(
      labelOf: (l10n) => l10n.settingsGroupApp,
      tabIndices: const [
        SettingsDialog.appearanceTabIndex,
        SettingsDialog.billTabIndex,
        SettingsDialog.cloudSyncTabIndex,
        SettingsDialog.aboutTabIndex,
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
        SettingsDialog.workspaceTabIndex => l10n.settingsSectionWorkspace,
        SettingsDialog.extensionsTabIndex => l10n.settingsTabExtensions,
        SettingsDialog.appearanceTabIndex => l10n.settingsTabAppearance,
        SettingsDialog.billTabIndex => l10n.settingsTabBill,
        SettingsDialog.cloudSyncTabIndex => l10n.librarySyncButton,
        SettingsDialog.aboutTabIndex => l10n.settingsTabAbout,
        _ => l10n.settings,
      };

  late final SettingsController _settingsController;
  late final bool _ownsSettingsController;

  int _activeTabIndex = SettingsDialog.drawingTabIndex;
  bool _narrowShowingDetail = false;
  int _draftGeneration = 0;
  int _syncedDraftGeneration = 0;
  int _lastSyncedConfigEpoch = 0;
  bool _isConfirmingDiscard = false;
  bool _isPopping = false;
  CurvedAnimation? _routeCurve;
  Listenable? _attachedCloudSyncNotifier;
  final List<VoidCallback> _deferredDisposers = [];
  final GlobalKey _pageStackKey = GlobalKey();
  final ValueNotifier<bool> _hasUnsavedChangesNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<DrawingSettingsSegment> _drawingSegmentNotifier =
      ValueNotifier<DrawingSettingsSegment>(DrawingSettingsSegment.engine);
  final ValueNotifier<LibrarySearchSettingsSegment> _librarySegmentNotifier =
      ValueNotifier<LibrarySearchSettingsSegment>(
        LibrarySearchSettingsSegment.tagsAndSemantic,
      );
  final ValueNotifier<bool> _modelsShowingProvidersNotifier =
      ValueNotifier<bool>(false);
  final ValueNotifier<AssistantSettingsSegment> _assistantSegmentNotifier =
      ValueNotifier<AssistantSettingsSegment>(AssistantSettingsSegment.presets);
  final ValueNotifier<ExtensionsSettingsSegment> _extensionsSegmentNotifier =
      ValueNotifier<ExtensionsSettingsSegment>(
        ExtensionsSettingsSegment.skills,
      );
  final ValueNotifier<AppearanceSettingsSegment> _appearanceSegmentNotifier =
      ValueNotifier<AppearanceSettingsSegment>(
        AppearanceSettingsSegment.general,
      );
  final ValueNotifier<BillSettingsSegment> _billSegmentNotifier =
      ValueNotifier<BillSettingsSegment>(BillSettingsSegment.models);
  final ValueNotifier<CloudSyncSettingsSegment> _cloudSyncSegmentNotifier =
      ValueNotifier<CloudSyncSettingsSegment>(CloudSyncSettingsSegment.config);

  late DrawingSettingsDraft _drawingDraft;
  late LibrarySearchSettingsDraft _librarySearchDraft;
  late ModelsSettingsDraft _modelsDraft;
  late PresetsSettingsDraft _presetsDraft;
  late AssistantRuntimeDraft _assistantRuntimeDraft;
  late WorkspaceSettingsDraft _workspaceDraft;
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
  bool _workspaceDirty = false;
  bool _appearanceDirty = false;
  bool _cloudSyncDirty = false;

  void _bindRouteCurve(Animation<double>? animation) {
    _routeCurve?.dispose();
    _routeCurve = animation == null
        ? null
        : CurvedAnimation(
            parent: animation,
            curve: AppMotionCurves.desktopMorph,
            reverseCurve: AppMotionCurves.desktopMorphReverse,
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
    _narrowShowingDetail =
        widget.initialTabIndex != SettingsDialog.drawingTabIndex;
    _bindRouteCurve(widget.transitionAnimation);
    try {
      _lastSyncedConfigEpoch =
          widget.viewModel.settingsCloudSync.remoteConfigApplyEpoch;
      final notifier = widget.viewModel.cloudSyncNotifier;
      notifier.addListener(_onCloudSyncStateChanged);
      _attachedCloudSyncNotifier = notifier;
    } on NoSuchMethodError catch (error, stackTrace) {
      // 极简测试替身未实现 cloudSync 时安全跳过监听
      DiagnosticLogger.logError(
        scope: 'SettingsDialog',
        operation: 'attachCloudSyncNotifier',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _initDrafts();
    AppUiZoomController.instance.zoom.addListener(_onExternalUiZoomChanged);
  }

  /// 快捷键 (Ctrl+= / Ctrl+- / Ctrl+0) 在设置页打开期间修改全局缩放时，
  /// 同步刷新外观草稿中的 uiZoom，避免下拉框显示旧值或保存其他设置时覆盖缩放。
  void _onExternalUiZoomChanged() {
    if (!mounted) return;
    final nextZoom = AppUiZoomController.instance.zoom.value;
    if ((_appearanceDraft.uiZoom - nextZoom).abs() < 0.0001) return;
    _appearanceDraft.uiZoom = nextZoom;
    _appearanceDirty = _isAppearanceDirty(
      widget.viewModel.config.copyWith(uiZoom: nextZoom),
    );
    _syncUnsavedNotifier();
    setState(() {});
  }

  /// 云同步拉取远端配置落盘后，立即刷新其余设置页草稿，
  /// 防止切回其他设置页仍看到同步前的旧缓存，或在点击“保存设置”时用旧草稿覆盖同步产物。
  void _onCloudSyncStateChanged() {
    if (!mounted) return;
    final epoch = widget.viewModel.settingsCloudSync.remoteConfigApplyEpoch;
    if (epoch == _lastSyncedConfigEpoch) return;
    _lastSyncedConfigEpoch = epoch;
    _reloadSyncedDrafts();
  }

  void _resetSyncedTabDrafts(AppConfig cfg) {
    _drawingDirty = false;
    _librarySearchDirty = false;
    _modelsDirty = false;
    _presetsDirty = false;
    _assistantRuntimeDirty = false;
    _workspaceDirty = false;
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
    _workspaceDraft = WorkspaceSettingsDraft(
      cfg,
      onChanged: _onWorkspaceDraftChanged,
    );
    _appearanceDraft = AppearanceSettingsDraft(
      cfg,
      onChanged: _onAppearanceDraftChanged,
    );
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
    final oldWorkspace = _workspaceDraft;
    _deferredDisposers.add(() {
      oldDrawing.dispose();
      oldLibrarySearch.dispose();
      oldModels.dispose();
      oldPresets.dispose();
      oldAssistantRuntime.dispose();
      oldWorkspace.dispose();
    });
    _resetSyncedTabDrafts(cfg);
    _cloudSyncDirty = _cloudSyncDraft.isDirtyAgainst(cfg);
    _syncUnsavedNotifier();
    _syncedDraftGeneration++;
    setState(() {});
  }

  void _initDrafts() {
    final cfg = widget.viewModel.config;
    _ensureBaseCache(cfg);
    _resetSyncedTabDrafts(cfg);
    _cloudSyncDirty = false;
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
            widget.viewModel.getLibraryVectorIndexStats(overrideConfig: cfg),
        syncLibraryVectors: (cfg, onProgress) =>
            widget.viewModel.syncLibraryVectorIndexNow(
              overrideConfig: cfg,
              onProgress: onProgress,
            ),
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
        showOverviewFirst: true,
        showingProvidersNotifier: _modelsShowingProvidersNotifier,
        showProvidersHeader: false,
        extraRoleBindings: [
          ModelRoleBinding(
            labelOf: (l10n) => l10n.settingsCompactionModelTitle,
            getProviderId: () => _assistantRuntimeDraft.compactionProviderId,
            getModelId: () => _assistantRuntimeDraft.compactionModelId,
            emptyLabelOf: (l10n) => l10n.settingsFollowActiveModel,
            onChanged: (providerId, modelId) {
              _assistantRuntimeDraft.compactionProviderId = providerId;
              _assistantRuntimeDraft.compactionModelId = modelId;
              _assistantRuntimeDraft.notifyChanged();
            },
          ),
          ModelRoleBinding(
            labelOf: (l10n) => l10n.settingsInboxOrganizerModelTitle,
            getProviderId: () => _librarySearchDraft.inboxOrganizerProviderId,
            getModelId: () => _librarySearchDraft.inboxOrganizerModelId,
            emptyLabelOf: (l10n) => l10n.settingsFollowActiveModel,
            onChanged: (providerId, modelId) {
              _librarySearchDraft.inboxOrganizerProviderId = providerId;
              _librarySearchDraft.inboxOrganizerModelId = modelId;
              _librarySearchDraft.notifyChanged();
            },
          ),
        ],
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
      () => WorkspaceSettingsTab(
        key: ValueKey<int>(_syncedDraftGeneration),
        draft: _workspaceDraft,
        controller: _settingsController,
        getPersistedWorkspaceConfig: () => (
          workspaceDirectory: widget.viewModel.config.workspaceDirectory,
          activeProject: widget.viewModel.config.workspaceActiveProject,
        ),
        onPersistActiveProject:
            ({
              required String workspaceDirectory,
              required String activeProject,
            }) async {
              final saved = await widget.viewModel
                  .persistWorkspaceActiveProject(
                    activeProject,
                    expectedWorkspaceDirectory: workspaceDirectory,
                  );
              if (saved && mounted) {
                _onWorkspaceDraftChanged();
              }
              return saved;
            },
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
        segmentNotifier: _appearanceSegmentNotifier,
        showSegmentBar: false,
      ),
      () => BillSettingsTab(
        viewModel: widget.viewModel,
        controller: _settingsController,
        segmentNotifier: _billSegmentNotifier,
        showSegmentBar: false,
      ),
      () => CloudSyncSettingsTab(
        viewModel: widget.viewModel,
        draft: _cloudSyncDraft,
        segmentNotifier: _cloudSyncSegmentNotifier,
        showSegmentBar: false,
      ),
      () => AboutSettingsTab(
        configuredImageDir: widget.viewModel.config.saveDirectory,
        configuredWorkspaceDir: widget.viewModel.config.workspaceDirectory,
        androidLinuxDistro: widget.viewModel.config.androidLinuxDistro,
        onCloseWindow: widget.viewModel.closeWindow,
        controller: _settingsController,
        localMcpStatusBuilder: () {
          final cfg = widget.viewModel.config.localMcpServer;
          final runtime = widget.viewModel.settingsLocalMcpServerState;
          final effectivePort = runtime.boundPort ?? cfg.port;
          final enabledLabel = cfg.enabled ? 'enabled' : 'disabled';
          return '$enabledLabel · ${runtime.status.name} · port $effectivePort';
        },
      ),
    ];
  }

  void _disposeDrafts() {
    _drawingDraft.dispose();
    _librarySearchDraft.dispose();
    _modelsDraft.dispose();
    _presetsDraft.dispose();
    _assistantRuntimeDraft.dispose();
    _workspaceDraft.dispose();
    _appearanceDraft.dispose();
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
        _workspaceDirty ||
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

  void _onWorkspaceDraftChanged() {
    if (!mounted) return;
    _workspaceDirty = _isWorkspaceDirty(widget.viewModel.config);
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

  @override
  void didUpdateWidget(covariant SettingsDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transitionAnimation != widget.transitionAnimation) {
      _bindRouteCurve(widget.transitionAnimation);
    }
  }

  @override
  void dispose() {
    AppUiZoomController.instance.zoom.removeListener(_onExternalUiZoomChanged);
    _routeCurve?.dispose();
    _attachedCloudSyncNotifier?.removeListener(_onCloudSyncStateChanged);
    _hasUnsavedChangesNotifier.dispose();
    _drawingSegmentNotifier.dispose();
    _librarySegmentNotifier.dispose();
    _modelsShowingProvidersNotifier.dispose();
    _assistantSegmentNotifier.dispose();
    _extensionsSegmentNotifier.dispose();
    _appearanceSegmentNotifier.dispose();
    _billSegmentNotifier.dispose();
    _cloudSyncSegmentNotifier.dispose();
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
      setState(() {
        _activeTabIndex = SettingsDialog.drawingTabIndex;
        _narrowShowingDetail = true;
      });
      showAppToast(context, message: templateError, tone: AppToastTone.error);
      return;
    }
    final customProxyError = AppearanceSettingsDraft.proxyErrorTextOf(
      context,
      _appearanceDraft.customProxyError,
    );
    if (customProxyError != null) {
      _appearanceSegmentNotifier.value = AppearanceSettingsSegment.general;
      setState(() {
        _activeTabIndex = SettingsDialog.appearanceTabIndex;
        _narrowShowingDetail = true;
      });
      showAppToast(
        context,
        message: customProxyError,
        tone: AppToastTone.error,
      );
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
      shadowIntensity: _appearanceDraft.shadowIntensity,
      showSurfaceBorders: _appearanceDraft.showSurfaceBorders,
      enableGlassEffect: _appearanceDraft.enableGlassEffect,
      localePreference: _appearanceDraft.localePreference,
      uiZoom: _appearanceDraft.uiZoom,
      mobileDockConfig: _appearanceDraft.mobileDockConfig,
      maxFrameRate: _appearanceDraft.maxFrameRate,
      reduceMotion: _appearanceDraft.reduceMotion,
      disableHaptics: _appearanceDraft.disableHaptics,
      proxyMode: _appearanceDraft.proxyMode,
      customProxyUrl: _appearanceDraft.customProxyController.text.trim(),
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
      llmProviders: List<LlmProviderConfig>.unmodifiable(
        _modelsDraft.providers,
      ),
      activeLlmProviderId: _modelsDraft.selectedProviderId,
      imageEditProviderId: _modelsDraft.imageEditProviderId,
      imageEditModelId: _modelsDraft.imageEditModelId,
      presets: List<AgentPreset>.unmodifiable(_presetsDraft.presets),
      activePresetId: _presetsDraft.activePresetId,
      defaultModel: _drawingDraft.model,
      defaultSampler: _drawingDraft.sampler,
      defaultNoiseSchedule: _drawingDraft.noiseSchedule,
      defaultSteps: _drawingDraft.steps,
      defaultScale: _drawingDraft.scale,
      agentMaxRetries: _assistantRuntimeDraft.agentMaxRetries.clamp(0, 20),
      agentCompactionEnabled: _assistantRuntimeDraft.compactionEnabled,
      agentBackgroundCompaction: _assistantRuntimeDraft.backgroundCompaction,
      agentPersistentImages: _assistantRuntimeDraft.persistentImages,
      agentRetainedHistoryImages: _assistantRuntimeDraft.retainedHistoryImages
          .clamp(0, 10),
      compactionProviderId: _assistantRuntimeDraft.compactionProviderId,
      compactionModelId: _assistantRuntimeDraft.compactionModelId,
      workspaceDirectory: _workspaceDraft.workspaceDirController.text.trim(),
      workspaceActiveProject: _workspaceDraft.activeProject,
      workspaceApprovalMode: _workspaceDraft.approvalMode,
      workspaceApprovedCommands: _workspaceDraft.resolveApprovedCommandsForSave(
        widget.viewModel.config.workspaceApprovedCommands,
      ),
      androidLinuxDistro: _workspaceDraft.androidLinuxDistro,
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

    if (_isPopping) return;
    _isPopping = true;
    Navigator.of(context).pop(newConfig);
  }

  Future<void> _handleExitRequest() async {
    if (_isPopping) return;
    if (!_hasUnsavedChangesNotifier.value) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _isPopping = true;
        Navigator.of(context).pop();
      }
      return;
    }
    if (_isConfirmingDiscard) return;
    _isConfirmingDiscard = true;
    try {
      final l10n = context.l10n;
      final confirmed = await showAppConfirmDialog(
        context,
        title: l10n.settingsUnsavedChangesTitle,
        message: l10n.settingsUnsavedChangesMessage,
        cancelLabel: l10n.settingsKeepEditing,
        confirmLabel: l10n.settingsDiscardChanges,
        isDestructive: true,
      );
      if (confirmed == true &&
          mounted &&
          !_isPopping &&
          ModalRoute.of(context)?.isCurrent == true) {
        _isPopping = true;
        Navigator.of(context).pop();
      }
    } finally {
      _isConfirmingDiscard = false;
    }
  }

  bool get _isInModelsProvidersSubpage =>
      _activeTabIndex == SettingsDialog.modelsTabIndex &&
      _modelsShowingProvidersNotifier.value;

  KeyEventResult _handleEscapeKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final primary = FocusManager.instance.primaryFocus;
    final primaryContext = primary?.context;
    final editingText =
        primaryContext?.findAncestorStateOfType<EditableTextState>() != null;
    if (editingText) {
      node.requestFocus();
      return KeyEventResult.handled;
    }
    if (_isInModelsProvidersSubpage) {
      _modelsShowingProvidersNotifier.value = false;
      return KeyEventResult.handled;
    }
    final isNarrow = MediaQuery.sizeOf(context).width < 768;
    if (isNarrow && _narrowShowingDetail) {
      setState(() => _narrowShowingDetail = false);
      return KeyEventResult.handled;
    }
    unawaited(_handleExitRequest());
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final isNarrow = screenSize.width < 768;
    final showCustomTitleBar = context.usesCustomWindowChrome;
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final routeAnimation = _routeCurve ?? kAlwaysCompleteAnimation;

    const topScrollFadeScrim = Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: AppEdgeScrim.smooth(
        side: AppEdgeScrimSide.top,
        height: AppEdgeScrim.heightMd,
      ),
    );
    final pageStack = KeyedSubtree(
      key: _pageStackKey,
      child: AppPageStack(
        key: ValueKey<int>(_draftGeneration),
        index: _activeTabIndex,
        itemCount: _tabBuilders.length,
        itemBuilder: (context, index) => _tabBuilders[index](),
      ),
    );
    final narrowSegmentBar = isNarrow && _narrowShowingDetail
        ? _buildHeaderSegmentBar(context, expandCompact: true)
        : null;
    final Widget? narrowBody = isNarrow
        ? Stack(
            children: [
              AppPageStack(
                index: _narrowShowingDetail ? 1 : 0,
                itemCount: 2,
                itemBuilder: (context, index) => index == 0
                    ? _buildNarrowDirectoryView(context)
                    : _buildNarrowDetailView(
                        context,
                        pageStack: pageStack,
                        topScrollFadeScrim: topScrollFadeScrim,
                        narrowSegmentBar: narrowSegmentBar,
                      ),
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
                      child: Stack(children: [pageStack, topScrollFadeScrim]),
                    ),
                  ],
                ),
                _buildFloatingSaveBar(context, isNarrow: false),
              ],
            ),
          );

    final scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCustomTitleBar)
            CustomTitleBar(onCloseWindow: widget.viewModel.closeWindow),
          Expanded(
            child: SettingsDialogMorphBody(
              routeAnimation: routeAnimation,
              transitionAnimation: widget.transitionAnimation,
              reduceMotion: reduceMotion,
              isNarrow: isNarrow,
              showCustomTitleBar: showCustomTitleBar,
              desktopSidebarWidth: _desktopSidebarWidth,
              startLeftInset: widget.startLeftInset,
              narrowBody: narrowBody,
              wideSidebar: wideSidebar,
              wideCardContent: wideCardContent,
            ),
          ),
        ],
      ),
    );

    if (widget.previewMode) {
      return ExcludeFocus(child: IgnorePointer(child: scaffold));
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        _hasUnsavedChangesNotifier,
        _modelsShowingProvidersNotifier,
      ]),
      child: Focus(
        autofocus: true,
        onKeyEvent: _handleEscapeKey,
        child: scaffold,
      ),
      builder: (context, child) {
        final hasUnsavedChanges = _hasUnsavedChangesNotifier.value;
        final inModelsProviders = _isInModelsProvidersSubpage;
        return PopScope<AppConfig>(
          canPop:
              (!hasUnsavedChanges &&
                  !inModelsProviders &&
                  !(isNarrow && _narrowShowingDetail)) ||
              _isPopping,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || _isPopping) return;
            if (_isInModelsProvidersSubpage) {
              _modelsShowingProvidersNotifier.value = false;
              return;
            }
            if (isNarrow && _narrowShowingDetail) {
              setState(() => _narrowShowingDetail = false);
              return;
            }
            unawaited(_handleExitRequest());
          },
          child: child!,
        );
      },
    );
  }

  void _mutateState(VoidCallback fn) => setState(fn);
}
