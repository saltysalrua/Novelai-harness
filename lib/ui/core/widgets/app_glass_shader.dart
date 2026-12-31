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
  });

  @override
  Widget build(BuildContext context) {
    final spec = AppGlass.resolveOpticalSpec(
      height: opticalHeight ?? 48.0,
      intensity: refractionIntensity,
      brightness: brightness,
    );

    return BackdropFilter(
      filter: ui.ImageFilter.blur(
        sigmaX: blurSigma,
        sigmaY: blurSigma,
        tileMode: ui.TileMode.clamp,
      ),
      child: CustomPaint(
        foregroundPainter: spec.hasOpticalEffect
            ? _AppGlassRimPainter(
                radius: radius,
                brightness: brightness,
                rimStrength: spec.rimStrength,
                rimFloor: spec.rimFloor,
              )
            : null,
        child: ColoredBox(
          color: tintColor.withValues(alpha: tintAlpha.clamp(0.0, 1.0)),
          child: child,
        ),
      ),
    );
  }
}

/// 沿任意封闭玻璃轮廓 [path]（单胶囊或液态融桥融合轮廓）绘制 45° 双侧对称菲涅尔高光与柔和顶部反光。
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

  // 1. 柔和顶部玻璃内反光（塑造通透玻璃曲面厚度，亮色清透洁白、暗色克制微光）
  canvas.save();
  canvas.clipPath(outlinePath);
  final topSheenAlpha = (rimStrength * (isDark ? 0.09 : 0.28)).clamp(
    0.0,
    isDark ? 0.14 : 0.34,
  );
  final sheenPaint = Paint()
    ..style = PaintingStyle.fill
    ..shader = ui.Gradient.linear(
      bounds.topCenter,
      Offset(bounds.center.dx, bounds.top + bounds.height * 0.48),
      <Color>[
        specularColor.withValues(alpha: topSheenAlpha),
        specularColor.withValues(alpha: 0.0),
      ],
    );
  canvas.drawRect(bounds, sheenPaint);

  // 2. 内倒角柔光亮带（2.2px 柔和内晕，贴合倒角玻璃质感且绝不抢字）
  final innerGlowAlpha = (rimStrength * (isDark ? 0.12 : 0.26)).clamp(
    0.0,
    isDark ? 0.18 : 0.34,
  );
  final innerGlowPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..shader = ui.Gradient.linear(
      bounds.topLeft,
      bounds.bottomRight,
      <Color>[
        specularColor.withValues(alpha: innerGlowAlpha),
        specularColor.withValues(alpha: innerGlowAlpha * rimFloor),
        specularColor.withValues(alpha: innerGlowAlpha * 0.72),
      ],
      const <double>[0.0, 0.5, 1.0],
    );
  canvas.drawPath(outlinePath, innerGlowPaint);
  canvas.restore();

  // 3. 45° 双侧对称菲涅尔锐利镜面边锋（左上与右下高光对称闪亮，暗色零彩色外发光）
  final peakAlpha = (rimStrength * (isDark ? 0.48 : 0.88)).clamp(
    0.0,
    isDark ? 0.54 : 0.92,
  );
  final midAlpha = (peakAlpha * math.max(rimFloor, 0.16)).clamp(0.0, 0.26);
  final rimPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.1
    ..shader = ui.Gradient.linear(
      bounds.topLeft,
      bounds.bottomRight,
      <Color>[
        specularColor.withValues(alpha: peakAlpha),
        specularColor.withValues(alpha: midAlpha),
        specularColor.withValues(alpha: peakAlpha * 0.82),
      ],
      const <double>[0.0, 0.5, 1.0],
    );
  canvas.drawPath(outlinePath, rimPaint);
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
