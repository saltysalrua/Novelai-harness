import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 边缘柔和渐隐遮罩方向。
enum AppEdgeScrimSide { top, bottom }

/// 纯边缘柔和渐隐遮罩（无内容槽位，不拦截指针事件）。
///
/// 用于紧贴顶部/底部工具区的可滚动内容边缘，替代僵硬的 1px 分割线。
class AppEdgeScrim extends StatelessWidget {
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
    this.height = 20,
    this.stops = const [0.0, 0.55, 1.0],
    this.midStopAlpha = 0.84,
    this.alphas,
    this.scrimColor,
  });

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
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AppEdgeScrim(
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
