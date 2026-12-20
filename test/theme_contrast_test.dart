import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';

double _linearizeChannel(double srgbChannel) {
  return srgbChannel <= 0.04045
      ? srgbChannel / 12.92
      : math.pow((srgbChannel + 0.055) / 1.055, 2.4).toDouble();
}

/// WCAG 2.2 relative luminance for an opaque sRGB color.
double _relativeLuminance(Color color) {
  final r = _linearizeChannel(color.r);
  final g = _linearizeChannel(color.g);
  final b = _linearizeChannel(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// WCAG 2.2 contrast ratio between [foreground] and opaque [background].
/// Semi-transparent foregrounds are alpha-composited onto [background] first.
double _contrastRatio(Color foreground, Color background) {
  final composited = foreground.a < 1.0
      ? Color.alphaBlend(foreground, background)
      : foreground;
  final l1 = _relativeLuminance(composited);
  final l2 = _relativeLuminance(background);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  const double textAaMin = 4.5;
  const double nonTextAaMin = 3.0;

  void verifyPaletteContrast(String themeName, AppColorsExtension colors) {
    final coreSurfaces = <String, Color>{
      'cardBackground': colors.cardBackground,
      'canvasBackground': colors.canvasBackground,
      'mutedBackground': colors.mutedBackground,
    };

    final allSurfaces = <String, Color>{
      ...coreSurfaces,
      'elevatedBackground': colors.elevatedBackground,
    };

    final coreForegrounds = <String, Color>{
      'textPrimary': colors.textPrimary,
      'textSecondary': colors.textSecondary,
      'textMuted': colors.textMuted,
      'primary': colors.primary,
      'success': colors.success,
      'warning': colors.warning,
      'error': colors.error,
      'coral': colors.coral,
      'tagArtist': colors.tagArtist,
      'tagCharacter': colors.tagCharacter,
      'tagCopyright': colors.tagCopyright,
      'tagMeta': colors.tagMeta,
    };

    final extraForegrounds = <String, Color>{
      'info': colors.info,
      'accent': colors.accent,
    };

    // 12 core foregrounds x 3 core surfaces + onPrimary/primary + error/errorSurface
    // = 38 pairs per theme (76 pairs across light and dark).
    var corePairCount = 0;
    for (final fg in coreForegrounds.entries) {
      for (final bg in coreSurfaces.entries) {
        corePairCount++;
        final ratio = _contrastRatio(fg.value, bg.value);
        expect(
          ratio,
          greaterThanOrEqualTo(textAaMin),
          reason:
              '$themeName: ${fg.key} on ${bg.key} contrast is '
              '${ratio.toStringAsFixed(2)}:1 (expected >= $textAaMin:1)',
        );
      }
    }

    // Also verify elevatedBackground and info/accent tokens.
    for (final fg in {...coreForegrounds, ...extraForegrounds}.entries) {
      for (final bg in allSurfaces.entries) {
        final ratio = _contrastRatio(fg.value, bg.value);
        expect(
          ratio,
          greaterThanOrEqualTo(textAaMin),
          reason:
              '$themeName: ${fg.key} on ${bg.key} contrast is '
              '${ratio.toStringAsFixed(2)}:1 (expected >= $textAaMin:1)',
        );
      }
    }

    // onPrimary on primary (button foreground on button fill).
    corePairCount++;
    final onPrimaryRatio = _contrastRatio(colors.onPrimary, colors.primary);
    expect(
      onPrimaryRatio,
      greaterThanOrEqualTo(textAaMin),
      reason:
          '$themeName: onPrimary on primary contrast is '
          '${onPrimaryRatio.toStringAsFixed(2)}:1 (expected >= $textAaMin:1)',
    );

    // error on errorSurface (error banner text).
    corePairCount++;
    final errorSurfaceRatio = _contrastRatio(colors.error, colors.errorSurface);
    expect(
      errorSurfaceRatio,
      greaterThanOrEqualTo(textAaMin),
      reason:
          '$themeName: error on errorSurface contrast is '
          '${errorSurfaceRatio.toStringAsFixed(2)}:1 (expected >= $textAaMin:1)',
    );

    expect(corePairCount, 38);

    // primary on primaryTint (composited over cardBackground for translucent tints).
    final compositedPrimaryTint = colors.primaryTint.a < 1.0
        ? Color.alphaBlend(colors.primaryTint, colors.cardBackground)
        : colors.primaryTint;
    final primaryTintRatio = _contrastRatio(
      colors.primary,
      compositedPrimaryTint,
    );
    expect(
      primaryTintRatio,
      greaterThanOrEqualTo(textAaMin),
      reason:
          '$themeName: primary on primaryTint contrast is '
          '${primaryTintRatio.toStringAsFixed(2)}:1 (expected >= $textAaMin:1)',
    );

    // Non-text interactive border contrast (WCAG 2.2 SC 1.4.11 >= 3.0:1).
    for (final border in <String, Color>{
      'borderDefault': colors.borderDefault,
      'borderHover': colors.borderHover,
    }.entries) {
      for (final bg in allSurfaces.entries) {
        final ratio = _contrastRatio(border.value, bg.value);
        expect(
          ratio,
          greaterThanOrEqualTo(nonTextAaMin),
          reason:
              '$themeName: ${border.key} on ${bg.key} contrast is '
              '${ratio.toStringAsFixed(2)}:1 (expected >= $nonTextAaMin:1)',
        );
      }
    }
  }

  group('WCAG 2.2 AA theme contrast verification', () {
    test('AppColorsExtension.light passes all text (4.5:1) and border (3.0:1) pairs', () {
      verifyPaletteContrast('light', AppColorsExtension.light);
    });

    test('AppColorsExtension.dark passes all text (4.5:1) and border (3.0:1) pairs', () {
      verifyPaletteContrast('dark', AppColorsExtension.dark);
    });

    test('AppTheme static light constants stay synchronized with AppColorsExtension.light', () {
      const light = AppColorsExtension.light;
      expect(AppTheme.background, light.canvasBackground);
      expect(AppTheme.surface, light.cardBackground);
      expect(AppTheme.surfaceElevated, light.elevatedBackground);
      expect(AppTheme.surfaceMuted, light.mutedBackground);
      expect(AppTheme.border, light.borderDefault);
      expect(AppTheme.borderSubtle, light.borderSubtle);
      expect(AppTheme.borderHover, light.borderHover);
      expect(AppTheme.primary, light.primary);
      expect(AppTheme.accent, light.accent);
      expect(AppTheme.primaryLight, light.primaryLight);
      expect(AppTheme.primaryDark, light.primaryDark);
      expect(AppTheme.primaryTint, light.primaryTint);
      expect(AppTheme.textPrimary, light.textPrimary);
      expect(AppTheme.textSecondary, light.textSecondary);
      expect(AppTheme.textMuted, light.textMuted);
      expect(AppTheme.success, light.success);
      expect(AppTheme.warning, light.warning);
      expect(AppTheme.error, light.error);
      expect(AppTheme.info, light.info);
      expect(AppTheme.coral, light.coral);
    });

    test('AppTheme.buildTheme preserves MD3 dynamic accent overrides', () {
      const seed = Color(0xFF8B5CF6);
      final lightThemed = AppTheme.buildTheme(Brightness.light, seed: seed);
      final darkThemed = AppTheme.buildTheme(Brightness.dark, seed: seed);

      final lightColors = lightThemed.extension<AppColorsExtension>()!;
      final darkColors = darkThemed.extension<AppColorsExtension>()!;

      expect(lightColors.primary, isNot(AppColorsExtension.light.primary));
      expect(darkColors.primary, isNot(AppColorsExtension.dark.primary));
      expect(
        _contrastRatio(lightColors.onPrimary, lightColors.primary),
        greaterThanOrEqualTo(textAaMin),
      );
      expect(
        _contrastRatio(darkColors.onPrimary, darkColors.primary),
        greaterThanOrEqualTo(textAaMin),
      );
    });
  });
}
