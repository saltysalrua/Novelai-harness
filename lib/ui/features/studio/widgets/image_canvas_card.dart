import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_drop_target_overlay.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_history_sidebar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_overlays.dart';
import 'package:novelai_harness/ui/features/studio/widgets/character_position_canvas_view.dart';
import 'package:novelai_harness/ui/features/studio/widgets/freeform_annotation_board.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_stream_view.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint_canvas_overlay.dart';

/// 中间画板卡片：垂直图像流 + 可收起历史侧边栏 + 浮动徽章/横幅 + 角色位置交互画板 + 外部图片拖拽与粘贴导入
class ImageCanvasCard extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;
  final VoidCallback? onSentToInpaint;
  final StudioSidebarTab activeComposerTab;
  final ValueChanged<StudioSidebarTab?>? onOpenComposer;

  /// 可选顶部悬浮控制栏 (如移动端 Stage A 顶部毛玻璃胶囊)：
  /// 渲染于画布流之上、右侧历史抽屉之下，并在批注/定位/历史抽屉展开时自动让路。
  final Widget? topOverlay;

  const ImageCanvasCard({
    super.key,
    required this.viewModel,
    this.compact = false,
    this.onSentToInpaint,
    this.activeComposerTab = StudioSidebarTab.prompts,
    this.onOpenComposer,
    this.topOverlay,
  });

  @override
  State<ImageCanvasCard> createState() => _ImageCanvasCardState();
}

