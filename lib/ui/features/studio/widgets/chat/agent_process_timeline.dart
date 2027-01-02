import 'package:flutter/material.dart';

import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/tool_call_blocks.dart';

/// Gemini 风格整轮可折叠过程时间线：
/// - 折叠态为一行左对齐清爽摘要（与正文零缩进齐平，仅运行中显示微动画）；
/// - 有正文时默认收起，纯工具或执行中默认展开；
/// - 展开后以连续 1px 左侧竖线串联思考段、工具节点与底部完成态。
class AgentProcessTimeline extends StatefulWidget {
  final String anchorMessageId;
  final List<AgentProcessStep> steps;
  final bool hasBody;
  final bool isActiveTurn;
  final bool forceExpanded;

  /// 本轮正在实时流式输出的最新思考文本（工具返回后下一轮推理阶段传入，直接接在竖线上）
  final String liveThoughts;

  /// 可选实时流式监听源（传入时仅头部摘要、实时思考尾节点与底栏随流式增量刷新，已完成工具卡不重建）
  final Listenable? streamingListenable;
  final String Function()? liveThoughtsReader;
  final bool Function()? liveHasBodyReader;
  final bool Function()? liveHasNoticeReader;
  final bool Function()? isExtentFrozen;

  const AgentProcessTimeline({
    super.key,
    required this.anchorMessageId,
    required this.steps,
    required this.hasBody,
    this.isActiveTurn = false,
    this.forceExpanded = false,
    this.liveThoughts = '',
    this.streamingListenable,
    this.liveThoughtsReader,
    this.liveHasBodyReader,
    this.liveHasNoticeReader,
    this.isExtentFrozen,
  });

  @override
  State<AgentProcessTimeline> createState() => _AgentProcessTimelineState();
}

class _AgentProcessTimelineState extends State<AgentProcessTimeline> {
  late bool _expanded;
  bool _animateNext = true;
  late List<AgentToolStep> _toolSteps;
  late List<AgentThoughtStep> _thoughtSteps;
  late bool _hasPendingTool;
  late int _errorCount;
  late List<(int, AgentProcessStep)> _visibleEntries;
  String _cachedLiveThoughts = '';
  bool _cachedLiveHasBody = false;
  bool _cachedLiveHasNotice = false;
  String _cachedLiveFirstLineSourcePrefix = '';
  String _cachedLiveFirstLine = '';

  @override
  void initState() {
    super.initState();
    _expanded = !widget.hasBody || widget.isActiveTurn;
    _syncStepsCache();
  }

