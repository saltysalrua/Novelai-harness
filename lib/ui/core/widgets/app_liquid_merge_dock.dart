import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_glass_shader.dart';

/// 液态玻璃动态融桥容器（移植自 MaterialGlass `motion.md §1, §2, §4, §5`）
///
/// 核心动效哲学：**动时粘连、静时利落（Gooey in motion, crisp at rest）**。
/// - 静止时（`t = 0` 或 `t = 1`）：`mergeRadius = 0`，主胶囊与卫星胶囊各自锐利独立；
/// - 展开/收起途中：卫星胶囊从主胶囊边缘以圆珠形态拉出双侧凹弧液态粘桥（钟形曲线 `4t(1-t)`），
///   整个融合外轮廓共享同一片磨砂背景、柔和染色、45° 菲涅尔镜面高光与挖空外阴影；
/// - 展开使用轻柔过冲弹簧、收起使用无回弹平滑弹簧，中途打断保留速度原地丝滑反转；
/// - 内容在前 25% 收起阶段率先淡出、展开后段浮现，绝不让文字/图标踩在液态粘桥上；
/// - **动效独立于玻璃开关**：关闭玻璃效果时自动切为实底色阶，液态融桥变形动画照常运行。
class AppLiquidMergeDock extends StatefulWidget {
  /// 常驻主胶囊内容
  final Widget primary;

  /// 条件展开的卫星胶囊内容
  final Widget secondary;

  /// 卫星胶囊是否处于展开态
  final bool expanded;

  /// 卫星胶囊相对主胶囊的飞出方向（默认向右；工具栏下方笔刷胶囊可用 [AxisDirection.down]）
  final AxisDirection direction;

  /// 展开静止态下主胶囊与卫星胶囊之间的净间距，默认 [AppSpacing.sm] (8.0)
  final double gap;

  /// 主胶囊内边距
  final EdgeInsetsGeometry primaryPadding;

  /// 卫星胶囊内边距
  final EdgeInsetsGeometry secondaryPadding;

  /// 主胶囊圆角半径，默认 [AppRadius.pill]
  final double primaryRadius;

  /// 卫星胶囊圆角半径，默认 [AppRadius.pill]
  final double secondaryRadius;

  /// 表面材质预设（默认 [AppFloatingDockSurface.glassDock]）
  final AppFloatingDockSurface surface;

  /// 融桥最大拉丝作用距离（逻辑像素 dp），默认 34.0
  final double maxBridgeReach;

  const AppLiquidMergeDock({
    super.key,
    required this.primary,
    required this.secondary,
    required this.expanded,
    this.direction = AxisDirection.right,
    this.gap = AppSpacing.sm,
    this.primaryPadding = const EdgeInsets.all(AppSpacing.xsSm),
    this.secondaryPadding = const EdgeInsets.all(AppSpacing.xsSm),
    this.primaryRadius = AppRadius.pill,
    this.secondaryRadius = AppRadius.pill,
    this.surface = AppFloatingDockSurface.glassDock,
    this.maxBridgeReach = 34.0,
  });

  @override
  State<AppLiquidMergeDock> createState() => _AppLiquidMergeDockState();
}

