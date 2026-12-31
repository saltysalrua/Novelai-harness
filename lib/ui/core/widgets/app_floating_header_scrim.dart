import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';

/// 边缘柔和渐隐遮罩方向。
enum AppEdgeScrimSide { top, bottom }

/// 纯边缘柔和渐隐遮罩（无内容槽位，不拦截指针事件）。
///
/// 用于紧贴顶部/底部工具区的可滚动内容边缘，替代僵硬的 1px 分割线。
class AppEdgeScrim extends StatelessWidget {
  /// 14.0 - 紧凑边缘渐隐高度（明细列表顶边、桌面聊天流底边）
  static const double heightXs = 14.0;

  /// 20.0 - 标准边缘渐隐高度（默认渐隐、设置页与修复面板）
  static const double heightMd = 20.0;

  /// 24.0 - 宽松边缘渐隐高度（参数面板底部过渡）
  static const double heightLg = 24.0;

  /// 36.0 - 可滚动提示渐隐高度（侧轨与弹层列表上下滚动提示）
  static const double heightScrollCue = 36.0;

  /// 桌面端/浮窗紧凑三段渐隐停靠点
  static const List<double> compactStops = [0.0, 0.72, 1.0];

  /// 桌面端/浮窗紧凑渐隐中段不透明度
  static const double compactMidStopAlpha = 0.92;

  /// 五段非线性抗马赫带平滑渐隐停靠点
  static const List<double> smoothStops = [0.0, 0.25, 0.55, 0.82, 1.0];

  /// 五段非线性抗马赫带平滑渐隐不透明度序列
  static const List<double> smoothAlphas = [1.0, 0.72, 0.35, 0.10, 0.0];

  /// 悬浮顶栏平滑渐隐停靠点（保留顶栏文字区高不透明度实底，尾部多段非线性柔化消马赫带）
  static const List<double> floatingHeaderSmoothStops = [
    0.0,
    0.54,
    0.68,
    0.80,
    0.90,
    1.0,
  ];

  /// 悬浮顶栏平滑渐隐不透明度序列（与 [floatingHeaderSmoothStops] 一一对应）
  static const List<double> floatingHeaderSmoothAlphas = [
    1.0,
    0.98,
    0.90,
    0.54,
    0.16,
    0.0,
  ];

  /// 滚动提示五段渐隐停靠点（较饱满，清晰提示上下仍有内容可滑动）
  static const List<double> scrollCueStops = [0.0, 0.28, 0.56, 0.82, 1.0];

  /// 滚动提示五段渐隐不透明度序列
  static const List<double> scrollCueAlphas = [1.0, 0.90, 0.58, 0.20, 0.0];

  final AppEdgeScrimSide side;
  final double height;
  final List<double> stops;
  final double midStopAlpha;

  /// 可选多段不透明度序列（长度需与 [stops] 一致），用于更平滑的非线性渐隐、消除马赫带拐折线。
  final List<double>? alphas;
  final Color? scrimColor;

  const AppEdgeScrim({
    super.key,
    required this.side,
    this.height = heightMd,
    this.stops = const [0.0, 0.55, 1.0],
    this.midStopAlpha = 0.84,
    this.alphas,
    this.scrimColor,
  });

  /// 五段抗马赫带平滑边缘渐隐预设。
  const AppEdgeScrim.smooth({
    super.key,
    required this.side,
    this.height = heightMd,
    this.scrimColor,
  }) : stops = smoothStops,
       midStopAlpha = 0.84,
       alphas = smoothAlphas;

  @override
  Widget build(BuildContext context) {
    final baseColor = scrimColor ?? context.colors.cardBackground;
    final isTop = side == AppEdgeScrimSide.top;
    final resolvedColors = alphas != null && alphas!.length == stops.length
        ? [
            for (final alpha in alphas!)
              alpha >= 1.0 ? baseColor : baseColor.withValues(alpha: alpha),
          ]
        : [
            baseColor,
            baseColor.withValues(alpha: midStopAlpha),
            baseColor.withValues(alpha: 0.0),
          ];
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: isTop ? Alignment.topCenter : Alignment.bottomCenter,
              end: isTop ? Alignment.bottomCenter : Alignment.topCenter,
              stops: stops,
              colors: resolvedColors,
            ),
          ),
        ),
      ),
    );
  }
}

