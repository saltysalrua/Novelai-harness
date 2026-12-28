part of '../agent_chat_messages.dart';

/// 流式输出占位: 角色头 + 实时思考块 + 推理预览 + 正文 Markdown + 矩阵点进度指示
class StreamingMessageBubble extends StatelessWidget {
  final String thoughts;
  final String content;

  /// 思考块全局展开开关 (Ctrl+O)，开启时流式思考不截断行数
  final bool thinkingExpanded;

  /// 自动重试提示 (瞬态错误退避等待期间显示，null 则不渲染)
  final String? notice;

  /// 跳过退避等待并立即重试的回调（可选）
  final VoidCallback? onSkipRetryDelay;

  /// 上游是否已剥离回复标记（流式控制器透传时为 true，避免每 40ms 重复扫描全量文本）
  final bool alreadyStripped;

  const StreamingMessageBubble({
    super.key,
    required this.thoughts,
    required this.content,
    this.thinkingExpanded = false,
    this.notice,
    this.onSkipRetryDelay,
    this.alreadyStripped = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    // 展示层兜底：非预剥离调用方仅在此处剥离一次并透传给子组件
    final visibleContent = alreadyStripped
        ? content
        : ReplyMarker.strip(content);
    final visibleThoughts = alreadyStripped
        ? thoughts
        : ReplyMarker.strip(thoughts);
    final hasNotice = notice != null && notice!.isNotEmpty;
    final isThinkingActive =
        visibleThoughts.isNotEmpty && visibleContent.isEmpty && !hasNotice;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasNotice)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: SelectionContainer.disabled(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppThinkingStatus(
                      status: notice!,
                      enableBlur: false,
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                      baseColor: colors.textMuted,
                      highlightColor: colors.textPrimary,
                    ),
                    if (onSkipRetryDelay != null)
                      AppActionButton(
                        key: const ValueKey('chat_streaming_retry_now_button'),
                        icon: Icons.bolt_rounded,
                        label: l10n?.chatRetryNowButton ?? '立即重试',
                        variant: AppActionButtonVariant.outlined,
                        height: 24,
                        radius: AppRadius.pill,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                        onPressed: onSkipRetryDelay,
                      ),
                  ],
                ),
              ),
            ),
          if (visibleThoughts.isNotEmpty)
            ThinkingBlock(
              thoughts: visibleThoughts,
              forceExpanded: thinkingExpanded,
              isThinking: isThinkingActive,
              alreadyStripped: true,
            ),
          if (isThinkingActive && !thinkingExpanded)
            SelectionContainer.disabled(
              child: _ReasoningStreamPreview(thoughts: visibleThoughts),
            ),
          if (visibleContent.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                top: visibleThoughts.isNotEmpty ? 12 : 0,
              ),
              child: AgentMarkdownBody(data: visibleContent, isStreaming: true),
            ),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: visibleContent.isEmpty && !hasNotice
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppMatrixDotLoader(
                        variant: AppMatrixDotVariant.scan,
                        rounded: true,
                        dotSize: 2.2,
                        gap: 1.8,
                        baseColor: colors.primary.withValues(alpha: 0.25),
                        activeColor: colors.primary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: SelectionContainer.disabled(
                          child: AppThinkingStatus(
                            status: isThinkingActive
                                ? (l10n?.chatThinkingProgress ?? '正在思考...')
                                : (l10n?.chatConceiving ?? '构思中...'),
                            enableBlur: false,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textMuted,
                            ),
                            baseColor: colors.textMuted,
                            highlightColor: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  )
                : AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.scan,
                    rounded: true,
                    dotSize: 2.2,
                    gap: 1.8,
                    baseColor: colors.primary.withValues(alpha: 0.25),
                    activeColor: colors.primary,
                  ),
          ),
        ],
      ),
    );
  }
}

typedef _ReasoningTail = ({
  bool hasTwoLines,
  int currentLineStart,
  String previousLine,
  String currentLine,
});

/// 供单测直接验证推理尾段逆向扫描结果
@visibleForTesting
({
  bool hasTwoLines,
  int currentLineStart,
  String previousLine,
  String currentLine,
})
extractReasoningTailForTest(String raw) =>
    _ReasoningStreamPreviewState._extractTail(raw);

/// 折叠流式推理的 2 行实时尾段预览：
/// - 同行逐字/逐 token 追加时原地平滑更新，不重播切换动画；
/// - 仅在换行推进且距上次切换超过冷却期时，执行单向上滑推进，兼顾分段摘要与逐字流式推理。
class _ReasoningStreamPreview extends StatefulWidget {
  final String thoughts;

