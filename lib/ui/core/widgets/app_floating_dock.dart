import 'dart:async' show Timer;
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_glass_shader.dart';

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
/// - [card]：沿用主题卡片底色、独立描边与立体阴影（向后兼容既有调用）
/// - [glassPill]：L1 轻质毛玻璃胶囊（跟随「玻璃效果」开关，开启时全平台实时模糊，关闭时切回实底色阶）
/// - [glassDock]：L1 主悬浮毛玻璃坞（跟随「玻璃效果」开关，开启时全平台实时模糊，关闭时切回实底色阶）
/// - [tonalPill]：显式纯色阶悬浮药丸（不启用实时模糊，亮色白底 / 暗色抬升底 + 自适应阴影 + 独立描边）
/// - [tonalDock]：显式纯色阶悬浮主坞（不启用实时模糊，亮色白底 / 暗色抬升底 + 强化浮空阴影 + 独立描边）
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

  /// 可选光学倒角参考高度（逻辑像素 dp）；缺省按 [surface] 自动选取，
  /// 用于对齐 MaterialGlass `sizedFor(height)` 倒角缩放。
  final double? opticalHeight;

  /// 玻璃/浮层表面连续显现强度（`0.0` 完全通透消融 → `1.0` 全强度材质），
  /// 用于滚动感知顶栏与液态形变外壳的平滑渐显/消散，默认 `1.0` 保持既有行为不变。
  final double glassStrength;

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
    this.opticalHeight,
    this.glassStrength = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTonalSurface =
        surface == AppFloatingDockSurface.tonalPill ||
        surface == AppFloatingDockSurface.tonalDock;
    final isGlassSurface =
        surface == AppFloatingDockSurface.glassPill ||
        surface == AppFloatingDockSurface.glassDock;
    final glassEffectEnabled = context.isGlassEffectEnabled;
    final shouldBlur =
        !isTonalSurface && glassEffectEnabled && (enableBlur ?? isGlassSurface);
    final useGlass = shouldBlur;

    final dockChild = Material(type: MaterialType.transparency, child: child);

    // 单 Pass Impeller 液态玻璃不再在滚动期间启停 BackdropFilter，
    // 彻底消除历史侧栏与画布滚动时玻璃闪灭/卡没的问题。
    return _buildDock(
      context,
      brightness: theme.brightness,
      shouldBlur: shouldBlur,
      useGlass: useGlass,
      dockChild: dockChild,
    );
  }

  Widget _buildDock(
    BuildContext context, {
    required Brightness brightness,
    required bool shouldBlur,
    required bool useGlass,
    required Widget dockChild,
  }) {
    final colors = context.colors;
    final blurIntensity = context.glassBlurIntensity;
    final refractionIntensity = context.glassRefractionIntensity;
    final tintEnabled = context.isGlassTintEnabled;
    final effectiveSigma =
        blurSigma ??
        switch (surface) {
          AppFloatingDockSurface.glassPill => AppGlass.resolveBlurSigma(
            blurIntensity,
            isDock: false,
          ),
          AppFloatingDockSurface.glassDock => AppGlass.resolveBlurSigma(
            blurIntensity,
            isDock: true,
          ),
          AppFloatingDockSurface.tonalPill ||
          AppFloatingDockSurface.tonalDock ||
          AppFloatingDockSurface.card => AppGlass.resolveBlurSigma(
            blurIntensity,
            isDock: false,
          ),
        };
    final isDark = brightness == Brightness.dark;
    final useTonalChrome =
        surface == AppFloatingDockSurface.tonalPill ||
        surface == AppFloatingDockSurface.tonalDock ||
        (!useGlass &&
            (surface == AppFloatingDockSurface.glassPill ||
                surface == AppFloatingDockSurface.glassDock));

    // 开启玻璃效果时支持 MD3 强调色柔和染色 + 模糊程度自适应不透明度；
    // 关闭玻璃效果或纯色阶预设时切回实底色阶 + 自适应多层阴影。
    final glassBaseColor = AppGlass.resolveTintColor(
      baseColor: backgroundColor ?? colors.cardBackground,
      primaryColor: colors.primary,
      brightness: brightness,
      tintEnabled: tintEnabled && backgroundColor == null,
    );
    final glassAlpha = backgroundColor != null
        ? backgroundColor!.a
        : switch (surface) {
            AppFloatingDockSurface.glassPill => AppGlass.resolveSurfaceAlpha(
              brightness,
              blurIntensity,
              isDock: false,
            ),
            AppFloatingDockSurface.glassDock => AppGlass.resolveSurfaceAlpha(
              brightness,
              blurIntensity,
              isDock: true,
            ),
            AppFloatingDockSurface.card => AppGlass.cardBlurAlpha,
            AppFloatingDockSurface.tonalPill ||
            AppFloatingDockSurface.tonalDock => 1.0,
          };

    final rawBg =
        backgroundColor ??
        switch (surface) {
          AppFloatingDockSurface.tonalPill ||
          AppFloatingDockSurface.tonalDock =>
            isDark ? colors.elevatedBackground : colors.cardBackground,
          AppFloatingDockSurface.glassPill =>
            useGlass
                ? glassBaseColor.withValues(alpha: glassAlpha)
                : (isDark ? colors.elevatedBackground : colors.cardBackground),
          AppFloatingDockSurface.glassDock =>
            useGlass
                ? glassBaseColor.withValues(alpha: glassAlpha)
                : (isDark ? colors.elevatedBackground : colors.cardBackground),
          AppFloatingDockSurface.card =>
            shouldBlur
                ? glassBaseColor.withValues(alpha: glassAlpha)
                : colors.cardBackground,
        };
    final clampedStrength = glassStrength.clamp(0.0, 1.0);
    final rawShadows =
        shadows ??
        switch (surface) {
          AppFloatingDockSurface.tonalPill => context.shadowSurface,
          AppFloatingDockSurface.tonalDock => context.shadowComposer,
          AppFloatingDockSurface.glassPill =>
            useGlass
                ? AppGlass.pillShadows(brightness, scale: colors.shadowScale)
                : context.shadowSurface,
          AppFloatingDockSurface.glassDock =>
            useGlass
                ? AppGlass.dockShadows(brightness, scale: colors.shadowScale)
                : context.shadowPanel,
          AppFloatingDockSurface.card => context.shadowElevated,
        };
    final List<BoxShadow> effectiveShadows = clampedStrength >= 0.999
        ? rawShadows
        : (clampedStrength <= 0.005 || rawShadows.isEmpty
              ? const <BoxShadow>[]
              : <BoxShadow>[
                  for (final s in rawShadows)
                    s.copyWith(
                      color: s.color.withValues(
                        alpha: (s.color.a * clampedStrength).clamp(0.0, 1.0),
                      ),
                    ),
                ]);
    // 无实时背景采样时若外部传入半透明底色与阴影叠加，预混合到画布底避免圆角边缘出现暗边。
    final flattenedBg = !useGlass && effectiveShadows.isNotEmpty
        ? context.flattenOn(rawBg, colors.canvasBackground)
        : rawBg;
    final effectiveBg = clampedStrength >= 0.999
        ? flattenedBg
        : (clampedStrength <= 0.005
              ? Colors.transparent
              : flattenedBg.withValues(
                  alpha: (flattenedBg.a * clampedStrength).clamp(0.0, 1.0),
                ));
    final Color? rawBorder = useTonalChrome
        ? (borderColor ?? context.surfaceBorderColor)
        : (borderColor ??
              switch (surface) {
                AppFloatingDockSurface.glassPill ||
                AppFloatingDockSurface.glassDock =>
                  context.showSurfaceBorders
                      ? AppGlass.border(brightness)
                      : null,
                AppFloatingDockSurface.card => context.surfaceBorderColor,
                AppFloatingDockSurface.tonalPill ||
                AppFloatingDockSurface.tonalDock => context.surfaceBorderColor,
              });
    final Color? effectiveBorder = rawBorder == null
        ? null
        : (clampedStrength >= 0.999
              ? rawBorder
              : (clampedStrength <= 0.005
                    ? null
                    : rawBorder.withValues(
                        alpha: (rawBorder.a * clampedStrength).clamp(0.0, 1.0),
                      )));
    final borderRadius = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        // 启用玻璃管线时由 AppGlassBackdrop 统一承担染色背景与折射着色器混合，避免双重叠色。
        color: useGlass ? null : effectiveBg,
        borderRadius: borderRadius,
        border: !useTonalChrome && effectiveBorder != null
            ? Border.all(color: effectiveBorder)
            : null,
        boxShadow: useGlass ? null : effectiveShadows,
      ),
      foregroundDecoration: useTonalChrome && effectiveBorder != null
          ? BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(color: effectiveBorder),
            )
          : null,
      child: dockChild,
    );

    if (useGlass) {
      final blurred = AppGlassBackdrop(
        radius: radius,
        blurSigma: effectiveSigma,
        tintColor: glassBaseColor,
        tintAlpha: glassAlpha,
        refractionIntensity: refractionIntensity,
        brightness: brightness,
        opticalHeight: opticalHeight,
        strength: clampedStrength,
        child: content,
      );
      // 玻璃表面必须使用挖空内部的外阴影绘制器：
      // Flutter 默认 BoxShadow 会填满整个圆角矩形内部，导致 BackdropFilter 把自己的黑阴影
      // 采进玻璃里变脏灰发黑；挖空后阴影只落在胶囊外部，玻璃内部保持纯净通透。
      content = RepaintBoundary(
        child: CustomPaint(
          painter: effectiveShadows.isNotEmpty
              ? _HollowGlassShadowPainter(
                  radius: radius,
                  shadows: effectiveShadows,
                )
              : null,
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

/// 挖空胶囊内部的外阴影绘制器（零 saveLayer，防止玻璃 BackdropFilter 采进自身黑阴影变脏灰）
class _HollowGlassShadowPainter extends CustomPainter {
  final double radius;
  final List<BoxShadow> shadows;

  const _HollowGlassShadowPainter({
    required this.radius,
    required this.shadows,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || shadows.isEmpty) return;
    final clampedRadius = math.min(radius, size.shortestSide * 0.5);
    final rect = Offset.zero & size;
    final innerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(clampedRadius),
    );

    var maxReach = 0.0;
    for (final s in shadows) {
      final reach =
          s.blurRadius * 2.5 +
          s.spreadRadius.abs() +
          math.max(s.offset.dx.abs(), s.offset.dy.abs());
      if (reach > maxReach) maxReach = reach;
    }

    final outerRect = rect.inflate(maxReach + 8.0);
    final hollowClip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(outerRect)
      ..addRRect(innerRRect);

    canvas.save();
    canvas.clipPath(hollowClip);
    for (final s in shadows) {
      final shadowRRect = innerRRect.shift(s.offset).inflate(s.spreadRadius);
      canvas.drawRRect(shadowRRect, s.toPaint());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HollowGlassShadowPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.shadows != shadows;
}
