part of 'openai_responses.dart';

class _OutputPieces {
  final String text;
  final String reasoning;
  final String refusal;
  final List<ReasoningRecord> records;
  final List<ToolCall> calls;
  final String? callError;

  const _OutputPieces({
    required this.text,
    required this.reasoning,
    this.refusal = '',
    this.records = const [],
    required this.calls,
    this.callError,
  });
}

/// 非流式解析结果。`error` 非空表示 `response.failed` 或顶层 error。
class OpenAiResponsesCompletion {
  final String text;
  final String reasoning;
  final List<ReasoningRecord> reasoningRecords;
  final List<ToolCall> toolCalls;
  final TokenUsage? usage;
  final String? error;
  final bool transientError;

  const OpenAiResponsesCompletion({
    this.text = '',
    this.reasoning = '',
    this.reasoningRecords = const [],
    this.toolCalls = const [],
    this.usage,
    this.error,
    this.transientError = false,
  });

  bool get failed => error != null;
}

/// Responses SSE 解析。用量在 [finish] 时只提交一次。
class OpenAiResponsesStreamParser {
  final List<_StreamCall> _calls = [];
  TokenUsage? _usage;
  bool _usageEmitted = false;
  bool _unindexedText = false;
  bool _unindexedReasoning = false;
  final Set<int> _textIndexes = {};
  final Set<int> _reasoningIndexes = {};
  final StringBuffer _refusalDelta = StringBuffer();
  String? _refusalDone;
  String? _refusalFromItem;
  final List<_CapturedReasoning> _reasoningItems = [];

  /// 综合流事件与消息体得到最终拒答文本，只取一路避免重复。
  String get _refusal {
    final done = _refusalDone;
    if (done != null && done.isNotEmpty) return done;
    final delta = _refusalDelta.toString();
    if (delta.isNotEmpty) return delta;
    return _refusalFromItem ?? '';
  }

  List<HarnessEvent> add(Map<String, dynamic> json, {String? eventType}) {
    _captureUsage(json);
    final type = (json['type'] as String?) ?? eventType ?? '';
    switch (type) {
      case 'response.output_text.delta':
        final delta = json['delta'];
        if (delta is String && delta.isNotEmpty) {
          _markText(_indexOf(json));
          return [ContentDeltaEvent(delta)];
        }
        return const [];
      case 'response.reasoning_summary_text.delta':
        final delta = json['delta'];
        if (delta is String && delta.isNotEmpty) {
          _markReasoning(_indexOf(json));
          return [ThoughtDeltaEvent(delta)];
        }
        return const [];
      case 'response.refusal.delta':
        final delta = json['delta'];
        if (delta is String && delta.isNotEmpty) _refusalDelta.write(delta);
        return const [];
      case 'response.refusal.done':
        final refusal = json['refusal'];
        if (refusal is String && refusal.isNotEmpty) _refusalDone = refusal;
        return const [];
      case 'response.output_item.added':
        _absorbFunction(json['item'], index: _indexOf(json));
        return const [];
      case 'response.function_call_arguments.delta':
        final state = _matchCall(
          index: _indexOf(json),
          itemId: json['item_id'] as String?,
        );
        final delta = json['delta'];
        if (delta is String && delta.isNotEmpty) state.arguments.write(delta);
        return const [];
      case 'response.function_call_arguments.done':
        final state = _matchCall(
          index: _indexOf(json),
          itemId: json['item_id'] as String?,
        );
        final arguments = json['arguments'];
        if (arguments is String && arguments.isNotEmpty) {
          state.fullArguments = arguments;
        }
        return const [];
      case 'response.output_item.done':
        return _eventsFromItem(
          json['item'],
          index: _indexOf(json),
          onlyIfMissing: true,
        );
      case 'response.completed':
        final response = json['response'];
        if (response is! Map) return const [];
        final events = <HarnessEvent>[];
        final output = response['output'];
        if (output is List) {
          for (var index = 0; index < output.length; index++) {
            events.addAll(
              _eventsFromItem(output[index], index: index, onlyIfMissing: true),
            );
          }
        }
        return events;
      case 'response.incomplete':
        final response = json['response'];
        final details = response is Map
            ? response['incomplete_details']
            : json['incomplete_details'];
        final reason = details is Map ? details['reason'] : null;
        final reasonText = reason is String && reason.isNotEmpty
            ? reason
            : 'unknown';
        return [
          ResponseTruncatedEvent(reasonText),
          ErrorEvent('Responses API 响应不完整: $reasonText'),
        ];
      case 'response.failed':
      case 'error':
        return [
          ErrorEvent(
            OpenAiResponses._errorText(json) ?? 'Responses API 请求失败',
            transient: OpenAiResponses._isTransient(json),
          ),
        ];
      default:
        if (json['error'] != null) {
          return [
            ErrorEvent(
              OpenAiResponses._errorText(json) ?? 'Responses API 请求失败',
              transient: OpenAiResponses._isTransient(json),
            ),
          ];
        }
        return const [];
    }
  }

