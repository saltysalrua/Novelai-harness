import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 向后代浮层内容暴露外层 [AppOverlayTransitionShell] 动画进度的作用域，
/// 供内部玻璃容器在不破坏外层 `BackdropFilter` 的前提下同步驱动内容离焦聚焦与玻璃强度。
class AppOverlayTransitionScope extends InheritedWidget {
  final Animation<double> animation;

  const AppOverlayTransitionScope({
    super.key,
    required this.animation,
    required super.child,
  });

  static Animation<double>? maybeAnimationOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppOverlayTransitionScope>()
        ?.animation;
  }

  @override
  bool updateShouldNotify(covariant AppOverlayTransitionScope oldWidget) =>
      oldWidget.animation != animation;
}

/// 悬浮自动补全与浮层面板的过渡形态
enum AppOverlayTransitionStyle {
  /// 悬浮弹层：淡入淡出 + 缩放（玻璃模式下切换为锚点液态弹性生长）
  popover,

  /// 底部停靠条：淡入淡出 + 纵向轻位移（`AppMotionDistances.base`）
  bottomBar,
}

/// 统一的悬浮补全面板入场/退场过渡容器
///
/// 统一驱动斜杠指令、词库 `@` 引用、桌面端标签补全卡及移动端底部标签条的
/// 显示与隐藏动效，避免子面板重复嵌套入场动画或退场单帧消失。
class AppOverlayTransitionShell extends StatefulWidget {
  final bool visible;
  final VoidCallback? onDismissComplete;
  final Alignment alignment;
  final AppOverlayTransitionStyle style;
  final Widget child;

  const AppOverlayTransitionShell({
    super.key,
    required this.visible,
    required this.child,
    this.onDismissComplete,
    this.alignment = Alignment.bottomLeft,
    this.style = AppOverlayTransitionStyle.popover,
  });

  @override
  State<AppOverlayTransitionShell> createState() =>
      _AppOverlayTransitionShellState();
}

class _AppOverlayTransitionShellState extends State<AppOverlayTransitionShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.dropdownOpen,
      reverseDuration: AppMotionDurations.dropdownClose,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.closeEase.flipped,
    );
    _controller.addStatusListener(_handleStatus);
  }

  bool _suppressDismissStatus = false;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !_suppressDismissStatus &&
        !widget.visible &&
        mounted) {
      widget.onDismissComplete?.call();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isGlass = context.isGlassEffectEnabled;
    final openDur = isGlass
        ? AppMotionDurations.liquidPopoverOpen
        : AppMotionDurations.dropdownOpen;
    final closeDur = isGlass
        ? AppMotionDurations.liquidPopoverClose
        : AppMotionDurations.dropdownClose;
    if (_controller.duration != openDur) {
      _controller.duration = openDur;
    }
    if (_controller.reverseDuration != closeDur) {
      _controller.reverseDuration = closeDur;
    }
    _syncAnimation(initial: _controller.value == 0.0 && widget.visible);
  }

  @override
  void didUpdateWidget(covariant AppOverlayTransitionShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      _syncAnimation();
    }
  }

  void _scheduleDismissComplete() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.visible) {
        widget.onDismissComplete?.call();
      }
    });
  }

  void _syncAnimation({bool initial = false}) {
    final instant =
        AppMotion.shouldReduceMotion(context) ||
        !TickerMode.valuesOf(context).enabled;
    if (instant) {
      _suppressDismissStatus = true;
      _controller.value = widget.visible ? 1.0 : 0.0;
      _suppressDismissStatus = false;
      if (!widget.visible) {
        _scheduleDismissComplete();
      }
      return;
    }
    if (widget.visible) {
      if (initial || _controller.status == AnimationStatus.dismissed) {
        _controller.forward(from: 0.0);
      } else {
        _controller.forward();
      }
    } else if (_controller.status == AnimationStatus.dismissed) {
      _scheduleDismissComplete();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isGlass = context.isGlassEffectEnabled;
    final closing =
        !widget.visible || _controller.status == AnimationStatus.reverse;
    return IgnorePointer(
      ignoring: !widget.visible,
      child: AppOverlayTransitionScope(
        animation: _controller,
        child: AnimatedBuilder(
          animation: _controller,
          child: widget.child,
          builder: (context, child) {
            final raw = _controller.value.clamp(0.0, 1.0);
            final t = _curved.value.clamp(0.0, 1.0);
            return switch (widget.style) {
              AppOverlayTransitionStyle.popover => () {
                if (isGlass) {
                  final geoT = AppMotion.evaluateDirectionalCurve(
                    raw,
                    isClosing: closing,
                    forwardCurve: AppMotionCurves.segmentSnap,
                    exitCurve: AppMotionCurves.closeEaseReverse,
                  );
                  final startScaleX = closing ? 0.72 : 0.80;
                  final startScaleY = closing ? 0.56 : 0.64;
                  final scaleX = (startScaleX + (1.0 - startScaleX) * geoT)
                      .clamp(0.45, 1.10);
                  final scaleY = (startScaleY + (1.0 - startScaleY) * geoT)
                      .clamp(0.40, 1.10);
                  return Transform(
                    alignment: widget.alignment,
                    transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
                    child: child,
                  );
                }
                final startScale = closing
                    ? AppMotionScales.dropdownClose
                    : AppMotionScales.dropdown;
                final scale = startScale + (1.0 - startScale) * t;
                return Opacity(
                  opacity: t,
                  child: Transform.scale(
                    alignment: widget.alignment,
                    scale: scale,
                    child: child,
                  ),
                );
              }(),
              AppOverlayTransitionStyle.bottomBar => () {
                final dy = AppMotionDistances.base * (1.0 - t);
                return Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, dy),
                    child: child,
                  ),
                );
              }(),
            };
          },
        ),
      ),
    );
  }
}
