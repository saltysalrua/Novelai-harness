import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';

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
      fontFamily: AppTheme.monoFontFamily,
      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
      backgroundColor: colors.mutedBackground.withValues(
        alpha: AppOpacity.mutedHoverStrong,
      ),
      color: colors.textPrimary,
    ),
    codeblockDecoration: BoxDecoration(
      color: colors.cardBackground,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      border: Border.all(color: colors.borderDefault),
    ),
    codeblockPadding: const EdgeInsets.all(AppSpacing.sm),
    blockquote: TextStyle(
      fontSize: 13,
      color: colors.textSecondary,
      height: 1.45,
    ),
    blockquoteDecoration: BoxDecoration(
      color: colors.cardBackground,
      border: Border(left: BorderSide(color: colors.primary, width: 3)),
      borderRadius: BorderRadius.circular(AppRadius.xxs),
    ),
    blockquotePadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    listBullet: TextStyle(fontSize: 14, color: baseColor),
    tableBody: TextStyle(fontSize: 13, color: baseColor),
    tableHead: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: baseColor,
    ),
    tableBorder: TableBorder.all(color: colors.borderDefault, width: 1),
    tableCellsPadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.xsSm,
      vertical: AppSpacing.xs,
    ),
    listIndent: 16,
    pPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
    h1Padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
    h2Padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
    h3Padding: const EdgeInsets.only(
      top: AppSpacing.xsSm,
      bottom: AppSpacing.xxs,
    ),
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
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                ))
            .copyWith(
              backgroundColor: Colors.transparent,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
            );
    return _AgentCodeBlock(text: text, style: codeStyle);
  }
}

/// 流式尾段专用的轻量代码块构建器：
/// 流式刷新期间跳过重量级 [SelectableText] / [EditableText] / [FocusNode] 反复创建与销毁，
/// 代码块闭合提交进 `_committedWidgets` 或流式定稿后再切换为可横向划选的 [_AgentCodeBlock]。
class _StreamingCodeBlockBuilder extends MarkdownElementBuilder {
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
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                ))
            .copyWith(
              backgroundColor: Colors.transparent,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
            );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Text(text, style: codeStyle),
    );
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
        padding: const EdgeInsets.all(AppSpacing.sm),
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
  int? _openFenceStartOffset;
  String _lastScannedSource = '';
  int _tailBlockIndex = 0;
  int _totalScannedChars = 0;

  List<String> get committedBlocks => _committedBlocks;
  String get committedPrefix => _committedPrefix;
  int get tailBlockIndex => _tailBlockIndex;
  bool get hasOpenFence => _openFenceMarker != null;

  /// 当前未闭合围栏起始行相对于 `tailOf(data)` 的字符偏移；无未闭合围栏时为 null。
  int? get openFenceTailOffset {
    final start = _openFenceStartOffset;
    if (_openFenceMarker == null || start == null) return null;
    final relative = start - _currentBlockStart;
    return relative >= 0 ? relative : null;
  }

  /// 累计扫描字符数（供单测验证增量扫描严格线性 O(N)）
  @visibleForTesting
  int get totalScannedChars => _totalScannedChars;

  void reset() {
    _committedBlocks.clear();
    _committedPrefix = '';
    _scanOffset = 0;
    _currentBlockStart = 0;
    _openFenceMarker = null;
    _openFenceStartOffset = null;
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
      _openFenceStartOffset = null;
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
          _openFenceStartOffset = lineStart;
        } else if (_startsWithAt(data, trimmedStart, nl, '~~~')) {
          _openFenceMarker = '~~~';
          _openFenceStartOffset = lineStart;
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
        _openFenceStartOffset = null;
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

  /// 按当前扫描器记录的未闭合围栏起点，精准拆分围栏前 Markdown 与正在流式增长的代码主体。
  /// 即使尾段内包含相邻无空行的已闭合代码块，也只定位到最后一个未闭合围栏。
  ({String prefixMarkdown, String codeBody})? splitOpenFenceTail(String tail) {
    final fenceOffset = openFenceTailOffset;
    if (fenceOffset == null || fenceOffset >= tail.length) return null;
    final nl = tail.indexOf('\n', fenceOffset);
    if (nl < 0) return null;
    final prefix = tail.substring(0, fenceOffset).trimRight();
    final body = tail.substring(nl + 1);
    return (prefixMarkdown: prefix, codeBody: body);
  }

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
      if (i > 0) children.add(const SizedBox(height: AppSpacing.sm));
      children.add(_committedWidgets[i]);
    }
    if (tailWidget != null) {
      if (children.isNotEmpty) {
        children.add(const SizedBox(height: AppSpacing.sm));
      }
      children.add(tailWidget);
    }
    return children;
  }

  MarkdownBody _buildMarkdown(
    BuildContext context,
    String text, {
    bool isStreamingTail = false,
  }) {
    return MarkdownBody(
      data: text,
      selectable: false,
      // 禁用 flutter_markdown_plus >= 1.2.0 内置的 _MarkdownSelectionContainer，
      // 避免其内部原生 SelectionContainer 绕过外层 _KeepAliveSafeSelectionScope 的
      // 离屏布局门控，导致离屏保活消息主题重建时在帧末排序读取未布局 RenderParagraph.size。
      joinSelectedBlocks: false,
      softLineBreak: true,
      builders: {
        'pre': isStreamingTail
            ? _StreamingCodeBlockBuilder()
            : _AgentCodeBlockBuilder(),
      },
      styleSheet: _cachedStyleSheet ??= buildAgentMarkdownStyleSheet(context),
    );
  }

  Widget _buildStreamingTailWidget(BuildContext context, String tail) {
    final styleSheet = _cachedStyleSheet ??= buildAgentMarkdownStyleSheet(
      context,
    );
    Widget inner;
    final openFence = _scanner.hasOpenFence
        ? _scanner.splitOpenFenceTail(tail)
        : null;
    if (openFence != null) {
      final codeStyle =
          (styleSheet.code ??
                  const TextStyle(
                    fontSize: 13,
                    fontFamily: AppTheme.monoFontFamily,
                    fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  ))
              .copyWith(
                backgroundColor: Colors.transparent,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              );
      final codeWidget = _StreamingOpenFenceCodeBlock(
        key: ValueKey(
          'open_fence_${_scanner.tailBlockIndex}_${_scanner.openFenceTailOffset}',
        ),
        code: openFence.codeBody,
        style: codeStyle,
        decoration: styleSheet.codeblockDecoration,
      );
      inner = openFence.prefixMarkdown.isEmpty
          ? codeWidget
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildMarkdown(
                  context,
                  openFence.prefixMarkdown,
                  isStreamingTail: true,
                ),
                const SizedBox(height: AppSpacing.sm),
                codeWidget,
              ],
            );
    } else {
      inner = _buildMarkdown(context, tail, isStreamingTail: true);
    }

    // 流式尾段每帧高频变动，临时移出外层 SelectionArea 注册，避免频繁触发
    // SelectionRegistrar.add/remove 与整表 didChangeSelectables 重排序；
    // 已提交块与流式终态均完整支持划选。
    final isolated = SelectionContainer.disabled(child: inner);
    final isMobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (isMobile || _committedWidgets.isEmpty) {
      return isolated;
    }
    return _StreamingBlockFade(
      key: ValueKey(_scanner.tailBlockIndex),
      child: isolated,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isStreaming) {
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
      return tail.isEmpty
          ? const SizedBox.shrink()
          : _buildStreamingTailWidget(context, tail);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: _buildBlockColumnChildren(
        tailWidget: tail.isNotEmpty
            ? _buildStreamingTailWidget(context, tail)
            : null,
      ),
    );
  }
}