class _ImageCanvasCardState extends State<ImageCanvasCard>
    with TickerProviderStateMixin {
  static const double _historyTrayWidth = 276.0;
  static const double _historyTrayMaxHeight = 540.0;
  static const double _buttonRevealThreshold = 0.45;

  bool _isHistoryOpen = false;
  bool _lastVmHistoryOpen = false;
  bool _isDraggingOver = false;
  bool _reduceMotion = false;
  bool _tickerEnabled = true;
  bool _targetShowSidebar = false;

  static final Listenable _emptyListenable = Listenable.merge(const []);
  late Listenable _cardListenable;

  late final CanvasStreamController _stream = CanvasStreamController();
  final BackdropKey _backdropKey = BackdropKey();
  final AppFloatingDockMotionController _blurMotionController =
      AppFloatingDockMotionController();
  late final AnimationController _historyController;
  late final AnimationController _buttonController;
  late final AnimationController _collapsedDockController;
  late final CurvedAnimation _historyOpacityCurve;
  late final CurvedAnimation _buttonCurve;
  late final CurvedAnimation _collapsedDockCurve;
  late final Listenable _buttonRevealListenable;

  @override
  void initState() {
    super.initState();
    _isHistoryOpen = widget.viewModel.layout.canvasHistoryOpen;
    _lastVmHistoryOpen = _isHistoryOpen;
    final initial = _computeHistoryStates();
    final initialCollapsedDock =
        !widget.compact && widget.viewModel.layout.isLeftSidebarCollapsed;
    _targetShowSidebar = initial.showSidebar;

    _historyController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.dropdownOpen,
      reverseDuration: AppMotionDurations.dropdownClose,
      value: initial.showSidebar ? 1.0 : 0.0,
    )..addListener(_onHistoryControllerChanged);

    _buttonController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.scrollGlide,
      reverseDuration: AppMotionDurations.compactButtonHide,
      value: initial.showButton ? 1.0 : 0.0,
    );

    _collapsedDockController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      reverseDuration: AppMotionDurations.compactButtonHide,
      value: initialCollapsedDock ? 1.0 : 0.0,
    );

    _historyOpacityCurve = CurvedAnimation(
      parent: _historyController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.closeEase.flipped,
    );
    _buttonCurve = CurvedAnimation(
      parent: _buttonController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.closeEase,
    );
    _buttonRevealListenable = Listenable.merge([
      _buttonController,
      _historyController,
    ]);
    // 收起左侧栏时前 45% 暂缓挂载毛玻璃浮条，避免与主滑动帧争抢 BackdropFilter 合成；
    // 展开左侧栏时 90ms 急速淡出让路。
    _collapsedDockCurve = CurvedAnimation(
      parent: _collapsedDockController,
      curve: const Interval(0.45, 1.0, curve: AppMotionCurves.smoothOut),
      reverseCurve: AppMotionCurves.closeEase.flipped,
    );

    _cardListenable = Listenable.merge([
      widget.viewModel,
      widget.viewModel.layout,
      widget.viewModel.canvas,
    ]);
    widget.viewModel.addListener(_onViewModelChanged);
    widget.viewModel.layout.addListener(_onViewModelChanged);
    widget.viewModel.canvas.addListener(_onViewModelChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (_reduceMotion || !_tickerEnabled) {
      _syncAnimations(immediate: true);
    }
  }

  @override
  void didUpdateWidget(covariant ImageCanvasCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.removeListener(_onViewModelChanged);
      oldWidget.viewModel.layout.removeListener(_onViewModelChanged);
      oldWidget.viewModel.canvas.removeListener(_onViewModelChanged);
      widget.viewModel.addListener(_onViewModelChanged);
      widget.viewModel.layout.addListener(_onViewModelChanged);
      widget.viewModel.canvas.addListener(_onViewModelChanged);
      _cardListenable = Listenable.merge([
        widget.viewModel,
        widget.viewModel.layout,
        widget.viewModel.canvas,
      ]);
    }
    if (_lastVmHistoryOpen != widget.viewModel.layout.canvasHistoryOpen) {
      _lastVmHistoryOpen = widget.viewModel.layout.canvasHistoryOpen;
      _isHistoryOpen = _lastVmHistoryOpen;
    }
    if (oldWidget.viewModel != widget.viewModel ||
        oldWidget.compact != widget.compact) {
      _syncAnimations();
    }
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_onViewModelChanged);
    widget.viewModel.layout.removeListener(_onViewModelChanged);
    widget.viewModel.canvas.removeListener(_onViewModelChanged);
    _historyController.removeListener(_onHistoryControllerChanged);
    _historyOpacityCurve.dispose();
    _buttonCurve.dispose();
    _collapsedDockCurve.dispose();
    _historyController.dispose();
    _buttonController.dispose();
    _collapsedDockController.dispose();
    _blurMotionController.dispose();
    _stream.dispose();
    super.dispose();
  }

  bool _handleOverlayScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != null &&
        notification.scrollDelta != 0) {
      _blurMotionController.pulseMotion();
    }
    return false;
  }

  ({bool showSidebar, bool showButton}) _computeHistoryStates() {
    final viewModel = widget.viewModel;
    final isEditingPositions =
        viewModel.workbench.isEditingCharacterPositions ||
        viewModel.canvas.isEditingWatermarkPosition;
    final isAnnotating = viewModel.board.isAnnotatingImage;
    final isInpaintTab =
        !widget.compact &&
        viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint &&
        !isEditingPositions;
    final hasCompactHistory =
        !widget.compact || viewModel.canvas.gallery.length > 1;
    // 移动端传入顶栏悬浮胶囊 (topOverlay) 时，历史入口已合并进右上胶囊，不再单独渲染第二行圆钮
    final usesInlineTopHistory = widget.compact && widget.topOverlay != null;
    return (
      showSidebar:
          _isHistoryOpen &&
          !isEditingPositions &&
          !isAnnotating &&
          !isInpaintTab,
      showButton:
          !usesInlineTopHistory &&
          hasCompactHistory &&
          !_isHistoryOpen &&
          !isEditingPositions &&
          !isAnnotating &&
          !isInpaintTab,
    );
  }

  void _onViewModelChanged() {
    if (!mounted) return;
    if (_lastVmHistoryOpen != widget.viewModel.layout.canvasHistoryOpen) {
      _lastVmHistoryOpen = widget.viewModel.layout.canvasHistoryOpen;
      _isHistoryOpen = _lastVmHistoryOpen;
    }
    _syncAnimations();
  }

  void _onHistoryControllerChanged() {
    if (!mounted || _targetShowSidebar) return;
    if (_historyController.value <= _buttonRevealThreshold) {
      _syncButtonAnimation();
    }
  }

  void _syncAnimations({bool immediate = false}) {
    final states = _computeHistoryStates();
    final showCollapsedDock =
        !widget.compact && widget.viewModel.layout.isLeftSidebarCollapsed;
    _targetShowSidebar = states.showSidebar;

    if (immediate || _reduceMotion || !_tickerEnabled) {
      final targetHistoryValue = states.showSidebar ? 1.0 : 0.0;
      if (_historyController.value != targetHistoryValue) {
        _historyController.value = targetHistoryValue;
      }
      final targetDockValue = showCollapsedDock ? 1.0 : 0.0;
      if (_collapsedDockController.value != targetDockValue) {
        _collapsedDockController.value = targetDockValue;
      }
      _syncButtonAnimation(immediate: true, states: states);
      return;
    }

    if (states.showSidebar) {
      if (_historyController.status != AnimationStatus.forward &&
          _historyController.status != AnimationStatus.completed) {
        _historyController.forward();
      }
    } else {
      if (_historyController.status != AnimationStatus.reverse &&
          _historyController.status != AnimationStatus.dismissed) {
        _historyController.reverse();
      }
    }

    if (showCollapsedDock) {
      if (_collapsedDockController.status != AnimationStatus.forward &&
          _collapsedDockController.status != AnimationStatus.completed) {
        _collapsedDockController.forward();
      }
    } else {
      if (_collapsedDockController.status != AnimationStatus.reverse &&
          _collapsedDockController.status != AnimationStatus.dismissed) {
        _collapsedDockController.reverse();
      }
    }

    _syncButtonAnimation(states: states);
  }

  void _syncButtonAnimation({
    bool immediate = false,
    ({bool showSidebar, bool showButton})? states,
  }) {
    final resolvedStates = states ?? _computeHistoryStates();
    final canRevealButton =
        resolvedStates.showButton &&
        (_reduceMotion ||
            !_tickerEnabled ||
            _historyController.value <= _buttonRevealThreshold);

    if (immediate || _reduceMotion || !_tickerEnabled) {
      final targetButtonValue = resolvedStates.showButton ? 1.0 : 0.0;
      if (_buttonController.value != targetButtonValue) {
        _buttonController.value = targetButtonValue;
      }
      return;
    }

    if (canRevealButton) {
      if (_buttonController.status != AnimationStatus.forward &&
          _buttonController.status != AnimationStatus.completed) {
        _buttonController.forward();
      }
    } else {
      if (_buttonController.status != AnimationStatus.reverse &&
          _buttonController.status != AnimationStatus.dismissed) {
        _buttonController.reverse();
      }
    }
  }

  void _setHistoryOpen(bool isOpen) {
    Tooltip.dismissAllToolTips();
    if (_isHistoryOpen != isOpen) {
      setState(() => _isHistoryOpen = isOpen);
    }
    _lastVmHistoryOpen = isOpen;
    widget.viewModel.layout.setCanvasHistoryOpen(isOpen);
    _syncAnimations();
  }

  void _viewLatest() {
    widget.viewModel.canvas.selectLatestImage();
    _stream.scrollToTop();
  }

  /// 外部图片拖入画板：弹出导入动作选择弹窗，允许选择读取元数据、
  /// 设为图生图、用于局部修复、设为精准参考、设为 Vibe Transfer 或导入大画布。
  Future<void> _inspectOrImportImage(Uint8List bytes, String fileName) async {
    if (!mounted) return;
    await promptAndHandleImportedImage(
      context,
      widget.viewModel,
      imageBytes: bytes,
      fileName: fileName,
      dialogTitle: context.l10n.importImageDialogTitle,
      onSwitchToStudioPanel: () {
        final tab = widget.viewModel.layout.activeSidebarTab;
        if (tab == StudioSidebarTab.inpaint) {
          widget.onSentToInpaint?.call();
        } else if (tab == StudioSidebarTab.prompts ||
            tab == StudioSidebarTab.parameters ||
            tab == StudioSidebarTab.reference) {
          widget.onOpenComposer?.call(tab);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TickerMode.valuesOf(context).enabled
          ? _cardListenable
          : _emptyListenable,
      builder: (context, _) {
        final viewModel = widget.viewModel;
        if (_lastVmHistoryOpen != viewModel.layout.canvasHistoryOpen) {
          _lastVmHistoryOpen = viewModel.layout.canvasHistoryOpen;
          _isHistoryOpen = _lastVmHistoryOpen;
        }
        final gallery = viewModel.canvas.gallery;
        final isGenerating = viewModel.isGenerating;
        final isEditingPositions =
            viewModel.workbench.isEditingCharacterPositions ||
            viewModel.canvas.isEditingWatermarkPosition;
        final isAnnotating = viewModel.board.isAnnotatingImage;
        final isInpaintTab =
            !widget.compact &&
            viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint &&
            !isEditingPositions;
        final selectedImage =
            viewModel.canvas.selectedImage ??
            (gallery.isNotEmpty ? gallery.first : null);

        final showEmptyState =
            gallery.isEmpty &&
            !isGenerating &&
            !isEditingPositions &&
            !isAnnotating;

        final states = _computeHistoryStates();
        final showButton = states.showButton;

        final canAcceptDrop =
            (ModalRoute.of(context)?.isCurrent ?? true) &&
            TickerMode.valuesOf(context).enabled;
        final mediaPadding = MediaQuery.paddingOf(context);
        final compactTopReserve = mediaPadding.top + 60.0;
        final compactTrayTop = widget.topOverlay != null
            ? mediaPadding.top + 8.0
            : compactTopReserve;
        final compactBottomSafe = mediaPadding.bottom;

        final canvasBody = Container(
          color: context.colors.canvasBackground, // Notion 统一暖纸本底色
          child: LayoutBuilder(
            builder: (context, canvasConstraints) {
              final trayWidth = widget.compact
                  ? math.min(
                      268.0,
                      math.max(200.0, canvasConstraints.maxWidth - 24.0),
                    )
                  : math.min(
                      _historyTrayWidth,
                      math.max(200.0, canvasConstraints.maxWidth - 36.0),
                    );
              final trayMaxHeight = widget.compact
                  ? math.min(
                      480.0,
                      math.max(
                        160.0,
                        canvasConstraints.maxHeight -
                            compactTrayTop -
                            compactBottomSafe -
                            108.0,
                      ),
                    )
                  : math.min(
                      _historyTrayMaxHeight,
                      math.max(160.0, canvasConstraints.maxHeight - 92.0),
                    );
              final sidebarChild = NotificationListener<ScrollNotification>(
                onNotification: _handleOverlayScrollNotification,
                child: CanvasHistorySidebar(
                  viewModel: viewModel,
                  selectedImage: selectedImage,
                  stream: _stream,
                  maxHeight: trayMaxHeight,
                  onClose: () => _setHistoryOpen(false),
                ),
              );

              return BackdropGroup(
                backdropKey: _backdropKey,
                child: AppFloatingDockBlurScope(
                  suspendBlur: _blurMotionController,
                  controller: _blurMotionController,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. 主画布及其附属浮层 (历史浮岛悬浮其上，不挤压画布宽度、零重排抖动)
                      Positioned.fill(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            isAnnotating
                                ? FreeformAnnotationBoard(viewModel: viewModel)
                                : (isInpaintTab
                                      ? InpaintRepairCanvas(
                                          viewModel: viewModel,
                                        )
                                      : (showEmptyState
                                            ? CanvasEmptyState(
                                                viewModel: viewModel,
                                              )
                                            : NotificationListener<
                                                ScrollNotification
                                              >(
                                                onNotification:
                                                    _handleOverlayScrollNotification,
                                                child: ImageStreamView(
                                                  viewModel: viewModel,
                                                  controller: _stream,
                                                  compact: widget.compact,
                                                ),
                                              ))),

                            // 角色位置编辑模式下的悬浮浮动操作层
                            if (isEditingPositions)
                              Positioned.fill(
                                child: CanvasPositionFloatingControls(
                                  viewModel: viewModel,
                                ),
                              ),

                            // 底部操作浮层：窄屏单一居中毛玻璃融合胶囊 (创作直达 + 单图修复/保存 + 更多 + 生成)；
                            // 宽屏保持左下参数胶囊 + 右下保存/快捷生成胶囊。
                            if (!isEditingPositions &&
                                !isAnnotating &&
                                !isInpaintTab)
                              if (widget.compact) ...[
                                Positioned(
                                  bottom: compactBottomSafe + 26,
                                  left: 12,
                                  right: 12,
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: MobileStudioFloatingDock(
                                        viewModel: viewModel,
                                        selectedImage: selectedImage,
                                        activeComposerTab:
                                            widget.activeComposerTab,
                                        onOpenComposer: widget.onOpenComposer,
                                        onInpaintPressed:
                                            widget.onSentToInpaint,
                                      ),
                                    ),
                                  ),
                                ),
                              ] else ...[
                                if (selectedImage != null)
                                  Positioned(
                                    bottom: 18,
                                    left: 18,
                                    child: CanvasParamBadges(
                                      image: selectedImage,
                                      viewModel: viewModel,
                                    ),
                                  ),
                                Positioned(
                                  bottom: 18,
                                  right: 18,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (selectedImage != null)
                                        IgnorePointer(
                                          ignoring: !selectedImage.isUnsaved,
                                          child: AppPanelReveal(
                                            visible: selectedImage.isUnsaved,
                                            animateSize: false,
                                            enableBlur: false,
                                            slideOffset:
                                                AppMotionDistances.base,
                                            child: Padding(
                                              padding: EdgeInsets.only(
                                                right:
                                                    viewModel
                                                        .layout
                                                        .isLeftSidebarCollapsed
                                                    ? 8
                                                    : 0,
                                              ),
                                              child: CanvasSaveButton(
                                                viewModel: viewModel,
                                              ),
                                            ),
                                          ),
                                        ),
                                      AppPanelReveal(
                                        visible: viewModel
                                            .layout
                                            .isLeftSidebarCollapsed,
                                        axis: Axis.horizontal,
                                        alignment: Alignment.centerRight,
                                        openDuration: AppMotionDurations.fast,
                                        closeDuration: AppMotionDurations.quick,
                                        slideOffset: 0.0,
                                        enableBlur: false,
                                        child: CanvasQuickGenerateButton(
                                          viewModel: viewModel,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                            // 左上角浮动操作栏 (与画板四角悬浮件同享 inset=18、外高=38px 镜像对齐)
                            if (!widget.compact)
                              Positioned(
                                top: 18,
                                left: 18,
                                child: AnimatedBuilder(
                                  animation: _collapsedDockController,
                                  builder: (context, innerChild) {
                                    final t = _collapsedDockCurve.value.clamp(
                                      0.0,
                                      1.0,
                                    );
                                    if (t <= 0.001) {
                                      return const SizedBox.shrink();
                                    }
                                    final isCollapsed =
                                        viewModel.layout.isLeftSidebarCollapsed;
                                    final interactive =
                                        isCollapsed &&
                                        _collapsedDockController.isCompleted;
                                    return IgnorePointer(
                                      ignoring: !isCollapsed,
                                      child: TooltipVisibility(
                                        visible: interactive,
                                        child: Opacity(
                                          opacity: t,
                                          child: Transform.translate(
                                            offset: Offset(-8.0 * (1.0 - t), 0),
                                            child: Transform.scale(
                                              scale: 0.94 + 0.06 * t,
                                              alignment: Alignment.centerLeft,
                                              child: innerChild!,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                  child:
                                      (isInpaintTab ||
                                          isEditingPositions ||
                                          isAnnotating)
                                      ? AppIconButton(
                                          key: const Key(
                                            'canvas_expand_sidebar_button',
                                          ),
                                          icon: Icons
                                              .keyboard_double_arrow_right_rounded,
                                          size: 36,
                                          iconSize: 19,
                                          radius: AppRadius.pill,
                                          variant: AppIconButtonVariant.glass,
                                          tooltip:
                                              context.l10n.sidebarExpandTooltip,
                                          onPressed: () {
                                            Tooltip.dismissAllToolTips();
                                            viewModel.layout
                                                .toggleLeftSidebarCollapsed();
                                          },
                                        )
                                      : CanvasCollapsedQuickDock(
                                          viewModel: viewModel,
                                        ),
                                ),
                              ),

                            // 顶部浮动：新图片生成提示气泡
                            Positioned(
                              top: widget.compact ? compactTopReserve : 18,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                ignoring:
                                    !viewModel.canvas.hasUnseenLatest ||
                                    gallery.isEmpty ||
                                    isEditingPositions ||
                                    isAnnotating,
                                child: Center(
                                  child: AppPanelReveal(
                                    visible:
                                        viewModel.canvas.hasUnseenLatest &&
                                        gallery.isNotEmpty &&
                                        !isEditingPositions &&
                                        !isAnnotating,
                                    animateSize: false,
                                    enableBlur: false,
                                    slideOffset: -AppMotionDistances.base,
                                    child: UnseenLatestBanner(
                                      onViewLatest: _viewLatest,
                                      onDismiss:
                                          viewModel.canvas.dismissUnseenBanner,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 1.5 可选顶部悬浮控制栏 (如移动端 Stage A 顶部毛玻璃胶囊，位于历史浮岛层之下)
                      if (widget.topOverlay != null &&
                          !isEditingPositions &&
                          !isAnnotating &&
                          !isInpaintTab)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: AnimatedBuilder(
                            animation: _historyController,
                            builder: (context, child) {
                              final t = widget.compact
                                  ? AppMotionCurves.smoothOut
                                        .transform(_historyController.value)
                                        .clamp(0.0, 1.0)
                                  : 0.0;
                              return IgnorePointer(
                                ignoring: t > 0.05,
                                child: Opacity(
                                  opacity: (1.0 - t).clamp(0.0, 1.0),
                                  child: child,
                                ),
                              );
                            },
                            child: widget.topOverlay,
                          ),
                        ),

                      // 2. 右上角浮动 History 展开按键 (与浮岛同点锚定：点击 90ms 急速退场让位给浮岛原位绽放)
                      Positioned(
                        top: widget.compact ? compactTopReserve : 18,
                        right: widget.compact ? 12 : 18,
                        child: AnimatedBuilder(
                          animation: _buttonRevealListenable,
                          builder: (context, innerChild) {
                            final canReveal =
                                showButton &&
                                (_reduceMotion ||
                                    !_tickerEnabled ||
                                    _historyController.value <=
                                        _buttonRevealThreshold);
                            if (_buttonController.isDismissed && !canReveal) {
                              return const SizedBox.shrink();
                            }
                            final t = _buttonCurve.value.clamp(0.0, 1.0);
                            final interactive =
                                showButton && _historyController.isDismissed;
                            return IgnorePointer(
                              ignoring: !interactive,
                              child: TooltipVisibility(
                                visible: interactive,
                                child: Opacity(
                                  opacity: t,
                                  child: Transform.scale(
                                    scale: 0.88 + 0.12 * t,
                                    alignment: Alignment.topRight,
                                    child: innerChild!,
                                  ),
                                ),
                              ),
                            );
                          },
                          child: HistoryToggleButton(
                            onTap: () => _setHistoryOpen(true),
                          ),
                        ),
                      ),

                      // 2.5 移动端历史浮岛展开时的轻暗遮罩 (点击外部任意空白一键收起)
                      if (widget.compact)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _historyController,
                            builder: (context, _) {
                              final t = AppMotionCurves.smoothOut
                                  .transform(_historyController.value)
                                  .clamp(0.0, 1.0);
                              if (t <= 0.001) return const SizedBox.shrink();
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _setHistoryOpen(false),
                                child: ColoredBox(
                                  color: Colors.black.withValues(
                                    alpha: 0.18 * t,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),

                      // 3. 右上角悬浮毛玻璃历史速览浮岛 (从右上按钮/顶栏合并胶囊同点原点弹性绽放/收拢)
                      Positioned(
                        top: widget.compact ? compactTrayTop : 18,
                        right: widget.compact ? 12 : 18,
                        width: trayWidth,
                        child: AnimatedBuilder(
                          animation: _historyController,
                          builder: (context, innerChild) {
                            final raw = _historyController.value;
                            if (raw <= 0.001 && !_targetShowSidebar) {
                              return const SizedBox.shrink();
                            }
                            if (_reduceMotion || !_tickerEnabled) {
                              return _targetShowSidebar
                                  ? innerChild!
                                  : const SizedBox.shrink();
                            }
                            final isClosing =
                                _historyController.status ==
                                    AnimationStatus.reverse ||
                                !_targetShowSidebar;
                            // 透明度使用合成层 FadeTransition (稳态零 saveLayer)；几何缩放展开采用 segmentSnap、收起采用 closeEase
                            final geoT =
                                (isClosing
                                        ? AppMotionCurves.closeEase
                                        : AppMotionCurves.segmentSnap)
                                    .transform(raw);
                            final startScale = isClosing ? 0.95 : 0.92;
                            final scale =
                                startScale + (1.0 - startScale) * geoT;

                            return IgnorePointer(
                              ignoring: !_targetShowSidebar,
                              child: FadeTransition(
                                opacity: _historyOpacityCurve,
                                child: Transform.scale(
                                  scale: scale,
                                  alignment: Alignment.topRight,
                                  child: innerChild!,
                                ),
                              ),
                            );
                          },
                          child: RepaintBoundary(child: sidebarChild),
                        ),
                      ),

                      // 4. 外部拖入高亮指示层
                      AppDropTargetOverlay(
                        isDragging: _isDraggingOver,
                        title: context.l10n.canvasDropTargetTitle,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );

        return DropTarget(
          enable: canAcceptDrop,
          onDragEntered: (_) {
            if (!canAcceptDrop) return;
            setState(() => _isDraggingOver = true);
          },
          onDragExited: (_) => setState(() => _isDraggingOver = false),
          onDragDone: (details) async {
            setState(() => _isDraggingOver = false);
            if (!canAcceptDrop) return;
            for (final file in details.files) {
              final bytes = await file.readAsBytes();
              if (bytes.isNotEmpty) {
                if (context.mounted) {
                  await _inspectOrImportImage(bytes, file.name);
                }
                break;
              }
            }
          },
          // 注：全局 Ctrl+V 粘贴由 StudioView 的 HardwareKeyboard 处理器接管
          // (全局处理器先于焦点系统执行，此处不再挂 CallbackShortcuts，避免不可达死代码)
          child: widget.compact
              ? canvasBody
              : Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  child: canvasBody,
                ),
        );
      },
    );
  }
}
