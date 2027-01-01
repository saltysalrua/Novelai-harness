import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/app_onboarding_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_banner_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/views/studio_narrow_layout.dart';
import 'package:novelai_harness/ui/features/studio/views/studio_pending_prompt_coordinator.dart';
import 'package:novelai_harness/ui/features/studio/views/studio_wide_secondary_transition.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_input_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_mention_panel.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_chat_composer_shells.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_context_status.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/notification_center_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/novelai_key_switcher.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameter_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_seed_settings_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_anchor.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_steps.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;

part 'studio_view_mobile_chrome.dart';
part 'studio_view_shortcuts.dart';
part 'studio_view_tour.dart';

class StudioView extends StatefulWidget {
  const StudioView({
    super.key,
    this.initialConfig,
    this.autoStartStudioTour = false,
  });

  /// 由 main() 预加载好的全局配置，透传给 ViewModel 避免冷启动重复反序列化。
  final AppConfig? initialConfig;

  /// 首次启动配置流完成后自动衔接播放工作台与助手引导。
  final bool autoStartStudioTour;

  /// 宽屏三栏工作台的最小可用宽度 (窄屏双层布局与宽屏三栏布局的唯一切换断点)。
  ///
  /// 三栏最小宽度 (左 240 + 中 300 + 右 280) 加分隔条与侧栏余量约需 900px；
  /// 低于此宽度统一改用窄屏双层布局，避免三栏被压到内容溢出，
  /// 也保证窄屏形态全应用只有一套。
  static const double wideLayoutMinWidth = 900;

  /// 仅供完整应用测试读取活动 ViewModel (注入消息/断言快捷键状态)
  @visibleForTesting
  static StudioViewModel? testViewModelHook;

  @override
  State<StudioView> createState() => _StudioViewState();
}

class _StudioViewState extends State<StudioView> with WidgetsBindingObserver {
  late final StudioViewModel _viewModel;

  /// 进入全屏词库前的侧边栏页签 (用于退出词库时恢复)
  StudioSidebarTab _previousSidebarTab = StudioSidebarTab.parameters;

  /// 对话卡状态键：根级双击 ESC 时跨组件调起回溯视图
  final GlobalKey<AgentChatCardState> _chatCardKey =
      GlobalKey<AgentChatCardState>();
  final GlobalKey<MobileUnifiedInpaintWorkspaceState> _mobileInpaintKey =
      GlobalKey<MobileUnifiedInpaintWorkspaceState>();

  /// 根级 ESC 首按时刻 (双击窗口判定)
  DateTime? _lastRootEscTime;

  /// 全局 Ctrl+V 粘贴动作弹窗防重入锁
  bool _isHandlingGlobalPaste = false;

  /// 手机/窄屏双舞台水平滑动控制器：Page 0 = Stage A 画布瀑布流，Page 1 = Stage B AI 助手
  late final PageController _mobilePageController;
  final ValueNotifier<int> _mobilePageIndexNotifier = ValueNotifier<int>(0);
  int get _mobilePageIndex => _mobilePageIndexNotifier.value;

  /// 窄屏全屏创作页覆盖层开关及内部活动子页签 (prompts / parameters / reference)
  bool _isMobileComposerOpen = false;
  bool _hasMountedMobileComposer = false;
  StudioSidebarTab _mobileComposerTab = StudioSidebarTab.prompts;

  /// 窄屏 Stage B 对话区是否存在活动文本选区（有选区时临时锁定 PageView 水平翻页）
  bool _isChatTextSelected = false;

  /// 窄屏跨屏工作流状态追踪 (用于生成/定位编辑/修复/批注发送时的自动流转)
  bool _isNarrowViewport = false;
  bool _wasGenerating = false;
  bool _wasEditingPositions = false;
  bool _wasAnnotating = false;
  StudioSidebarTab? _lastObservedSidebarTab;
  int? _pageBeforePositionEdit;
  bool _composerWasOpenBeforePositionEdit = false;
  int? _pageBeforeInpaint;
  bool _composerWasOpenBeforeInpaint = false;
  final StudioPendingPromptCoordinator _pendingPromptCoordinator =
      StudioPendingPromptCoordinator();
  late Object _lastShellSig;
  int _outerBuildSeq = 0;
  int _cachedOuterBuildSeq = -1;
  bool? _cachedIsNarrow;
  Widget? _cachedLayoutBody;

