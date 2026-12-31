import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/ui/core/theme/app_accent_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/m3_accent_tokens.dart';

/// 应用视觉主题与调色板 (Notion 风格暖纸本极简工作台)
///
/// 主题在默认状态下使用 Notion 原生色板；当用户启用 MD3 自适应取色
/// (图片主色/手动种子色) 时，仅强调色族 token (primary/primaryLight/
/// primaryDark/primaryTint/borderFocus/accent) 替换为 DynamicScheme 推导值，
/// 中性色 (背景层级/文字/边框) 保持 Notion 观感，避免整站洗色。
class AppTheme {
  // --- 基础色板 Tokens (Notion Style) ---
  static const Color paperWarmth = Color(0xFFF6F5F4); // Page canvas / 暖纸底色
  static const Color pureWhite = Color(0xFFFFFFFF); // Card surfaces / 纯白卡片
  static const Color notionBlue = Color(0xFF0075DE); // Primary CTA fill / 核心操作蓝
  static const Color skyTint = Color(0xFFE6F3FE); // Ghost CTA bg / 浅蓝底
  static const Color signalBlue = Color(0xFF097FE8);
  static const Color skyWash = Color(0xFF62AEF0);

  static const Color charcoal = Color(0xFF111111);
  static const Color graphite = Color(0xFF615D59);
  static const Color stone = Color(0xFF706C68);

  static const Color coral = Color(0xFFF64932);

  static const Color success = Color(0xFF0F9960);
  static const Color warning = Color(0xFFD9822B);
  static const Color error = Color(0xFFDB3737);
  static const Color info = Color(0xFF0075DE);

  // --- 语义映射 ---
  static const Color background = paperWarmth;
  static const Color surface = pureWhite;
  static const Color border = Color(
    0x14000000,
  ); // 1px hairline border (rgba(0,0,0,0.08))
  static const Color borderSubtle = Color(0x0A000000);
  static const Color borderHover = Color(0x26000000);

  static const Color primary = notionBlue;
  static const Color accent = notionBlue;
  static const Color primaryLight = skyWash;
  static const Color primaryDark = signalBlue;
  static const Color primaryTint = skyTint;

  static const Color textPrimary = charcoal;
  static const Color textSecondary = graphite;
  static const Color textMuted = stone;

  static const String fontFamily = 'MiSans';
  static const String monoFontFamily = 'monospace';
  static const List<String> monoFontFamilyFallback = [fontFamily];

  /// 统一等宽字体样式（自动携带 MiSans CJK 回退链）。
  static TextStyle monoStyle({
    double? fontSize,
    Color? color,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    FontStyle? fontStyle,
    TextDecoration? decoration,
    Color? backgroundColor,
    List<FontFeature>? fontFeatures,
    TextLeadingDistribution? leadingDistribution,
  }) => TextStyle(
    fontFamily: monoFontFamily,
    fontFamilyFallback: monoFontFamilyFallback,
    fontSize: fontSize,
    color: color,
    fontWeight: fontWeight,
    height: height,
    letterSpacing: letterSpacing,
    fontStyle: fontStyle,
    decoration: decoration,
    backgroundColor: backgroundColor,
    fontFeatures: fontFeatures,
    leadingDistribution: leadingDistribution,
  );

  /// 默认亮色主题 (Notion 暖纸本)
  static ThemeData get lightTheme => buildTheme(Brightness.light);

  /// 默认暗色主题 (Notion Minimal Dark)
  static ThemeData get darkTheme => buildTheme(Brightness.dark);

  /// 按当前强调色状态构建亮色主题 (main.dart 根节点监听调用)；
  /// [accent] 为 null 或种子色为空时回落 Notion 原生色板。
  static ThemeData lightThemeFor(AccentThemeState? accent) =>
      _buildAccent(Brightness.light, accent);

  /// 按当前强调色状态构建暗色主题
  static ThemeData darkThemeFor(AccentThemeState? accent) =>
      _buildAccent(Brightness.dark, accent);