/// 滚动容器自适应边缘渐隐（支持纵向与横向）：
/// 仅在起始或末尾仍有可滚动内容时平滑显现对应方向的渐隐提示，
/// 滚动到首/尾端后自动淡出，既避免硬切文字又清晰提示「可继续滑动」。
class AppScrollFadeEdge extends StatefulWidget {
  final Widget child;
  final Color? scrimColor;
  final double height;
  final Axis axis;

  const AppScrollFadeEdge({
    super.key,
    required this.child,
    this.scrimColor,
    this.height = AppEdgeScrim.heightScrollCue,
    this.axis = Axis.vertical,
  });

  @override
  State<AppScrollFadeEdge> createState() => _AppScrollFadeEdgeState();
}

class _AppScrollFadeEdgeState extends State<AppScrollFadeEdge> {
  final ValueNotifier<({bool start, bool end})> _edgesNotifier =
      ValueNotifier<({bool start, bool end})>((start: false, end: false));
  bool _postFrameScheduled = false;
  ({bool start, bool end})? _pendingEdges;

  @override
  void dispose() {
    _edgesNotifier.dispose();
    super.dispose();
  }

  void _updateFromMetrics(ScrollMetrics metrics) {
    if (metrics.axis != widget.axis) return;
    final next = (
      start: metrics.extentBefore > 1.0,
      end: metrics.extentAfter > 1.0,
    );
    if (next == _edgesNotifier.value && _pendingEdges == null) return;
    if (next == _pendingEdges) return;

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _pendingEdges = null;
      _edgesNotifier.value = next;
      return;
    }

