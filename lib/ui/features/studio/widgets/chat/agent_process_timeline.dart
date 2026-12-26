import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/tool_call_blocks.dart';

/// Gemini 风格整轮可折叠过程时间线：
/// - 有最终正文时默认折叠为一行清爽摘要 (`<摘要> ›`)；
/// - 尚无正文（运行中或纯工具轮次）时默认展开，点击顶部依然可随时收起；
/// - 展开后呈现共轴纵向时间线：左侧细竖线引导的思考段 + 单色细线图标工具节点 + 底部完成态。
class AgentProcessTimeline extends StatefulWidget {
  final String anchorMessageId;
  final List<AgentProcessStep> steps;
  final bool hasBody;
  final bool isActiveTurn;
  final bool forceExpanded;

  const AgentProcessTimeline({
    super.key,
    required this.anchorMessageId,
    required this.steps,
    required this.hasBody,
    this.isActiveTurn = false,
    this.forceExpanded = false,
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
    // 有正文回复的完成轮次默认收起成一行；纯过程/执行中轮次默认展开方便实时查看
    _expanded = !widget.hasBody || widget.isActiveTurn;
  }

  @override
  void didUpdateWidget(covariant AgentProcessTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.forceExpanded != widget.forceExpanded) {
      // Ctrl+O 全局切换会同步触发视口锚点补偿，必须无动画即时生效避免漂移
      _animateNext = false;
    }
    if (!oldWidget.hasBody && widget.hasBody && !widget.isActiveTurn) {
      // 从无正文过程步演进为带正文的最终回复时，自动轻柔收起
      _animateNext = true;
      _expanded = false;
    }
  }

