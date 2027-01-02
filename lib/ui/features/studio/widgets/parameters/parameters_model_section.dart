import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// NovelAI 模式模型选择与算力档位区块。
class ParametersModelSection extends StatelessWidget {
  final StudioViewModel viewModel;

  const ParametersModelSection({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final params = viewModel.params;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.paramsSectionModel,
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppDropdown<NaiModel>.simple(
          value: params.model,
          items: NaiModel.values,
          labelOf: (m) => m.label,
          iconOf: (m) => Icons.layers_outlined,
          trailingOf: (m, _) => m.isV5
              ? Text(
                  'V5',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: context.colors.primary,
                  ),
                )
              : null,
          onChanged: viewModel.selectModel,
        ),
        AppPanelReveal(
          visible: params.supportsEffort,
          openDuration: AppMotionDurations.fast,
          closeDuration: AppMotionDurations.quick,
          slideOffset: AppMotionDistances.base,
          enableBlur: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.md),
              AppSectionHeader(
                title: l10n.paramsEffort,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppSegmentedCardBar<NaiEffort>(
                items: [
                  AppSegmentedItem(
                    value: NaiEffort.high,
                    label: l10n.paramsEffortHigh,
                  ),
                  AppSegmentedItem(
                    value: NaiEffort.medium,
                    label: l10n.paramsEffortMedium,
                  ),
                ],
                selectedValue: params.effectiveEffort,
                expand: true,
                enabled: !params.isEffortForcedByPreciseReference,
                onValueChanged: params.isEffortForcedByPreciseReference
                    ? null
                    : viewModel.setEffort,
              ),
              AppPanelReveal(
                visible: params.isEffortForcedByPreciseReference,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.warning.withValues(
                        alpha: AppOpacity.tintSubtle,
                      ),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(
                        color: context.colors.warning.withValues(
                          alpha: AppOpacity.borderSubtle,
                        ),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 14,
                          color: context.colors.warning,
                        ),
                        const SizedBox(width: AppSpacing.xsSm),
                        Expanded(
                          child: Text(
                            l10n.paramsEffortForcedByReferenceHint,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.4,
                              color: context.colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AppPanelReveal(
                visible: params.isMediumEffort,
                alignment: Alignment.topLeft,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(
                    l10n.paramsEffortMediumHint,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