  @override
  void didUpdateWidget(covariant AgentProcessTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.steps, widget.steps) ||
        oldWidget.steps.length != widget.steps.length) {
      _syncStepsCache();
    }
    if (oldWidget.forceExpanded != widget.forceExpanded) {
      _animateNext = false;
    }
    if (!oldWidget.hasBody && widget.hasBody && !widget.isActiveTurn) {
      _animateNext = true;
      _expanded = false;
    }
  }

  void _syncStepsCache() {
    final tools = <AgentToolStep>[];
    final thoughts = <AgentThoughtStep>[];
    final visible = <(int, AgentProcessStep)>[];
    var pendingTool = false;
    var errors = 0;

    for (var i = 0; i < widget.steps.length; i++) {
      final step = widget.steps[i];
      if (step is AgentToolStep) {
        tools.add(step);
        if (step.result == null) {
          pendingTool = true;
        } else if (step.result!.isError) {
          errors++;
        }
        visible.add((i, step));
      } else if (step is AgentThoughtStep) {
        thoughts.add(step);
        if (sanitizeThoughtParagraphs(step.text).isNotEmpty) {
          visible.add((i, step));
        }
      }
    }

    _toolSteps = tools;
    _thoughtSteps = thoughts;
    _hasPendingTool = pendingTool;
    _errorCount = errors;
    _visibleEntries = visible;
  }

  ({String thoughts, bool hasBody, bool hasNotice}) _readLiveState() {
    if (widget.streamingListenable == null) {
      return (
        thoughts: widget.liveThoughts,
        hasBody: widget.hasBody,
        hasNotice: false,
      );
    }
    if (widget.isExtentFrozen?.call() ?? false) {
      return (
        thoughts: _cachedLiveThoughts,
        hasBody: _cachedLiveHasBody,
        hasNotice: _cachedLiveHasNotice,
      );
    }
    _cachedLiveThoughts =
        widget.liveThoughtsReader?.call() ?? widget.liveThoughts;
    _cachedLiveHasBody = widget.liveHasBodyReader?.call() ?? widget.hasBody;
    _cachedLiveHasNotice = widget.liveHasNoticeReader?.call() ?? false;
    return (
      thoughts: _cachedLiveThoughts,
      hasBody: _cachedLiveHasBody,
      hasNotice: _cachedLiveHasNotice,
    );
  }

  String _buildSummaryLabel(
    AppLocalizations l10n,
    List<AgentToolStep> toolSteps,
    List<AgentThoughtStep> thoughtSteps,
    String liveThoughts, {
    required bool isActiveTurn,
    required int errorCount,
  }) {
    if (isActiveTurn) {
      final running = toolSteps.cast<AgentToolStep?>().lastWhere(
        (step) => step!.result == null,
        orElse: () => null,
      );
      if (running != null) {
        final meta = describeToolStep(running.call, null, l10n);
        return l10n.chatTimelineRunningStep(meta.title);
      }
      if (liveThoughts.isNotEmpty) {
        final line = _resolveLiveFirstCleanLine(liveThoughts);
        if (line.isNotEmpty) return line;
        return l10n.chatThinkingProgress;
      }
      return l10n.chatConceiving;
    }

    if (toolSteps.isNotEmpty) {
      final lastTool = toolSteps.last;
      final lastMeta = describeToolStep(lastTool.call, lastTool.result, l10n);

      if (errorCount > 0) {
        return l10n.chatTimelineActionsWithErrors(toolSteps.length, errorCount);
      }
      if (toolSteps.length == 1) {
        return l10n.chatTimelineCompletedSingle(lastMeta.title);
      }
      return l10n.chatTimelineCompletedMultiple(
        toolSteps.length,
        lastMeta.title,
      );
    }

    if (thoughtSteps.isNotEmpty) {
      for (final step in thoughtSteps) {
        final line = firstCleanProcessLine(step.text);
        if (line.isNotEmpty) return line;
      }
    }

    return l10n.chatThinkingProcess;
  }

  Widget _buildHeaderRow(
    BuildContext context, {
    required bool effectiveExpanded,
    required String liveThoughts,
    required bool liveHasBody,
    required bool liveHasNotice,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final timelineActive =
        widget.isActiveTurn && !liveHasBody && !liveHasNotice;
    final isRunning = timelineActive && (_hasPendingTool || !liveHasBody);
    final summaryText = _buildSummaryLabel(
      l10n,
      _toolSteps,
      _thoughtSteps,
      liveThoughts,
      isActiveTurn: timelineActive,
      errorCount: _errorCount,
    );
    final shimmerHeader = isRunning && !effectiveExpanded;
    final hasError = !isRunning && _errorCount > 0;
    final headerTextStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
      color: hasError ? colors.error : colors.textSecondary,
    );

    return SelectionContainer.disabled(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (shimmerHeader) ...[
            const AppMatrixDotLoader.inlineOrbit(),
            const SizedBox(width: AppSpacing.sm),
          ],
          Flexible(
            child: shimmerHeader
                ? AppShimmerText(
                    text: summaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    baseColor: colors.textSecondary,
                    highlightColor: colors.textPrimary,
                    style: headerTextStyle,
                  )
                : Text(
                    summaryText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: headerTextStyle,
                  ),
          ),
        ],
      ),
    );
  }

  String _resolveLiveFirstCleanLine(String liveThoughts) {
    if (_cachedLiveFirstLine.isNotEmpty &&
        _cachedLiveFirstLineSourcePrefix.isNotEmpty &&
        liveThoughts.startsWith(_cachedLiveFirstLineSourcePrefix)) {
      return _cachedLiveFirstLine;
    }
    var start = 0;
    final len = liveThoughts.length;
    while (start < len) {
      final nl = liveThoughts.indexOf('\n', start);
      final rawLine = liveThoughts.substring(start, nl < 0 ? len : nl);
      final line = sanitizeProcessLine(rawLine, alreadyStripped: true);
      if (line.isNotEmpty) {
        if (nl >= 0) {
          _cachedLiveFirstLineSourcePrefix = liveThoughts.substring(0, nl + 1);
          _cachedLiveFirstLine = line;
        } else {
          _cachedLiveFirstLineSourcePrefix = '';
          _cachedLiveFirstLine = '';
        }
        return line;
      }
      if (nl < 0) break;
      start = nl + 1;
    }
    _cachedLiveFirstLineSourcePrefix = '';
    _cachedLiveFirstLine = '';
    return '';
  }

  Widget _buildLiveTail(
    BuildContext context, {
    required Color railColor,
    required String liveThoughts,
    required bool liveHasBody,
    required bool liveHasNotice,
  }) {
    final l10n = context.l10n;
    final timelineActive =
        widget.isActiveTurn && !liveHasBody && !liveHasNotice;
    final isRunning = timelineActive && (_hasPendingTool || !liveHasBody);
    final hasLiveThoughts = _hasNonWhitespace(liveThoughts);
    final showFooter = _toolSteps.isNotEmpty || isRunning;
    final runningLabel = _hasPendingTool
        ? l10n.chatTimelineFooterRunning
        : (hasLiveThoughts ? l10n.chatThinkingProgress : l10n.chatConceiving);

    if (!hasLiveThoughts && !showFooter) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasLiveThoughts)
          _TimelineRailItem(
            key: const ValueKey('timeline_live_thoughts'),
            railColor: railColor,
            isFirst: _visibleEntries.isEmpty,
            hasNext: showFooter,
            hasIconNode: false,
            child: _TimelineThoughtNode(
              text: liveThoughts,
              forceFullText: widget.forceExpanded,
              isStreaming: true,
              alreadyStripped: true,
            ),
          ),
        if (showFooter)
          _TimelineRailItem(
            key: const ValueKey('timeline_footer'),
            railColor: railColor,
            isFirst: _visibleEntries.isEmpty && !hasLiveThoughts,
            hasNext: false,
            hasIconNode: true,
            child: _TimelineFooterNode(
              isRunning: isRunning,
              runningLabel: runningLabel,
              errorCount: _errorCount,
            ),
          ),
      ],
    );
  }

  static bool _hasNonWhitespace(String text) {
    for (var i = 0; i < text.length; i++) {
      final cu = text.codeUnitAt(i);
      if (cu > 0x20 && cu != 0x00A0 && cu != 0x3000) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effectiveExpanded = _expanded || widget.forceExpanded;
    final streamingListenable = widget.streamingListenable;

    final headerWidget = streamingListenable != null
        ? ListenableBuilder(
            listenable: streamingListenable,
            builder: (context, _) {
              final live = _readLiveState();
              return _buildHeaderRow(
                context,
                effectiveExpanded: effectiveExpanded,
                liveThoughts: live.thoughts,
                liveHasBody: live.hasBody,
                liveHasNotice: live.hasNotice,
              );
            },
          )
        : _buildHeaderRow(
            context,
            effectiveExpanded: effectiveExpanded,
            liveThoughts: widget.liveThoughts,
            liveHasBody: widget.hasBody,
            liveHasNotice: false,
          );

    return CollapsibleTile(
      key: ValueKey('agent_process_timeline_${widget.anchorMessageId}'),
      margin: EdgeInsets.zero,
      borderRadius: AppRadius.md,
      inlineChevron: true,
      rotateChevronRightToDown: true,
      headerPadding: const EdgeInsets.fromLTRB(
        0,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      bodyPadding: const EdgeInsets.only(
        top: AppSpacing.smMd,
        bottom: AppSpacing.xxs,
      ),
      isExpanded: effectiveExpanded,
      animate: _animateNext,
      onToggle: () => setState(() {
        _animateNext = true;
        _expanded = !_expanded;
      }),
      header: headerWidget,
      bodyBuilder: (context) {
        final railColor = colors.borderDefault.withValues(alpha: 0.8);
        final staticStepItems = <Widget>[
          for (var idx = 0; idx < _visibleEntries.length; idx++)
            _TimelineRailItem(
              // Key 必须挂在 Column 的直接子级上，前插思考步骤或追加工具时才能保活各节点折叠态
              key: _stepKey(_visibleEntries[idx].$2, _visibleEntries[idx].$1),
              railColor: railColor,
              isFirst: idx == 0,
              hasNext:
                  idx < _visibleEntries.length - 1 ||
                  _toolSteps.isNotEmpty ||
                  widget.isActiveTurn ||
                  widget.liveThoughts.trim().isNotEmpty,
              hasIconNode: _visibleEntries[idx].$2 is AgentToolStep,
              child: _buildStepNode(context, _visibleEntries[idx].$2),
            ),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...staticStepItems,
            if (streamingListenable != null)
              ListenableBuilder(
                listenable: streamingListenable,
                builder: (context, _) {
                  final live = _readLiveState();
                  return _buildLiveTail(
                    context,
                    railColor: railColor,
                    liveThoughts: live.thoughts,
                    liveHasBody: live.hasBody,
                    liveHasNotice: live.hasNotice,
                  );
                },
              )
            else
              _buildLiveTail(
                context,
                railColor: railColor,
                liveThoughts: widget.liveThoughts,
                liveHasBody: widget.hasBody,
                liveHasNotice: false,
              ),
          ],
        );
      },
    );
  }

  Key _stepKey(AgentProcessStep step, int stepIndex) {
    return switch (step) {
      AgentThoughtStep() => ValueKey(
        'thought_${step.sourceMessageId}_$stepIndex',
      ),
      AgentToolStep() => ValueKey((
        step.sourceMessageId,
        step.call.id,
        step.callIndex,
      )),
    };
  }

  Widget _buildStepNode(BuildContext context, AgentProcessStep step) {
    return switch (step) {
      AgentThoughtStep() => _TimelineThoughtNode(
        text: step.text,
        forceFullText: widget.forceExpanded,
      ),
      AgentToolStep() => ToolCallBlock(
        call: step.call,
        result: step.result,
        isActive: widget.isActiveTurn && step.result == null,
        showInlineImage: false,
      ),
    };
  }
}

