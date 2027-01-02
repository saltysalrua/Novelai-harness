import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';

/// 设置页专属同构形变路由：不缩放或淡化顶部标题栏，把动画进度直接交给 [SettingsDialog]
/// 驱动标题栏下方的画布底幕、左侧导航展开与右侧圆角卡片同步形变。
class SettingsMorphPageRoute<T> extends PageRoute<T> {
  static const Duration _openDuration = AppMotionDurations.segmentGlide;
  static const Duration _closeDuration = AppMotionDurations.cardResize;

  final Widget Function(BuildContext context, Animation<double> animation)
  builder;

  SettingsMorphPageRoute({required this.builder});

  bool get _reduceMotion {
    final navContext = navigator?.context;
    return navContext != null
        ? AppMotion.shouldReduceMotion(navContext)
        : AppMotion.effectiveReduceMotionOverride;
  }

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      _reduceMotion ? Duration.zero : _openDuration;

  @override
  Duration get reverseTransitionDuration =>
      _reduceMotion ? Duration.zero : _closeDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context, animation);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}
