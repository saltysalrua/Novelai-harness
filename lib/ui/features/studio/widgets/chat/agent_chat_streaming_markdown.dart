part of '../agent_chat_messages.dart';

/// 流式输出占位: 角色头 + 实时思考块 + 推理预览 + 正文 Markdown + 矩阵点进度指示
class StreamingMessageBubble extends StatelessWidget {
  final String thoughts;
  final String content;

  /// 思考块全局展开开关 (Ctrl+O)，开启时流式思考不截断行数
  final bool thinkingExpanded;

  /// 自动重试提示 (瞬态错误退避等待期间显示，null 则不渲染)
  final String? notice;

  /// 上游是否已剥离回复标记（流式控制器透传时为 true，避免每 40ms 重复扫描全量文本）
  final bool alreadyStripped;

  const StreamingMessageBubble({
    super.key,
    required this.thoughts,
    required this.content,
    this.thinkingExpanded = false,
    this.notice,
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
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasNotice)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: SelectionContainer.disabled(
                child: AppThinkingStatus(
                  status: notice!,
                  enableBlur: false,
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                  baseColor: colors.textMuted,
                  highlightColor: colors.textPrimary,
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
            padding: const EdgeInsets.only(top: 8),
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
                      const SizedBox(width: 8),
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
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final activeKey = ValueKey<int>(_switchEpoch);
    final lineStyle = TextStyle(
      fontSize: 12.5,
      height: 1.55,
      color: colors.textMuted.withValues(alpha: 0.88),
    );
    final prevClean = sanitizeProcessLine(_tail.previousLine);
    final currClean = sanitizeProcessLine(_tail.currentLine);

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 4, 6),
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
          child: AnimatedSwitcher(
            duration: duration,
            reverseDuration: duration,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.topLeft,
              children: [...previousChildren, ?currentChild],
            ),
            transitionBuilder: (child, animation) {
              if (reduceMotion) return child;
              final isIncoming = child.key == activeKey;
              return AnimatedBuilder(
                animation: animation,
                builder: (context, innerChild) {
                  final t = AppMotionCurves.inOut
                      .transform(animation.value)
                      .clamp(0.0, 1.0);
                  final dy = isIncoming
                      ? AppMotionDistances.small * (1.0 - t)
                      : -AppMotionDistances.small * (1.0 - t);
                  return Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: innerChild,
                    ),
                  );
                },
                child: child,
              );
            },
            child: KeyedSubtree(
              key: activeKey,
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
      ),
    );
  }
}

/// 将工具参数压缩为单行摘要: key=value key2="..."
String summarizeToolArguments(Map<String, dynamic> arguments) {
  if (arguments.isEmpty) return '{}';
  return arguments.entries
      .map((e) {
        final value = jsonEncode(e.value);
        final short = value.length > 60 ? '${value.substring(0, 60)}…' : value;
        return '${e.key}=$short';
      })
      .join(' ');
}

/// Agent 对话流统一的 Markdown 渲染样式表 (主题感知: 亮暗色随当前上下文语义色取值)
MarkdownStyleSheet buildAgentMarkdownStyleSheet(BuildContext context) {
  final colors = context.colors;
  final baseColor = colors.textPrimary;
  return MarkdownStyleSheet(
    p: TextStyle(fontSize: 14, color: baseColor, height: 1.58),
    h1: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w700,
      color: baseColor,
      height: 1.4,
    ),
    h2: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: baseColor,
      height: 1.4,
    ),
    h3: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: baseColor,
      height: 1.4,
    ),
    h4: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: baseColor,
      height: 1.4,
    ),
    h5: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: baseColor,
      height: 1.4,
    ),
    h6: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: baseColor,
      height: 1.4,
    ),
    em: const TextStyle(fontStyle: FontStyle.italic),
    strong: const TextStyle(fontWeight: FontWeight.w700),
    del: const TextStyle(decoration: TextDecoration.lineThrough),
    code: TextStyle(
      fontSize: 13,
      fontFamily: 'monospace',
      fontFamilyFallback: const [AppTheme.fontFamily],
      backgroundColor: colors.mutedBackground.withValues(alpha: 0.72),
      color: colors.textPrimary,
    ),
    codeblockDecoration: BoxDecoration(
      color: colors.cardBackground,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      border: Border.all(color: colors.borderDefault),
    ),
    codeblockPadding: const EdgeInsets.all(8),
    blockquote: TextStyle(
      fontSize: 13,
      color: colors.textSecondary,
      height: 1.45,
    ),
    blockquoteDecoration: BoxDecoration(
      color: colors.cardBackground,
      border: Border(left: BorderSide(color: colors.primary, width: 3)),
      borderRadius: BorderRadius.circular(2),
    ),
    blockquotePadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    listBullet: TextStyle(fontSize: 14, color: baseColor),
    tableBody: TextStyle(fontSize: 13, color: baseColor),
    tableHead: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: baseColor,
    ),
    tableBorder: TableBorder.all(color: colors.borderDefault, width: 1),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    listIndent: 16,
    pPadding: const EdgeInsets.only(bottom: 8),
    h1Padding: const EdgeInsets.only(top: 8, bottom: 4),
    h2Padding: const EdgeInsets.only(top: 8, bottom: 4),
    h3Padding: const EdgeInsets.only(top: 6, bottom: 2),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: colors.borderDefault, width: 1)),
    ),
  );
}

