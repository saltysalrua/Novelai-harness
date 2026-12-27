import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_resize_divider.dart';

/// 可拖拽三栏自适应分割容器 (仅负责宽屏三栏)。
///
/// 窄屏 / 移动端形态由 `StudioView` 的双层窄屏布局 (顶部胶囊条 + 三卡片 PageView +
/// 底部导航栏) 统一承接，本组件不再自带任何降级 TabBar，避免两套窄屏体系并存。
class ResizableThreeSplitView extends StatefulWidget {
  final Widget leftChild;
  final Widget centerChild;
  final Widget rightChild;
  final double initialLeftWidth;
  final double initialRightWidth;
  final double minLeftWidth;
  final double minCenterWidth;
  final double minRightWidth;
  final double maxRightWidth;
  final double maxLeftWidth;
  final bool leftCollapsed;
  final void Function(double leftWidth, double rightWidth)? onWidthsChanged;

  const ResizableThreeSplitView({
    super.key,
    required this.leftChild,
    required this.centerChild,
    required this.rightChild,
    this.initialLeftWidth = 320.0,
    this.initialRightWidth = 380.0,
    this.minLeftWidth = 300.0,
    this.maxLeftWidth = 480.0,
    this.minCenterWidth = 300.0,
    this.minRightWidth = 280.0,
    this.maxRightWidth = 560.0,
    this.leftCollapsed = false,
    this.onWidthsChanged,
  });

  @override
  State<ResizableThreeSplitView> createState() =>
      _ResizableThreeSplitViewState();
}

