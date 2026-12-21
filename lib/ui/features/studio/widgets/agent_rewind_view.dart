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
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_session_controller.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat_checkpoints.dart';

enum _CheckpointStage { kept, target, discarded }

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
      HapticFeedback.selectionClick();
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

  /// 移动端全出血 3-Shape 毛玻璃时间线：
  /// 顶部无底悬浮毛玻璃返回栏 + 贯穿式时间线列表 + 底部毛玻璃回溯确认操作坞。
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
                      12,
                      topReserve,
                      12,
                      bottomReserve,
                    ),
                  ),
          ),

          // 顶部柔和渐隐遮罩
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topReserve + 10,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.74, 1.0],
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

          // 顶部无底毛玻璃返回栏
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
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

          // 底部渐隐遮罩 + 毛玻璃回溯确认坞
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
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildCompactFloatingDock(
                    context,
                    checkpoints: checkpoints,
                    selectedIndex: selectedIndex,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactFloatingDock(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required int? selectedIndex,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasSelection = selectedIndex != null;
    final discardedAfter = hasSelection
        ? (checkpoints.length - 1 - selectedIndex)
        : 0;

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      radius: AppRadius.xl,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextSwap(
            text: hasSelection
                ? l10n.rewindSelectedTurn(checkpoints[selectedIndex].index)
                : l10n.rewindSelectPrompt,
            enableBlur: false,
            duration: AppMotionDurations.quick,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: hasSelection ? FontWeight.w700 : FontWeight.w500,
              color: hasSelection ? colors.primary : colors.textMuted,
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
              style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              AppActionButton(
                label: l10n.rewindCancelButton,
                variant: AppActionButtonVariant.outlined,
                height: 38,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onPressed: _confirming ? null : widget.onBack,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppActionButton(
                  icon: Icons.history_rounded,
                  label: l10n.rewindConfirmButton,
                  variant: AppActionButtonVariant.primary,
                  height: 38,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  isLoading: _confirming,
                  onPressed: hasSelection && !_confirming
                      ? () => _confirmRewind(checkpoints)
                      : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 桌面端卡片形态：无冗余顶部静态说明条，真实时间线 + 动态影响摘要底栏。
  Widget _buildDesktopLayout(
    BuildContext context, {
    required List<ChatCheckpoint> checkpoints,
    required int? selectedIndex,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasSelection = selectedIndex != null;
    final discardedAfter = hasSelection
        ? (checkpoints.length - 1 - selectedIndex)
        : 0;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: colors.cardBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部导航栏
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.borderSubtle)),
            ),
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
                const SizedBox(width: 4),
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
                      if (checkpoints.isNotEmpty) ...[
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

          // 时间线列表 / 空态
          Expanded(
            child: checkpoints.isEmpty
                ? _buildEmptyState(l10n)
                : _buildTimelineList(
                    context,
                    checkpoints: checkpoints,
                    selectedIndex: selectedIndex,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  ),
          ),

          // 底部操作栏
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              border: Border(top: BorderSide(color: colors.borderSubtle)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasSelection || checkpoints.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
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
                      padding: const EdgeInsets.symmetric(horizontal: 12),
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
            ? _CheckpointStage.kept
            : (index < selectedIndex
                  ? _CheckpointStage.kept
                  : (index == selectedIndex
                        ? _CheckpointStage.target
                        : _CheckpointStage.discarded));
        final nextIsTarget =
            selectedIndex != null && index + 1 == selectedIndex;
        final itemKey = _itemKeys.putIfAbsent(index, GlobalKey.new);

        return _RewindTimelineRow(
          key: itemKey,
          checkpoint: cp,
          compact: widget.compact,
          isFirst: isFirst,
          isLast: isLast,
          stage: stage,
          nextIsTarget: nextIsTarget,
          formattedTime: _formatTime(cp.userMessage.createdAt),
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

/// 单条时间线轮次行：左侧自绘连续轨道节点 + 右侧柔底卡片，直观区分「保留 / 回溯目标 / 将撤回」三态。
class _RewindTimelineRow extends StatefulWidget {
  final ChatCheckpoint checkpoint;
  final bool compact;
  final bool isFirst;
  final bool isLast;
  final _CheckpointStage stage;
  final bool nextIsTarget;
  final String formattedTime;
  final VoidCallback onTap;

  const _RewindTimelineRow({
    super.key,
    required this.checkpoint,
    required this.compact,
    required this.isFirst,
    required this.isLast,
    required this.stage,
    required this.nextIsTarget,
    required this.formattedTime,
    required this.onTap,
  });

  @override
  State<_RewindTimelineRow> createState() => _RewindTimelineRowState();
}

class _RewindTimelineRowState extends State<_RewindTimelineRow> {
  bool _hovered = false;

  String _toolSummary(AppLocalizations l10n) {
    final tools = widget.checkpoint.toolMessages;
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
    final isSelected = widget.stage == _CheckpointStage.target;
    final isDiscarded = widget.stage == _CheckpointStage.discarded;
    final cp = widget.checkpoint;
    final userText = cp.userMessage.content.trim();
    final imageCount = cp.userMessage.images.length;
    final assistantRaw = cp.assistantMessage?.content ?? '';
    final assistantText = assistantRaw.isEmpty
        ? ''
        : ReplyMarker.strip(assistantRaw).trim();

    final bgColor = isSelected
        ? colors.primaryTint.withValues(alpha: 0.45)
        : (_hovered
              ? colors.mutedBackground.withValues(alpha: 0.72)
              : colors.elevatedBackground);
    final borderColor = isSelected
        ? colors.primary.withValues(alpha: 0.65)
        : (_hovered ? colors.borderDefault : colors.borderSubtle);
    final radius = widget.compact ? AppRadius.lg : AppRadius.md;

    return Stack(
      children: [
        // 左侧时间线轨道（无需 IntrinsicHeight，零布局抖动）
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 22,
          child: CustomPaint(
            painter: _TimelineRailPainter(
              isFirst: widget.isFirst,
              isLast: widget.isLast,
              stage: widget.stage,
              nextIsTarget: widget.nextIsTarget,
              primaryColor: colors.primary,
              borderColor: colors.borderHover.withValues(alpha: 0.55),
              mutedNodeColor: colors.textMuted.withValues(alpha: 0.55),
              discardColor: colors.error.withValues(alpha: 0.50),
              nodeCenterY: widget.compact ? 21.0 : 19.0,
            ),
          ),
        ),

        // 右侧轮次卡片
        Padding(
          padding: EdgeInsets.only(left: 24, bottom: widget.isLast ? 0 : 8),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: AnimatedOpacity(
              duration: duration,
              curve: AppMotionCurves.smoothOut,
              opacity: isDiscarded ? 0.48 : 1.0,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(radius),
                  child: AnimatedContainer(
                    duration: duration,
                    curve: AppMotionCurves.smoothOut,
                    padding: EdgeInsets.all(widget.compact ? 12 : 10),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(radius),
                      border: Border.all(
                        color: borderColor,
                        width: isSelected ? 1.2 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 头部：轮次编号 + 最新标记 + 时间
                        Row(
                          children: [
                            AppBadge.pill(
                              label: '#${cp.index}',
                              variant: isSelected
                                  ? AppBadgeVariant.primary
                                  : AppBadgeVariant.neutral,
                              customBackgroundColor: isSelected
                                  ? colors.primary
                                  : colors.cardBackground,
                              customForegroundColor: isSelected
                                  ? colors.onPrimary
                                  : null,
                              fontSize: 10.5,
                            ),
                            if (widget.isLast) ...[
                              const SizedBox(width: 6),
                              Text(
                                l10n.rewindLatestBadge,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: colors.success,
                                ),
                              ),
                            ],
                            const Spacer(),
                            if (widget.formattedTime.isNotEmpty)
                              Text(
                                widget.formattedTime,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: colors.textMuted,
                                ),
                              ),
                          ],
                        ),

                        // 用户输入文本（若存在）
                        if (userText.isNotEmpty) ...[
                          const SizedBox(height: 7),
                          Text(
                            userText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: widget.compact ? 13 : 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                              height: 1.38,
                            ),
                          ),
                        ],

                        // 用户图片附件标记（纯发图轮次不再留空）
                        if (imageCount > 0) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.cardBackground,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border: Border.all(color: colors.borderSubtle),
                            ),
                            child: AppIconLabel(
                              leading: Icon(
                                Icons.image_outlined,
                                size: 12,
                                color: colors.primary,
                              ),
                              label: l10n.rewindImageAttachments(imageCount),
                              gap: 4,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ],

                        // 助手回复摘要（已剥离内部 ReplyMarker）
                        if (assistantText.isNotEmpty) ...[
                          const SizedBox(height: 7),
                          Container(
                            padding: const EdgeInsets.only(left: 8),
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
                              assistantText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: widget.compact ? 12 : 11.5,
                                color: colors.textSecondary,
                                height: 1.38,
                              ),
                            ),
                          ),
                        ],

                        // 工具调用单行折叠摘要（彻底避免多工具徽章炸裂）
                        if (cp.toolMessages.isNotEmpty) ...[
                          const SizedBox(height: 7),
                          AppIconLabel(
                            leading: Icon(
                              Icons.build_outlined,
                              size: 11.5,
                              color: colors.textMuted,
                            ),
                            label: _toolSummary(l10n),
                            gap: 4,
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 时间线左轨自绘器：连接上下轮次、渲染高亮目标光晕及下游撤回虚线。
class _TimelineRailPainter extends CustomPainter {
  final bool isFirst;
  final bool isLast;
  final _CheckpointStage stage;
  final bool nextIsTarget;
  final Color primaryColor;
  final Color borderColor;
  final Color mutedNodeColor;
  final Color discardColor;
  final double nodeCenterY;

  const _TimelineRailPainter({
    required this.isFirst,
    required this.isLast,
    required this.stage,
    required this.nextIsTarget,
    required this.primaryColor,
    required this.borderColor,
    required this.mutedNodeColor,
    required this.discardColor,
    required this.nodeCenterY,
  });

  void _drawDashedLine(
    Canvas canvas,
    double x,
    double startY,
    double endY,
    Paint paint,
  ) {
    const dash = 3.5;
    const gap = 3.0;
    var y = startY;
    while (y < endY) {
      final segEnd = (y + dash).clamp(startY, endY).toDouble();
      canvas.drawLine(Offset(x, y), Offset(x, segEnd), paint);
      y += dash + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = nodeCenterY.clamp(8.0, size.height - 8.0).toDouble();
    final nodeRadius = stage == _CheckpointStage.target ? 4.2 : 3.2;
    final gapFromNode = nodeRadius + 3.5;

    // 1. 上半段连线
    if (!isFirst && cy - gapFromNode > 0) {
      final topPaint = Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = switch (stage) {
          _CheckpointStage.kept => borderColor,
          _CheckpointStage.target => primaryColor.withValues(alpha: 0.65),
          _CheckpointStage.discarded => discardColor,
        };
      if (stage == _CheckpointStage.discarded) {
        _drawDashedLine(canvas, cx, 0, cy - gapFromNode, topPaint);
      } else {
        canvas.drawLine(Offset(cx, 0), Offset(cx, cy - gapFromNode), topPaint);
      }
    }

    // 2. 下半段连线
    if (!isLast && cy + gapFromNode < size.height) {
      final isCutBelow =
          stage == _CheckpointStage.target ||
          stage == _CheckpointStage.discarded;
      final bottomPaint = Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = isCutBelow
            ? discardColor
            : (nextIsTarget
                  ? primaryColor.withValues(alpha: 0.65)
                  : borderColor);
      if (isCutBelow) {
        _drawDashedLine(canvas, cx, cy + gapFromNode, size.height, bottomPaint);
      } else {
        canvas.drawLine(
          Offset(cx, cy + gapFromNode),
          Offset(cx, size.height),
          bottomPaint,
        );
      }
    }

    // 3. 节点圆点
    switch (stage) {
      case _CheckpointStage.kept:
        canvas.drawCircle(
          Offset(cx, cy),
          nodeRadius,
          Paint()..color = mutedNodeColor,
        );
      case _CheckpointStage.target:
        canvas.drawCircle(
          Offset(cx, cy),
          8.0,
          Paint()..color = primaryColor.withValues(alpha: 0.16),
        );
        canvas.drawCircle(
          Offset(cx, cy),
          nodeRadius,
          Paint()..color = primaryColor,
        );
      case _CheckpointStage.discarded:
        canvas.drawCircle(
          Offset(cx, cy),
          nodeRadius,
          Paint()
            ..color = discardColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineRailPainter oldDelegate) =>
      isFirst != oldDelegate.isFirst ||
      isLast != oldDelegate.isLast ||
      stage != oldDelegate.stage ||
      nextIsTarget != oldDelegate.nextIsTarget ||
      primaryColor != oldDelegate.primaryColor ||
      borderColor != oldDelegate.borderColor ||
      mutedNodeColor != oldDelegate.mutedNodeColor ||
      discardColor != oldDelegate.discardColor ||
      nodeCenterY != oldDelegate.nodeCenterY;
}