  /// 工作台功能导览状态（纯内存，不污染真实配置与会话）
  final StudioTourAnchorRegistry _tourAnchorRegistry =
      StudioTourAnchorRegistry();
  final GlobalKey _tourOverlayKey = GlobalKey();
  bool _isStudioTourActive = false;
  bool _hasAutoStartedStudioTour = false;
  StudioTourStep _studioTourStep = StudioTourStep.account;
  bool _studioTourPreviewOpened = false;
  Rect? _studioTourTargetRect;
  _StudioTourSnapshot? _tourSnapshot;
  Timer? _tourAutoStartTimer;
  Timer? _tourAutoDemoTimer;
  Timer? _tourMeasureTimer;
  int _tourMeasureEpoch = 0;

  void _updateTourState(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
  }

  Object _computeShellSig() {
    return (
      _viewModel.layout.activeSidebarTab,
      _viewModel.layout.isLeftSidebarCollapsed,
      _viewModel.board.isAnnotatingImage,
      _viewModel.workbench.isEditingCharacterPositions,
      _viewModel.canvas.isEditingWatermarkPosition,
      _viewModel.isGenerating,
      _viewModel.chat.isChatStreaming,
      _viewModel.chat.activeQuestionPrompt != null,
      _viewModel.inpaint.isExecutingInpaint ||
          _viewModel.inpaint.isExecutingAiEdit,
      !_viewModel.isComfyUiMode && _viewModel.workbench.hasActiveReferenceGuide,
      _viewModel.layout.canvasHistoryOpen,
      _isMobileComposerOpen,
      _mobileComposerTab,
      _isChatTextSelected,
    );
  }

  void _onViewModelChanged() {
    _handleViewModelStateTransitions();
    if (!mounted) return;
    final nextSig = _computeShellSig();
    if (nextSig != _lastShellSig) {
      _lastShellSig = nextSig;
      setState(() {});
    }
  }

  Future<void> _handleWindowBeforeClose() =>
      _viewModel.flushPendingSaves(waitForImageLoads: false);

  Future<void> _handleWindowBeforeDestroy() => _viewModel.prepareForDestroy();

