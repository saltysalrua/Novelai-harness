import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 统一浮动操作坞与悬浮工具栏容器 (Floating Dock / Floating Toolbar)
///
/// 代码证据出处：
/// - `generate_dock.dart:63-75` (画板底部生成操作坞)
/// - `board_toolbar.dart:40-55` (画板顶部漫游/便利贴工具条)
/// - `inpaint_canvas_overlay.dart:767-780` (局部修复底部悬浮操作坞)
/// - `freeform_annotation_board.dart:430-445` (自由便签悬浮工具栏)
///
/// 核心职责：
/// 统一悬浮工具条的背景层级、边框、自适应立体阴影与圆角标尺，可选毛玻璃质感，
/// 消除业务层重复拼接 `BoxDecoration` 与硬编码阴影。
/// 悬浮容器材质预设：
/// - [card]：沿用主题卡片底色、默认描边与立体阴影（向后兼容既有调用）
/// - [glassPill]：L1 轻质毛玻璃胶囊（顶部状态/快捷条，sigma=18）
/// - [glassDock]：L1 主悬浮毛玻璃坞（底部主操作坞/输入坞，sigma=22）
enum AppFloatingDockSurface { card, glassPill, glassDock }

class AppFloatingDock extends StatelessWidget {
  /// 坞内子组件 (通常为 Row 或 Column 组合的工具项)
  final Widget child;

  /// 内边距，默认为 [AppSpacing.sm] (8px)
  final EdgeInsetsGeometry padding;

  /// 外边距，默认为空
  final EdgeInsetsGeometry? margin;

  /// 圆角半径，默认为 [AppRadius.md] (8px)
  final double radius;

  /// 自定义阴影；若未提供则按 [surface] 与主题亮度自动解析
  final List<BoxShadow>? shadows;

  /// 自定义背景色；若未提供则按 [surface] 与主题亮度自动解析
  final Color? backgroundColor;

  /// 自定义边框颜色；若未提供则按 [surface] 与主题亮度自动解析
  final Color? borderColor;

  /// 悬浮表面材质预设 (默认 [AppFloatingDockSurface.card])
  final AppFloatingDockSurface surface;

  /// 是否启用毛玻璃背景模糊效果 (glassPill / glassDock 预设默认开启)
  final bool enableBlur;

  /// 毛玻璃模糊 Sigma，未指定时按 [surface] 自动选取
  final double? blurSigma;

  const AppFloatingDock({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.sm),
    this.margin,
    this.radius = AppRadius.md,
    this.shadows,
    this.backgroundColor,
    this.borderColor,
    this.surface = AppFloatingDockSurface.card,
    this.enableBlur = false,
    this.blurSigma,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final isDesktop = switch (theme.platform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };
    final isGlassSurface = surface != AppFloatingDockSurface.card;
    final shouldBlur = enableBlur || isGlassSurface;
    // 移动端彻底关闭实时 BackdropFilter，消除滚动/切页期间高频 saveLayer 高斯模糊开销
    final useRealBlur = isDesktop && shouldBlur;
    final effectiveSigma =
        blurSigma ??
        switch (surface) {
          AppFloatingDockSurface.glassPill => AppGlass.pillBlurSigma,
          AppFloatingDockSurface.glassDock => AppGlass.dockBlurSigma,
          AppFloatingDockSurface.card => 12.0,
        };
    final isDark = brightness == Brightness.dark;
    final effectiveBg =
        backgroundColor ??
        switch (surface) {
          AppFloatingDockSurface.glassPill => colors.cardBackground.withValues(
            alpha: useRealBlur
                ? (isDark ? 0.80 : 0.86)
                : (isDark ? 0.90 : 0.94),
          ),
          AppFloatingDockSurface.glassDock => colors.cardBackground.withValues(
            alpha: useRealBlur
                ? (isDark ? 0.90 : 0.93)
                : (isDark ? 0.90 : 0.94),
          ),
          AppFloatingDockSurface.card =>
            shouldBlur
                ? colors.cardBackground.withValues(
                    alpha: useRealBlur ? 0.88 : (isDark ? 0.90 : 0.94),
                  )
                : colors.cardBackground,
        };
    final effectiveBorder =
        borderColor ??
        switch (surface) {
          AppFloatingDockSurface.glassPill ||
          AppFloatingDockSurface.glassDock => AppGlass.border(brightness),
          AppFloatingDockSurface.card => colors.borderDefault,
        };
    final effectiveShadows =
        shadows ??
        switch (surface) {
          AppFloatingDockSurface.glassPill =>
            useRealBlur
                ? AppGlass.pillShadows(brightness)
                : AppGlass.mobilePillShadows(brightness),
          AppFloatingDockSurface.glassDock =>
            useRealBlur
                ? AppGlass.dockShadows(brightness)
                : AppGlass.mobileDockShadows(brightness),
          AppFloatingDockSurface.card => context.shadowElevated,
        };
    final borderRadius = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: borderRadius,
        border: Border.all(color: effectiveBorder),
        boxShadow: useRealBlur ? null : effectiveShadows,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );

    if (useRealBlur) {
      content = RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            boxShadow: effectiveShadows,
          ),
          child: ClipRRect(
            borderRadius: borderRadius,
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: effectiveSigma,
                sigmaY: effectiveSigma,
              ),
              child: content,
            ),
          ),
        ),
      );
    }

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }

    return content;
  }
}
