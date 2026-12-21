import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:novelai_harness/core/harness/tools/ask_user_tool.dart';
import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/prompt_token_counter_service.dart';
import 'package:novelai_harness/data/services/window_state_service.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_keep_alive_page.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/resizable_split_view.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/annotation_history_strip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_overlays.dart';
import 'package:novelai_harness/ui/features/studio/widgets/cloud_sync_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/notification_center_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameter_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_view.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_sidebar.dart';

part 'studio_view_shortcuts.dart';
part 'studio_view_mobile_chrome.dart';

class StudioView extends StatefulWidget {
  const StudioView({super.key, this.initialConfig});

  /// 由 main() 预加载好的全局配置，透传给 ViewModel 避免冷启动重复反序列化。
  final AppConfig? initialConfig;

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
  static const String _agentPendingPromptBannerId = 'agent_pending_prompt';
  AgentQuestionPrompt? _lastNotifiedPrompt;
  VoidCallback? _dismissPendingPromptOverlayToast;
  late Object _lastShellSig;
  int _outerBuildSeq = 0;
  int _cachedOuterBuildSeq = -1;
  bool? _cachedIsNarrow;
  Widget? _cachedLayoutBody;

  Object _computeShellSig() {
    return (
      _viewModel.unreadNotificationCount,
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
    _viewModel.init();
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
    WindowStateService.instance.beforeClose = _handleWindowBeforeClose;
    WindowStateService.instance.beforeDestroy = _handleWindowBeforeDestroy;
    StudioView.testViewModelHook = _viewModel;
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvents);
  }

