import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat_checkpoints.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_branch_widgets.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_rail_painter.dart';

/// 单条时间线轮次行：左侧自绘连续轨道与分叉支轨 + 右侧柔底卡片，
/// 直观区分「保留 / 回溯目标 / 将保留为分支」三态，并支持就地切换该轮的兄弟分支。
class RewindTimelineRow extends StatelessWidget {
  final ChatCheckpoint checkpoint;
  final bool compact;
  final bool isFirst;
  final bool isLast;
  final RewindCheckpointStage stage;
  final bool nextIsTarget;
  final bool hasContinuationBelow;
  final SessionBranchInfo? userBranch;
  final SessionBranchInfo? assistantBranch;
  final ValueChanged<String>? onSwitchBranch;
  final bool branchSwitchDisabled;
  final String formattedTime;
  final String assistantText;
  final VoidCallback onTap;

  const RewindTimelineRow({
    super.key,
    required this.checkpoint,
    required this.compact,
    required this.isFirst,
    required this.isLast,
    required this.stage,
    required this.nextIsTarget,
    this.hasContinuationBelow = false,
    this.userBranch,
    this.assistantBranch,
    this.onSwitchBranch,
    this.branchSwitchDisabled = false,
    required this.formattedTime,
    required this.assistantText,
    required this.onTap,
  });

