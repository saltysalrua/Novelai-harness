import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// AI 整图编辑绘图模型配置卡 (支持在修复页直接切换供应商与绘图模型)
class InpaintAiEditModelCard extends StatelessWidget {
  final StudioViewModel viewModel;

  const InpaintAiEditModelCard({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final inpaintCtrl = viewModel.inpaint;
    final providers = inpaintCtrl.availableImageEditProviders;
    final selectedProviderId = inpaintCtrl.imageEditProviderId;
    final selectedModelId = inpaintCtrl.imageEditModelId;
    final imageModels = inpaintCtrl.imageEditProviderModels;
    final selectedProvider = providers
        .where((p) => p.id == selectedProviderId)
        .firstOrNull;
    final missingApiKey =
        selectedProvider != null && selectedProvider.apiKey.trim().isEmpty;

    final nameCounts = <String, int>{};
    for (final m in imageModels) {
      nameCounts[m.name] = (nameCounts[m.name] ?? 0) + 1;
    }

    return AppCollapsibleSection(
      isCard: true,
      outlined: false,
      backgroundColor: colors.elevatedBackground,
      radius: AppRadius.lg,
      initiallyExpanded: true,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      headerWidget: Row(
        children: [
          Icon(Icons.image_outlined, size: 14, color: colors.textSecondary),
          const SizedBox(width: AppSpacing.xsSm),
          Expanded(
            child: Text(
              l10n.settingsImageEditModelTitle,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      trailing: AppBadge(
        label: l10n.inpaintConsumeQuota,
        variant: AppBadgeVariant.warning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.inpaintProvider,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          AppDropdown<String>(
            value: selectedProviderId,
            variant: AppDropdownVariant.compact,
            items: [
              AppDropdownItem(value: '', label: l10n.commonNotConfigured),
              ...providers.map(
                (p) => AppDropdownItem(value: p.id, label: p.name),
              ),
            ],
            onChanged: inpaintCtrl.setImageEditProvider,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            l10n.paramsSectionModel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          AppDropdown<String>(
            value: selectedModelId,
            enabled: selectedProviderId.isNotEmpty,
            variant: AppDropdownVariant.compact,
            items: [
              AppDropdownItem(
                value: '',
                label: l10n.settingsDropdownNoModelSelected,
              ),
              ...imageModels.map(
                (m) => AppDropdownItem(
                  value: m.id,
                  label: (nameCounts[m.name] ?? 0) > 1
                      ? '${m.name} (${m.id})'
                      : m.name,
                  tooltip: m.id,
                ),
              ),
              if (selectedModelId.isNotEmpty &&
                  !imageModels.any((m) => m.id == selectedModelId))
                AppDropdownItem(
                  value: selectedModelId,
                  label: l10n.settingsImageEditUnrecognizedModel(
                    selectedModelId,
                  ),
                ),
            ],
            onChanged: inpaintCtrl.setImageEditModel,
          ),
          if (selectedModelId.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                selectedModelId,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  color: colors.textSecondary,
                ),
              ),
            ),
          if (missingApiKey)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                l10n.vmAiEditNoKey(selectedProvider.name),
                style: TextStyle(fontSize: 11, color: colors.warning),
              ),
            ),
        ],
      ),
    );
  }
}
