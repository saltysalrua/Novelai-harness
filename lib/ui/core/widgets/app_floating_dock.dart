import 'dart:async' show Timer;
import 'dart:math' as math;
import 'dart:ui' as ui;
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

  /// 未指定 [backdropKey] 时是否加入外层 [BackdropGroup] 共享背景快照。
  /// 动画频繁缩放/显现的浮层（如画布历史浮岛）建议设为 `false`，避免污染同组静态毛玻璃胶囊。
  final bool groupedBackdrop;

  /// 玻璃/浮层表面连续显现强度（`0.0` 完全通透消融 → `1.0` 全强度材质），
  /// 用于在展开/收起过渡时直接驱动模糊半径、底色、光学高光与阴影渐显，
  /// 避免在 [BackdropFilter] 外层包裹 `Opacity`/`FadeTransition` 触发 `saveLayer` 隔断背景采样。
  final double glassStrength;

  /// 可选玻璃显现动画；在开启实时模糊时直接由内部硬件合成层驱动外阴影、底色、高光与内容淡入，
  /// 保持 `BackdropFilter` 模糊半径恒定且零逐帧重建/重绘，消除移动端展开掉帧与结束闪烁。
  final Animation<double>? revealOpacity;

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
    this.groupedBackdrop = true,
    this.glassStrength = 1.0,
    this.revealOpacity,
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

    // 硬件多级高斯模糊在滚动/交互期间保持连续开启，避免历史侧栏与画布滚动时玻璃闪灭。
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
        (!useGlass &&
            (surface == AppFloatingDockSurface.glassPill ||
                surface == AppFloatingDockSurface.glassDock));
    // 开启玻璃效果时保持半透明背景采样；关闭或纯色阶预设时切回实底色阶 + 自适应多层阴影，
    // 描边完全由独立的「界面描边」开关控制。
    final rawBg =
        backgroundColor ??
        switch (surface) {
          AppFloatingDockSurface.tonalPill ||
          AppFloatingDockSurface.tonalDock =>
            isDark ? colors.elevatedBackground : colors.cardBackground,
          AppFloatingDockSurface.glassPill =>
            useGlass
                ? colors.cardBackground.withValues(
                    alpha: AppGlass.pillAlpha(brightness),
                  )
                : (isDark ? colors.elevatedBackground : colors.cardBackground),
          AppFloatingDockSurface.glassDock =>
            useGlass
                ? colors.cardBackground.withValues(
                    alpha: AppGlass.dockAlpha(brightness),
                  )
                : (isDark ? colors.elevatedBackground : colors.cardBackground),
          AppFloatingDockSurface.card =>
            shouldBlur
                ? colors.cardBackground.withValues(
                    alpha: AppGlass.cardBlurAlpha,
                  )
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
        color: effectiveBg,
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

    if (useGlass && revealOpacity != null) {
      final reveal = revealOpacity!;
      final filter = ui.ImageFilter.blur(
        sigmaX: effectiveSigma,
        sigmaY: effectiveSigma,
        tileMode: ui.TileMode.clamp,
      );
      final border = !useTonalChrome && rawBorder != null
          ? Border.all(color: rawBorder)
          : null;
      final effectivePadding = border != null
          ? padding.add(border.dimensions)
          : padding;
      final glassBody = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: reveal,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: rawBg,
                    borderRadius: borderRadius,
                    border: border,
                  ),
                ),
              ),
            ),
          ),
          FadeTransition(
            opacity: reveal,
            child: RepaintBoundary(
              child: Padding(padding: effectivePadding, child: dockChild),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: reveal,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _GlassRimPainter(
                      radius: radius,
                      brightness: brightness,
                      strength: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
      final Widget blurred = backdropKey != null
          ? BackdropFilter(
              filter: filter,
              backdropGroupKey: backdropKey,
              child: glassBody,
            )
          : (groupedBackdrop
                ? BackdropFilter.grouped(filter: filter, child: glassBody)
                : BackdropFilter(filter: filter, child: glassBody));
      // 外阴影与光学高光各缓存于独立 RepaintBoundary，由 FadeTransition 在合成层渐显：
      // 整个展开/收起动画期间阴影与高光仅光栅化 1 次，且不包裹 BackdropFilter 隔断背景采样。
      content = Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          if (rawShadows.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: reveal,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _HollowGlassShadowPainter(
                        radius: radius,
                        shadows: rawShadows,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ClipRRect(borderRadius: borderRadius, child: blurred),
        ],
      );
    } else if (useGlass) {
      final animatedSigma = (effectiveSigma * clampedStrength).clamp(0.0, 48.0);
      final filter = ui.ImageFilter.blur(
        sigmaX: animatedSigma,
        sigmaY: animatedSigma,
        tileMode: ui.TileMode.clamp,
      );
      final rimmedContent = CustomPaint(
        foregroundPainter: clampedStrength > 0.01
            ? _GlassRimPainter(
                radius: radius,
                brightness: brightness,
                strength: clampedStrength,
              )
            : null,
        child: content,
      );
      final Widget blurred = backdropKey != null
          ? BackdropFilter(
              filter: filter,
              backdropGroupKey: backdropKey,
              enabled: animatedSigma > 0.05,
              child: rimmedContent,
            )
          : (groupedBackdrop
                ? BackdropFilter.grouped(
                    filter: filter,
                    enabled: animatedSigma > 0.05,
                    child: rimmedContent,
                  )
                : BackdropFilter(
                    filter: filter,
                    enabled: animatedSigma > 0.05,
                    child: rimmedContent,
                  ));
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

/// 玻璃表面多层光学倒角高光绘制器（内聚于 AppFloatingDock）：
/// 1. 35° 斜向体表曲面透光光泽；
/// 2. 柔焦内倒角折射宽带（中段归零断开，非生硬白框）；
/// 3. 极克制底侧暗切面建立明暗厚度感；
/// 4. 0.75px 局域化镜面掠射弧（仅在左上/右下转角微亮，暗色模式零彩色外发光）。
class _GlassRimPainter extends CustomPainter {
  final double radius;
  final Brightness brightness;
  final double strength;

  const _GlassRimPainter({
    required this.radius,
    required this.brightness,
    this.strength = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strength <= 0.01) return;
    final isDark = brightness == Brightness.dark;
    final rimStrength = (isDark ? 0.36 : 0.58) * strength.clamp(0.0, 1.0);
    if (rimStrength <= 0.01) return;
    const rimFloor = 0.16;
    const specularColor = AppChromeColors.white;
    const shadowColor = AppChromeColors.black;
    final opticalGain = math.pow(rimStrength, 0.85).toDouble();

    final bounds = Offset.zero & size;
    final clampedRadius = math.min(radius, size.shortestSide * 0.5);
    final insetRect = bounds.deflate(0.55);
    final rrect = RRect.fromRectAndRadius(
      insetRect,
      Radius.circular(math.max(0.0, clampedRadius - 0.55)),
    );
    final outlinePath = Path()..addRRect(rrect);

    canvas.save();
    canvas.clipPath(outlinePath);

    // 1. 35° 斜向曲面体表光泽
    final topSheenAlpha = (opticalGain * (isDark ? 0.075 : 0.20)).clamp(
      0.0,
      isDark ? 0.095 : 0.24,
    );
    final bounceSheenAlpha = (opticalGain * (isDark ? 0.032 : 0.085)).clamp(
      0.0,
      isDark ? 0.045 : 0.11,
    );
    final sheenPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = ui.Gradient.linear(
        Offset(bounds.left + bounds.width * 0.12, bounds.top),
        Offset(bounds.left + bounds.width * 0.88, bounds.bottom),
        <Color>[
          specularColor.withValues(alpha: topSheenAlpha),
          specularColor.withValues(alpha: topSheenAlpha * 0.24),
          specularColor.withValues(alpha: 0.0),
          specularColor.withValues(alpha: 0.0),
          specularColor.withValues(alpha: bounceSheenAlpha),
        ],
        const <double>[0.0, 0.22, 0.48, 0.78, 1.0],
      );
    canvas.drawRect(bounds, sheenPaint);

    // 2. 柔焦内倒角折射宽带
    final bevelWidth = (bounds.shortestSide * 0.11).clamp(3.2, 6.5);
    final bevelBlur = (bevelWidth * 0.62).clamp(2.0, 4.2);
    final bevelAlpha = (opticalGain * (isDark ? 0.14 : 0.30)).clamp(
      0.0,
      isDark ? 0.18 : 0.34,
    );
    final bevelMidAlpha = (bevelAlpha * rimFloor * 0.28).clamp(0.0, 0.04);
    final innerBevelPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = bevelWidth
      ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, bevelBlur)
      ..shader = ui.Gradient.linear(
        bounds.topLeft,
        bounds.bottomRight,
        <Color>[
          specularColor.withValues(alpha: bevelAlpha),
          specularColor.withValues(alpha: bevelAlpha * 0.38),
          specularColor.withValues(alpha: bevelMidAlpha),
          specularColor.withValues(alpha: 0.0),
          specularColor.withValues(alpha: bevelMidAlpha),
          specularColor.withValues(alpha: bevelAlpha * 0.32),
          specularColor.withValues(alpha: bevelAlpha * 0.78),
        ],
        const <double>[0.0, 0.14, 0.30, 0.50, 0.70, 0.86, 1.0],
      );
    canvas.drawPath(outlinePath, innerBevelPaint);

    // 3. 极微暗色物理切面折射沟
    final edgeDepthAlpha = (opticalGain * (isDark ? 0.18 : 0.065)).clamp(
      0.0,
      isDark ? 0.22 : 0.08,
    );
    final edgeDepthPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 1.2)
      ..shader = ui.Gradient.linear(
        bounds.topCenter,
        bounds.bottomCenter,
        <Color>[
          shadowColor.withValues(alpha: 0.0),
          shadowColor.withValues(alpha: 0.0),
          shadowColor.withValues(alpha: edgeDepthAlpha),
        ],
        const <double>[0.0, 0.55, 1.0],
      );
    canvas.drawPath(outlinePath, edgeDepthPaint);

    // 4. 局域化极细镜面掠射弧（0.75px）
    final glintPeakAlpha = (opticalGain * (isDark ? 0.32 : 0.54)).clamp(
      0.0,
      isDark ? 0.36 : 0.58,
    );
    final glintPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..shader = ui.Gradient.linear(
        bounds.topLeft,
        bounds.bottomRight,
        <Color>[
          specularColor.withValues(alpha: glintPeakAlpha),
          specularColor.withValues(alpha: glintPeakAlpha * 0.28),
          specularColor.withValues(alpha: 0.0),
          specularColor.withValues(alpha: 0.0),
          specularColor.withValues(alpha: glintPeakAlpha * 0.20),
          specularColor.withValues(alpha: glintPeakAlpha * 0.70),
        ],
        const <double>[0.0, 0.11, 0.24, 0.76, 0.89, 1.0],
      );
    canvas.drawPath(outlinePath, glintPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.brightness != brightness ||
      oldDelegate.strength != strength;
}