  /// 冲刷尚未完成的工具调用，报告拒答，并提交唯一一次用量快照。
  List<HarnessEvent> finish() {
    final events = <HarnessEvent>[];
    if (_reasoningItems.isNotEmpty) {
      events.add(
        ReasoningSnapshotEvent([
          for (final item in _reasoningItems) item.record,
        ]),
      );
    }
    final refusal = _refusal;
    if (refusal.isNotEmpty) {
      events.add(ErrorEvent('模型拒绝回答: $refusal'));
    }
    for (final state in _calls) {
      final event = _emitCall(state, strictArguments: false);
      if (event != null) events.add(event);
    }
    if (!_usageEmitted && _usage != null && _usage!.total > 0) {
      _usageEmitted = true;
      events.add(UsageEvent(_usage!));
    }
    return events;
  }

  void _captureUsage(Map<String, dynamic> json) {
    final direct = OpenAiResponses._usageOf(json);
    if (direct != null) _usage = direct;
    final response = json['response'];
    if (response is Map) {
      final nested = OpenAiResponses._usageOf(
        Map<String, dynamic>.from(response),
      );
      if (nested != null) _usage = nested;
    }
  }

  int? _indexOf(Map<String, dynamic> json) =>
      (json['output_index'] as num?)?.toInt();

  void _markText(int? index) {
    if (index == null) {
      _unindexedText = true;
    } else {
      _textIndexes.add(index);
    }
  }

  void _markReasoning(int? index) {
    if (index == null) {
      _unindexedReasoning = true;
    } else {
      _reasoningIndexes.add(index);
    }
  }

  bool _textSeen(int? index) =>
      _unindexedText ||
      _textIndexes.isNotEmpty &&
          (index == null || _textIndexes.contains(index));

  bool _reasoningSeen(int? index) =>
      _unindexedReasoning ||
      _reasoningIndexes.isNotEmpty &&
          (index == null || _reasoningIndexes.contains(index));

  void _upsertReasoning(ReasoningRecord record, int? index) {
    for (var i = 0; i < _reasoningItems.length; i++) {
      final existing = _reasoningItems[i];
      final sameIndex = index != null && existing.index == index;
      final sameId =
          record.id != null &&
          record.id!.isNotEmpty &&
          existing.record.id == record.id;
      final bothLackId =
          (record.id == null || record.id!.isEmpty) &&
          (existing.record.id == null || existing.record.id!.isEmpty);
      final indexMissing = index == null || existing.index == null;
      if (sameIndex ||
          sameId ||
          (bothLackId &&
              indexMissing &&
              _sameReasoningPayload(existing.record, record))) {
        _reasoningItems[i] = _CapturedReasoning(
          index: index ?? existing.index,
          record: record,
        );
        return;
      }
    }
    _reasoningItems.add(_CapturedReasoning(index: index, record: record));
  }

  /// done 与 completed 可能都带上同一段推理，且都没有 id / output_index。
  bool _sameReasoningPayload(ReasoningRecord a, ReasoningRecord b) {
    if (a.encryptedContent != null &&
        a.encryptedContent!.isNotEmpty &&
        a.encryptedContent == b.encryptedContent) {
      return true;
    }
    final aText = a.plaintext;
    return aText.isNotEmpty && aText == b.plaintext;
  }

