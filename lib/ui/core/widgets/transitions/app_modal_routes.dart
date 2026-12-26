part of '../app_transitions.dart';

/// 弹出标准模态对话框 (`06-modal`)
///
/// 打开耗时 250ms、关闭耗时 150ms，使用 [AppMotionCurves.smoothOut] 曲线，
/// 配合 `0.96 -> 1.0` 缩放与淡入淡出。减弱动态效果开启时自动退化为无动画即时切换。
Future<T?> showAppModalDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Duration openDuration = AppMotionDurations.modalOpen,
  Duration closeDuration = AppMotionDurations.modalClose,
  double startScale = AppMotionScales.modal,
  Curve curve = AppMotionCurves.smoothOut,
}) {
  final reduceMotion = AppMotion.shouldReduceMotion(context);
  final effectiveBarrierColor =
      barrierColor ?? Colors.black.withValues(alpha: 0.5);
  final effectiveBarrierLabel =
      barrierLabel ??
      MaterialLocalizations.of(context).modalBarrierDismissLabel;

  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    _AppModalDialogRoute<T>(
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: effectiveBarrierColor,
      barrierLabel: effectiveBarrierLabel,
      settings: routeSettings,
      openDuration: reduceMotion ? Duration.zero : openDuration,
      closeDuration: reduceMotion ? Duration.zero : closeDuration,
      startScale: startScale,
      curve: curve,
      reduceMotion: reduceMotion,
    ),
  );
}

class _AppModalDialogRoute<T> extends PopupRoute<T> {
  final WidgetBuilder builder;
  final Duration openDuration;
  final Duration closeDuration;
  final double startScale;
  final Curve curve;
  final bool reduceMotion;

  @override
  final bool barrierDismissible;

  @override
  final Color? barrierColor;

  @override
  final String? barrierLabel;

  CurvedAnimation? _curvedAnimation;

  _AppModalDialogRoute({
    required this.builder,
    required this.barrierDismissible,
    required this.barrierColor,
    required this.barrierLabel,
    required this.openDuration,
    required this.closeDuration,
    required this.startScale,
    required this.curve,
    required this.reduceMotion,
    super.settings,
  });

  @override
  Duration get transitionDuration => openDuration;

  @override
  Duration get reverseTransitionDuration => closeDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return SafeArea(child: builder(context));
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reduceMotion || AppMotion.shouldReduceMotion(context)) {
      return child;
    }
    if (_curvedAnimation == null || _curvedAnimation!.parent != animation) {
      _curvedAnimation?.dispose();
      _curvedAnimation = AppMotion.curvedAnimation(
        parent: animation,
        curve: curve,
      );
    }
    final curved = _curvedAnimation!;
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: startScale, end: 1.0).animate(curved),
        child: child,
      ),
    );
  }

  @override
  void dispose() {
    _curvedAnimation?.dispose();
    _curvedAnimation = null;
    super.dispose();
  }
}
