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
          if (hasSelection) ...[
            const SizedBox(height: 2),
            Text(
              discardedAfter > 0
                  ? l10n.rewindDiscardSummary(discardedAfter)
                  : l10n.rewindRestoreOnlySummary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              AppActionButton(
                label: l10n.rewindCancelButton,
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

/// 桌面端回溯视图底部操作栏。
class RewindDesktopFooter extends StatelessWidget {
  final List<ChatCheckpoint> checkpoints;
  final int? selectedIndex;
  final bool confirming;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const RewindDesktopFooter({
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

    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 10, AppSpacing.md, 10),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        border: Border(top: BorderSide(color: colors.borderSubtle)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasSelection || checkpoints.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppTextSwap(
                    text: hasSelection
                        ? l10n.rewindSelectedTurn(
                            checkpoints[selectedIndex!].index,
                          )
                        : l10n.rewindSelectPrompt,
                    enableBlur: false,
                    duration: AppMotionDurations.quick,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: hasSelection
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: hasSelection ? colors.primary : colors.textMuted,
                    ),
                  ),
                  if (hasSelection) ...[
                    const SizedBox(height: 2),
                    Text(
                      discardedAfter > 0
                          ? l10n.rewindDiscardSummary(discardedAfter)
                          : l10n.rewindRestoreOnlySummary,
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
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              AppActionButton(
                label: l10n.rewindCancelButton,
                variant: AppActionButtonVariant.ghost,
                height: 32,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: confirming ? null : onCancel,
              ),
              AppActionButton(
                label: l10n.rewindConfirmButton,
                variant: AppActionButtonVariant.primary,
                height: 32,
                radius: AppRadius.pill,
                isLoading: confirming,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onPressed: hasSelection && !confirming ? onConfirm : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
