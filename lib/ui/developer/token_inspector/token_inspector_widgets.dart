part of 'design_token_inspector_page.dart';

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
          label: passAaa
              ? 'AAA'
              : (passAa ? 'AA' : context.l10n.tokenInspectorWcagFail),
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
            (name: 'shadowSubtle', shadow: scopedContext.shadowSubtle),
            (name: 'shadowControl', shadow: scopedContext.shadowControl),
            (
              name: 'shadowSegmentedThumb',
              shadow: scopedContext.shadowSegmentedThumb,
            ),
            (name: 'shadowSurface', shadow: scopedContext.shadowSurface),
            (
              name: 'shadowSurfaceHover',
              shadow: scopedContext.shadowSurfaceHover,
            ),
            (name: 'shadowPanel', shadow: scopedContext.shadowPanel),
            (name: 'shadowComposer', shadow: scopedContext.shadowComposer),
            (
              name: 'shadowComposerFocused',
              shadow: scopedContext.shadowComposerFocused,
            ),
            (name: 'shadowElevated', shadow: scopedContext.shadowElevated),
            (name: 'shadowBoardCard', shadow: scopedContext.shadowBoardCard),
            (
              name: 'shadowBoardToolbar',
              shadow: scopedContext.shadowBoardToolbar,
            ),
            (name: 'shadowBoardNote', shadow: scopedContext.shadowBoardNote),
            (
              name: scopedContext.l10n.tokenInspectorShadowDialogUnscaled,
              shadow: scopedContext.shadowDialog,
            ),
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
                      border: scopedContext.surfaceBorder,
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
          Text('SaltToast 盐吐司 — 0123456789 AaBbCc', style: style),
        ],
      ),
    );
  }
}

class _OpacitySwatchTile extends StatelessWidget {
  final String name;
  final double value;
  final VoidCallback onTap;

  const _OpacitySwatchTile({
    required this.name,
    required this.value,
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
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: colors.borderDefault),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: value),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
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
                    value.toStringAsFixed(2),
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

class _GlassPreviewRow extends StatelessWidget {
  const _GlassPreviewRow();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget buildCard({
      required String title,
      required String spec,
      required AppFloatingDockSurface surface,
    }) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          width: 280,
          height: 100,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: context.surfaceBorder,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _InspectorBackdropPainter(
                  primaryColor: colors.accent,
                  secondaryColor: colors.primaryTint,
                  surfaceColor: colors.elevatedBackground,
                ),
              ),
              Center(
                child: AppFloatingDock(
                  surface: surface,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppTheme.monoStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        spec,
                        style: AppTheme.monoStyle(
                          fontSize: 10,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        buildCard(
          title: 'AppGlass.pill',
          spec: 'σ=${AppGlass.pillBlurSigma} · glassPill',
          surface: AppFloatingDockSurface.glassPill,
        ),
        buildCard(
          title: 'AppGlass.dock',
          spec: 'σ=${AppGlass.dockBlurSigma} · glassDock',
          surface: AppFloatingDockSurface.glassDock,
        ),
      ],
    );
  }
}

class _SurfaceGlassBorderMatrix extends StatelessWidget {
  const _SurfaceGlassBorderMatrix();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final baseTheme = Theme.of(context);
    final baseColors = context.colors;

    final combinations = <({bool glass, bool borders, String label})>[
      (
        glass: true,
        borders: true,
        label:
            '${l10n.tokenInspectorGlassOn} · ${l10n.tokenInspectorBordersOn}',
      ),
      (
        glass: true,
        borders: false,
        label:
            '${l10n.tokenInspectorGlassOn} · ${l10n.tokenInspectorBordersOff}',
      ),
      (
        glass: false,
        borders: true,
        label:
            '${l10n.tokenInspectorGlassOff} · ${l10n.tokenInspectorBordersOn}',
      ),
      (
        glass: false,
        borders: false,
        label:
            '${l10n.tokenInspectorGlassOff} · ${l10n.tokenInspectorBordersOff}',
      ),
    ];

    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        for (final combo in combinations)
          Theme(
            data: baseTheme.copyWith(
              extensions: [
                baseColors.copyWith(
                  enableGlassEffect: combo.glass,
                  showSurfaceBorders: combo.borders,
                ),
              ],
            ),
            child: Builder(
              builder: (scopedContext) {
                final scopedColors = scopedContext.colors;
                return SizedBox(
                  width: 248,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        combo.label,
                        style: AppTheme.monoStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: scopedColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: SizedBox(
                          height: 80,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CustomPaint(
                                painter: _InspectorBackdropPainter(
                                  primaryColor: scopedColors.accent,
                                  secondaryColor: scopedColors.primaryTint,
                                  surfaceColor: scopedColors.elevatedBackground,
                                ),
                              ),
                              Center(
                                child: AppFloatingDock(
                                  surface: AppFloatingDockSurface.glassPill,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.xsSm,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        combo.glass
                                            ? Icons.blur_on_rounded
                                            : Icons.blur_off_rounded,
                                        size: 14,
                                        color: scopedColors.accent,
                                      ),
                                      const SizedBox(width: AppSpacing.xsSm),
                                      Text(
                                        'AppFloatingDock',
                                        style: AppTheme.monoStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: scopedColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                          vertical: AppSpacing.xsSm,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              combo.borders
                                  ? Icons.border_outer_rounded
                                  : Icons.border_clear_rounded,
                              size: 14,
                              color: scopedColors.textSecondary,
                            ),
                            const SizedBox(width: AppSpacing.xsSm),
                            Text(
                              'AppCard',
                              style: AppTheme.monoStyle(
                                fontSize: 11,
                                color: scopedColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _InspectorBackdropPainter extends CustomPainter {
  final Color primaryColor;
  final Color secondaryColor;
  final Color surfaceColor;

  const _InspectorBackdropPainter({
    required this.primaryColor,
    required this.secondaryColor,
    required this.surfaceColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = surfaceColor;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final stripePaint = Paint()
      ..color = primaryColor.withValues(alpha: AppOpacity.tintStrong)
      ..strokeWidth = 10;
    for (double x = -size.height; x < size.width + size.height; x += 24) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stripePaint,
      );
    }

    final dotPaint = Paint()
      ..color = secondaryColor.withValues(alpha: AppOpacity.mutedHoverStrong);
    canvas.drawCircle(
      Offset(size.width * 0.22, size.height * 0.35),
      20,
      dotPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.78, size.height * 0.68),
      24,
      dotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _InspectorBackdropPainter oldDelegate) =>
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor ||
      oldDelegate.surfaceColor != surfaceColor;
}

class _TokenChipTile extends StatelessWidget {
  final String name;
  final String value;
  final bool highlightWarning;
  final VoidCallback onTap;

  const _TokenChipTile({
    required this.name,
    required this.value,
    this.highlightWarning = false,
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
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.smMd,
          vertical: AppSpacing.xsSm,
        ),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: highlightWarning
                ? colors.warning.withValues(alpha: AppOpacity.borderActive)
                : colors.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.monoStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (highlightWarning)
              AppBadge(
                label: value,
                variant: AppBadgeVariant.warning,
                shape: AppBadgeShape.pill,
                fontSize: 10,
                animate: false,
              )
            else
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoStyle(
                    fontSize: 10.5,
                    color: colors.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