/// 未闭合围栏代码块的增量分块渲染器：
/// 将已完成的每 16 行代码冻结为 [RepaintBoundary] 缓存块，流式增长时仅重建最后不足 16 行的尾块，
/// 保证超长代码流式输出在移动端维持 O(1) 帧开销。
class _StreamingOpenFenceCodeBlock extends StatefulWidget {
  final String code;
  final TextStyle style;
  final Decoration? decoration;

  const _StreamingOpenFenceCodeBlock({
    super.key,
    required this.code,
    required this.style,
    required this.decoration,
  });

  @override
  State<_StreamingOpenFenceCodeBlock> createState() =>
      _StreamingOpenFenceCodeBlockState();
}

class _StreamingOpenFenceCodeBlockState
    extends State<_StreamingOpenFenceCodeBlock> {
  static const int _linesPerChunk = 16;

  final List<String> _committedChunks = <String>[];
  final List<Widget> _committedWidgets = <Widget>[];
  String _committedPrefix = '';
  String _lastScannedSource = '';
  int _scanOffset = 0;
  int _currentChunkStart = 0;
  int _linesInCurrentChunk = 0;
  TextStyle? _cachedStyle;

  @override
  void initState() {
    super.initState();
    _advance(widget.code);
  }

  @override
  void didUpdateWidget(covariant _StreamingOpenFenceCodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code) {
      _advance(widget.code);
    }
    if (oldWidget.style != widget.style) {
      _cachedStyle = null;
      _committedWidgets.clear();
    }
  }

  void _reset() {
    _committedChunks.clear();
    _committedWidgets.clear();
    _committedPrefix = '';
    _lastScannedSource = '';
    _scanOffset = 0;
    _currentChunkStart = 0;
    _linesInCurrentChunk = 0;
  }

  void _advance(String source) {
    if (_committedPrefix.isNotEmpty && !source.startsWith(_committedPrefix)) {
      _reset();
    } else if (_lastScannedSource.isNotEmpty &&
        !source.startsWith(_lastScannedSource)) {
      // 未提交的当前块发生非追加改写（含不足 16 行的场景）：回退到已提交块末尾重扫
      _scanOffset = _committedPrefix.length;
      _currentChunkStart = _committedPrefix.length;
      _linesInCurrentChunk = 0;
    }
    final len = source.length;
    while (_scanOffset < len) {
      final nl = source.indexOf('\n', _scanOffset);
      if (nl < 0) break;
      _scanOffset = nl + 1;
      _linesInCurrentChunk++;
      if (_linesInCurrentChunk >= _linesPerChunk) {
        _committedChunks.add(source.substring(_currentChunkStart, nl));
        _currentChunkStart = _scanOffset;
        _committedPrefix = source.substring(0, _scanOffset);
        _linesInCurrentChunk = 0;
      }
    }
    _lastScannedSource = source;
  }

  @override
  Widget build(BuildContext context) {
    if (_cachedStyle != widget.style) {
      _cachedStyle = widget.style;
      _committedWidgets.clear();
    }
    while (_committedWidgets.length < _committedChunks.length) {
      final idx = _committedWidgets.length;
      _committedWidgets.add(
        RepaintBoundary(
          key: ValueKey('fence_chunk_$idx'),
          child: Text(_committedChunks[idx], style: widget.style),
        ),
      );
    }
    var tail = _currentChunkStart <= widget.code.length
        ? widget.code.substring(_currentChunkStart)
        : '';
    if (tail.endsWith('\n')) {
      tail = tail.substring(0, tail.length - 1);
    }

    return DecoratedBox(
      decoration: widget.decoration ?? const BoxDecoration(),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._committedWidgets,
            if (tail.isNotEmpty || _committedWidgets.isEmpty)
              Text(tail, style: widget.style),
          ],
        ),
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
