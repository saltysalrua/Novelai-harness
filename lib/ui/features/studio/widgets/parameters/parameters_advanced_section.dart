import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/watermark_pad_picker.dart';

/// Advanced Settings 折叠面板 (CFG Rescale + Noise Schedule + 元数据/水印)
class ParametersAdvancedSection extends StatelessWidget {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  final StudioViewModel viewModel;

  const ParametersAdvancedSection({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = viewModel.params;

    return AppCollapsibleSection(
      title: l10n.paramsSectionAdvanced,
      isCard: true,
      outlined: false,
      backgroundColor: colors.elevatedBackground,
      radius: AppRadius.lg,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppNumberSlider(
            title: l10n.paramsPromptGuidanceRescale,
            value: params.effectiveCfgRescale,
            min: 0.0,
            max: 1.0,
            fractionDigits: 2,
            enabled: !params.isMediumEffort,
            onChanged: (v) =>
                viewModel.updateParams(params.copyWith(cfgRescale: v)),
          ),
          const SizedBox(height: AppSpacing.md),
          SectionHeader(l10n.paramsSectionNoiseSchedule),
          const SizedBox(height: AppSpacing.sm),
          AppDropdown<NoiseSchedule>.simple(
            value: params.noiseSchedule,
            items: NoiseSchedule.values,
            labelOf: (n) => n.label,
            iconOf: (n) => Icons.waves_rounded,
            onChanged: (n) =>
                viewModel.updateParams(params.copyWith(noiseSchedule: n)),
          ),
          const SizedBox(height: AppSpacing.md),
          ListenableBuilder(
            listenable: TickerMode.valuesOf(context).enabled
                ? viewModel.canvas
                : _emptyListenable,
            builder: (context, _) {
              final showKeepOriginal =
                  viewModel.canvas.stripMetadata ||
                  viewModel.canvas.enableWatermark;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSettingGroup(
                    children: [
                      AppSettingTile.switchTile(
                        title: l10n.paramsStripMetadata,
                        value: viewModel.canvas.stripMetadata,
                        onChanged: (val) =>
                            viewModel.canvas.setStripMetadata(val),
                      ),
                      AppSettingTile.switchTile(
                        title: l10n.paramsAddWatermark,
                        value: viewModel.canvas.enableWatermark,
                        onChanged: (val) =>
                            viewModel.canvas.setEnableWatermark(val),
                      ),
                      AppPanelReveal(
                        visible: showKeepOriginal,
                        openDuration: AppMotionDurations.fast,
                        closeDuration: AppMotionDurations.quick,
                        slideOffset: AppMotionDistances.base,
                        enableBlur: false,
                        child: AppSettingTile.switchTile(
                          title: l10n.paramsKeepOriginalImage,
                          value: viewModel.canvas.keepOriginalImage,
                          onChanged: (val) =>
                              viewModel.canvas.setKeepOriginalImage(val),
                        ),
                      ),
                    ],
                  ),
                  AppPanelReveal(
                    visible: viewModel.canvas.enableWatermark,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.base,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: ValueListenableBuilder<WatermarkConfig>(
                        valueListenable: viewModel.canvas.watermarkNotifier,
                        builder: (context, wmConfig, _) => WatermarkPadPicker(
                          config: wmConfig,
                          onChanged: (newCfg) =>
                              viewModel.canvas.updateWatermarkConfig(newCfg),
                          viewModel: viewModel,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
