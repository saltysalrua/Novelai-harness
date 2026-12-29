part of 'anthropic_messages.dart';

class AnthropicMessagesCompletion {
  final String text;
  final String reasoning;
  final List<ReasoningRecord> reasoningRecords;
  final List<ToolCall> toolCalls;
  final TokenUsage? usage;
  final String? error;
  final bool transientError;
  final String? truncatedReason;

  const AnthropicMessagesCompletion({
    this.text = '',
    this.reasoning = '',
    this.reasoningRecords = const [],
    this.toolCalls = const [],
    this.usage,
    this.error,
    this.transientError = false,
    this.truncatedReason,
  });

  bool get failed => error != null;
}

/// Anthropic SSE：thinking_delta、signature_delta、redacted_thinking、tool_use。
class AnthropicMessagesStreamParser {
  final Map<int, _AnthropicBlock> _blocks = {};
  TokenUsage? _usage;
  bool _usageEmitted = false;
  String? _stopReason;

  List<HarnessEvent> add(Map<String, dynamic> json, {String? eventType}) {
    _captureUsage(json);
    final type = (json['type'] as String?) ?? eventType ?? '';
    switch (type) {
      case 'content_block_start':
        return _onStart(json);
      case 'content_block_delta':
        return _onDelta(json);
      case 'content_block_stop':
        return _onStop(json);
      case 'error':
        return [
          ErrorEvent(
            AnthropicMessages._errorText(json) ?? 'Anthropic Messages 请求失败',
            transient: AnthropicMessages._isTransient(json),
          ),
        ];
      case 'message_start':
        final message = json['message'];
        if (message is Map && message['stop_reason'] is String) {
          _stopReason = message['stop_reason'] as String;
        }
        return const [];
      case 'message_delta':
        final delta = json['delta'];
        if (delta is Map && delta['stop_reason'] is String) {
          _stopReason = delta['stop_reason'] as String;
        }
        return const [];
      case 'message_stop':
      case 'ping':
        return const [];
      default:
        if (json['error'] != null) {
          return [
            ErrorEvent(
              AnthropicMessages._errorText(json) ?? 'Anthropic Messages 请求失败',
              transient: AnthropicMessages._isTransient(json),
            ),
          ];
        }
        return const [];
    }
  }

  List<HarnessEvent> finish() {
    final events = <HarnessEvent>[];
    final records = <ReasoningRecord>[];
    final indexes = _blocks.keys.toList()..sort();
    var hasTextOrTool = false;
    for (final index in indexes) {
      final block = _blocks[index]!;
      final record = block.toRecord();
      if (record != null && !record.isEmpty) records.add(record);
      if (block.type == 'text' && block.text.isNotEmpty) {
        hasTextOrTool = true;
      }
      if (block.type == 'tool_use') {
        if (block.emitted) {
          hasTextOrTool = true;
        } else {
          final event = block.emitCall(index, strict: false);
          if (event != null) {
            if (event is ToolCallEvent) hasTextOrTool = true;
            events.add(event);
          }
        }
      }
    }
    if (records.isNotEmpty) {
      events.insert(0, ReasoningSnapshotEvent(records));
    }
    final stop = _stopReason?.trim();
    if (!hasTextOrTool &&
        (stop == 'refusal' || stop == 'content_filter' || stop == 'safety')) {
      events.add(
        ErrorEvent(
          stop == 'refusal' ? '模型拒绝回答' : '模型响应被安全策略拦截 ($stop)',
          code: HarnessErrorCode.modelRequestFailed,
        ),
      );
    } else if (!hasTextOrTool && records.isEmpty && stop == 'max_tokens') {
      events.add(const ErrorEvent('Anthropic 响应不完整: max_tokens'));
    } else if (stop == 'max_tokens') {
      events.add(const ResponseTruncatedEvent('max_tokens'));
    }
    if (!_usageEmitted && _usage != null && _usage!.total > 0) {
      _usageEmitted = true;
      events.add(UsageEvent(_usage!));
    }
    return events;
  }

  List<HarnessEvent> _onStart(Map<String, dynamic> json) {
    final index = (json['index'] as num?)?.toInt() ?? _blocks.length;
    final raw = json['content_block'];
    if (raw is! Map) return const [];
    final block = _blocks.putIfAbsent(index, _AnthropicBlock.new);
    return block.absorbStart(Map<String, dynamic>.from(raw));
  }

  List<HarnessEvent> _onDelta(Map<String, dynamic> json) {
    final index = (json['index'] as num?)?.toInt() ?? 0;
    final raw = json['delta'];
    if (raw is! Map) return const [];
    final block = _blocks.putIfAbsent(index, _AnthropicBlock.new);
    return block.absorbDelta(Map<String, dynamic>.from(raw));
  }

  List<HarnessEvent> _onStop(Map<String, dynamic> json) {
    final index = (json['index'] as num?)?.toInt();
    if (index == null) return const [];
    final block = _blocks[index];
    if (block == null || block.type != 'tool_use' || block.emitted) {
      return const [];
    }
    final event = block.emitCall(index, strict: true);
    return event == null ? const [] : [event];
  }

  void _captureUsage(Map<String, dynamic> json) {
    final direct = json['usage'];
    if (direct is Map) {
      _mergeUsage(Map<String, dynamic>.from(direct));
    }
    final message = json['message'];
    if (message is Map) {
      final nested = message['usage'];
      if (nested is Map) _mergeUsage(Map<String, dynamic>.from(nested));
    }
  }