/// 时间线单步垂直轨道包装器：
/// 沿左侧中心轴 (x = 9.0) 绘制连续 1px 细竖线；
/// - 纯思考段 (`hasIconNode == false`) 整段由单条竖线贯通；
/// - 图标节点 (`hasIconNode == true`) 在图标上下保留对称呼吸缝，竖线向下延伸穿过展开卡片直至下一节点。
class _TimelineRailItem extends StatelessWidget {
  final Color railColor;
  final bool isFirst;
  final bool hasNext;
  final bool hasIconNode;
  final Widget child;

  const _TimelineRailItem({
    super.key,
    required this.railColor,
    required this.isFirst,
    required this.hasNext,
    required this.hasIconNode,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final bottomGap = hasNext ? AppSpacing.smMd : 0.0;
    return Stack(
      children: [
        if (!hasIconNode)
          Positioned(
            left: kChatTimelineTrackAxisOffset,
            top: isFirst ? AppSpacing.xxs : 0,
            bottom: hasNext ? 0 : AppSpacing.xxs,
            width: 1.0,
            child: ColoredBox(color: railColor),
          )
        else ...[
          if (!isFirst)
            Positioned(
              left: kChatTimelineTrackAxisOffset,
              top: 0,
              height: AppSpacing.xxs,
              width: 1.0,
              child: ColoredBox(color: railColor),
            ),
          if (hasNext)
            Positioned(
              left: kChatTimelineTrackAxisOffset,
              top: kChatTimelineNodeBoxHeight + AppSpacing.xxs,
              bottom: 0,
              width: 1.0,
              child: ColoredBox(color: railColor),
            ),
        ],
        Padding(
          padding: EdgeInsets.only(bottom: bottomGap),
          child: child,
        ),
      ],
    );
  }
}

/// 时间线内的思考节点：内容与工具标题统一左起 x = 28.0，由外层 `_TimelineRailItem` 统一绘制连续竖线。
/// 流式期间改用 [IncrementalThoughtSanitizer] 严格 O(delta) 增量清洗并缓存已提交块为 [RepaintBoundary]，
/// 避免高 TPS 长思考链每帧重复全量正则清洗与整段 `SelectableText` 重排。
class _TimelineThoughtNode extends StatefulWidget {
  final String text;
  final bool forceFullText;
  final bool isStreaming;
  final bool alreadyStripped;

