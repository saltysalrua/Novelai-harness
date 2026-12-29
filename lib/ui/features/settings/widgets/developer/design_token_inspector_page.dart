import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';

/// Live Design Token & Theme Inspector page showing all 27 `AppColorsExtension`
/// tokens, WCAG 2.1 contrast ratios, live `shadowScale` / `flatFallbackBorder`
/// previews, typography samples, and visual `AppSpacing` / `AppRadius` rulers.
class DesignTokenInspectorPage extends StatefulWidget {
  final Future<void> Function()? onCloseWindow;

  const DesignTokenInspectorPage({super.key, this.onCloseWindow});

  static Future<void> show(
    BuildContext context, {
    Future<void> Function()? onCloseWindow,
  }) {
    AppTooltipCoordinator.dismissAll();
    final navigator = Navigator.of(context, rootNavigator: true);
    final capturedThemes = InheritedTheme.capture(
      from: context,
      to: navigator.context,
    );
    return navigator.push<void>(
      PageRouteBuilder<void>(
        transitionDuration: AppMotion.shouldReduceMotion(context)
            ? Duration.zero
            : AppMotionDurations.fast,
        reverseTransitionDuration: AppMotion.shouldReduceMotion(context)
            ? Duration.zero
            : AppMotionDurations.quick,
        pageBuilder: (ctx, _, _) => capturedThemes.wrap(
          DesignTokenInspectorPage(onCloseWindow: onCloseWindow),
        ),
        transitionsBuilder: (ctx, animation, _, child) {
          if (AppMotion.shouldReduceMotion(ctx)) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: AppMotionCurves.smoothOut,
            reverseCurve: AppMotionCurves.closeEaseReverse,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(
                begin: AppMotionScales.modal,
                end: 1.0,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<DesignTokenInspectorPage> createState() =>
      _DesignTokenInspectorPageState();
}

class _DesignTokenInspectorPageState extends State<DesignTokenInspectorPage> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  static String _hexOf(Color color) {
    final argb = color
        .toARGB32()
        .toRadixString(16)
        .padLeft(8, '0')
        .toUpperCase();
    return '#$argb';
  }

  static double _contrastRatio(Color fg, Color bg) {
    final compositedFg = fg.a < 1.0 ? Color.alphaBlend(fg, bg) : fg;
    final l1 = compositedFg.computeLuminance();
    final l2 = bg.computeLuminance();
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  Future<void> _copyTokenValue(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (!mounted) return;
      AppHaptics.light();
      showAppToast(
        context,
        message: context.l10n.aboutTokenCopied(value),
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DesignTokenInspectorPage',
        operation: 'copyTokenValue',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final typography = context.typography;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    final colorGroups = <String, List<({String name, Color color})>>{
      'Surface (4)': [
        (name: 'canvasBackground', color: colors.canvasBackground),
        (name: 'cardBackground', color: colors.cardBackground),
        (name: 'elevatedBackground', color: colors.elevatedBackground),
        (name: 'mutedBackground', color: colors.mutedBackground),
      ],
      'Border (4)': [
        (name: 'borderSubtle', color: colors.borderSubtle),
        (name: 'borderDefault', color: colors.borderDefault),
        (name: 'borderHover', color: colors.borderHover),
        (name: 'borderFocus', color: colors.borderFocus),
      ],
      'Text (3)': [
        (name: 'textPrimary', color: colors.textPrimary),
        (name: 'textSecondary', color: colors.textSecondary),
        (name: 'textMuted', color: colors.textMuted),
      ],
      'Accent (6)': [
        (name: 'primary', color: colors.primary),
        (name: 'onPrimary', color: colors.onPrimary),
        (name: 'primaryLight', color: colors.primaryLight),
        (name: 'primaryDark', color: colors.primaryDark),
        (name: 'primaryTint', color: colors.primaryTint),
        (name: 'accent', color: colors.accent),
      ],
      'Status (6)': [
        (name: 'success', color: colors.success),
        (name: 'warning', color: colors.warning),
        (name: 'error', color: colors.error),
        (name: 'errorSurface', color: colors.errorSurface),
        (name: 'info', color: colors.info),
        (name: 'coral', color: colors.coral),
      ],
      'Danbooru Tags (4)': [
        (name: 'tagArtist', color: colors.tagArtist),
        (name: 'tagCharacter', color: colors.tagCharacter),
        (name: 'tagCopyright', color: colors.tagCopyright),
        (name: 'tagMeta', color: colors.tagMeta),
      ],
    };

    final contrastPairs = <({String label, Color fg, Color bg})>[
      (
        label: 'textPrimary / cardBackground',
        fg: colors.textPrimary,
        bg: colors.cardBackground,
      ),
      (
        label: 'textSecondary / cardBackground',
        fg: colors.textSecondary,
        bg: colors.cardBackground,
      ),
      (
        label: 'textMuted / cardBackground',
        fg: colors.textMuted,
        bg: colors.cardBackground,
      ),
      (
        label: 'textPrimary / canvasBackground',
        fg: colors.textPrimary,
        bg: colors.canvasBackground,
      ),
      (
        label: 'textSecondary / canvasBackground',
        fg: colors.textSecondary,
        bg: colors.canvasBackground,
      ),
      (
        label: 'textMuted / canvasBackground',
        fg: colors.textMuted,
        bg: colors.canvasBackground,
      ),
      (label: 'onPrimary / primary', fg: colors.onPrimary, bg: colors.primary),
    ];

    const spacingSteps = <({String name, double value})>[
      (name: 'xxs', value: AppSpacing.xxs),
      (name: 'xs', value: AppSpacing.xs),
      (name: 'xsSm', value: AppSpacing.xsSm),
      (name: 'sm', value: AppSpacing.sm),
      (name: 'smMd', value: AppSpacing.smMd),
      (name: 'md', value: AppSpacing.md),
      (name: 'mdLg', value: AppSpacing.mdLg),
      (name: 'lg', value: AppSpacing.lg),
      (name: 'xl', value: AppSpacing.xl),
      (name: 'xxl', value: AppSpacing.xxl),
    ];

    const radiusSteps = <({String name, double value})>[
      (name: 'xxs', value: AppRadius.xxs),
      (name: 'xs', value: AppRadius.xs),
      (name: 'sm', value: AppRadius.sm),
      (name: 'smMd', value: AppRadius.smMd),
      (name: 'md', value: AppRadius.md),
      (name: 'mdLg', value: AppRadius.mdLg),
      (name: 'lg', value: AppRadius.lg),
      (name: 'xl', value: AppRadius.xl),
      (name: 'pill', value: AppRadius.pill),
    ];

    return Scaffold(
      backgroundColor: colors.canvasBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCustomTitleBar)
            CustomTitleBar(onCloseWindow: widget.onCloseWindow),
          Expanded(
            child: SafeArea(
              top: !showCustomTitleBar,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        AppIconButton(
                          icon: Icons.arrow_back_rounded,
                          size: 32,
                          iconSize: 18,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.tonal,
                          tooltip: l10n.close,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: AppSpacing.smMd),
                        Expanded(
                          child: Text(
                            l10n.aboutDesignTokenInspectorTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        AppBadge(
                          label:
                              '${context.isDarkMode ? "Dark" : "Light"} · shadowScale=${colors.shadowScale.toStringAsFixed(2)}',
                          variant: AppBadgeVariant.primary,
                          shape: AppBadgeShape.pill,
                          animate: false,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xxl,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 960),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. All 27 AppColorsExtension tokens
                              for (final group in colorGroups.entries) ...[
                                _InspectorSection(
                                  title: group.key,
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final token in group.value)
                                        _ColorSwatchTile(
                                          name: token.name,
                                          color: token.color,
                                          hex: _hexOf(token.color),
                                          onTap: () => unawaited(
                                            _copyTokenValue(
                                              _hexOf(token.color),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ],

                              // 2. Live WCAG 2.1 Contrast Ratios
                              _InspectorSection(
                                title: 'WCAG 2.1 Contrast Ratios',
                                child: Column(
                                  children: [
                                    for (final pair in contrastPairs) ...[
                                      _ContrastRow(
                                        label: pair.label,
                                        fg: pair.fg,
                                        bg: pair.bg,
                                        ratio: _contrastRatio(pair.fg, pair.bg),
                                      ),
                                      const SizedBox(height: AppSpacing.xsSm),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),

                              // 3. Live shadowScale & flatFallbackBorder previews
                              _InspectorSection(
                                title: 'Shadow Scale & Flat Fallback Border',
                                child: Wrap(
                                  spacing: AppSpacing.md,
                                  runSpacing: AppSpacing.md,
                                  children: const [
                                    _ShadowScalePreviewColumn(
                                      label: 'Flat (0.0)',
                                      scale: 0.0,
                                    ),
                                    _ShadowScalePreviewColumn(
                                      label: 'Subtle (1.0)',
                                      scale: 1.0,
                                    ),
                                    _ShadowScalePreviewColumn(
                                      label: 'Elevated (1.75)',
                                      scale: 1.75,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),

                              // 4. Typography samples
                              _InspectorSection(
                                title: 'Typography & Monospace',
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _TypographySample(
                                      label: 'headlineMedium',
                                      style: typography.headlineMedium,
                                    ),
                                    _TypographySample(
                                      label: 'titleMedium',
                                      style: typography.titleMedium,
                                    ),
                                    _TypographySample(
                                      label: 'bodyMedium',
                                      style: typography.bodyMedium,
                                    ),
                                    _TypographySample(
                                      label: 'bodySmall',
                                      style: typography.bodySmall,
                                    ),
                                    _TypographySample(
                                      label: 'AppTheme.monoStyle',
                                      style: AppTheme.monoStyle(
                                        fontSize: 12.5,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),

                              // 5. AppSpacing (10 steps) & AppRadius (11 steps)
                              _InspectorSection(
                                title: 'AppSpacing (10 steps)',
                                child: Column(
                                  children: [
                                    for (final step in spacingSteps)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: AppSpacing.xsSm,
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 64,
                                              child: Text(
                                                step.name,
                                                style: AppTheme.monoStyle(
                                                  fontSize: 11.5,
                                                  color: colors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              width: step.value * 4,
                                              height: 12,
                                              decoration: BoxDecoration(
                                                color: colors.primary,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      AppRadius.xs,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(
                                              width: AppSpacing.sm,
                                            ),
                                            Text(
                                              '${step.value.toStringAsFixed(0)} dp',
                                              style: AppTheme.monoStyle(
                                                fontSize: 11,
                                                color: colors.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),

                              _InspectorSection(
                                title: 'AppRadius (11 steps)',
                                child: Wrap(
                                  spacing: AppSpacing.smMd,
                                  runSpacing: AppSpacing.smMd,
                                  children: [
                                    for (final step in radiusSteps)
                                      Container(
                                        width: 84,
                                        padding: const EdgeInsets.all(
                                          AppSpacing.sm,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.elevatedBackground,
                                          borderRadius: BorderRadius.circular(
                                            step.value,
                                          ),
                                          border: Border.all(
                                            color: colors.borderDefault,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              step.name,
                                              style: AppTheme.monoStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              '${step.value.toStringAsFixed(0)}dp',
                                              style: AppTheme.monoStyle(
                                                fontSize: 10,
                                                color: colors.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectorSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _InspectorSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.lg),
      elevation: AppSurfaceElevation.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }
}

class _ColorSwatchTile extends StatelessWidget {
  final String name;
  final Color color;
  final String hex;
  final VoidCallback onTap;

  const _ColorSwatchTile({
    required this.name,
    required this.color,
    required this.hex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactilePressable(
      tier: AppTactileTier.row,
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        width: 176,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: colors.borderDefault),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    hex,
                    style: AppTheme.monoStyle(
                      fontSize: 10.5,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContrastRow extends StatelessWidget {
  final String label;
  final Color fg;
  final Color bg;
  final double ratio;

  const _ContrastRow({
    required this.label,
    required this.fg,
    required this.bg,
    required this.ratio,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final passAa = ratio >= 4.5;
    final passAaa = ratio >= 7.0;
    return Row(
      children: [
        Container(
          width: 44,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: colors.borderDefault),
          ),
          child: Text(
            'Aa',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.smMd),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
          ),
        ),
        Text(
          '${ratio.toStringAsFixed(2)}:1',
          style: AppTheme.monoStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppBadge(
          label: passAaa ? 'AAA' : (passAa ? 'AA' : 'FAIL'),
          variant: passAaa
              ? AppBadgeVariant.success
              : (passAa ? AppBadgeVariant.primary : AppBadgeVariant.error),
          shape: AppBadgeShape.pill,
          fontSize: 10,
          animate: false,
        ),
      ],
    );
  }
}

class _ShadowScalePreviewColumn extends StatelessWidget {
  final String label;
  final double scale;

  const _ShadowScalePreviewColumn({required this.label, required this.scale});

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final baseColors = context.colors;
    final overriddenTheme = baseTheme.copyWith(
      extensions: [baseColors.copyWith(shadowScale: scale)],
    );

    return Theme(
      data: overriddenTheme,
      child: Builder(
        builder: (scopedContext) {
          final c = scopedContext.colors;
          final items = <({String name, List<BoxShadow> shadow})>[
            (name: 'shadowControl', shadow: scopedContext.shadowControl),
            (name: 'shadowSurface', shadow: scopedContext.shadowSurface),
            (name: 'shadowPanel', shadow: scopedContext.shadowPanel),
            (name: 'shadowElevated', shadow: scopedContext.shadowElevated),
            (name: 'shadowDialog', shadow: scopedContext.shadowDialog),
          ];
          return SizedBox(
            width: 268,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final item in items) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: c.cardBackground,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: scopedContext.flatFallbackBorder,
                      boxShadow: item.shadow,
                    ),
                    child: Text(
                      item.name,
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TypographySample extends StatelessWidget {
  final String label;
  final TextStyle? style;

  const _TypographySample({required this.label, required this.style});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · ${style?.fontSize?.toStringAsFixed(1) ?? '--'}px',
            style: AppTheme.monoStyle(fontSize: 10.5, color: colors.textMuted),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('NovelAI Harness — 0123456789 AaBbCc', style: style),
        ],
      ),
    );
  }
}
