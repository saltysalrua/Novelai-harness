import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat_checkpoints.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_docks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_rail_painter.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_row.dart';

/// 对话历史时刻回溯视图 (桌面端无缝卡片 + 移动端 3-Shape 毛玻璃全出血时间线)
///
/// 特性：
/// - 左侧真实时间线轨道：选中某轮后，上游保留、当前高亮、下游待撤回轮次自动降权并切换虚线红轨，
///   无需冗长静态科普条即可一眼看清回溯影响范围。
/// - 零延迟单击选中（移除阻塞手势识别的 `onDoubleTap`），桌面端保留快速双击与键盘 `↑/↓/Enter/Esc`。
/// - 展示用户图片附件计数、剥离内部 `ReplyMarker` 的助手回复摘要及折叠后的工具调用概要。
class AgentRewindView extends StatefulWidget {
  final ChatSessionController controller;
  final VoidCallback onBack;

  /// 移动端/窄屏全出血毛玻璃形态
  final bool compact;

  const AgentRewindView({
    super.key,
    required this.controller,
    required this.onBack,
    this.compact = false,
  });

  @override
  State<AgentRewindView> createState() => _AgentRewindViewState();
}

class _AgentRewindViewState extends State<AgentRewindView> {
  int? _selectedCheckpointIndex;
  int? _lastTappedIndex;
  DateTime? _lastTapAt;
  final FocusNode _focusNode = FocusNode();
  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final Map<int, GlobalKey> _itemKeys = {};
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      if (_scrollController.hasClients &&
          _scrollController.position.hasContentDimensions) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<ChatCheckpoint> _extractCheckpoints() =>
      extractChatCheckpoints(widget.controller.messages);

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  void _scrollToCheckpoint(int index) {
    final ctx = _itemKeys[index]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        curve: AppMotionCurves.smoothOut,
        alignment: 0.5,
      );
    }
  }

  void _handleCardTap(int index, List<ChatCheckpoint> checkpoints) {
    if (_confirming) return;
    _focusNode.requestFocus();
    final now = DateTime.now();
    final isQuickDoubleTap =
        !widget.compact &&
        _selectedCheckpointIndex == index &&
        _lastTappedIndex == index &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 350);
    _lastTappedIndex = index;
    _lastTapAt = now;
    if (isQuickDoubleTap) {
      unawaited(_confirmRewind(checkpoints));
      return;
    }
    if (widget.compact && _selectedCheckpointIndex != index) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() => _selectedCheckpointIndex = index);
  }

  Future<void> _confirmRewind(List<ChatCheckpoint> checkpoints) async {
    final selected = _selectedCheckpointIndex;
    if (_confirming ||
        selected == null ||
        selected < 0 ||
        selected >= checkpoints.length) {
      return;
    }

    final target = checkpoints[selected];
    setState(() => _confirming = true);
    try {
      await widget.controller.rewindToMessage(target.userMessage.id);
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
    if (!mounted) return;
    widget.onBack();
  }

  KeyEventResult _handleKeyEvent(
    FocusNode node,
    KeyEvent event,
    List<ChatCheckpoint> checkpoints,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent && !_confirming) widget.onBack();
      return KeyEventResult.handled;
    }
    if (checkpoints.isEmpty || _confirming) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final current = _selectedCheckpointIndex;
      final next = current == null
          ? checkpoints.length - 1
          : (current - 1).clamp(0, checkpoints.length - 1);
      setState(() => _selectedCheckpointIndex = next);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToCheckpoint(next),
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final current = _selectedCheckpointIndex;
      final next = current == null
          ? 0
          : (current + 1).clamp(0, checkpoints.length - 1);
      setState(() => _selectedCheckpointIndex = next);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToCheckpoint(next),
      );
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
        _selectedCheckpointIndex != null) {
      unawaited(_confirmRewind(checkpoints));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final checkpoints = _extractCheckpoints();
        final selected = _selectedCheckpointIndex;
        final validSelected =
            selected != null && selected >= 0 && selected < checkpoints.length
            ? selected
            : null;

        return Focus(
          focusNode: _focusNode,
          onKeyEvent: (node, event) =>
              _handleKeyEvent(node, event, checkpoints),
          child: widget.compact
              ? _buildCompactLayout(
                  context,
                  checkpoints: checkpoints,
                  selectedIndex: validSelected,
                )
              : _buildDesktopLayout(
                  context,
                  checkpoints: checkpoints,
                  selectedIndex: validSelected,
                ),
        );
      },
    );
  }

  Widget _buildCompactLayout(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required int? selectedIndex,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topReserve = mediaPadding.top + 60.0;
    final hasCheckpoints = checkpoints.isNotEmpty;
    final bottomReserve = mediaPadding.bottom + (hasCheckpoints ? 124.0 : 24.0);

    return ColoredBox(
      color: colors.cardBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: !hasCheckpoints
                ? Padding(
                    padding: EdgeInsets.only(top: topReserve),
                    child: _buildEmptyState(l10n),
                  )
                : _buildTimelineList(
                    context,
                    checkpoints: checkpoints,
                    selectedIndex: selectedIndex,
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
              scrimHeight: topReserve + 10,
              stops: const [0.0, 0.74, 1.0],
              midStopAlpha: 0.92,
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
                      variant: AppIconButtonVariant.glass,
                      onPressed: _confirming ? null : widget.onBack,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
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
                          if (hasCheckpoints) ...[
                            const SizedBox(width: 6),
                            AppBadge.pill(
                              label: '${checkpoints.length}',
                              variant: AppBadgeVariant.neutral,
                              fontSize: 10.5,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (hasCheckpoints) ...[
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: bottomReserve + 16,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      stops: const [0.0, 0.72, 1.0],
                      colors: [
                        colors.cardBackground,
                        colors.cardBackground.withValues(alpha: 0.92),
                        colors.cardBackground.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: RewindCompactFloatingDock(
                    checkpoints: checkpoints,
                    selectedIndex: selectedIndex,
                    confirming: _confirming,
                    onCancel: widget.onBack,
                    onConfirm: () => _confirmRewind(checkpoints),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required int? selectedIndex,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    final hasCheckpoints = checkpoints.isNotEmpty;
    final hasSelection =
        selectedIndex != null &&
        selectedIndex >= 0 &&
        selectedIndex < checkpoints.length;
    final discardedAfter = hasSelection
        ? checkpoints.length - 1 - selectedIndex
        : 0;
    const double topReserve = 48.0;
    final double bottomReserve = hasSelection
        ? 104.0
        : (hasCheckpoints ? 86.0 : 58.0);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: colors.cardBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 时间线列表 / 空态（全出血滚入顶底渐隐遮罩）
          Positioned.fill(
            child: !hasCheckpoints
                ? Padding(
                    padding: const EdgeInsets.only(
                      top: topReserve,
                      bottom: 58.0,
                    ),
                    child: _buildEmptyState(l10n),
                  )
                : _buildTimelineList(
                    context,
                    checkpoints: checkpoints,
                    selectedIndex: selectedIndex,
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      topReserve + 6,
                      AppSpacing.md,
                      bottomReserve + 10,
                    ),
                  ),
          ),
          // 顶部柔和渐隐遮罩 + 悬浮导航栏（无硬底线）
          Positioned.fill(
            child: AppFloatingHeaderScrim(
              scrimHeight: topReserve + 12,
              stops: const [0.0, 0.72, 1.0],
              midStopAlpha: 0.92,
              useSafeArea: false,
              header: SizedBox(
                height: 44,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      AppIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: l10n.rewindBackTooltip,
                        size: 28,
                        iconSize: 16,
                        radius: AppRadius.pill,
                        variant: AppIconButtonVariant.ghost,
                        onPressed: _confirming ? null : widget.onBack,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: AppIconLabel(
                                leading: Icon(
                                  Icons.history_rounded,
                                  size: 15,
                                  color: colors.primary,
                                ),
                                label: l10n.rewindTitle,
                                gap: 6,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            if (hasCheckpoints) ...[
                              const SizedBox(width: 6),
                              AppBadge.pill(
                                label: '${checkpoints.length}',
                                variant: AppBadgeVariant.neutral,
                                fontSize: 10,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      AppBadge.pill(
                        label: l10n.rewindEscExit,
                        variant: AppBadgeVariant.neutral,
                        fontSize: 10,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 底部柔和渐隐遮罩 + 悬浮操作栏（无硬顶线）
          Positioned.fill(
            child: AppFloatingFooterScrim(
              scrimHeight: bottomReserve + 14,
              stops: const [0.0, 0.74, 1.0],
              midStopAlpha: 0.94,
              useSafeArea: false,
              footer: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  10,
                  AppSpacing.md,
                  10,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasSelection || hasCheckpoints)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppTextSwap(
                              text: hasSelection
                                  ? l10n.rewindSelectedTurn(
                                      checkpoints[selectedIndex].index,
                                    )
                                  : l10n.rewindSelectPrompt,
                              enableBlur: false,
                              duration: AppMotionDurations.quick,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: hasSelection
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: hasSelection
                                    ? colors.primary
                                    : colors.textMuted,
                              ),
                            ),
                            if (hasSelection) ...[
                              const SizedBox(height: 2),
                              Text(
                                discardedAfter > 0
                                    ? l10n.rewindDiscardSummary(discardedAfter)
                                    : l10n.rewindRestoreOnlySummary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AppActionButton(
                          label: l10n.rewindCancelButton,
                          variant: AppActionButtonVariant.ghost,
                          height: 32,
                          radius: AppRadius.pill,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                          ),
                          onPressed: _confirming ? null : widget.onBack,
                        ),
                        AppActionButton(
                          label: l10n.rewindConfirmButton,
                          variant: AppActionButtonVariant.primary,
                          height: 32,
                          radius: AppRadius.pill,
                          isLoading: _confirming,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          onPressed: hasSelection && !_confirming
                              ? () => _confirmRewind(checkpoints)
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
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

  Widget _buildTimelineList(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required int? selectedIndex,
    required EdgeInsets padding,
  }) {
    final theme = ScrollbarTheme.of(context);
    final list = ListView.builder(
      controller: _scrollController,
      padding: padding,
      itemCount: checkpoints.length,
      itemBuilder: (context, index) {
        final cp = checkpoints[index];
        final isFirst = index == 0;
        final isLast = index == checkpoints.length - 1;
        final stage = selectedIndex == null
            ? RewindCheckpointStage.kept
            : (index < selectedIndex
                  ? RewindCheckpointStage.kept
                  : (index == selectedIndex
                        ? RewindCheckpointStage.target
                        : RewindCheckpointStage.discarded));
        final nextIsTarget =
            selectedIndex != null && index + 1 == selectedIndex;
        final itemKey = _itemKeys.putIfAbsent(index, GlobalKey.new);
        final assistantRaw = cp.assistantMessage?.content ?? '';
        final assistantText = assistantRaw.isEmpty
            ? ''
            : ReplyMarker.strip(assistantRaw).trim();

        return RewindTimelineRow(
          key: itemKey,
          checkpoint: cp,
          compact: widget.compact,
          isFirst: isFirst,
          isLast: isLast,
          stage: stage,
          nextIsTarget: nextIsTarget,
          formattedTime: _formatTime(cp.userMessage.createdAt),
          assistantText: assistantText,
          onTap: () => _handleCardTap(index, checkpoints),
        );
      },
    );

    return StableScrollbar(
      controller: _scrollController,
      thumbColor: theme.thumbColor?.resolve({}),
      thickness: theme.thickness?.resolve({}),
      radius: theme.radius,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: list,
      ),
    );
  }
}
