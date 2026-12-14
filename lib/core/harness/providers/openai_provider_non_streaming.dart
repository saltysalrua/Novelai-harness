part of 'openai_provider.dart';

extension _OpenAiNonStreamingExt on OpenAiCompatibleProvider {
  /// 非流式 Chat Completions：读完整 JSON，发出与流式相同的事件。
  Stream<HarnessEvent> _emitNonStreamingChat(
    String raw, {
    required PromptToolStreamParser? promptParser,
    required List<AgentMessage> messages,
  }) async* {
    Map<String, dynamic> json;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        yield const ErrorEvent('解析响应异常: 非 JSON 响应', transient: true);
        return;
      }
      json = Map<String, dynamic>.from(decoded);
    } catch (e) {
      yield ErrorEvent('解析响应异常: $e', transient: true);
      return;
    }

    final parsed = _readChatCompletion(json);
    final usage = parsed.usage;
    if (parsed.fatalError != null) {
      yield ErrorEvent(parsed.fatalError!, transient: parsed.transient);
      if (usage != null && usage.total > 0) yield UsageEvent(usage);
      return;
    }

    if (parsed.reasoning.isNotEmpty) {
      yield ThoughtDeltaEvent(parsed.reasoning);
    }
    for (final signature in parsed.signatures) {
      yield ThoughtSignatureEvent(signature);
    }

    FormatException? promptParseError;
    if (parsed.text.isNotEmpty) {
      try {
        final events =
            promptParser?.add(parsed.text) ?? [ContentDeltaEvent(parsed.text)];
        for (final event in events) {
          yield event;
        }
      } on FormatException catch (error) {
        promptParseError = error;
      }
    }
    if (promptParseError != null) {
      yield ErrorEvent('工具调用格式错误: ${promptParseError.message}');
      if (usage != null && usage.total > 0) yield UsageEvent(usage);
      return;
    }
    if (promptParser != null) {
      try {
        for (final evt in promptParser.finish()) {
          yield evt;
        }
      } on FormatException catch (error) {
        yield ErrorEvent('工具调用格式错误: ${error.message}');
        if (usage != null && usage.total > 0) yield UsageEvent(usage);
        return;
      }
    }

    if (parsed.toolError != null) {
      yield ErrorEvent(parsed.toolError!);
      if (usage != null && usage.total > 0) yield UsageEvent(usage);
      return;
    }

    if (parsed.truncated) {
      yield const ResponseTruncatedEvent('length');
    }

    final calls = <ToolCall>[...?promptParser?.calls, ...parsed.toolCalls];
    if (calls.isNotEmpty) {
      for (final call in ProviderHttpTransport.normalizePendingToolCalls(
        messages,
        calls,
      )) {
        yield ToolCallEvent(call);
      }
    }
    if (usage != null && usage.total > 0) yield UsageEvent(usage);
  }

  /// 把一条非流式 chat completion 收成正文、思考、工具调用和错误。
  _ChatCompletion _readChatCompletion(Map<String, dynamic> json) {
    final error = json['error'];
    if (error != null) {
      final message = error is Map
          ? (error['message']?.toString() ?? 'LLM API 请求失败')
          : error.toString();
      final type = error is Map ? error['type']?.toString() ?? '' : '';
      final code = error is Map ? error['code']?.toString() ?? '' : '';
      final transient =
          code == '429' ||
          code == '500' ||
          code == '503' ||
          type.contains('overloaded') ||
          type.contains('rate_limit') ||
          message.toLowerCase().contains('rate limit');
      return _ChatCompletion(fatalError: message, transient: transient);
    }

    final choices = json['choices'];
    final choice = choices is List && choices.isNotEmpty ? choices.first : null;
    final message = choice is Map ? choice['message'] : null;
    final finish = choice is Map ? choice['finish_reason']?.toString() : null;
    final usageJson = json['usage'];
    final usage = usageJson is Map<String, dynamic>
        ? TokenUsage.fromOpenAiJson(usageJson)
        : null;

    if (message is! Map) {
      if (finish == 'length' || OpenAiCompatibleProvider._isSafetyFinishReason(finish)) {
        return _ChatCompletion(fatalError: '模型响应不完整: $finish', usage: usage);
      }
      return _ChatCompletion(usage: usage);
    }

    final msg = Map<String, dynamic>.from(message);
    var reasoning = '';
    for (final key in const [
      'reasoning_content',
      'reasoning',
      'reasoning_text',
    ]) {
      final raw = msg[key];
      if (raw is String && raw.isNotEmpty) {
        reasoning = raw;
        break;
      }
    }
    final split = _splitThinkTags(_chatMessageText(msg['content']));
    if (split.reasoning.isNotEmpty) {
      reasoning = reasoning.isEmpty
          ? split.reasoning
          : '$reasoning${split.reasoning}';
    }

    final signatures = <String>[];
    final calls = <ToolCall>[];
    String? toolError;
    final rawCalls = msg['tool_calls'];
    if (!promptToolUse && rawCalls is List) {
      for (var index = 0; index < rawCalls.length; index++) {
        final raw = rawCalls[index];
        if (raw is! Map) continue;
        final call = Map<String, dynamic>.from(raw);
        final function = call['function'];
        final name = function is Map ? function['name']?.toString() ?? '' : '';
        final argsRaw = function is Map ? function['arguments'] : null;
        Map<String, dynamic>? arguments;
        var invalid = false;
        if (argsRaw is Map) {
          arguments = Map<String, dynamic>.from(argsRaw);
        } else if (argsRaw is String && argsRaw.isNotEmpty) {
          try {
            final decoded = jsonDecode(argsRaw);
            if (decoded is Map) {
              arguments = Map<String, dynamic>.from(decoded);
            } else {
              invalid = true;
            }
          } catch (_) {
            invalid = true;
          }
        } else {
          arguments = {};
        }
        if (name.isEmpty) continue;
        final truncated = finish == 'length';
        if (invalid || arguments == null) {
          if (truncated) {
            arguments = {};
          } else {
            toolError ??= '工具调用参数不是合法 JSON: $name';
            continue;
          }
        }
        final signature = OpenAiCompatibleProvider._extractToolCallThoughtSignature(call);
        if (signature != null) signatures.add(signature);
        final rawId = call['id'];
        calls.add(
          ToolCall(
            id: rawId is String && rawId.isNotEmpty ? rawId : 'call_$index',
            name: name,
            arguments: arguments,
            thoughtSignature: signature,
          ),
        );
      }
    }
    if (toolError != null) calls.clear();

    final refusal = msg['refusal'];
    final refused = refusal is String && refusal.isNotEmpty;
    final visible = split.text;
    if (refused && visible.isEmpty && calls.isEmpty && toolError == null) {
      return _ChatCompletion(
        reasoning: reasoning,
        signatures: signatures,
        fatalError: '模型拒绝回答: $refusal',
        usage: usage,
      );
    }
    if (OpenAiCompatibleProvider._isSafetyFinishReason(finish) &&
        visible.isEmpty &&
        calls.isEmpty &&
        reasoning.isEmpty) {
      return _ChatCompletion(
        fatalError: '模型响应不完整: $finish',
        usage: usage,
      );
    }

    return _ChatCompletion(
      text: visible,
      reasoning: reasoning,
      signatures: signatures,
      toolCalls: calls,
      toolError: toolError,
      usage: usage,
      truncated: finish == 'length',
    );
  }

  static String _chatMessageText(Object? content) {
    if (content is String) return content;
    if (content is! List) return '';
    final buffer = StringBuffer();
    for (final part in content) {
      if (part is String) {
        buffer.write(part);
      } else if (part is Map) {
        final text = part['text'];
        if (text is String &&
            (part['type'] == null || part['type'] == 'text')) {
          buffer.write(text);
        }
      }
    }
    return buffer.toString();
  }

  static ({String text, String reasoning}) _splitThinkTags(String content) {
    if (content.isEmpty) return (text: '', reasoning: '');
    final text = StringBuffer();
    final reasoning = StringBuffer();
    var rest = content;
    var inThink = false;
    while (rest.isNotEmpty) {
      final tag = inThink
          ? OpenAiCompatibleProvider._closeThinkTag
          : OpenAiCompatibleProvider._openThinkTag;
      final index = rest.indexOf(tag);
      if (index < 0) {
        (inThink ? reasoning : text).write(rest);
        break;
      }
      if (index > 0) {
        (inThink ? reasoning : text).write(rest.substring(0, index));
      }
      rest = rest.substring(index + tag.length);
      inThink = !inThink;
    }
    return (text: text.toString(), reasoning: reasoning.toString());
  }
}

class _ChatCompletion {
  final String text;
  final String reasoning;
  final List<String> signatures;
  final List<ToolCall> toolCalls;
  final TokenUsage? usage;
  final String? fatalError;
  final String? toolError;
  final bool transient;
  final bool truncated;

  const _ChatCompletion({
    this.text = '',
    this.reasoning = '',
    this.signatures = const [],
    this.toolCalls = const [],
    this.usage,
    this.fatalError,
    this.toolError,
    this.transient = false,
    this.truncated = false,
  });
}
