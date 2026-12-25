import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/harness/providers/endpoint_capability_cache.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/harness/providers/message_transformer.dart';
import 'package:novelai_harness/core/harness/providers/prompt_cache_policy.dart';
import 'package:novelai_harness/core/harness/providers/prompt_tool_codec.dart';
import 'package:novelai_harness/core/harness/providers/provider_http_transport.dart';
import 'package:novelai_harness/core/harness/providers/think_tag_stream_splitter.dart';
import 'package:novelai_harness/core/harness/providers/tool_call_delta_accumulator.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// `POST /v1/chat/completions`：OpenAI 兼容 Chat Completions 协议流式与非流式执行器。
class OpenAiChatCompletionsExecutor {
  final String apiKey;
  final String model;
  final String resolvedThinkingFormat;
  final LlmCacheConfig cacheConfig;
  final bool promptToolUse;
  final bool streaming;
  final http.Client client;
  final EndpointCapabilityCache capabilityCache;
  final bool isGoogleHost;
  final String targetProvider;
  final bool supportsVision;
  final bool Function(String endpoint) shouldOmitTemperature;
  final void Function(Map<String, dynamic> body) applyThinkingParams;
  final List<Map<String, dynamic>> Function(
    List<AgentMessage> messages, {
    required bool replayDeepSeekReasoning,
    Map<Object, String>? preloadedBase64,
  })
  serializeMessages;
  final Stream<HarnessEvent> Function(
    String raw, {
    required PromptToolStreamParser? promptParser,
    required List<AgentMessage> messages,
  })
  emitNonStreamingChat;
  final Duration requestStartupTimeout;
  final Duration streamIdleTimeout;

  OpenAiChatCompletionsExecutor({
    required this.apiKey,
    required this.model,
    required this.resolvedThinkingFormat,
    required this.cacheConfig,
    required this.promptToolUse,
    required this.streaming,
    required this.client,
    EndpointCapabilityCache? capabilityCache,
    required this.isGoogleHost,
    required this.targetProvider,
    required this.supportsVision,
    required this.shouldOmitTemperature,
    required this.applyThinkingParams,
    required this.serializeMessages,
    required this.emitNonStreamingChat,
    this.requestStartupTimeout = ProviderHttpTransport.requestStartupTimeout,
    this.streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
  }) : capabilityCache = capabilityCache ?? EndpointCapabilityCache.shared;

  static bool isSafetyFinishReason(String? reason) {
    final lower = reason?.trim().toLowerCase();
    if (lower == null || lower.isEmpty) return false;
    return const {
      'content_filter',
      'safety',
      'prohibited_content',
      'recitation',
      'blocklist',
      'spii',
    }.contains(lower);
  }

  Stream<HarnessEvent> execute({
    required String endpoint,
    required List<AgentMessage> normalizedMessages,
    required List<AgentTool> effectiveTools,
    required double temperature,
    required PromptToolStreamParser? promptParser,
    String? promptCacheKey,
  }) async* {
    final prepared = await _buildRequestPayload(
      endpoint: endpoint,
      normalizedMessages: normalizedMessages,
      effectiveTools: effectiveTools,
      temperature: temperature,
      promptCacheKey: promptCacheKey,
    );

    final abortTrigger = Completer<void>();
    http.StreamedResponse streamedResponse;
    String? badRequestBody;
    try {
      final initialResponse = await ProviderHttpTransport.sendJsonPost(
        client: client,
        endpoint: endpoint,
        apiKey: apiKey,
        requestBody: prepared.body,
        cacheHeaders: prepared.cacheHeaders,
        timeout: requestStartupTimeout,
        abortTrigger: abortTrigger,
      );
      final (
        response,
        errBody,
      ) = await ProviderHttpTransport.drainRejectedCacheFields(
        initialResponse: initialResponse,
        client: client,
        apiKey: apiKey,
        model: model,
        endpoint: endpoint,
        requestBody: prepared.body,
        cacheHeaders: prepared.cacheHeaders,
        capabilityCache: capabilityCache,
        timeout: requestStartupTimeout,
        abortTrigger: abortTrigger,
      );
      streamedResponse = response;
      badRequestBody = errBody;
    } catch (e) {
      yield ErrorEvent('网络请求异常: $e', transient: true);
      return;
    }
    if (badRequestBody != null) {
      yield ErrorEvent('LLM API 响应错误 (HTTP 400): $badRequestBody');
      return;
    }
    if (streamedResponse.statusCode != 200) {
      yield await ProviderHttpTransport.readHttpErrorEvent(
        streamedResponse,
        timeout: requestStartupTimeout,
        abortTrigger: abortTrigger,
      );
      return;
    }

    if (!streaming) {
      yield* _handleNonStreamingResponse(
        streamedResponse: streamedResponse,
        abortTrigger: abortTrigger,
        promptParser: promptParser,
        normalizedMessages: normalizedMessages,
      );
      return;
    }

    yield* _consumeSseStream(
      streamedResponse: streamedResponse,
      abortTrigger: abortTrigger,
      promptParser: promptParser,
      normalizedMessages: normalizedMessages,
    );
  }

