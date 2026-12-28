import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat_checkpoints.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_branch_widgets.dart';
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
  int? _selectedCheckpointIndex;
  int? _lastTappedIndex;
  DateTime? _lastTapAt;
  final FocusNode _focusNode = FocusNode();
  final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  final BackdropKey _compactBackdropKey = BackdropKey();
  final AppFloatingDockMotionController _blurMotionController =
      AppFloatingDockMotionController();
  final Map<int, GlobalKey> _itemKeys = {};
  bool _confirming = false;
  bool _switchingBranch = false;

  bool get _busy => _confirming || _switchingBranch;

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
    if (_busy) return;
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
      AppHaptics.selection();
    }
    setState(() => _selectedCheckpointIndex = index);
  }

  Future<void> _confirmRewind(List<ChatCheckpoint> checkpoints) async {
    final selected = _selectedCheckpointIndex;
    if (_busy ||
        selected == null ||
        selected < 0 ||
        selected >= checkpoints.length) {
      return;
    }

    final target = checkpoints[selected];
    setState(() => _confirming = true);
    RewindOutcome? outcome;
    try {
      outcome = await widget.controller.rewindToMessage(target.userMessage.id);
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
    if (!mounted) return;
    widget.onBack();
    if (outcome != null) {
      widget.onRewound?.call(outcome);
    }
  }

  Future<void> _handleSwitchBranch(String entryId) async {
    if (_busy) return;
    if (widget.compact) AppHaptics.selection();
    setState(() {
      _switchingBranch = true;
      _selectedCheckpointIndex = null;
    });
    try {
      await widget.controller.switchToBranchEntry(entryId);
    } finally {
      if (mounted) setState(() => _switchingBranch = false);
    }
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
      if (event is KeyDownEvent && !_busy) widget.onBack();
      return KeyEventResult.handled;
    }
    if (checkpoints.isEmpty || _busy) return KeyEventResult.ignored;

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
        final branchOverview = widget.controller.branchOverview;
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
                  branchOverview: branchOverview,
                  selectedIndex: validSelected,
                )
              : _buildDesktopLayout(
                  context,
                  checkpoints: checkpoints,
                  branchOverview: branchOverview,
                  selectedIndex: validSelected,
                ),
        );
      },
    );
  }

  Widget _buildCompactLayout(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required SessionBranchOverview branchOverview,
    required int? selectedIndex,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topReserve = mediaPadding.top + 60.0;
    final hasCheckpoints = checkpoints.isNotEmpty;
    final hasTimelineContent =
        hasCheckpoints || branchOverview.hasMultipleBranches;
    final bottomReserve = mediaPadding.bottom + (hasCheckpoints ? 124.0 : 24.0);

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
                  child: !hasTimelineContent
                      ? Padding(
                          padding: EdgeInsets.only(top: topReserve),
                          child: _buildEmptyState(l10n),
                        )
                      : _buildTimelineList(
                          context,
                          checkpoints: checkpoints,
                          branchOverview: branchOverview,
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
                            onPressed: _busy ? null : widget.onBack,
                          ),
                          const SizedBox(width: AppSpacing.smMd),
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
                                  const SizedBox(width: AppSpacing.xsSm),
                                  AppBadge.pill(
                                    label: '${checkpoints.length}',
                                    variant: AppBadgeVariant.neutral,
                                    fontSize: 10.5,
                                  ),
                                ],
                                if (branchOverview.hasMultipleBranches) ...[
                                  const SizedBox(width: AppSpacing.xs),
                                  AppBadge.pill(
                                    label: l10n.rewindBranchCountBadge(
                                      branchOverview.totalBranches,
                                    ),
                                    icon: Icons.alt_route_rounded,
                                    variant: AppBadgeVariant.primary,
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
                    child: AppEdgeScrim(
                      side: AppEdgeScrimSide.bottom,
                      height: bottomReserve + 16,
                      stops: AppEdgeScrim.compactStops,
                      midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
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
                          confirming: _busy,
                          onCancel: widget.onBack,
                          onConfirm: () => _confirmRewind(checkpoints),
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
    required List<ChatCheckpoint> checkpoints,
    required SessionBranchOverview branchOverview,
    required int? selectedIndex,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    final hasCheckpoints = checkpoints.isNotEmpty;
    final hasTimelineContent =
        hasCheckpoints || branchOverview.hasMultipleBranches;
    final hasSelection =
        selectedIndex != null &&
        selectedIndex >= 0 &&
        selectedIndex < checkpoints.length;
    final discardedAfter = hasSelection
        ? checkpoints.length - 1 - selectedIndex
        : 0;
    const double topReserve = 48.0;
    final double targetBottomReserve = hasSelection
        ? 104.0
        : (hasCheckpoints ? 86.0 : 58.0);

    final headerOverlay = Positioned.fill(
      child: AppFloatingHeaderScrim(
        scrimHeight: topReserve + 12,
        stops: AppEdgeScrim.compactStops,
        midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
        useSafeArea: false,
        header: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
            child: Row(
              children: [
                AppIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: l10n.rewindBackTooltip,
                  size: 28,
                  iconSize: 16,
                  radius: AppRadius.pill,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: _busy ? null : widget.onBack,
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
                        const SizedBox(width: AppSpacing.xsSm),
                        AppBadge.pill(
                          label: '${checkpoints.length}',
                          variant: AppBadgeVariant.neutral,
                          fontSize: 10,
                        ),
                      ],
                      if (branchOverview.hasMultipleBranches) ...[
                        const SizedBox(width: AppSpacing.xs),
                        AppBadge.pill(
                          label: l10n.rewindBranchCountBadge(
                            branchOverview.totalBranches,
                          ),
                          icon: Icons.alt_route_rounded,
                          variant: AppBadgeVariant.primary,
                          fontSize: 10,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xsSm),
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
    );

    final footerContent = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.smMd,
        AppSpacing.md,
        AppSpacing.smMd,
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
                      color: hasSelection ? colors.primary : colors.textMuted,
                    ),
                  ),
                  AppPanelReveal(
                    visible: hasSelection,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.micro,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Text(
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
                    ),
                  ),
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
                label: l10n.cancel,
                variant: AppActionButtonVariant.ghost,
                height: 32,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: _busy ? null : widget.onBack,
              ),
              AppActionButton(
                label: l10n.rewindConfirmButton,
                variant: AppActionButtonVariant.primary,
                height: 32,
                radius: AppRadius.pill,
                isLoading: _confirming,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.mdLg,
                ),
                onPressed: hasSelection && !_busy
                    ? () => _confirmRewind(checkpoints)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );

    return Material(
      color: colors.cardBackground,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: targetBottomReserve),
        duration: AppMotion.resolveDuration(
          context,
          hasSelection ? AppMotionDurations.fast : AppMotionDurations.quick,
        ),
        curve: AppMotionCurves.smoothOut,
        child: footerContent,
        builder: (context, animatedBottomReserve, footer) {
          return Stack(
            fit: StackFit.expand,
            children: [
              // 时间线列表 / 空态（全出血滚入顶底渐隐遮罩）
              Positioned.fill(
                child: !hasTimelineContent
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
                        branchOverview: branchOverview,
                        selectedIndex: selectedIndex,
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          topReserve + 6,
                          AppSpacing.md,
                          animatedBottomReserve + 10,
                        ),
                      ),
              ),
              // 顶部柔和渐隐遮罩 + 悬浮导航栏（无硬底线）
              headerOverlay,

              // 底部柔和渐隐遮罩 + 悬浮操作栏（无硬顶线）
              Positioned.fill(
                child: AppFloatingFooterScrim(
                  scrimHeight: animatedBottomReserve + 14,
                  stops: AppEdgeScrim.compactStops,
                  midStopAlpha: AppEdgeScrim.compactMidStopAlpha,
                  useSafeArea: false,
                  footer: footer!,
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

  Widget _buildTimelineList(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required SessionBranchOverview branchOverview,
    required int? selectedIndex,
    required EdgeInsets padding,
  }) {
    final theme = ScrollbarTheme.of(context);
    final showBranchStrip = branchOverview.totalBranches > 1;
    final showContinuation = branchOverview.continuationBranches.isNotEmpty;
    final headerOffset = showBranchStrip ? 1 : 0;
    final itemCount =
        headerOffset + checkpoints.length + (showContinuation ? 1 : 0);

    final list = ListView.builder(
      controller: _scrollController,
      padding: padding,
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (showBranchStrip && index == 0) {
          return RewindBranchSelectorStrip(
            branches: branchOverview.branches,
            busy: _busy,
            onSelectBranch: (entryId) =>
                unawaited(_handleSwitchBranch(entryId)),
          );
        }

        final cpIndex = index - headerOffset;
        if (cpIndex >= checkpoints.length) {
          return RewindContinuationBranchRow(
            branches: branchOverview.continuationBranches,
            compact: widget.compact,
            connectTop: checkpoints.isNotEmpty,
            busy: _busy,
            formatTime: _formatTime,
            onSwitchBranch: (entryId) =>
                unawaited(_handleSwitchBranch(entryId)),
          );
        }

        final cp = checkpoints[cpIndex];
        final isFirst = cpIndex == 0;
        final isLast = cpIndex == checkpoints.length - 1;
        final stage = selectedIndex == null
            ? RewindCheckpointStage.kept
            : (cpIndex < selectedIndex
                  ? RewindCheckpointStage.kept
                  : (cpIndex == selectedIndex
                        ? RewindCheckpointStage.target
                        : RewindCheckpointStage.discarded));
        final nextIsTarget =
            selectedIndex != null && cpIndex + 1 == selectedIndex;
        final itemKey = _itemKeys.putIfAbsent(cpIndex, GlobalKey.new);
        final assistantRaw = cp.assistantMessage?.content ?? '';
        final assistantText = assistantRaw.isEmpty
            ? ''
            : ReplyMarker.strip(assistantRaw).trim();
        final userBranch = cp.userMessageIndex >= 0
            ? widget.controller.messageBranchAt(cp.userMessageIndex)
            : null;
        final assistantBranch = cp.assistantMessageIndex != null
            ? widget.controller.messageBranchAt(cp.assistantMessageIndex!)
            : null;

        return RewindTimelineRow(
          key: itemKey,
          checkpoint: cp,
          compact: widget.compact,
          isFirst: isFirst,
          isLast: isLast,
          stage: stage,
          nextIsTarget: nextIsTarget,
          hasContinuationBelow: isLast && showContinuation,
          userBranch: userBranch,
          assistantBranch: assistantBranch,
          branchSwitchDisabled: _busy,
          onSwitchBranch: (entryId) => unawaited(_handleSwitchBranch(entryId)),
          formattedTime: _formatTime(cp.userMessage.createdAt),
          assistantText: assistantText,
          onTap: () => _handleCardTap(cpIndex, checkpoints),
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
