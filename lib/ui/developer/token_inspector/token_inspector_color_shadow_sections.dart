part of 'design_token_inspector_page.dart';

class _InspectorColorsSection extends StatelessWidget {
  final ValueChanged<String> onCopyToken;

  const _InspectorColorsSection({required this.onCopyToken});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorGroups = _buildColorGroups(context);
    final contrastPairs = _buildContrastPairs(context);

    return Column(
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
                    onTap: () => onCopyToken(_hexOf(token.color)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],

        // 1b. AppChromeColors static chrome & overlay tokens
        _InspectorSection(
          title: l10n.tokenInspectorSectionChromeColors(_chromeColors.length),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final token in _chromeColors)
                _ColorSwatchTile(
                  name: token.name,
                  color: token.color,
                  hex: _hexOf(token.color),
                  onTap: () => onCopyToken(_hexOf(token.color)),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 2. Live WCAG 2.1 Contrast Ratios
        _InspectorSection(
          title: l10n.tokenInspectorSectionWcag,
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
      ],
    );
  }
}

class _InspectorShadowsGlassSection extends StatelessWidget {
  const _InspectorShadowsGlassSection();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 3. Live shadowScale & surfaceBorder previews (all ThemeContextX tiers)
        _InspectorSection(
          title: l10n.tokenInspectorSectionShadowScale,
          child: Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              _ShadowScalePreviewColumn(
                label: l10n.tokenInspectorShadowFlat,
                scale: 0.0,
              ),
              _ShadowScalePreviewColumn(
                label: '${l10n.shadowIntensitySubtle} (1.0)',
                scale: 1.0,
              ),
              _ShadowScalePreviewColumn(
                label: '${l10n.shadowIntensityElevated} (1.75)',
                scale: 1.75,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 3b. Live AppGlass frosted previews
        _InspectorSection(
          title: l10n.tokenInspectorSectionGlass,
          child: const _GlassPreviewRow(),
        ),
        const SizedBox(height: AppSpacing.lg),

        // 3c. 2x2 Glass x Surface Border Matrix
        _InspectorSection(
          title: l10n.tokenInspectorSectionSurfaceMatrix,
          child: const _SurfaceGlassBorderMatrix(),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}
