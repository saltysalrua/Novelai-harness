import 'dart:convert';

import 'package:novelai_harness/core/harness/providers/prompt_tool_codec.dart';
import 'package:novelai_harness/core/harness/providers/provider_protocol_helpers.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/http_protocol_helpers.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';

part 'anthropic_messages_stream_parser.dart';

/// Anthropic Messages API (`POST /v1/messages`) 的请求体与响应解析。
///
/// 思考开启时，历史 assistant 必须先回放 `thinking`（含 signature）和
/// `redacted_thinking`，再跟 text 与 tool_use；工具结果放在随后的 user
/// `tool_result` 里。签名和 redacted data 原样保留，不重排、不丢弃。
class AnthropicMessages {
  static int thinkingBudget(String? effort) {
    return switch (effort?.trim()) {
      'minimal' || 'low' => 1024,
      'high' || 'xhigh' || 'max' => 16384,
      _ => 4096,
    };
  }

  static Map<String, dynamic> buildRequestBody({
    required String model,
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double? temperature,
    bool stream = true,
    bool reasoning = false,
    String? thinkingEffort,
    bool promptToolUse = false,
    Map<Object, String>? preloadedBase64,
  }) {
    final budget = thinkingBudget(thinkingEffort);
    // budget_tokens 必须小于 max_tokens。
    final maxTokens = reasoning ? budget + 4096 : 8192;
    final encoded = promptToolUse
        ? encodeChatMessages(
            PromptToolCodec.serialize(
              messages,
              tools,
              preloadedBase64: preloadedBase64,
            ),
          )
        : encodeMessages(messages, preloadedBase64: preloadedBase64);
    final sendTools = tools.isNotEmpty && !promptToolUse;
    return {
      'model': model.trim(),
      'max_tokens': maxTokens,
      if (encoded.system.isNotEmpty) 'system': encoded.system,
      'messages': encoded.messages,
      if (sendTools)
        'tools': [
          for (final tool in tools)
            {
              'name': tool.name,
              'description': tool.description,
              'input_schema': tool.parameters,
            },
        ],
      if (sendTools) 'tool_choice': {'type': 'auto'},
      if (reasoning) 'thinking': {'type': 'enabled', 'budget_tokens': budget},
      // 开启 thinking 时 temperature 只能是 1，省略以免 400。
      if (!reasoning && temperature != null) 'temperature': temperature,
      'stream': stream,
    };
  }

  static ({String system, List<Map<String, dynamic>> messages}) encodeMessages(
    List<AgentMessage> messages, {
    Map<Object, String>? preloadedBase64,
  }) {
    final systemParts = <String>[];
    final encoded = <Map<String, dynamic>>[];
    final pendingResults = <Map<String, dynamic>>[];

    void appendUserBlocks(List<Map<String, dynamic>> blocks) {
      if (blocks.isEmpty) return;
      if (encoded.isNotEmpty && encoded.last['role'] == 'user') {
        final prev = encoded.last['content'] as List<Map<String, dynamic>>;
        prev.addAll(blocks);
      } else {
        encoded.add({'role': 'user', 'content': blocks});
      }
    }

    void appendAssistantBlocks(List<Map<String, dynamic>> blocks) {
      if (blocks.isEmpty) return;
      if (encoded.isNotEmpty && encoded.last['role'] == 'assistant') {
        final prev = encoded.last['content'] as List<Map<String, dynamic>>;
        if (!blocks.any(_isThinkingBlock)) {
          prev.addAll(blocks);
        } else {
          final thinking = <Map<String, dynamic>>[
            for (final b in prev)
              if (_isThinkingBlock(b)) b,
            for (final b in blocks)
              if (_isThinkingBlock(b)) b,
          ];
          final rest = <Map<String, dynamic>>[
            for (final b in prev)
              if (!_isThinkingBlock(b)) b,
            for (final b in blocks)
              if (!_isThinkingBlock(b)) b,
          ];
          prev
            ..clear()
            ..addAll(thinking)
            ..addAll(rest);
        }
      } else {
        encoded.add({'role': 'assistant', 'content': blocks});
      }
    }

    void flushResults() {
      if (pendingResults.isEmpty) return;
      appendUserBlocks([for (final block in pendingResults) block]);
      pendingResults.clear();
    }

    for (final message in messages) {
      switch (message.role) {
        case AgentRole.system:
          if (message.content.trim().isNotEmpty) {
            systemParts.add(message.content);
          }
        case AgentRole.user:
          flushResults();
          final content = _userContent(
            message,
            preloadedBase64: preloadedBase64,
          );
          appendUserBlocks(content);
        case AgentRole.assistant:
          flushResults();
          appendAssistantBlocks(assistantBlocks(message));
        case AgentRole.tool:
          pendingResults.add(
            _toolResult(message, preloadedBase64: preloadedBase64),
          );
      }
    }
    flushResults();
    _ensureLeadingUserTurn(encoded);
    return (system: systemParts.join('\n\n'), messages: encoded);
  }