  const _ReasoningStreamPreview({required this.thoughts});

  @override
  State<_ReasoningStreamPreview> createState() =>
      _ReasoningStreamPreviewState();
}

class _ReasoningStreamPreviewState extends State<_ReasoningStreamPreview> {
  static const Duration _swapCooldown = Duration(milliseconds: 320);

  late _ReasoningTail _tail;
  int _switchEpoch = 0;
  DateTime? _lastSwapAt;

  @override
  void initState() {
    super.initState();
    _tail = _extractTail(widget.thoughts);
    if (_tail.hasTwoLines) {
      _lastSwapAt = DateTime.now();
    }
  }

  @override
  void didUpdateWidget(covariant _ReasoningStreamPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.thoughts == widget.thoughts) return;

    final prevTail = _tail;
    final nextTail = _extractTail(widget.thoughts);
    _tail = nextTail;

    if (!nextTail.hasTwoLines) {
      _switchEpoch = 0;
      _lastSwapAt = null;
      return;
    }

    final now = DateTime.now();
    if (!prevTail.hasTwoLines) {
      _lastSwapAt = now;
      return;
    }

    if (nextTail.currentLineStart < prevTail.currentLineStart) {
      _switchEpoch++;
      _lastSwapAt = now;
      return;
    }

    if (nextTail.currentLineStart > prevTail.currentLineStart) {
      final elapsed = _lastSwapAt == null
          ? _swapCooldown
          : now.difference(_lastSwapAt!);
      if (elapsed >= _swapCooldown) {
        _switchEpoch++;
        _lastSwapAt = now;
      }
    }
  }

  static bool _isLineWhitespace(int codeUnit) =>
      codeUnit <= 0x20 || codeUnit == 0x00A0 || codeUnit == 0x3000;

  /// 从末尾反向扫描，找到最后 2 条非空行立即停止，避免每 40ms 从头扫描整段思考缓冲。
  static _ReasoningTail _extractTail(String raw) {
    if (raw.isEmpty) {
      return const (
        hasTwoLines: false,
        currentLineStart: -1,
        previousLine: '',
        currentLine: '',
      );
    }

    var currStart = -1;
    var currEnd = -1;
    var prevStart = -1;
    var prevEnd = -1;

    var segmentEnd = raw.length;
    while (segmentEnd >= 0) {
      final nl = segmentEnd > 0 ? raw.lastIndexOf('\n', segmentEnd - 1) : -1;
      final lineStart = nl + 1;

      var s = lineStart;
      var e = segmentEnd;
      while (s < e && _isLineWhitespace(raw.codeUnitAt(s))) {
        s++;
      }
      while (e > s && _isLineWhitespace(raw.codeUnitAt(e - 1))) {
        e--;
      }

      if (s < e) {
        if (currStart < 0) {
          currStart = s;
          currEnd = e;
        } else {
          prevStart = s;
          prevEnd = e;
          break;
        }
      }

      if (nl < 0) break;
      segmentEnd = nl;
    }

    if (prevStart < 0) {
      return const (
        hasTwoLines: false,
        currentLineStart: -1,
        previousLine: '',
        currentLine: '',
      );
    }
    return (
      hasTwoLines: true,
      currentLineStart: currStart,
      previousLine: raw.substring(prevStart, prevEnd),
      currentLine: raw.substring(currStart, currEnd),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_tail.hasTwoLines) return const SizedBox.shrink();
    final colors = context.colors;
    final lineStyle = TextStyle(
      fontSize: 12.5,
      height: 1.55,
      color: colors.textMuted.withValues(alpha: 0.88),
    );
    final prevClean = sanitizeProcessLine(_tail.previousLine);
    final currClean = sanitizeProcessLine(_tail.currentLine);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        0,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xsSm,
      ),
      child: Container(
        margin: const EdgeInsets.only(left: 8.5),
        padding: const EdgeInsets.only(left: kChatTimelineContentIndent - 9.5),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: colors.borderDefault.withValues(alpha: 0.85),
              width: 1.0,
            ),
          ),
        ),
        child: ClipRect(
          child: AppTextSwap.custom(
            swapKey: _switchEpoch,
            duration: AppMotionDurations.quick,
            alignment: Alignment.topLeft,
            distance: AppMotionDistances.small,
            enableBlur: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (prevClean.isNotEmpty)
                  Text(
                    prevClean,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: lineStyle,
                  ),
                if (currClean.isNotEmpty)
                  Text(
                    currClean,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: lineStyle,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