  static ThemeData _buildAccent(
    Brightness brightness,
    AccentThemeState? accent,
  ) {
    final isDark = brightness == Brightness.dark;
    final Color? resolvedSeed = switch (accent?.mode) {
      AppAccentMode.defaultBlue => null,
      // 系统强调色在原生平台不可用或尚未返回前，先以默认种子色走 MD3 推导管线
      AppAccentMode.system || null => accent?.seed ?? notionBlue,
      AppAccentMode.adaptive || AppAccentMode.manual => accent?.seed,
    };
    return buildTheme(
      brightness,
      seed: resolvedSeed,
      variant: accent?.variant ?? AppAccentVariant.tonalSpot,
      backgroundMode: accent?.backgroundMode ?? AppBackgroundMode.followAccent,
      customBackground: isDark
          ? accent?.customDarkBackground
          : accent?.customLightBackground,
      shadowIntensity: accent?.shadowIntensity ?? AppShadowIntensity.subtle,
      showSurfaceBorders: accent?.showSurfaceBorders ?? false,
      enableGlassEffect: accent?.enableGlassEffect ?? true,
      enableGlassTint: accent?.enableGlassTint ?? true,
      glassBlurIntensity:
          accent?.glassBlurIntensity ?? AppGlassBlurIntensity.balanced,
      glassRefractionIntensity:
          accent?.glassRefractionIntensity ??
          AppGlassRefractionIntensity.standard,
    );
  }

