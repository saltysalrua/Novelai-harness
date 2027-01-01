import 'dart:math' as math;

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
  static const Curve _openSizeCurve = Interval(
    0.0,
    0.65,
    curve: AppMotionCurves.smoothOut,
  );

  late final AnimationController _controller;
  bool _reduceMotion = false;
  double _opacityFrom = 0.0;
  double _opacityStartRaw = 0.0;
  bool _opacityClosing = false;
  double _lastOpacity = 0.0;

  @override
  void initState() {
    super.initState();
    final initialValue = widget.visible ? 1.0 : 0.0;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: initialValue,
    )..addStatusListener(_handleStatus);
    _lastOpacity = initialValue;
    _opacityFrom = initialValue;
    _opacityStartRaw = initialValue;
    _opacityClosing = !widget.visible;
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      _lastOpacity = 0.0;
      setState(() {});
    } else if (status == AnimationStatus.completed) {
      _lastOpacity = 1.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      final target = widget.visible ? 1.0 : 0.0;
      _controller.value = target;
      _lastOpacity = target;
      _opacityFrom = target;
      _opacityStartRaw = target;
      _opacityClosing = !widget.visible;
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
        final target = widget.visible ? 1.0 : 0.0;
        _controller.value = target;
        _lastOpacity = target;
        _opacityFrom = target;
        _opacityStartRaw = target;
        _opacityClosing = !widget.visible;
      } else {
        _opacityClosing = !widget.visible;
        _opacityFrom = _lastOpacity;
        _opacityStartRaw = _controller.value;
        if (widget.visible) {
          _controller.forward();
        } else {
          _controller.reverse();
        }
      }
    }
  }

  double _evaluateOpacity(double raw, {required bool isClosing}) {
    if (isClosing) {
      if (_opacityStartRaw <= 0.001) return 0.0;
      final fadeSpan = math.min(_opacityStartRaw, 0.25);
      final progress = ((_opacityStartRaw - raw) / fadeSpan).clamp(0.0, 1.0);
      final eased = AppMotionCurves.smoothOut.transform(progress);
      return (_opacityFrom * (1.0 - eased)).clamp(0.0, 1.0);
    }
    if (_opacityStartRaw <= 0.001 && _opacityFrom <= 0.001) {
      final progress = ((raw - 0.15) / 0.55).clamp(0.0, 1.0);
      return AppMotionCurves.smoothOut.transform(progress).clamp(0.0, 1.0);
    }
    final remaining = math.max(0.001, (1.0 - _opacityStartRaw) * 0.55);
    final progress = ((raw - _opacityStartRaw) / remaining).clamp(0.0, 1.0);
    final eased = AppMotionCurves.smoothOut.transform(progress);
    return (_opacityFrom + (1.0 - _opacityFrom) * eased).clamp(0.0, 1.0);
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
        // 单驱动子阶段编排：
        // - 展开：空间在前 65% 率先舒展完毕以解除裁切，确保 tactileBounce 弹性过冲与阴影零硬裁；
        // - 收起：内容自当前不透明度平滑淡出至 0，随后空间无回弹地平滑缩回。
        final sizeT = AppMotion.evaluateDirectionalCurve(
          raw,
          isClosing: isClosing,
          forwardCurve: _openSizeCurve,
          exitCurve: AppMotionCurves.morphOutReverse,
        ).clamp(0.0, 1.0);
        final scaleT = AppMotion.evaluateDirectionalCurve(
          raw,
          isClosing: isClosing,
          forwardCurve: AppMotionCurves.tactileBounce,
          exitCurve: AppMotionCurves.morphOutReverse,
        );
        final scale = widget.hiddenScale + (1.0 - widget.hiddenScale) * scaleT;
        final opacity = _evaluateOpacity(
          raw,
          isClosing: _opacityClosing || isClosing,
        );
        _lastOpacity = opacity;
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
