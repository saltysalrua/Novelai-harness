import 'package:flutter/material.dart';

import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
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

  const AgentProcessTimeline({
    super.key,
    required this.anchorMessageId,
    required this.steps,
    required this.hasBody,
    this.isActiveTurn = false,
    this.forceExpanded = false,
    this.liveThoughts = '',
  });

  @override
  State<AgentProcessTimeline> createState() => _AgentProcessTimelineState();
}

class _AgentProcessTimelineState extends State<AgentProcessTimeline> {
  late bool _expanded;
  bool _animateNext = true;

  @override
  void initState() {
    super.initState();
    _expanded = !widget.hasBody || widget.isActiveTurn;
  }

  @override
  void didUpdateWidget(covariant AgentProcessTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.forceExpanded != widget.forceExpanded) {
      _animateNext = false;
    }
    if (!oldWidget.hasBody && widget.hasBody && !widget.isActiveTurn) {
      _animateNext = true;
      _expanded = false;
    }
  }

  String _buildSummaryLabel(
    AppLocalizations l10n,
    List<AgentToolStep> toolSteps,
    List<AgentThoughtStep> thoughtSteps,
    String liveThoughts,
  ) {
    if (widget.isActiveTurn) {
      final running = toolSteps.cast<AgentToolStep?>().lastWhere(
        (step) => step!.result == null,
        orElse: () => null,
      );
      if (running != null) {
        final meta = describeToolStep(running.call, null, l10n);
        return l10n.chatTimelineRunningStep(meta.title);
      }
      if (liveThoughts.isNotEmpty) {
        final line = firstCleanProcessLine(liveThoughts);
        if (line.isNotEmpty) return line;
        return l10n.chatThinkingProgress;
      }
      return l10n.chatConceiving;
    }

    if (toolSteps.isNotEmpty) {
      final errorCount = toolSteps
          .where((s) => s.result?.isError ?? false)
          .length;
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final effectiveExpanded = _expanded || widget.forceExpanded;
    final toolSteps = widget.steps.whereType<AgentToolStep>().toList();
    final thoughtSteps = widget.steps.whereType<AgentThoughtStep>().toList();
    final hasPendingTool = toolSteps.any((s) => s.result == null);
    final errorCount = toolSteps
        .where((s) => s.result?.isError ?? false)
        .length;
    final isRunning =
        widget.isActiveTurn && (hasPendingTool || !widget.hasBody);
    final liveThoughtsCleaned = sanitizeThoughtParagraphs(widget.liveThoughts);
    final hasLiveThoughts = liveThoughtsCleaned.isNotEmpty;
    final summaryText = _buildSummaryLabel(
      l10n,
      toolSteps,
      thoughtSteps,
      widget.liveThoughts,
    );
    final shimmerHeader = isRunning && !effectiveExpanded;
    final hasError = !isRunning && errorCount > 0;
    final showFooter = toolSteps.isNotEmpty || isRunning;
    final runningLabel = hasPendingTool
        ? l10n.chatTimelineFooterRunning
        : (hasLiveThoughts ? l10n.chatThinkingProgress : l10n.chatConceiving);

    final headerTextStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
      color: hasError ? colors.error : colors.textSecondary,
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
      header: SelectionContainer.disabled(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (shimmerHeader) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: Center(
                  child: AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.orbit,
                    rounded: true,
                    dotSize: 1.9,
                    gap: 1.4,
                    baseColor: colors.primary.withValues(
                      alpha: AppOpacity.borderSubtle,
                    ),
                    activeColor: colors.primary,
                  ),
                ),
              ),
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
      ),
      bodyBuilder: (context) {
        final railColor = colors.borderDefault.withValues(alpha: 0.8);
        final visibleEntries = <(int, AgentProcessStep)>[
          for (var i = 0; i < widget.steps.length; i++)
            if (widget.steps[i] is! AgentThoughtStep ||
                sanitizeThoughtParagraphs(
                  (widget.steps[i] as AgentThoughtStep).text,
                ).isNotEmpty)
              (i, widget.steps[i]),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var idx = 0; idx < visibleEntries.length; idx++)
              _TimelineRailItem(
                // Key 必须挂在 Column 的直接子级上，前插思考步骤或追加工具时才能保活各节点折叠态
                key: _stepKey(visibleEntries[idx].$2, visibleEntries[idx].$1),
                railColor: railColor,
                isFirst: idx == 0,
                hasNext:
                    idx < visibleEntries.length - 1 ||
                    hasLiveThoughts ||
                    showFooter,
                hasIconNode: visibleEntries[idx].$2 is AgentToolStep,
                child: _buildStepNode(context, visibleEntries[idx].$2),
              ),
            if (hasLiveThoughts)
              _TimelineRailItem(
                key: const ValueKey('timeline_live_thoughts'),
                railColor: railColor,
                isFirst: visibleEntries.isEmpty,
                hasNext: showFooter,
                hasIconNode: false,
                child: _TimelineThoughtNode(
                  text: widget.liveThoughts,
                  forceFullText: widget.forceExpanded,
                ),
              ),
            if (showFooter)
              _TimelineRailItem(
                key: const ValueKey('timeline_footer'),
                railColor: railColor,
                isFirst: visibleEntries.isEmpty && !hasLiveThoughts,
                hasNext: false,
                hasIconNode: true,
                child: _TimelineFooterNode(
                  isRunning: isRunning,
                  runningLabel: runningLabel,
                  errorCount: errorCount,
                ),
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

/// 时间线内的思考节点：内容与工具标题统一左起 x = 28.0，由外层 `_TimelineRailItem` 统一绘制连续竖线
class _TimelineThoughtNode extends StatefulWidget {
  final String text;
  final bool forceFullText;

  const _TimelineThoughtNode({required this.text, this.forceFullText = false});

  @override
  State<_TimelineThoughtNode> createState() => _TimelineThoughtNodeState();
}

class _TimelineThoughtNodeState extends State<_TimelineThoughtNode> {
  static const int _collapseCharThreshold = 420;
  static const int _collapsedMaxLines = 6;
  bool _showAll = false;
  late String _cleanedText;
  late int _lineCount;

  @override
  void initState() {
    super.initState();
    _recomputeTextCache();
  }

  @override
  void didUpdateWidget(covariant _TimelineThoughtNode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _recomputeTextCache();
    }
  }

  void _recomputeTextCache() {
    _cleanedText = sanitizeThoughtParagraphs(widget.text);
    _lineCount = _cleanedText.isEmpty
        ? 0
        : '\n'.allMatches(_cleanedText).length + 1;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final cleaned = _cleanedText;
    if (cleaned.isEmpty) return const SizedBox.shrink();

    final needsTruncate =
        !widget.forceFullText &&
        !_showAll &&
        (cleaned.length > _collapseCharThreshold ||
            _lineCount > _collapsedMaxLines);

    return Padding(
      padding: const EdgeInsets.only(left: kChatTimelineContentIndent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            cleaned,
            maxLines: needsTruncate ? _collapsedMaxLines : null,
            style: TextStyle(
              fontSize: 13,
              color: colors.textSecondary,
              height: 1.6,
            ),
          ),
          if (needsTruncate)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: AppTactileSurface(
                tier: AppTactileTier.micro,
                onTap: () => setState(() => _showAll = true),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                hoverColor: colors.mutedBackground.withValues(
                  alpha: AppOpacity.mutedHover,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xs,
                ),
                semanticLabel: l10n.chatTimelineShowFullReasoning,
                semanticButton: true,
                child: Text(
                  l10n.chatTimelineShowFullReasoning,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ),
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
        child: isRunning
            ? SizedBox(
                width: 14,
                height: 14,
                child: Center(
                  child: AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.orbit,
                    rounded: true,
                    dotSize: 1.9,
                    gap: 1.4,
                    baseColor: colors.primary.withValues(
                      alpha: AppOpacity.borderSubtle,
                    ),
                    activeColor: colors.primary,
                  ),
                ),
              )
            : Icon(
                hasError
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_outline_rounded,
                size: 16,
                color: hasError ? colors.error : colors.textMuted,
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