  const _TimelineThoughtNode({
    required this.text,
    this.forceFullText = false,
    this.isStreaming = false,
    this.alreadyStripped = false,
  });

  @override
  State<_TimelineThoughtNode> createState() => _TimelineThoughtNodeState();
}

class _TimelineThoughtNodeState extends State<_TimelineThoughtNode> {
  static const int _collapseCharThreshold = 420;
  static const int _collapsedMaxLines = 6;
  bool _showAll = false;

  // 非流式静态缓存
  String _staticCleanedText = '';
  int _staticLineCount = 0;

  // 流式增量缓存
  final IncrementalThoughtSanitizer _sanitizer = IncrementalThoughtSanitizer();
  final List<Widget> _cachedStreamBlocks = <Widget>[];
  Color? _cachedStreamColor;
  String _resolvedStreamText = '';
  String _collapsedStreamPreview = '';
  bool _streamExceedsCollapse = false;

  @override
  void initState() {
    super.initState();
    _syncText();
  }

  @override
  void didUpdateWidget(covariant _TimelineThoughtNode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.isStreaming != widget.isStreaming ||
        oldWidget.alreadyStripped != widget.alreadyStripped) {
      _syncText();
    }
  }

  void _syncText() {
    if (widget.isStreaming) {
      _resolvedStreamText = widget.text;
      if (_sanitizer.advance(_resolvedStreamText)) {
        _cachedStreamBlocks.clear();
        _collapsedStreamPreview = '';
        _streamExceedsCollapse = false;
      }
      _updateCollapsedStreamPreview();
      return;
    }
    _sanitizer.reset();
    _cachedStreamBlocks.clear();
    _collapsedStreamPreview = '';
    _streamExceedsCollapse = false;
    _staticCleanedText = sanitizeThoughtParagraphs(
      widget.text,
      alreadyStripped: widget.alreadyStripped,
    );
    _staticLineCount = _staticCleanedText.isEmpty
        ? 0
        : '\n'.allMatches(_staticCleanedText).length + 1;
  }

