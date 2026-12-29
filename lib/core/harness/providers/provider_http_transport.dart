import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/harness/providers/endpoint_capability_cache.dart';
import 'package:novelai_harness/core/harness/providers/prompt_tool_codec.dart';
import 'package:novelai_harness/core/harness/providers/tool_call_ids.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';

/// 多协议 HTTP 传输、缓存降级与 SSE/JSON 共用执行辅助工具。
class ProviderHttpTransport {
  /// 首包响应头及非流式整包等待上限（5 分钟）：
  /// 兼容假流式网关、非流式请求以及深度思考模型的长首包等待窗口。
  static const Duration requestStartupTimeout = Duration(seconds: 300);

  /// SSE 流式空闲超时上限（3 分钟）：
  /// 兼容先回 200 响应头但深度思考阶段较久无数据帧的网关。
  static const Duration streamIdleTimeout = Duration(seconds: 180);

  /// 判定 HTTP 状态码是否为瞬态可重试错误 (请求超时 / 冲突 / 频控 / 服务端临时故障)
  static bool isTransientStatus(int code) =>
      code == 408 || code == 409 || code == 429 || (code >= 500 && code <= 599);

  /// 解析服务端重试控制头（`x-should-retry`、`retry-after-ms`、`retry-after`）。
  static ({Duration? retryAfter, bool? serverShouldRetry}) parseRetryHeaders(
    Map<String, String> headers, {
    DateTime? now,
  }) {
    if (headers.isEmpty) {
      return (retryAfter: null, serverShouldRetry: null);
    }
    final lower = <String, String>{
      for (final entry in headers.entries)
        entry.key.toLowerCase(): entry.value.trim(),
    };
    bool? shouldRetry;
    final rawShouldRetry = lower['x-should-retry']?.toLowerCase();
    if (rawShouldRetry == 'true') {
      shouldRetry = true;
    } else if (rawShouldRetry == 'false') {
      shouldRetry = false;
    }

    Duration? retryAfter;
    final rawMs = lower['retry-after-ms'];
    if (rawMs != null && rawMs.isNotEmpty) {
      final ms = double.tryParse(rawMs);
      if (ms != null && ms.isFinite && ms >= 0) {
        retryAfter = Duration(microseconds: (ms * 1000).round());
      }
    }
    if (retryAfter == null) {
      final rawAfter = lower['retry-after'];
      if (rawAfter != null && rawAfter.isNotEmpty) {
        final seconds = double.tryParse(rawAfter);
        if (seconds != null && seconds.isFinite && seconds >= 0) {
          retryAfter = Duration(milliseconds: (seconds * 1000).round());
        } else {
          try {
            final targetTime = HttpDate.parse(rawAfter);
            final diff = targetTime.difference(now ?? DateTime.now().toUtc());
            retryAfter = diff.isNegative ? Duration.zero : diff;
          } catch (_) {}
        }
      }
    }
    return (retryAfter: retryAfter, serverShouldRetry: shouldRetry);
  }

  /// 规范化即将发出的工具调用 ID，防止与历史消息 ID 碰撞。
  static List<ToolCall> normalizePendingToolCalls(
    List<AgentMessage> messages,
    List<ToolCall> pendingCalls,
  ) {
    return normalizeToolCallIds([
      ...messages,
      AgentMessage(
        id: 'pending_tool_calls',
        role: AgentRole.assistant,
        toolCalls: pendingCalls,
      ),
    ]).last.toolCalls!;
  }

  /// 发送可中止的 HTTP 请求；等待响应头超时时立即触发 [abortTrigger] 断开底层连接，
  /// 防止客户端超时放弃后上游继续在后台跑完生成并重复计费。
  static Future<http.StreamedResponse> sendAbortable({
    required http.Client client,
    required http.AbortableRequest request,
    required Completer<void> abortTrigger,
    Duration timeout = requestStartupTimeout,
  }) async {
    final sendFuture = client.send(request);
    try {
      return await sendFuture.timeout(
        timeout,
        onTimeout: () {
          if (!abortTrigger.isCompleted) {
            abortTrigger.complete();
          }
          throw TimeoutException('等待模型响应头超时 (${timeout.inSeconds}s)', timeout);
        },
      );
    } on TimeoutException {
      // 忽略底层连接被中止后晚到抛出的 RequestAbortedException，避免未捕获异步异常。
      unawaited(sendFuture.then<void>((_) {}, onError: (Object _) {}));
      rethrow;
    }
  }