class _ResizableThreeSplitViewState extends State<ResizableThreeSplitView>
    with SingleTickerProviderStateMixin {
  static const double _dividerWidth = 8.0;

  late double _leftWidth;
  late double _rightWidth;
  bool _isDraggingLeft = false;
  bool _isDraggingRight = false;
  bool _reduceMotion = false;
  bool _tickerEnabled = true;

  late final AnimationController _leftCollapseController;
  late final CurvedAnimation _leftCollapseCurve;

  @override
  void initState() {
    super.initState();
    _leftWidth = widget.initialLeftWidth;
    _rightWidth = widget.initialRightWidth;
    _leftCollapseController = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      reverseDuration: AppMotionDurations.fast,
      value: widget.leftCollapsed ? 0.0 : 1.0,
    );
    _leftCollapseCurve = CurvedAnimation(
      parent: _leftCollapseController,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOut.flipped,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (_reduceMotion || !_tickerEnabled) {
      _leftCollapseController.value = widget.leftCollapsed ? 0.0 : 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant ResizableThreeSplitView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLeftWidth != widget.initialLeftWidth &&
        !_isDraggingLeft) {
      _leftWidth = widget.initialLeftWidth.clamp(
        widget.minLeftWidth,
        widget.maxLeftWidth,
      );
    } else if (!_isDraggingLeft) {
      _leftWidth = _leftWidth.clamp(widget.minLeftWidth, widget.maxLeftWidth);
    }
    if (oldWidget.initialRightWidth != widget.initialRightWidth &&
        !_isDraggingRight) {
      _rightWidth = widget.initialRightWidth.clamp(
        widget.minRightWidth,
        widget.maxRightWidth,
      );
    } else if (!_isDraggingRight) {
      _rightWidth = _rightWidth.clamp(
        widget.minRightWidth,
        widget.maxRightWidth,
      );
    }
    if (oldWidget.leftCollapsed != widget.leftCollapsed) {
      if (_reduceMotion || !_tickerEnabled) {
        _leftCollapseController.value = widget.leftCollapsed ? 0.0 : 1.0;
      } else if (widget.leftCollapsed) {
        _leftCollapseController.reverse();
      } else {
        _leftCollapseController.forward();
      }
    }
  }

  @override
  void dispose() {
    _leftCollapseCurve.dispose();
    _leftCollapseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final effectiveLeftWidth = widget.leftCollapsed ? 0.0 : _leftWidth;
        final dividerTotalWidth = widget.leftCollapsed
            ? _dividerWidth
            : _dividerWidth * 2;

        // 三栏自由拖拽分割模式；中央区域不足时按比例压缩左右两栏
        // 计算中央区域可用宽度
        double availableCenter =
            totalWidth - effectiveLeftWidth - _rightWidth - dividerTotalWidth;
        if (availableCenter < widget.minCenterWidth) {
          // 动态按比例压缩左右两栏
          final excess = widget.minCenterWidth - availableCenter;
          if (widget.leftCollapsed) {
            _rightWidth = (_rightWidth - excess).clamp(
              widget.minRightWidth,
              widget.maxRightWidth,
            );
          } else {
            _leftWidth = (_leftWidth - excess / 2).clamp(
              widget.minLeftWidth,
              widget.maxLeftWidth,
            );
            _rightWidth = (_rightWidth - excess / 2).clamp(
              widget.minRightWidth,
              widget.maxRightWidth,
            );
          }
          final clampedLeft = widget.leftCollapsed ? 0.0 : _leftWidth;
          availableCenter =
              (totalWidth - clampedLeft - _rightWidth - dividerTotalWidth)
                  .clamp(0.0, totalWidth);
        }

        final activeLeftWidth = widget.leftCollapsed ? 0.0 : _leftWidth;
        final fullLeftSlotWidth = _leftWidth + _dividerWidth;
        final maxSafeLeftSlotWidth = math.max(
          0.0,
          totalWidth - 16.0 - _rightWidth - _dividerWidth,
        );

        final maxAllowedLeft =
            (totalWidth -
                    _rightWidth -
                    widget.minCenterWidth -
                    dividerTotalWidth)
                .clamp(widget.minLeftWidth, widget.maxLeftWidth);
        final maxAllowedRight =
            (totalWidth -
                    activeLeftWidth -
                    widget.minCenterWidth -
                    dividerTotalWidth)
                .clamp(widget.minRightWidth, widget.maxRightWidth);

        // 左侧面板与左侧分割条组成定宽子树，收起/展开时由外层 ClipRect + OverflowBox
        // 向左缘平滑滑动裁剪，内部卡片零重排零重绘，且完整保活子树 State 与滚动位置。
        final leftSlotContent = Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _leftWidth,
              child: RepaintBoundary(child: widget.leftChild),
            ),
            AppResizeDivider(
              key: const Key('split_view_left_divider'),
              axis: Axis.horizontal,
              hitThickness: _dividerWidth,
              enabled: !widget.leftCollapsed,
              showIdleHandle: false,
              onDragStart: () => setState(() => _isDraggingLeft = true),
              onDragEnd: () {
                if (_isDraggingLeft) {
                  setState(() => _isDraggingLeft = false);
                }
                widget.onWidthsChanged?.call(_leftWidth, _rightWidth);
              },
              onDelta: (delta) {
                setState(() {
                  _leftWidth = (_leftWidth + delta).clamp(
                    widget.minLeftWidth,
                    maxAllowedLeft,
                  );
                });
                widget.onWidthsChanged?.call(_leftWidth, _rightWidth);
              },
              onReset: () {
                setState(() {
                  _leftWidth = widget.initialLeftWidth.clamp(
                    widget.minLeftWidth,
                    maxAllowedLeft,
                  );
                });
                widget.onWidthsChanged?.call(_leftWidth, _rightWidth);
              },
            ),
          ],
        );

        return Container(
          color: colors.canvasBackground,
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. 左侧面板 + 左侧拖拽分割条 (同步平滑滑入滑出，收起后保活状态且零布局开销)
              AnimatedBuilder(
                animation: _leftCollapseController,
                builder: (context, innerChild) {
                  final isOffstage =
                      _leftCollapseController.isDismissed &&
                      widget.leftCollapsed;
                  final t = _leftCollapseCurve.value.clamp(0.0, 1.0);
                  final slotWidth = isOffstage
                      ? 0.0
                      : math.min(fullLeftSlotWidth * t, maxSafeLeftSlotWidth);
                  final needsClip =
                      t < 1.0 || slotWidth < fullLeftSlotWidth - 0.5;
                  return Offstage(
                    offstage: isOffstage,
                    child: TickerMode(
                      enabled: !isOffstage,
                      child: ExcludeFocus(
                        excluding: widget.leftCollapsed,
                        child: IgnorePointer(
                          ignoring: widget.leftCollapsed,
                          child: SizedBox(
                            width: slotWidth,
                            child: ClipRect(
                              clipBehavior: needsClip
                                  ? Clip.hardEdge
                                  : Clip.none,
                              child: OverflowBox(
                                minWidth: fullLeftSlotWidth,
                                maxWidth: fullLeftSlotWidth,
                                alignment: Alignment.centerRight,
                                child: innerChild,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
                child: leftSlotContent,
              ),

              // 2. 中间面板 (图片画板)
              Expanded(child: RepaintBoundary(child: widget.centerChild)),

              // 右侧拖拽分割条
              AppResizeDivider(
                key: const Key('split_view_right_divider'),
                axis: Axis.horizontal,
                hitThickness: _dividerWidth,
                showIdleHandle: false,
                onDragStart: () => setState(() => _isDraggingRight = true),
                onDragEnd: () {
                  if (_isDraggingRight) {
                    setState(() => _isDraggingRight = false);
                  }
                  widget.onWidthsChanged?.call(_leftWidth, _rightWidth);
                },
                onDelta: (delta) {
                  setState(() {
                    _rightWidth = (_rightWidth - delta).clamp(
                      widget.minRightWidth,
                      maxAllowedRight,
                    );
                  });
                  widget.onWidthsChanged?.call(_leftWidth, _rightWidth);
                },
                onReset: () {
                  setState(() {
                    _rightWidth = widget.initialRightWidth.clamp(
                      widget.minRightWidth,
                      maxAllowedRight,
                    );
                  });
                  widget.onWidthsChanged?.call(_leftWidth, _rightWidth);
                },
              ),

              // 3. 右侧面板 (AI 对话框)
              SizedBox(
                width: _rightWidth,
                child: RepaintBoundary(child: widget.rightChild),
              ),
            ],
          ),
        );
      },
    );
  }
}
