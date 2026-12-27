import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 边缘柔和渐隐遮罩方向。
enum AppEdgeScrimSide { top, bottom }

/// 纯边缘柔和渐隐遮罩（无内容槽位，不拦截指针事件）。
///
/// 用于紧贴顶部/底部工具区的可滚动内容边缘，替代僵硬的 1px 分割线。
class AppEdgeScrim extends StatelessWidget {
  /// 14.0 - 紧凑边缘渐隐高度（明细列表顶边、桌面聊天流底边）
  static const double heightXs = 14.0;

  /// 18.0 - 轻柔边缘渐隐高度（会话列表顶边）
  static const double heightSm = 18.0;

  /// 20.0 - 标准边缘渐隐高度（默认渐隐、设置页与修复面板）
  static const double heightMd = 20.0;

  /// 24.0 - 宽松边缘渐隐高度（参数面板底部过渡）
  static const double heightLg = 24.0;

  /// 桌面端/浮窗紧凑三段渐隐停靠点
  static const List<double> compactStops = [0.0, 0.72, 1.0];

  /// 桌面端/浮窗紧凑渐隐中段不透明度
  static const double compactMidStopAlpha = 0.92;

  /// 五段非线性抗马赫带平滑渐隐停靠点
  static const List<double> smoothStops = [0.0, 0.25, 0.55, 0.82, 1.0];

  /// 五段非线性抗马赫带平滑渐隐不透明度序列
  static const List<double> smoothAlphas = [1.0, 0.72, 0.35, 0.10, 0.0];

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

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: smooth
              ? AppEdgeScrim.smooth(
                  side: AppEdgeScrimSide.top,
                  height: scrimHeight,
                  scrimColor: scrimColor,
                )
              : AppEdgeScrim(
                  side: AppEdgeScrimSide.top,
                  height: scrimHeight,
                  stops: stops,
                  midStopAlpha: midStopAlpha,
                  scrimColor: scrimColor,
                ),
        ),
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
    return Stack(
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
    );
  }
}