  Future<({Map<String, dynamic> body, Map<String, String> cacheHeaders})>
  _buildRequestPayload({
    required String endpoint,
    required List<AgentMessage> normalizedMessages,
    required List<AgentTool> effectiveTools,
    required double temperature,
    required String? promptCacheKey,
  }) async {
    final transformedMessages = transformMessagesForTarget(
      normalizedMessages,
      targetProvider: targetProvider,
      targetModel: model,
      supportsVision: supportsVision,
      allowImagesInErrorToolResult: true,
    );
    final preloadedBase64 = await preloadMessageImagesBase64(
      transformedMessages,
    );
    final replayDeepSeekReasoning =
        effectiveTools.isNotEmpty && resolvedThinkingFormat == 'deepseek';
    final requestBody = <String, dynamic>{
      'model': isGoogleHost
          ? GoogleInteractionsProvider.normalizeModelId(model)
          : model.trim(),
      'messages': promptToolUse
          ? PromptToolCodec.serialize(
              transformedMessages,
              effectiveTools,
              preloadedBase64: preloadedBase64,
            )
          : serializeMessages(
              transformedMessages,
              replayDeepSeekReasoning: replayDeepSeekReasoning,
              preloadedBase64: preloadedBase64,
            ),
      'stream': streaming,
      'temperature': temperature,
    };
    if (shouldOmitTemperature(endpoint)) {
      requestBody.remove('temperature');
    }
    applyThinkingParams(requestBody);

    if (effectiveTools.isNotEmpty && !promptToolUse) {
      requestBody['tools'] = effectiveTools
          .map((t) => t.toOpenAiFunction())
          .toList();
      if (resolvedThinkingFormat != 'deepseek') {
        requestBody['tool_choice'] = 'auto';
      }
    }

    final cachePolicy = PromptCachePolicy(
      config: cacheConfig,
      endpoint: Uri.parse(endpoint),
      model: model,
    );
    final cacheHeaders = <String, String>{};
    if (endpoint.endsWith('/chat/completions')) {
      if (streaming) {
        requestBody['stream_options'] = {'include_usage': true};
      }
      cachePolicy.apply(requestBody, promptCacheKey);
      cacheHeaders.addAll(cachePolicy.headers(promptCacheKey));
      for (final field in const [
        'prompt_cache_key',
        'prompt_cache_retention',
      ]) {
        if (capabilityCache.isCacheFieldUnsupported(endpoint, model, field)) {
          requestBody.remove(field);
        }
      }
    }
    return (body: requestBody, cacheHeaders: cacheHeaders);
  }

