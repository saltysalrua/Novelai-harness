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
  final effectiveBarrierColor = barrierColor ?? AppChromeColors.modalBarrier;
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
      openDuration: openDuration,
      closeDuration: closeDuration,
      startScale: startScale,
      curve: curve,
    ),
  );
}

/// 弹出标准全页模态路由（自动收起悬浮提示、捕获当前主题并响应减弱动态效果）
Future<T?> showAppModalPage<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  AppTooltipCoordinator.dismissAll();
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final capturedThemes = InheritedTheme.capture(
    from: context,
    to: navigator.context,
  );
  return navigator.push<T>(
    PageRouteBuilder<T>(
      settings: routeSettings,
      transitionDuration: AppMotion.shouldReduceMotion(context)
          ? Duration.zero
          : AppMotionDurations.fast,
      reverseTransitionDuration: AppMotion.shouldReduceMotion(context)
          ? Duration.zero
          : AppMotionDurations.quick,
      pageBuilder: (ctx, _, _) => capturedThemes.wrap(builder(ctx)),
      transitionsBuilder: (ctx, animation, _, child) {
        if (AppMotion.shouldReduceMotion(ctx)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: AppMotionCurves.smoothOut,
          reverseCurve: AppMotionCurves.closeEaseReverse,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(
              begin: AppMotionScales.modal,
              end: 1.0,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _AppModalDialogRoute<T> extends PopupRoute<T> {
  final WidgetBuilder builder;
  final Duration openDuration;
  final Duration closeDuration;
  final double startScale;
  final Curve curve;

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
    super.settings,
  });

  bool get _reduceMotion {
    final navContext = navigator?.context;
    return navContext != null
        ? AppMotion.shouldReduceMotion(navContext)
        : AppMotion.effectiveReduceMotionOverride;
  }

  @override
  Duration get transitionDuration =>
      _reduceMotion ? Duration.zero : openDuration;

  @override
  Duration get reverseTransitionDuration =>
      _reduceMotion ? Duration.zero : closeDuration;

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
    if (AppMotion.shouldReduceMotion(context)) {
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
