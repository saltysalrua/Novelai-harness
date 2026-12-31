import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_preferences.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';

/// 精致光学玻璃背景滤镜容器：
/// - 底层采用 Impeller 原生硬件多级高斯模糊 [ui.ImageFilter.blur]（丝滑无噪点、零坐标偏移、零外部画面穿帮）；
/// - 表面叠加明亮清透的半透明底色（含可选 MD3 强调色微染）；
/// - 前景绘制 MaterialGlass 标志性的 **45° 双侧对称菲涅尔镜面高光边 + 柔和顶部玻璃内反光**，
///   在严格遵守暗色模式零彩色外发光原则下塑造晶莹剔透的光学厚度感；
/// - 始终保持恒定 Element 树深度，绝不因参数切换卸载重挂载子树。
class AppGlassBackdrop extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blurSigma;
  final Color tintColor;
  final double tintAlpha;
  final AppGlassRefractionIntensity refractionIntensity;
  final Brightness brightness;
  final double? opticalHeight;

  /// 玻璃材质连续显现强度（`0.0` 完全通透消融 → `1.0` 全强度光学玻璃），
  /// 用于滚动感知顶栏与液态形变外壳的平滑渐显/消散，保持恒定 Element 树深度。
  final double strength;

  const AppGlassBackdrop({
    super.key,
    required this.child,
    required this.radius,
    required this.blurSigma,
    required this.tintColor,
    required this.tintAlpha,
    required this.refractionIntensity,
    required this.brightness,
    this.opticalHeight,
    this.strength = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final clampedStrength = strength.clamp(0.0, 1.0);
    final effectiveSigma = (blurSigma * clampedStrength).clamp(0.0, 48.0);
    final effectiveTintAlpha = (tintAlpha * clampedStrength).clamp(0.0, 1.0);
    final spec = AppGlass.resolveOpticalSpec(
      height: opticalHeight ?? 48.0,
      intensity: refractionIntensity,
      brightness: brightness,
    );
    final effectiveRimStrength = spec.rimStrength * clampedStrength;

    return BackdropFilter(
      enabled: effectiveSigma > 0.05,
      filter: ui.ImageFilter.blur(
        sigmaX: effectiveSigma,
        sigmaY: effectiveSigma,
        tileMode: ui.TileMode.clamp,
      ),
      child: CustomPaint(
        foregroundPainter: spec.hasOpticalEffect && effectiveRimStrength > 0.01
            ? _AppGlassRimPainter(
                radius: radius,
                brightness: brightness,
                rimStrength: effectiveRimStrength,
                rimFloor: spec.rimFloor,
              )
            : null,
        child: ColoredBox(
          color: effectiveTintAlpha > 0.002
              ? tintColor.withValues(alpha: effectiveTintAlpha)
              : Colors.transparent,
          child: child,
        ),
      ),
    );
  }
}

/// 沿任意封闭玻璃轮廓 [outlinePath]（单胶囊或液态融桥融合轮廓）绘制多层物理光学玻璃质感：
/// 1. 35° 斜向体表曲面透光光泽（左上柔光 → 中段完全清透 → 右下极淡二次环境回光）；
/// 2. 柔焦内倒角折射宽带（`MaskFilter.blur` 柔和内晕，中段归零断开，绝非生硬粗白框）；
/// 3. 极克制的底侧物理折射暗切面（建立明暗立体厚度，区分真实玻璃与贴纸白边）；
/// 4. 局域化极细镜面掠射弧（0.75px，仅在左上/右下转角弧段晶莹闪亮，中段 50% 以上彻底归零）。
///
/// 由 [AppGlassBackdrop] 与 `AppLiquidMergeDock` 共用，确保静态玻璃与动态液态融桥拥有完全一致的光学语言。
void paintGlassSurfaceRim(
  Canvas canvas, {
  required Rect bounds,
  required Path outlinePath,
  required Brightness brightness,
  required double rimStrength,
  required double rimFloor,
}) {
  if (bounds.isEmpty || rimStrength <= 0.01) return;
  final isDark = brightness == Brightness.dark;
  const specularColor = AppChromeColors.white;
  const shadowColor = AppChromeColors.black;
  final clampedStrength = rimStrength.clamp(0.0, 1.0);
  // 温和映射高档位曲线，避免最高档 (vivid) 过曝成死白描边
  final opticalGain = math.pow(clampedStrength, 0.85).toDouble();

  canvas.save();
  canvas.clipPath(outlinePath);

  // 1. 35° 斜向曲面体表光泽：左上柔亮 + 中段完全清透 + 右下微弱环境回光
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

  // 2. 柔焦内倒角折射宽带：靠 BlurStyle.normal 柔和向内散射，形成玻璃倒角厚度，绝不形成硬白线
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

  // 3. 极微暗色物理切面折射沟：在背光侧/底侧轻压一层极薄暗折射边，衬出玻璃立体厚度感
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

  // 4. 局域化极细镜面掠射弧（0.75px）：仅在左上/右下弯角局部晶莹反光，中段 50% 以上彻底断开归零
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

class _AppGlassRimPainter extends CustomPainter {
  final double radius;
  final Brightness brightness;
  final double rimStrength;
  final double rimFloor;

  const _AppGlassRimPainter({
    required this.radius,
    required this.brightness,
    required this.rimStrength,
    required this.rimFloor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || rimStrength <= 0.01) return;
    final rect = Offset.zero & size;
    final clampedRadius = math.min(radius, size.shortestSide * 0.5);
    final insetRect = rect.deflate(0.55);
    final rrect = RRect.fromRectAndRadius(
      insetRect,
      Radius.circular(math.max(0.0, clampedRadius - 0.55)),
    );
    final path = Path()..addRRect(rrect);
    paintGlassSurfaceRim(
      canvas,
      bounds: rect,
      outlinePath: path,
      brightness: brightness,
      rimStrength: rimStrength,
      rimFloor: rimFloor,
    );
  }

  @override
  bool shouldRepaint(covariant _AppGlassRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.brightness != brightness ||
      oldDelegate.rimStrength != rimStrength ||
      oldDelegate.rimFloor != rimFloor;
}
