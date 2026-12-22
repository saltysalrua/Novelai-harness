import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/harness/providers/endpoint_capability_cache.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/providers/openai_chat_completions_executor.dart';
import 'package:novelai_harness/core/harness/providers/prompt_cache_policy.dart';
import 'package:novelai_harness/core/harness/providers/prompt_tool_codec.dart';
import 'package:novelai_harness/core/harness/providers/protocol_stream_executors.dart';
import 'package:novelai_harness/core/harness/providers/provider_endpoint_helpers.dart';
import 'package:novelai_harness/core/harness/providers/provider_http_transport.dart';
import 'package:novelai_harness/core/harness/providers/think_tag_stream_splitter.dart';
import 'package:novelai_harness/core/harness/providers/tool_call_delta_accumulator.dart';
import 'package:novelai_harness/core/harness/providers/tool_call_ids.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

part 'openai_provider_non_streaming.dart';

/// OpenAI 兼容格式提供商 (兼容 DeepSeek, Qwen, Moonshot, OpenAI, Ollama, LocalAI 等)
class OpenAiCompatibleProvider
    implements LlmProvider, LlmRequestOverhead, LlmMidConversationCapable {
  static String? clampPromptCacheKey(String? key) =>
      PromptCachePolicy.clampKey(key);

  final String baseUrl;
  final String apiKey;
  final String model;
  final bool reasoning;
  final String? thinkingEffort;

  /// 思考参数请求格式 id (null/'auto' = 按端点域名自动识别)，
  /// 对齐 pi openai-completions 的 thinkingFormat 兼容矩阵。
  final String? thinkingParamFormat;
  final http.Client _client;
  final bool _ownsClient;
  final EndpointCapabilityCache _capabilityCache;
  final LlmCacheConfig cacheConfig;
  final String? providerLabel;
  final bool supportsVision;

  /// 纯聊天渠道兼容模式：提示词声明工具，正文解析调用。
  final bool promptToolUse;

  /// 关闭后发送非流式请求，并一次性解析完整响应。
  final bool streaming;

  /// 首包响应头 / 非流式完整响应超时上限。
  final Duration requestStartupTimeout;

  /// SSE 流式空闲超时上限。
  final Duration streamIdleTimeout;

  OpenAiCompatibleProvider({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.reasoning = false,
    this.thinkingEffort,
    this.thinkingParamFormat,
    this.cacheConfig = const LlmCacheConfig(),
    this.providerLabel,
    this.supportsVision = true,
    this.promptToolUse = false,
    this.streaming = true,
    this.requestStartupTimeout = ProviderHttpTransport.requestStartupTimeout,
    this.streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
    http.Client? client,
    EndpointCapabilityCache? capabilityCache,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _capabilityCache = capabilityCache ?? EndpointCapabilityCache.shared;

  @override
  void close() {
    if (_ownsClient) _client.close();
  }

  @override
  String get modelId => model;

  @override
  String get requestProtocolPrompt =>
      promptToolUse ? PromptToolCodec.instructions : '';

  @override
  bool get supportsMidConversationSystemInput =>
      !promptToolUse &&
      isInteractionsEndpoint(baseUrl) &&
      GoogleInteractionsProvider.supportsMidConversationSystemInputForModel(
        model,
      );

  /// Ollama's local OpenAI-compatible endpoint does not require credentials.
  /// Keep the exception exact so an empty key never enables a remote endpoint.
  static bool acceptsEmptyApiKey(String endpoint) {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.port != 11434 ||
        uri.path != '/v1/chat/completions' ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    return switch (uri.host.toLowerCase()) {
      'localhost' || '127.0.0.1' || '::1' => true,
      _ => false,
    };
  }

  String get _normalizedModelLower =>
      model.trim().toLowerCase().replaceFirst(RegExp(r'^models/'), '');

  bool get _isGeminiModel {
    final lower = _normalizedModelLower;
    final bare = lower.split('/').last;
    return bare.startsWith('gemini-') ||
        RegExp(r'(^|[/:\[\]\s_-])gemini-').hasMatch(lower);
  }

  static bool _isSafetyFinishReason(String? reason) =>
      OpenAiChatCompletionsExecutor.isSafetyFinishReason(reason);

  bool get _isGoogleHost =>
      Uri.tryParse(baseUrl.trim())?.host == 'generativelanguage.googleapis.com';

  bool get _isGoogleOrGemini => _isGoogleHost || _isGeminiModel;

  /// Gemini 2.5 Flash / Flash-Lite 允许通过 `reasoning_effort: "none"` 关闭思考；
  /// Gemini 2.5 Pro、Gemini 3 系列与 Gemini 4 Argon 思考不可关闭，发送 `"none"` 会报 400。
  bool _isGemini25FlashChatEndpoint() {
    final uri = Uri.tryParse(baseUrl.trim());
    return uri?.host == 'generativelanguage.googleapis.com' &&
        uri?.path.endsWith('/chat/completions') == true &&
        _normalizedModelLower.startsWith('gemini-2.5-flash') &&
        !_normalizedModelLower.contains('image');
  }

  static String _clampGeminiReasoningEffort(String effort) {
    return switch (effort) {
      'xhigh' || 'max' => 'high',
      _ => effort,
    };
  }

  bool _shouldOmitTemperature(String endpoint) {
    final uri = Uri.tryParse(endpoint);
    return uri?.scheme == 'https' &&
        uri?.host == 'api.anthropic.com' &&
        uri?.path == '/v1/chat/completions' &&
        model.trim() == 'claude-sonnet-5';
  }

  /// 判定 Responses 请求是否应省略 temperature：
  /// 官方限制端点、开启思考、或 o1/o3/o4/gpt-5 推理模型均不接受 temperature。
  bool _shouldOmitResponsesTemperature(
    String endpoint,
    String? reasoningEffort,
  ) {
    if (_shouldOmitTemperature(endpoint)) return true;
    if (reasoningEffort != null && reasoningEffort.trim().isNotEmpty) {
      return true;
    }
    final id = model.trim().toLowerCase();
    final bare = id.replaceAll('models/', '').replaceAll('openai/', '');
    return bare.startsWith('o1') ||
        bare.startsWith('o3') ||
        bare.startsWith('o4') ||
        bare.startsWith('gpt-5');
  }

  /// 判定 HTTP 状态码是否为瞬态可重试错误 (请求超时 / 频控 / 服务端临时故障)
  static bool isTransientStatus(int code) =>
      ProviderHttpTransport.isTransientStatus(code);

  /// 解析实际生效的思考参数格式 (显式配置优先，auto 按端点域名识别)
  String get resolvedThinkingFormat {
    final configured = thinkingParamFormat?.trim();
    if (configured != null && configured.isNotEmpty && configured != 'auto') {
      return configured;
    }
    final url = baseUrl.toLowerCase();
    final host = Uri.tryParse(baseUrl.trim())?.host.toLowerCase();
    if (url.contains('openrouter.ai')) return 'openrouter';
    if (host == 'api.deepseek.com') return 'deepseek';
    if (url.contains('dashscope') || url.contains('aliyuncs')) {
      return 'qwen';
    }
    if (url.contains('z.ai') ||
        url.contains('zhipu') ||
        url.contains('bigmodel')) {
      return 'zai';
    }
    if (url.contains('together.ai')) return 'together';
    return 'openai';
  }

  /// DeepSeek 的工具请求要求完整回传历史 assistant 思考；
  /// Gemini 3 / Gemini 4 Argon 的 OpenAI 兼容端点要求多轮工具调用在首个 tool_call
  /// 上携带 `extra_content.google.thought_signature` (若历史无签名则回传官方跳过标记)。
  Map<String, dynamic> _serializeMessage(
    AgentMessage message, {
    required bool replayDeepSeekReasoning,
    Map<Object, String>? preloadedBase64,
  }) {
    final json = message.toOpenAiJson(preloadedBase64: preloadedBase64);
    if (replayDeepSeekReasoning &&
        message.role == AgentRole.assistant &&
        message.thoughts.isNotEmpty) {
      json['reasoning_content'] = message.thoughts;
    }
    if (_isGoogleOrGemini &&
        message.role == AgentRole.assistant &&
        json['tool_calls'] is List) {
      final toolCallsList = json['tool_calls'] as List<dynamic>;
      if (toolCallsList.isNotEmpty &&
          toolCallsList.first is Map<String, dynamic>) {
        final hasSignature = toolCallsList.any(
          (tc) =>
              tc is Map &&
              tc['extra_content'] is Map &&
              (tc['extra_content'] as Map)['google'] is Map &&
              ((tc['extra_content'] as Map)['google']
                      as Map)['thought_signature']
                  is String,
        );
        if (!hasSignature) {
          final firstTc = Map<String, dynamic>.from(
            toolCallsList.first as Map<String, dynamic>,
          );
          final fallbackSig =
              (message.thoughtSignature != null &&
                  message.thoughtSignature!.isNotEmpty)
              ? message.thoughtSignature!
              : 'skip_thought_signature_validator';
          firstTc['extra_content'] = {
            'google': {'thought_signature': fallbackSig},
          };
          toolCallsList[0] = firstTc;
        }
      }
    }
    return json;
  }

  /// 对齐 pi：tool 角色只回传文本；连续工具结果全部配对后，
  /// 再以 user 多模态消息附图，避免兼容网关丢弃 tool 里的 image_url。
  List<Map<String, dynamic>> _serializeMessages(
    List<AgentMessage> messages, {
    required bool replayDeepSeekReasoning,
    Map<Object, String>? preloadedBase64,
  }) {
    final result = <Map<String, dynamic>>[];
    final imageBlocks = <Map<String, dynamic>>[];
    void flushToolImages() {
      if (imageBlocks.isEmpty) return;
      result.add({
        'role': 'user',
        'content': [
          {'type': 'text', 'text': '以下是前面工具结果附带的图片，请直接查看。'},
          ...imageBlocks,
        ],
      });
      imageBlocks.clear();
    }

    for (final message in messages) {
      if (message.role != AgentRole.tool) flushToolImages();
      if (message.role == AgentRole.system && message.content.trim().isEmpty) {
        continue;
      }
      final json = _serializeMessage(
        message,
        replayDeepSeekReasoning: replayDeepSeekReasoning,
        preloadedBase64: preloadedBase64,
      );
      if (message.role == AgentRole.tool && message.hasVisionImages) {
        final toolImgB64 = preloadedBase64?[message] ?? message.imageBase64;
        json['content'] = message.content.isEmpty
            ? '图片见随后的附件。'
            : message.content;
        if (toolImgB64 != null && toolImgB64.isNotEmpty) {
          imageBlocks.addAll([
            {
              'type': 'text',
              'text': jsonEncode({
                'tool_name': message.toolName,
                'tool_call_id': message.toolCallId,
              }),
            },
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:${message.imageMimeType};base64,$toolImgB64',
              },
            },
          ]);
        }
      }
      result.add(json);
    }
    flushToolImages();
    return result;
  }

  /// 按格式写入思考开关参数 (对齐 pi openai-completions 的 thinkingFormat 分支):
  /// 不同供应商用不同字段开关思维链，格式不匹配时思考会被上游静默丢弃；
  /// 部分格式 (Qwen / DeepSeek / Z.ai) 关闭思考也需显式发送 disabled。
  void _applyThinkingParams(Map<String, dynamic> body) {
    final effort = thinkingEffort?.trim();
    // 模型不具备思考能力时不发送任何思考参数
    if (effort == null || effort.isEmpty) return;
    final thinkingOn = reasoning;
    final effectiveEffort = _isGoogleOrGemini
        ? _clampGeminiReasoningEffort(effort)
        : effort;
    switch (resolvedThinkingFormat) {
      case 'deepseek':
        body['thinking'] = {'type': thinkingOn ? 'enabled' : 'disabled'};
        if (thinkingOn) body['reasoning_effort'] = effectiveEffort;
      case 'qwen':
        body['enable_thinking'] = thinkingOn;
        if (thinkingOn) body['reasoning_effort'] = effectiveEffort;
      case 'qwen_chat_template':
        body['chat_template_kwargs'] = {
          'enable_thinking': thinkingOn,
          'preserve_thinking': true,
        };
      case 'zai':
        body['thinking'] = thinkingOn
            ? {'type': 'enabled', 'clear_thinking': false}
            : {'type': 'disabled'};
        if (thinkingOn) body['reasoning_effort'] = effectiveEffort;
      case 'openrouter':
        // OpenRouter 用嵌套 reasoning 对象归一化各上游的思考开关；
        // Gemini 2.5 Pro / Gemini 3 / Gemini 4 Argon 不支持关闭思考，不发 none
        if (thinkingOn) {
          body['reasoning'] = {
            'effort': effectiveEffort == 'none' ? 'low' : effectiveEffort,
          };
        } else if (!_isGeminiModel ||
            _normalizedModelLower.startsWith('gemini-2.5-flash')) {
          body['reasoning'] = {'effort': 'none'};
        }
      case 'together':
        body['reasoning'] = {'enabled': thinkingOn};
        if (thinkingOn) body['reasoning_effort'] = effectiveEffort;
      default:
        // OpenAI 风格: 开思考时发送 reasoning_effort，关闭时不发送
        if (thinkingOn) {
          if (_isGoogleOrGemini && effectiveEffort == 'none') {
            if (_isGemini25FlashChatEndpoint()) {
              body['reasoning_effort'] = 'none';
            }
          } else {
            body['reasoning_effort'] = effectiveEffort;
          }
        } else if (effort == 'none' && _isGemini25FlashChatEndpoint()) {
          // Gemini 2.5 Flash distinguishes an omitted provider default from
          // the explicit none value that disables thinking.
          body['reasoning_effort'] = 'none';
        }
    }
  }

  static String? _extractToolCallThoughtSignature(dynamic tc) =>
      ToolCallDeltaAccumulator.extractThoughtSignature(tc);

  /// 内嵌思考标签 (QwQ / Qwen3 等模型把思考过程直接写进 content 流)
  static const String _openThinkTag = ThinkTagStreamSplitter.openTag;
  static const String _closeThinkTag = ThinkTagStreamSplitter.closeTag;

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  }) => streamChatWithOptions(
    messages: messages,
    tools: tools,
    temperature: temperature,
    promptCacheKey: promptCacheKey,
  );

  @override
  Stream<HarnessEvent> streamChatWithOptions({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
    bool disableToolCalling = false,
  }) async* {
    String endpoint = baseUrl.trim();
    if (isInteractionsEndpoint(endpoint)) {
      final interactionsProvider = GoogleInteractionsProvider(
        apiKey: apiKey,
        baseUrl: endpoint,
        modelId: model,
        reasoning: reasoning,
        thinkingEffort: thinkingEffort ?? 'medium',
        promptToolUse: promptToolUse,
        cacheConfig: cacheConfig,
        providerLabel: providerLabel,
        supportsVision: supportsVision,
        streaming: streaming,
        requestStartupTimeout: requestStartupTimeout,
        streamIdleTimeout: streamIdleTimeout,
        client: _client,
      );
      yield* interactionsProvider.streamChatWithOptions(
        messages: messages,
        tools: tools,
        temperature: temperature,
        promptCacheKey: promptCacheKey,
        disableToolCalling: disableToolCalling,
      );
      return;
    }

    final effectiveTools = disableToolCalling ? const <AgentTool>[] : tools;

    if (!endpoint.endsWith('/chat/completions') &&
        !endpoint.endsWith('/responses') &&
        !endpoint.endsWith('/messages')) {
      if (endpoint.endsWith('/')) {
        endpoint = '${endpoint}chat/completions';
      } else {
        endpoint = '$endpoint/chat/completions';
      }
    }

    if (apiKey.trim().isEmpty && !acceptsEmptyApiKey(endpoint)) {
      yield const ErrorEvent(
        '未配置 LLM API Key，请先在右上角设置中填写。',
        code: HarnessErrorCode.apiKeyMissing,
      );
      return;
    }

    final normalizedMessages = normalizeToolCallIds(messages);
    final targetProvider = providerLabel?.trim() ?? '';
    final promptParser = promptToolUse
        ? PromptToolStreamParser(effectiveTools)
        : null;
    if (endpoint.endsWith('/responses')) {
      yield* OpenAiResponsesExecutor(
        apiKey: apiKey,
        model: model,
        reasoning: reasoning,
        thinkingEffort: thinkingEffort,
        cacheConfig: cacheConfig,
        promptToolUse: promptToolUse,
        streaming: streaming,
        client: _client,
        capabilityCache: _capabilityCache,
        isGoogleHost: _isGoogleHost,
        isGoogleOrGemini: _isGoogleOrGemini,
        targetProvider: targetProvider,
        supportsVision: supportsVision,
        shouldOmitTemperature: _shouldOmitResponsesTemperature,
        clampGeminiReasoningEffort: _clampGeminiReasoningEffort,
        requestStartupTimeout: requestStartupTimeout,
        streamIdleTimeout: streamIdleTimeout,
      ).execute(
        endpoint: endpoint,
        messages: normalizedMessages,
        tools: effectiveTools,
        temperature: temperature,
        promptParser: promptParser,
        promptCacheKey: promptCacheKey,
      );
      return;
    }
    if (endpoint.endsWith('/messages')) {
      yield* AnthropicMessagesExecutor(
        apiKey: apiKey,
        model: model,
        reasoning: reasoning,
        thinkingEffort: thinkingEffort,
        cacheConfig: cacheConfig,
        promptToolUse: promptToolUse,
        streaming: streaming,
        client: _client,
        capabilityCache: _capabilityCache,
        targetProvider: targetProvider,
        supportsVision: supportsVision,
        requestStartupTimeout: requestStartupTimeout,
        streamIdleTimeout: streamIdleTimeout,
      ).execute(
        endpoint: endpoint,
        messages: normalizedMessages,
        tools: effectiveTools,
        temperature: temperature,
        promptParser: promptParser,
        promptCacheKey: promptCacheKey,
      );
      return;
    }
    yield* OpenAiChatCompletionsExecutor(
      apiKey: apiKey,
      model: model,
      resolvedThinkingFormat: resolvedThinkingFormat,
      cacheConfig: cacheConfig,
      promptToolUse: promptToolUse,
      streaming: streaming,
      client: _client,
      capabilityCache: _capabilityCache,
      isGoogleHost: _isGoogleHost,
      targetProvider: targetProvider,
      supportsVision: supportsVision,
      shouldOmitTemperature: _shouldOmitTemperature,
      applyThinkingParams: _applyThinkingParams,
      serializeMessages: _serializeMessages,
      emitNonStreamingChat: _emitNonStreamingChat,
      requestStartupTimeout: requestStartupTimeout,
      streamIdleTimeout: streamIdleTimeout,
    ).execute(
      endpoint: endpoint,
      normalizedMessages: normalizedMessages,
      effectiveTools: effectiveTools,
      temperature: temperature,
      promptParser: promptParser,
      promptCacheKey: promptCacheKey,
    );
  }
}
