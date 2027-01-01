import 'package:flutter/material.dart';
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
class AgentChatQueuedMessagesStrip extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;

  const AgentChatQueuedMessagesStrip({
    super.key,
    required this.viewModel,
    required this.compact,
  });

  @override
  State<AgentChatQueuedMessagesStrip> createState() =>
      _AgentChatQueuedMessagesStripState();
}

class _AgentChatQueuedMessagesStripState
    extends State<AgentChatQueuedMessagesStrip> {
  late List<QueuedChatInputView> _entries;

  @override
  void initState() {
    super.initState();
    _entries = List<QueuedChatInputView>.of(
      widget.viewModel.chat.queuedInputViews,
    );
    widget.viewModel.chat.addListener(_handleChatChanged);
  }

  @override
  void didUpdateWidget(covariant AgentChatQueuedMessagesStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel.chat != widget.viewModel.chat) {
      oldWidget.viewModel.chat.removeListener(_handleChatChanged);
      widget.viewModel.chat.addListener(_handleChatChanged);
      _entries = List<QueuedChatInputView>.of(
        widget.viewModel.chat.queuedInputViews,
      );
    }
  }

  @override
  void dispose() {
    widget.viewModel.chat.removeListener(_handleChatChanged);
    super.dispose();
  }

  bool _sameEntries(List<QueuedChatInputView> a, List<QueuedChatInputView> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final left = a[i];
      final right = b[i];
      if (left.id != right.id ||
          left.text != right.text ||
          left.imageCount != right.imageCount ||
          left.fileCount != right.fileCount ||
          left.isSteering != right.isSteering) {
        return false;
      }
    }
    return true;
  }

  void _handleChatChanged() {
    final next = widget.viewModel.chat.queuedInputViews;
    if (_sameEntries(_entries, next)) return;
    if (!mounted) return;
    setState(() {
      _entries = List<QueuedChatInputView>.of(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final allEntries = _entries;
    final compact = widget.compact;
    Widget content = const SizedBox.shrink();
    if (allEntries.isNotEmpty) {
      final colors = context.colors;
      final l10n = context.l10n;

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
                  viewModel: widget.viewModel,
                  item: allEntries[i],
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
          : DecoratedBox(
              key: const ValueKey('chat_queued_messages_strip'),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: context.surfaceBorder,
                boxShadow: context.shadowSurface,
              ),
              child: listBody,
            );

      content = Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
        child: surface,
      );
    }

    return AppCardResize(alignment: Alignment.bottomCenter, child: content);
  }
}

class _QueuedMessageRow extends StatelessWidget {
  final StudioViewModel viewModel;
  final QueuedChatInputView item;
  final bool compact;
  final AppLocalizations l10n;

  const _QueuedMessageRow({
    required this.viewModel,
    required this.item,
    required this.compact,
    required this.l10n,
  });

  bool get isSteering => item.isSteering;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final trimmed = item.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final imageCount = item.imageCount;
    final fileCount = item.fileCount;
    final badges = <String>[
      if (imageCount > 0) l10n.chatQueueImageSummary(imageCount),
      if (fileCount > 0) l10n.chatQueueFileSummary(fileCount),
    ];
    final previewText = trimmed.isNotEmpty
        ? (badges.isNotEmpty ? '$trimmed · ${badges.join(' · ')}' : trimmed)
        : badges.join(' · ');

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
          const SizedBox(width: AppSpacing.xsSm),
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
          const SizedBox(width: AppSpacing.xsSm),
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