  /// 读取完整响应体文本；超时时触发 [abortTrigger]（若提供）断开底层连接。
  static Future<String> readResponseText(
    http.StreamedResponse response, {
    Duration timeout = requestStartupTimeout,
    Completer<void>? abortTrigger,
    String timeoutMessage = '读取模型完整响应超时',
  }) async {
    final bodyFuture = response.stream.bytesToString();
    try {
      return await bodyFuture.timeout(
        timeout,
        onTimeout: () {
          if (abortTrigger != null && !abortTrigger.isCompleted) {
            abortTrigger.complete();
          }
          throw TimeoutException(
            '$timeoutMessage (${timeout.inSeconds}s)',
            timeout,
          );
        },
      );
    } on TimeoutException {
      unawaited(bodyFuture.then<void>((_) {}, onError: (Object _) {}));
      rethrow;
    }
  }

  /// 发送 JSON POST 请求 (按端点特征附带鉴权与协议头)。
  static Future<http.StreamedResponse> sendJsonPost({
    required http.Client client,
    required String endpoint,
    required String apiKey,
    required Map<String, dynamic> requestBody,
    required Map<String, String> cacheHeaders,
    Duration timeout = requestStartupTimeout,
    Completer<void>? abortTrigger,
  }) async {
    final effectiveAbort = abortTrigger ?? Completer<void>();
    final request = http.AbortableRequest(
      'POST',
      Uri.parse(endpoint),
      abortTrigger: effectiveAbort.future,
    );
    request.headers['Content-Type'] = 'application/json';
    request.headers.addAll(cacheHeaders);
    final trimmedKey = apiKey.trim();
    if (endpoint.endsWith('/messages')) {
      request.headers['x-api-key'] = trimmedKey;
      request.headers['anthropic-version'] = '2023-06-01';
    }
    if (trimmedKey.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $trimmedKey';
    }
    request.body = await jsonEncodeIsolated(requestBody);
    return sendAbortable(
      client: client,
      request: request,
      abortTrigger: effectiveAbort,
      timeout: timeout,
    );
  }

