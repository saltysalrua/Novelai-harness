import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_organizer_log_item.dart';

export 'package:novelai_harness/ui/features/studio/widgets/prompt_inbox_organizer_settings_dialog.dart';
export 'package:novelai_harness/ui/features/studio/widgets/prompt_organizer_category_selector.dart';

/// 待整理区后台整理实时日志面板（监听独立 inboxOrganizerNotifier，不引发全局重建）
///
/// 视觉语言与 Agent 对话卡片保持一致：
/// 顶部矩阵点动效 + 呼吸扫光状态栏；正文按时间线轨道呈现系统节点、可折叠思考/工具详情与柔和错误卡片。
class PromptInboxOrganizerLogPanel extends StatefulWidget {
  final StudioViewModel viewModel;
  final VoidCallback onClose;

  const PromptInboxOrganizerLogPanel({
    super.key,
    required this.viewModel,
    required this.onClose,
  });

  @override
  State<PromptInboxOrganizerLogPanel> createState() =>
      _PromptInboxOrganizerLogPanelState();
}

class _PromptInboxOrganizerLogPanelState
    extends State<PromptInboxOrganizerLogPanel> {
  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  bool _followBottom = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasContentDimensions) return;
    if (pos.extentAfter > 36) {
      _followBottom = false;
    } else if (pos.extentAfter <= 12) {
      _followBottom = true;
    }
  }

  void _scrollToBottomIfNeeded() {
    if (!_followBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_followBottom || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.jumpTo(maxExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.inboxOrganizer.isOrganizing;
        final logs = vm.inboxOrganizer.logs;
        final liveThoughts = vm.inboxOrganizer.liveThoughts;
        final liveContent = vm.inboxOrganizer.liveContent;
        final status = vm.inboxOrganizer.status ?? l10n.libraryInboxLogsTitle;
        final modelLabel = vm.inboxOrganizer.modelLabel;

        if (running) {
          _scrollToBottomIfNeeded();
        }

        final panelRadius = BorderRadius.circular(AppRadius.lg);
        return Container(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: panelRadius,
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: panelRadius,
            border: Border.all(
              color: running
                  ? colors.primary.withValues(alpha: 0.35)
                  : colors.borderSubtle,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部状态栏（统一 Agent 卡片矩阵点动效 + 轻盈幽灵图标操作）
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  border: Border(
                    bottom: BorderSide(color: colors.borderSubtle),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: Center(
                        child: running
                            ? AppMatrixDotLoader(
                                variant: AppMatrixDotVariant.orbit,
                                rounded: true,
                                dotSize: 1.9,
                                gap: 1.4,
                                baseColor: colors.primary.withValues(
                                  alpha: 0.25,
                                ),
                                activeColor: colors.primary,
                              )
                            : Icon(
                                Icons.notes_rounded,
                                size: 15,
                                color: colors.textSecondary,
                              ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final statusWidget = running
                              ? AppShimmerText(
                                  text: status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  baseColor: colors.textSecondary,
                                  highlightColor: colors.textPrimary,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textPrimary,
                                  ),
                                )
                              : Text(
                                  status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                );
                          final hasModel =
                              modelLabel != null && modelLabel.isNotEmpty;
                          if (!hasModel) {
                            return statusWidget;
                          }
                          if (constraints.maxWidth < 280) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                statusWidget,
                                const SizedBox(height: 1),
                                Text(
                                  modelLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    height: 1.2,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Flexible(child: statusWidget),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.mutedBackground,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    modelLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    if (running) ...[
                      const SizedBox(width: 8),
                      AppActionButton(
                        icon: Icons.stop_rounded,
                        label: l10n.libraryInboxStopOrganizing,
                        variant: AppActionButtonVariant.danger,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        onPressed: () => vm.inboxOrganizer.abort(),
                      ),
                    ] else if (logs.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      AppIconButton(
                        icon: Icons.delete_sweep_outlined,
                        size: 28,
                        iconSize: 16,
                        radius: AppRadius.pill,
                        variant: AppIconButtonVariant.ghost,
                        tooltip: l10n.libraryInboxClearLogs,
                        onPressed: vm.inboxOrganizer.clearLogs,
                      ),
                    ],
                    const SizedBox(width: 2),
                    AppIconButton(
                      key: const Key('inbox_organizer_panel_collapse_button'),
                      icon: Icons.keyboard_arrow_up_rounded,
                      size: 28,
                      iconSize: 18,
                      radius: AppRadius.pill,
                      variant: AppIconButtonVariant.ghost,
                      tooltip: l10n.libraryInboxHideLogs,
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),

              // 日志正文区（统一 Agent 时间线风格）
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 92,
                  maxHeight: 260,
                ),
                child:
                    logs.isEmpty && liveThoughts.isEmpty && liveContent.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            l10n.libraryInboxLogsEmpty,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        child: SelectionArea(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final entry in logs)
                                PromptOrganizerLogItem(entry: entry),
                              if (liveThoughts.isNotEmpty)
                                PromptOrganizerLogItem(
                                  entry: InboxOrganizerLogEntry(
                                    timestamp: DateTime.now(),
                                    kind: InboxOrganizerLogKind.thought,
                                    text: liveThoughts,
                                  ),
                                  isLive: true,
                                ),
                              if (liveContent.isNotEmpty)
                                PromptOrganizerLogItem(
                                  entry: InboxOrganizerLogEntry(
                                    timestamp: DateTime.now(),
                                    kind: InboxOrganizerLogKind.content,
                                    text: liveContent,
                                  ),
                                  isLive: true,
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
