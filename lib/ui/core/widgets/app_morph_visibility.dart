import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/theme/app_motion.dart';

/// 条件控件动态宽缩显隐容器（如移动端底栏条件下载键、可删除标签胶囊）
///
/// 显隐过渡组合 `SizeTransition` + `ScaleTransition(0.65 -> 1.0)` + `FadeTransition(0.0 -> 1.0)`，
/// 收起时宽度与附带间距同步归零，相邻按钮平滑靠拢零瞬移；完全收起后卸载子组件，
/// 避免不可见子树占用命中测试与语义树。
class AppMorphVisibility extends StatefulWidget {
  /// 是否可见
  final bool visible;

  /// 子组件
  final Widget child;

  /// 伸缩方向，默认水平展开/收起
  final Axis axis;

  /// 可选附带尾随间距（收起时随宽度同步归零，避免相邻按钮留空白）
  final double trailingGap;

  /// 可选附带前置间距（收起时随宽度同步归零）
  final double leadingGap;

  /// 过渡时长，默认 [AppMotionDurations.morphVisibility] (280ms)
  final Duration duration;

  /// 起始缩放比例，默认 0.65
  final double hiddenScale;

  /// 伸缩锚点，默认居中
  final double axisAlignment;

  const AppMorphVisibility({
    super.key,
    required this.visible,
    required this.child,
    this.axis = Axis.horizontal,
    this.leadingGap = 0.0,
    this.trailingGap = 0.0,
    this.duration = AppMotionDurations.morphVisibility,
    this.hiddenScale = 0.65,
    this.axisAlignment = 0.0,
  });

  @override
  State<AppMorphVisibility> createState() => _AppMorphVisibilityState();
}

class _AppMorphVisibilityState extends State<AppMorphVisibility>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.visible ? 1.0 : 0.0,
    )..addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = widget.visible ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppMorphVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.visible != widget.visible) {
      if (_reduceMotion) {
        _controller.value = widget.visible ? 1.0 : 0.0;
      } else if (widget.visible) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildPaddedChild() {
    if (widget.leadingGap == 0.0 && widget.trailingGap == 0.0) {
      return widget.child;
    }
    final padding = widget.axis == Axis.horizontal
        ? EdgeInsets.only(left: widget.leadingGap, right: widget.trailingGap)
        : EdgeInsets.only(top: widget.leadingGap, bottom: widget.trailingGap);
    return Padding(padding: padding, child: widget.child);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && (_reduceMotion || _controller.isDismissed)) {
      return const SizedBox.shrink();
    }
    final paddedChild = _buildPaddedChild();
    if (_reduceMotion) {
      return paddedChild;
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        if (!widget.visible && _controller.isDismissed) {
          return const SizedBox.shrink();
        }
        final raw = _controller.value;
        final isClosing = _controller.status == AnimationStatus.reverse;
        // 融合 MaterialGlass motion.md §4 单驱动子阶段编排：
        // - 展开：空间先舒展、主体轻微弹性外冲，内容在后 75% 平滑浮现；
        // - 收起：内容在前 25% 率先利落淡出，随后空间无回弹地平滑缩回，避免内容被挤扁。
        final sizeT = AppMotion.evaluateDirectionalCurve(
          raw,
          isClosing: isClosing,
          forwardCurve: AppMotionCurves.smoothOut,
          exitCurve: AppMotionCurves.morphOutReverse,
        ).clamp(0.0, 1.0);
        final scaleT = AppMotion.evaluateDirectionalCurve(
          raw,
          isClosing: isClosing,
          forwardCurve: AppMotionCurves.tactileBounce,
          exitCurve: AppMotionCurves.morphOutReverse,
        );
        final scale = widget.hiddenScale + (1.0 - widget.hiddenScale) * scaleT;
        final double opacity;
        if (isClosing) {
          // collapse = 1 - raw；前 25% 收起阶段快速淡出至 0
          final collapse = (1.0 - raw).clamp(0.0, 1.0);
          opacity = (1.0 - collapse / 0.25).clamp(0.0, 1.0);
        } else {
          // 展开过 20% 后内容快速显现，避免极窄裁切帧透出变形图标
          opacity = ((raw - 0.15) / 0.55).clamp(0.0, 1.0);
        }
        final alignment = widget.axis == Axis.horizontal
            ? Alignment(widget.axisAlignment, 0.0)
            : Alignment(0.0, widget.axisAlignment);

        return IgnorePointer(
          ignoring: !widget.visible,
          child: ExcludeFocus(
            excluding: !widget.visible,
            child: ClipRect(
              clipBehavior: sizeT >= 1.0 ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: alignment,
                widthFactor: widget.axis == Axis.horizontal ? sizeT : null,
                heightFactor: widget.axis == Axis.vertical ? sizeT : null,
                child: Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: scale.clamp(0.0, 1.2),
                    alignment: Alignment.center,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: paddedChild,
    );
  }
}
