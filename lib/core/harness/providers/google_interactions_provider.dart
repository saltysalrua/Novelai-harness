import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/providers/llm_cache_config.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/providers/message_transformer.dart';
import 'package:novelai_harness/core/harness/providers/prompt_cache_policy.dart';
import 'package:novelai_harness/core/harness/providers/prompt_tool_codec.dart';
import 'package:novelai_harness/core/harness/providers/provider_http_transport.dart';
import 'package:novelai_harness/core/harness/providers/tool_call_ids.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/http_protocol_helpers.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/core/utils/llm_endpoint_normalizer.dart';

part 'google_interactions_parser.dart';
part 'google_interactions_schema.dart';

/// Google Gemini Interactions API 提供商 (`/v1beta/interactions` / `/v1/interactions`)。
///
/// 原生支持 Gemini 4 Argon / Gemini 3.8 / Gemini 2.5 系列的：
/// - `input` Step 序列 (`user_input` / `system_input` / `thought` / `model_output` / `function_call` / `function_result`)
/// - `system_input` 中段系统指令与动态工具增删 (`added_tools` / `removed_tools`)，保前序前缀缓存
/// - `generation_config` (`thinking_level` / `thinking_summaries` / `tool_choice`)
/// - `thought_signature` 跨轮次无损回传 (签名仅存于 thought 步的 signature 字段，
///   function_call 步携带 thought_signature 会被 400 拒绝)
/// - SSE 流式事件 (`step.start` / `step.delta` / `step.stop` / `interaction.completed`) 与非流式 JSON 兜底
class GoogleInteractionsProvider
    implements LlmProvider, LlmRequestOverhead, LlmMidConversationCapable {
  /// 官方文档指定的跳过签名校验哑值：客户端未捕获到真实签名时
  /// (旧历史/异构模型/摘要削减) 填入该值跳过当前轮的签名强制校验。
  /// 探针实证 (2026-12, gemini-4-hydrogen)：thought 步携带该值可通过校验。
  static const String _kSkipThoughtSignatureValidator =
      'skip_thought_signature_validator';

  final String apiKey;
  final String baseUrl;
  @override
  final String modelId;

  /// 是否启用深度思考 (Reasoning / Thinking)
  final bool reasoning;

  /// 思考强度等级 (low / medium / high)
  final String thinkingEffort;

  /// 是否将工具调用编码为提示词文本
  final bool promptToolUse;

  /// 关闭后请求非流式 Interaction，并解析完整 JSON。
  final bool streaming;

  final LlmCacheConfig cacheConfig;
  final String? providerLabel;
  final bool supportsVision;
  final http.Client _client;
  final bool _ownsClient;
  final Duration requestStartupTimeout;
  final Duration streamIdleTimeout;

  GoogleInteractionsProvider({
    required this.apiKey,
    this.baseUrl =
        'https://generativelanguage.googleapis.com/v1beta/interactions',
    this.modelId = 'gemini-4-argon',
    this.reasoning = true,
    this.thinkingEffort = 'medium',
    this.promptToolUse = false,
    this.streaming = true,
    this.cacheConfig = const LlmCacheConfig(),
    this.providerLabel,
    this.supportsVision = true,
    this.requestStartupTimeout = ProviderHttpTransport.requestStartupTimeout,
    this.streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  @override
  void close() {
    if (_ownsClient) _client.close();
  }

  @override
  String get requestProtocolPrompt =>
      promptToolUse ? PromptToolCodec.instructions : '';

  /// 当前模型是否支持 Google Interactions API 中段 `system_input` 与动态工具变更。
  /// 探针实证 (2026-12-05, /v1beta/interactions)：gemini-4-hydrogen / gemini-4-argon
  /// 在无状态全量 `input` 回放中均原生支持 `system_input`（含 `added_tools` / `removed_tools`）。
  static bool supportsMidConversationSystemInputForModel(String modelId) {
    final lower = normalizeModelId(modelId).toLowerCase();
    return lower.startsWith('gemini-4');
  }

  @override
  bool get supportsMidConversationSystemInput =>
      !promptToolUse && supportsMidConversationSystemInputForModel(modelId);

  /// 规范化发送给 Google Interactions API 的模型 ID (剥离前导 `models/`)
  static String normalizeModelId(String rawModelId) {
    final trimmed = rawModelId.trim();
    if (trimmed.startsWith('models/')) {
      return trimmed.substring('models/'.length);
    }
    return trimmed;
  }

  /// 解析最终 `/interactions` 端点地址
  static String resolveEndpointUrl(String rawBaseUrl) =>
      normalizeGoogleInteractionsEndpoint(rawBaseUrl);

  /// 将本应用六档思考强度收敛为 Google Interactions API 支持的等级
  static String resolveThinkingLevel(
    String rawEffort, {
    required String modelId,
    required bool reasoning,
  }) {
    final lowerModel = normalizeModelId(modelId).toLowerCase();
    final supportsMinimal =
        lowerModel.contains('flash') &&
        !lowerModel.contains('gemini-3.8-flash');
    if (!reasoning) {
      return supportsMinimal ? 'minimal' : 'low';
    }
    return switch (rawEffort) {
      'none' || 'off' || 'minimal' => supportsMinimal ? 'minimal' : 'low',
      'low' => 'low',
      'medium' => 'medium',
      'high' || 'xhigh' || 'max' => 'high',
      _ => 'medium',
    };
  }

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
    if (apiKey.trim().isEmpty) {
      yield const ErrorEvent(
        '未配置 LLM API Key，请先在右上角设置中填写。',
        code: HarnessErrorCode.apiKeyMissing,
      );
      return;
    }

    final endpoint = resolveEndpointUrl(baseUrl);
    final uri = Uri.parse(endpoint);
    final isOfficialGoogle = uri.host == 'generativelanguage.googleapis.com';

    final normalizedMessages = transformMessagesForTarget(
      normalizeToolCallIds(messages),
      targetProvider: providerLabel?.trim() ?? '',
      targetModel: modelId,
      supportsVision: supportsVision,
      allowImagesInErrorToolResult: true,
    );
    final preloadedBase64 = await preloadMessageImagesBase64(
      normalizedMessages,
    );
    final requestBody = buildRequestBody(
      messages: normalizedMessages,
      tools: tools,
      modelId: modelId,
      reasoning: reasoning,
      thinkingEffort: thinkingEffort,
      promptToolUse: promptToolUse,
      temperature: temperature,
      stream: streaming,
      disableToolCalling: disableToolCalling,
      preloadedBase64: preloadedBase64,
    );

    final cachePolicy = PromptCachePolicy(
      config: cacheConfig,
      endpoint: uri,
      model: modelId,
    );

    final abortTrigger = Completer<void>();
    final request = http.AbortableRequest(
      'POST',
      uri,
      abortTrigger: abortTrigger.future,
    );
    request.headers['Content-Type'] = 'application/json';
    request.headers['Accept'] = streaming
        ? 'text/event-stream'
        : 'application/json';
    final trimmedKey = apiKey.trim();
    request.headers['x-goog-api-key'] = trimmedKey;
    if (!isOfficialGoogle) {
      request.headers['Authorization'] = 'Bearer $trimmedKey';
      request.headers.addAll(cachePolicy.headers(promptCacheKey));
    }
    request.body = await jsonEncodeIsolated(requestBody);

    try {
      final response = await ProviderHttpTransport.sendAbortable(
        client: _client,
        request: request,
        abortTrigger: abortTrigger,
        timeout: requestStartupTimeout,
      );

      if (response.statusCode != 200) {
        final errorBody = await ProviderHttpTransport.readResponseText(
          response,
          timeout: requestStartupTimeout,
          abortTrigger: abortTrigger,
          timeoutMessage: '读取错误响应超时',
        );
        final status = response.statusCode;
        final retrySignals = ProviderHttpTransport.parseRetryHeaders(
          response.headers,
        );
        final isTransient =
            retrySignals.serverShouldRetry ??
            ProviderHttpTransport.isTransientStatus(status);
        final summary = ProviderHttpTransport.summarizeHttpErrorBody(
          status,
          _extractErrorMessage(errorBody),
        );
        yield ErrorEvent(
          'LLM API 响应错误 (HTTP $status): $summary',
          transient: isTransient,
          retryAfter: retrySignals.retryAfter,
          serverShouldRetry: retrySignals.serverShouldRetry,
        );
        return;
      }

      yield* _parseStreamOrJsonResponse(
        response,
        normalizedMessages: normalizedMessages,
        tools: tools,
        abortTrigger: abortTrigger,
      );
    } on TimeoutException catch (e) {
      yield ErrorEvent('网络请求异常: $e', transient: true);
    } catch (e) {
      yield ErrorEvent('网络请求异常: $e', transient: true);
    }
  }

  /// 构建 Google Interactions API 请求体 (供单测直接校验与复用)
  static Map<String, dynamic> buildRequestBody({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    required String modelId,
    required bool reasoning,
    required String thinkingEffort,
    required bool promptToolUse,
    double? temperature,
    bool stream = true,
    bool disableToolCalling = false,
    Map<Object, String>? preloadedBase64,
  }) {
    final normalizedMessages = normalizeToolCallIds(messages);
    final supportsMidSystem = supportsMidConversationSystemInputForModel(
      modelId,
    );
    final systemSegments = <String>[];
    final inputSteps = <Map<String, dynamic>>[];
    final toolSchemas = GoogleInteractionsSchemaAdapter.collectToolSchemas(
      tools: tools,
      messages: normalizedMessages,
    );
    final effectiveTopTools = <String, Map<String, dynamic>>{
      for (final t in tools)
        t.name: GoogleInteractionsSchemaAdapter.buildFunctionDeclaration(
          name: t.name,
          description: t.description,
          parameters: t.parameters,
        ),
    };

    if (promptToolUse) {
      _appendPromptToolSteps(
        normalizedMessages: normalizedMessages,
        tools: tools,
        preloadedBase64: preloadedBase64,
        supportsMidSystem: supportsMidSystem,
        systemSegments: systemSegments,
        inputSteps: inputSteps,
      );
    } else {
      _appendNativeSteps(
        normalizedMessages: normalizedMessages,
        preloadedBase64: preloadedBase64,
        supportsMidSystem: supportsMidSystem,
        systemSegments: systemSegments,
        inputSteps: inputSteps,
        effectiveTopTools: effectiveTopTools,
        toolSchemas: toolSchemas,
      );
    }

    final resolvedTools = effectiveTopTools.values.toList();
    final generationConfig = <String, dynamic>{
      'thinking_level': resolveThinkingLevel(
        thinkingEffort,
        modelId: modelId,
        reasoning: reasoning,
      ),
      'thinking_summaries': reasoning ? 'auto' : 'none',
      'temperature': ?temperature,
      if (resolvedTools.isNotEmpty && !promptToolUse)
        'tool_choice': disableToolCalling ? 'none' : 'auto',
    };

    return <String, dynamic>{
      'model': normalizeModelId(modelId),
      if (systemSegments.isNotEmpty)
        'system_instruction': systemSegments.join('\n\n'),
      'input': inputSteps,
      if (resolvedTools.isNotEmpty && !promptToolUse) 'tools': resolvedTools,
      'generation_config': generationConfig,
      'stream': stream,
    };
  }

  static bool _canEmitInlineMidSystem(
    List<Map<String, dynamic>> inputSteps, {
    required bool beforeUserInput,
    required bool supportsMidSystem,
  }) {
    final prevType = inputSteps.isEmpty
        ? null
        : inputSteps.last['type'] as String?;
    return beforeUserInput &&
        supportsMidSystem &&
        (prevType == null || prevType == 'model_output');
  }

  static void _appendPromptToolSteps({
    required List<AgentMessage> normalizedMessages,
    required List<AgentTool> tools,
    required Map<Object, String>? preloadedBase64,
    required bool supportsMidSystem,
    required List<String> systemSegments,
    required List<Map<String, dynamic>> inputSteps,
  }) {
    final serialized = PromptToolCodec.serialize(
      normalizedMessages,
      tools,
      preloadedBase64: preloadedBase64,
    );
    var sawConversationStep = false;
    final pendingPromptSystemTexts = <String>[];

    void flushPromptSystem({required bool beforeUserInput}) {
      if (pendingPromptSystemTexts.isEmpty) return;
      final joined = pendingPromptSystemTexts.join('\n\n');
      if (_canEmitInlineMidSystem(
        inputSteps,
        beforeUserInput: beforeUserInput,
        supportsMidSystem: supportsMidSystem,
      )) {
        inputSteps.add({
          'type': 'system_input',
          'content': [
            {'type': 'text', 'text': joined},
          ],
        });
      } else {
        systemSegments.add(joined);
      }
      pendingPromptSystemTexts.clear();
    }

    for (final item in serialized) {
      final role = item['role'] as String? ?? '';
      final content = item['content'];
      if (role == 'system') {
        if (content is String && content.trim().isNotEmpty) {
          if (!sawConversationStep && systemSegments.isEmpty) {
            systemSegments.add(content);
          } else {
            pendingPromptSystemTexts.add(content.trim());
          }
        }
      } else if (role == 'assistant') {
        sawConversationStep = true;
        final text = content is String ? content : '';
        if (text.isNotEmpty) {
          inputSteps.add({
            'type': 'model_output',
            'content': [
              {'type': 'text', 'text': text},
            ],
          });
        }
      } else if (role == 'user') {
        sawConversationStep = true;
        final parts = _extractPromptUserParts(content);
        if (parts.isNotEmpty) {
          flushPromptSystem(beforeUserInput: true);
          inputSteps.add({'type': 'user_input', 'content': parts});
        }
      }
    }
    flushPromptSystem(beforeUserInput: false);
  }

  static List<Map<String, dynamic>> _extractPromptUserParts(Object? content) {
    final parts = <Map<String, dynamic>>[];
    if (content is String) {
      parts.add({'type': 'text', 'text': content});
      return parts;
    }
    if (content is! List) return parts;
    for (final block in content) {
      if (block is! Map) continue;
      if (block['type'] == 'text') {
        parts.add({'type': 'text', 'text': block['text'] ?? ''});
      } else if (block['type'] == 'image_url') {
        final imageUrl = block['image_url'];
        final url = imageUrl is Map ? imageUrl['url'] as String? : null;
        final parsed = parseDataUrl(url);
        if (parsed != null) {
          parts.add({
            'type': 'image',
            'data': parsed.payload,
            'mime_type': parsed.mimeType,
          });
        }
      }
    }
    return parts;
  }

  static void _appendNativeSteps({
    required List<AgentMessage> normalizedMessages,
    required Map<Object, String>? preloadedBase64,
    required bool supportsMidSystem,
    required List<String> systemSegments,
    required List<Map<String, dynamic>> inputSteps,
    required Map<String, Map<String, dynamic>> effectiveTopTools,
    required Map<String, Map<String, dynamic>> toolSchemas,
  }) {
    final toolNameByCallId = <String, String>{};
    final pendingCallIds = <String>[];
    final pendingToolImageParts = <Map<String, dynamic>>[];
    final pendingSystemTexts = <String>[];
    final pendingRemovedTools = <String>[];
    final pendingAddedTools = <String, Map<String, dynamic>>{};
    var sawConversationStep = false;

    void flushPendingMidSystem({required bool beforeUserInput}) {
      _flushNativeMidSystem(
        beforeUserInput: beforeUserInput,
        supportsMidSystem: supportsMidSystem,
        inputSteps: inputSteps,
        systemSegments: systemSegments,
        effectiveTopTools: effectiveTopTools,
        pendingSystemTexts: pendingSystemTexts,
        pendingRemovedTools: pendingRemovedTools,
        pendingAddedTools: pendingAddedTools,
      );
    }

    void flushToolImages() {
      if (pendingToolImageParts.isEmpty) return;
      inputSteps.add({
        'type': 'user_input',
        'content': [
          {'type': 'text', 'text': '以下是前面工具结果附带的图片，请直接查看。'},
          ...pendingToolImageParts,
        ],
      });
      pendingToolImageParts.clear();
    }

    for (final msg in normalizedMessages) {
      if (msg.role != AgentRole.tool) {
        flushToolImages();
      }
      switch (msg.role) {
        case AgentRole.system:
          if (!sawConversationStep &&
              !msg.hasMidConversationTools &&
              !msg.isUserSystemInstruction) {
            if (msg.content.trim().isNotEmpty) {
              systemSegments.add(msg.content);
            }
          } else {
            _absorbNativeMidSystem(
              msg,
              pendingSystemTexts: pendingSystemTexts,
              pendingRemovedTools: pendingRemovedTools,
              pendingAddedTools: pendingAddedTools,
            );
          }

        case AgentRole.user:
          sawConversationStep = true;
          flushPendingMidSystem(beforeUserInput: true);
          inputSteps.add(_buildUserInputStep(msg, preloadedBase64));

        case AgentRole.assistant:
          sawConversationStep = true;
          _appendAssistantSteps(
            msg,
            inputSteps: inputSteps,
            toolNameByCallId: toolNameByCallId,
            pendingCallIds: pendingCallIds,
            toolSchemas: toolSchemas,
          );

        case AgentRole.tool:
          sawConversationStep = true;
          _appendToolResultStep(
            msg,
            preloadedBase64: preloadedBase64,
            inputSteps: inputSteps,
            toolNameByCallId: toolNameByCallId,
            pendingCallIds: pendingCallIds,
            pendingToolImageParts: pendingToolImageParts,
          );
      }
    }
    flushToolImages();
    flushPendingMidSystem(beforeUserInput: false);
  }

  static void _absorbNativeMidSystem(
    AgentMessage msg, {
    required List<String> pendingSystemTexts,
    required List<String> pendingRemovedTools,
    required Map<String, Map<String, dynamic>> pendingAddedTools,
  }) {
    final trimmed = msg.content.trim();
    if (trimmed.isNotEmpty) {
      pendingSystemTexts.add(trimmed);
    }
    for (final rawName in msg.removedToolNames) {
      final name = rawName.trim();
      if (name.isEmpty) continue;
      pendingAddedTools.remove(name);
      if (!pendingRemovedTools.contains(name)) {
        pendingRemovedTools.add(name);
      }
    }
    for (final spec in msg.addedTools) {
      pendingAddedTools[spec.name] =
          GoogleInteractionsSchemaAdapter.buildFunctionDeclaration(
            name: spec.name,
            description: spec.description,
            parameters: spec.parameters,
          );
    }
  }

  // 探针实证 (2026-12-05, gemini-4-hydrogen / gemini-4-argon):
  // system_input 必须紧贴在 user_input 之前，且绝不能紧跟 function_result
  // (否则返回 HTTP 400 invalid_request)。不满足前置条件或旧模型时安全折叠到顶层。
  static void _flushNativeMidSystem({
    required bool beforeUserInput,
    required bool supportsMidSystem,
    required List<Map<String, dynamic>> inputSteps,
    required List<String> systemSegments,
    required Map<String, Map<String, dynamic>> effectiveTopTools,
    required List<String> pendingSystemTexts,
    required List<String> pendingRemovedTools,
    required Map<String, Map<String, dynamic>> pendingAddedTools,
  }) {
    if (pendingSystemTexts.isEmpty &&
        pendingRemovedTools.isEmpty &&
        pendingAddedTools.isEmpty) {
      return;
    }
    if (_canEmitInlineMidSystem(
      inputSteps,
      beforeUserInput: beforeUserInput,
      supportsMidSystem: supportsMidSystem,
    )) {
      final step = <String, dynamic>{'type': 'system_input'};
      if (pendingSystemTexts.isNotEmpty) {
        step['content'] = [
          {'type': 'text', 'text': pendingSystemTexts.join('\n\n')},
        ];
      }
      if (pendingRemovedTools.isNotEmpty) {
        step['removed_tools'] = [
          for (final name in pendingRemovedTools)
            {'type': 'function', 'name': name},
        ];
      }
      if (pendingAddedTools.isNotEmpty) {
        step['added_tools'] = pendingAddedTools.values.toList();
      }
      inputSteps.add(step);
    } else {
      if (pendingSystemTexts.isNotEmpty) {
        systemSegments.add(pendingSystemTexts.join('\n\n'));
      }
      for (final name in pendingRemovedTools) {
        effectiveTopTools.remove(name);
        _pruneToolFromPriorSystemInputs(inputSteps, name);
      }
      for (final entry in pendingAddedTools.entries) {
        effectiveTopTools[entry.key] = entry.value;
      }
    }
    pendingSystemTexts.clear();
    pendingRemovedTools.clear();
    pendingAddedTools.clear();
  }

  /// 降级折叠到顶层时，同步从先前已发出的 inline `system_input.added_tools` 中剔除已移除工具，
  /// 防止后续轮次的历史 `system_input` 让已禁用/已卸载的工具重新复活。
  static void _pruneToolFromPriorSystemInputs(
    List<Map<String, dynamic>> inputSteps,
    String toolName,
  ) {
    for (var i = inputSteps.length - 1; i >= 0; i--) {
      final step = inputSteps[i];
      if (step['type'] != 'system_input') continue;
      final added = step['added_tools'];
      if (added is! List) continue;
      added.removeWhere((item) => item is Map && item['name'] == toolName);
      if (added.isEmpty) {
        step.remove('added_tools');
      }
      final hasContent = switch (step['content']) {
        final List<Object?> list => list.isNotEmpty,
        _ => false,
      };
      final hasAdded = switch (step['added_tools']) {
        final List<Object?> list => list.isNotEmpty,
        _ => false,
      };
      final hasRemoved = switch (step['removed_tools']) {
        final List<Object?> list => list.isNotEmpty,
        _ => false,
      };
      if (!hasContent && !hasAdded && !hasRemoved) {
        inputSteps.removeAt(i);
      }
    }
  }

  static Map<String, dynamic> _buildUserInputStep(
    AgentMessage msg,
    Map<Object, String>? preloadedBase64,
  ) {
    final contentParts = <Map<String, dynamic>>[
      if (msg.content.isNotEmpty || msg.images.isEmpty)
        {'type': 'text', 'text': msg.content},
    ];
    for (final img in msg.images) {
      final b64 = preloadedBase64?[img] ?? img.base64;
      if (b64.isEmpty) continue;
      contentParts.add({
        'type': 'image',
        'data': b64,
        'mime_type': img.mimeType,
      });
    }
    if (contentParts.isEmpty) {
      contentParts.add({'type': 'text', 'text': ''});
    }
    return {'type': 'user_input', 'content': contentParts};
  }

  static void _appendAssistantSteps(
    AgentMessage msg, {
    required List<Map<String, dynamic>> inputSteps,
    required Map<String, String> toolNameByCallId,
    required List<String> pendingCallIds,
    required Map<String, Map<String, dynamic>> toolSchemas,
  }) {
    final signature = _resolveAssistantThoughtSignature(msg);
    final hasToolCalls = msg.toolCalls?.isNotEmpty ?? false;
    // Interactions API 无状态模式契约 (探针实证 2026-12):
    // 签名只能放在 thought 步的 signature 字段里;
    // function_call 步携带 thought_signature 会被 400 拒绝
    // (Unknown parameter 'thought_signature' at 'input[N]')。
    // 含函数调用的回复必须有带签名的 thought 步;
    // 未捕获到真实签名时回传官方 dummy 值跳过校验。
    final effectiveSignature = (signature != null && signature.isNotEmpty)
        ? signature
        : (hasToolCalls ? _kSkipThoughtSignatureValidator : null);
    if (msg.thoughts.isNotEmpty ||
        (effectiveSignature != null && effectiveSignature.isNotEmpty)) {
      inputSteps.add({
        'type': 'thought',
        'signature': ?effectiveSignature,
        if (msg.thoughts.isNotEmpty)
          'summary': [
            {'type': 'text', 'text': msg.thoughts},
          ],
      });
    }

    if (msg.content.isNotEmpty) {
      inputSteps.add({
        'type': 'model_output',
        'content': [
          {'type': 'text', 'text': msg.content},
        ],
      });
    }
    if (hasToolCalls) {
      for (final tc in msg.toolCalls!) {
        toolNameByCallId[tc.id] = tc.name;
        pendingCallIds.add(tc.id);
        final encodedArgs = GoogleInteractionsSchemaAdapter.encodeArguments(
          tc.arguments,
          toolSchemas[tc.name],
        );
        inputSteps.add({
          'type': 'function_call',
          'id': tc.id,
          'name': tc.name,
          'arguments': encodedArgs,
        });
      }
    }
  }

  static void _appendToolResultStep(
    AgentMessage msg, {
    required Map<Object, String>? preloadedBase64,
    required List<Map<String, dynamic>> inputSteps,
    required Map<String, String> toolNameByCallId,
    required List<String> pendingCallIds,
    required List<Map<String, dynamic>> pendingToolImageParts,
  }) {
    var callId = msg.toolCallId?.trim() ?? '';
    if (callId.isEmpty && pendingCallIds.isNotEmpty) {
      callId = pendingCallIds.removeAt(0);
    } else if (callId.isNotEmpty) {
      pendingCallIds.remove(callId);
    }
    final resolvedName = (msg.toolName != null && msg.toolName!.isNotEmpty)
        ? msg.toolName!
        : (toolNameByCallId[callId] ?? 'tool');
    final toolImgB64 = msg.hasToolImage
        ? (preloadedBase64?[msg] ?? msg.imageBase64)
        : null;
    final hasImage = toolImgB64 != null && toolImgB64.isNotEmpty;
    if (callId.isEmpty) {
      // 孤立工具结果无法配对 call_id，降级为 user_input 避免空 call_id 触发 400
      final fallbackText = '[工具 $resolvedName 结果] ${msg.content}'.trim();
      inputSteps.add({
        'type': 'user_input',
        'content': [
          {'type': 'text', 'text': fallbackText},
          if (hasImage)
            {
              'type': 'image',
              'data': toolImgB64,
              'mime_type': msg.imageMimeType,
            },
        ],
      });
      return;
    }
    // Interactions API 规范允许 FunctionResultStep.result 为 object / string / array；
    // 统一使用 JSON 对象 ({result: ...} / {error: ...}) 映射底层 Gemini
    // FunctionResponse.response (google.protobuf.Struct)，避免传数组在非多模态
    // 后端或兼容网关上触发「Proto field is not repeating, cannot start list」400。
    final resultText = msg.content.isEmpty && hasImage
        ? '图片见随后的附件。'
        : msg.content;
    inputSteps.add({
      'type': 'function_result',
      'call_id': callId,
      'name': resolvedName,
      'result': msg.isError
          ? <String, dynamic>{'error': resultText}
          : <String, dynamic>{'result': resultText},
      if (msg.isError) 'is_error': true,
    });
    if (hasImage) {
      pendingToolImageParts.addAll([
        {
          'type': 'text',
          'text': jsonEncode({
            'tool_name': resolvedName,
            'tool_call_id': callId,
          }),
        },
        {'type': 'image', 'data': toolImgB64, 'mime_type': msg.imageMimeType},
      ]);
    }
  }

  static String? _resolveAssistantThoughtSignature(AgentMessage msg) {
    if (msg.thoughtSignature != null && msg.thoughtSignature!.isNotEmpty) {
      return msg.thoughtSignature;
    }
    if (msg.toolCalls != null) {
      for (final tc in msg.toolCalls!) {
        if (tc.thoughtSignature != null && tc.thoughtSignature!.isNotEmpty) {
          return tc.thoughtSignature;
        }
      }
    }
    return null;
  }

  static Map<String, dynamic>? _asMap(Object? value) =>
      value is Map<String, dynamic> ? value : null;

  static String? _extractBlocksText(Object? blocks) {
    if (blocks is String) return blocks;
    if (blocks is! List) return null;
    final buffer = StringBuffer();
    for (final item in blocks) {
      if (item is Map<String, dynamic>) {
        final text = item['text'] as String?;
        if (text != null && text.isNotEmpty) {
          buffer.write(text);
        }
      }
    }
    return buffer.isEmpty ? null : buffer.toString();
  }

  static String? _extractThoughtDeltaText(Map<String, dynamic> delta) {
    final direct = delta['text'] as String?;
    if (direct != null && direct.isNotEmpty) return direct;
    final content = delta['content'];
    if (content is Map<String, dynamic>) {
      final text = content['text'] as String?;
      if (text != null && text.isNotEmpty) return text;
    }
    return _extractBlocksText(content) ?? _extractBlocksText(delta['summary']);
  }

  static String _extractErrorMessage(String rawBody) => extractHttpErrorMessage(
    rawBody,
    includeStatusPrefix: true,
    emptyFallback: '空错误响应',
  );

  static String? _formatErrorObject(Object? errObj) =>
      formatJsonErrorValue(errObj, includeStatusPrefix: true);
}
