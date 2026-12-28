import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

/// 对话流尾部的后续历史分支条：
/// 当用户回溯到某轮后尚未发出新消息时，展示当前节点下方仍保留的原后续分支，
/// 支持一键切回对应分支或进入回溯管理视图浏览完整分支树。
class ChatContinuationBranchBanner extends StatelessWidget {
  final List<SessionBranchOption> branches;
  final ValueChanged<String> onSwitchBranch;
  final VoidCallback? onOpenRewind;

  const ChatContinuationBranchBanner({
    super.key,
    required this.branches,
    required this.onSwitchBranch,
    this.onOpenRewind,
  });

  @override
  Widget build(BuildContext context) {
    if (branches.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.md),
      child: Container(
        key: const ValueKey('chat_continuation_branch_banner'),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: AppIconLabel(
                    leading: Icon(
                      Icons.alt_route_rounded,
                      size: 14,
                      color: colors.primary,
                    ),
                    label: l10n.chatContinuationBranchTitle(branches.length),
                    gap: 6,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                if (onOpenRewind != null)
                  AppIconButton(
                    icon: Icons.history_rounded,
                    tooltip: l10n.rewindTitle,
                    size: 26,
                    iconSize: 15,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: onOpenRewind,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            for (var i = 0; i < branches.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.xs),
              _ContinuationBranchItem(
                branch: branches[i],
                index: i,
                showIndexBadge: branches.length > 1,
                onTap: () => onSwitchBranch(branches[i].entryId),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContinuationBranchItem extends StatelessWidget {
  final SessionBranchOption branch;
  final int index;
  final bool showIndexBadge;
  final VoidCallback onTap;

  const _ContinuationBranchItem({
    required this.branch,
    required this.index,
    required this.showIndexBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final preview = branch.preview.isNotEmpty
        ? branch.preview
        : (branch.latestPreview.isNotEmpty ? branch.latestPreview : '…');
    final countLabel = branch.turnCount > 0
        ? l10n.chatContinuationTurnsCount(branch.turnCount)
        : l10n.chatContinuationMessagesCount(branch.messageCount);
    final radius = BorderRadius.circular(AppRadius.md);

    return AppTactileSurface(
      key: ValueKey('chat_continuation_branch_${branch.entryId}'),
      tier: AppTactileTier.card,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      backgroundColor: colors.cardBackground,
      hoverColor: colors.primaryTint.withValues(alpha: 0.35),
      borderColor: colors.borderSubtle,
      hoverBorderColor: colors.primary.withValues(alpha: 0.45),
      semanticButton: true,
      child: Row(
        children: [
          if (showIndexBadge) ...[
            AppBadge.pill(
              label: '#${index + 1}',
              variant: AppBadgeVariant.neutral,
              fontSize: 10,
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
          Expanded(
            child: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colors.textSecondary,
                height: 1.3,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppBadge.pill(
            label: countLabel,
            variant: AppBadgeVariant.neutral,
            fontSize: 10,
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            l10n.chatContinuationBranchRestore,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.primary,
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 14, color: colors.primary),
        ],
      ),
    );
  }
}
