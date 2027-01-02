part of '../agent_chat_input_bar.dart';

typedef _PickerPresetItem = ({String id, String name, String description});

class _ModelPickerPresetList extends StatelessWidget {
  final List<_PickerPresetItem> presets;
  final String currentPresetId;
  final ValueChanged<String> onSelectPresetId;

  const _ModelPickerPresetList({
    required this.presets,
    required this.currentPresetId,
    required this.onSelectPresetId,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (presets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: AppEmptyState(
          icon: Icons.search_off_rounded,
          title: context.l10n.chatModelPickerNoResults,
          isCompact: true,
        ),
      );
    }
    return AppScrollFadeEdge(
      scrimColor: colors.cardBackground,
      child: AppPopoverListView(
        padding: EdgeInsets.zero,
        itemCount: presets.length,
        itemBuilder: (context, index) {
          final preset = presets[index];
          final isSelected = preset.id == currentPresetId;
          final desc = preset.description.trim();
          return Padding(
            padding: EdgeInsets.only(
              bottom: index < presets.length - 1 ? 3.0 : 0.0,
            ),
            child: AppTactileSurface(
              key: ValueKey('chat_preset_option_${preset.id}'),
              tier: AppTactileTier.row,
              hapticTier: AppHapticTier.selection,
              onTap: () => onSelectPresetId(preset.id),
              borderRadius: BorderRadius.circular(AppRadius.md),
              focusBorderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.smMd,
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
                  Icon(
                    Icons.tune_rounded,
                    size: 15,
                    color: isSelected ? colors.primary : colors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isSelected
                                ? colors.primary
                                : colors.textPrimary,
                          ),
                        ),
                        if (desc.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            desc,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.smMd),
                  _PickerSelectedCheck(isSelected: isSelected),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

typedef _PickerProviderGroup = ({
  LlmProviderConfig provider,
  List<LlmModelConfig> models,
});

sealed class _ModelListEntry {
  const _ModelListEntry();
}

final class _ModelListHeaderEntry extends _ModelListEntry {
  final LlmProviderConfig provider;
  final int count;
  final bool isFirst;

  const _ModelListHeaderEntry({
    required this.provider,
    required this.count,
    required this.isFirst,
  });
}

final class _ModelListItemEntry extends _ModelListEntry {
  final LlmProviderConfig provider;
  final LlmModelConfig model;
  final bool useCompositeKey;

  const _ModelListItemEntry({
    required this.provider,
    required this.model,
    required this.useCompositeKey,
  });
}

class _ModelPickerModelList extends StatelessWidget {
  final List<_PickerProviderGroup> groups;
  final String activeProviderId;
  final String activeModelId;
  final bool showGroupHeaders;
  final int otherProvidersMatchCount;
  final VoidCallback? onSearchAllProviders;
  final void Function(String providerId, String modelId) onSelectModel;

  const _ModelPickerModelList({
    required this.groups,
    required this.activeProviderId,
    required this.activeModelId,
    required this.showGroupHeaders,
    this.otherProvidersMatchCount = 0,
    this.onSearchAllProviders,
    required this.onSelectModel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: AppEmptyState(
          icon: Icons.search_off_rounded,
          title: context.l10n.chatModelPickerNoResults,
          isCompact: true,
          action: otherProvidersMatchCount > 0 && onSearchAllProviders != null
              ? AppTactileSurface(
                  key: const ValueKey('chat_model_search_all_providers_button'),
                  tier: AppTactileTier.button,
                  onTap: onSearchAllProviders,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  backgroundColor: colors.primaryTint,
                  hoverColor: colors.primary.withValues(
                    alpha: AppOpacity.selectedHoverTint,
                  ),
                  padding: AppPillMetrics.paddingForContent(
                    fontSize: 12.0,
                    vertical: AppSpacing.xsSm,
                    normalHorizontal: AppSpacing.smMd,
                  ),
                  semanticButton: true,
                  child: Text(
                    context.l10n.chatModelSearchAllProviders(
                      otherProvidersMatchCount,
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                )
              : null,
        ),
      );
    }

    final modelIdCounts = <String, int>{};
    for (final group in groups) {
      for (final model in group.models) {
        modelIdCounts[model.id] = (modelIdCounts[model.id] ?? 0) + 1;
      }
    }

    final entries = <_ModelListEntry>[];
    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      if (showGroupHeaders) {
        entries.add(
          _ModelListHeaderEntry(
            provider: group.provider,
            count: group.models.length,
            isFirst: i == 0,
          ),
        );
      }
      for (final model in group.models) {
        final duplicate = (modelIdCounts[model.id] ?? 0) > 1;
        entries.add(
          _ModelListItemEntry(
            provider: group.provider,
            model: model,
            useCompositeKey: duplicate,
          ),
        );
      }
    }

    return AppScrollFadeEdge(
      scrimColor: colors.cardBackground,
      child: AppPopoverListView(
        padding: EdgeInsets.zero,
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          return switch (entry) {
            _ModelListHeaderEntry(
              :final provider,
              :final count,
              :final isFirst,
            ) =>
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  isFirst ? 6 : AppSpacing.lg + 2,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    if (provider.id == activeProviderId) ...[
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
                    ],
                    Expanded(
                      child: Text(
                        provider.name,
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
                      '$count',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            _ModelListItemEntry(
              :final provider,
              :final model,
              :final useCompositeKey,
            ) =>
              Padding(
                padding: EdgeInsets.only(
                  bottom: index < entries.length - 1 ? 3.0 : 0.0,
                ),
                child: _buildModelRow(
                  context,
                  colors: colors,
                  provider: provider,
                  model: model,
                  useCompositeKey: useCompositeKey,
                ),
              ),
          };
        },
      ),
    );
  }

  Widget _buildModelRow(
    BuildContext context, {
    required AppColorsExtension colors,
    required LlmProviderConfig provider,
    required LlmModelConfig model,
    required bool useCompositeKey,
  }) {
    final isSelected =
        provider.id == activeProviderId && model.id == activeModelId;
    final keyStr = useCompositeKey
        ? 'chat_model_option_${provider.id}_${model.id}'
        : 'chat_model_option_${model.id}';
    return AppTactileSurface(
      key: ValueKey(keyStr),
      tier: AppTactileTier.row,
      hapticTier: AppHapticTier.selection,
      onTap: () => onSelectModel(provider.id, model.id),
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.smMd,
      ),
      backgroundColor: isSelected
          ? context.tintSurface(colors.primary, alpha: AppOpacity.selectedTint)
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
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected ? colors.primary : colors.textPrimary,
              ),
            ),
          ),
          if (model.isMultimodal) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.visibility_outlined, size: 13, color: colors.success),
          ],
          if (model.supportsThinking) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.psychology_outlined, size: 13, color: colors.primary),
          ],
          const SizedBox(width: AppSpacing.smMd),
          _PickerSelectedCheck(isSelected: isSelected),
        ],
      ),
    );
  }
}

class _PickerSelectedCheck extends StatelessWidget {
  final bool isSelected;

  const _PickerSelectedCheck({required this.isSelected});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppIconSwap(
      swapKey: isSelected,
      enableBlur: false,
      duration: AppMotionDurations.quick,
      child: isSelected
          ? Icon(
              Icons.check_rounded,
              key: const ValueKey(true),
              size: 16,
              color: colors.primary,
            )
          : const SizedBox(key: ValueKey(false), width: 16, height: 16),
    );
  }
}
