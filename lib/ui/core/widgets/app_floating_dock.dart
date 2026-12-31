import 'dart:async' show Timer;
import 'dart:ui';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 轻量级悬浮毛玻璃动态暂停控制器 (仅驱动局部 ValueListenableBuilder，零全局重建)。
///
/// 在桌面画布平移、缩放、笔刷绘制或历史列表滚动期间暂停实时高斯模糊，
/// 静止后经短暂防抖延迟恢复分组毛玻璃渲染。
class AppFloatingDockMotionController extends ValueNotifier<bool>
    with SafeChangeNotifierMixin {
  final Duration settleDelay;

  int _activeHoldCount = 0;
  Timer? _settleTimer;

  AppFloatingDockMotionController({
    this.settleDelay = const Duration(milliseconds: 140),
  }) : super(false);

  /// 标记持续手势开始 (需与 [endMotion] 成对调用)
  void beginMotion() {
    if (isDisposed) return;
    _activeHoldCount++;
    _settleTimer?.cancel();
    _settleTimer = null;
    if (!value) {
      value = true;
    }
  }

  /// 标记持续手势结束，在所有持锁归零后延迟恢复实时模糊
  void endMotion() {
    if (isDisposed) return;
    if (_activeHoldCount > 0) {
      _activeHoldCount--;
    }
    if (_activeHoldCount == 0 && value) {
      _scheduleRestore();
    }
  }

  /// 脉冲式暂停实时模糊 (适用于滚轮缩放、列表滚动等离散帧事件)
  void pulseMotion() {
    if (isDisposed) return;
    if (!value) {
      value = true;
    }
    if (_activeHoldCount == 0) {
      _scheduleRestore();
    }
  }

  void _scheduleRestore() {
    _settleTimer?.cancel();
    _settleTimer = Timer(settleDelay, () {
      _settleTimer = null;
      if (isDisposed || _activeHoldCount > 0) return;
      if (value) {
        value = false;
      }
    });
  }

  @override
  void dispose() {
    markDisposed();
    _settleTimer?.cancel();
    _settleTimer = null;
    super.dispose();
  }
}

/// 悬浮毛玻璃动态暂停作用域：供画布/滚动容器向后代 [AppFloatingDock] 广播运动状态。
class AppFloatingDockBlurScope extends InheritedWidget {
  /// 为 true 时临时关闭实时 BackdropFilter，切回非模糊半透明降级材质
  final ValueListenable<bool> suspendBlur;

  /// 关闭后，悬浮胶囊始终保留半透明底色，不随滚动启停背景模糊。
  final bool blurPills;

  /// 可选控制器引用，供深层子画布 (如局部修复/自由批注画板) 上报运动事件
  final AppFloatingDockMotionController? controller;

  const AppFloatingDockBlurScope({
    super.key,
    required this.suspendBlur,
    this.blurPills = true,
    this.controller,
    required super.child,
  });