  /// HTTP 400 降级重试：错误体明确拒绝 prompt_cache_key / prompt_cache_retention
  /// 或 include(reasoning.encrypted_content) 时移除该字段、记入能力缓存并重发。
  static Future<(http.StreamedResponse, String?)> drainRejectedCacheFields({
    required http.StreamedResponse initialResponse,
    required http.Client client,
    required String apiKey,
    required String model,
    required String endpoint,
    required Map<String, dynamic> requestBody,
    required Map<String, String> cacheHeaders,
    required EndpointCapabilityCache capabilityCache,
    Duration timeout = requestStartupTimeout,
    Completer<void>? abortTrigger,
  }) async {
    var streamedResponse = initialResponse;
    while (streamedResponse.statusCode == 400) {
      final errBody = await readResponseText(
        streamedResponse,
        timeout: timeout,
        abortTrigger: abortTrigger,
        timeoutMessage: '读取错误响应超时',
      );
      final lower = errBody.toLowerCase();
      String? rejectedField;
      if (RegExp(
        r'unsupported|not supported|unknown|unrecognized|not permitted|not allowed|extra inputs',
      ).hasMatch(lower)) {
        for (final field in const [
          'prompt_cache_key',
          'prompt_cache_retention',
        ]) {
          if (requestBody.containsKey(field) && lower.contains(field)) {
            rejectedField = field;
            break;
          }
        }
      }
      if (rejectedField == null) {
        final tools = requestBody['tools'];
        final hasToolsCacheControl =
            tools is List &&
            tools.any((t) => t is Map && t.containsKey('cache_control'));
        if (hasToolsCacheControl &&
            lower.contains('cache_control') &&
            (lower.contains('tools') || lower.contains('tool')) &&
            RegExp(
              r'unsupported|not supported|unknown|unrecognized|not permitted|not allowed|extra inputs|invalid',
            ).hasMatch(lower)) {
          capabilityCache.markCacheFieldUnsupported(
            endpoint,
            model,
            'tools.cache_control',
          );
          requestBody['tools'] = [
            for (final tool in tools)
              if (tool is Map)
                Map<String, dynamic>.from(tool)..remove('cache_control')
              else
                tool,
          ];
          streamedResponse = await sendJsonPost(
            client: client,
            endpoint: endpoint,
            apiKey: apiKey,
            requestBody: requestBody,
            cacheHeaders: cacheHeaders,
            timeout: timeout,
            abortTrigger: abortTrigger,
          );
          continue;
        }
        final include = requestBody['include'];
        if (include is List &&
            include.contains('reasoning.encrypted_content') &&
            (lower.contains('include') ||
                lower.contains('encrypted_content'))) {
          capabilityCache.markEncryptedReasoningUnsupported(endpoint, model);
          requestBody.remove('include');
          streamedResponse = await sendJsonPost(
            client: client,
            endpoint: endpoint,
            apiKey: apiKey,
            requestBody: requestBody,
            cacheHeaders: cacheHeaders,
            timeout: timeout,
            abortTrigger: abortTrigger,
          );
          continue;
        }
        return (streamedResponse, errBody);
      }
      capabilityCache.markCacheFieldUnsupported(endpoint, model, rejectedField);
      requestBody.remove(rejectedField);
      streamedResponse = await sendJsonPost(
        client: client,
        endpoint: endpoint,
        apiKey: apiKey,
        requestBody: requestBody,
        cacheHeaders: cacheHeaders,
        timeout: timeout,
        abortTrigger: abortTrigger,
      );
    }
    return (streamedResponse, null);
  }

