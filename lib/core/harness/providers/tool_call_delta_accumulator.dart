import 'package:novelai_harness/core/harness/providers/provider_protocol_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// OpenAI `/chat/completions` SSE `delta.tool_calls` 增量累加器。
class ToolCallDeltaAccumulator {
  final Map<int, _ToolCallDraft> _drafts = <int, _ToolCallDraft>{};

  bool get isEmpty => _drafts.isEmpty;

  /// 从单个 tool_call 或 delta 对象中提取 Gemini `thought_signature`。
  static String? extractThoughtSignature(Object? tc) {
    if (tc is! Map<Object?, Object?>) return null;
    final direct = tc['thought_signature'];
    if (direct is String && direct.isNotEmpty) return direct;
    final extra = tc['extra_content'];
    if (extra is Map) {
      final google = extra['google'];
      if (google is Map) {
        final sig = google['thought_signature'];
        if (sig is String && sig.isNotEmpty) return sig;
      }
    }
    return null;
  }

  /// 吸收一个 SSE chunk 中的 `delta['tool_calls']` 列表，并返回本批次发现的所有 thoughtSignature。
  List<String> addDeltas(List<dynamic> deltaToolCalls) {
    final signatures = <String>[];
    for (var position = 0; position < deltaToolCalls.length; position++) {
      final tc = deltaToolCalls[position];
      if (tc is! Map) continue;
      final index = tc['index'] as int? ?? position;
      final draft = _drafts.putIfAbsent(
        index,
        () => _ToolCallDraft(
          id:
              tc['id'] as String? ??
              'call_${DateTime.now().millisecondsSinceEpoch}_$index',
        ),
      );
      if (tc['id'] != null) {
        draft.id = tc['id'].toString();
      }
      final tcSig = extractThoughtSignature(tc);
      if (tcSig != null) {
        draft.thoughtSignature = tcSig;
        signatures.add(tcSig);
      }
      final func = tc['function'];
      if (func is Map) {
        final namePart = func['name'];
        if (namePart is String &&
            namePart.isNotEmpty &&
            namePart != draft.name.toString()) {
          draft.name.write(namePart);
        }
        final argPart = func['arguments'];
        if (argPart is String && argPart.isNotEmpty) {
          draft.arguments.write(argPart);
        }
      }
    }
    return signatures;
  }

  /// 按 index 升序组装最终 [ToolCall] 列表；非截断场景遇到非法 JSON 参数时抛 [FormatException]。
  List<ToolCall> buildToolCalls({required bool truncatedByLength}) {
    final completed = <ToolCall>[];
    final sortedIndices = _drafts.keys.toList()..sort();
    for (final index in sortedIndices) {
      final draft = _drafts[index]!;
      final name = draft.name.toString();
      if (name.isEmpty) continue;
      final decoded = decodeToolCallArguments(draft.arguments.toString());
      var args = decoded.arguments;
      if (!decoded.isValid) {
        if (!truncatedByLength) {
          if (decoded.status == ToolCallArgumentsStatus.invalidJson &&
              decoded.error is FormatException) {
            throw decoded.error! as FormatException;
          }
          throw FormatException('工具 "$name" 参数不是合法 JSON 对象');
        }
        args = <String, dynamic>{};
      }
      completed.add(
        ToolCall(
          id: draft.id,
          name: name,
          arguments: args,
          thoughtSignature: draft.thoughtSignature,
        ),
      );
    }
    return completed;
  }
}

class _ToolCallDraft {
  String id;
  final StringBuffer name = StringBuffer();
  final StringBuffer arguments = StringBuffer();
  String? thoughtSignature;

  _ToolCallDraft({required this.id});
}
