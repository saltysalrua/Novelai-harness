/// 流式 `<think>...</think>` 内嵌思考标签切分片段。
class ThinkTagSegment {
  final String text;
  final bool isThought;

  const ThinkTagSegment({required this.text, required this.isThought});
}

/// 跨 chunk `<think>...</think>` 流式切分器（兼容 QwQ / Qwen3 等内嵌思考标签模型）。
///
/// 当标签被 SSE 拆分成多个 chunk 时，自动缓冲与目标标签前缀重叠的尾部片段，
/// 待后续 chunk 补齐后再判定；流结束时调用 [flush] 按当前状态原文输出残缺缓冲。
class ThinkTagStreamSplitter {
  static const String openTag = '<think>';
  static const String closeTag = '</think>';

  bool _inThinkTag = false;
  String _pendingTagBuffer = '';

  bool get inThinkTag => _inThinkTag;

  /// 喂入一个正文增量，返回已确定的思考/正文切分片段。
  List<ThinkTagSegment> add(String contentDelta) {
    if (contentDelta.isEmpty) return const [];
    final segments = <ThinkTagSegment>[];
    var rest = _pendingTagBuffer + contentDelta;
    _pendingTagBuffer = '';
    while (rest.isNotEmpty) {
      final tag = _inThinkTag ? closeTag : openTag;
      final idx = rest.indexOf(tag);
      if (idx < 0) {
        final overlap = _tailTagOverlap(rest, tag);
        final emitLen = rest.length - overlap;
        if (emitLen > 0) {
          segments.add(
            ThinkTagSegment(
              text: rest.substring(0, emitLen),
              isThought: _inThinkTag,
            ),
          );
        }
        if (overlap > 0) {
          _pendingTagBuffer = rest.substring(emitLen);
        }
        break;
      }
      if (idx > 0) {
        segments.add(
          ThinkTagSegment(text: rest.substring(0, idx), isThought: _inThinkTag),
        );
      }
      rest = rest.substring(idx + tag.length);
      _inThinkTag = !_inThinkTag;
    }
    return segments;
  }

  /// 流结束时冲刷未匹配完成的标签前缀缓冲，按当前状态原文输出。
  ThinkTagSegment? flush() {
    if (_pendingTagBuffer.isEmpty) return null;
    final pending = _pendingTagBuffer;
    _pendingTagBuffer = '';
    return ThinkTagSegment(text: pending, isThought: _inThinkTag);
  }

  /// 返回 [s] 尾部与 [tag] 前缀重叠的最长长度 (`0 .. tag.length - 1`)。
  static int _tailTagOverlap(String s, String tag) {
    final maxLen = s.length < tag.length ? s.length : tag.length - 1;
    for (var len = maxLen; len > 0; len--) {
      if (s.endsWith(tag.substring(0, len))) return len;
    }
    return 0;
  }
}