  /// 净化网关/反代返回的整页 HTML 错误体（如 Cloudflare 524/522/520/502），
  /// 提取可读标题并补充精炼说明，避免数 KB 的 HTML/CSS 源码直接淹没日志与错误卡片。
  static String summarizeHttpErrorBody(int statusCode, String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) {
      if (statusCode == 524) {
        return '网关等待源站响应超时 (Cloudflare 524：单次请求体积过大或上游响应超过 100 秒)';
      }
      return '(空响应体)';
    }
    final lower = trimmed.toLowerCase();
    final isHtml =
        lower.startsWith('<!doctype html') ||
        lower.startsWith('<html') ||
        (lower.contains('<html') && lower.contains('</html>'));
    if (!isHtml) {
      if (statusCode == 524 && !trimmed.contains('Cloudflare 524')) {
        return '网关等待源站响应超时 (Cloudflare 524)：$trimmed';
      }
      return trimmed;
    }
    final titleMatch = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(trimmed);
    final title = titleMatch?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (statusCode == 524) {
      final detail = (title != null && title.isNotEmpty) ? ' [$title]' : '';
      return '网关等待源站响应超时 (Cloudflare 524：单次请求图片过多/体积过大或上游响应超过 100 秒)$detail';
    }
    if (title != null && title.isNotEmpty) {
      return '$title (网关返回 HTML 错误页)';
    }
    return '网关返回 HTML 错误页 (HTTP $statusCode)';
  }

  /// 读取非 200 HTTP 响应体并封装为 [ErrorEvent]（附带服务端退避信号）。
  static Future<ErrorEvent> readHttpErrorEvent(
    http.StreamedResponse response, {
    Duration timeout = requestStartupTimeout,
    Completer<void>? abortTrigger,
    String Function(String rawBody)? formatErrorBody,
  }) async {
    final retrySignals = parseRetryHeaders(response.headers);
    final transient =
        retrySignals.serverShouldRetry ??
        isTransientStatus(response.statusCode);
    try {
      final errBody = await readResponseText(
        response,
        timeout: timeout,
        abortTrigger: abortTrigger,
        timeoutMessage: '读取错误响应超时',
      );
      final bodyText = formatErrorBody != null
          ? formatErrorBody(errBody)
          : errBody;
      final summary = summarizeHttpErrorBody(response.statusCode, bodyText);
      return ErrorEvent(
        'LLM API 响应错误 (HTTP ${response.statusCode}): $summary',
        transient: transient,
        retryAfter: retrySignals.retryAfter,
        serverShouldRetry: retrySignals.serverShouldRetry,
      );
    } catch (e) {
      return ErrorEvent(
        '网络请求异常: $e',
        transient: true,
        retryAfter: retrySignals.retryAfter,
        serverShouldRetry: retrySignals.serverShouldRetry,
      );
    }
  }

  /// 发送 JSON POST 请求、执行 HTTP 400 缓存字段降级重试并统一处理非 200 错误。
  /// 成功时返回 `response != null && error == null`；失败时返回 `error != null`。
  static Future<({http.StreamedResponse? response, ErrorEvent? error})>
  sendJsonPostWithCacheDrain({
    required http.Client client,
    required String endpoint,
    required String apiKey,
    required String model,
    required Map<String, dynamic> requestBody,
    required Map<String, String> cacheHeaders,
    required EndpointCapabilityCache capabilityCache,
    Duration timeout = requestStartupTimeout,
    required Completer<void> abortTrigger,
  }) async {
    final http.StreamedResponse streamedResponse;
    final String? badRequestBody;
    try {
      final initialResponse = await sendJsonPost(
        client: client,
        endpoint: endpoint,
        apiKey: apiKey,
        requestBody: requestBody,
        cacheHeaders: cacheHeaders,
        timeout: timeout,
        abortTrigger: abortTrigger,
      );
      final (response, errBody) = await drainRejectedCacheFields(
        initialResponse: initialResponse,
        client: client,
        apiKey: apiKey,
        model: model,
        endpoint: endpoint,
        requestBody: requestBody,
        cacheHeaders: cacheHeaders,
        capabilityCache: capabilityCache,
        timeout: timeout,
        abortTrigger: abortTrigger,
      );
      streamedResponse = response;
      badRequestBody = errBody;
    } catch (e) {
      return (response: null, error: ErrorEvent('网络请求异常: $e', transient: true));
    }
    if (badRequestBody != null) {
      return (
        response: null,
        error: ErrorEvent('LLM API 响应错误 (HTTP 400): $badRequestBody'),
      );
    }
    if (streamedResponse.statusCode != 200) {
      return (
        response: null,
        error: await readHttpErrorEvent(
          streamedResponse,
          timeout: timeout,
          abortTrigger: abortTrigger,
        ),
      );
    }
    return (response: streamedResponse, error: null);
  }

  /// 将 HTTP 字节流按空闲超时解码为 UTF-8 行流（允许非法字节回退，避免流中断）。
  static Stream<String> decodeLineStream(
    http.StreamedResponse response, {
    Duration streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
  }) {
    return response.stream
        .timeout(streamIdleTimeout)
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
  }

  /// 从标准 SSE 流中提取 `data:` 负载；遇到 `[DONE]` 时通知 [onDone] 并结束流。
  static Stream<String> readSseDataPayloads(
    http.StreamedResponse response, {
    Duration streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
    void Function()? onDone,
  }) async* {
    await for (final line in decodeLineStream(
      response,
      streamIdleTimeout: streamIdleTimeout,
    )) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith(':')) continue;
      if (!trimmed.startsWith('data:')) continue;
      final data = trimmed.substring(5).trim();
      if (data == '[DONE]') {
        onDone?.call();
        break;
      }
      if (data.isNotEmpty) {
        yield data;
      }
    }
  }

  /// 读取 `event:` / `data:` SSE JSON 帧流，并在整条响应均非 SSE 时缓冲输出原始非流式正文。
  static Stream<SseOrPreludeFrame> readSseOrPreludeFrames(
    http.StreamedResponse response, {
    Duration streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
    bool resetEventAfterData = true,
    bool stopOnDone = true,
    bool treatEventLineAsSse = true,
    void Function()? onSseDetected,
  }) async* {
    final prelude = StringBuffer();
    var sawSse = false;
    String? pendingEvent;

    await for (final line in decodeLineStream(
      response,
      streamIdleTimeout: streamIdleTimeout,
    )) {
      final trimmed = line.trim();
      if (!sawSse) {
        final isSseLine =
            trimmed.startsWith('data:') ||
            (treatEventLineAsSse && trimmed.startsWith('event:'));
        if (isSseLine) {
          sawSse = true;
          prelude.clear();
          onSseDetected?.call();
        } else {
          prelude.writeln(line);
          if (treatEventLineAsSse) {
            continue;
          }
        }
      }
      if (trimmed.isEmpty) {
        pendingEvent = null;
        continue;
      }
      if (trimmed.startsWith(':')) continue;
      if (trimmed.startsWith('event:')) {
        pendingEvent = trimmed.substring(6).trim();
        continue;
      }
      if (!trimmed.startsWith('data:')) continue;

      final data = trimmed.substring(5).trim();
      if (data.isEmpty) continue;
      if (data == '[DONE]') {
        if (resetEventAfterData) pendingEvent = null;
        yield const SseDoneFrame();
        if (stopOnDone) break;
        continue;
      }

      Map<String, dynamic> json;
      try {
        final decoded = jsonDecode(data);
        if (decoded is! Map) {
          if (resetEventAfterData) pendingEvent = null;
          continue;
        }
        json = Map<String, dynamic>.from(decoded);
      } catch (_) {
        if (resetEventAfterData) pendingEvent = null;
        continue;
      }

      yield SseJsonFrame(json: json, eventType: pendingEvent);
      if (resetEventAfterData) {
        pendingEvent = null;
      }
    }

    if (!sawSse) {
      yield NonSsePreludeFrame(rawText: prelude.toString().trim());
    }
  }

  /// 执行标准 event/data SSE 或非流式 JSON 回退协议流（Anthropic Messages 与
  /// OpenAI Responses 共用帧状态机与提示词工具解析收尾）。
  static Stream<HarnessEvent> executeSseOrJsonProtocolStream({
    required http.StreamedResponse streamedResponse,
    required List<AgentMessage> messages,
    required PromptToolStreamParser? promptParser,
    required String completionMarker,
    required String prematureEndMessage,
    Duration streamIdleTimeout = ProviderHttpTransport.streamIdleTimeout,
    Completer<void>? abortTrigger,
    required List<HarnessEvent> Function(
      Map<String, dynamic> json,
      String? eventType,
    )
    onSseJson,
    required List<HarnessEvent> Function() onSseFinish,
    required ({
      String? error,
      bool transientError,
      List<ReasoningRecord> reasoningRecords,
      String reasoning,
      List<String> thoughtSignatures,
      String text,
      List<ToolCall> toolCalls,
      TokenUsage? usage,
      String? truncatedReason,
    })
    Function(Map<String, dynamic> json)
    parseNonSseJson,
  }) async* {
    FormatException? promptParseError;
    var streamCompleted = false;
    var failed = false;
    final calls = <ToolCall>[];
    TokenUsage? latestUsage;

    List<ContentDeltaEvent> contentEvents(String text) {
      if (text.isEmpty || promptParseError != null) return const [];
      try {
        return promptParser?.add(text) ?? [ContentDeltaEvent(text)];
      } on FormatException catch (error) {
        promptParseError = error;
        return const [];
      }
    }

    Iterable<HarnessEvent> absorb(List<HarnessEvent> events) sync* {
      for (final event in events) {
        if (event is ContentDeltaEvent) {
          yield* contentEvents(event.delta);
        } else if (event is ToolCallEvent) {
          calls.add(event.toolCall);
        } else if (event is ErrorEvent) {
          failed = true;
          yield event;
        } else if (event is UsageEvent) {
          latestUsage = event.usage;
        } else {
          yield event;
        }
      }
    }

    var sawSse = false;
    String? nonSseRaw;

    try {
      await for (final frame in readSseOrPreludeFrames(
        streamedResponse,
        streamIdleTimeout: streamIdleTimeout,
        onSseDetected: () => sawSse = true,
      )) {
        switch (frame) {
          case final SseJsonFrame sseFrame:
            sawSse = true;
            if (sseFrame.json['type'] == completionMarker ||
                sseFrame.eventType == completionMarker) {
              streamCompleted = true;
            }
            for (final evt in absorb(
              onSseJson(sseFrame.json, sseFrame.eventType),
            )) {
              yield evt;
            }
          case SseDoneFrame():
            sawSse = true;
            streamCompleted = true;
          case final NonSsePreludeFrame prelude:
            nonSseRaw = prelude.rawText;
        }
      }
    } catch (e) {
      if (e is TimeoutException &&
          abortTrigger != null &&
          !abortTrigger.isCompleted) {
        abortTrigger.complete();
      }
      failed = true;
      yield ErrorEvent('解析流式数据异常: $e', transient: true);
    }

    if (!sawSse) {
      final raw = nonSseRaw;
      if (raw == null || raw.isEmpty) return;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) {
          yield const ErrorEvent('解析流式数据异常: 非 JSON 响应', transient: true);
          return;
        }
        final completion = parseNonSseJson(Map<String, dynamic>.from(decoded));
        if (completion.error != null) {
          failed = true;
          yield ErrorEvent(
            completion.error!,
            transient: completion.transientError,
          );
        } else {
          if (completion.reasoningRecords.isNotEmpty) {
            yield ReasoningSnapshotEvent(completion.reasoningRecords);
          }
          if (completion.reasoning.isNotEmpty) {
            yield ThoughtDeltaEvent(completion.reasoning);
          }
          for (final sig in completion.thoughtSignatures) {
            yield ThoughtSignatureEvent(sig);
          }
          for (final evt in contentEvents(completion.text)) {
            yield evt;
          }
          if (completion.truncatedReason != null) {
            yield ResponseTruncatedEvent(completion.truncatedReason!);
          }
          calls.addAll(completion.toolCalls);
          streamCompleted = true;
        }
        latestUsage = completion.usage;
      } catch (e) {
        yield ErrorEvent('解析流式数据异常: $e', transient: true);
        return;
      }
    } else {
      for (final evt in absorb(onSseFinish())) {
        yield evt;
      }
    }

    if (promptParser != null && !failed) {
      final parseError = promptParseError;
      if (parseError != null) {
        failed = true;
        yield ErrorEvent('工具调用格式错误: ${parseError.message}');
      } else if (!streamCompleted) {
        failed = true;
        yield const ErrorEvent('提示词工具调用响应流提前结束，未执行。');
      } else {
        try {
          for (final evt in promptParser.finish()) {
            yield evt;
          }
        } on FormatException catch (e) {
          failed = true;
          yield ErrorEvent('工具调用格式错误: ${e.message}');
        }
      }
    } else if (promptParser == null && !failed && !streamCompleted) {
      failed = true;
      yield ErrorEvent(prematureEndMessage, transient: true);
    }

    final promptCalls =
        !failed && promptParser != null && promptParseError == null
        ? promptParser.calls
        : const <ToolCall>[];
    if (!failed && (calls.isNotEmpty || promptCalls.isNotEmpty)) {
      for (final call in normalizePendingToolCalls(messages, [
        ...calls,
        ...promptCalls,
      ])) {
        yield ToolCallEvent(call);
      }
    }

    final usage = latestUsage;
    if (usage != null && usage.total > 0) {
      yield UsageEvent(usage);
    }
  }
}

/// SSE 帧或非 SSE 原始正文回退项（由 [ProviderHttpTransport.readSseOrPreludeFrames] 产出）。
sealed class SseOrPreludeFrame {
  const SseOrPreludeFrame();
}

/// 已解码为 JSON 对象的单条 SSE `data:` 帧。
final class SseJsonFrame extends SseOrPreludeFrame {
  final Map<String, dynamic> json;
  final String? eventType;

  const SseJsonFrame({required this.json, required this.eventType});
}

/// 标准 SSE `data: [DONE]` 结束标记帧。
final class SseDoneFrame extends SseOrPreludeFrame {
  const SseDoneFrame();
}

/// 整条响应未出现 SSE 帧时捕获的非流式原始正文。
final class NonSsePreludeFrame extends SseOrPreludeFrame {
  final String rawText;

  const NonSsePreludeFrame({required this.rawText});
}