/// 代码块单独横向滚动。用 [SelectableText] 而不是外层 [SelectionArea] 的普通文本，
/// 否则列表的边缘自动滚动会把又宽又矮的代码视口来回拽，行尾选不中。
class _AgentCodeBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    var text = element.textContent;
    if (text.endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    final codeStyle =
        (preferredStyle ??
                const TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  fontFamilyFallback: [AppTheme.fontFamily],
                ))
            .copyWith(
              backgroundColor: Colors.transparent,
              fontFamilyFallback: const [AppTheme.fontFamily],
            );
    return _AgentCodeBlock(text: text, style: codeStyle);
  }
}

class _AgentCodeBlock extends StatefulWidget {
  final String text;
  final TextStyle style;

  const _AgentCodeBlock({required this.text, required this.style});

  @override
  State<_AgentCodeBlock> createState() => _AgentCodeBlockState();
}

class _AgentCodeBlockState extends State<_AgentCodeBlock> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StableEdgeSelection(
      controller: _controller,
      axis: Axis.horizontal,
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        physics: const StableSelectionScrollPhysics(),
        padding: const EdgeInsets.all(8),
        child: SelectableText(
          widget.text,
          style: widget.style,
          scrollPhysics: const StableSelectionScrollPhysics(),
        ),
      ),
    );
  }
}

/// 纯 Dart 流式 Markdown 增量分块扫描器：
/// - 仅扫描 `_scanOffset` 之后到达的完整行，在闭合围栏代码块之外遇到空行且后继有内容时切分已完成块；
/// - 流式收尾时通过 [needsFullDocumentRender] 检测跨段落引用链接定义与宽松有序列表，
///   命中时回退整篇单次渲染以保证 CommonMark 语义完整，其余场景直接复用已缓存块。
class StreamingMarkdownBlockScanner {
  static final RegExp _referenceLinkDefRe = RegExp(
    r'^\s{0,3}\[[^\]\n]+\]:\s*\S',
  );
  static final RegExp _orderedListItemRe = RegExp(r'^\s{0,3}\d+[.)](?:\s|$)');

  final List<String> _committedBlocks = <String>[];
  String _committedPrefix = '';
  int _scanOffset = 0;
  int _currentBlockStart = 0;
  String? _openFenceMarker;
  String _lastScannedSource = '';
  int _tailBlockIndex = 0;
  int _totalScannedChars = 0;

  List<String> get committedBlocks => _committedBlocks;
  String get committedPrefix => _committedPrefix;
  int get currentBlockStart => _currentBlockStart;
  int get tailBlockIndex => _tailBlockIndex;

  /// 累计扫描字符数（供单测验证增量扫描严格线性 O(N)）
  @visibleForTesting
  int get totalScannedChars => _totalScannedChars;

  void reset() {
    _committedBlocks.clear();
    _committedPrefix = '';
    _scanOffset = 0;
    _currentBlockStart = 0;
    _openFenceMarker = null;
    _lastScannedSource = '';
    _tailBlockIndex = 0;
  }

  static int _trimLeftRange(String source, int start, int end) {
    var i = start;
    while (i < end) {
      final cu = source.codeUnitAt(i);
      if (cu != 0x20 && cu != 0x09 && cu != 0x0D) break;
      i++;
    }
    return i;
  }

  static bool _startsWithAt(String source, int start, int end, String pattern) {
    final patLen = pattern.length;
    if (end - start < patLen) return false;
    for (var i = 0; i < patLen; i++) {
      if (source.codeUnitAt(start + i) != pattern.codeUnitAt(i)) return false;
    }
    return true;
  }