  static bool _isThinkingBlock(Map<String, dynamic> block) {
    final type = block['type'];
    return type == 'thinking' || type == 'redacted_thinking';
  }

  static void _ensureLeadingUserTurn(List<Map<String, dynamic>> encoded) {
    if (encoded.isNotEmpty && encoded.first['role'] == 'assistant') {
      encoded.insert(0, {
        'role': 'user',
        'content': <Map<String, dynamic>>[
          {'type': 'text', 'text': '(continued)'},
        ],
      });
    }
  }

  /// 提示词工具模式：保留文本与多模态图片块，不发送原生 tool_use / tool_result。
  static ({String system, List<Map<String, dynamic>> messages})
  encodeChatMessages(List<Map<String, dynamic>> messages) {
    final systemParts = <String>[];
    final encoded = <Map<String, dynamic>>[];
    for (final message in messages) {
      final role = message['role'] as String? ?? '';
      if (role == 'system' || role == 'developer') {
        final text = _plainText(message['content']);
        if (text.trim().isNotEmpty) systemParts.add(text);
        continue;
      }
      final blocks = _chatContentBlocks(message['content']);
      if (blocks.isEmpty) continue;
      final anthropicRole = role == 'assistant' ? 'assistant' : 'user';
      // 连续同角色消息合并，严格符合 Anthropic user/assistant 交替要求
      if (encoded.isNotEmpty && encoded.last['role'] == anthropicRole) {
        final prev = encoded.last['content'] as List<Map<String, dynamic>>;
        prev.addAll(blocks);
      } else {
        encoded.add({'role': anthropicRole, 'content': blocks});
      }
    }
    _ensureLeadingUserTurn(encoded);
    return (system: systemParts.join('\n\n'), messages: encoded);
  }

  static List<Map<String, dynamic>> _chatContentBlocks(Object? content) {
    if (content is String) {
      return content.isEmpty
          ? const []
          : [
              {'type': 'text', 'text': content},
            ];
    }
    if (content is! List) return const [];
    final blocks = <Map<String, dynamic>>[];
    for (final part in content) {
      if (part is String) {
        if (part.isNotEmpty) blocks.add({'type': 'text', 'text': part});
        continue;
      }
      if (part is! Map) continue;
      final type = part['type'] as String? ?? '';
      if (type == 'image_url' || type == 'image') {
        final imageBlock = _anthropicImageBlock(part);
        if (imageBlock != null) blocks.add(imageBlock);
      } else {
        final text = part['text'] ?? part['content'];
        if (text is String && text.isNotEmpty) {
          blocks.add({'type': 'text', 'text': text});
        }
      }
    }
    return blocks;
  }