  /// 通用主题构建：支持背景层级定制 (经典中性 / 跟随强调色微染 / 自定义背景)
  /// 与 HCT 护眼 MD3 强调色令牌推导注入。
  static ThemeData buildTheme(
    Brightness brightness, {
    Color? seed,
    AppAccentVariant variant = AppAccentVariant.tonalSpot,
    AppBackgroundMode backgroundMode = AppBackgroundMode.followAccent,
    Color? customBackground,
    AppShadowIntensity shadowIntensity = AppShadowIntensity.subtle,
    bool showSurfaceBorders = false,
    bool enableGlassEffect = true,
    bool enableGlassTint = true,
    AppGlassBlurIntensity glassBlurIntensity = AppGlassBlurIntensity.balanced,
    AppGlassRefractionIntensity glassRefractionIntensity =
        AppGlassRefractionIntensity.standard,
  }) {
    final isDark = brightness == Brightness.dark;
    final AppSurfaceTokens? surfaceTokens = buildSurfaceTokens(
      brightness: brightness,
      mode: backgroundMode,
      customColor: customBackground,
      accentSeed: seed,
      accentVariant: variant,
    );
    final bool effectiveDark = surfaceTokens?.isDarkSurface ?? isDark;
    final Brightness effectiveBrightness = effectiveDark
        ? Brightness.dark
        : Brightness.light;
    final baseColors = effectiveDark
        ? AppColorsExtension.dark
        : AppColorsExtension.light;
    final surfacedColors = _applySurfaceTokens(baseColors, surfaceTokens);
    final M3AccentTokens? tokens = seed == null
        ? null
        : buildM3AccentTokens(
            seed: seed,
            brightness: effectiveBrightness,
            variant: variant,
            surfaceColor: surfacedColors.cardBackground,
          );
    final shadowScale = switch (shadowIntensity) {
      AppShadowIntensity.off => 0.0,
      AppShadowIntensity.subtle => 1.0,
      AppShadowIntensity.elevated => 1.75,
    };
    final colors =
        _applyAccentTokens(
              surfacedColors,
              tokens,
              harmonizeDefaultTint: surfaceTokens != null,
              isDarkSurface: effectiveDark,
            ).copyWith(
              shadowScale: shadowScale,
              showSurfaceBorders: showSurfaceBorders,
              enableGlassEffect: enableGlassEffect,
              enableGlassTint: enableGlassTint,
              glassBlurIntensity: glassBlurIntensity,
              glassRefractionIntensity: glassRefractionIntensity,
            )
            as AppColorsExtension;

    final Color darkContainerMid =
        Color.lerp(colors.cardBackground, colors.elevatedBackground, 0.5) ??
        colors.elevatedBackground;
    final Color darkSurfaceBright =
        Color.lerp(colors.mutedBackground, Colors.white, 0.06) ??
        colors.mutedBackground;

    return ThemeData(
      useMaterial3: true,
      brightness: effectiveBrightness,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: colors.canvasBackground,
      extensions: [colors],
      colorScheme: effectiveDark
          ? ColorScheme.dark(
              primary: colors.primary,
              secondary: colors.primaryLight,
              surface: colors.cardBackground,
              // M3 原生组件 (Menu/DatePicker/Dialog) 依赖 surfaceContainer 层级取色，
              // 缺省会回退紫色基底，这里与当前自定义/动态表面层级完全对齐
              surfaceContainerLowest: colors.canvasBackground,
              surfaceContainerLow: colors.cardBackground,
              surfaceContainer: darkContainerMid,
              surfaceContainerHigh: colors.elevatedBackground,
              surfaceContainerHighest: colors.mutedBackground,
              surfaceDim: colors.canvasBackground,
              surfaceBright: darkSurfaceBright,
              error: colors.error,
              onPrimary: colors.onPrimary,
              onSurface: colors.textPrimary,
              onSurfaceVariant: colors.textSecondary,
            )
          : ColorScheme.light(
              primary: colors.primary,
              secondary: colors.primaryLight,
              surface: colors.cardBackground,
              surfaceContainerLowest: colors.cardBackground,
              surfaceContainerLow: colors.elevatedBackground,
              surfaceContainer: colors.canvasBackground,
              surfaceContainerHigh: colors.mutedBackground,
              surfaceContainerHighest: colors.mutedBackground,
              surfaceDim: colors.mutedBackground,
              surfaceBright: colors.cardBackground,
              error: colors.error,
              onPrimary: colors.onPrimary,
              onSurface: colors.textPrimary,
              onSurfaceVariant: colors.textSecondary,
            ),
      hoverColor: Colors.transparent,
      focusColor: colors.borderFocus.withValues(
        alpha: effectiveDark ? 0.28 : 0.18,
      ),
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      cardTheme: CardThemeData(
        color: colors.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: showSurfaceBorders
              ? BorderSide(color: colors.borderDefault, width: 1)
              : BorderSide.none,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.borderDefault,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.cardBackground,
        hoverColor: colors.textPrimary.withValues(
          alpha: effectiveDark ? AppOpacity.hoverDark : AppOpacity.hoverLight,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: showSurfaceBorders
              ? BorderSide(color: colors.borderDefault)
              : BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: showSurfaceBorders
              ? BorderSide(color: colors.borderDefault)
              : BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        hintStyle: TextStyle(
          fontFamily: fontFamily,
          color: colors.textMuted,
          fontSize: 13,
        ),
        labelStyle: const TextStyle(fontFamily: fontFamily, fontSize: 12),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.primary,
        inactiveTrackColor: colors.mutedBackground,
        thumbColor: colors.primary,
        overlayColor: colors.primary.withValues(alpha: 0.12),
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontFamily: fontFamily,
          color: colors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          leadingDistribution: TextLeadingDistribution.even,
        ),
        titleMedium: TextStyle(
          fontFamily: fontFamily,
          color: colors.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          leadingDistribution: TextLeadingDistribution.even,
        ),
        bodyMedium: TextStyle(
          fontFamily: fontFamily,
          color: colors.textPrimary,
          fontSize: 13,
          height: 1.45,
          leadingDistribution: TextLeadingDistribution.even,
        ),
        bodySmall: TextStyle(
          fontFamily: fontFamily,
          color: colors.textSecondary,
          fontSize: 12,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(colors.borderHover),
        radius: const Radius.circular(AppRadius.sm),
        thickness: WidgetStateProperty.all(6),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: AppMotionDurations.tooltipDelay,
        exitDuration: AppMotionDurations.tooltipOut,
        showDuration: const Duration(milliseconds: 1600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          color: effectiveDark ? colors.textPrimary : colors.cardBackground,
        ),
        decoration: BoxDecoration(
          color: effectiveDark ? colors.elevatedBackground : colors.textPrimary,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: effectiveDark
              ? Border.all(color: colors.borderDefault)
              : null,
          boxShadow: AppShadows.elevated(
            effectiveDark ? Colors.black : colors.textPrimary,
            brightness: effectiveBrightness,
            scale: shadowScale,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.cardBackground,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: colors.borderDefault),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: _AppPageTransitionsBuilder(),
          TargetPlatform.macOS: _AppPageTransitionsBuilder(),
          TargetPlatform.linux: _AppPageTransitionsBuilder(),
          TargetPlatform.android: _AppPageTransitionsBuilder(),
          TargetPlatform.iOS: _AppPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// 将背景与中性层级令牌覆盖到基础色板
  static AppColorsExtension _applySurfaceTokens(
    AppColorsExtension base,
    AppSurfaceTokens? tokens,
  ) {
    if (tokens == null) return base;
    return base.copyWith(
          canvasBackground: tokens.canvasBackground,
          cardBackground: tokens.cardBackground,
          elevatedBackground: tokens.elevatedBackground,
          mutedBackground: tokens.mutedBackground,
          borderSubtle: tokens.borderSubtle,
          borderDefault: tokens.borderDefault,
          borderHover: tokens.borderHover,
          textPrimary: tokens.textPrimary,
          textSecondary: tokens.textSecondary,
          textMuted: tokens.textMuted,
          errorSurface: Color.alphaBlend(
            base.error.withValues(alpha: tokens.isDarkSurface ? 0.16 : 0.10),
            tokens.cardBackground,
          ),
        )
        as AppColorsExtension;
  }

  /// 将护眼 MD3 强调色令牌覆盖到色板；自定义/微染背景下的默认蓝也同步融合 primaryTint
  static AppColorsExtension _applyAccentTokens(
    AppColorsExtension base,
    M3AccentTokens? tokens, {
    bool harmonizeDefaultTint = false,
    bool isDarkSurface = false,
  }) {
    if (tokens == null) {
      if (!harmonizeDefaultTint) return base;
      return base.copyWith(
            primaryTint: Color.alphaBlend(
              base.primary.withValues(alpha: isDarkSurface ? 0.15 : 0.12),
              base.cardBackground,
            ),
          )
          as AppColorsExtension;
    }
    return base.copyWith(
          primary: tokens.primary,
          onPrimary: tokens.onPrimary,
          primaryLight: tokens.primaryLight,
          primaryDark: tokens.primaryDark,
          primaryTint: tokens.primaryTint,
          accent: tokens.primary,
          borderFocus: tokens.primary,
        )
        as AppColorsExtension;
  }
}

/// 无状态双向缓动曲线补间：不向父级 [Animation] 注册持久化状态监听器，
/// 避免在 `PageTransitionsBuilder.buildTransitions` 每次重建时泄漏监听器，
/// 同时在反向退场时自动应用翻转后的 [reverseCurve]。
class _DirectionalCurveTween extends Animatable<double> {
  final Curve curve;
  final Curve reverseCurve;

  const _DirectionalCurveTween({
    required this.curve,
    required this.reverseCurve,
  });

  @override
  double transform(double t) {
    if (t == 0.0 || t == 1.0) return t;
    return curve.transform(t);
  }

  @override
  double evaluate(Animation<double> animation) {
    final t = animation.value;
    if (t == 0.0 || t == 1.0) return t;
    final isClosing =
        animation.status == AnimationStatus.reverse ||
        animation.status == AnimationStatus.dismissed;
    return (isClosing ? reverseCurve : curve).transform(t);
  }
}

/// 统一平滑页面过渡构建器 (`08-page-side-by-side` 轻量位移 + 淡入)
class _AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const _AppPageTransitionsBuilder();

  static const _curveTween = _DirectionalCurveTween(
    curve: AppMotionCurves.smoothOut,
    reverseCurve: AppMotionCurves.smoothOutReverse,
  );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.shouldReduceMotion(context)) {
      return child;
    }
    final curved = animation.drive(_curveTween);
    return FadeTransition(
      opacity: curved,
      child: AnimatedBuilder(
        animation: curved,
        builder: (context, innerChild) {
          final t = curved.value.clamp(0.0, 1.0);
          return Transform.translate(
            offset: Offset(AppMotionDistances.base * (1.0 - t), 0),
            child: innerChild,
          );
        },
        child: child,
      ),
    );
  }
}