  /// 查找最近的模糊设置及暂停状态。
  static AppFloatingDockBlurScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppFloatingDockBlurScope>();
  }

  /// 查找最近的运动控制器 (不建立 InheritedWidget 依赖，适合事件回调内调用)
  static AppFloatingDockMotionController? maybeControllerOf(
    BuildContext context,
  ) {
    return context
        .getInheritedWidgetOfExactType<AppFloatingDockBlurScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(covariant AppFloatingDockBlurScope oldWidget) {
    return oldWidget.suspendBlur != suspendBlur ||
        oldWidget.blurPills != blurPills ||
        oldWidget.controller != controller;
  }
}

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
/// - [glassPill]：L1 轻质毛玻璃胶囊（桌面实时模糊；移动端自动走无框色阶阴影）
/// - [glassDock]：L1 主悬浮毛玻璃坞（桌面实时模糊；移动端自动走无框色阶阴影）
/// - [tonalPill]：新款无框色阶悬浮药丸（亮色白底 / 暗色抬升底 + L2 自适应阴影，纯扁平回落 1px 描边）
/// - [tonalDock]：新款无框色阶悬浮主坞（亮色白底 / 暗色抬升底 + 强化三层浮空阴影，纯扁平回落 1px 描边）
enum AppFloatingDockSurface { card, glassPill, glassDock, tonalPill, tonalDock }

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

  /// 是否启用毛玻璃背景模糊效果；为 null 时默认跟随 [surface] (glassPill / glassDock 开启，card 关闭)，
  /// 显式传入 false 时在任意材质预设下均彻底关闭实时模糊。
  final bool? enableBlur;

  /// 毛玻璃模糊 Sigma，未指定时按 [surface] 自动选取
  final double? blurSigma;

  /// 可选 BackdropFilter 分组键；未指定时在启用实时模糊时自动通过 [BackdropFilter.grouped] 共享最近的 [BackdropGroup]
  final BackdropKey? backdropKey;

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
    this.enableBlur,
    this.blurSigma,
    this.backdropKey,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = switch (theme.platform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };
    final isTonalSurface =
        surface == AppFloatingDockSurface.tonalPill ||
        surface == AppFloatingDockSurface.tonalDock;
    final isGlassSurface =
        surface == AppFloatingDockSurface.glassPill ||
        surface == AppFloatingDockSurface.glassDock;
    final shouldBlur = isTonalSurface ? false : (enableBlur ?? isGlassSurface);
    final useDesktopGlass = isDesktop && shouldBlur;
    final scope = useDesktopGlass
        ? AppFloatingDockBlurScope.maybeOf(context)
        : null;
    final blurEnabled =
        useDesktopGlass &&
        (surface != AppFloatingDockSurface.glassPill ||
            (scope?.blurPills ?? true));
    final suspendBlur = blurEnabled ? scope?.suspendBlur : null;

    final dockChild = Material(type: MaterialType.transparency, child: child);

    if (suspendBlur == null) {
      return _buildDock(
        context,
        brightness: theme.brightness,
        shouldBlur: shouldBlur,
        useDesktopGlass: useDesktopGlass,
        useRealBlur: blurEnabled,
        dockChild: dockChild,
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: suspendBlur,
      child: dockChild,
      builder: (context, isSuspended, cachedChild) => _buildDock(
        context,
        brightness: theme.brightness,
        shouldBlur: shouldBlur,
        useDesktopGlass: true,
        useRealBlur: !isSuspended,
        dockChild: cachedChild!,
      ),
    );
  }

  Widget _buildDock(
    BuildContext context, {
    required Brightness brightness,
    required bool shouldBlur,
    required bool useDesktopGlass,
    required bool useRealBlur,
    required Widget dockChild,
  }) {
    final colors = context.colors;
    final effectiveSigma =
        blurSigma ??
        switch (surface) {
          AppFloatingDockSurface.glassPill => AppGlass.pillBlurSigma,
          AppFloatingDockSurface.glassDock => AppGlass.dockBlurSigma,
          AppFloatingDockSurface.tonalPill ||
          AppFloatingDockSurface.tonalDock ||
          AppFloatingDockSurface.card => 12.0,
        };
    final isDark = brightness == Brightness.dark;
    final useTonalChrome =
        surface == AppFloatingDockSurface.tonalPill ||
        surface == AppFloatingDockSurface.tonalDock ||
        (!useDesktopGlass &&
            (surface == AppFloatingDockSurface.glassPill ||
                surface == AppFloatingDockSurface.glassDock));
    // 桌面玻璃保持半透明背景采样；新款无框色阶与移动端悬浮件使用实底色阶 + 自适应多层阴影，
    // 纯扁平模式下经 foregroundDecoration 回落 1px 极细边界且零尺寸抖动。
    final rawBg =
        backgroundColor ??
        switch (surface) {
          AppFloatingDockSurface.tonalPill ||
          AppFloatingDockSurface.tonalDock =>
            isDark ? colors.elevatedBackground : colors.cardBackground,
          AppFloatingDockSurface.glassPill =>
            useDesktopGlass
                ? colors.cardBackground.withValues(alpha: isDark ? 0.80 : 0.86)
                : (isDark ? colors.elevatedBackground : colors.cardBackground),
          AppFloatingDockSurface.glassDock =>
            useDesktopGlass
                ? colors.cardBackground.withValues(alpha: isDark ? 0.90 : 0.93)
                : (isDark ? colors.elevatedBackground : colors.cardBackground),
          AppFloatingDockSurface.card =>
            shouldBlur
                ? colors.cardBackground.withValues(
                    alpha: useDesktopGlass ? 0.88 : (isDark ? 0.90 : 0.94),
                  )
                : colors.cardBackground,
        };
    final effectiveShadows =
        shadows ??
        switch (surface) {
          AppFloatingDockSurface.tonalPill => context.shadowSurface,
          AppFloatingDockSurface.tonalDock => context.shadowComposer,
          AppFloatingDockSurface.glassPill =>
            useDesktopGlass
                ? AppGlass.pillShadows(brightness, scale: colors.shadowScale)
                : context.shadowSurface,
          AppFloatingDockSurface.glassDock =>
            useDesktopGlass
                ? AppGlass.dockShadows(brightness, scale: colors.shadowScale)
                : context.shadowPanel,
          AppFloatingDockSurface.card => context.shadowElevated,
        };
    // 无实时背景采样时若外部传入半透明底色与阴影叠加，预混合到画布底避免圆角边缘出现暗边。
    final effectiveBg = !useDesktopGlass && effectiveShadows.isNotEmpty
        ? context.flattenOn(rawBg, colors.canvasBackground)
        : rawBg;
    final Color? effectiveBorder = useTonalChrome
        ? (borderColor ?? context.flatFallbackBorderColor)
        : (borderColor ??
              switch (surface) {
                AppFloatingDockSurface.glassPill ||
                AppFloatingDockSurface.glassDock =>
                  context.flatFallbackBorderColor ??
                      AppGlass.border(brightness),
                AppFloatingDockSurface.card => colors.borderDefault,
                AppFloatingDockSurface.tonalPill ||
                AppFloatingDockSurface.tonalDock =>
                  context.flatFallbackBorderColor,
              });
    final borderRadius = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: borderRadius,
        border: !useTonalChrome && effectiveBorder != null
            ? Border.all(color: effectiveBorder)
            : null,
        boxShadow: useDesktopGlass ? null : effectiveShadows,
      ),
      foregroundDecoration: useTonalChrome && effectiveBorder != null
          ? BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(color: effectiveBorder),
            )
          : null,
      child: dockChild,
    );

    if (useDesktopGlass) {
      final filter = ImageFilter.blur(
        sigmaX: effectiveSigma,
        sigmaY: effectiveSigma,
      );
      final Widget blurred = backdropKey != null
          ? BackdropFilter(
              filter: filter,
              backdropGroupKey: backdropKey,
              enabled: useRealBlur,
              child: content,
            )
          : BackdropFilter.grouped(
              filter: filter,
              enabled: useRealBlur,
              child: content,
            );
      content = RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            boxShadow: effectiveShadows,
          ),
          child: ClipRRect(borderRadius: borderRadius, child: blurred),
        ),
      );
    }

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }

    return content;
  }
}
