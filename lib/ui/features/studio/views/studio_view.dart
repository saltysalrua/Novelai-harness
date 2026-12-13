import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import '../../../../data/services/config_service.dart';
import '../../../../data/services/image_metadata_service.dart';
import '../../../../data/services/window_state_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_page_stack.dart';
import '../../../core/widgets/app_keep_alive_page.dart';
import '../../../core/widgets/app_nav_tile.dart';
import '../../../core/widgets/app_segmented_controls.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_transitions.dart';
import '../../../core/widgets/custom_title_bar.dart';
import '../../../core/widgets/resizable_split_view.dart';
import '../../../core/widgets/window_controls.dart';
import '../../settings/views/settings_dialog.dart';
import '../view_models/studio_view_model.dart';
import '../widgets/agent_chat_card.dart';
import '../widgets/annotation_history_strip.dart';
import '../widgets/cloud_sync_popover.dart';
import '../widgets/image_canvas_actions.dart';
import '../widgets/image_canvas_card.dart';
import '../widgets/notification_center_popover.dart';
import '../widgets/parameter_card.dart';
import '../widgets/prompt_library_view.dart';
import '../widgets/studio_shared.dart';
import '../widgets/studio_sidebar.dart';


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

class _StudioViewState extends State<StudioView> {
  late final StudioViewModel _viewModel;

  /// 进入全屏词库前的侧边栏页签 (用于退出词库时恢复)
  StudioSidebarTab _previousSidebarTab = StudioSidebarTab.parameters;

  /// 对话卡状态键：根级双击 ESC 时跨组件调起回溯视图
  final GlobalKey<AgentChatCardState> _chatCardKey =
      GlobalKey<AgentChatCardState>();

  /// 根级 ESC 首按时刻 (双击窗口判定)
  DateTime? _lastRootEscTime;

  /// 全局 Ctrl+V 粘贴动作弹窗防重入锁
  bool _isHandlingGlobalPaste = false;

  /// 手机/窄屏模式三卡片水平滑动控制器
  late final PageController _mobilePageController;
  int _mobilePageIndex = 0;

  /// 窄屏跨屏工作流状态追踪 (用于生成/定位编辑/修复/批注发送时的自动流转)
  bool _isNarrowViewport = false;
  bool _wasGenerating = false;
  bool _wasEditingPositions = false;
  bool _wasAnnotating = false;
  StudioSidebarTab? _lastObservedSidebarTab;
  int? _pageBeforePositionEdit;
  int? _pageBeforeInpaint;
  late Object _lastShellSig;
  int _outerBuildSeq = 0;
  int _cachedOuterBuildSeq = -1;
  bool? _cachedIsNarrow;
  Widget? _cachedLayoutBody;

  Object _computeShellSig() {
    final selected =
        _viewModel.canvas.selectedImage ??
        (_viewModel.canvas.gallery.isNotEmpty ? _viewModel.canvas.gallery.first : null);
    return (
      _viewModel.unreadNotificationCount,
      _viewModel.layout.activeSidebarTab,
      _viewModel.layout.isLeftSidebarCollapsed,
      _viewModel.board.isAnnotatingImage,
      _viewModel.workbench.isEditingCharacterPositions,
      _viewModel.canvas.isEditingWatermarkPosition,
      _viewModel.isGenerating,
      _viewModel.chat.isChatStreaming,
      _viewModel.inpaint.isExecutingInpaint || _viewModel.inpaint.isExecutingAiEdit,
      !_viewModel.isComfyUiMode &&
          _viewModel.workbench.hasActiveReferenceGuide,
      selected?.id,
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
    _lastShellSig = _computeShellSig();
    _viewModel.addListener(_onViewModelChanged);
    _viewModel.canvasMode.addListener(_onViewModelChanged);
    _viewModel.canvas.addListener(_onViewModelChanged);
    _viewModel.chat.addListener(_onViewModelChanged);
    WindowStateService.instance.beforeClose = _handleWindowBeforeClose;
    WindowStateService.instance.beforeDestroy = _handleWindowBeforeDestroy;
    StudioView.testViewModelHook = _viewModel;
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvents);
  }

