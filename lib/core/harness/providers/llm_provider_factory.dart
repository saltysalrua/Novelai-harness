import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/harness/providers/endpoint_capability_cache.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/providers/openai_provider.dart';
import 'package:novelai_harness/core/harness/providers/provider_endpoint_helpers.dart'
    as endpoint_helpers;

/// 根据配置端点协议装配具体的 [LlmProvider] 实现，避免业务层耦合协议分流细节。
class LlmProviderFactory {
  static bool isInteractionsEndpoint(String baseUrl) =>
      endpoint_helpers.isInteractionsEndpoint(baseUrl);

  static LlmProvider create({
    required String baseUrl,
    required String apiKey,
    required String model,
    bool reasoning = false,
    String? thinkingEffort,
    String? thinkingParamFormat,
    LlmCacheConfig cacheConfig = const LlmCacheConfig(),
    String? providerLabel,
    bool supportsVision = true,
    bool promptToolUse = false,
    bool streaming = true,
    http.Client? client,
    EndpointCapabilityCache? capabilityCache,
  }) {
    final endpoint = baseUrl.trim();
    if (isInteractionsEndpoint(endpoint)) {
      return GoogleInteractionsProvider(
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
        client: client,
      );
    }
    return OpenAiCompatibleProvider(
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
      reasoning: reasoning,
      thinkingEffort: thinkingEffort,
      thinkingParamFormat: thinkingParamFormat,
      cacheConfig: cacheConfig,
      providerLabel: providerLabel,
      supportsVision: supportsVision,
      promptToolUse: promptToolUse,
      streaming: streaming,
      client: client,
      capabilityCache: capabilityCache,
    );
  }
}
