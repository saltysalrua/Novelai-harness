import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_title_bar_trailing_controller.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/resizable_three_split_view.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/annotation_history_strip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameter_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_view.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_sidebar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_status_strip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_anchor.dart';

/// 桌面端 / 宽屏 (宽度 >= wideLayoutMinWidth)：经典三栏自适应工作台与无边框拖拽标题栏
class StudioWideLayout extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool isLibraryTab;
  final GlobalKey<AgentChatCardState> chatCardKey;
  final ValueChanged<StudioSidebarTab> onSidebarTabChanged;
  final VoidCallback onExitLibrary;
  final VoidCallback onEscape;
  final VoidCallback onChatOverlayViewChanged;
  final VoidCallback? onOpenApiKeySettings;
  final VoidCallback? onOpenCloudSyncSettings;

  const StudioWideLayout({
    super.key,
    required this.viewModel,
    required this.isLibraryTab,
    required this.chatCardKey,
    required this.onSidebarTabChanged,
    required this.onExitLibrary,
    required this.onEscape,
    required this.onChatOverlayViewChanged,
    this.onOpenApiKeySettings,
    this.onOpenCloudSyncSettings,
  });

  @override
  Widget build(BuildContext context) {
    final isLeftCollapsed = viewModel.layout.isLeftSidebarCollapsed;

    return Column(
      children: [
        // 顶部自定义 Notion 风格标题栏 (支持窗口拖拽、账号/后端状态胶囊与三键控制)
        if (!context.isMacPlatform)
          CustomTitleBar(
            trailing: StudioTourAnchor(
              id: StudioTourAnchorId.accountStatus,
              child: StudioStatusStrip(
                viewModel: viewModel,
                variant: StudioStatusStripVariant.titleBar,
                onOpenApiKeySettings: onOpenApiKeySettings,
              ),
            ),
            onCloseWindow: viewModel.closeWindow,
          )
        else
          _MacOsTitleBarTrailingBridge(
            viewModel: viewModel,
            onOpenApiKeySettings: onOpenApiKeySettings,
          ),

        // 主体区域：最左侧导航栏 + 主工作台/全屏词库覆盖视图
        // 进入设置页时随路由 secondaryAnimation 与设置侧栏/卡片同频退让和归位，顶栏保持静止。
        Expanded(
          child: StudioWideSecondaryTransition(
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
                  viewModel: viewModel,
                  activeTab: viewModel.layout.activeSidebarTab,
                  onToggleCollapse: viewModel.layout.toggleLeftSidebarCollapsed,
                  onTabChanged: onSidebarTabChanged,
                ),
              ),
            ),
            workspace: RepaintBoundary(
              child: AppPageStack(
                index: isLibraryTab ? 1 : 0,
                itemCount: 2,
                itemBuilder: (context, index) => index == 1
                    ? PromptLibraryView(
                        viewModel: viewModel,
                        onExpandSidebar: isLeftCollapsed
                            ? viewModel.layout.toggleLeftSidebarCollapsed
                            : null,
                        onSentToChat: onExitLibrary,
                        onClose: onExitLibrary,
                        onOpenCloudSyncSettings: onOpenCloudSyncSettings,
                      )
                    : ResizableThreeSplitView(
                        initialLeftWidth: viewModel.layout.splitLeftWidth,
                        initialRightWidth: viewModel.board.isAnnotatingImage
                            ? 110.0
                            : viewModel.layout.splitRightWidth,
                        minRightWidth: viewModel.board.isAnnotatingImage
                            ? 90.0
                            : 280.0,
                        maxRightWidth: viewModel.board.isAnnotatingImage
                            ? 160.0
                            : 560.0,
                        leftCollapsed: isLeftCollapsed,
                        onWidthsChanged: (left, right) {
                          if (!viewModel.board.isAnnotatingImage) {
                            viewModel.layout.updateSplitWidths(left, right);
                          }
                        },
                        leftChild: ParameterCard(
                          viewModel: viewModel,
                          activeTab: viewModel.layout.activeSidebarTab,
                        ),
                        centerChild: AppToastCenterAnchor(
                          active: !isLibraryTab,
                          child: ImageCanvasCard(viewModel: viewModel),
                        ),
                        rightChild: viewModel.board.isAnnotatingImage
                            ? AnnotationHistoryStrip(viewModel: viewModel)
                            : AgentChatCard(
                                key: chatCardKey,
                                viewModel: viewModel,
                                onEscape: onEscape,
                                onOverlayViewChanged: onChatOverlayViewChanged,
                              ),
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
class StudioWideSecondaryTransition extends StatefulWidget {
  final Widget sidebar;
  final Widget workspace;

  const StudioWideSecondaryTransition({
    super.key,
    required this.sidebar,
    required this.workspace,
  });

  @override
  State<StudioWideSecondaryTransition> createState() =>
      _StudioWideSecondaryTransitionState();
}

class _StudioWideSecondaryTransitionState
    extends State<StudioWideSecondaryTransition> {
  static const Interval _sidebarOpacityInterval = Interval(
    0.0,
    0.36,
    curve: AppMotionCurves.out,
  );
  static const Interval _sidebarDxInterval = Interval(
    0.0,
    0.45,
    curve: AppMotionCurves.out,
  );
  static const Interval _workspaceOpacityInterval = Interval(
    0.0,
    0.34,
    curve: AppMotionCurves.out,
  );
  static const Interval _workspaceDxInterval = Interval(
    0.0,
    0.50,
    curve: AppMotionCurves.out,
  );
  Animation<double>? _sourceAnimation;
  CurvedAnimation? _curvedAnimation;
  Animation<double> _sidebarOpacityAnimation = kAlwaysCompleteAnimation;
  Animation<double> _workspaceOpacityAnimation = kAlwaysCompleteAnimation;

  void _rebuildDerivedAnimations() {
    final curved = _curvedAnimation;
    if (curved == null) {
      _sidebarOpacityAnimation = kAlwaysCompleteAnimation;
      _workspaceOpacityAnimation = kAlwaysCompleteAnimation;
      return;
    }
    _sidebarOpacityAnimation = _SecondaryDerivedOpacityAnimation(
      parent: curved,
      interval: _sidebarOpacityInterval,
    );
    _workspaceOpacityAnimation = _SecondaryDerivedOpacityAnimation(
      parent: curved,
      interval: _workspaceOpacityInterval,
    );
  }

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
              curve: AppMotionCurves.routeMorph,
              reverseCurve: AppMotionCurves.routeMorphReverse,
            );
      _rebuildDerivedAnimations();
    }
  }

  @override
  void dispose() {
    _curvedAnimation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _curvedAnimation;
    final useStatic =
        AppMotion.shouldReduceMotion(context) || animation == null;
    final effectiveAnimation = useStatic
        ? kAlwaysDismissedAnimation
        : animation;
    final sidebarOpacity = useStatic
        ? kAlwaysCompleteAnimation
        : _sidebarOpacityAnimation;
    final workspaceOpacity = useStatic
        ? kAlwaysCompleteAnimation
        : _workspaceOpacityAnimation;

    return Row(
      children: [
        AnimatedBuilder(
          animation: effectiveAnimation,
          builder: (context, child) {
            final s = effectiveAnimation.value.clamp(0.0, 1.0);
            final sidebarDx = s == 0.0
                ? 0.0
                : -14.0 * _sidebarDxInterval.transform(s);
            return Transform.translate(
              offset: Offset(sidebarDx, 0),
              child: child,
            );
          },
          child: FadeTransition(opacity: sidebarOpacity, child: widget.sidebar),
        ),
        Expanded(
          child: AnimatedBuilder(
            animation: effectiveAnimation,
            builder: (context, child) {
              final s = effectiveAnimation.value.clamp(0.0, 1.0);
              final workspaceDx = s == 0.0
                  ? 0.0
                  : 24.0 * _workspaceDxInterval.transform(s);
              return Transform.translate(
                offset: Offset(workspaceDx, 0),
                child: child,
              );
            },
            child: FadeTransition(
              opacity: workspaceOpacity,
              child: widget.workspace,
            ),
          ),
        ),
      ],
    );
  }
}

/// macOS 宽屏标题栏状态胶囊同步桥
///
/// macOS 根级 [CustomTitleBar] 挂载在 [MaterialApp.builder] 中（位于 [StudioView] 之外），
/// 此桥接件在宽屏挂载期间通过 [AppTitleBarTrailingController] 注入状态胶囊，卸载时自动清理。
class _MacOsTitleBarTrailingBridge extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback? onOpenApiKeySettings;

  const _MacOsTitleBarTrailingBridge({
    required this.viewModel,
    this.onOpenApiKeySettings,
  });

  @override
  State<_MacOsTitleBarTrailingBridge> createState() =>
      _MacOsTitleBarTrailingBridgeState();
}

class _MacOsTitleBarTrailingBridgeState
    extends State<_MacOsTitleBarTrailingBridge> {
  WidgetBuilder? _registeredBuilder;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _publishTrailing();
  }

  @override
  void didUpdateWidget(covariant _MacOsTitleBarTrailingBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel) ||
        oldWidget.onOpenApiKeySettings != widget.onOpenApiKeySettings) {
      _publishTrailing();
    }
  }

  void _publishTrailing() {
    final vm = widget.viewModel;
    final onOpenSettings = widget.onOpenApiKeySettings;
    Widget builder(BuildContext _) => _disposed
        ? const SizedBox.shrink()
        : StudioStatusStrip(
            viewModel: vm,
            variant: StudioStatusStripVariant.titleBar,
            onOpenApiKeySettings: onOpenSettings,
          );
    _registeredBuilder = builder;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !identical(_registeredBuilder, builder)) return;
      AppTitleBarTrailingController.instance.setTrailing(builder);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    final previous = _registeredBuilder;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppTitleBarTrailingController.instance.clear(previous);
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _SecondaryDerivedOpacityAnimation extends Animation<double>
    with AnimationWithParentMixin<double> {
  @override
  final Animation<double> parent;
  final Interval interval;

  _SecondaryDerivedOpacityAnimation({
    required this.parent,
    required this.interval,
  });

  @override
  double get value => 1.0 - interval.transform(parent.value.clamp(0.0, 1.0));
}