  /// 折叠预览只需前 6 行 / ~500 字符；一旦超过折叠阈值，缓存前段文本，后续流式增长 O(1) 零重排。
  void _updateCollapsedStreamPreview() {
    final committed = _sanitizer.committedBlocks;
    if (_streamExceedsCollapse && _collapsedStreamPreview.isNotEmpty) {
      return;
    }
    final buffer = StringBuffer();
    var lineCount = 0;
    for (var i = 0; i < committed.length; i++) {
      final block = committed[i];
      if (buffer.isNotEmpty) {
        final hasBlankGap = committed[i - 1].hasBlankGapAfter;
        buffer.write(hasBlankGap ? '\n\n' : '\n');
        if (hasBlankGap) lineCount += 1;
      }
      buffer.write(block.text);
      lineCount += '\n'.allMatches(block.text).length + 1;
      if (buffer.length > _collapseCharThreshold ||
          lineCount > _collapsedMaxLines) {
        _streamExceedsCollapse = true;
        _collapsedStreamPreview = buffer.toString();
        return;
      }
    }
    final tail = _sanitizer.tailText(_resolvedStreamText);
    if (tail.isNotEmpty) {
      if (buffer.isNotEmpty) {
        final hasBlankGap = committed.last.hasBlankGapAfter;
        buffer.write(hasBlankGap ? '\n\n' : '\n');
        if (hasBlankGap) lineCount += 1;
      }
      buffer.write(tail);
      lineCount += '\n'.allMatches(tail).length + 1;
    }
    _collapsedStreamPreview = buffer.toString();
    _streamExceedsCollapse =
        _collapsedStreamPreview.length > _collapseCharThreshold ||
        lineCount > _collapsedMaxLines;
  }

  Widget _buildStreamingBody(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final textColor = colors.textSecondary;
    final textStyle = TextStyle(fontSize: 13, color: textColor, height: 1.6);

    final isTruncatable = !widget.forceFullText && _streamExceedsCollapse;
    final needsTruncate = isTruncatable && !_showAll;

    if (needsTruncate) {
      if (_collapsedStreamPreview.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(left: kChatTimelineContentIndent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectionContainer.disabled(
              child: Text(
                _collapsedStreamPreview,
                maxLines: _collapsedMaxLines,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
            _buildExpandToggleButton(context, l10n),
          ],
        ),
      );
    }

    if (_cachedStreamColor != textColor) {
      _cachedStreamColor = textColor;
      _cachedStreamBlocks.clear();
    }
    final committed = _sanitizer.committedBlocks;
    while (_cachedStreamBlocks.length < committed.length) {
      final index = _cachedStreamBlocks.length;
      final blockText = committed[index].text;
      _cachedStreamBlocks.add(
        RepaintBoundary(
          key: ValueKey('stream_thought_block_$index'),
          child: Text(blockText, style: textStyle),
        ),
      );
    }
    final tail = _sanitizer.tailText(_resolvedStreamText);
    if (committed.isEmpty && tail.isEmpty) return const SizedBox.shrink();

    const double blankLineHeight = 13.0 * 1.6;
    final children = <Widget>[];
    for (var i = 0; i < committed.length; i++) {
      children.add(_cachedStreamBlocks[i]);
      final hasMore = i < committed.length - 1 || tail.isNotEmpty;
      if (hasMore && committed[i].hasBlankGapAfter) {
        children.add(const SizedBox(height: blankLineHeight));
      }
    }
    if (tail.isNotEmpty) {
      children.add(
        Text(
          tail,
          key: ValueKey('stream_thought_tail_${committed.length}'),
          style: textStyle,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: kChatTimelineContentIndent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionContainer.disabled(
            child: children.length == 1
                ? children.first
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: children,
                  ),
          ),
          if (isTruncatable) _buildExpandToggleButton(context, l10n),
        ],
      ),
    );
  }