  /// 增量扫描新增行；若因非追加改写触发了已提交块清空则返回 true。
  bool advance(String data) {
    var didReset = false;
    if (_committedPrefix.isNotEmpty && !data.startsWith(_committedPrefix)) {
      reset();
      didReset = true;
    } else if (_lastScannedSource.isNotEmpty &&
        !data.startsWith(_lastScannedSource)) {
      // 已提交前缀未变，仅未提交尾段发生改写（如 ReplyMarker.strip 去除尾部残渣）：保留已缓存块
      _scanOffset = _committedPrefix.length;
      _currentBlockStart = _committedPrefix.length;
      _openFenceMarker = null;
    }

    final len = data.length;
    while (_scanOffset < len) {
      final nl = data.indexOf('\n', _scanOffset);
      if (nl < 0) {
        // 尾行尚未换行结束，留待下一帧字符补齐后再判断（避免不完整围栏被误判）
        break;
      }
      final lineStart = _scanOffset;
      final nextLineStart = nl + 1;
      final trimmedStart = _trimLeftRange(data, lineStart, nl);

      if (_openFenceMarker == null) {
        if (_startsWithAt(data, trimmedStart, nl, '```')) {
          _openFenceMarker = '```';
        } else if (_startsWithAt(data, trimmedStart, nl, '~~~')) {
          _openFenceMarker = '~~~';
        } else if (trimmedStart >= nl) {
          if (lineStart > _currentBlockStart && nextLineStart < len) {
            final blockText = data.substring(_currentBlockStart, lineStart);
            if (blockText.trim().isNotEmpty) {
              _committedBlocks.add(blockText);
              _tailBlockIndex++;
            }
            _currentBlockStart = nextLineStart;
            _committedPrefix = data.substring(0, nextLineStart);
          } else if (lineStart == _currentBlockStart && nextLineStart < len) {
            _currentBlockStart = nextLineStart;
            _committedPrefix = data.substring(0, nextLineStart);
          } else {
            // 空行位于当前文本末尾且尚无后继文本，停在空行起点等待后继增量到达
            break;
          }
        }
      } else if (_startsWithAt(data, trimmedStart, nl, _openFenceMarker!)) {
        _openFenceMarker = null;
      }

      _totalScannedChars += nextLineStart - lineStart;
      _scanOffset = nextLineStart;
    }
    _lastScannedSource = data;
    return didReset;
  }

  /// 当前未提交的尾段文本
  String tailOf(String data) => _currentBlockStart <= data.length
      ? data.substring(_currentBlockStart)
      : '';

  /// 流式结束时是否可安全复用已缓存的提交块
  bool canReuseOnFinish(String data) {
    if (_committedBlocks.isEmpty || _committedPrefix.isEmpty) return false;
    if (!data.startsWith(_committedPrefix)) return false;
    return !needsFullDocumentRender(data);
  }

  /// 检测全文是否包含跨段落语义，需在非流式终态下合并为单个 MarkdownBody 渲染：
  /// 1. 围栏代码块之外的引用式链接定义（如 `[1]: https://...`）；
  /// 2. 跨空行延续的宽松有序列表（如 `1. a\n\n2. b`）。
  static bool needsFullDocumentRender(String data) {
    String? openFence;
    var sawBlankLine = false;
    var hasPreviousOrderedList = false;
    var offset = 0;
    final len = data.length;

    while (offset < len) {
      final nl = data.indexOf('\n', offset);
      final lineEnd = nl < 0 ? len : nl;
      final trimmedStart = _trimLeftRange(data, offset, lineEnd);

      if (openFence == null) {
        if (_startsWithAt(data, trimmedStart, lineEnd, '```')) {
          openFence = '```';
        } else if (_startsWithAt(data, trimmedStart, lineEnd, '~~~')) {
          openFence = '~~~';
        } else if (trimmedStart >= lineEnd) {
          sawBlankLine = true;
        } else {
          final line = data.substring(offset, lineEnd);
          if (_referenceLinkDefRe.hasMatch(line)) {
            return true;
          }
          if (_orderedListItemRe.hasMatch(line)) {
            if (sawBlankLine && hasPreviousOrderedList) {
              return true;
            }
            hasPreviousOrderedList = true;
          }
          sawBlankLine = false;
        }
      } else if (_startsWithAt(data, trimmedStart, lineEnd, openFence)) {
        openFence = null;
      }

      if (nl < 0) break;
      offset = nl + 1;
    }
    return false;
  }
}

/// 正文与思考增量分开缓存；仅正文或主题变化时重新创建 Markdown 子树。
///
/// 段落用普通文本，交给消息列表外层的 [SelectionArea] 一次划选。
/// 思考块和工具输出仍用 [SelectableText]，避免展开时把尚未布局的段落塞进选区容器。
class AgentMarkdownBody extends StatefulWidget {
  final String data;
  final bool isStreaming;

