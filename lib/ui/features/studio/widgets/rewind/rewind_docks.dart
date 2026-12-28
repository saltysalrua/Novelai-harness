import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';

/// 选中节点的操作方案（决定底部操作栏展示的主次动作与可选参数恢复提示）。
class RewindNodeActionPlan {
  final SessionTurnNode node;

  /// 若回溯会同时恢复工作台参数，展示快照时间（`HH:mm`）
  final String? paramsSnapshotTimeLabel;

  const RewindNodeActionPlan({
    required this.node,
    this.paramsSnapshotTimeLabel,
  });

  /// 是否可执行「从此继续 / 切到此处」（非 HEAD 且已有回复或处于其他分支）
  bool get canCheckoutHere =>
      !node.isHead && (node.hasResponse || !node.isOnActivePath);

  bool get canEditPrompt => node.canEditPrompt;

  /// 当「切到此处」不可用（例如选中当前 HEAD）时，主按钮直接承载「改写提问」
  bool get editPromptIsPrimary => !canCheckoutHere && canEditPrompt;
}

/// 桌面端极简底部操作栏：零多余解释芯片，仅保留必要动态提示与 1~2 颗清晰动作按钮。
class RewindDesktopActionBar extends StatelessWidget {
  final RewindNodeActionPlan? plan;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onCheckoutHere;
  final VoidCallback onEditPrompt;

  const RewindDesktopActionBar({
    super.key,
    required this.plan,
    required this.busy,
    required this.onCancel,
    required this.onCheckoutHere,
    required this.onEditPrompt,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final activePlan = plan;

    final String? hintText;
    if (activePlan == null) {
      hintText = l10n.rewindSelectNodeHint;
    } else if (activePlan.paramsSnapshotTimeLabel != null) {
      hintText = l10n.rewindRestoreParamsHint(
        activePlan.paramsSnapshotTimeLabel!,
      );
    } else {
      hintText = null;
    }

    final primaryLabel = activePlan == null
        ? l10n.rewindContinueHereAction
        : activePlan.editPromptIsPrimary
        ? l10n.rewindEditPromptAction
        : (activePlan.node.isOnActivePath
              ? l10n.rewindContinueHereAction
              : l10n.rewindSwitchHereAction);

    final VoidCallback? primaryAction = activePlan == null || busy
        ? null
        : (activePlan.editPromptIsPrimary ? onEditPrompt : onCheckoutHere);

    final showSecondaryEdit =
        activePlan != null &&
        activePlan.canCheckoutHere &&
        activePlan.canEditPrompt;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hintText != null) ...[
            Text(
              hintText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AppActionButton(
                label: l10n.cancel,
                variant: AppActionButtonVariant.ghost,
                height: 32,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: busy ? null : onCancel,
              ),
              if (showSecondaryEdit) ...[
                const SizedBox(width: AppSpacing.sm),
                AppActionButton(
                  key: const ValueKey('rewind_edit_prompt_button'),
                  label: l10n.rewindEditPromptAction,
                  variant: AppActionButtonVariant.outlined,
                  height: 32,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  onPressed: busy ? null : onEditPrompt,
                ),
              ],
              const SizedBox(width: AppSpacing.sm),
              AppActionButton(
                key: const ValueKey('rewind_confirm_button'),
                label: primaryLabel,
                variant: AppActionButtonVariant.primary,
                height: 32,
                radius: AppRadius.pill,
                isLoading: busy,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: primaryAction,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 移动端底部毛玻璃回溯操作坞。
class RewindCompactFloatingDock extends StatelessWidget {
  final RewindNodeActionPlan? plan;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onCheckoutHere;
  final VoidCallback onEditPrompt;

  const RewindCompactFloatingDock({
    super.key,
    required this.plan,
    required this.busy,
    required this.onCancel,
    required this.onCheckoutHere,
    required this.onEditPrompt,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final activePlan = plan;

    final String? hintText;
    if (activePlan == null) {
      hintText = l10n.rewindSelectNodeHint;
    } else if (activePlan.paramsSnapshotTimeLabel != null) {
      hintText = l10n.rewindRestoreParamsHint(
        activePlan.paramsSnapshotTimeLabel!,
      );
    } else {
      hintText = null;
    }

    final primaryLabel = activePlan == null
        ? l10n.rewindContinueHereAction
        : activePlan.editPromptIsPrimary
        ? l10n.rewindEditPromptAction
        : (activePlan.node.isOnActivePath
              ? l10n.rewindContinueHereAction
              : l10n.rewindSwitchHereAction);

    final VoidCallback? primaryAction = activePlan == null || busy
        ? null
        : (activePlan.editPromptIsPrimary ? onEditPrompt : onCheckoutHere);

    final showSecondaryEdit =
        activePlan != null &&
        activePlan.canCheckoutHere &&
        activePlan.canEditPrompt;

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      radius: AppRadius.xl,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hintText != null) ...[
            Text(
              hintText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Row(
            children: [
              AppActionButton(
                label: showSecondaryEdit
                    ? l10n.rewindEditPromptAction
                    : l10n.cancel,
                variant: AppActionButtonVariant.outlined,
                height: 38,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: busy
                    ? null
                    : (showSecondaryEdit ? onEditPrompt : onCancel),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppActionButton(
                  key: const ValueKey('rewind_confirm_button'),
                  label: primaryLabel,
                  variant: AppActionButtonVariant.primary,
                  height: 38,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  isLoading: busy,
                  onPressed: primaryAction,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
