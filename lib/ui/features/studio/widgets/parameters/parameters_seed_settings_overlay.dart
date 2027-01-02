import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 在 Seed 按钮下方弹出种子模式与生成控制小选择框
void showSeedSettingsMenu(
  BuildContext context,
  StudioViewModel viewModel,
  GlobalKey buttonKey,
) {
  final anchorContext = buttonKey.currentContext ?? context;
  unawaited(
    showAnchoredPopover<void>(
      context: anchorContext,
      preferAbove: false,
      gap: 4,
      minWidth: 248,
      maxWidth: 248,
      maxHeight: 380,
      builder: (_) => _SeedSettingsOverlay(viewModel: viewModel),
    ),
  );
}

/// 只读导览预览：直接复用生产种子模式与更新时机弹层。
class SeedSettingsPopoverPreview extends StatelessWidget {
  final StudioViewModel viewModel;

  const SeedSettingsPopoverPreview({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: IgnorePointer(child: _SeedSettingsOverlay(viewModel: viewModel)),
    );
  }
}

class _SeedSettingsOverlay extends StatelessWidget {
  final StudioViewModel viewModel;

  const _SeedSettingsOverlay({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: ListenableBuilder(
        listenable: viewModel.workbench,
        builder: (context, _) {
          final params = viewModel.params;
          final l10n = context.l10n;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _overlayGroupLabel(context, l10n.paramsSeedModeGroup),
              AppSegmentedCardBar<NaiSeedMode>(
                items: [
                  AppSegmentedItem(
                    value: NaiSeedMode.random,
                    label: l10n.paramsSeedModeRandomShort,
                  ),
                  AppSegmentedItem(
                    value: NaiSeedMode.increase,
                    label: l10n.paramsSeedModeIncreaseShort,
                  ),
                  AppSegmentedItem(
                    value: NaiSeedMode.fixed,
                    label: l10n.paramsSeedModeFixedShort,
                  ),
                ],
                selectedValue: params.seedMode,
                expand: true,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xsSm,
                  vertical: AppSpacing.xsSm,
                ),
                onValueChanged: viewModel.setSeedMode,
              ),
              _overlayDivider(context),
              _overlayGroupLabel(context, l10n.paramsSeedTimingGroup),
              AppSegmentedCardBar<NaiSeedTiming>(
                items: [
                  AppSegmentedItem(
                    value: NaiSeedTiming.before,
                    label: l10n.paramsSeedTimingBefore,
                  ),
                  AppSegmentedItem(
                    value: NaiSeedTiming.after,
                    label: l10n.paramsSeedTimingAfter,
                  ),
                ],
                selectedValue: params.seedTiming,
                expand: true,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xsSm,
                ),
                onValueChanged: viewModel.setSeedTiming,
              ),
              _overlayDivider(context),
              _buildActionRow(
                context: context,
                icon: Icons.casino_outlined,
                title: l10n.paramsSeedRandomizeNow,
                onTap: () {
                  viewModel.workbench.setSeed(generateRandomSeed());
                },
              ),
              AppPanelReveal(
                visible: params.seed >= 0,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.micro,
                enableBlur: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.xxs),
                    _buildActionRow(
                      context: context,
                      icon: Icons.restart_alt_rounded,
                      title: l10n.paramsSeedResetRandom,
                      onTap: () {
                        viewModel.workbench.setSeed(-1);
                      },
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _overlayGroupLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xsSm,
        AppSpacing.xs,
        AppSpacing.xsSm,
        AppSpacing.xsSm,
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: context.colors.textMuted,
        ),
      ),
    );
  }

  Widget _overlayDivider(BuildContext context) {
    return Container(
      height: 1,
      color: context.colors.borderSubtle,
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.xsSm),
    );
  }

  Widget _buildActionRow({
    required BuildContext context,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xsSm,
      ),
      semanticButton: true,
      child: Row(
        children: [
          Icon(icon, size: 15, color: colors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