  @override
  void dispose() {
    _viewModel.removeListener(_onViewModelChanged);
    _viewModel.canvasMode.removeListener(_onViewModelChanged);
    _viewModel.canvas.removeListener(_onViewModelChanged);
    _viewModel.chat.removeListener(_onViewModelChanged);
    _mobilePageController.dispose();
    if (WindowStateService.instance.beforeClose == _handleWindowBeforeClose) {
      WindowStateService.instance.beforeClose = null;
    }
    if (WindowStateService.instance.beforeDestroy ==
        _handleWindowBeforeDestroy) {
      WindowStateService.instance.beforeDestroy = null;
    }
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
                        ? _buildNarrowLayout(context, isLibraryTab: isLibraryTab)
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
                  onToggleCollapse: _viewModel.layout.toggleLeftSidebarCollapsed,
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

  /// 移动端 / 窄屏方案 A (宽度 < [StudioView.wideLayoutMinWidth])：
  /// 1. 底部 4 个一级主导航：[生图] (Page 0) / [画板] (Page 1) / [助手] (Page 2) / [词库] (Overlay)；
  /// 2. 顶部上下文子导航栏：在「生图」页承载 [参数 | 提示词 | 局部修复] 二级分段切换，
  ///    在画板/助手/词库页显示上下文标题与快捷操作，右侧常驻「设置」入口（及桌面窗口三键）；
  /// 3. 局部修复在 Page 0 内同屏整合蒙版画板 + 参数抽屉 + 生成坞，画板 Page 1 保持纯粹图像流；
  /// 4. 支持跨屏工作流自动流转（开始生图 → 画板、编辑位置 → 画板并自动返回、发送修复 → 局部修复、发送批注 → 助手）。
  Widget _buildNarrowLayout(
    BuildContext context, {
    required bool isLibraryTab,
  }) {
    final isEditingPositions =
        _viewModel.workbench.isEditingCharacterPositions ||
        _viewModel.canvas.isEditingWatermarkPosition;
    final lockHorizontalPageSwipe =
        _viewModel.board.isAnnotatingImage ||
        (isEditingPositions && _mobilePageIndex == 1) ||
        (_viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint &&
            _mobilePageIndex == 0);
    final selectedImage =
        _viewModel.canvas.selectedImage ??
        (_viewModel.canvas.gallery.isNotEmpty ? _viewModel.canvas.gallery.first : null);

    return SafeArea(
      top: true,
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部上下文子导航 + 常驻设置 (+ 桌面端窗口拖拽控制)
          _MobileTopBar(
            activeIndex: _mobilePageIndex,
            isLibraryTab: isLibraryTab,
            activeSidebarTab: _viewModel.layout.activeSidebarTab,
            isEditingPositions: isEditingPositions,
            isEditingWatermarkPosition: _viewModel.canvas.isEditingWatermarkPosition,
            isAnnotating: _viewModel.board.isAnnotatingImage,
            hasSelectedImage: selectedImage != null,
            hasActiveReference:
                !_viewModel.isComfyUiMode &&
                _viewModel.workbench.hasActiveReferenceGuide,
            unreadNotificationCount: _viewModel.unreadNotificationCount,
            cloudSyncNotifier: _viewModel.cloudSyncNotifier,
            isCloudSyncing: () => _viewModel.cloudSync.isSyncing,
            hasCloudSyncError: () =>
                _viewModel.cloudSync.lastSyncError != null &&
                _viewModel.cloudSync.lastSyncError!.isNotEmpty,
            hasCloudSyncConflicts: () =>
                _viewModel.cloudSync.hasPendingConflicts,
            onStudioTabSelected: (tab) {
              _viewModel.layout.setActiveSidebarTab(tab, expandSidebar: false);
            },
            onOpenNotifications: (anchorContext) =>
                NotificationCenterPopover.show(
                  anchorContext,
                  viewModel: _viewModel,
                ),
            onOpenCloudSync: () =>
                CloudSyncQuickDialog.show(context, viewModel: _viewModel),
            onOpenSettings: () => SettingsDialog.show(context, _viewModel),
            onReadImageMetadata: () =>
                pickAndInspectImageMetadata(context, _viewModel),
            onQuickInpaint: selectedImage == null
                ? null
                : () {
                    _viewModel.inpaint.sendImage(selectedImage);
                    _setMobilePage(0);
                  },
          ),

          // 中间核心区域：三卡片 PageView 始终保活，词库以覆盖层形式叠在其上。
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Visibility(
                  visible: !isLibraryTab,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  maintainInteractivity: false,
                  child: PageView(
                    controller: _mobilePageController,
                    physics: lockHorizontalPageSwipe
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),
                    onPageChanged: _onMobilePageChanged,
                    children: [
                      // Page 0: 生图工作台面板 (参数 / 提示词 / 同屏局部修复 + 底部生成坞)
                      AppKeepAlivePage(
                        active: !isLibraryTab && _mobilePageIndex == 0,
                        child: ParameterCard(
                          compact: true,
                          viewModel: _viewModel,
                          activeTab: _viewModel.layout.activeSidebarTab,
                          onExitInpaint: _exitInpaintFromNarrow,
                        ),
                      ),
                      // Page 1: 画板面板 (窄屏模式启用统一底栏与 ActionSheet)
                      AppKeepAlivePage(
                        active: !isLibraryTab && _mobilePageIndex == 1,
                        child: ImageCanvasCard(
                          compact: true,
                          viewModel: _viewModel,
                          onSentToInpaint: () => _setMobilePage(0),
                        ),
                      ),
                      // Page 2: AI 助手面板 (批注模式依然保活助手，不替换为桌面拖拽历史条)
                      AppKeepAlivePage(
                        active: !isLibraryTab && _mobilePageIndex == 2,
                        child: KeyedSubtree(
                          key: const ValueKey<String>('narrow_page_chat'),
                          child: AgentChatCard(
                            key: _chatCardKey,
                            compact: true,
                            viewModel: _viewModel,
                            onEscape: _handleGlobalEsc,
                            onOverlayViewChanged: _onChatOverlayViewChanged,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IgnorePointer(
                  ignoring: !isLibraryTab,
                  child: AppPanelReveal(
                    visible: isLibraryTab,
                    animateSize: false,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.medium,
                    enableBlur: false,
                    child: PromptLibraryView(
                      compact: true,
                      viewModel: _viewModel,
                      onSentToChat: () {
                        _viewModel.layout.setActiveSidebarTab(
                          _previousSidebarTab,
                          expandSidebar: false,
                        );
                        _setMobilePage(2);
                      },
                      onClose: () {
                        _viewModel.layout.setActiveSidebarTab(
                          _previousSidebarTab,
                          expandSidebar: false,
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 底部一级主导航栏：[生图] [画板] [助手] [词库]
          // 软键盘展开时让出底部快捷栏占用，不挤压输入与消息区；
          // 放在独立 Builder 内订阅 MediaQuery/Theme/Locale，避免被 _cachedLayoutBody 冻结。
          Builder(
            builder: (barContext) =>
                MediaQuery.viewInsetsOf(barContext).bottom == 0
                ? _buildMobileBottomBar(barContext, isLibraryTab: isLibraryTab)
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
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

    if (mounted && _isNarrowViewport) {
      // 1. 角色/水印位置编辑：自动前往 Page 1 画板，完成/取消后自动返回来源页
      if (!_wasEditingPositions && isEditingPositions) {
        _pageBeforePositionEdit = _mobilePageIndex;
        if (_mobilePageIndex != 1) {
          _setMobilePage(1);
        }
      } else if (_wasEditingPositions && !isEditingPositions) {
        final returnPage = _pageBeforePositionEdit;
        _pageBeforePositionEdit = null;
        if (returnPage != null && _mobilePageIndex == 1 && returnPage != 1) {
          _setMobilePage(returnPage);
        }
      }

      // 2. 由图片或批注触发「发送到修复」进入局部修复页签时，记录来源页并自动前往 Page 0 同屏工作台
      if (_lastObservedSidebarTab != null &&
          _lastObservedSidebarTab != StudioSidebarTab.library &&
          _lastObservedSidebarTab != StudioSidebarTab.inpaint &&
          currentTab == StudioSidebarTab.inpaint &&
          !isEditingPositions) {
        _pageBeforeInpaint = _mobilePageIndex;
        if (_mobilePageIndex != 0) {
          _setMobilePage(0);
        }
      } else if (_lastObservedSidebarTab == StudioSidebarTab.inpaint &&
          currentTab != StudioSidebarTab.inpaint &&
          currentTab != StudioSidebarTab.library) {
        _pageBeforeInpaint = null;
      }

      // 3. 在参数/提示词页开始生图时，自动切换到画板页观看去噪实时流
      if (!_wasGenerating &&
          isGenerating &&
          currentTab != StudioSidebarTab.inpaint &&
          _mobilePageIndex == 0) {
        _setMobilePage(1);
      }

      // 4. 进入批注模式自动切到画板页；发送批注到 AI 进入流式回复时自动切到助手页
      if (!_wasAnnotating && isAnnotating) {
        if (_mobilePageIndex != 1) {
          _setMobilePage(1);
        }
      } else if (_wasAnnotating &&
          !isAnnotating &&
          _viewModel.chat.isChatStreaming) {
        _setMobilePage(2);
      }
    }

    _wasGenerating = isGenerating;
    _wasEditingPositions = isEditingPositions;
    _wasAnnotating = isAnnotating;
    _lastObservedSidebarTab = currentTab;
  }

  /// 窄屏三卡片切换单一入口：先落状态再动画，保证底部高亮与当前页面永不脱节。
  void _setMobilePage(int index, {bool animate = true}) {
    if (index < 0 || index > 2) return;
    if (_mobilePageIndex != index) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _mobilePageIndex = index);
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

  /// 手势横滑翻页后的状态回写 (唯一由 PageView 反向同步索引的入口)
  void _onMobilePageChanged(int index) {
    if (_mobilePageIndex != index) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _mobilePageIndex = index);
    }
  }

  /// 切换底部一级主导航 (若处于词库覆盖层则先退出回到之前的创作子页签)
  void _selectMobilePrimaryTab(int index) {
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      _viewModel.layout.setActiveSidebarTab(_previousSidebarTab, expandSidebar: false);
    }
    _setMobilePage(index);
  }

  /// 窄屏下退出局部修复模式：切回修复前子页签，若由画板跳转而来则返回原页
  void _exitInpaintFromNarrow() {
    final returnPage = _pageBeforeInpaint;
    _pageBeforeInpaint = null;
    _viewModel.layout.exitInpaintMode(expandSidebar: false);
    if (_isNarrowViewport &&
        returnPage != null &&
        returnPage != 0 &&
        _mobilePageIndex == 0) {
      _setMobilePage(returnPage);
    }
  }

  /// 对话卡覆盖视图开合回写：canPop 判态在 build 中动态读取卡片 State，
  /// 这里只需触发一次重建让 [PopScope] 跟上新状态。
  /// 注意不能在宿主缓存布尔——批注模式会把 AgentChatCard 整体卸载，
  /// 缓存会滞留 true 导致系统返回键被死锁拦截。
  void _onChatOverlayViewChanged() {
    setState(() {});
  }

  /// 系统返回键是否存在可消费的层内动作 (与 [_handleSystemBack] 分支顺序严格一致)
  bool _hasSystemBackAction({required bool isNarrow}) {
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) return true;
    // 动态读取卡片当前 State：卡片被批注模式卸载后 currentState 为 null，
    // 判态自然归 false，不会吞掉返回键。
    if (_chatCardKey.currentState?.hasOverlayView ?? false) return true;
    if (_viewModel.board.isAnnotatingImage) return true;
    if (_viewModel.workbench.isEditingCharacterPositions) return true;
    if (_viewModel.canvas.isEditingWatermarkPosition) return true;
    if (isNarrow &&
        _mobilePageIndex == 0 &&
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint) {
      return true;
    }
    if (isNarrow && _mobilePageIndex != 0) return true;
    return false;
  }

  /// 系统返回键 (Android 物理键/侧滑手势) 单一处理入口：
  /// 词库覆盖层 → 对话卡覆盖视图 → 批注/定位编辑模式 → 窄屏修复模式 → 窄屏三卡片回到第 0 卡片；
  /// 以上均无命中时不动手，由 [PopScope] 的 canPop 交还系统。
  void _handleSystemBack({required bool isNarrow}) {
    if (_viewModel.layout.activeSidebarTab == StudioSidebarTab.library) {
      _viewModel.layout.setActiveSidebarTab(_previousSidebarTab, expandSidebar: false);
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
        _viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint) {
      _exitInpaintFromNarrow();
      return;
    }
    if (isNarrow && _mobilePageIndex != 0) {
      _setMobilePage(0);
    }
  }

  /// 移动端方案 A 一级底部主导航栏：生图 / 画板 / 助手 / 词库
  Widget _buildMobileBottomBar(
    BuildContext context, {
    required bool isLibraryTab,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      decoration: BoxDecoration(
        color: colors.cardBackground,
        border: Border(top: BorderSide(color: colors.borderDefault, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
          child: SizedBox(
            height: 46,
            child: AppSlidingSelectionBar(
              selectedIndex: isLibraryTab ? 3 : _mobilePageIndex.clamp(0, 2),
              expand: true,
              indicatorDecorationBuilder: (context, _) => BoxDecoration(
                color: colors.primaryTint,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.35),
                  width: 1.0,
                ),
              ),
              children: [
                // 1. 生图 (工作台参数/提示词/局部修复)
                _buildBottomBarItem(
                  context,
                  key: const Key('segmented_pill_0'),
                  icon: Icons.auto_awesome_outlined,
                  label: l10n.mobileTabStudio,
                  isSelected: !isLibraryTab && _mobilePageIndex == 0,
                  onTap: () => _selectMobilePrimaryTab(0),
                ),

                // 2. 画板 (图像流 / 位置编辑 / 自由批注画布)
                _buildBottomBarItem(
                  context,
                  key: const Key('segmented_pill_1'),
                  icon: Icons.palette_outlined,
                  label: l10n.mobileTabCanvas,
                  badgeText: _viewModel.isGenerating ? '●' : null,
                  isSelected: !isLibraryTab && _mobilePageIndex == 1,
                  onTap: () => _selectMobilePrimaryTab(1),
                ),

                // 3. 助手 (AI 对话与智能生图)
                _buildBottomBarItem(
                  context,
                  key: const Key('segmented_pill_2'),
                  icon: Icons.chat_bubble_outline_rounded,
                  label: l10n.mobileTabChat,
                  badgeText: _viewModel.chat.isChatStreaming ? '●' : null,
                  isSelected: !isLibraryTab && _mobilePageIndex == 2,
                  onTap: () => _selectMobilePrimaryTab(2),
                ),

                // 4. 词库 (提示词组合管理器覆盖层)
                _buildBottomBarItem(
                  context,
                  key: const Key('mobile_nav_library'),
                  icon: Icons.collections_bookmark_outlined,
                  label: l10n.tabLibrary,
                  isSelected: isLibraryTab,
                  onTap: () {
                    if (!isLibraryTab) {
                      _previousSidebarTab = _viewModel.layout.activeSidebarTab;
                      _viewModel.layout.setActiveSidebarTab(
                        StudioSidebarTab.library,
                        expandSidebar: false,
                      );
                    } else {
                      _viewModel.layout.setActiveSidebarTab(
                        _previousSidebarTab,
                        expandSidebar: false,
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBarItem(
    BuildContext context, {
    Key? key,
    required IconData icon,
    required String label,
    required bool isSelected,
    String? badgeText,
    required VoidCallback onTap,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: AppNavTile(
            key: key,
            title: label,
            icon: icon,
            isSelected: isSelected,
            activeBackgroundColor: Colors.transparent,
            activeBorderColor: Colors.transparent,
            margin: EdgeInsets.zero,
            enableSplash: false,
            onTap: onTap,
            axis: Axis.vertical,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          ),
        ),
        if (badgeText != null)
          Positioned(
            top: 4,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Center(
                  child: Transform.translate(
                    offset: const Offset(11, 0),
                    child: const StudioBadgePopDot(),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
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
            1.0 -
            const Interval(0.0, 0.36, curve: Curves.easeOut).transform(s);
        final sidebarDx =
            -14.0 *
            const Interval(0.0, 0.45, curve: Curves.easeOut).transform(s);
        final workspaceOpacity =
            1.0 -
            const Interval(0.0, 0.34, curve: Curves.easeOut).transform(s);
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

