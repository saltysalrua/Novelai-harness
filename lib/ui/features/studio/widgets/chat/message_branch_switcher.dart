import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';

/// 消息版本切换器（`‹ 2/3 ›`）：同一条消息存在多个编辑版本时显示，
/// 左右按钮在兄弟版本间循环切换，悬停中央标签可预览其他版本内容。
class MessageBranchSwitcher extends StatelessWidget {
  final SessionBranchInfo branch;

  /// 切换到指定兄弟版本（条目 ID）
  final ValueChanged<String> onSwitchTo;

  const MessageBranchSwitcher({
    super.key,
    required this.branch,
    required this.onSwitchTo,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final count = branch.count;
    final index = branch.index;
    final label =
        l10n?.chatBranchVersionLabel(index + 1, count) ?? '${index + 1}/$count';
    final previews = <String>[
      for (var i = 0; i < count; i++)
        if (i != index)
          '${i + 1}. ${branch.siblingPreviews[i].isEmpty ? '…' : branch.siblingPreviews[i]}',
    ];
    final tooltip = previews.isEmpty
        ? label
        : '${l10n?.chatBranchVersionsTooltip ?? 'Other versions'}\n${previews.join('\n')}';

    return Tooltip(
      message: tooltip,
      waitDuration: AppMotion.resolveDuration(context, AppMotionDurations.fast),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIconButton(
              key: ValueKey('branch_prev_${branch.entryId}'),
              icon: Icons.chevron_left_rounded,
              size: 22,
              iconSize: 15,
              radius: AppRadius.pill,
              iconColor: colors.textMuted,
              tooltip: l10n?.chatBranchPrevTooltip,
              variant: AppIconButtonVariant.ghost,
              onPressed: () => _switchTo(index - 1),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: colors.textSecondary,
              ),
            ),
            AppIconButton(
              key: ValueKey('branch_next_${branch.entryId}'),
              icon: Icons.chevron_right_rounded,
              size: 22,
              iconSize: 15,
              radius: AppRadius.pill,
              iconColor: colors.textMuted,
              tooltip: l10n?.chatBranchNextTooltip,
              variant: AppIconButtonVariant.ghost,
              onPressed: () => _switchTo(index + 1),
            ),
          ],
        ),
      ),
    );
  }

  void _switchTo(int siblingIndex) {
    final count = branch.count;
    if (count <= 1) return;
    final wrapped = (siblingIndex % count + count) % count;
    if (wrapped == branch.index) return;
    onSwitchTo(branch.siblingEntryIds[wrapped]);
  }
}
