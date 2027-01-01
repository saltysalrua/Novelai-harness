import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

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

@immutable
class _ResolvedRewindDockActions {
  final String? hintText;
  final String primaryLabel;
  final VoidCallback? primaryAction;
  final bool showSecondaryEdit;

  const _ResolvedRewindDockActions({
    required this.hintText,
    required this.primaryLabel,
    required this.primaryAction,
    required this.showSecondaryEdit,
  });

  factory _ResolvedRewindDockActions.resolve({
    required AppLocalizations l10n,
    required RewindNodeActionPlan? plan,
    required bool busy,
    required VoidCallback onCheckoutHere,
    required VoidCallback onEditPrompt,
  }) {
    final String? hintText;
    if (plan == null) {
      hintText = l10n.rewindSelectNodeHint;
    } else if (plan.paramsSnapshotTimeLabel != null) {
      hintText = l10n.rewindRestoreParamsHint(plan.paramsSnapshotTimeLabel!);
    } else {
      hintText = null;
    }

    final primaryLabel = plan == null
        ? l10n.rewindContinueHereAction
        : plan.editPromptIsPrimary
        ? l10n.rewindEditPromptAction
        : (plan.node.isOnActivePath
              ? l10n.rewindContinueHereAction
              : l10n.rewindSwitchHereAction);

    final VoidCallback? primaryAction = plan == null || busy
        ? null
        : (plan.editPromptIsPrimary ? onEditPrompt : onCheckoutHere);

    final showSecondaryEdit =
        plan != null && plan.canCheckoutHere && plan.canEditPrompt;

    return _ResolvedRewindDockActions(
      hintText: hintText,
      primaryLabel: primaryLabel,
      primaryAction: primaryAction,
      showSecondaryEdit: showSecondaryEdit,
    );
  }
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
    final l10n = context.l10n;
    final actions = _ResolvedRewindDockActions.resolve(
      l10n: l10n,
      plan: plan,
      busy: busy,
      onCheckoutHere: onCheckoutHere,
      onEditPrompt: onEditPrompt,
    );

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RewindHintBanner(hintText: actions.hintText, fontSize: 11.5),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: AppSpacing.xsSm,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: AppActionButton(
                  label: l10n.cancel,
                  variant: AppActionButtonVariant.ghost,
                  height: 32,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  onPressed: busy ? null : onCancel,
                ),
              ),
              AppMorphVisibility(
                visible: actions.showSecondaryEdit,
                axis: Axis.horizontal,
                duration: AppMotionDurations.quick,
                trailingGap: AppSpacing.sm,
                child: AppActionButton(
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
              ),
              AppActionButton(
                key: const ValueKey('rewind_confirm_button'),
                label: actions.primaryLabel,
                stableLabels: <String>[
                  l10n.rewindContinueHereAction,
                  l10n.rewindSwitchHereAction,
                  l10n.rewindEditPromptAction,
                ],
                variant: AppActionButtonVariant.primary,
                height: 32,
                radius: AppRadius.pill,
                isLoading: busy,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: actions.primaryAction,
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
    final l10n = context.l10n;
    final actions = _ResolvedRewindDockActions.resolve(
      l10n: l10n,
      plan: plan,
      busy: busy,
      onCheckoutHere: onCheckoutHere,
      onEditPrompt: onEditPrompt,
    );

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      radius: AppRadius.xl,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RewindHintBanner(hintText: actions.hintText, fontSize: 12),
          Row(
            children: [
              AppActionButton(
                label: actions.showSecondaryEdit
                    ? l10n.rewindEditPromptAction
                    : l10n.cancel,
                stableLabels: <String>[
                  l10n.rewindEditPromptAction,
                  l10n.cancel,
                ],
                variant: AppActionButtonVariant.outlined,
                height: 38,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: busy
                    ? null
                    : (actions.showSecondaryEdit ? onEditPrompt : onCancel),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppActionButton(
                  key: const ValueKey('rewind_confirm_button'),
                  label: actions.primaryLabel,
                  variant: AppActionButtonVariant.primary,
                  height: 38,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  isLoading: busy,
                  onPressed: actions.primaryAction,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RewindHintBanner extends StatefulWidget {
  final String? hintText;
  final double fontSize;

  const _RewindHintBanner({required this.hintText, required this.fontSize});

  @override
  State<_RewindHintBanner> createState() => _RewindHintBannerState();
}

class _RewindHintBannerState extends State<_RewindHintBanner> {
  String? _lastHintText;

  @override
  void initState() {
    super.initState();
    _lastHintText = widget.hintText;
  }

  @override
  void didUpdateWidget(covariant _RewindHintBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hintText != null) {
      _lastHintText = widget.hintText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final displayText = widget.hintText ?? _lastHintText ?? '';
    return AppPanelReveal(
      visible: widget.hintText != null,
      enableBlur: false,
      openDuration: AppMotionDurations.quick,
      closeDuration: AppMotionDurations.quick,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(
          displayText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: widget.fontSize, color: colors.textMuted),
        ),
      ),
    );
  }
}
