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
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Icon(
            Icons.search_off_rounded,
            size: 22,
            color: colors.textMuted,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      itemCount: presets.length,
      itemBuilder: (context, index) {
        final preset = presets[index];
        final isSelected = preset.id == currentPresetId;
        final desc = preset.description.trim();
        return AppTactileSurface(
          key: ValueKey('chat_preset_option_${preset.id}'),
          tier: AppTactileTier.row,
          onTap: () => onSelectPresetId(preset.id),
          borderRadius: BorderRadius.circular(AppRadius.md),
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          backgroundColor: isSelected ? colors.primaryTint : null,
          hoverColor: isSelected
              ? colors.primaryTint
              : colors.mutedBackground.withValues(alpha: 0.6),
          semanticButton: true,
          semanticSelected: isSelected,
          child: Row(
            children: [
              Icon(
                Icons.tune_rounded,
                size: 15,
                color: isSelected ? colors.primary : colors.textMuted,
              ),
              const SizedBox(width: 8),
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
                        color: isSelected ? colors.primary : colors.textPrimary,
                      ),
                    ),
                    if (desc.isNotEmpty) ...[
                      const SizedBox(height: 1.5),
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
              const SizedBox(width: 8),
              _PickerSelectedCheck(isSelected: isSelected),
            ],
          ),
        );
      },
    );
  }
}

class _ModelPickerModelList extends StatelessWidget {
  final List<LlmModelConfig> models;
  final String activeModelId;
  final ValueChanged<String> onSelectModel;

  const _ModelPickerModelList({
    required this.models,
    required this.activeModelId,
    required this.onSelectModel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (models.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Icon(
            Icons.search_off_rounded,
            size: 22,
            color: colors.textMuted,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      itemCount: models.length,
      itemBuilder: (context, index) {
        final model = models[index];
        final isSelected = model.id == activeModelId;
        return AppTactileSurface(
          key: ValueKey('chat_model_option_${model.id}'),
          tier: AppTactileTier.row,
          onTap: () => onSelectModel(model.id),
          borderRadius: BorderRadius.circular(AppRadius.md),
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          backgroundColor: isSelected ? colors.primaryTint : null,
          hoverColor: isSelected
              ? colors.primaryTint
              : colors.mutedBackground.withValues(alpha: 0.6),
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
                const SizedBox(width: 6),
                Icon(
                  Icons.visibility_outlined,
                  size: 13,
                  color: colors.success,
                ),
              ],
              if (model.supportsThinking) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.psychology_outlined,
                  size: 13,
                  color: colors.primary,
                ),
              ],
              const SizedBox(width: 8),
              _PickerSelectedCheck(isSelected: isSelected),
            ],
          ),
        );
      },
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
