part of 'design_token_inspector_page.dart';

class _InspectorTypographyScalesSection extends StatelessWidget {
  final ValueChanged<String> onCopyToken;

  const _InspectorTypographyScalesSection({required this.onCopyToken});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final typography = context.typography;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 4. Typography samples
        _InspectorSection(
          title: l10n.tokenInspectorSectionTypography,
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

        // 5. AppSpacing ruler
        _InspectorSection(
          title: l10n.tokenInspectorSectionSpacing(_spacingSteps.length),
          child: Column(
            children: [
              for (final step in _spacingSteps)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
                  child: AppTactilePressable(
                    tier: AppTactileTier.row,
                    focusBorderRadius: BorderRadius.circular(AppRadius.sm),
                    onTap: () => onCopyToken(
                      'AppSpacing.${step.name} (${_formatDp(step.value)})',
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xxs,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 64,
                            child: Text(
                              step.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.monoStyle(
                                fontSize: 11.5,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, barConstraints) {
                                final barWidth = math.min(
                                  step.value * 4,
                                  barConstraints.maxWidth,
                                );
                                return Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    width: barWidth,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.xs,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            '${step.value.toStringAsFixed(0)} dp',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.monoStyle(
                              fontSize: 11,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 5b. AppRadius tiles
        _InspectorSection(
          title: l10n.tokenInspectorSectionRadius(_radiusSteps.length),
          child: Wrap(
            spacing: AppSpacing.smMd,
            runSpacing: AppSpacing.smMd,
            children: [
              for (final step in _radiusSteps)
                AppTactilePressable(
                  tier: AppTactileTier.row,
                  focusBorderRadius: BorderRadius.circular(step.value),
                  onTap: () => onCopyToken(
                    'AppRadius.${step.name} (${_formatDp(step.value)})',
                  ),
                  child: Container(
                    width: 84,
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.elevatedBackground,
                      borderRadius: BorderRadius.circular(step.value),
                      border: Border.all(color: colors.borderDefault),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          step.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.monoStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          _formatDp(step.value),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.monoStyle(
                            fontSize: 10,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 5c. AppLayoutBreakpoints viewport check
        _InspectorSection(
          title: l10n.tokenInspectorSectionBreakpoints(
            _breakpointTokens.length,
          ),
          child: Builder(
            builder: (context) {
              final viewportWidth = MediaQuery.sizeOf(context).width;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.tokenInspectorCurrentViewport(
                      viewportWidth.toStringAsFixed(0),
                    ),
                    style: AppTheme.monoStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final bp in _breakpointTokens)
                        _TokenChipTile(
                          name: bp.name,
                          value:
                              '${_formatDp(bp.width)}${viewportWidth >= bp.width ? ' ✓' : ''}',
                          highlightWarning: viewportWidth >= bp.width,
                          onTap: () => onCopyToken(
                            'AppLayoutBreakpoints.${bp.name} (${_formatDp(bp.width)})',
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 5d. AppOpacity swatches
        _InspectorSection(
          title: l10n.tokenInspectorSectionOpacity(_opacityTokens.length),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final token in _opacityTokens)
                _OpacitySwatchTile(
                  name: token.name,
                  value: token.value,
                  onTap: () => onCopyToken(
                    'AppOpacity.${token.name} (${token.value.toStringAsFixed(2)})',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}

class _InspectorMotionSection extends StatelessWidget {
  final ValueChanged<String> onCopyToken;

  const _InspectorMotionSection({required this.onCopyToken});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final motionSpringTokens = _buildMotionSpringTokens();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InspectorSection(
          title: l10n.tokenInspectorSectionMotionDurations(
            _motionDurationTokens.length,
          ),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final item in _motionDurationTokens)
                _TokenChipTile(
                  name: item.name,
                  value: '${item.value.inMilliseconds}ms',
                  onTap: () => onCopyToken(
                    'AppMotionDurations.${item.name} (${item.value.inMilliseconds}ms)',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        _InspectorSection(
          title: l10n.tokenInspectorSectionMotionCurves(
            _motionCurveTokens.length,
          ),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final item in _motionCurveTokens)
                _TokenChipTile(
                  name: item.name,
                  value: item.overshoot
                      ? l10n.tokenInspectorCurveOvershootTag
                      : l10n.tokenInspectorCurveStandardTag,
                  highlightWarning: item.overshoot,
                  onTap: () => onCopyToken('AppMotionCurves.${item.name}'),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        _InspectorSection(
          title: l10n.tokenInspectorSectionMotionGeometry,
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final item in _motionGeometryTokens)
                _TokenChipTile(
                  name: '${item.family}.${item.name}',
                  value: item.value,
                  onTap: () => onCopyToken(
                    'AppMotion${item.family}.${item.name} (${item.value})',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        _InspectorSection(
          title: l10n.tokenInspectorSectionMotionSprings(
            motionSpringTokens.length,
          ),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final item in motionSpringTokens)
                _TokenChipTile(
                  name: item.name,
                  value: item.value,
                  onTap: () => onCopyToken(item.copy),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
