import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_docks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_row.dart';

/// 对话历史回溯视图（Git Graph 多轨分支图）
///
/// 交互模型：
/// - 将整个会话的所有分支与历史延续一次铺开，活跃路径固定在最左主轨；
/// - 单击任意节点即可选中，底部提供「从此继续 / 切到此处」与「改写提问」两项动作；
/// - 桌面端双击节点直接执行主动作；键盘支持 `↑/↓` 移动、`Enter` 确认、`E` 改写提问、`Esc` 返回。
class AgentRewindView extends StatefulWidget {
  final ChatSessionController controller;
  final VoidCallback onBack;

  /// 回溯确认完成后的回调（供宿主弹出撤回提醒 Toast）
  final ValueChanged<RewindOutcome>? onRewound;

  /// 移动端/窄屏全出血毛玻璃形态
  final bool compact;

  const AgentRewindView({
    super.key,
    required this.controller,
    required this.onBack,
    this.onRewound,
    this.compact = false,
  });

  @override
  State<AgentRewindView> createState() => _AgentRewindViewState();
}

class _AgentRewindViewState extends State<AgentRewindView> {
  String? _selectedNodeId;
  String? _lastTappedNodeId;
  DateTime? _lastTapAt;
  final FocusNode _focusNode = FocusNode();
  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final BackdropKey _compactBackdropKey = BackdropKey();
  final AppFloatingDockMotionController _blurMotionController =
      AppFloatingDockMotionController();
  final Map<String, GlobalKey> _rowKeys = {};
  int _scrollRequestEpoch = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      final graph = widget.controller.turnGraph;
      if (graph.headRowIndex >= 0 && graph.headRowIndex < graph.rows.length) {
        final headId = graph.rows[graph.headRowIndex].node.id;
        _scrollToNode(
          headId,
          rowIndex: graph.headRowIndex,
          totalRows: graph.rows.length,
          animate: false,
        );
      } else if (_scrollController.hasClients &&
          _scrollController.position.hasContentDimensions) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _blurMotionController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _handleCompactScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification is ScrollUpdateNotification &&
        notification.scrollDelta != null &&
        notification.scrollDelta != 0) {
      _blurMotionController.pulseMotion();
    }
    return false;
  }

  String _formatShortTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  void _scrollToNode(
    String nodeId, {
    required int rowIndex,
    required int totalRows,
    bool animate = true,
  }) {
    final epoch = ++_scrollRequestEpoch;
    _scrollToNodeAttempt(
      nodeId,
      rowIndex: rowIndex,
      totalRows: totalRows,
      animate: animate,
      epoch: epoch,
      remainingAttempts: 2,
    );
  }

  void _scrollToNodeAttempt(
    String nodeId, {
    required int rowIndex,
    required int totalRows,
    required bool animate,
    required int epoch,
    required int remainingAttempts,
  }) {
    if (!mounted || epoch != _scrollRequestEpoch) return;
    final ctx = _rowKeys[nodeId]?.currentContext;
    if (ctx != null) {
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          duration: animate
              ? AppMotion.resolveDuration(context, AppMotionDurations.quick)
              : Duration.zero,
          curve: AppMotionCurves.smoothOut,
          alignment: 0.5,
        ),
      );
      return;
    }

    if (remainingAttempts <= 0 ||
        totalRows <= 1 ||
        !_scrollController.hasClients ||
        !_scrollController.position.hasContentDimensions) {
      return;
    }

    final maxExtent = _scrollController.position.maxScrollExtent;
    if (maxExtent <= 0) return;

    final ratio = (rowIndex / (totalRows - 1)).clamp(0.0, 1.0);
    final targetOffset = (maxExtent * ratio).clamp(0.0, maxExtent);
    final duration = animate
        ? AppMotion.resolveDuration(context, AppMotionDurations.quick)
        : Duration.zero;

    if (duration == Duration.zero) {
      _scrollController.jumpTo(targetOffset);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToNodeAttempt(
          nodeId,
          rowIndex: rowIndex,
          totalRows: totalRows,
          animate: false,
          epoch: epoch,
          remainingAttempts: remainingAttempts - 1,
        );
      });
    } else {
      unawaited(
        _scrollController
            .animateTo(
              targetOffset,
              duration: duration,
              curve: AppMotionCurves.smoothOut,
            )
            .then((_) {
              if (!mounted || epoch != _scrollRequestEpoch) return;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _scrollToNodeAttempt(
                  nodeId,
                  rowIndex: rowIndex,
                  totalRows: totalRows,
                  animate: true,
                  epoch: epoch,
                  remainingAttempts: remainingAttempts - 1,
                );
              });
            }),
      );
    }
  }

  int _selectedIndexIn(SessionTurnGraph graph) {
    final id = _selectedNodeId;
    if (id == null) return -1;
    for (var i = 0; i < graph.rows.length; i++) {
      if (graph.rows[i].node.id == id) return i;
    }
    return -1;
  }

  RewindNodeActionPlan? _buildPlan(SessionTurnGraph graph) {
    final idx = _selectedIndexIn(graph);
    if (idx < 0) return null;
    final node = graph.rows[idx].node;

    String? paramsTime;
    if (node.isOnActivePath) {
      final targetMsgId = node.isHead || !node.hasResponse
          ? node.userMessageId
          : node.tailMessageId;
      if (targetMsgId != null) {
        final snapshotAt = widget.controller.previewRewindParamsSnapshotAt(
          targetMsgId,
        );
        if (snapshotAt != null) {
          paramsTime = _formatShortTime(snapshotAt);
        }
      }
    }

    return RewindNodeActionPlan(
      node: node,
      paramsSnapshotTimeLabel: paramsTime,
    );
  }

  void _handleTapNode(SessionTurnNode node) {
    if (_busy) return;
    _focusNode.requestFocus();
    final now = DateTime.now();
    final isDoubleTap =
        !widget.compact &&
        _lastTappedNodeId == node.id &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 340);
    _lastTappedNodeId = node.id;
    _lastTapAt = now;

    if (isDoubleTap) {
      final plan = RewindNodeActionPlan(node: node);
      if (plan.canCheckoutHere) {
        unawaited(_executeAction(node, editPrompt: false));
      } else if (plan.canEditPrompt) {
        unawaited(_executeAction(node, editPrompt: true));
      }
      return;
    }

    if (_selectedNodeId != node.id) {
      if (widget.compact) AppHaptics.selection();
      setState(() => _selectedNodeId = node.id);
    }
  }

  Future<void> _executeAction(
    SessionTurnNode node, {
    required bool editPrompt,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    RewindOutcome? outcome;
    try {
      outcome = await widget.controller.checkoutTurnNode(
        node,
        editPrompt: editPrompt,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    widget.onBack();
    if (outcome != null) {
      widget.onRewound?.call(outcome);
    }
  }

  KeyEventResult _handleKeyEvent(
    FocusNode node,
    KeyEvent event,
    SessionTurnGraph graph,
    RewindNodeActionPlan? plan,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent && !_busy) widget.onBack();
      return KeyEventResult.handled;
    }
    if (graph.isEmpty || _busy) return KeyEventResult.ignored;

    final currentIndex = _selectedIndexIn(graph);
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final next = currentIndex < 0
          ? (graph.headRowIndex >= 0
                ? graph.headRowIndex
                : graph.rows.length - 1)
          : (currentIndex - 1).clamp(0, graph.rows.length - 1);
      final targetId = graph.rows[next].node.id;
      setState(() => _selectedNodeId = targetId);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToNode(
          targetId,
          rowIndex: next,
          totalRows: graph.rows.length,
        ),
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final next = currentIndex < 0
          ? (graph.headRowIndex >= 0 ? graph.headRowIndex : 0)
          : (currentIndex + 1).clamp(0, graph.rows.length - 1);
      final targetId = graph.rows[next].node.id;
      setState(() => _selectedNodeId = targetId);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToNode(
          targetId,
          rowIndex: next,
          totalRows: graph.rows.length,
        ),
      );
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyE &&
        plan != null &&
        plan.canEditPrompt) {
      unawaited(_executeAction(plan.node, editPrompt: true));
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
        plan != null) {
      if (plan.canCheckoutHere) {
        unawaited(_executeAction(plan.node, editPrompt: false));
        return KeyEventResult.handled;
      }
      if (plan.canEditPrompt) {
        unawaited(_executeAction(plan.node, editPrompt: true));
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final graph = widget.controller.turnGraph;
        final plan = _buildPlan(graph);

        return Focus(
          focusNode: _focusNode,
          onKeyEvent: (node, event) =>
              _handleKeyEvent(node, event, graph, plan),
          child: widget.compact
              ? _buildCompactLayout(context, graph: graph, plan: plan)
              : _buildDesktopLayout(context, graph: graph, plan: plan),
        );
      },
    );
  }

  Widget _buildCompactLayout(
    BuildContext context, {
    required SessionTurnGraph graph,
    required RewindNodeActionPlan? plan,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topReserve = mediaPadding.top + 58.0;
    final bottomReserve =
        mediaPadding.bottom + (graph.isNotEmpty ? 116.0 : 24.0);

    return BackdropGroup(
      backdropKey: _compactBackdropKey,
      child: AppFloatingDockBlurScope(
        suspendBlur: _blurMotionController,
        controller: _blurMotionController,
        blurPills: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleCompactScrollNotification,
          child: ColoredBox(
            color: colors.cardBackground,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: graph.isEmpty
                      ? Padding(
                          padding: EdgeInsets.only(top: topReserve),
                          child: _buildEmptyState(l10n),
                        )
                      : _buildGraphList(
                          context,
                          graph: graph,
                          padding: EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            topReserve,
                            AppSpacing.md,
                            bottomReserve,
                          ),
                        ),
                ),
                Positioned.fill(
                  child: AppFloatingHeaderScrim(
                    scrimHeight: topReserve + 8,
                    stops: AppEdgeScrim.compactStops,
                    midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
                    header: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md,
                        0,
                      ),
                      child: Row(
                        children: [
                          AppIconButton(
                            icon: Icons.arrow_back_rounded,
                            tooltip: l10n.rewindBackTooltip,
                            size: 36,
                            iconSize: 18,
                            radius: AppRadius.pill,
                            variant: AppIconButtonVariant.floating,
                            backgroundColor: colors.elevatedBackground,
                            onPressed: _busy ? null : widget.onBack,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              l10n.rewindTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (graph.isNotEmpty) ...[
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AppEdgeScrim(
                      side: AppEdgeScrimSide.bottom,
                      height: bottomReserve + AppSpacing.md,
                      stops: AppEdgeScrim.compactStops,
                      midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
                    ),
                  ),
                  Positioned(
                    left: AppSpacing.md,
                    right: AppSpacing.md,
                    bottom: 0,
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: RewindCompactFloatingDock(
                          plan: plan,
                          busy: _busy,
                          onCancel: widget.onBack,
                          onCheckoutHere: () {
                            if (plan != null) {
                              unawaited(
                                _executeAction(plan.node, editPrompt: false),
                              );
                            }
                          },
                          onEditPrompt: () {
                            if (plan != null) {
                              unawaited(
                                _executeAction(plan.node, editPrompt: true),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context, {
    required SessionTurnGraph graph,
    required RewindNodeActionPlan? plan,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    const double topReserve = 54.0;
    const double emptyBottomReserve = 60.0;
    final bool hasHint = plan == null || plan.paramsSnapshotTimeLabel != null;
    final double bottomReserve = graph.isEmpty
        ? emptyBottomReserve
        : (hasHint ? 84.0 : emptyBottomReserve);

    return Material(
      color: colors.cardBackground,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: bottomReserve),
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        curve: AppMotionCurves.smoothOut,
        builder: (context, animatedBottomReserve, _) {
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: graph.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(
                          top: topReserve,
                          bottom: emptyBottomReserve,
                        ),
                        child: _buildEmptyState(l10n),
                      )
                    : _buildGraphList(
                        context,
                        graph: graph,
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          topReserve + AppSpacing.xs,
                          AppSpacing.md,
                          animatedBottomReserve + AppSpacing.sm,
                        ),
                      ),
              ),
              Positioned.fill(
                child: AppFloatingHeaderScrim(
                  scrimHeight: topReserve + AppSpacing.sm,
                  stops: AppEdgeScrim.compactStops,
                  midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
                  useSafeArea: false,
                  header: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      0,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        AppIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: l10n.rewindBackTooltip,
                          size: 36,
                          iconSize: 18,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.floating,
                          backgroundColor: colors.elevatedBackground,
                          onPressed: _busy ? null : widget.onBack,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            l10n.rewindTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: AppFloatingFooterScrim(
                  scrimHeight: animatedBottomReserve + AppSpacing.md,
                  stops: AppEdgeScrim.compactStops,
                  midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
                  useSafeArea: false,
                  footer: RewindDesktopActionBar(
                    plan: plan,
                    busy: _busy,
                    onCancel: widget.onBack,
                    onCheckoutHere: () {
                      if (plan != null) {
                        unawaited(_executeAction(plan.node, editPrompt: false));
                      }
                    },
                    onEditPrompt: () {
                      if (plan != null) {
                        unawaited(_executeAction(plan.node, editPrompt: true));
                      }
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(AppLocalizations l10n) {
    return AppEmptyState(
      icon: Icons.history_toggle_off_rounded,
      iconSize: 32,
      title: l10n.rewindEmptyTitle,
      actionLabel: l10n.rewindBackAction,
      actionIcon: Icons.arrow_back_rounded,
      onActionPressed: widget.onBack,
      isCompact: true,
    );
  }

  Widget _buildGraphList(
    BuildContext context, {
    required SessionTurnGraph graph,
    required EdgeInsets padding,
  }) {
    final list = ListView.builder(
      controller: _scrollController,
      padding: padding,
      itemCount: graph.rows.length,
      itemBuilder: (context, index) {
        final row = graph.rows[index];
        final node = row.node;
        return RewindGraphRowTile(
          key: _rowKeys.putIfAbsent(node.id, GlobalKey.new),
          row: row,
          laneCount: graph.laneCount,
          isSelected: _selectedNodeId == node.id,
          compact: widget.compact,
          formattedTime: _formatShortTime(node.timestamp),
          onTap: () => _handleTapNode(node),
        );
      },
    );

    if (widget.compact) return list;
    return StableScrollbar(controller: _scrollController, child: list);
  }
}