class _AppLiquidMergeDockState extends State<AppLiquidMergeDock>
    with SingleTickerProviderStateMixin {
  static final SpringDescription _expandSpring =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 210.0,
        ratio: 0.72,
      );
  static final SpringDescription _collapseSpring =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 260.0,
        ratio: 1.0,
      );

  late final AnimationController _expansionController;
  bool _reduceMotion = false;
  Size _primarySize = Size.zero;
  Size _secondarySize = Size.zero;

  @override
  void initState() {
    super.initState();
    _expansionController = AnimationController.unbounded(
      vsync: this,
      value: widget.expanded ? 1.0 : 0.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _expansionController.stop();
      _expansionController.value = widget.expanded ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppLiquidMergeDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded) {
      _animateTo(widget.expanded ? 1.0 : 0.0);
    }
  }

  void _animateTo(double target) {
    if (_reduceMotion) {
      _expansionController.stop();
      _expansionController.value = target;
      return;
    }
    final spring = target > 0.5 ? _expandSpring : _collapseSpring;
    _expansionController.animateWith(
      SpringSimulation(
        spring,
        _expansionController.value,
        target,
        _expansionController.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _expansionController.dispose();
    super.dispose();
  }

  void _onPrimarySize(Size size) {
    if (_primarySize == size || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _primarySize != size) {
        setState(() => _primarySize = size);
      }
    });
  }

  void _onSecondarySize(Size size) {
    if (_secondarySize == size || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _secondarySize != size) {
        setState(() => _secondarySize = size);
      }
    });
  }

  bool get _isHorizontal =>
      widget.direction == AxisDirection.left ||
      widget.direction == AxisDirection.right;

  /// 根据当前单驱动进度 [rawExpansion] 计算主胶囊、卫星胶囊矩形与融桥权重
  ({
    Size totalSize,
    Rect primaryRect,
    Rect secondaryRect,
    double mergeBell,
    double secondaryContentAlpha,
    bool showSecondary,
  })
  _evaluateGeometry(double rawExpansion) {
    final pSize = _primarySize;
    final sSize = _secondarySize;
    if (pSize.isEmpty) {
      return (
        totalSize: Size.zero,
        primaryRect: Rect.zero,
        secondaryRect: Rect.zero,
        mergeBell: 0.0,
        secondaryContentAlpha: 0.0,
        showSecondary: false,
      );
    }

    final clamped = rawExpansion.clamp(0.0, 1.0);
    final showSecondary = clamped > 0.008 && !sSize.isEmpty;
    if (!showSecondary) {
      return (
        totalSize: pSize,
        primaryRect: Offset.zero & pSize,
        secondaryRect: Rect.zero,
        mergeBell: 0.0,
        secondaryContentAlpha: 0.0,
        showSecondary: false,
      );
    }

    // MaterialGlass motion.md §2 融桥钟形曲线：两端严格为 0，中段峰值 1.0
    final mergeBell = _reduceMotion
        ? 0.0
        : (4.0 * clamped * (1.0 - clamped)).clamp(0.0, 1.0);

    // MaterialGlass motion.md §4 单驱动子阶段编排：
    // - 收起前 25% 率先淡出内容，防止文字踩在液态粘桥上；
    // - 展开过 50% 后内容清晰浮现。
    final double contentAlpha;
    if (_reduceMotion) {
      contentAlpha = widget.expanded ? 1.0 : 0.0;
    } else if (widget.expanded) {
      contentAlpha = ((clamped - 0.48) / 0.36).clamp(0.0, 1.0);
    } else {
      final collapse = (1.0 - clamped).clamp(0.0, 1.0);
      contentAlpha = (1.0 - collapse / 0.25).clamp(0.0, 1.0);
    }

    // 展开阶段：先以紧凑珠状滑出，后段舒展至完整尺寸（Travel compact, then unroll）
    final beadExtent = math.min(sSize.width, sSize.height);
    final shrinkT = (clamped / 0.35).clamp(0.0, 1.0);
    final widenT = ((clamped - 0.45) / 0.55).clamp(0.0, 1.0);

    final curSWidth = _isHorizontal
        ? (beadExtent * shrinkT + (sSize.width - beadExtent) * widenT).clamp(
            1.0,
            sSize.width,
          )
        : (sSize.width * (0.55 + 0.45 * widenT)).clamp(1.0, sSize.width);
    final curSHeight = _isHorizontal
        ? (sSize.height * (0.68 + 0.32 * shrinkT)).clamp(1.0, sSize.height)
        : (beadExtent * shrinkT + (sSize.height - beadExtent) * widenT).clamp(
            1.0,
            sSize.height,
          );

    // 允许弹性过冲沿飞行轴轻推一点点，制造 Q 弹呼吸感
    final travel = _reduceMotion ? clamped : rawExpansion.clamp(0.0, 1.12);
    final gap = widget.gap;

    if (_isHorizontal) {
      final fullRowHeight = math.max(pSize.height, sSize.height);
      final pTop = (fullRowHeight - pSize.height) * 0.5;
      final sTop = (fullRowHeight - curSHeight) * 0.5;
      final extraWidth = ((gap + curSWidth) * travel).clamp(
        0.0,
        gap + sSize.width * 1.14,
      );
      final totalWidth = pSize.width + extraWidth;

      if (widget.direction == AxisDirection.right) {
        final primaryRect = Rect.fromLTWH(0, pTop, pSize.width, pSize.height);
        // 起点藏在主胶囊右端内部，随 travel 滑出至 primary.right + gap
        final startLeft = pSize.width - curSWidth;
        final endLeft = pSize.width + gap;
        final sLeft = startLeft + (endLeft - startLeft) * travel;
        final secondaryRect = Rect.fromLTWH(sLeft, sTop, curSWidth, curSHeight);
        return (
          totalSize: Size(totalWidth, fullRowHeight),
          primaryRect: primaryRect,
          secondaryRect: secondaryRect,
          mergeBell: mergeBell,
          secondaryContentAlpha: contentAlpha,
          showSecondary: true,
        );
      } else {
        // 向左飞出：主胶囊固定靠右
        final primaryRect = Rect.fromLTWH(
          extraWidth,
          pTop,
          pSize.width,
          pSize.height,
        );
        final startLeft = primaryRect.left;
        final endLeft = primaryRect.left - gap - curSWidth;
        final sLeft = startLeft + (endLeft - startLeft) * travel;
        final secondaryRect = Rect.fromLTWH(sLeft, sTop, curSWidth, curSHeight);
        return (
          totalSize: Size(totalWidth, fullRowHeight),
          primaryRect: primaryRect,
          secondaryRect: secondaryRect,
          mergeBell: mergeBell,
          secondaryContentAlpha: contentAlpha,
          showSecondary: true,
        );
      }
    } else {
      final fullColWidth = math.max(pSize.width, sSize.width);
      final pLeft = (fullColWidth - pSize.width) * 0.5;
      final sLeft = (fullColWidth - curSWidth) * 0.5;
      final extraHeight = ((gap + curSHeight) * travel).clamp(
        0.0,
        gap + sSize.height * 1.14,
      );
      final totalHeight = pSize.height + extraHeight;

      if (widget.direction == AxisDirection.down) {
        final primaryRect = Rect.fromLTWH(pLeft, 0, pSize.width, pSize.height);
        final startTop = pSize.height - curSHeight;
        final endTop = pSize.height + gap;
        final sTop = startTop + (endTop - startTop) * travel;
        final secondaryRect = Rect.fromLTWH(sLeft, sTop, curSWidth, curSHeight);
        return (
          totalSize: Size(fullColWidth, totalHeight),
          primaryRect: primaryRect,
          secondaryRect: secondaryRect,
          mergeBell: mergeBell,
          secondaryContentAlpha: contentAlpha,
          showSecondary: true,
        );
      } else {
        final primaryRect = Rect.fromLTWH(
          pLeft,
          extraHeight,
          pSize.width,
          pSize.height,
        );
        final startTop = primaryRect.top;
        final endTop = primaryRect.top - gap - curSHeight;
        final sTop = startTop + (endTop - startTop) * travel;
        final secondaryRect = Rect.fromLTWH(sLeft, sTop, curSWidth, curSHeight);
        return (
          totalSize: Size(fullColWidth, totalHeight),
          primaryRect: primaryRect,
          secondaryRect: secondaryRect,
          mergeBell: mergeBell,
          secondaryContentAlpha: contentAlpha,
          showSecondary: true,
        );
      }
    }
  }

  /// 构造主胶囊 + 卫星胶囊 + 液态凹弧融桥的单一连续外轮廓 Path
  Path _buildMergedPath({
    required Rect primaryRect,
    required Rect secondaryRect,
    required bool showSecondary,
    required double mergeBell,
  }) {
    final pRadius = math.min(
      widget.primaryRadius,
      primaryRect.shortestSide * 0.5,
    );
    final pRRect = RRect.fromRectAndRadius(
      primaryRect,
      Radius.circular(pRadius),
    );
    final pPath = Path()..addRRect(pRRect);

    if (!showSecondary || secondaryRect.isEmpty) {
      return pPath;
    }

    final sRadius = math.min(
      widget.secondaryRadius,
      secondaryRect.shortestSide * 0.5,
    );
    final sRRect = RRect.fromRectAndRadius(
      secondaryRect,
      Radius.circular(sRadius),
    );
    final sPath = Path()..addRRect(sRRect);

    if (mergeBell <= 0.01) {
      return Path()
        ..addRRect(pRRect)
        ..addRRect(sRRect);
    }

    final Path? bridge = _buildLiquidBridgePath(
      primaryRect: primaryRect,
      secondaryRect: secondaryRect,
      mergeBell: mergeBell,
    );
    if (bridge == null) {
      return Path.combine(PathOperation.union, pPath, sPath);
    }
    return Path.combine(
      PathOperation.union,
      Path.combine(PathOperation.union, pPath, sPath),
      bridge,
    );
  }

  /// 在两胶囊相邻边之间生成双侧凹弧贝塞尔液态粘桥（水滴拉丝形态）
  Path? _buildLiquidBridgePath({
    required Rect primaryRect,
    required Rect secondaryRect,
    required double mergeBell,
  }) {
    if (_isHorizontal) {
      final leftRect = primaryRect.center.dx <= secondaryRect.center.dx
          ? primaryRect
          : secondaryRect;
      final rightRect = identical(leftRect, primaryRect)
          ? secondaryRect
          : primaryRect;
      final edgeGap = rightRect.left - leftRect.right;
      if (edgeGap > widget.maxBridgeReach) return null;

      final proximity = (1.0 - math.max(0.0, edgeGap) / widget.maxBridgeReach)
          .clamp(0.0, 1.0);
      final weight = (mergeBell * proximity).clamp(0.0, 1.0);
      if (weight <= 0.02) return null;

      final midX = (leftRect.right + rightRect.left) * 0.5;
      final midY = (leftRect.center.dy + rightRect.center.dy) * 0.5;
      final leftAnchorX = math.max(
        leftRect.center.dx,
        leftRect.right - leftRect.height * (0.28 + 0.16 * weight),
      );
      final rightAnchorX = math.min(
        rightRect.center.dx,
        rightRect.left + rightRect.height * (0.28 + 0.16 * weight),
      );

      final leftHalfH = leftRect.height * 0.5;
      final rightHalfH = rightRect.height * 0.5;
      final minHalfH = math.min(leftHalfH, rightHalfH);
      // 细腰半径随融桥权重平滑膨胀与收细捏断
      final waistHalfH = minHalfH * (0.14 + 0.62 * weight);

      final leftTopY = leftRect.center.dy - leftHalfH * (0.76 + 0.16 * weight);
      final leftBottomY =
          leftRect.center.dy + leftHalfH * (0.76 + 0.16 * weight);
      final rightTopY =
          rightRect.center.dy - rightHalfH * (0.76 + 0.16 * weight);
      final rightBottomY =
          rightRect.center.dy + rightHalfH * (0.76 + 0.16 * weight);

      return Path()
        ..moveTo(leftAnchorX, leftTopY)
        ..quadraticBezierTo(midX, midY - waistHalfH, rightAnchorX, rightTopY)
        ..lineTo(rightAnchorX, rightBottomY)
        ..quadraticBezierTo(midX, midY + waistHalfH, leftAnchorX, leftBottomY)
        ..close();
    } else {
      final topRect = primaryRect.center.dy <= secondaryRect.center.dy
          ? primaryRect
          : secondaryRect;
      final bottomRect = identical(topRect, primaryRect)
          ? secondaryRect
          : primaryRect;
      final edgeGap = bottomRect.top - topRect.bottom;
      if (edgeGap > widget.maxBridgeReach) return null;

      final proximity = (1.0 - math.max(0.0, edgeGap) / widget.maxBridgeReach)
          .clamp(0.0, 1.0);
      final weight = (mergeBell * proximity).clamp(0.0, 1.0);
      if (weight <= 0.02) return null;

      final midX = (topRect.center.dx + bottomRect.center.dx) * 0.5;
      final midY = (topRect.bottom + bottomRect.top) * 0.5;
      final topAnchorY = math.max(
        topRect.center.dy,
        topRect.bottom - topRect.height * (0.28 + 0.16 * weight),
      );
      final bottomAnchorY = math.min(
        bottomRect.center.dy,
        bottomRect.top + bottomRect.height * (0.28 + 0.16 * weight),
      );

      final topHalfW = math.min(topRect.width * 0.5, bottomRect.width * 0.55);
      final bottomHalfW = math.min(
        bottomRect.width * 0.5,
        topRect.width * 0.55,
      );
      final minHalfW = math.min(topHalfW, bottomHalfW);
      final waistHalfW = minHalfW * (0.14 + 0.56 * weight);

      final topLeftX = midX - topHalfW * (0.68 + 0.18 * weight);
      final topRightX = midX + topHalfW * (0.68 + 0.18 * weight);
      final bottomLeftX = midX - bottomHalfW * (0.68 + 0.18 * weight);
      final bottomRightX = midX + bottomHalfW * (0.68 + 0.18 * weight);

      return Path()
        ..moveTo(topLeftX, topAnchorY)
        ..quadraticBezierTo(midX - waistHalfW, midY, bottomLeftX, bottomAnchorY)
        ..lineTo(bottomRightX, bottomAnchorY)
        ..quadraticBezierTo(midX + waistHalfW, midY, topRightX, topAnchorY)
        ..close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final brightness = context.themeBrightness;
    final isDark = context.isDarkMode;
    final isGlassSurface =
        widget.surface == AppFloatingDockSurface.glassPill ||
        widget.surface == AppFloatingDockSurface.glassDock;
    final useGlass = isGlassSurface && context.isGlassEffectEnabled;
    final isDock = widget.surface == AppFloatingDockSurface.glassDock;

    final blurSigma = AppGlass.resolveBlurSigma(
      context.glassBlurIntensity,
      isDock: isDock,
    );
    final glassAlpha = AppGlass.resolveSurfaceAlpha(
      brightness,
      context.glassBlurIntensity,
      isDock: isDock,
    );
    final glassTintColor = AppGlass.resolveTintColor(
      baseColor: colors.cardBackground,
      primaryColor: colors.primary,
      brightness: brightness,
      tintEnabled: context.isGlassTintEnabled,
    );
    final opticalSpec = AppGlass.resolveOpticalSpec(
      height: _primarySize.isEmpty ? 48.0 : _primarySize.shortestSide,
      intensity: context.glassRefractionIntensity,
      brightness: brightness,
    );
    final solidBg = isDark ? colors.elevatedBackground : colors.cardBackground;
    final shadows = useGlass
        ? (isDock
              ? AppGlass.dockShadows(brightness, scale: colors.shadowScale)
              : AppGlass.pillShadows(brightness, scale: colors.shadowScale))
        : (isDock ? context.shadowPanel : context.shadowSurface);
    final borderColor = useGlass
        ? (context.showSurfaceBorders ? AppGlass.border(brightness) : null)
        : context.surfaceBorderColor;

    final primaryWidget = _SizeObserver(
      onSizeChanged: _onPrimarySize,
      child: Padding(
        padding: widget.primaryPadding,
        child: Material(type: MaterialType.transparency, child: widget.primary),
      ),
    );
    final secondaryWidget = _SizeObserver(
      onSizeChanged: _onSecondarySize,
      child: Padding(
        padding: widget.secondaryPadding,
        child: Material(
          type: MaterialType.transparency,
          child: widget.secondary,
        ),
      ),
    );

    // 首帧尚未量出真实尺寸前，先把两份内容隐式挂载测量（零闪烁占位）
    if (_primarySize.isEmpty || _secondarySize.isEmpty) {
      return Stack(
        alignment: Alignment.center,
        children: [
          Opacity(opacity: 0.0, child: IgnorePointer(child: secondaryWidget)),
          primaryWidget,
        ],
      );
    }

    return AnimatedBuilder(
      animation: _expansionController,
      builder: (context, _) {
        final geo = _evaluateGeometry(_expansionController.value);
        final mergedPath = _buildMergedPath(
          primaryRect: geo.primaryRect,
          secondaryRect: geo.secondaryRect,
          showSecondary: geo.showSecondary,
          mergeBell: geo.mergeBell,
        );

        final Widget surfaceBackdrop = useGlass
            ? ClipPath(
                clipper: _FixedPathClipper(mergedPath),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                    tileMode: ui.TileMode.clamp,
                  ),
                  child: ColoredBox(
                    color: glassTintColor.withValues(alpha: glassAlpha),
                  ),
                ),
              )
            : CustomPaint(
                painter: _SolidPathPainter(
                  path: mergedPath,
                  color: solidBg,
                  borderColor: borderColor,
                ),
              );

        return RepaintBoundary(
          child: SizedBox(
            width: geo.totalSize.width,
            height: geo.totalSize.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 1. 沿融合轮廓绘制挖空外阴影（绝不污染玻璃内部）
                if (shadows.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _HollowPathShadowPainter(
                          path: mergedPath,
                          shadows: shadows,
                        ),
                      ),
                    ),
                  ),
                // 2. 融合液态玻璃 / 实底材质层
                Positioned.fill(child: IgnorePointer(child: surfaceBackdrop)),
                // 3. 沿融合轮廓绘制连续的 45° 双侧对称菲涅尔镜面高光与顶部反光
                if (useGlass &&
                    (opticalSpec.hasOpticalEffect || borderColor != null))
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _MergedGlassRimPainter(
                          path: mergedPath,
                          brightness: brightness,
                          rimStrength: opticalSpec.rimStrength,
                          rimFloor: opticalSpec.rimFloor,
                          borderColor: borderColor,
                        ),
                      ),
                    ),
                  ),
                // 4. 卫星胶囊内容（按无界原始尺寸居中锚定 + 前 25% 率先淡出防挤压换行）
                if (geo.showSecondary)
                  Positioned.fromRect(
                    rect: geo.secondaryRect,
                    child: IgnorePointer(
                      ignoring: !widget.expanded,
                      child: ExcludeFocus(
                        excluding: !widget.expanded,
                        child: ClipRect(
                          clipBehavior: geo.secondaryContentAlpha >= 0.99
                              ? Clip.none
                              : Clip.hardEdge,
                          child: OverflowBox(
                            minWidth: 0.0,
                            maxWidth: double.infinity,
                            minHeight: 0.0,
                            maxHeight: double.infinity,
                            child: Opacity(
                              opacity: geo.secondaryContentAlpha,
                              child: secondaryWidget,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // 5. 常驻主胶囊内容（永远位于顶层，确保卫星藏在背后吐出）
                Positioned.fromRect(
                  rect: geo.primaryRect,
                  child: primaryWidget,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FixedPathClipper extends CustomClipper<Path> {
  final Path path;

  const _FixedPathClipper(this.path);

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(covariant _FixedPathClipper oldClipper) => true;
}

class _SolidPathPainter extends CustomPainter {
  final Path path;
  final Color color;
  final Color? borderColor;

  const _SolidPathPainter({
    required this.path,
    required this.color,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(path, Paint()..color = color);
    if (borderColor != null) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = borderColor!,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SolidPathPainter oldDelegate) => true;
}

class _HollowPathShadowPainter extends CustomPainter {
  final Path path;
  final List<BoxShadow> shadows;

  const _HollowPathShadowPainter({required this.path, required this.shadows});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || shadows.isEmpty) return;
    var maxReach = 0.0;
    for (final s in shadows) {
      final reach =
          s.blurRadius * 2.5 +
          s.spreadRadius.abs() +
          math.max(s.offset.dx.abs(), s.offset.dy.abs());
      if (reach > maxReach) maxReach = reach;
    }
    final outerRect = (Offset.zero & size).inflate(maxReach + 8.0);
    final hollowClip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(outerRect)
      ..addPath(path, Offset.zero);

    canvas.save();
    canvas.clipPath(hollowClip);
    for (final s in shadows) {
      canvas.save();
      canvas.translate(s.offset.dx, s.offset.dy);
      canvas.drawPath(path, s.toPaint());
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HollowPathShadowPainter oldDelegate) => true;
}

class _MergedGlassRimPainter extends CustomPainter {
  final Path path;
  final Brightness brightness;
  final double rimStrength;
  final double rimFloor;
  final Color? borderColor;

  const _MergedGlassRimPainter({
    required this.path,
    required this.brightness,
    required this.rimStrength,
    required this.rimFloor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (rimStrength > 0.01) {
      paintGlassSurfaceRim(
        canvas,
        bounds: Offset.zero & size,
        outlinePath: path,
        brightness: brightness,
        rimStrength: rimStrength,
        rimFloor: rimFloor,
      );
    }
    if (borderColor != null) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = borderColor!,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MergedGlassRimPainter oldDelegate) => true;
}

class _SizeObserver extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSizeChanged;

  const _SizeObserver({required this.onSizeChanged, required super.child});

  @override
  _RenderSizeObserver createRenderObject(BuildContext context) =>
      _RenderSizeObserver(onSizeChanged: onSizeChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSizeObserver renderObject,
  ) {
    renderObject.onSizeChanged = onSizeChanged;
  }
}

class _RenderSizeObserver extends RenderProxyBox {
  ValueChanged<Size> onSizeChanged;
  Size _lastSize = Size.zero;

  _RenderSizeObserver({required this.onSizeChanged});

  @override
  void performLayout() {
    super.performLayout();
    if (_lastSize != size) {
      _lastSize = size;
      onSizeChanged(size);
    }
  }
}
