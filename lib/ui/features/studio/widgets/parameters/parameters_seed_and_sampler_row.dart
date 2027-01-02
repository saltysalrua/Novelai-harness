import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_seed_settings_overlay.dart';

String _seedModeShortLabel(AppLocalizations l10n, NaiSeedMode mode) =>
    switch (mode) {
      NaiSeedMode.random => l10n.paramsSeedModeRandomShort,
      NaiSeedMode.increase => l10n.paramsSeedModeIncreaseShort,
      NaiSeedMode.fixed => l10n.paramsSeedModeFixedShort,
    };

String _seedTimingLabel(AppLocalizations l10n, NaiSeedTiming timing) =>
    switch (timing) {
      NaiSeedTiming.before => l10n.paramsSeedTimingBefore,
      NaiSeedTiming.after => l10n.paramsSeedTimingAfter,
    };

/// Seed 输入框与 Sampler 下拉并排 (官方两栏排版，高度 40)
class ParametersSeedAndSamplerRow extends StatefulWidget {
  final StudioViewModel viewModel;
  final TextEditingController seedController;
  final bool showSampler;

  const ParametersSeedAndSamplerRow({
    super.key,
    required this.viewModel,
    required this.seedController,
    this.showSampler = true,
  });

  @override
  State<ParametersSeedAndSamplerRow> createState() =>
      _ParametersSeedAndSamplerRowState();
}

class _ParametersSeedAndSamplerRowState
    extends State<ParametersSeedAndSamplerRow> {
  final GlobalKey _buttonKey = GlobalKey();
  late final FocusNode _seedFocusNode;
  bool _isSeedFocused = false;

  @override
  void initState() {
    super.initState();
    _seedFocusNode = FocusNode()..addListener(_handleSeedFocusChange);
  }

  void _handleSeedFocusChange() {
    if (!mounted) return;
    final hasFocus = _seedFocusNode.hasFocus;
    if (_isSeedFocused != hasFocus) {
      setState(() => _isSeedFocused = hasFocus);
    }
  }

  @override
  void dispose() {
    _seedFocusNode.removeListener(_handleSeedFocusChange);
    _seedFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final params = widget.viewModel.params;

    return LayoutBuilder(
      builder: (context, constraints) {
        final samplerColumnWidth =
            ((constraints.maxWidth - AppSpacing.smMd) * (6 / 11)).clamp(
              0.0,
              double.infinity,
            );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: l10n.paramsSectionSeed,
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _SeedInputFieldBox(
                    viewModel: widget.viewModel,
                    seedController: widget.seedController,
                    seedFocusNode: _seedFocusNode,
                    isSeedFocused: _isSeedFocused,
                    buttonKey: _buttonKey,
                  ),
                ],
              ),
            ),
            AppPanelReveal(
              visible: widget.showSampler,
              axis: Axis.horizontal,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.micro,
              enableBlur: false,
              child: SizedBox(
                width: samplerColumnWidth + AppSpacing.smMd,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(width: AppSpacing.smMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppSectionHeader(
                            title: l10n.paramsSectionSampler,
                            padding: EdgeInsets.zero,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          AppDropdown<NaiSampler>.simple(
                            value: params.effectiveSampler,
                            items: NaiSampler.values,
                            labelOf: (s) => s.label,
                            iconOf: (s) => Icons.tune_rounded,
                            enabled: !params.isMediumEffort,
                            onChanged: widget.viewModel.workbench.setSampler,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SeedInputFieldBox extends StatelessWidget {
  final StudioViewModel viewModel;
  final TextEditingController seedController;
  final FocusNode seedFocusNode;
  final bool isSeedFocused;
  final GlobalKey buttonKey;

  const _SeedInputFieldBox({
    required this.viewModel,
    required this.seedController,
    required this.seedFocusNode,
    required this.isSeedFocused,
    required this.buttonKey,
  });

  IconData _modeIcon(NaiSeedMode mode) => switch (mode) {
    NaiSeedMode.random => Icons.eco_rounded,
    NaiSeedMode.increase => Icons.trending_up_rounded,
    NaiSeedMode.fixed => Icons.lock_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = viewModel.params;

    return AppNumericInputFrame(
      height: 38,
      padding: const EdgeInsets.only(
        left: AppSpacing.smMd,
        right: AppSpacing.xs,
      ),
      isFocused: isSeedFocused,
      child: Row(
        children: [
          Expanded(
            child: AppTextField(
              controller: seedController,
              focusNode: seedFocusNode,
              borderless: true,
              keyboardType: TextInputType.number,
              style: TextStyle(
                fontSize: 13,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
              hintText: l10n.paramsSeedHint,
              hintStyle: TextStyle(
                fontSize: 12,
                color: colors.textMuted,
                fontWeight: FontWeight.normal,
              ),
              onChanged: (val) {
                final trimmed = val.trim();
                final seed = trimmed.isEmpty ? -1 : int.tryParse(trimmed);
                if (seed != null && seed != viewModel.params.seed) {
                  viewModel.workbench.setSeed(seed);
                }
              },
              onSubmitted: (val) {
                final parsed = int.tryParse(val.trim());
                viewModel.workbench.setSeed(parsed ?? -1);
              },
            ),
          ),
          AppTooltip(
            triggerMode: TooltipTriggerMode.longPress,
            message: l10n.paramsSeedTooltip(
              _seedModeShortLabel(l10n, params.seedMode),
              _seedTimingLabel(l10n, params.seedTiming),
            ),
            child: AppTactileSurface(
              key: buttonKey,
              tier: AppTactileTier.micro,
              onTap: () => showSeedSettingsMenu(context, viewModel, buttonKey),
              width: 30,
              height: 30,
              alignment: Alignment.center,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              focusBorderRadius: BorderRadius.circular(AppRadius.sm),
              backgroundColor: params.seedMode == NaiSeedMode.fixed
                  ? colors.mutedBackground
                  : colors.primaryTint,
              hoverColor: params.seedMode == NaiSeedMode.fixed
                  ? context.mutedHoverColor
                  : colors.primaryTint.withValues(
                      alpha: AppOpacity.mutedHoverStrong,
                    ),
              semanticButton: true,
              child: AppIconSwap(
                swapKey: params.seedMode,
                enableBlur: false,
                child: Icon(
                  _modeIcon(params.seedMode),
                  size: 16,
                  color: params.seedMode == NaiSeedMode.fixed
                      ? colors.textSecondary
                      : colors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
