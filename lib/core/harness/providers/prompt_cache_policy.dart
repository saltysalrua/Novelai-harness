import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/utils/llm_endpoint_normalizer.dart';

/// 对齐 reference/pi 的 OpenAI key / Anthropic 三断点 / affinity 策略。
/// 协议已明确（`/messages`、`/responses`）或可信官方域名在自动模式下自动启用；
/// 未知 `/chat/completions` 中转站不猜请求体格式，保持 `auto`。
class PromptCachePolicy {
  final LlmCacheConfig config;
  final Uri endpoint;
  final String model;

  const PromptCachePolicy({
    required this.config,
    required this.endpoint,
    required this.model,
  });

  LlmCacheMode resolveEffectiveMode({
    required bool isMessagesEndpoint,
    required bool isResponsesEndpoint,
  }) {
    if (config.mode == LlmCacheMode.off) return LlmCacheMode.off;
    if (config.mode != LlmCacheMode.auto) return config.mode;
    if (isMessagesEndpoint) return LlmCacheMode.anthropic;
    if (isResponsesEndpoint) return LlmCacheMode.openai;
    if (endpoint.host == 'api.openai.com') return LlmCacheMode.openai;
    if (endpoint.host == 'api.anthropic.com') return LlmCacheMode.anthropic;
    if (endpoint.host == 'openrouter.ai' &&
        model.trim().startsWith('anthropic/')) {
      return LlmCacheMode.anthropic;
    }
    return LlmCacheMode.auto;
  }

  LlmCacheMode get mode {
    return resolveEffectiveMode(
      isMessagesEndpoint: isMessagesEndpointPath(endpoint.path),
      isResponsesEndpoint: isResponsesEndpointPath(endpoint.path),
    );
  }

  /// 只修改本次请求新建的 JSON，不修改会话消息或工具注册表。
  void apply(Map<String, dynamic> body, String? sessionId) {
    if (mode == LlmCacheMode.off) return;
    if (mode == LlmCacheMode.openai) {
      final key = clampKey(sessionId);
      if (key != null && key.isNotEmpty) body['prompt_cache_key'] = key;
      if (config.retention == LlmCacheRetention.long) {
        body['prompt_cache_retention'] = '24h';
      }
    } else if (mode == LlmCacheMode.anthropic) {
      final marker = <String, dynamic>{
        'type': 'ephemeral',
        if (config.retention == LlmCacheRetention.long) 'ttl': '1h',
      };
      // 原生 Anthropic `/v1/messages` 将系统提示词放在顶层 `body['system']`。
      final topSystem = body['system'];
      if (topSystem is String && topSystem.isNotEmpty) {
        body['system'] = [
          {'type': 'text', 'text': topSystem, 'cache_control': marker},
        ];
      } else if (topSystem is List && topSystem.isNotEmpty) {
        final systemBlocks = List<dynamic>.from(topSystem);
        for (var i = systemBlocks.length - 1; i >= 0; i--) {
          final block = systemBlocks[i];
          if (block is Map && block['type'] == 'text') {
            systemBlocks[i] = <String, dynamic>{
              ...Map<String, dynamic>.from(block),
              'cache_control': marker,
            };
            body['system'] = systemBlocks;
            break;
          }
        }
      }
      final messages = <Map<String, dynamic>>[];
      if (body['messages'] case final List<Object?> rawMessages) {
        for (final message in rawMessages) {
          if (message case final Map<Object?, Object?> map) {
            messages.add(Map<String, dynamic>.from(map));
          }
        }
        body['messages'] = messages;
      }
      for (final message in messages) {
        if (message['role'] == 'system' || message['role'] == 'developer') {
          _markCacheableBlock(message, marker);
          break;
        }
      }
      if (body['tools'] case final List<Object?> tools when tools.isNotEmpty) {
        if (tools.last case final Map<Object?, Object?> lastTool) {
          body['tools'] = [
            ...tools.take(tools.length - 1),
            <String, dynamic>{
              ...Map<String, dynamic>.from(lastTool),
              'cache_control': marker,
            },
          ];
        }
      }
      for (final message in messages.reversed) {
        if (const ['user', 'assistant', 'tool'].contains(message['role']) &&
            _markCacheableBlock(message, marker)) {
          break;
        }
      }
    }
  }

  Map<String, String> headers(String? sessionId) {
    if (mode == LlmCacheMode.off || sessionId == null || sessionId.isEmpty) {
      return const {};
    }
    switch (config.affinity) {
      case LlmCacheAffinity.disabled:
        return const {};
      case LlmCacheAffinity.openai:
        return {
          'session_id': sessionId,
          'x-client-request-id': sessionId,
          'x-session-affinity': sessionId,
        };
      case LlmCacheAffinity.openrouter:
        return {'x-session-id': sessionId};
      case LlmCacheAffinity.off:
        if (endpoint.host == 'openrouter.ai') {
          return {'x-session-id': sessionId};
        }
        if (isResponsesEndpointPath(endpoint.path)) {
          return {
            'session_id': sessionId,
            'x-client-request-id': sessionId,
            'x-session-affinity': sessionId,
          };
        }
        return const {};
    }
  }

  static String? clampKey(String? key) {
    if (key == null) return null;
    return String.fromCharCodes(key.runes.take(64));
  }

  static bool _markCacheableBlock(
    Map<String, dynamic> message,
    Map<String, dynamic> marker,
  ) {
    final content = message['content'];
    if (content is String && content.isNotEmpty) {
      message['content'] = [
        {'type': 'text', 'text': content, 'cache_control': marker},
      ];
      return true;
    }
    if (content is List) {
      for (var i = content.length - 1; i >= 0; i--) {
        final part = content[i];
        if (part is Map &&
            (part['type'] == 'text' ||
                part['type'] == 'image' ||
                part['type'] == 'tool_result')) {
          message['content'] = [
            ...content.take(i),
            <String, dynamic>{
              ...Map<String, dynamic>.from(part),
              'cache_control': marker,
            },
            ...content.skip(i + 1),
          ];
          return true;
        }
      }
    }
    return false;
  }
}