  @override
  void didHaveMemoryPressure() {
    PromptTokenCounterService.instance.evictAll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      PromptTokenCounterService.instance.evictAll();
    }
  }

  @override
  void dispose() {
    _dismissPendingPromptOverlayToast?.call();
    _dismissPendingPromptOverlayToast = null;
    _viewModel.removeListener(_onViewModelChanged);
    _viewModel.layout.removeListener(_onViewModelChanged);
    _viewModel.canvasMode.removeListener(_onViewModelChanged);
    _viewModel.canvas.removeListener(_onViewModelChanged);
    _viewModel.chat.removeListener(_onViewModelChanged);
    _mobilePageController.dispose();
    _mobilePageIndexNotifier.dispose();
    if (WindowStateService.instance.beforeClose == _handleWindowBeforeClose) {
      WindowStateService.instance.beforeClose = null;
    }
    if (WindowStateService.instance.beforeDestroy ==
        _handleWindowBeforeDestroy) {
      WindowStateService.instance.beforeDestroy = null;
    }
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
            _isNarrowViewport = isNarrow;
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
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    isNarrow
                        ? _buildNarrowLayout(
                            context,
                            isLibraryTab: isLibraryTab,
                          )
                        : _buildWideLayout(context, isLibraryTab: isLibraryTab),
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
                  ],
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
    final isLeftCollapsed = _viewModel.layout.isLeftSidebarCollapsed;

    return Column(
      children: [
        // 顶部自定义 Notion 风格标题栏 (支持窗口拖拽与三键控制)
        if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS)
          const CustomTitleBar(),

        // 主体区域：最左侧导航栏 + 主工作台/全屏词库覆盖视图
        // 进入设置页时随路由 secondaryAnimation 与设置侧栏/卡片同频退让和归位，顶栏保持静止。
        Expanded(
          child: _StudioWideSecondaryTransition(
            sidebar: AppPanelReveal(
              visible: !isLeftCollapsed,
              axis: Axis.horizontal,
              alignment: Alignment.centerRight,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.fast,
              slideOffset: 0.0,
              enableBlur: false,
              maintainState: true,
              child: RepaintBoundary(
                child: StudioSidebar(
                  viewModel: _viewModel,
                  activeTab: _viewModel.layout.activeSidebarTab,
                  onToggleCollapse:
                      _viewModel.layout.toggleLeftSidebarCollapsed,
                  onTabChanged: (tab) {
                    FocusManager.instance.primaryFocus?.unfocus();
                    if (tab == StudioSidebarTab.library) {
                      if (_viewModel.layout.activeSidebarTab ==
                          StudioSidebarTab.library) {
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
                ),
              ),
            ),
            workspace: AppPageStack(
              index: isLibraryTab ? 1 : 0,
              itemCount: 2,
              itemBuilder: (context, index) => index == 1
                  ? PromptLibraryView(
                      viewModel: _viewModel,
                      onExpandSidebar: isLeftCollapsed
                          ? _viewModel.layout.toggleLeftSidebarCollapsed
                          : null,
                      onSentToChat: () {
                        _viewModel.layout.setActiveSidebarTab(
                          _previousSidebarTab,
                          expandSidebar: false,
                        );
                      },
                      onClose: () {
                        _viewModel.layout.setActiveSidebarTab(
                          _previousSidebarTab,
                          expandSidebar: false,
                        );
                      },
                    )
                  : ResizableThreeSplitView(
                      initialLeftWidth: _viewModel.layout.splitLeftWidth,
                      initialRightWidth: _viewModel.board.isAnnotatingImage
                          ? 110.0
                          : _viewModel.layout.splitRightWidth,
                      minRightWidth: _viewModel.board.isAnnotatingImage
                          ? 90.0
                          : 280.0,
                      maxRightWidth: _viewModel.board.isAnnotatingImage
                          ? 160.0
                          : 560.0,
                      leftCollapsed: isLeftCollapsed,
                      onWidthsChanged: (left, right) {
                        if (!_viewModel.board.isAnnotatingImage) {
                          _viewModel.layout.updateSplitWidths(left, right);
                        }
                      },
                      leftChild: ParameterCard(
                        viewModel: _viewModel,
                        activeTab: _viewModel.layout.activeSidebarTab,
                      ),
                      centerChild: ImageCanvasCard(viewModel: _viewModel),
                      rightChild: _viewModel.board.isAnnotatingImage
                          ? AnnotationHistoryStrip(viewModel: _viewModel)
                          : AgentChatCard(
                              key: _chatCardKey,
                              viewModel: _viewModel,
                              onEscape: _handleGlobalEsc,
                              onOverlayViewChanged: _onChatOverlayViewChanged,
                            ),
                    ),
            ),
          ),
        ),
      ],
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
    final isEditingPositions =
        _viewModel.workbench.isEditingCharacterPositions ||
        _viewModel.canvas.isEditingWatermarkPosition;
    final isAnnotating = _viewModel.board.isAnnotatingImage;
    final isInpaintOverlay =
        !isLibraryTab &&
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint &&
        !isEditingPositions;
    final showComposerOverlay =
        !isLibraryTab && !isInpaintOverlay && _isMobileComposerOpen;
    final hasAnyFullOverlay =
        isLibraryTab || isInpaintOverlay || showComposerOverlay;
    final isMobileHistoryOpen =
        _mobilePageIndex == 0 && _viewModel.layout.canvasHistoryOpen;
    final isChatOverlayOpen =
        _mobilePageIndex == 1 &&
        (_chatCardKey.currentState?.hasOverlayView ?? false);
    final lockHorizontalPageSwipe =
        hasAnyFullOverlay ||
        isAnnotating ||
        isMobileHistoryOpen ||
        isChatOverlayOpen ||
        (_isChatTextSelected && _mobilePageIndex == 1) ||
        (isEditingPositions && _mobilePageIndex == 0);
    final showStageChrome =
        !isAnnotating &&
        !isEditingPositions &&
        !isMobileHistoryOpen &&
        !isChatOverlayOpen;

    final showDesktopTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Windows/Linux 窄屏桌面窗口统一复用 CustomTitleBar，背景色随双舞台/覆盖层实时无缝融合；
        // Android/iOS/macOS 零占用，保持移动端 100% 全出血。
        if (showDesktopTitleBar)
          AnimatedBuilder(
            animation: _mobilePageController,
            builder: (context, _) {
              final colors = context.colors;
              final Color bgColor;
              if (hasAnyFullOverlay) {
                bgColor = colors.canvasBackground;
              } else {
                final page = _mobilePageController.positions.length == 1
                    ? (_mobilePageController.page ??
                          _mobilePageIndex.toDouble())
                    : _mobilePageIndex.toDouble();
                bgColor = Color.lerp(
                  colors.canvasBackground,
                  colors.cardBackground,
                  page.clamp(0.0, 1.0),
                )!;
              }
              return CustomTitleBar(backgroundColor: bgColor);
            },
          ),

        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. 底层双舞台全出血 PageView (Stage A 画布瀑布流 ↔ Stage B AI 助手)
              Visibility(
                visible: !hasAnyFullOverlay,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                maintainInteractivity: false,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollEndNotification &&
                        notification.depth == 0) {
                      final settled = _mobilePageController.page?.round() ?? 0;
                      _onMobilePageSettled(settled);
                    }
                    return false;
                  },
                  child: PageView(
                    controller: _mobilePageController,
                    onPageChanged: _onMobilePageSettled,
                    physics: lockHorizontalPageSwipe
                        ? const NeverScrollableScrollPhysics()
                        : const BouncingScrollPhysics(
                            parent: PageScrollPhysics(),
                          ),
                    children: [
                      // Stage A (Page 0): 全出血画布瀑布流 + 顶部无背景毛玻璃胶囊
                      // 顶部悬浮胶囊通过 topOverlay 注入画布内层，保证历史抽屉展开时层级在其之上且自动让路。
                      RepaintBoundary(
                        child: AppKeepAlivePage(
                          active: !hasAnyFullOverlay,
                          pageIndexListenable: _mobilePageIndexNotifier,
                          pageIndex: 0,
                          child: ImageCanvasCard(
                            compact: true,
                            viewModel: _viewModel,
                            onSentToInpaint: () =>
                                _openMobileInpaintFromStage(),
                            activeComposerTab: _mobileComposerTab,
                            onOpenComposer: (tab) =>
                                _openMobileComposer(tab: tab),
                            topOverlay: SafeArea(
                              bottom: false,
                              child: _MobileStageATopBar(
                                viewModel: _viewModel,
                                unreadNotificationCount:
                                    _viewModel.unreadNotificationCount,
                                onOpenLibrary: _openMobileLibrary,
                                onOpenNotifications: (anchorContext) =>
                                    NotificationCenterPopover.show(
                                      anchorContext,
                                      viewModel: _viewModel,
                                    ),
                                onOpenCloudSync: () =>
                                    CloudSyncQuickDialog.show(
                                      context,
                                      viewModel: _viewModel,
                                    ),
                                onOpenSettings: () =>
                                    SettingsDialog.show(context, _viewModel),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Stage B (Page 1): 全出血 AI 助手
                      RepaintBoundary(
                        child: AppKeepAlivePage(
                          active: !hasAnyFullOverlay,
                          pageIndexListenable: _mobilePageIndexNotifier,
                          pageIndex: 1,
                          child: KeyedSubtree(
                            key: const ValueKey<String>('narrow_page_chat'),
                            child: AgentChatCard(
                              key: _chatCardKey,
                              compact: true,
                              viewModel: _viewModel,
                              onEscape: _handleGlobalEsc,
                              onOverlayViewChanged: _onChatOverlayViewChanged,
                              onSelectionActiveChanged: (active) {
                                if (_isChatTextSelected == active) return;
                                setState(() => _isChatTextSelected = active);
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. 底部双圆点舞台指示器 (软键盘展开/批注/覆盖层时自动让出)
              if (!hasAnyFullOverlay && showStageChrome)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Builder(
                    builder: (dotContext) {
                      if (MediaQuery.viewInsetsOf(dotContext).bottom > 0) {
                        return const SizedBox.shrink();
                      }
                      return SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Center(
                            child: _MobileStageIndicator(
                              controller: _mobilePageController,
                              pageIndexListenable: _mobilePageIndexNotifier,
                              isGenerating: _viewModel.isGenerating,
                              isChatStreaming: _viewModel.chat.isChatStreaming,
                              hasPendingAgentPrompt:
                                  _viewModel.chat.activeQuestionPrompt != null,
                              onSelectStage: _setMobilePage,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // 3. 覆盖层 A：移动端全屏创作页 (首次打开后永久保活，保留提示词/参数/参考滚动与输入)
              if (_hasMountedMobileComposer)
                IgnorePointer(
                  ignoring: !showComposerOverlay,
                  child: AppPanelReveal(
                    visible: showComposerOverlay,
                    animateSize: false,
                    maintainState: true,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.medium,
                    enableBlur: false,
                    child: ColoredBox(
                      color: context.colors.canvasBackground,
                      child: SafeArea(
                        bottom: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _MobileComposerHeader(
                              activeTab: _mobileComposerTab,
                              hasActiveReference:
                                  !_viewModel.isComfyUiMode &&
                                  _viewModel.workbench.hasActiveReferenceGuide,
                              onTabChanged: (tab) {
                                setState(() => _mobileComposerTab = tab);
                                _viewModel.layout.setActiveSidebarTab(
                                  tab,
                                  expandSidebar: false,
                                );
                              },
                              onBack: _closeMobileComposer,
                            ),
                            Expanded(
                              child: ParameterCard(
                                compact: true,
                                viewModel: _viewModel,
                                activeTab: _mobileComposerTab,
                                onExitInpaint: _exitInpaintFromNarrow,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // 4. 覆盖层 B：独立局部修复沉浸页 (全出血画板 + 悬浮毛玻璃工具坞 + 浮层参数抽屉)
              IgnorePointer(
                ignoring: !isInpaintOverlay,
                child: AppPanelReveal(
                  visible: isInpaintOverlay,
                  animateSize: false,
                  maintainState: isInpaintOverlay,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.medium,
                  enableBlur: false,
                  child: ColoredBox(
                    key: const ValueKey('mobile_inpaint_overlay'),
                    color: context.colors.canvasBackground,
                    child: MobileUnifiedInpaintWorkspace(
                      key: _mobileInpaintKey,
                      viewModel: _viewModel,
                      onExitInpaint: _exitInpaintFromNarrow,
                    ),
                  ),
                ),
              ),

              // 5. 覆盖层 C：全屏词库管理器 (独立返回栏 + 紧凑词库画廊)
              IgnorePointer(
                ignoring: !isLibraryTab,
                child: AppPanelReveal(
                  visible: isLibraryTab,
                  animateSize: false,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.medium,
                  enableBlur: false,
                  child: ColoredBox(
                    color: context.colors.canvasBackground,
                    child: SafeArea(
                      bottom: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _MobileLibraryOverlayHeader(
                            onBack: _closeMobileLibrary,
                            onOpenSettings: () =>
                                SettingsDialog.show(context, _viewModel),
                          ),
                          Expanded(
                            child: PromptLibraryView(
                              compact: true,
                              viewModel: _viewModel,
                              onSentToChat: () {
                                _closeMobileLibrary();
                                if (_isMobileComposerOpen) {
                                  setState(() => _isMobileComposerOpen = false);
                                }
                                _setMobilePage(1);
                              },
                              onClose: _closeMobileLibrary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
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

  void _dismissPendingPromptNotice() {
    _viewModel.bannerController.dismiss(_agentPendingPromptBannerId);
    _dismissPendingPromptOverlayToast?.call();
    _dismissPendingPromptOverlayToast = null;
  }

  /// Agent 触发暂停交互（ask_user / 点数消耗确认）时：
  /// 若用户不在 Agent 页，推送带一键直达操作的通知横幅；回到 Agent 页或完成交互后自动收起。
  void _syncPendingPromptNotice() {
    final activePrompt = _viewModel.chat.activeQuestionPrompt;
    if (activePrompt == null) {
      _lastNotifiedPrompt = null;
      _dismissPendingPromptNotice();
      return;
    }

    if (_isViewingAgentPage) {
      _dismissPendingPromptNotice();
      return;
    }

    if (identical(activePrompt, _lastNotifiedPrompt)) return;
    _lastNotifiedPrompt = activePrompt;
    if (!mounted) return;

    final l10n = context.l10n;
    final firstQuestion = activePrompt.questions.isNotEmpty
        ? activePrompt.questions.first
        : null;
    final headerText = firstQuestion?.header ?? '';
    final isPayment =
        activePrompt.isPayment ||
        headerText.contains('点数') ||
        headerText.contains('付费') ||
        headerText.toLowerCase().contains('anlas');
    final title = isPayment
        ? l10n.askCardNoticePaymentTitle
        : l10n.askCardNoticeQuestionTitle;
    final message = firstQuestion?.question.trim().isNotEmpty == true
        ? firstQuestion!.question.trim()
        : (headerText.isNotEmpty ? headerText : l10n.askCardDefaultHeader);
    final tone = isPayment ? AppToastTone.warning : AppToastTone.info;
    final icon = isPayment
        ? Icons.monetization_on_outlined
        : Icons.help_outline_rounded;

    if (isPayment) {
      AppHaptics.medium();
    } else {
      AppHaptics.light();
    }

    // 若当前顶部覆盖着设置弹窗等模态路由，直接在根 Overlay 弹出顶层提示，
    // 避免用户关闭弹窗回到宽屏三栏时底层残留多余横幅；否则推送工作台右上角常驻横幅。
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      _dismissPendingPromptOverlayToast?.call();
      _dismissPendingPromptOverlayToast = showAppToast(
        context,
        title: title,
        message: message,
        tone: tone,
        icon: icon,
        duration: const Duration(seconds: 8),
        actionLabel: l10n.askCardNoticeAction,
        onAction: _navigateToAgentQuestion,
        alignment: Alignment.topCenter,
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      );
      return;
    }

    _viewModel.bannerController.push(
      id: _agentPendingPromptBannerId,
      title: title,
      message: message,
      tone: tone,
      icon: icon,
      actionLabel: l10n.askCardNoticeAction,
      onAction: _navigateToAgentQuestion,
      autoDismiss: null,
    );
  }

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

/// 宽屏主工作台响应次级路由 (`SettingsDialog`) 的同构联动壳：
/// 仅在设置页覆盖/退出过渡帧中把主界面左侧窄轨向左轻收、右侧工作台向右顺势退让，
/// 静止态 (`secondaryAnimation == 0`) 零图层与零重建开销。
class _StudioWideSecondaryTransition extends StatefulWidget {
  final Widget sidebar;
  final Widget workspace;

  const _StudioWideSecondaryTransition({
    required this.sidebar,
    required this.workspace,
  });

  @override
  State<_StudioWideSecondaryTransition> createState() =>
      _StudioWideSecondaryTransitionState();
}

class _StudioWideSecondaryTransitionState
    extends State<_StudioWideSecondaryTransition> {
  static const Curve _morphCurve = Cubic(0.32, 0.72, 0.0, 1.0);

  Animation<double>? _sourceAnimation;
  CurvedAnimation? _curvedAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(next, _sourceAnimation)) {
      _curvedAnimation?.dispose();
      _sourceAnimation = next;
      _curvedAnimation = next == null
          ? null
          : CurvedAnimation(
              parent: next,
              curve: _morphCurve,
              reverseCurve: _morphCurve.flipped,
            );
    }
  }

  @override
  void dispose() {
    _curvedAnimation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _curvedAnimation ?? kAlwaysDismissedAnimation;
    final reduceMotion = AppMotion.shouldReduceMotion(context);

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final s = reduceMotion ? 0.0 : animation.value.clamp(0.0, 1.0);
        final sidebarOpacity =
            1.0 - const Interval(0.0, 0.36, curve: Curves.easeOut).transform(s);
        final sidebarDx =
            -14.0 *
            const Interval(0.0, 0.45, curve: Curves.easeOut).transform(s);
        final workspaceOpacity =
            1.0 - const Interval(0.0, 0.34, curve: Curves.easeOut).transform(s);
        final workspaceDx =
            24.0 *
            const Interval(0.0, 0.50, curve: Curves.easeOut).transform(s);

        return Row(
          children: [
            Opacity(
              opacity: sidebarOpacity,
              child: Transform.translate(
                offset: Offset(sidebarDx, 0),
                child: widget.sidebar,
              ),
            ),
            Expanded(
              child: Opacity(
                opacity: workspaceOpacity,
                child: Transform.translate(
                  offset: Offset(workspaceDx, 0),
                  child: widget.workspace,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
