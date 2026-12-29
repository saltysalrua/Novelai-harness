import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_rail_painter.dart';

/// Git Graph 单行节点：左侧连续多轨分支图 + 右侧无冗余边框的极简提交行。
class RewindGraphRowTile extends StatelessWidget {
  final SessionGraphRow row;
  final int laneCount;
  final bool isSelected;
  final bool compact;
  final String formattedTime;
  final VoidCallback onTap;

  const RewindGraphRowTile({
    super.key,
    required this.row,
    required this.laneCount,
    required this.isSelected,
    required this.compact,
    required this.formattedTime,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final node = row.node;
    final graphWidth = RewindGitGraphPainter.graphWidthFor(laneCount);
    final verticalPad = compact ? AppSpacing.sm : AppSpacing.sm;
    final nodeCenterY = verticalPad + (compact ? 10.0 : 9.0);
    final radius = BorderRadius.circular(AppRadius.md);

    final primaryText = node.isReplyBranch
        ? (node.assistantPreview.isNotEmpty
              ? node.assistantPreview
              : l10n.rewindReplyBranchLabel)
        : (node.userPreview.isNotEmpty
              ? node.userPreview
              : (node.imageCount > 0
                    ? l10n.rewindImageAttachments(node.imageCount)
                    : '…'));

    final secondaryText =
        !node.isReplyBranch && node.assistantPreview.isNotEmpty
        ? node.assistantPreview
        : '';

    final branchColors = <Color>[
      colors.tagArtist.withValues(alpha: 0.62),
      colors.success.withValues(alpha: 0.62),
      colors.warning.withValues(alpha: 0.68),
      colors.info.withValues(alpha: 0.62),
    ];

    final titleColor = node.isOnActivePath || isSelected
        ? colors.textPrimary
        : colors.textSecondary;

    return AppTactileSurface(
      key: ValueKey('rewind_graph_node_${node.id}'),
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: EdgeInsets.zero,
      backgroundColor: isSelected
          ? colors.primaryTint.withValues(alpha: AppOpacity.half)
          : null,
      hoverColor: isSelected
          ? colors.primaryTint.withValues(alpha: 0.56)
          : colors.mutedBackground.withValues(alpha: AppOpacity.mutedFill),
      borderColor: isSelected
          ? colors.primary.withValues(alpha: AppOpacity.borderActive)
          : null,
      semanticButton: true,
      semanticSelected: isSelected,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: graphWidth,
            child: CustomPaint(
              painter: RewindGitGraphPainter(
                row: row,
                isSelected: isSelected,
                nodeCenterY: nodeCenterY,
                primaryColor: colors.primary,
                cardBackground: colors.cardBackground,
                mutedRailColor: colors.textMuted.withValues(
                  alpha: AppOpacity.disabled,
                ),
                branchLaneColors: branchColors,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              graphWidth + AppSpacing.xs + AppSpacing.sm,
              verticalPad,
              AppSpacing.sm,
              verticalPad,
            ),
            child: AnimatedSize(
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.quick,
              ),
              curve: AppMotionCurves.smoothOut,
              alignment: Alignment.topLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          primaryText,
                          maxLines: isSelected ? 3 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 13 : 12.5,
                            fontWeight: node.isOnActivePath || isSelected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: titleColor,
                            height: 1.38,
                          ),
                        ),
                      ),
                      if (node.isHead) ...[
                        const SizedBox(width: AppSpacing.xs),
                        AppBadge.pill(
                          label: l10n.rewindCurrentBadge,
                          variant: AppBadgeVariant.primary,
                          fontSize: 10,
                        ),
                      ],
                      if (formattedTime.isNotEmpty) ...[
                        const SizedBox(width: AppSpacing.sm),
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
                  ),
                  if (secondaryText.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      secondaryText,
                      maxLines: isSelected ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 12 : 11.5,
                        color: colors.textMuted,
                        height: 1.35,
                      ),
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
