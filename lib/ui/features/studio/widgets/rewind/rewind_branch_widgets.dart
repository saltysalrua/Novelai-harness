import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_rail_painter.dart';

/// 回溯管理页顶部的分支路径快切条：
/// 当会话存在多条独立分支路径时，以胶囊形式列出全部分支及轮次数，支持一键切换对比。
class RewindBranchSelectorStrip extends StatelessWidget {
  final List<SessionBranchOption> branches;
  final bool busy;
  final ValueChanged<String> onSelectBranch;

  const RewindBranchSelectorStrip({
    super.key,
    required this.branches,
    required this.busy,
    required this.onSelectBranch,
  });

  @override
  Widget build(BuildContext context) {
    if (branches.length <= 1) return const SizedBox.shrink();
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: SizedBox(
        height: 34,
        child: ListView.separated(
          key: const ValueKey('rewind_branch_selector_strip'),
          scrollDirection: Axis.horizontal,
          itemCount: branches.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
          itemBuilder: (context, index) {
            final branch = branches[index];
            final isActive = branch.isActive;
            final label = l10n.rewindBranchLabel(index + 1);
            final countLabel = branch.turnCount > 0
                ? l10n.chatContinuationTurnsCount(branch.turnCount)
                : l10n.chatContinuationMessagesCount(branch.messageCount);
            final preview = branch.preview.isNotEmpty
                ? branch.preview
                : branch.latestPreview;
            final tooltip = preview.isNotEmpty ? '$label · $preview' : label;
            final radius = BorderRadius.circular(AppRadius.pill);

            return AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
              message: tooltip,
              waitDuration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.fast,
              ),
              child: AppTactileSurface(
                key: ValueKey('rewind_branch_chip_${branch.leafEntryId}'),
                tier: AppTactileTier.button,
                onTap: busy || isActive
                    ? null
                    : () => onSelectBranch(branch.leafEntryId),
                borderRadius: radius,
                focusBorderRadius: radius,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                backgroundColor: isActive
                    ? colors.primaryTint.withValues(alpha: 0.65)
                    : colors.elevatedBackground,
                hoverColor: isActive
                    ? colors.primaryTint.withValues(alpha: 0.65)
                    : colors.mutedBackground,
                borderColor: isActive
                    ? colors.primary.withValues(alpha: 0.65)
                    : colors.borderSubtle,
                hoverBorderColor: isActive
                    ? colors.primary.withValues(alpha: 0.65)
                    : colors.borderDefault,
                borderWidth: isActive ? 1.2 : 1.0,
                semanticButton: true,
                semanticSelected: isActive,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.alt_route_rounded,
                      size: 13,
                      color: isActive ? colors.primary : colors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: isActive
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isActive ? colors.primary : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      countLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isActive
                            ? colors.primary.withValues(alpha: 0.85)
                            : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 轮次卡片内嵌的紧凑分支切换器（`‹ 2/3 ›`）：
/// 在回溯管理页中直接切换同一轮次下的兄弟分支，悬停可预览其他版本内容。
class RewindInlineBranchSwitcher extends StatelessWidget {
  final SessionBranchInfo branch;
  final String? prefixLabel;
  final bool disabled;
  final ValueChanged<String> onSwitchTo;

  const RewindInlineBranchSwitcher({
    super.key,
    required this.branch,
    required this.onSwitchTo,
    this.prefixLabel,
    this.disabled = false,
  });

  void _step(int delta) {
    if (disabled) return;
    final count = branch.count;
    if (count <= 1) return;
    final wrapped = ((branch.index + delta) % count + count) % count;
    if (wrapped == branch.index) return;
    onSwitchTo(branch.siblingEntryIds[wrapped]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final count = branch.count;
    final index = branch.index;
    final versionLabel = l10n.chatBranchVersionLabel(index + 1, count);
    final previews = <String>[
      for (var i = 0; i < count; i++)
        if (i != index)
          '${i + 1}. ${branch.siblingPreviews[i].isEmpty ? '…' : branch.siblingPreviews[i]}',
    ];
    final tooltip = previews.isEmpty
        ? versionLabel
        : '${l10n.chatBranchVersionsTooltip}\n${previews.join('\n')}';

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: tooltip,
      waitDuration: AppMotion.resolveDuration(context, AppMotionDurations.fast),
      child: Container(
        key: ValueKey('rewind_inline_branch_${branch.entryId}'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        decoration: BoxDecoration(
          color: colors.primaryTint.withValues(alpha: 0.48),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.alt_route_rounded, size: 11.5, color: colors.primary),
            if (prefixLabel != null && prefixLabel!.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.xs),
              Text(
                prefixLabel!,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ],
            AppIconButton(
              key: ValueKey('rewind_branch_prev_${branch.entryId}'),
              icon: Icons.chevron_left_rounded,
              size: 18,
              iconSize: 13.5,
              radius: AppRadius.pill,
              iconColor: colors.primary,
              tooltip: l10n.chatBranchPrevTooltip,
              variant: AppIconButtonVariant.ghost,
              onPressed: disabled ? null : () => _step(-1),
            ),
            Text(
              versionLabel,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: colors.primary,
              ),
            ),
            AppIconButton(
              key: ValueKey('rewind_branch_next_${branch.entryId}'),
              icon: Icons.chevron_right_rounded,
              size: 18,
              iconSize: 13.5,
              radius: AppRadius.pill,
              iconColor: colors.primary,
              tooltip: l10n.chatBranchNextTooltip,
              variant: AppIconButtonVariant.ghost,
              onPressed: disabled ? null : () => _step(1),
            ),
          ],
        ),
      ),
    );
  }
}

/// 回溯时间线末端的「后续保留分支」区块：
/// 当当前活跃路径停留在某个中间节点（或已回溯至根之前）时，展示下方仍保存的历史分支，
/// 点击任意项可直接恢复并浏览该分支。
class RewindContinuationBranchRow extends StatelessWidget {
  final List<SessionBranchOption> branches;
  final bool compact;
  final bool connectTop;
  final bool busy;
  final String Function(DateTime? dt) formatTime;
  final ValueChanged<String> onSwitchBranch;

  const RewindContinuationBranchRow({
    super.key,
    required this.branches,
    required this.compact,
    required this.connectTop,
    required this.busy,
    required this.formatTime,
    required this.onSwitchBranch,
  });

  @override
  Widget build(BuildContext context) {
    if (branches.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final l10n = context.l10n;
    final radius = BorderRadius.circular(compact ? AppRadius.lg : AppRadius.md);

    return Padding(
      padding: EdgeInsets.only(top: connectTop ? AppSpacing.sm : 0),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 22,
            child: CustomPaint(
              painter: RewindContinuationRailPainter(
                connectTop: connectTop,
                branchColor: colors.primary,
                nodeCenterY: compact ? 20.0 : 18.0,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xxl),
            child: Container(
              key: const ValueKey('rewind_continuation_section'),
              padding: EdgeInsets.all(compact ? AppSpacing.md : AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: radius,
                border: Border.all(
                  color: colors.primary.withValues(alpha: 0.32),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconLabel(
                    leading: Icon(
                      Icons.alt_route_rounded,
                      size: 13.5,
                      color: colors.primary,
                    ),
                    label: l10n.rewindContinuationSectionTitle(branches.length),
                    gap: 5,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  for (var i = 0; i < branches.length; i++) ...[
                    if (i > 0) const SizedBox(height: AppSpacing.xs),
                    _RewindContinuationBranchCard(
                      branch: branches[i],
                      index: i,
                      showIndex: branches.length > 1,
                      compact: compact,
                      busy: busy,
                      formattedTime: formatTime(branches[i].timestamp),
                      onTap: () => onSwitchBranch(branches[i].entryId),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RewindContinuationBranchCard extends StatelessWidget {
  final SessionBranchOption branch;
  final int index;
  final bool showIndex;
  final bool compact;
  final bool busy;
  final String formattedTime;
  final VoidCallback onTap;

  const _RewindContinuationBranchCard({
    required this.branch,
    required this.index,
    required this.showIndex,
    required this.compact,
    required this.busy,
    required this.formattedTime,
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
      key: ValueKey('rewind_continuation_item_${branch.entryId}'),
      tier: AppTactileTier.card,
      onTap: busy ? null : onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: EdgeInsets.all(compact ? AppSpacing.md : AppSpacing.sm),
      backgroundColor: colors.cardBackground,
      hoverColor: colors.primaryTint.withValues(alpha: 0.35),
      borderColor: colors.borderSubtle,
      hoverBorderColor: colors.primary.withValues(alpha: 0.50),
      semanticButton: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (showIndex) ...[
                AppBadge.pill(
                  label: l10n.rewindBranchLabel(index + 1),
                  variant: AppBadgeVariant.neutral,
                  fontSize: 10,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              AppBadge.pill(
                label: countLabel,
                variant: AppBadgeVariant.neutral,
                fontSize: 10,
              ),
              const Spacer(),
              if (formattedTime.isNotEmpty)
                Text(
                  formattedTime,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.textMuted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 12.5 : 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppIconLabel(
                leading: Icon(
                  Icons.subdirectory_arrow_right_rounded,
                  size: 13,
                  color: colors.primary,
                ),
                label: l10n.rewindSwitchToBranch,
                gap: 3,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
