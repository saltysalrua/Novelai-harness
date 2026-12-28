import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/harness/providers/anthropic_messages.dart';
import 'package:novelai_harness/core/harness/providers/endpoint_capability_cache.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/harness/providers/message_transformer.dart';
import 'package:novelai_harness/core/harness/providers/openai_responses.dart';
import 'package:novelai_harness/core/harness/providers/prompt_cache_policy.dart';
import 'package:novelai_harness/core/harness/providers/prompt_tool_codec.dart';
import 'package:novelai_harness/core/harness/providers/provider_http_transport.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 三个 LLM 协议执行器共用的不可变请求/传输配置。
class ProtocolExecutorConfig {
  final String apiKey;
  final String model;
  final LlmCacheConfig cacheConfig;
  final bool promptToolUse;
  final bool streaming;
  final http.Client client;
  final EndpointCapabilityCache capabilityCache;
  final String targetProvider;
  final bool supportsVision;
  final Duration requestStartupTimeout;
  final Duration streamIdleTimeout;

  ProtocolExecutorConfig({
    required this.apiKey,
    required this.model,
    required this.cacheConfig,
    required this.promptToolUse,
    required this.streaming,
    required this.client,
    EndpointCapabilityCache? capabilityCache,
    this.targetProvider = '',
    this.supportsVision = true,
    this.requestStartupTimeout = ProviderHttpTransport.requestStartupTimeout,
    this.streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
  }) : capabilityCache = capabilityCache ?? EndpointCapabilityCache.instance;
}

/// `POST /v1/messages`：Anthropic Messages 协议流式与非流式执行器。
class AnthropicMessagesExecutor {
  final ProtocolExecutorConfig config;
  final bool reasoning;
  final String? thinkingEffort;

  const AnthropicMessagesExecutor({
    required this.config,
    required this.reasoning,
    required this.thinkingEffort,
  });

  Stream<HarnessEvent> execute({
    required String endpoint,
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    required double temperature,
    required PromptToolStreamParser? promptParser,
    String? promptCacheKey,
  }) async* {
    final transformedMessages = transformMessagesForTarget(
      messages,
      targetProvider: config.targetProvider,
      targetModel: config.model,
      supportsVision: config.supportsVision,
      allowImagesInErrorToolResult: false,
    );
    final preloadedBase64 = await preloadMessageImagesBase64(
      transformedMessages,
    );
    final requestBody = AnthropicMessages.buildRequestBody(
      model: config.model.trim(),
      messages: transformedMessages,
      tools: tools,
      temperature: temperature,
      reasoning: reasoning,
      thinkingEffort: thinkingEffort,
      promptToolUse: config.promptToolUse,
      stream: config.streaming,
      preloadedBase64: preloadedBase64,
    );
    final cachePolicy = PromptCachePolicy(
      config: config.cacheConfig,
      endpoint: Uri.parse(endpoint),
      model: config.model,
    );
    final cacheHeaders = cachePolicy.headers(promptCacheKey);
    // 只套用 Anthropic cache_control。OpenAI 的 prompt_cache_key 不是 Messages 字段。
    if (cachePolicy.mode == LlmCacheMode.anthropic &&
        requestBody['messages'] is List) {
      cachePolicy.apply(requestBody, promptCacheKey);
      if (requestBody['tools'] case final List<Object?> rawTools
          when config.capabilityCache.isCacheFieldUnsupported(
            endpoint,
            config.model,
            'tools.cache_control',
          )) {
        requestBody['tools'] = [
          for (final tool in rawTools)
            if (tool case final Map<Object?, Object?> toolMap)
              Map<String, dynamic>.from(toolMap)..remove('cache_control')
            else
              tool,
        ];
      }
    }

    final abortTrigger = Completer<void>();
    final result = await ProviderHttpTransport.sendJsonPostWithCacheDrain(
      client: config.client,
      endpoint: endpoint,
      apiKey: config.apiKey,
      model: config.model,
      requestBody: requestBody,
      cacheHeaders: cacheHeaders,
      capabilityCache: config.capabilityCache,
      timeout: config.requestStartupTimeout,
      abortTrigger: abortTrigger,
    );
    if (result.error != null) {
      yield result.error!;
      return;
    }
    final streamedResponse = result.response!;

    final parser = AnthropicMessagesStreamParser();
    yield* ProviderHttpTransport.executeSseOrJsonProtocolStream(
      streamedResponse: streamedResponse,
      messages: messages,
      promptParser: promptParser,
      completionMarker: 'message_stop',
      prematureEndMessage: 'Anthropic 响应流提前结束，未执行工具调用。',
      streamIdleTimeout: config.streamIdleTimeout,
      abortTrigger: abortTrigger,
      onSseJson: (json, eventType) => parser.add(json, eventType: eventType),
      onSseFinish: parser.finish,
      parseNonSseJson: (json) {
        final completion = AnthropicMessages.parseResponse(json);
        return (
          error: completion.error,
          transientError: completion.transientError,
          reasoningRecords: completion.reasoningRecords,
          reasoning: completion.reasoning,
          thoughtSignatures: [
            for (final record in completion.reasoningRecords)
              if (record.signature != null && record.signature!.isNotEmpty)
                record.signature!,
          ],
          text: completion.text,
          toolCalls: completion.toolCalls,
          usage: completion.usage,
          truncatedReason: completion.truncatedReason,
        );
      },
    );
  }
}