    _pendingEdges = next;
    if (_postFrameScheduled) return;
    _postFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameScheduled = false;
      final pending = _pendingEdges;
      _pendingEdges = null;
      if (!mounted || pending == null) return;
      if (_edgesNotifier.value != pending) {
        _edgesNotifier.value = pending;
      }
    });
  }

  Widget _buildHorizontalScrim(BuildContext context, {required bool isStart}) {
    final baseColor = widget.scrimColor ?? context.colors.cardBackground;
    final resolvedColors = [
      for (final alpha in AppEdgeScrim.scrollCueAlphas)
        alpha >= 1.0 ? baseColor : baseColor.withValues(alpha: alpha),
    ];
    return IgnorePointer(
      child: SizedBox(
        width: widget.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: isStart ? Alignment.centerLeft : Alignment.centerRight,
              end: isStart ? Alignment.centerRight : Alignment.centerLeft,
              stops: AppEdgeScrim.scrollCueStops,
              colors: resolvedColors,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final curve = AppMotion.resolveCurve(context, AppMotionCurves.smoothOut);
    final isVertical = widget.axis == Axis.vertical;

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _updateFromMetrics(notification.metrics);
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) {
            _updateFromMetrics(notification.metrics);
          }
          return false;
        },
        child: Stack(
          children: [
            widget.child,
            if (isVertical) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: ValueListenableBuilder<({bool start, bool end})>(
                    valueListenable: _edgesNotifier,
                    builder: (context, edges, child) => AnimatedOpacity(
                      opacity: edges.start ? 1.0 : 0.0,
                      duration: duration,
                      curve: curve,
                      child: child,
                    ),
                    child: AppEdgeScrim(
                      side: AppEdgeScrimSide.top,
                      height: widget.height,
                      stops: AppEdgeScrim.scrollCueStops,
                      alphas: AppEdgeScrim.scrollCueAlphas,
                      scrimColor: widget.scrimColor,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: ValueListenableBuilder<({bool start, bool end})>(
                    valueListenable: _edgesNotifier,
                    builder: (context, edges, child) => AnimatedOpacity(
                      opacity: edges.end ? 1.0 : 0.0,
                      duration: duration,
                      curve: curve,
                      child: child,
                    ),
                    child: AppEdgeScrim(
                      side: AppEdgeScrimSide.bottom,
                      height: widget.height,
                      stops: AppEdgeScrim.scrollCueStops,
                      alphas: AppEdgeScrim.scrollCueAlphas,
                      scrimColor: widget.scrimColor,
                    ),
                  ),
                ),
              ),
            ] else ...[
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                child: IgnorePointer(
                  child: ValueListenableBuilder<({bool start, bool end})>(
                    valueListenable: _edgesNotifier,
                    builder: (context, edges, child) => AnimatedOpacity(
                      opacity: edges.start ? 1.0 : 0.0,
                      duration: duration,
                      curve: curve,
                      child: child,
                    ),
                    child: _buildHorizontalScrim(context, isStart: true),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                child: IgnorePointer(
                  child: ValueListenableBuilder<({bool start, bool end})>(
                    valueListenable: _edgesNotifier,
                    builder: (context, edges, child) => AnimatedOpacity(
                      opacity: edges.end ? 1.0 : 0.0,
                      duration: duration,
                      curve: curve,
                      child: child,
                    ),
                    child: _buildHorizontalScrim(context, isStart: false),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 顶部柔和渐隐遮罩 + 悬浮头部叠层
///
/// 用于可滚动列表上方的无底悬浮导航/工具栏，避免硬边界截断滚动内容。
/// 本组件本身不返回 [Positioned]，调用方应在 [Stack] 中显式使用
/// `Positioned.fill(child: AppFloatingHeaderScrim(...))` 控制定位。
class AppFloatingHeaderScrim extends StatelessWidget {
  /// 渐隐遮罩总高度
  final double scrimHeight;

  /// 渐变色停靠点 (默认 `[0.0, 0.74, 1.0]`)
  final List<double> stops;

  /// 中段停靠点不透明度 (默认 `0.92`)
  final double midStopAlpha;

  /// 遮罩底色 (缺省取 `context.colors.cardBackground`)
  final Color? scrimColor;

  /// 是否自动包裹 `SafeArea(bottom: false)`；桌面卡片/浮窗内部可设为 false
  final bool useSafeArea;

  /// 是否使用五段非线性渐隐，降低滚动内容顶部的硬折线。
  final bool smooth;

  /// 顶部悬浮头部内容
  final Widget header;

  const AppFloatingHeaderScrim({
    super.key,
    required this.scrimHeight,
    required this.header,
    this.stops = const [0.0, 0.74, 1.0],
    this.midStopAlpha = 0.92,
    this.scrimColor,
    this.useSafeArea = true,
    this.smooth = false,
  });

  Widget _buildScrim(BuildContext context) {
    if (!smooth) {
      return AppEdgeScrim(
        side: AppEdgeScrimSide.top,
        height: scrimHeight,
        stops: stops,
        midStopAlpha: midStopAlpha,
        scrimColor: scrimColor,
      );
    }

    final safeTop = useSafeArea ? MediaQuery.paddingOf(context).top : 0.0;
    if (safeTop <= 0.0 || safeTop >= scrimHeight) {
      return AppEdgeScrim(
        side: AppEdgeScrimSide.top,
        height: scrimHeight,
        stops: AppEdgeScrim.floatingHeaderSmoothStops,
        alphas: AppEdgeScrim.floatingHeaderSmoothAlphas,
        scrimColor: scrimColor,
      );
    }

    // 状态栏安全区保持 100% 实底，把平滑渐隐曲线完整映射到安全区下方的悬浮顶栏高度，
    // 避免状态栏吃掉前半段实底导致无底标题文字与滚动正文撞色。
    final base = (safeTop / scrimHeight).clamp(0.0, 1.0);
    final span = 1.0 - base;
    final resolvedStops = <double>[
      0.0,
      for (final stop in AppEdgeScrim.floatingHeaderSmoothStops)
        stop >= 1.0 ? 1.0 : base + span * stop,
    ];
    final resolvedAlphas = <double>[
      1.0,
      ...AppEdgeScrim.floatingHeaderSmoothAlphas,
    ];
    return AppEdgeScrim(
      side: AppEdgeScrimSide.top,
      height: scrimHeight,
      stops: resolvedStops,
      alphas: resolvedAlphas,
      scrimColor: scrimColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(top: 0, left: 0, right: 0, child: _buildScrim(context)),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: useSafeArea ? SafeArea(bottom: false, child: header) : header,
        ),
      ],
    );
  }
}

/// 底部柔和渐隐遮罩 + 悬浮底栏叠层
///
/// 与 [AppFloatingHeaderScrim] 对称，用于可滚动列表底部的悬浮操作区，
/// 以向上柔和渐隐替代僵硬的顶部 1px 分割线。
class AppFloatingFooterScrim extends StatelessWidget {
  /// 渐隐遮罩总高度
  final double scrimHeight;

  /// 渐变色停靠点 (默认 `[0.0, 0.74, 1.0]`)
  final List<double> stops;

  /// 中段停靠点不透明度 (默认 `0.92`)
  final double midStopAlpha;

  /// 遮罩底色 (缺省取 `context.colors.cardBackground`)
  final Color? scrimColor;

  /// 是否自动包裹 `SafeArea(top: false)`；桌面卡片/浮窗内部可设为 false
  final bool useSafeArea;

  /// 底部悬浮操作栏内容
  final Widget footer;

  const AppFloatingFooterScrim({
    super.key,
    required this.scrimHeight,
    required this.footer,
    this.stops = const [0.0, 0.74, 1.0],
    this.midStopAlpha = 0.92,
    this.scrimColor,
    this.useSafeArea = true,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: AppEdgeScrim(
            side: AppEdgeScrimSide.bottom,
            height: scrimHeight,
            stops: stops,
            midStopAlpha: midStopAlpha,
            scrimColor: scrimColor,
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: useSafeArea ? SafeArea(top: false, child: footer) : footer,
        ),
      ],
    );
  }
}

/// 锚定浮窗 / 卡片通用的「可滚动主体 + 顶部柔和渐隐悬浮顶栏」组合外壳。
///
/// 统一封装 `Stack` + `AppFloatingHeaderScrim` 骨架，默认采用紧凑三段渐隐参数
/// ([AppEdgeScrim.compactStops] / [AppEdgeScrim.compactMidStopAlpha]) 与
/// `useSafeArea: false`，并通过 [fit] 保留浮窗自适应高度 (`StackFit.loose`) 或
/// 固定高度填充 (`StackFit.expand`) 行为。
class AppFloatingHeaderScrimShell extends StatelessWidget {
  /// 位于渐隐遮罩下方的可滚动主体内容
  final Widget child;

  /// 顶部悬浮头部内容
  final Widget header;

  /// 渐隐遮罩总高度
  final double scrimHeight;

  /// 外层 [Stack] 填充策略（默认 `StackFit.loose` 保持浮窗固有高度）
  final StackFit fit;

  /// 渐变色停靠点（默认 [AppEdgeScrim.compactStops]）
  final List<double> stops;

  /// 中段停靠点不透明度（默认 [AppEdgeScrim.compactMidStopAlpha]）
  final double midStopAlpha;

  /// 遮罩底色（缺省取 `context.colors.cardBackground`）
  final Color? scrimColor;

  /// 是否自动包裹 `SafeArea(bottom: false)`（浮窗默认 `false`）
  final bool useSafeArea;

  const AppFloatingHeaderScrimShell({
    super.key,
    required this.child,
    required this.header,
    required this.scrimHeight,
    this.fit = StackFit.loose,
    this.stops = AppEdgeScrim.compactStops,
    this.midStopAlpha = AppEdgeScrim.compactMidStopAlpha,
    this.scrimColor,
    this.useSafeArea = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppScrollGlassTracker(
      child: Stack(
        fit: fit,
        children: [
          if (fit == StackFit.expand) Positioned.fill(child: child) else child,
          Positioned.fill(
            child: AppFloatingHeaderScrim(
              scrimHeight: scrimHeight,
              stops: stops,
              midStopAlpha: midStopAlpha,
              scrimColor: scrimColor,
              useSafeArea: useSafeArea,
              header: header,
            ),
          ),
        ],
      ),
    );
  }
}

/// 滚动驱动液态玻璃强度作用域：向后代 [AppAdaptiveGlassChrome] 广播 `0.0..1.0` 的
/// 滚动覆盖进度，由局部 [ValueListenableBuilder] 消费，零整树重建。
class AppScrollGlassScope extends InheritedWidget {
  final ValueListenable<double> progress;

  const AppScrollGlassScope({
    super.key,
    required this.progress,
    required super.child,
  });

  static ValueListenable<double>? maybeProgressOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppScrollGlassScope>()
        ?.progress;
  }

  @override
  bool updateShouldNotify(covariant AppScrollGlassScope oldWidget) =>
      oldWidget.progress != progress;
}

/// 滚动偏移感知液态玻璃进度追踪器：
/// 监听首层纵向滚动偏移，将 `0 -> fadeDistance` 映射为 `0.0 -> 1.0` 的平滑玻璃强度，
/// 顶部静止时为 `0.0`（无底托纯通透图标），内容滚入按钮下方后实时浮现液态玻璃托底。
class AppScrollGlassTracker extends StatefulWidget {
  final Widget child;

  /// 从完全通透 (`0.0`) 过渡到全强度玻璃 (`1.0`) 所需的滚动距离（逻辑像素）
  final double fadeDistance;

  /// 监听的滚动方向，默认纵向
  final Axis axis;

  const AppScrollGlassTracker({
    super.key,
    required this.child,
    this.fadeDistance = 40.0,
    this.axis = Axis.vertical,
  });

  @override
  State<AppScrollGlassTracker> createState() => _AppScrollGlassTrackerState();
}

class _AppScrollGlassTrackerState extends State<AppScrollGlassTracker> {
  final ValueNotifier<double> _progressNotifier = ValueNotifier<double>(0.0);
  bool _postFrameScheduled = false;
  double? _pendingProgress;

  @override
  void dispose() {
    _progressNotifier.dispose();
    super.dispose();
  }

  void _updateFromMetrics(ScrollMetrics metrics) {
    if (metrics.axis != widget.axis) return;
    final distance = widget.fadeDistance > 1.0 ? widget.fadeDistance : 1.0;
    final raw = (metrics.extentBefore / distance).clamp(0.0, 1.0);
    final next = AppMotionCurves.out.transform(raw);
    if ((next - _progressNotifier.value).abs() < 0.005 &&
        _pendingProgress == null) {
      return;
    }
    if (_pendingProgress != null && (next - _pendingProgress!).abs() < 0.005) {
      return;
    }

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _pendingProgress = null;
      _progressNotifier.value = next;
      return;
    }

    _pendingProgress = next;
    if (_postFrameScheduled) return;
    _postFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postFrameScheduled = false;
      final pending = _pendingProgress;
      _pendingProgress = null;
      if (!mounted || pending == null) return;
      if ((_progressNotifier.value - pending).abs() >= 0.005) {
        _progressNotifier.value = pending;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _updateFromMetrics(notification.metrics);
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) {
            _updateFromMetrics(notification.metrics);
          }
          return false;
        },
        child: AppScrollGlassScope(
          progress: _progressNotifier,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 滚动感知自适应液态玻璃容器（如顶部悬浮圆形图标按钮组或悬浮胶囊顶栏）：
/// - 自动消费最近的 [AppScrollGlassScope] 或外部传入的 [progressListenable]；
/// - 静止在页面顶部 (`0.0`) 时完全透明消融为无底托极简图标，不抢视野；
/// - 内容滚动经过下方 (`0.0 -> 1.0`) 时平滑浮现实时折射模糊、半透明底色与 45° 菲涅尔高光边；
/// - 滚回顶部时无缝消融回纯图标，零全局重建。
class AppAdaptiveGlassChrome extends StatelessWidget {
  final Widget child;
  final ValueListenable<double>? progressListenable;
  final EdgeInsetsGeometry padding;
  final double radius;
  final AppFloatingDockSurface surface;
  final double? opticalHeight;

  /// 无滚动覆盖时的最低玻璃强度（默认 `0.0` 完全无底托；需始终微弱可见时可设如 `0.15`）
  final double minStrength;

  const AppAdaptiveGlassChrome({
    super.key,
    required this.child,
    this.progressListenable,
    this.padding = EdgeInsets.zero,
    this.radius = AppRadius.pill,
    this.surface = AppFloatingDockSurface.glassPill,
    this.opticalHeight,
    this.minStrength = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final listenable =
        progressListenable ?? AppScrollGlassScope.maybeProgressOf(context);
    if (listenable == null) {
      return AppFloatingDock(
        surface: surface,
        radius: radius,
        padding: padding,
        opticalHeight: opticalHeight,
        glassStrength: 1.0,
        child: child,
      );
    }

    return ValueListenableBuilder<double>(
      valueListenable: listenable,
      builder: (context, progress, cachedChild) {
        final t = (minStrength + (1.0 - minStrength) * progress.clamp(0.0, 1.0))
            .clamp(0.0, 1.0);
        return AppFloatingDock(
          surface: surface,
          radius: radius,
          padding: padding,
          opticalHeight: opticalHeight,
          glassStrength: t,
          child: cachedChild!,
        );
      },
      child: child,
    );
  }
}