  Stream<HarnessEvent> _handleNonStreamingResponse({
    required http.StreamedResponse streamedResponse,
    required Completer<void> abortTrigger,
    required PromptToolStreamParser? promptParser,
    required List<AgentMessage> normalizedMessages,
  }) async* {
    final String raw;
    try {
      raw = await ProviderHttpTransport.readResponseText(
        streamedResponse,
        timeout: requestStartupTimeout,
        abortTrigger: abortTrigger,
      );
    } catch (e) {
      yield ErrorEvent('网络请求异常: $e', transient: true);
      return;
    }
    yield* emitNonStreamingChat(
      raw,
      promptParser: promptParser,
      messages: normalizedMessages,
    );
  }

  Stream<HarnessEvent> _consumeSseStream({
    required http.StreamedResponse streamedResponse,
    required Completer<void> abortTrigger,
    required PromptToolStreamParser? promptParser,
    required List<AgentMessage> normalizedMessages,
  }) async* {
    final state = _ChatStreamState(promptParser: promptParser);

    try {
      final lineStream = streamedResponse.stream
          .timeout(streamIdleTimeout)
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());

      await for (final line in lineStream) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith(':')) continue;
        if (!trimmed.startsWith('data:')) continue;

        final data = trimmed.substring(5).trim();
        if (data == '[DONE]') {
          state.streamCompleted = true;
          break;
        }
        await for (final evt in _processSseDataPayload(data, state)) {
          yield evt;
        }
      }

      await for (final evt in _finalizeSseStream(
        state: state,
        promptParser: promptParser,
        normalizedMessages: normalizedMessages,
      )) {
        yield evt;
      }
    } on FormatException catch (e) {
      yield ErrorEvent('工具调用格式错误: ${e.message}');
    } catch (e) {
      if (e is TimeoutException && !abortTrigger.isCompleted) {
        abortTrigger.complete();
      }
      yield ErrorEvent('解析流式数据异常: $e', transient: true);
    }

    // 整条流只发一次 usage (含异常中断路径: 已消耗的 token 仍应入账)
    final finalUsage = state.latestUsage;
    if (finalUsage != null) {
      yield UsageEvent(finalUsage);
    }
  }

  Stream<HarnessEvent> _processSseDataPayload(
    String data,
    _ChatStreamState state,
  ) async* {
    Map<String, dynamic> json;
    try {
      json = jsonDecode(data) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final choices = json['choices'] as List<dynamic>?;
    final firstChoice = choices != null && choices.isNotEmpty
        ? choices.first
        : null;
    if (firstChoice is Map && firstChoice['finish_reason'] is String) {
      state.finishReason = firstChoice['finish_reason'] as String;
      state.streamCompleted = true;
    }
    final usageJson = json['usage'] is Map
        ? json['usage']
        : firstChoice is Map
        ? firstChoice['usage']
        : null;
    if (usageJson is Map<String, dynamic>) {
      final usage = TokenUsage.fromOpenAiJson(usageJson);
      if (usage.total > 0) {
        state.latestUsage = usage;
      }
    }

    if (choices == null || choices.isEmpty) return;
    final first = choices[0];
    final delta = first is Map<Object?, Object?>
        ? first['delta'] as Map<String, dynamic>?
        : null;
    if (delta == null) return;

    final deltaSig = ToolCallDeltaAccumulator.extractThoughtSignature(delta);
    if (deltaSig != null) {
      yield ThoughtSignatureEvent(deltaSig);
    }

    for (final key in const [
      'reasoning_content',
      'reasoning',
      'reasoning_text',
    ]) {
      final raw = delta[key];
      if (raw is String && raw.isNotEmpty) {
        state.emittedThoughts = true;
        yield ThoughtDeltaEvent(raw);
        break;
      }
    }

    final deltaRefusal = delta['refusal'];
    if (deltaRefusal is String && deltaRefusal.isNotEmpty) {
      state.refusalBuffer.write(deltaRefusal);
    }

    if (delta.containsKey('content') && delta['content'] != null) {
      final contentDelta = delta['content'] as String;
      for (final segment in state.thinkSplitter.add(contentDelta)) {
        yield* _emitThinkSegment(segment, state);
      }
    }

    if (!promptToolUse && delta['tool_calls'] is List) {
      final sigs = state.toolCalls.addDeltas(
        delta['tool_calls'] as List<dynamic>,
      );
      for (final sig in sigs) {
        yield ThoughtSignatureEvent(sig);
      }
    }
  }

  Stream<HarnessEvent> _emitThinkSegment(
    ThinkTagSegment segment,
    _ChatStreamState state,
  ) async* {
    if (segment.isThought) {
      state.emittedThoughts = true;
      yield ThoughtDeltaEvent(segment.text);
    } else {
      for (final evt in state.emitContent(segment.text)) {
        yield evt;
      }
    }
  }

  Stream<HarnessEvent> _finalizeSseStream({
    required _ChatStreamState state,
    required PromptToolStreamParser? promptParser,
    required List<AgentMessage> normalizedMessages,
  }) async* {
    final flushed = state.thinkSplitter.flush();
    if (flushed != null) {
      yield* _emitThinkSegment(flushed, state);
    }

    if (promptParser != null) {
      if (state.promptParseError != null) throw state.promptParseError!;
      if (!state.streamCompleted) {
        throw StateError('提示词工具调用响应流提前结束，未执行。');
      }
      if (state.finishReason == 'length' ||
          isSafetyFinishReason(state.finishReason)) {
        throw FormatException('提示词工具调用响应未完整生成 (${state.finishReason})，未执行。');
      }
      for (final evt in promptParser.finish()) {
        yield evt;
      }
    }

    final truncatedByLength = state.finishReason == 'length';
    if (truncatedByLength) {
      yield const ResponseTruncatedEvent('length');
    }
    final completedCalls = <ToolCall>[
      ...?promptParser?.calls,
      ...state.toolCalls.buildToolCalls(truncatedByLength: truncatedByLength),
    ];

    final refusal = state.refusalBuffer.toString().trim();
    if (refusal.isNotEmpty && completedCalls.isEmpty && !state.emittedContent) {
      yield ErrorEvent(
        '模型拒绝回答: $refusal',
        code: HarnessErrorCode.modelRequestFailed,
      );
      return;
    }
    if (isSafetyFinishReason(state.finishReason) &&
        completedCalls.isEmpty &&
        !state.emittedContent &&
        !state.emittedThoughts) {
      yield ErrorEvent(
        '模型响应被安全策略拦截 (${state.finishReason})。建议将敏感提示词或细节描述放入工具参数（如 update_studio_parameters / run_pipeline）执行，正文中只保留中性回复。',
        code: HarnessErrorCode.modelRequestFailed,
      );
      return;
    }
    if (completedCalls.isNotEmpty) {
      for (final call in ProviderHttpTransport.normalizePendingToolCalls(
        normalizedMessages,
        completedCalls,
      )) {
        yield ToolCallEvent(call);
      }
    }
  }
}

class _ChatStreamState {
  final PromptToolStreamParser? promptParser;
  final ThinkTagStreamSplitter thinkSplitter = ThinkTagStreamSplitter();
  final ToolCallDeltaAccumulator toolCalls = ToolCallDeltaAccumulator();
  final StringBuffer refusalBuffer = StringBuffer();
  bool streamCompleted = false;
  String? finishReason;
  bool emittedContent = false;
  bool emittedThoughts = false;
  FormatException? promptParseError;
  TokenUsage? latestUsage;

  _ChatStreamState({required this.promptParser});

  List<ContentDeltaEvent> emitContent(String text) {
    if (promptParseError != null) return const [];
    try {
      final events = promptParser?.add(text) ?? [ContentDeltaEvent(text)];
      if (events.isNotEmpty) emittedContent = true;
      return events;
    } on FormatException catch (error) {
      promptParseError = error;
      return const [];
    }
  }
}
