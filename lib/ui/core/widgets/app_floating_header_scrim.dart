import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 顶部柔和渐隐遮罩 + 悬浮 [SafeArea] 头部叠层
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

  /// 顶部悬浮头部内容 (自动包裹 `SafeArea(bottom: false)`)
  final Widget header;

  const AppFloatingHeaderScrim({
    super.key,
    required this.scrimHeight,
    required this.header,
    this.stops = const [0.0, 0.74, 1.0],
    this.midStopAlpha = 0.92,
    this.scrimColor,
  });

  @override
  Widget build(BuildContext context) {
    final baseColor = scrimColor ?? context.colors.cardBackground;
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: scrimHeight,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: stops,
                  colors: [
                    baseColor,
                    baseColor.withValues(alpha: midStopAlpha),
                    baseColor.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(bottom: false, child: header),
        ),
      ],
    );
  }
}
