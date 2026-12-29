import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';

/// 对话流尾部的极简后续分支延续条（与 Git Graph 视觉呼应）：
/// - 单条后续分支直接压缩为一行（分叉图标 · 预览 · 轮数 · 恢复 · 打开回溯图谱图标）；
/// - 多条分支时单层列表排开，无嵌套子卡片、无多余编号胶囊与装饰堆叠尾巴。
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

    if (branches.length == 1) {
      return Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.xs,
          bottom: AppSpacing.md,
        ),
        child: DecoratedBox(
          key: const ValueKey('chat_continuation_branch_banner'),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Row(
            children: [
              Expanded(
                child: _ContinuationBranchRow(
                  branch: branches.first,
                  showLeadingIcon: true,
                  onTap: () => onSwitchBranch(branches.first.entryId),
                ),
              ),
              if (onOpenRewind != null) ...[
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: AppIconButton(
                    icon: Icons.history_rounded,
                    tooltip: l10n.rewindTitle,
                    size: 26,
                    iconSize: 15,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: onOpenRewind,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.md),
      child: Container(
        key: const ValueKey('chat_continuation_branch_banner'),
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.alt_route_rounded,
                    size: 13.5,
                    color: colors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      l10n.chatContinuationBranchTitle(branches.length),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  if (onOpenRewind != null)
                    AppIconButton(
                      icon: Icons.history_rounded,
                      tooltip: l10n.rewindTitle,
                      size: 24,
                      iconSize: 14.5,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onOpenRewind,
                    ),
                ],
              ),
            ),
            for (var i = 0; i < branches.length; i++) ...[
              Divider(
                height: 1,
                indent: AppSpacing.md,
                endIndent: AppSpacing.md,
                color: colors.borderSubtle,
              ),
              _ContinuationBranchRow(
                branch: branches[i],
                showLeadingIcon: false,
                onTap: () => onSwitchBranch(branches[i].entryId),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContinuationBranchRow extends StatelessWidget {
  final SessionBranchOption branch;
  final bool showLeadingIcon;
  final VoidCallback onTap;

  const _ContinuationBranchRow({
    required this.branch,
    required this.showLeadingIcon,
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
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      hoverColor: colors.mutedBackground.withValues(
        alpha: AppOpacity.mutedFill,
      ),
      semanticButton: true,
      child: Row(
        children: [
          if (showLeadingIcon) ...[
            Icon(Icons.alt_route_rounded, size: 14, color: colors.textMuted),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: colors.textPrimary,
                height: 1.3,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            countLabel,
            style: TextStyle(
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: colors.textMuted,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            l10n.chatContinuationBranchRestore,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}