  String _toolSummary(AppLocalizations l10n) {
    final tools = checkpoint.toolMessages;
    final uniqueNames = <String>[];
    for (final msg in tools) {
      final name = (msg.toolName ?? '').trim();
      final label = name.isEmpty ? l10n.toolFallbackName : name;
      if (!uniqueNames.contains(label)) {
        uniqueNames.add(label);
      }
    }
    if (uniqueNames.isEmpty) return l10n.rewindToolCallsCount(tools.length);
    final preview = uniqueNames.take(2).join(' · ');
    final overflow = uniqueNames.length > 2
        ? ' +${uniqueNames.length - 2}'
        : '';
    return '${l10n.rewindToolCallsCount(tools.length)} · $preview$overflow';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final isSelected = stage == RewindCheckpointStage.target;
    final isDiscarded = stage == RewindCheckpointStage.discarded;
    final hasBranches =
        (userBranch?.hasSiblings ?? false) ||
        (assistantBranch?.hasSiblings ?? false);
    final userText = checkpoint.userMessage.content.trim();
    final imageCount = checkpoint.userMessage.images.length;
    final radius = BorderRadius.circular(compact ? AppRadius.lg : AppRadius.md);

    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 22,
          child: CustomPaint(
            painter: RewindTimelineRailPainter(
              isFirst: isFirst,
              isLast: isLast,
              stage: stage,
              nextIsTarget: nextIsTarget,
              hasBranches: hasBranches,
              hasContinuationBelow: hasContinuationBelow,
              primaryColor: colors.primary,
              borderColor: colors.borderHover.withValues(alpha: 0.55),
              mutedNodeColor: colors.textMuted.withValues(alpha: 0.55),
              discardColor: colors.error.withValues(alpha: 0.50),
              branchColor: colors.primary.withValues(alpha: 0.72),
              nodeCenterY: compact ? 21.0 : 19.0,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.xxl,
            bottom: isLast ? 0 : 8,
          ),
          child: AnimatedOpacity(
            duration: duration,
            curve: AppMotionCurves.smoothOut,
            opacity: isDiscarded ? 0.54 : 1.0,
            child: AppTactileSurface(
              tier: AppTactileTier.card,
              onTap: onTap,
              borderRadius: radius,
              focusBorderRadius: radius,
              padding: EdgeInsets.all(compact ? 12 : AppSpacing.smMd),
              backgroundColor: isSelected
                  ? colors.primaryTint.withValues(alpha: 0.45)
                  : colors.elevatedBackground,
              hoverColor: isSelected
                  ? colors.primaryTint.withValues(alpha: 0.45)
                  : colors.mutedBackground.withValues(alpha: 0.72),
              borderColor: isSelected
                  ? colors.primary.withValues(alpha: 0.65)
                  : (hasBranches
                        ? colors.primary.withValues(alpha: 0.28)
                        : colors.borderSubtle),
              hoverBorderColor: isSelected
                  ? colors.primary.withValues(alpha: 0.65)
                  : colors.borderDefault,
              borderWidth: isSelected ? 1.2 : 1.0,
              semanticButton: true,
              semanticSelected: isSelected,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _RewindRowHeader(
                    turnIndex: checkpoint.index,
                    isSelected: isSelected,
                    isLast: isLast && !hasContinuationBelow,
                    formattedTime: formattedTime,
                    userBranch: userBranch,
                    onSwitchBranch: onSwitchBranch,
                    branchSwitchDisabled: branchSwitchDisabled,
                  ),
                  if (userText.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Text(
                      userText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 13 : 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                        height: 1.38,
                      ),
                    ),
                  ],
                  if (imageCount > 0) ...[
                    const SizedBox(height: AppSpacing.xsSm),
                    _RewindImageAttachmentBadge(imageCount: imageCount),
                  ],
                  if (assistantText.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    _RewindAssistantQuote(
                      text: assistantText,
                      compact: compact,
                      isSelected: isSelected,
                    ),
                  ],
                  if (assistantBranch != null &&
                      assistantBranch!.hasSiblings &&
                      onSwitchBranch != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    RewindInlineBranchSwitcher(
                      branch: assistantBranch!,
                      prefixLabel: l10n.rewindAssistantBranchTag,
                      disabled: branchSwitchDisabled,
                      onSwitchTo: onSwitchBranch!,
                    ),
                  ],
                  if (checkpoint.toolMessages.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    AppIconLabel(
                      leading: Icon(
                        Icons.build_outlined,
                        size: 11.5,
                        color: colors.textMuted,
                      ),
                      label: _toolSummary(l10n),
                      gap: 4,
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RewindRowHeader extends StatelessWidget {
  final int turnIndex;
  final bool isSelected;
  final bool isLast;
  final String formattedTime;
  final SessionBranchInfo? userBranch;
  final ValueChanged<String>? onSwitchBranch;
  final bool branchSwitchDisabled;

  const _RewindRowHeader({
    required this.turnIndex,
    required this.isSelected,
    required this.isLast,
    required this.formattedTime,
    this.userBranch,
    this.onSwitchBranch,
    this.branchSwitchDisabled = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge.pill(
                label: '#$turnIndex',
                variant: isSelected
                    ? AppBadgeVariant.primary
                    : AppBadgeVariant.neutral,
                customBackgroundColor: isSelected
                    ? colors.primary
                    : colors.cardBackground,
                customForegroundColor: isSelected ? colors.onPrimary : null,
                fontSize: 10.5,
              ),
              if (isLast)
                Text(
                  l10n.rewindLatestBadge,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.success,
                  ),
                ),
              if (userBranch != null &&
                  userBranch!.hasSiblings &&
                  onSwitchBranch != null)
                RewindInlineBranchSwitcher(
                  branch: userBranch!,
                  disabled: branchSwitchDisabled,
                  onSwitchTo: onSwitchBranch!,
                ),
            ],
          ),
        ),
        if (formattedTime.isNotEmpty) ...[
          const SizedBox(width: AppSpacing.xs),
          Text(
            formattedTime,
            style: TextStyle(
              fontSize: 11,
              fontFamily: AppTheme.monoFontFamily,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: colors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

class _RewindImageAttachmentBadge extends StatelessWidget {
  final int imageCount;

  const _RewindImageAttachmentBadge({required this.imageCount});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: AppIconLabel(
        leading: Icon(Icons.image_outlined, size: 12, color: colors.primary),
        label: context.l10n.rewindImageAttachments(imageCount),
        gap: 4,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

class _RewindAssistantQuote extends StatelessWidget {
  final String text;
  final bool compact;
  final bool isSelected;

  const _RewindAssistantQuote({
    required this.text,
    required this.compact,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: isSelected
                ? colors.primary.withValues(alpha: 0.45)
                : colors.borderHover,
            width: 2,
          ),
        ),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 12 : 11.5,
          color: colors.textSecondary,
          height: 1.38,
        ),
      ),
    );
  }
}
