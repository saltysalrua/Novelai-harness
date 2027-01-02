part of '../models_settings_tab.dart';

/// 按实际供应商名与模型名长度测算跨供应商模型下拉浮层的贴合宽度。
double _measureRoleModelPickerWidth(
  BuildContext context, {
  required List<LlmProviderConfig> providers,
  required bool imageModelsOnly,
  required String? clearLabel,
  required double anchorWidth,
}) {
  const providerStyle = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600);
  const modelStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
  final countStyle = AppTheme.monoStyle(
    fontSize: 11,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  // 外层 padding(16) + 行内左右 padding(24) + 安全缓冲(8)
  const baseChrome = 48.0;
  var widest = 0.0;

  if (clearLabel != null && clearLabel.isNotEmpty) {
    final w =
        measureSingleLinePopoverTextWidth(context, clearLabel, modelStyle) +
        baseChrome +
        26.0;
    if (w > widest) widest = w;
  }

  for (final provider in providers) {
    final eligible =
        !imageModelsOnly || provider.protocol == LlmProtocol.openAiImages
        ? provider.models
        : provider.models.where((m) => m.imageOutput).toList(growable: false);
    if (eligible.isEmpty) continue;

    final headerWidth =
        measureSingleLinePopoverTextWidth(
          context,
          provider.name,
          providerStyle,
        ) +
        measureSingleLinePopoverTextWidth(
          context,
          '${eligible.length}',
          countStyle,
        ) +
        baseChrome +
        AppSpacing.md;
    if (headerWidth > widest) widest = headerWidth;

    for (final model in eligible) {
      var rowWidth =
          measureSingleLinePopoverTextWidth(context, model.name, modelStyle) +
          baseChrome +
          26.0; // 10px gap + 16px check icon
      if (model.isMultimodal) rowWidth += 21.0; // 8px gap + 13px icon
      if (model.supportsThinking) rowWidth += 21.0; // 8px gap + 13px icon
      if (rowWidth > widest) widest = rowWidth;
    }
  }

  final minBound = math.max(anchorWidth, 240.0);
  final maxBound = math.max(minBound, 460.0);
  return widest.clamp(minBound, maxBound).toDouble();
}

/// 跨供应商统一「默认模型」锚定浮层选择器主体（搜索 + 可选清空/跟随项 + 按供应商分组列表）
class _RoleModelPickerBody extends StatefulWidget {
  final List<LlmProviderConfig> providers;
  final String selectedProviderId;
  final String selectedModelId;
  final String? clearLabel;
  final bool imageModelsOnly;
  final void Function(String providerId, String modelId) onPick;

  const _RoleModelPickerBody({
    required this.providers,
    required this.selectedProviderId,
    required this.selectedModelId,
    required this.clearLabel,
    required this.imageModelsOnly,
    required this.onPick,
  });

  @override
  State<_RoleModelPickerBody> createState() => _RoleModelPickerBodyState();
}

class _RoleModelPickerBodyState extends State<_RoleModelPickerBody> {
  String _query = '';

  List<LlmModelConfig> _eligibleModelsOf(LlmProviderConfig provider) {
    if (!widget.imageModelsOnly ||
        provider.protocol == LlmProtocol.openAiImages) {
      return provider.models;
    }
    return provider.models.where((m) => m.imageOutput).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final groups =
        <({LlmProviderConfig provider, List<LlmModelConfig> models})>[
          for (final p in widget.providers)
            () {
              final eligible = _eligibleModelsOf(p);
              final matched =
                  _query.isEmpty || p.name.toLowerCase().contains(_query)
                  ? eligible
                  : eligible
                        .where(
                          (m) =>
                              m.name.toLowerCase().contains(_query) ||
                              m.id.toLowerCase().contains(_query),
                        )
                        .toList(growable: false);
              return (provider: p, models: matched);
            }(),
        ].where((g) => g.models.isNotEmpty).toList(growable: false);

    final isCleared =
        widget.selectedProviderId.trim().isEmpty ||
        widget.selectedModelId.trim().isEmpty;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: AppSearchField(
              hintText: l10n.settingsSearchModelHint,
              debounceDuration: AppMotionDurations.searchDebounce,
              onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
            ),
          ),
          if (widget.clearLabel != null && _query.isEmpty) ...[
            AppTactileSurface(
              tier: AppTactileTier.row,
              hapticTier: AppHapticTier.selection,
              onTap: () => widget.onPick('', ''),
              borderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              backgroundColor: isCleared
                  ? context.tintSurface(
                      colors.primary,
                      alpha: AppOpacity.selectedTint,
                    )
                  : Colors.transparent,
              hoverColor: isCleared
                  ? context.tintSurface(
                      colors.primary,
                      alpha: AppOpacity.selectedHoverTint,
                    )
                  : colors.mutedBackground,
              semanticButton: true,
              semanticSelected: isCleared,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.clearLabel!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isCleared
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isCleared ? colors.primary : colors.textPrimary,
                      ),
                    ),
                  ),
                  if (isCleared) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Icon(Icons.check_rounded, size: 15, color: colors.primary),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Flexible(
            child: groups.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xxl,
                    ),
                    child: Center(
                      child: Text(
                        l10n.commonNoMatchingOptions,
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    ),
                  )
                : AppScrollFadeEdge(
                    scrimColor: colors.cardBackground,
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (var i = 0; i < groups.length; i++) ...[
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              i == 0 ? AppSpacing.sm : AppSpacing.lg,
                              AppSpacing.md,
                              AppSpacing.sm,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    groups[i].provider.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textMuted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Text(
                                  '${groups[i].models.length}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: AppTheme.monoFontFamily,
                                    fontFamilyFallback:
                                        AppTheme.monoFontFamilyFallback,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final model in groups[i].models)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.xs,
                              ),
                              child: () {
                                final isSelected =
                                    groups[i].provider.id ==
                                        widget.selectedProviderId &&
                                    model.id == widget.selectedModelId;
                                return AppTactileSurface(
                                  tier: AppTactileTier.row,
                                  hapticTier: AppHapticTier.selection,
                                  onTap: () => widget.onPick(
                                    groups[i].provider.id,
                                    model.id,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm,
                                  ),
                                  backgroundColor: isSelected
                                      ? context.tintSurface(
                                          colors.primary,
                                          alpha: AppOpacity.selectedTint,
                                        )
                                      : Colors.transparent,
                                  hoverColor: isSelected
                                      ? context.tintSurface(
                                          colors.primary,
                                          alpha: AppOpacity.selectedHoverTint,
                                        )
                                      : colors.mutedBackground,
                                  semanticButton: true,
                                  semanticSelected: isSelected,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          model.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isSelected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: isSelected
                                                ? colors.primary
                                                : colors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (model.isMultimodal) ...[
                                        const SizedBox(width: AppSpacing.sm),
                                        Icon(
                                          Icons.visibility_outlined,
                                          size: 13,
                                          color: colors.success,
                                        ),
                                      ],
                                      if (model.supportsThinking) ...[
                                        const SizedBox(width: AppSpacing.sm),
                                        Icon(
                                          Icons.psychology_outlined,
                                          size: 13,
                                          color: colors.primary,
                                        ),
                                      ],
                                      if (isSelected) ...[
                                        const SizedBox(width: AppSpacing.sm),
                                        Icon(
                                          Icons.check_rounded,
                                          size: 15,
                                          color: colors.primary,
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              }(),
                            ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