  const AgentMarkdownBody({
    super.key,
    required this.data,
    this.isStreaming = false,
  });

  @override
  State<AgentMarkdownBody> createState() => _AgentMarkdownBodyState();
}

class _AgentMarkdownBodyState extends State<AgentMarkdownBody> {
  Widget? _rendered;
  final StreamingMarkdownBlockScanner _scanner =
      StreamingMarkdownBlockScanner();
  final List<Widget> _committedWidgets = <Widget>[];

  MarkdownStyleSheet? _cachedStyleSheet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rendered = null;
    _committedWidgets.clear();
    _cachedStyleSheet = buildAgentMarkdownStyleSheet(context);
  }

  @override
  void reassemble() {
    super.reassemble();
    _rendered = null;
    _committedWidgets.clear();
    _cachedStyleSheet = null;
  }

  @override
  void didUpdateWidget(AgentMarkdownBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.isStreaming != widget.isStreaming) {
      _rendered = null;
      if (!widget.isStreaming &&
          oldWidget.data != widget.data &&
          (_scanner.committedPrefix.isEmpty ||
              !widget.data.startsWith(_scanner.committedPrefix))) {
        _scanner.reset();
        _committedWidgets.clear();
      }
    }
  }

  void _syncCommittedWidgets(BuildContext context) {
    final blocks = _scanner.committedBlocks;
    if (_committedWidgets.length > blocks.length) {
      _committedWidgets.clear();
    }
    for (var i = _committedWidgets.length; i < blocks.length; i++) {
      _committedWidgets.add(
        RepaintBoundary(
          key: ValueKey<int>(i),
          child: _buildMarkdown(context, blocks[i]),
        ),
      );
    }
  }

  List<Widget> _buildBlockColumnChildren({required Widget? tailWidget}) {
    final children = <Widget>[];
    for (var i = 0; i < _committedWidgets.length; i++) {
      if (i > 0) children.add(const SizedBox(height: 8));
      children.add(_committedWidgets[i]);
    }
    if (tailWidget != null) {
      if (children.isNotEmpty) children.add(const SizedBox(height: 8));
      children.add(tailWidget);
    }
    return children;
  }

  MarkdownBody _buildMarkdown(BuildContext context, String text) {
    return MarkdownBody(
      data: text,
      selectable: false,
      softLineBreak: true,
      builders: {'pre': _AgentCodeBlockBuilder()},
      styleSheet: _cachedStyleSheet ??= buildAgentMarkdownStyleSheet(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isStreaming) {
      // 流式收尾时若已提交块缓存命中当前全文前缀且无跨段落语义，直接复用已缓存块 + 终态尾块；
      // 若包含引用式链接定义或宽松有序列表，则回退整篇单次渲染以保证语义完整。
      if (_scanner.canReuseOnFinish(widget.data)) {
        _syncCommittedWidgets(context);
        final tail = widget.data
            .substring(_scanner.committedPrefix.length)
            .trimLeft();
        return _rendered ??= Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: _buildBlockColumnChildren(
            tailWidget: tail.isNotEmpty ? _buildMarkdown(context, tail) : null,
          ),
        );
      }
      return _rendered ??= _buildMarkdown(context, widget.data);
    }

    if (_scanner.advance(widget.data)) {
      _committedWidgets.clear();
    }
    _syncCommittedWidgets(context);
    final tail = _scanner.tailOf(widget.data);

    if (_committedWidgets.isEmpty) {
      return _buildMarkdown(context, tail);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: _buildBlockColumnChildren(
        tailWidget: tail.isNotEmpty
            ? _StreamingBlockFade(
                key: ValueKey(_scanner.tailBlockIndex),
                child: _buildMarkdown(context, tail),
              )
            : null,
      ),
    );
  }
}

/// 新流式段落出现时的轻量淡入；完成后自动卸载 Opacity 避免长列表常驻 saveLayer。
class _StreamingBlockFade extends StatefulWidget {
  final Widget child;

  const _StreamingBlockFade({super.key, required this.child});

  @override
  State<_StreamingBlockFade> createState() => _StreamingBlockFadeState();
}

class _StreamingBlockFadeState extends State<_StreamingBlockFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.quick,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
    );
    _opacity = Tween<double>(begin: 0.35, end: 1.0).animate(_curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isCompleted) return;
    if (AppMotion.shouldReduceMotion(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _controller.value = 1.0;
    } else if (!_controller.isAnimating && _controller.value == 0.0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}
