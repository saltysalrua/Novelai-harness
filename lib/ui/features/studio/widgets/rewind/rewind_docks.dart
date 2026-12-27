import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat_checkpoints.dart';

/// 移动端底部毛玻璃回溯确认坞。
class RewindCompactFloatingDock extends StatelessWidget {
  final List<ChatCheckpoint> checkpoints;
  final int? selectedIndex;
  final bool confirming;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const RewindCompactFloatingDock({
    super.key,
    required this.checkpoints,
    required this.selectedIndex,
    required this.confirming,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasSelection = selectedIndex != null;
    final discardedAfter = hasSelection
        ? (checkpoints.length - 1 - selectedIndex!)
        : 0;

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      radius: AppRadius.xl,
      padding: const EdgeInsets.fromLTRB(14, AppSpacing.md, 14, AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextSwap(
            text: hasSelection
                ? l10n.rewindSelectedTurn(checkpoints[selectedIndex!].index)
                : l10n.rewindSelectPrompt,
            enableBlur: false,
            duration: AppMotionDurations.quick,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: hasSelection ? FontWeight.w700 : FontWeight.w500,
              color: hasSelection ? colors.primary : colors.textMuted,
            ),
          ),
          AppPanelReveal(
            visible: hasSelection,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                discardedAfter > 0
                    ? l10n.rewindDiscardSummary(discardedAfter)
                    : l10n.rewindRestoreOnlySummary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              AppActionButton(
                label: l10n.cancel,
                variant: AppActionButtonVariant.outlined,
                height: 38,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onPressed: confirming ? null : onCancel,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppActionButton(
                  icon: Icons.history_rounded,
                  label: l10n.rewindConfirmButton,
                  variant: AppActionButtonVariant.primary,
                  height: 38,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  isLoading: confirming,
                  onPressed: hasSelection && !confirming ? onConfirm : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