  @override
  void initState() {
    super.initState();
    _viewModel = StudioViewModel(initialConfig: widget.initialConfig);
    unawaited(_viewModel.init());
    _mobilePageController = PageController(initialPage: 0);
    _wasGenerating = _viewModel.isGenerating;
    _wasEditingPositions =
        _viewModel.workbench.isEditingCharacterPositions ||
        _viewModel.canvas.isEditingWatermarkPosition;
    _wasAnnotating = _viewModel.board.isAnnotatingImage;
    _lastObservedSidebarTab = _viewModel.layout.activeSidebarTab;
    if (_viewModel.layout.activeSidebarTab != StudioSidebarTab.library) {
      _previousSidebarTab = _viewModel.layout.activeSidebarTab;
    }
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.prompts ||
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.parameters ||
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.reference) {
      _mobileComposerTab = _viewModel.layout.activeSidebarTab;
    }
    _lastShellSig = _computeShellSig();
    _viewModel.addListener(_onViewModelChanged);
    _viewModel.layout.addListener(_onViewModelChanged);
    _viewModel.canvasMode.addListener(_onViewModelChanged);
    _viewModel.canvas.addListener(_onViewModelChanged);
    _viewModel.chat.addListener(_onViewModelChanged);
    _viewModel.attachWindowLifecycle(
      beforeClose: _handleWindowBeforeClose,
      beforeDestroy: _handleWindowBeforeDestroy,
    );
    StudioView.testViewModelHook = _viewModel;
    AppOnboardingController.instance.registerStartStudioTourHandler(
      _reopenStudioTourFromAnywhere,
    );
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvents);
    _maybeScheduleAutoStartStudioTour();
  }

  void _evictMemoryCaches() {
    _viewModel.evictMemoryCaches();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  @override
  void didHaveMemoryPressure() {
    _evictMemoryCaches();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _evictMemoryCaches();
    }
  }

  @override
  void dispose() {
    _tourAutoStartTimer?.cancel();
    _tourAutoDemoTimer?.cancel();
    _tourMeasureTimer?.cancel();
    AppOnboardingController.instance.registerStartStudioTourHandler(null);
    _pendingPromptCoordinator.dispose();
    _viewModel.removeListener(_onViewModelChanged);
    _viewModel.layout.removeListener(_onViewModelChanged);
    _viewModel.canvasMode.removeListener(_onViewModelChanged);
    _viewModel.canvas.removeListener(_onViewModelChanged);
    _viewModel.chat.removeListener(_onViewModelChanged);
    _mobilePageController.dispose();
    _mobilePageIndexNotifier.dispose();
    _viewModel.detachWindowLifecycle(
      beforeClose: _handleWindowBeforeClose,
      beforeDestroy: _handleWindowBeforeDestroy,
    );
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvents);
    if (StudioView.testViewModelHook == _viewModel) {
      StudioView.testViewModelHook = null;
    }
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _outerBuildSeq++;
    final isLibraryTab =
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.library;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _handleGlobalEsc,
        // Ctrl+O 改由 _handleGlobalKeyEvents (HardwareKeyboard 优先分发)
        // 统一处理，避免焦点链漏派
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow =
                constraints.maxWidth < StudioView.wideLayoutMinWidth;
            final viewportBreakpointChanged =
                _cachedIsNarrow != null && _cachedIsNarrow != isNarrow;
            _isNarrowViewport = isNarrow;
            if (viewportBreakpointChanged && _isStudioTourActive) {
              _onStudioTourViewportChanged();
            } else if (_isStudioTourActive &&
                _cachedLayoutBody != null &&
                _cachedOuterBuildSeq == _outerBuildSeq) {
              _scheduleTourTargetMeasure(scrollFirst: false);
            }
            // 仅在宽窄断点切换或外层 Shell 重建时重新构建三栏/窄屏骨架，
            // 窗口拖动缩放时不于 LAYOUT 阶段同步重建整棵工作台树。
            if (_cachedLayoutBody != null &&
                _cachedIsNarrow == isNarrow &&
                _cachedOuterBuildSeq == _outerBuildSeq) {
              return _cachedLayoutBody!;
            }
            _cachedIsNarrow = isNarrow;
            _cachedOuterBuildSeq = _outerBuildSeq;
            // 系统返回键 (Android 手势/物理键) 先在层内消费，无可消费层时交还系统。
            // canPop 由判态驱动：无层内动作时保持 true，交由系统正常退出/回桌面。
            final showCustomTitleBar =
                kIsWeb || defaultTargetPlatform != TargetPlatform.macOS;
            final isDesktop =
                !kIsWeb &&
                (defaultTargetPlatform == TargetPlatform.windows ||
                    defaultTargetPlatform == TargetPlatform.linux ||
                    defaultTargetPlatform == TargetPlatform.macOS);
            final bannerTop = !isNarrow
                ? (showCustomTitleBar ? 46.0 : 12.0)
                : (isDesktop ? 42.0 : 50.0);
            final bannerWidth = math.min(
              360.0,
              (constraints.maxWidth - 24).clamp(220.0, 360.0).toDouble(),
            );

            return _cachedLayoutBody = PopScope(
              canPop: !_hasSystemBackAction(isNarrow: isNarrow),
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) return;
                _handleSystemBack(isNarrow: isNarrow);
              },
              child: Scaffold(
                // 不在此处读取 context.colors 写死到 _cachedLayoutBody，
                // 直接沿用 ThemeData.scaffoldBackgroundColor，切换配色时随主题同步刷新。
                body: StudioTourAnchorScope(
                  registry: _tourAnchorRegistry,
                  child: Stack(
                    key: _tourOverlayKey,
                    fit: StackFit.expand,
                    children: [
                      isNarrow
                          ? _buildNarrowLayout(
                              context,
                              isLibraryTab: isLibraryTab,
                            )
                          : _buildWideLayout(
                              context,
                              isLibraryTab: isLibraryTab,
                            ),
                      Positioned(
                        top: bannerTop,
                        right: 12,
                        child: SafeArea(
                          bottom: false,
                          left: false,
                          child: AppBannerStack(
                            key: const Key('studio_floating_banner_stack'),
                            controller: _viewModel.bannerController,
                            stackFromTop: true,
                            width: bannerWidth,
                            itemExtent: 76.0,
                          ),
                        ),
                      ),
                      if (_isStudioTourActive)
                        Positioned.fill(
                          child: _buildStudioTourOverlay(context),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 桌面端 / 宽屏 (宽度 >= [StudioView.wideLayoutMinWidth])：保持经典三栏自适应工作台与无边框拖拽标题栏
  Widget _buildWideLayout(BuildContext context, {required bool isLibraryTab}) {
    return StudioWideLayout(
      viewModel: _viewModel,
      isLibraryTab: isLibraryTab,
      chatCardKey: _chatCardKey,
      onSidebarTabChanged: (tab) {
        FocusManager.instance.primaryFocus?.unfocus();
        if (tab == StudioSidebarTab.library) {
          if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
            _viewModel.layout.setActiveSidebarTab(
              _previousSidebarTab,
              expandSidebar: false,
            );
            return;
          }
          _previousSidebarTab = _viewModel.layout.activeSidebarTab;
        }
        _viewModel.layout.setActiveSidebarTab(tab);
      },
      onExitLibrary: () {
        _viewModel.layout.setActiveSidebarTab(
          _previousSidebarTab,
          expandSidebar: false,
        );
      },
      onEscape: _handleGlobalEsc,
      onChatOverlayViewChanged: _onChatOverlayViewChanged,
      onOpenApiKeySettings: () => SettingsDialog.show(context, _viewModel),
      onOpenCloudSyncSettings: () => SettingsDialog.show(
        context,
        _viewModel,
        initialTabIndex: SettingsDialog.cloudSyncTabIndex,
      ),
    );
  }

  /// 移动端 / 窄屏 3-Shape 双舞台架构 (宽度 < [StudioView.wideLayoutMinWidth])：
  /// 1. 水平 2 页全出血 PageView：
  ///    - Stage A (Page 0)：全出血画布瀑布流 + 顶部无背景毛玻璃状态/词库/工具胶囊
  ///      + 右下 [修复|保存] 迷你胶囊 + 底部融合主胶囊 (创作摘要 / ··· / 生成 CTA)；
  ///    - Stage B (Page 1)：全出血 AI 助手 + 顶部毛玻璃预设/会话/回溯/新建胶囊 + 底部毛玻璃胶囊输入栏；
  /// 2. 底部极简双圆点指示器控制 Stage A ↔ Stage B 切换；
  /// 3. 三个全屏覆盖子视图 (创作页 [提示词|参数|参考]、独立修复页、全屏词库) 保活挂载不丢失滚动与输入。
  Widget _buildNarrowLayout(
    BuildContext context, {
    required bool isLibraryTab,
  }) {
    return StudioNarrowLayout(
      viewModel: _viewModel,
      mobilePageController: _mobilePageController,
      mobilePageIndexNotifier: _mobilePageIndexNotifier,
      chatCardKey: _chatCardKey,
      mobileInpaintKey: _mobileInpaintKey,
      isLibraryTab: isLibraryTab,
      isMobileComposerOpen: _isMobileComposerOpen,
      hasMountedMobileComposer: _hasMountedMobileComposer,
      mobileComposerTab: _mobileComposerTab,
      isChatTextSelected: _isChatTextSelected,
      stageATopBar: _MobileStageATopBar(
        viewModel: _viewModel,
        onOpenLibrary: _openMobileLibrary,
        onOpenNotifications: (anchorContext) => NotificationCenterPopover.show(
          anchorContext,
          viewModel: _viewModel,
        ),
        onOpenCloudSync: (anchorContext) => CloudSyncPopover.show(
          anchorContext,
          viewModel: _viewModel,
          preferAbove: false,
        ),
        onOpenSettings: () => SettingsDialog.show(context, _viewModel),
      ),
      stageIndicator: _MobileStageIndicator(
        controller: _mobilePageController,
        pageIndexListenable: _mobilePageIndexNotifier,
        isGenerating: _viewModel.isGenerating,
        isChatStreaming: _viewModel.chat.isChatStreaming,
        hasPendingAgentPrompt: _viewModel.chat.activeQuestionPrompt != null,
        onSelectStage: _setMobilePage,
      ),
      composerHeader: _MobileComposerHeader(
        activeTab: _mobileComposerTab,
        hasActiveReference:
            !_viewModel.isComfyUiMode &&
            _viewModel.workbench.hasActiveReferenceGuide,
        onTabChanged: (tab) {
          setState(() => _mobileComposerTab = tab);
          _viewModel.layout.setActiveSidebarTab(tab, expandSidebar: false);
        },
        onBack: _closeMobileComposer,
      ),
      onOpenSettings: () => SettingsDialog.show(context, _viewModel),
      onOpenCloudSyncSettings: () => SettingsDialog.show(
        context,
        _viewModel,
        initialTabIndex: SettingsDialog.cloudSyncTabIndex,
      ),
      onMobilePageSettled: _onMobilePageSettled,
      onOpenMobileInpaintFromStage: _openMobileInpaintFromStage,
      onOpenMobileComposer: (tab) => _openMobileComposer(tab: tab),
      onEscape: _handleGlobalEsc,
      onChatOverlayViewChanged: _onChatOverlayViewChanged,
      onChatSelectionActiveChanged: (active) {
        if (_isChatTextSelected == active) return;
        setState(() => _isChatTextSelected = active);
      },
      onExitInpaintFromNarrow: _exitInpaintFromNarrow,
      onLibrarySentToChat: () {
        _closeMobileLibrary();
        if (_isMobileComposerOpen) {
          setState(() => _isMobileComposerOpen = false);
        }
        _setMobilePage(1);
      },
      onCloseMobileLibrary: _closeMobileLibrary,
    );
  }

  /// 打开移动端创作页覆盖层 (可选指定进入的子页签)
  void _openMobileComposer({StudioSidebarTab? tab}) {
    FocusManager.instance.primaryFocus?.unfocus();
    final fallbackTab =
        (_viewModel.isComfyUiMode &&
            _mobileComposerTab == StudioSidebarTab.reference)
        ? StudioSidebarTab.prompts
        : _mobileComposerTab;
    final targetTab = switch (tab) {
      StudioSidebarTab.prompts || StudioSidebarTab.parameters => tab!,
      StudioSidebarTab.reference =>
        _viewModel.isComfyUiMode ? StudioSidebarTab.prompts : tab!,
      _ => fallbackTab,
    };
    if (_viewModel.layout.activeSidebarTab != targetTab) {
      _viewModel.layout.setActiveSidebarTab(targetTab, expandSidebar: false);
    }
    setState(() {
      _hasMountedMobileComposer = true;
      _mobileComposerTab = targetTab;
      _isMobileComposerOpen = true;
    });
  }

  void _closeMobileComposer() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_isMobileComposerOpen) {
      setState(() => _isMobileComposerOpen = false);
    }
  }

  void _openMobileLibrary() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_viewModel.layout.activeSidebarTab != StudioSidebarTab.library) {
      _previousSidebarTab = _viewModel.layout.activeSidebarTab;
      _viewModel.layout.setActiveSidebarTab(
        StudioSidebarTab.library,
        expandSidebar: false,
      );
    }
  }

  void _closeMobileLibrary() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      final fallback = _previousSidebarTab == StudioSidebarTab.library
          ? StudioSidebarTab.parameters
          : _previousSidebarTab;
      _viewModel.layout.setActiveSidebarTab(fallback, expandSidebar: false);
    }
  }

  void _openMobileInpaintFromStage() {
    FocusManager.instance.primaryFocus?.unfocus();
    _pageBeforeInpaint = _mobilePageIndex;
    _composerWasOpenBeforeInpaint = _isMobileComposerOpen;
    if (_isMobileComposerOpen) {
      setState(() => _isMobileComposerOpen = false);
    }
    if (_viewModel.layout.activeSidebarTab != StudioSidebarTab.inpaint) {
      _viewModel.layout.setActiveSidebarTab(
        StudioSidebarTab.inpaint,
        expandSidebar: false,
      );
    }
  }

  /// 窄屏跨屏工作流状态流转与记忆恢复
  void _handleViewModelStateTransitions() {
    final isGenerating = _viewModel.isGenerating;
    final isEditingPositions =
        _viewModel.workbench.isEditingCharacterPositions ||
        _viewModel.canvas.isEditingWatermarkPosition;
    final isAnnotating = _viewModel.board.isAnnotatingImage;
    final currentTab = _viewModel.layout.activeSidebarTab;

    if (currentTab != StudioSidebarTab.library) {
      _previousSidebarTab = currentTab;
    }
    if (currentTab == StudioSidebarTab.prompts ||
        currentTab == StudioSidebarTab.parameters ||
        currentTab == StudioSidebarTab.reference) {
      _mobileComposerTab = currentTab;
    }

    if (mounted && _isNarrowViewport) {
      // 1. 角色/水印位置编辑：自动收起创作页前往 Stage A 画布，完成/取消后自动恢复来源页
      if (!_wasEditingPositions && isEditingPositions) {
        _pageBeforePositionEdit = _mobilePageIndex;
        _composerWasOpenBeforePositionEdit = _isMobileComposerOpen;
        if (_isMobileComposerOpen) {
          _isMobileComposerOpen = false;
        }
        if (_mobilePageIndex != 0) {
          _setMobilePage(0);
        }
      } else if (_wasEditingPositions && !isEditingPositions) {
        final returnPage = _pageBeforePositionEdit;
        final reopenComposer = _composerWasOpenBeforePositionEdit;
        _pageBeforePositionEdit = null;
        _composerWasOpenBeforePositionEdit = false;
        if (reopenComposer) {
          _isMobileComposerOpen = true;
        } else if (returnPage != null &&
            _mobilePageIndex == 0 &&
            returnPage != 0) {
          _setMobilePage(returnPage);
        }
      }

      // 2. 由图片或批注触发「发送到修复」进入局部修复页签时，记录来源态并展示独立修复页
      if (_lastObservedSidebarTab != null &&
          _lastObservedSidebarTab != StudioSidebarTab.library &&
          _lastObservedSidebarTab != StudioSidebarTab.inpaint &&
          currentTab == StudioSidebarTab.inpaint &&
          !isEditingPositions) {
        _pageBeforeInpaint ??= _mobilePageIndex;
        _composerWasOpenBeforeInpaint =
            _composerWasOpenBeforeInpaint || _isMobileComposerOpen;
        if (_isMobileComposerOpen) {
          _isMobileComposerOpen = false;
        }
      } else if (_lastObservedSidebarTab == StudioSidebarTab.inpaint &&
          currentTab != StudioSidebarTab.inpaint &&
          currentTab != StudioSidebarTab.library) {
        _pageBeforeInpaint = null;
        _composerWasOpenBeforeInpaint = false;
      }

      // 3. 在创作页开始生图时，自动收起创作页回到 Stage A 观看去噪实时流
      if (!_wasGenerating &&
          isGenerating &&
          currentTab != StudioSidebarTab.inpaint &&
          _isMobileComposerOpen) {
        _isMobileComposerOpen = false;
        if (_mobilePageIndex != 0) {
          _setMobilePage(0);
        }
      }

      // 4. 进入批注模式自动切到 Stage A 画布；发送批注到 AI 进入流式回复时自动切到 Stage B 助手
      if (!_wasAnnotating && isAnnotating) {
        if (_isMobileComposerOpen) {
          _isMobileComposerOpen = false;
        }
        if (_mobilePageIndex != 0) {
          _setMobilePage(0);
        }
      } else if (_wasAnnotating &&
          !isAnnotating &&
          _viewModel.chat.isChatStreaming) {
        _setMobilePage(1);
      }
    }

    _wasGenerating = isGenerating;
    _wasEditingPositions = isEditingPositions;
    _wasAnnotating = isAnnotating;
    _lastObservedSidebarTab = currentTab;
    _syncPendingPromptNotice();
  }

  /// 当前用户是否正停留在可见的 Agent 对话视图（用于决定暂停问询是否需要发通知）
  bool get _isViewingAgentPage {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final currentTab = _viewModel.layout.activeSidebarTab;
    if (currentTab == StudioSidebarTab.library) return false;
    if (_viewModel.board.isAnnotatingImage) return false;
    if (_chatCardKey.currentState?.hasOverlayView ?? false) return false;
    if (_isNarrowViewport) {
      if (currentTab == StudioSidebarTab.inpaint) return false;
      if (_isMobileComposerOpen) return false;
      if (_mobilePageIndex != 1) return false;
    }
    return true;
  }

  void _dismissPendingPromptNotice() =>
      _pendingPromptCoordinator.dismiss(_viewModel);

  void _syncPendingPromptNotice() => _pendingPromptCoordinator.sync(
    context: context,
    mounted: mounted,
    viewModel: _viewModel,
    isViewingAgentPage: _isViewingAgentPage,
    onNavigateToQuestion: _navigateToAgentQuestion,
  );

  /// 一键返回 Agent 对话页并定位到当前挂起的提问/点数确认卡片
  void _navigateToAgentQuestion() {
    _dismissPendingPromptNotice();
    if (!mounted) return;

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      Navigator.of(context).popUntil((r) => identical(r, route) || r.isFirst);
    }

    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      _closeMobileLibrary();
    }
    if (_viewModel.board.isAnnotatingImage) {
      _viewModel.board.setAnnotatingImage(false);
    }
    if (_isNarrowViewport) {
      if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint) {
        _viewModel.layout.exitInpaintMode(expandSidebar: false);
      }
      if (_isMobileComposerOpen) {
        setState(() => _isMobileComposerOpen = false);
      }
      if (_mobilePageIndex != 1) {
        _setMobilePage(1);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _chatCardKey.currentState?.revealActiveQuestion();
    });
  }

  /// 窄屏双舞台切换单一入口：先落状态再动画，保证指示点与当前页永不脱节。
  void _setMobilePage(int index, {bool animate = true}) {
    if (index < 0 || index > 1) return;
    if (_mobilePageIndexNotifier.value != index) {
      FocusManager.instance.primaryFocus?.unfocus();
      _mobilePageIndexNotifier.value = index;
      if (index != 1 && _isChatTextSelected) {
        setState(() => _isChatTextSelected = false);
      }
      if (index == 1 && _isViewingAgentPage) {
        _dismissPendingPromptNotice();
      }
    }
    if (!animate) return;
    if (_mobilePageController.hasClients) {
      final current = _mobilePageController.page?.round();
      if (current == index) return;
      if (AppMotion.shouldReduceMotion(context)) {
        _mobilePageController.jumpToPage(index);
        return;
      }
      _mobilePageController.animateToPage(
        index,
        duration: AppMotionDurations.fast,
        curve: AppMotionCurves.smoothOut,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_mobilePageController.hasClients) return;
        if (_mobilePageController.page?.round() != _mobilePageIndex) {
          _mobilePageController.jumpToPage(_mobilePageIndex);
        }
      });
    }
  }

  /// 手势横滑完全静止后的状态回写 (延迟至 ScrollEndNotification 避免滑行中段触发整树重建)
  void _onMobilePageSettled(int index) {
    if (_mobilePageIndexNotifier.value != index) {
      FocusManager.instance.primaryFocus?.unfocus();
      _mobilePageIndexNotifier.value = index;
      if (index != 1 && _isChatTextSelected) {
        setState(() => _isChatTextSelected = false);
      }
      if (index == 1 && _isViewingAgentPage) {
        _dismissPendingPromptNotice();
      }
    }
  }

  /// 窄屏下退出局部修复模式：切回修复前子页签，并还原进入修复前的舞台/创作页状态
  void _exitInpaintFromNarrow() {
    final returnPage = _pageBeforeInpaint;
    final reopenComposer = _composerWasOpenBeforeInpaint;
    _pageBeforeInpaint = null;
    _composerWasOpenBeforeInpaint = false;
    _viewModel.layout.exitInpaintMode(expandSidebar: false);
    if (_isNarrowViewport) {
      if (reopenComposer) {
        setState(() {
          _hasMountedMobileComposer = true;
          _isMobileComposerOpen = true;
        });
      } else if (returnPage != null && returnPage != _mobilePageIndex) {
        _setMobilePage(returnPage);
      }
    }
  }

  /// 对话卡覆盖视图开合回写：canPop 判态在 build 中动态读取卡片 State，
  /// 这里只需触发一次重建让 [PopScope] 跟上新状态。
  /// 注意不能在宿主缓存布尔——批注模式会把 AgentChatCard 整体卸载，
  /// 缓存会滞留 true 导致系统返回键被死锁拦截。
  void _onChatOverlayViewChanged() {
    setState(() {});
    if (_isViewingAgentPage) {
      _dismissPendingPromptNotice();
    }
  }

  /// 系统返回键是否存在可消费的层内动作 (与 [_handleSystemBack] 分支顺序严格一致)
  bool _hasSystemBackAction({required bool isNarrow}) {
    if (_isStudioTourActive) return true;
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      return true;
    }
    if (isNarrow &&
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint) {
      return true;
    }
    if (isNarrow && _isMobileComposerOpen) return true;
    // 动态读取卡片当前 State：卡片被批注模式卸载后 currentState 为 null，
    // 判态自然归 false，不会吞掉返回键。
    if (_chatCardKey.currentState?.hasOverlayView ?? false) return true;
    if (_viewModel.board.isAnnotatingImage) return true;
    if (_viewModel.workbench.isEditingCharacterPositions) return true;
    if (_viewModel.canvas.isEditingWatermarkPosition) return true;
    if (isNarrow &&
        _mobilePageIndex == 0 &&
        _viewModel.layout.canvasHistoryOpen) {
      return true;
    }
    if (isNarrow && _mobilePageIndex != 0) return true;
    return false;
  }

  /// 系统返回键 (Android 物理键/侧滑手势) 单一处理入口：
  /// 词库覆盖层 → 独立修复页 → 创作页覆盖层 → 对话卡覆盖视图 → 批注/定位编辑模式 → 历史抽屉 → Stage B 回到 Stage A；
  /// 以上均无命中时不动手，由 [PopScope] 的 canPop 交还系统。
  void _handleSystemBack({required bool isNarrow}) {
    if (_isStudioTourActive) {
      _finishStudioTour();
      return;
    }
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      _closeMobileLibrary();
      return;
    }
    if (isNarrow &&
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint) {
      if (_mobileInpaintKey.currentState?.dismissParamsOverlay() ?? false) {
        return;
      }
      _exitInpaintFromNarrow();
      return;
    }
    if (isNarrow && _isMobileComposerOpen) {
      _closeMobileComposer();
      return;
    }
    if (_chatCardKey.currentState?.dismissOverlayView() ?? false) return;
    if (_viewModel.board.isAnnotatingImage) {
      _viewModel.board.setAnnotatingImage(false);
      return;
    }
    if (_viewModel.workbench.isEditingCharacterPositions) {
      _viewModel.workbench.setEditingCharacterPositions(false);
      return;
    }
    if (_viewModel.canvas.isEditingWatermarkPosition) {
      _viewModel.canvas.setEditingWatermarkPosition(false);
      return;
    }
    if (isNarrow &&
        _mobilePageIndex == 0 &&
        _viewModel.layout.canvasHistoryOpen) {
      _viewModel.layout.setCanvasHistoryOpen(false);
      return;
    }
    if (isNarrow && _mobilePageIndex != 0) {
      _setMobilePage(0);
    }
  }
}
