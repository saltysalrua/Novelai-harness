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
    final isGlassSurface = surface != AppFloatingDockSurface.card;
    final shouldBlur = enableBlur ?? isGlassSurface;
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
          AppFloatingDockSurface.card => 12.0,
        };
    final isDark = brightness == Brightness.dark;
    // 桌面玻璃的底色与阴影独立于背景采样，保持静止与运动时的材质一致。
    final rawBg =
        backgroundColor ??
        switch (surface) {
          AppFloatingDockSurface.glassPill => colors.cardBackground.withValues(
            alpha: useDesktopGlass
                ? (isDark ? 0.80 : 0.86)
                : (isDark ? 0.90 : 0.94),
          ),
          AppFloatingDockSurface.glassDock => colors.cardBackground.withValues(
            alpha: useDesktopGlass
                ? (isDark ? 0.90 : 0.93)
                : (isDark ? 0.90 : 0.94),
          ),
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
          AppFloatingDockSurface.glassPill =>
            useDesktopGlass
                ? AppGlass.pillShadows(brightness)
                : AppGlass.mobilePillShadows(brightness),
          AppFloatingDockSurface.glassDock =>
            useDesktopGlass
                ? AppGlass.dockShadows(brightness)
                : AppGlass.mobileDockShadows(brightness),
          AppFloatingDockSurface.card => context.shadowElevated,
        };
    // 移动端没有实时背景采样。半透明填充与阴影叠加时，Skia / Impeller
    // 会把阴影透过填充混合到圆角边缘，形成黑边。先把表面和画布预混合为
    // 不透明颜色，再绘制阴影，确保阴影只落在表面外侧。
    final effectiveBg =
        !useDesktopGlass && effectiveShadows.isNotEmpty && rawBg.a < 1.0
        ? Color.alphaBlend(rawBg, colors.canvasBackground)
        : rawBg;
    final effectiveBorder =
        borderColor ??
        switch (surface) {
          AppFloatingDockSurface.glassPill ||
          AppFloatingDockSurface.glassDock =>
            !useDesktopGlass && !isDark
                ? colors.borderSubtle
                : AppGlass.border(brightness),
          AppFloatingDockSurface.card => colors.borderDefault,
        };
    final borderRadius = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: borderRadius,
        border: Border.all(color: effectiveBorder),
        boxShadow: useDesktopGlass ? null : effectiveShadows,
      ),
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
