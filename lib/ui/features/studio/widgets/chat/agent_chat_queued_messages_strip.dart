import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 输入框上方排队消息条：默认等待回复结束发送；点击条目发送键立即提升至下轮工具结束后发送
class AgentChatQueuedMessagesStrip extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool compact;

  const AgentChatQueuedMessagesStrip({
    super.key,
    required this.viewModel,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel.chat,
      builder: (context, _) {
        final chat = viewModel.chat;
        final steeringItems = chat.queuedSteeringInputs;
        final followUpItems = chat.queuedFollowUpInputs;
        final hasItems = steeringItems.isNotEmpty || followUpItems.isNotEmpty;

        Widget content = const SizedBox.shrink();
        if (hasItems) {
          final colors = context.colors;
          final l10n = context.l10n;
          final allEntries = <(QueuedAgentInput item, bool isSteering)>[
            for (final item in steeringItems) (item, true),
            for (final item in followUpItems) (item, false),
          ];

          final listBody = ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 132),
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 8,
                vertical: compact ? 6 : 5,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < allEntries.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: compact ? 8 : 6,
                        thickness: 0.8,
                        color: colors.borderSubtle,
                      ),
                    _QueuedMessageRow(
                      viewModel: viewModel,
                      item: allEntries[i].$1,
                      isSteering: allEntries[i].$2,
                      compact: compact,
                      l10n: l10n,
                    ),
                  ],
                ],
              ),
            ),
          );

          final Widget surface = compact
              ? AppFloatingDock(
                  key: const ValueKey('chat_queued_messages_strip'),
                  surface: AppFloatingDockSurface.glassDock,
                  radius: AppRadius.xl,
                  padding: EdgeInsets.zero,
                  child: listBody,
                )
              : Container(
                  key: const ValueKey('chat_queued_messages_strip'),
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: colors.borderDefault),
                  ),
                  child: listBody,
                );

          content = Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: surface,
          );
        }

        return AppCardResize(alignment: Alignment.bottomCenter, child: content);
      },
    );
  }
}

class _QueuedMessageRow extends StatelessWidget {
  final StudioViewModel viewModel;
  final QueuedAgentInput item;
  final bool isSteering;
  final bool compact;
  final AppLocalizations l10n;

  const _QueuedMessageRow({
    required this.viewModel,
    required this.item,
    required this.isSteering,
    required this.compact,
    required this.l10n,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final trimmed = item.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final imageCount = item.images?.length ?? 0;
    final previewText = trimmed.isNotEmpty
        ? (imageCount > 0
              ? '$trimmed · ${l10n.chatQueueImageSummary(imageCount)}'
              : trimmed)
        : l10n.chatQueueImageSummary(imageCount);

    final actionSize = compact ? 28.0 : 22.0;
    final actionIconSize = compact ? 15.0 : 13.0;

    return Padding(
      key: ValueKey('chat_queued_item_${item.id}'),
      padding: EdgeInsets.symmetric(vertical: compact ? 3 : 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            isSteering ? Icons.bolt_rounded : Icons.schedule_rounded,
            size: compact ? 15 : 14,
            color: isSteering ? colors.primary : colors.textMuted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              previewText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 12.5 : 12,
                color: isSteering ? colors.textPrimary : colors.textSecondary,
                fontWeight: isSteering ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (isSteering)
            AppBadge(
              label: l10n.chatQueueSteerPendingBadge,
              variant: AppBadgeVariant.primary,
              fontSize: 10,
            )
          else
            AppIconButton(
              key: ValueKey('chat_queue_promote_${item.id}'),
              icon: Icons.arrow_upward_rounded,
              size: actionSize,
              iconSize: actionIconSize,
              radius: AppRadius.pill,
              tooltip: l10n.chatQueuePromoteTooltip,
              variant: AppIconButtonVariant.primary,
              onPressed: () =>
                  viewModel.chat.promoteQueuedMessageToSteering(item.id),
            ),
          SizedBox(width: compact ? 4 : 2),
          AppIconButton(
            key: ValueKey('chat_queue_remove_${item.id}'),
            icon: Icons.close_rounded,
            size: actionSize,
            iconSize: actionIconSize,
            radius: AppRadius.pill,
            tooltip: l10n.chatQueueRemoveTooltip,
            variant: AppIconButtonVariant.ghost,
            onPressed: () => viewModel.chat.removeQueuedMessage(item.id),
          ),
        ],
      ),
    );
  }
}