  List<HarnessEvent> _eventsFromItem(
    Object? raw, {
    required int? index,
    required bool onlyIfMissing,
  }) {
    if (raw is! Map) return const [];
    final item = Map<String, dynamic>.from(raw);
    switch (item['type']) {
      case 'message':
        if (_refusalDone == null && _refusalDelta.isEmpty) {
          final refusal = OpenAiResponses.refusalText(item['content']);
          if (refusal.isNotEmpty) _refusalFromItem = refusal;
        }
        if (onlyIfMissing && _textSeen(index)) return const [];
        final text = OpenAiResponses.messageText(item['content']);
        if (text.isEmpty) return const [];
        _markText(index);
        return [ContentDeltaEvent(text)];
      case 'reasoning':
        final record = ReasoningRecord.fromResponsesItem(item);
        if (!record.isEmpty) _upsertReasoning(record, index);
        if (onlyIfMissing && _reasoningSeen(index)) return const [];
        final summary = OpenAiResponses.reasoningText(item['summary']);
        final text = summary.isNotEmpty
            ? summary
            : OpenAiResponses.reasoningText(item['content']);
        if (text.isEmpty) return const [];
        _markReasoning(index);
        return [ThoughtDeltaEvent(text)];
      case 'function_call':
        final state = _absorbFunction(item, index: index);
        if (state == null) return const [];
        final event = _emitCall(state, strictArguments: true);
        return event == null ? const [] : [event];
      default:
        return const [];
    }
  }

  _StreamCall? _absorbFunction(Object? raw, {required int? index}) {
    if (raw is! Map) return null;
    final item = Map<String, dynamic>.from(raw);
    if (item['type'] != null && item['type'] != 'function_call') return null;
    final callId = item['call_id'] as String?;
    final itemId = item['id'] as String?;
    final state = _matchCall(index: index, itemId: itemId, callId: callId);
    if (index != null) state.outputIndex = index;
    if (itemId != null && itemId.isNotEmpty) state.itemId = itemId;
    if (callId != null && callId.isNotEmpty) state.callId = callId;
    final name = item['name'];
    if (name is String && name.isNotEmpty) state.name = name;
    final arguments = item['arguments'];
    if (arguments is String && arguments.isNotEmpty) {
      state.fullArguments = arguments;
    } else if (arguments is Map) {
      state.fullArguments = jsonEncode(arguments);
    }
    return state;
  }

  _StreamCall _matchCall({int? index, String? itemId, String? callId}) {
    for (final state in _calls) {
      if (index != null && state.outputIndex == index) return state;
      if (itemId != null && itemId.isNotEmpty && state.itemId == itemId) {
        return state;
      }
      if (callId != null && callId.isNotEmpty && state.callId == callId) {
        return state;
      }
    }
    final created = _StreamCall(
      outputIndex: index,
      itemId: itemId,
      callId: callId ?? '',
    );
    _calls.add(created);
    return created;
  }

  /// [strictArguments] 为 true（参数来自权威的 done/completed 事件）时，
  /// 非法 JSON 参数产生非瞬态错误；为 false（finish 冲刷残缺调用）时跳过该调用，
  /// 由上层报告流提前结束。
  HarnessEvent? _emitCall(_StreamCall state, {bool strictArguments = false}) {
    if (state.emitted || state.name.isEmpty) return null;
    state.emitted = true;
    final item = <String, dynamic>{
      'name': state.name,
      if (state.callId.isNotEmpty) 'call_id': state.callId,
      if (state.itemId != null) 'id': state.itemId,
    };
    if (strictArguments &&
        OpenAiResponses.hasInvalidArguments(state.resolvedArguments)) {
      return ErrorEvent('工具调用参数不是合法 JSON: ${state.name}');
    }
    final call = OpenAiResponses.toolCallFromItem(
      item,
      fallbackIndex: state.outputIndex ?? _calls.indexOf(state),
      argumentsOverride: state.resolvedArguments,
    );
    if (call == null) return null;
    return ToolCallEvent(call);
  }
}

class _CapturedReasoning {
  final int? index;
  final ReasoningRecord record;

  const _CapturedReasoning({required this.index, required this.record});
}

class _StreamCall {
  int? outputIndex;
  String? itemId;
  String callId;
  String name = '';
  final StringBuffer arguments = StringBuffer();
  String? fullArguments;
  bool emitted = false;

  _StreamCall({this.outputIndex, this.itemId, this.callId = ''});

  String get resolvedArguments => fullArguments ?? arguments.toString();
}