/// `POST /v1/responses`：OpenAI Responses 协议流式与非流式执行器。
class OpenAiResponsesExecutor {
  final ProtocolExecutorConfig config;
  final bool reasoning;
  final String? thinkingEffort;
  final bool isGoogleHost;
  final bool isGoogleOrGemini;
  final bool Function(String endpoint, String? effort) shouldOmitTemperature;
  final String Function(String effort) clampGeminiReasoningEffort;

  const OpenAiResponsesExecutor({
    required this.config,
    required this.reasoning,
    required this.thinkingEffort,
    required this.isGoogleHost,
    required this.isGoogleOrGemini,
    required this.shouldOmitTemperature,
    required this.clampGeminiReasoningEffort,
  });

  String? _responsesReasoningEffort() {
    if (!reasoning) return null;
    final effort = thinkingEffort?.trim();
    if (effort == null || effort.isEmpty) return null;
    final effective = isGoogleOrGemini
        ? clampGeminiReasoningEffort(effort)
        : effort;
    if (isGoogleOrGemini && effective == 'none') return null;
    return effective;
  }

  Stream<HarnessEvent> execute({
    required String endpoint,
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    required double temperature,
    required PromptToolStreamParser? promptParser,
    String? promptCacheKey,
  }) async* {
    // 先算出思考强度：非空时官方推理模型不接受 temperature。
    final effort = _responsesReasoningEffort();
    final transformedMessages = transformMessagesForTarget(
      messages,
      targetProvider: config.targetProvider,
      targetModel: config.model,
      supportsVision: config.supportsVision,
      allowImagesInErrorToolResult: true,
    );
    final preloadedBase64 = await preloadMessageImagesBase64(
      transformedMessages,
    );
    final requestBody = OpenAiResponses.buildRequestBody(
      model: isGoogleHost
          ? GoogleInteractionsProvider.normalizeModelId(config.model)
          : config.model.trim(),
      messages: transformedMessages,
      tools: tools,
      preloadedBase64: preloadedBase64,
      temperature: temperature,
      stream: config.streaming,
      reasoningEffort: effort,
      includeEncryptedReasoning: reasoning,
      includeTemperature: !shouldOmitTemperature(endpoint, effort),
      promptToolUse: config.promptToolUse,
    );
    // 该端点+模型曾拒绝 include 参数时不再附带（推理回放退化为明文/已存项）。
    if (config.capabilityCache.isEncryptedReasoningUnsupported(
      endpoint,
      config.model,
    )) {
      requestBody.remove('include');
    }

    // 提示缓存：仅 openai 模式在 Responses 请求体上写 prompt_cache_key /
    // prompt_cache_retention；anthropic 模式的 apply 依赖 body['messages']。
    final cachePolicy = PromptCachePolicy(
      config: config.cacheConfig,
      endpoint: Uri.parse(endpoint),
      model: config.model,
    );
    final cacheHeaders = <String, String>{};
    if (cachePolicy.mode == LlmCacheMode.openai) {
      cachePolicy.apply(requestBody, promptCacheKey);
      cacheHeaders.addAll(cachePolicy.headers(promptCacheKey));
      for (final field in const [
        'prompt_cache_key',
        'prompt_cache_retention',
      ]) {
        if (config.capabilityCache.isCacheFieldUnsupported(
          endpoint,
          config.model,
          field,
        )) {
          requestBody.remove(field);
        }
      }
    }

    final abortTrigger = Completer<void>();
    final result = await ProviderHttpTransport.sendJsonPostWithCacheDrain(
      client: config.client,
      endpoint: endpoint,
      apiKey: config.apiKey,
      model: config.model,
      requestBody: requestBody,
      cacheHeaders: cacheHeaders,
      capabilityCache: config.capabilityCache,
      timeout: config.requestStartupTimeout,
      abortTrigger: abortTrigger,
    );
    if (result.error != null) {
      yield result.error!;
      return;
    }
    final streamedResponse = result.response!;

    final parser = OpenAiResponsesStreamParser();
    yield* ProviderHttpTransport.executeSseOrJsonProtocolStream(
      streamedResponse: streamedResponse,
      messages: messages,
      promptParser: promptParser,
      completionMarker: 'response.completed',
      prematureEndMessage: 'Responses 响应流提前结束，未执行工具调用。',
      streamIdleTimeout: config.streamIdleTimeout,
      abortTrigger: abortTrigger,
      onSseJson: (json, eventType) => parser.add(json, eventType: eventType),
      onSseFinish: parser.finish,
      parseNonSseJson: (json) {
        final completion = OpenAiResponses.parseResponse(json);
        return (
          error: completion.error,
          transientError: completion.transientError,
          reasoningRecords: completion.reasoningRecords,
          reasoning: completion.reasoning,
          thoughtSignatures: const <String>[],
          text: completion.text,
          toolCalls: completion.toolCalls,
          usage: completion.usage,
          truncatedReason: null,
        );
      },
    );
  }
}