  Widget _buildExpandToggleButton(BuildContext context, AppLocalizations l10n) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: AppTactileSurface(
        tier: AppTactileTier.micro,
        onTap: () => setState(() => _showAll = !_showAll),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        hoverColor: c.mutedBackground.withValues(alpha: AppOpacity.mutedHover),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xs,
        ),
        semanticLabel: _showAll
            ? l10n.sidebarCollapse
            : l10n.chatTimelineShowFullReasoning,
        semanticButton: true,
        child: Text(
          _showAll ? l10n.sidebarCollapse : l10n.chatTimelineShowFullReasoning,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: c.textMuted,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isStreaming) {
      return _buildStreamingBody(context);
    }

    final colors = context.colors;
    final l10n = context.l10n;
    final cleaned = _staticCleanedText;
    if (cleaned.isEmpty) return const SizedBox.shrink();

    final isTruncatable =
        !widget.forceFullText &&
        (cleaned.length > _collapseCharThreshold ||
            _staticLineCount > _collapsedMaxLines);
    final needsTruncate = isTruncatable && !_showAll;

    return Padding(
      padding: const EdgeInsets.only(left: kChatTimelineContentIndent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSize(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.fast,
            ),
            curve: AppMotionCurves.smoothOut,
            alignment: Alignment.topLeft,
            child: SelectableText(
              cleaned,
              maxLines: needsTruncate ? _collapsedMaxLines : null,
              style: TextStyle(
                fontSize: 13,
                color: colors.textSecondary,
                height: 1.6,
              ),
            ),
          ),
          if (isTruncatable) _buildExpandToggleButton(context, l10n),
        ],
      ),
    );
  }
}

/// 时间线底部状态收尾节点 (`⊙ 完成` / `正在执行...` / `正在思考...` / `处理中...` / `N 项异常`)
class _TimelineFooterNode extends StatelessWidget {
  final bool isRunning;
  final String runningLabel;
  final int errorCount;

  const _TimelineFooterNode({
    required this.isRunning,
    required this.runningLabel,
    required this.errorCount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasError = !isRunning && errorCount > 0;
    final label = isRunning
        ? runningLabel
        : (hasError
              ? l10n.chatTimelineFooterErrors(errorCount)
              : l10n.chatTimelineFooterCompleted);
    final labelStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      color: hasError ? colors.error : colors.textSecondary,
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final leadingIcon = SizedBox(
      width: kChatTimelineTrackWidth,
      height: kChatTimelineNodeBoxHeight,
      child: Center(
        child: AppIconSwap(
          child: isRunning
              ? const KeyedSubtree(
                  key: ValueKey('footer_running'),
                  child: AppMatrixDotLoader.inlineOrbit(),
                )
              : Icon(
                  hasError
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  key: ValueKey(hasError ? 'footer_error' : 'footer_done'),
                  size: 16,
                  color: hasError ? colors.error : colors.textMuted,
                ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: SelectionContainer.disabled(
        child: AppIconLabel(
          leading: leadingIcon,
          gap: kChatTimelineTrackGap,
          label: label,
          style: labelStyle,
          labelWidget: isRunning
              ? AppThinkingStatus(
                  status: label,
                  enableBlur: false,
                  style: labelStyle.copyWith(color: colors.textMuted),
                  baseColor: colors.textMuted,
                  highlightColor: colors.textPrimary,
                )
              : null,
        ),
      ),
    );
  }
}