  void _mergeUsage(Map<String, dynamic> usage) {
    final parsed = AnthropicMessages.parseUsage(usage);
    if (parsed == null) return;
    final prev = _usage;
    if (prev == null) {
      _usage = parsed;
      return;
    }
    _usage = TokenUsage(
      input: parsed.input > 0 ? parsed.input : prev.input,
      output: parsed.output > 0 ? parsed.output : prev.output,
      cacheRead: parsed.cacheReadReported ? parsed.cacheRead : prev.cacheRead,
      cacheWrite: parsed.cacheWrite > 0 ? parsed.cacheWrite : prev.cacheWrite,
      cacheReadReported: parsed.cacheReadReported || prev.cacheReadReported,
    );
  }
}

class _AnthropicBlock {
  String type = '';
  final StringBuffer text = StringBuffer();
  final StringBuffer _signature = StringBuffer();
  String? get signature => _signature.isEmpty ? null : _signature.toString();
  String? redactedData;
  String id = '';
  String name = '';
  final StringBuffer arguments = StringBuffer();
  Map<String, dynamic>? parsedArguments;
  bool emitted = false;

  List<HarnessEvent> absorbStart(Map<String, dynamic> block) {
    final rawType = block['type'];
    if (rawType is String && rawType.isNotEmpty) type = rawType;
    final events = <HarnessEvent>[];
    switch (type) {
      case 'thinking':
        final thinking = block['thinking'];
        if (thinking is String && thinking.isNotEmpty && text.isEmpty) {
          text.write(thinking);
          events.add(ThoughtDeltaEvent(thinking));
        }
        final sig = block['signature'];
        if (sig is String && sig.isNotEmpty) {
          _signature.write(sig);
          events.add(ThoughtSignatureEvent(_signature.toString()));
        }
      case 'redacted_thinking':
        final data = block['data'];
        if (data is String && data.isNotEmpty) redactedData = data;
      case 'text':
        final value = block['text'];
        if (value is String && value.isNotEmpty && text.isEmpty) {
          text.write(value);
          events.add(ContentDeltaEvent(value));
        }
      case 'tool_use':
        final rawId = block['id'];
        if (rawId is String && rawId.isNotEmpty) id = rawId;
        final rawName = block['name'];
        if (rawName is String && rawName.isNotEmpty) name = rawName;
        final input = block['input'];
        if (input is Map && input.isNotEmpty) {
          parsedArguments = Map<String, dynamic>.from(input);
        }
    }
    return events;
  }

  List<HarnessEvent> absorbDelta(Map<String, dynamic> delta) {
    final deltaType = delta['type'] as String? ?? '';
    switch (deltaType) {
      case 'thinking_delta':
        type = type.isEmpty ? 'thinking' : type;
        final thinking = delta['thinking'];
        if (thinking is String && thinking.isNotEmpty) {
          text.write(thinking);
          return [ThoughtDeltaEvent(thinking)];
        }
        return const [];
      case 'signature_delta':
        type = type.isEmpty ? 'thinking' : type;
        final sig = delta['signature'];
        if (sig is String && sig.isNotEmpty) {
          _signature.write(sig);
          return [ThoughtSignatureEvent(_signature.toString())];
        }
        return const [];
      case 'text_delta':
        type = type.isEmpty ? 'text' : type;
        final value = delta['text'];
        if (value is String && value.isNotEmpty) {
          text.write(value);
          return [ContentDeltaEvent(value)];
        }
        return const [];
      case 'input_json_delta':
        type = 'tool_use';
        final partial = delta['partial_json'];
        if (partial is String && partial.isNotEmpty) arguments.write(partial);
        return const [];
      default:
        return const [];
    }
  }

  ReasoningRecord? toRecord() {
    if (type == 'redacted_thinking') {
      final data = redactedData;
      if (data == null || data.isEmpty) return null;
      return ReasoningRecord(redactedData: data);
    }
    if (type != 'thinking') return null;
    final value = text.toString();
    return ReasoningRecord(
      content: value.isNotEmpty
          ? [
              {'type': 'reasoning_text', 'text': value},
            ]
          : const [],
      signature: signature,
    );
  }

  HarnessEvent? emitCall(int index, {required bool strict}) {
    if (emitted || name.isEmpty) return null;
    emitted = true;
    Map<String, dynamic> arguments = parsedArguments ?? <String, dynamic>{};
    if (arguments.isEmpty && this.arguments.isNotEmpty) {
      final decoded = decodeToolCallArguments(
        this.arguments.toString(),
        trimInput: false,
      );
      if (decoded.status == ToolCallArgumentsStatus.ok) {
        arguments = decoded.arguments;
      } else if (decoded.status == ToolCallArgumentsStatus.notJsonObject) {
        if (strict) return ErrorEvent('工具调用参数不是合法 JSON: $name');
      } else {
        if (strict) return ErrorEvent('工具调用参数不是合法 JSON: $name');
        return null;
      }
    }
    return ToolCallEvent(
      ToolCall(
        id: id.isNotEmpty ? id : 'toolu_$index',
        name: name,
        arguments: arguments,
      ),
    );
  }
}