  String _buildSummaryLabel(BuildContext context, bool isZh) {
    final toolSteps = widget.steps.whereType<AgentToolStep>().toList();
    final thoughtSteps = widget.steps.whereType<AgentThoughtStep>().toList();

    if (widget.isActiveTurn) {
      final running = toolSteps.cast<AgentToolStep?>().lastWhere(
        (step) => step!.result == null,
        orElse: () => null,
      );
      if (running != null) {
        final meta = describeToolStep(running.call, null, isZh);
        return isZh ? '正在${meta.title}...' : '${meta.title}...';
      }
    }

    if (toolSteps.isNotEmpty) {
      final errorCount = toolSteps
          .where((s) => s.result?.isError ?? false)
          .length;
      final lastTool = toolSteps.last;
      final lastMeta = describeToolStep(lastTool.call, lastTool.result, isZh);

      if (errorCount > 0) {
        return isZh
            ? '已执行 ${toolSteps.length} 项操作（$errorCount 项异常）'
            : 'Ran ${toolSteps.length} actions ($errorCount failed)';
      }
      if (toolSteps.length == 1) {
        return isZh
            ? '已完成 · ${lastMeta.title}'
            : 'Completed · ${lastMeta.title}';
      }
      return isZh
          ? '已执行 ${toolSteps.length} 项操作 · ${lastMeta.title}'
          : 'Ran ${toolSteps.length} actions · ${lastMeta.title}';
    }

    if (thoughtSteps.isNotEmpty) {
      for (final step in thoughtSteps) {
        final line = firstCleanProcessLine(step.text);
        if (line.isNotEmpty) return line;
      }
    }

    return context.maybeL10n?.chatThinkingProcess ??
        (isZh ? '思考过程' : 'Thinking');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final effectiveExpanded = _expanded || widget.forceExpanded;
    final summaryText = _buildSummaryLabel(context, isZh);
    final shimmerHeader = widget.isActiveTurn && !effectiveExpanded;

    return CollapsibleTile(
      key: ValueKey('agent_process_timeline_${widget.anchorMessageId}'),
      margin: EdgeInsets.zero,
      borderRadius: AppRadius.md,
      inlineChevron: true,
      rotateChevronRightToDown: true,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: 2,
        vertical: AppSpacing.xs,
      ),
      bodyPadding: const EdgeInsets.only(top: 10, bottom: 2),
      isExpanded: effectiveExpanded,
      animate: _animateNext,
      onToggle: () => setState(() {
        _animateNext = true;
        _expanded = !_expanded;
      }),
      header: SelectionContainer.disabled(
        child: Row(
          mainAxisSize: MainAxisSize.min,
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
                    baseColor: colors.primary.withValues(alpha: 0.25),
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
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    )
                  : Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                        color: colors.textSecondary,
                      ),
                    ),
            ),
          ],
        ),
      ),
      bodyBuilder: (context) {
        final toolSteps = widget.steps.whereType<AgentToolStep>().toList();
        final hasPendingTool = toolSteps.any((s) => s.result == null);
        final errorCount = toolSteps
            .where((s) => s.result?.isError ?? false)
            .length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < widget.steps.length; i++)
              Padding(
                // Key 必须挂在 Column 的直接子级 Padding 上，前插思考步骤或追加工具时才能保活各节点折叠态
                key: _stepKey(widget.steps[i], i),
                padding: EdgeInsets.only(
                  bottom: i == widget.steps.length - 1 ? 0 : 10,
                ),
                child: _buildStepNode(context, widget.steps[i]),
              ),
            if (toolSteps.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: _TimelineFooterNode(
                  isRunning: widget.isActiveTurn && hasPendingTool,
                  errorCount: errorCount,
                  isZh: isZh,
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
      // 协议 ID 在旧历史中可能重复或为空，消息 + 原始 ID + 调用下标保证唯一且保活折叠态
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

/// 时间线内的思考节点：严格与工具图标共轴 (x = 9.0) 的 1px 细竖线 + 清洗后的自然段落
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
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final cleaned = _cleanedText;
    if (cleaned.isEmpty) return const SizedBox.shrink();

    final needsTruncate =
        !widget.forceFullText &&
        !_showAll &&
        (cleaned.length > _collapseCharThreshold ||
            _lineCount > _collapsedMaxLines);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(left: 8.5, top: 2, bottom: 2),
      padding: const EdgeInsets.only(left: kChatTimelineContentIndent - 9.5),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: colors.borderDefault.withValues(alpha: 0.85),
            width: 1.0,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            cleaned,
            maxLines: needsTruncate ? _collapsedMaxLines : null,
            style: TextStyle(
              fontSize: 13,
              color: colors.textSecondary,
              height: 1.65,
            ),
          ),
          if (needsTruncate)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AppTactileSurface(
                tier: AppTactileTier.micro,
                onTap: () => setState(() => _showAll = true),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                hoverColor: colors.mutedBackground.withValues(alpha: 0.6),
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                semanticLabel: isZh ? '展开全部思考' : 'Show full reasoning',
                semanticButton: true,
                child: Text(
                  isZh ? '展开全部思考' : 'Show full reasoning',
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

/// 时间线底部收尾状态节点 (`⊙ 已完成` / `正在执行...` / 错误提示)
class _TimelineFooterNode extends StatelessWidget {
  final bool isRunning;
  final int errorCount;
  final bool isZh;

  const _TimelineFooterNode({
    required this.isRunning,
    required this.errorCount,
    required this.isZh,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasError = !isRunning && errorCount > 0;
    final label = isRunning
        ? (isZh ? '正在执行...' : 'Running...')
        : hasError
        ? (isZh ? '有 $errorCount 项执行异常' : '$errorCount action(s) failed')
        : (isZh ? '已完成' : 'Completed');
    final textColor = hasError ? colors.error : colors.textSecondary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: kChatTimelineTrackWidth,
          height: 20,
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
                        baseColor: colors.primary.withValues(alpha: 0.25),
                        activeColor: colors.primary,
                      ),
                    ),
                  )
                : Icon(
                    hasError
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 15,
                    color: hasError ? colors.error : colors.textMuted,
                  ),
          ),
        ),
        const SizedBox(width: kChatTimelineTrackGap),
        Flexible(
          child: SelectionContainer.disabled(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: textColor,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