  static Map<String, dynamic>? _anthropicImageBlock(
    Map<Object?, Object?> part,
  ) {
    if (part['source'] case final Map<Object?, Object?> source) {
      return {'type': 'image', 'source': Map<String, dynamic>.from(source)};
    }
    final rawUrl = switch (part['image_url']) {
      final String url => url,
      final Map<Object?, Object?> m => m['url'] as String?,
      _ => part['url'] as String?,
    };
    if (rawUrl == null || rawUrl.isEmpty) return null;
    if (rawUrl.startsWith('data:')) {
      final parsed = parseDataUrl(
        rawUrl,
        trimMimeType: true,
        requireNonEmptyHeader: true,
        allowEmptyPayload: false,
      );
      if (parsed == null) return null;
      return {
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': parsed.mimeType,
          'data': parsed.payload,
        },
      };
    }
    if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
      return {
        'type': 'image',
        'source': {'type': 'url', 'url': rawUrl},
      };
    }
    return null;
  }

  /// thinking / redacted_thinking 在 text 与 tool_use 之前，顺序与保存时一致。
  static List<Map<String, dynamic>> assistantBlocks(AgentMessage message) {
    final blocks = <Map<String, dynamic>>[];
    if (message.reasoningRecords.isNotEmpty) {
      for (final record in message.reasoningRecords) {
        final block = record.toAnthropicBlock();
        if (block != null) blocks.add(block);
      }
      _attachMessageSignature(blocks, message.thoughtSignature);
    } else if (message.thoughts.isNotEmpty ||
        (message.thoughtSignature != null &&
            message.thoughtSignature!.isNotEmpty)) {
      blocks.add({
        'type': 'thinking',
        'thinking': message.thoughts,
        if (message.thoughtSignature != null &&
            message.thoughtSignature!.isNotEmpty)
          'signature': message.thoughtSignature,
      });
    }
    if (message.content.isNotEmpty) {
      blocks.add({'type': 'text', 'text': message.content});
    }
    final calls = message.toolCalls ?? const <ToolCall>[];
    for (var index = 0; index < calls.length; index++) {
      final call = calls[index];
      blocks.add({
        'type': 'tool_use',
        'id': call.id.isNotEmpty ? call.id : 'toolu_$index',
        'name': call.name,
        'input': call.arguments,
      });
    }
    return blocks;
  }

  static void _attachMessageSignature(
    List<Map<String, dynamic>> blocks,
    String? signature,
  ) {
    if (signature == null || signature.isEmpty) return;
    for (final block in blocks) {
      final existing = block['signature'];
      if (block['type'] == 'thinking' &&
          existing is String &&
          existing.isNotEmpty) {
        return;
      }
    }
    for (final block in blocks) {
      if (block['type'] == 'thinking') {
        block['signature'] = signature;
        return;
      }
    }
  }

  static List<Map<String, dynamic>> _userContent(
    AgentMessage message, {
    Map<Object, String>? preloadedBase64,
  }) {
    final blocks = <Map<String, dynamic>>[
      if (message.content.isNotEmpty) {'type': 'text', 'text': message.content},
    ];
    for (final image in message.userImagePayloads(
      preloadedBase64: preloadedBase64,
    )) {
      blocks.add({
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': image.mimeType,
          'data': image.base64,
        },
      });
    }
    return blocks;
  }

  static Map<String, dynamic> _toolResult(
    AgentMessage message, {
    Map<Object, String>? preloadedBase64,
  }) {
    final toolPayloads = message.visionToolImagePayloads(
      preloadedBase64: preloadedBase64,
    );
    final hasImage = toolPayloads.isNotEmpty;
    final output = hasImage
        ? [
            {
              'type': 'text',
              'text': message.content.isEmpty ? '工具返回了图片。' : message.content,
            },
            for (final img in toolPayloads)
              {
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': img.mimeType,
                  'data': img.base64,
                },
              },
          ]
        : message.content;
    return {
      'type': 'tool_result',
      'tool_use_id': message.toolCallId ?? '',
      'content': output,
      if (message.isError) 'is_error': true,
    };
  }

  static String _plainText(Object? content) {
    if (content is String) return content;
    if (content is! List) return '';
    final buffer = StringBuffer();
    for (final part in content) {
      if (part is String) {
        buffer.write(part);
      } else if (part is Map) {
        final text = part['text'] ?? part['content'];
        if (text is String) buffer.write(text);
      }
    }
    return buffer.toString();
  }

  static AnthropicMessagesCompletion parseResponse(Map<String, dynamic> json) {
    final error = _errorText(json);
    if (error != null && json['content'] is! List) {
      return AnthropicMessagesCompletion(
        error: error,
        transientError: _isTransient(json),
      );
    }
    final content = json['content'];
    final text = StringBuffer();
    final reasoning = StringBuffer();
    final records = <ReasoningRecord>[];
    final calls = <ToolCall>[];
    String? callError;
    if (content is List) {
      for (var index = 0; index < content.length; index++) {
        final block = content[index];
        if (block is! Map) continue;
        final item = Map<String, dynamic>.from(block);
        switch (item['type']) {
          case 'thinking':
            final record = _thinkingRecord(item);
            if (!record.isEmpty) records.add(record);
            final thinking = item['thinking'];
            if (thinking is String && thinking.isNotEmpty) {
              reasoning.write(thinking);
            }
          case 'redacted_thinking':
            final data = item['data'];
            if (data is String && data.isNotEmpty) {
              records.add(ReasoningRecord(redactedData: data));
            }
          case 'text':
            final value = item['text'];
            if (value is String) text.write(value);
          case 'tool_use':
            final input = item['input'];
            if (input is String && input.isNotEmpty && !_isJsonObject(input)) {
              callError ??= '工具调用参数不是合法 JSON: ${item['name']}';
            } else {
              final call = _toolCall(item, index);
              if (call != null) calls.add(call);
            }
        }
      }
    }
    final usage = json['usage'];
    final parsedUsage = usage is Map
        ? parseUsage(Map<String, dynamic>.from(usage))
        : null;
    final visible = text.toString();
    final stop = json['stop_reason']?.toString();
    if (callError != null) {
      return AnthropicMessagesCompletion(
        text: visible,
        reasoning: reasoning.toString(),
        reasoningRecords: records,
        error: callError,
        usage: parsedUsage,
      );
    }
    if ((stop == 'refusal' || stop == 'content_filter' || stop == 'safety') &&
        visible.isEmpty &&
        calls.isEmpty) {
      return AnthropicMessagesCompletion(
        reasoning: reasoning.toString(),
        reasoningRecords: records,
        error: stop == 'refusal' ? '模型拒绝回答' : '模型响应被安全策略拦截 ($stop)',
        usage: parsedUsage,
      );
    }
    if (stop == 'max_tokens' &&
        visible.isEmpty &&
        calls.isEmpty &&
        records.isEmpty) {
      return AnthropicMessagesCompletion(
        error: 'Anthropic 响应不完整: max_tokens',
        usage: parsedUsage,
      );
    }
    return AnthropicMessagesCompletion(
      text: visible,
      reasoning: reasoning.toString(),
      reasoningRecords: records,
      toolCalls: calls,
      usage: parsedUsage,
      truncatedReason: stop == 'max_tokens' ? 'max_tokens' : null,
    );
  }

  static bool _isJsonObject(String raw) {
    try {
      return jsonDecode(raw) is Map;
    } catch (_) {
      return false;
    }
  }

  static ReasoningRecord _thinkingRecord(Map<String, dynamic> block) {
    final thinking = block['thinking'];
    final signature = block['signature'];
    return ReasoningRecord(
      content: thinking is String && thinking.isNotEmpty
          ? [
              {'type': 'reasoning_text', 'text': thinking},
            ]
          : const [],
      signature: signature is String && signature.isNotEmpty ? signature : null,
    );
  }

  static ToolCall? _toolCall(Map<String, dynamic> block, int index) {
    final name = block['name'];
    if (name is! String || name.isEmpty) return null;
    final rawId = block['id'];
    final id = rawId is String && rawId.isNotEmpty ? rawId : 'toolu_$index';
    final decoded = decodeToolCallArguments(block['input'], trimInput: false);
    if (decoded.status == ToolCallArgumentsStatus.invalidJson) return null;
    return ToolCall(id: id, name: name, arguments: decoded.arguments);
  }

  static TokenUsage? parseUsage(Map<String, dynamic> usage) {
    final inputRaw = usage['input_tokens'];
    final outputRaw = usage['output_tokens'];
    if (inputRaw is! num && outputRaw is! num) return null;
    final rawRead = usage['cache_read_input_tokens'];
    final rawWrite = usage['cache_creation_input_tokens'];
    return TokenUsage(
      input: TokenUsage.parseCount(inputRaw),
      output: TokenUsage.parseCount(outputRaw),
      cacheRead: TokenUsage.parseCount(rawRead),
      cacheWrite: TokenUsage.parseCount(rawWrite),
      cacheReadReported: TokenUsage.isCacheReadReported(rawRead),
    );
  }

  static String? _errorText(Map<String, dynamic> json) =>
      extractJsonErrorMessage(
        json,
        acceptTopLevelMessage: false,
        requireErrorTypeForTopLevelMessage: true,
      );

  static bool _isTransient(Map<String, dynamic> json) {
    final error = json['error'];
    final type = error is Map ? error['type']?.toString() : null;
    return type == 'overloaded_error' ||
        type == 'rate_limit_error' ||
        type == 'api_error' ||
        type == 'timeout_error';
  }
}
