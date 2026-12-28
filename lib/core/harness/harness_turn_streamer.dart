import 'package:novelai_harness/core/harness/harness_retry_policy.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

export 'package:novelai_harness/core/harness/harness_retry_policy.dart'
    show HarnessRetryConfig, HarnessTurnStreamResult;

/// 单轮 LLM 流式请求的不可变输入参数对象
class HarnessTurnRequest {
  final LlmProvider provider;
  final List<AgentMessage> Function() buildRequestMessages;
  final List<AgentTool> activeTools;
  final List<AgentTool> toolsForTurn;
  final bool wrapUpMode;
  final bool useMidConv;
  final double temperature;
  final String? promptCacheKey;
  final String? providerLabel;
  final int sendEpoch;
  final int Function() nextReplySequence;

  const HarnessTurnRequest({
    required this.provider,
    required this.buildRequestMessages,
    required this.activeTools,
    required this.toolsForTurn,
    required this.wrapUpMode,
    required this.useMidConv,
    required this.temperature,
    required this.promptCacheKey,
    required this.providerLabel,
    required this.sendEpoch,
    required this.nextReplySequence,
  });
}

/// 单轮重试循环的最终产物（成功助手消息、取消标记或截断原因）
class HarnessTurnAttemptOutcome {
  AgentMessage? assistantMessage;
  String? truncatedReason;
  bool overflowRecoveryAttempted;

  HarnessTurnAttemptOutcome({required this.overflowRecoveryAttempted});
}

/// 单轮 LLM 流式消费协作者：负责流式增量过滤、事件透传、重试退避与结果聚合
abstract final class HarnessTurnStreamer {
  /// 执行单轮（含上下文溢出强制压缩与瞬态退避重试）直至产生助手消息、取消或放弃。
  /// 事件发射顺序与 `AgentHarness` 原始内联循环完全一致。
  static Stream<HarnessEvent> runTurnWithRetry({
    required HarnessTurnRequest request,
    required HarnessRetryConfig retryConfig,
    required bool Function() isCancelled,
    required Stream<HarnessEvent> Function(Stream<HarnessEvent>)
    wrapCancellable,
    required Future<T?> Function<T>(Future<T>) waitCancellable,
    Future<void> Function(Duration delay)? waitRetryDelay,
    required Future<CompactionEvent?> Function() forceCompact,
    required void Function(AgentMessage partial) onCancelledPartial,
    required HarnessTurnAttemptOutcome outcome,
  }) async* {
    String? giveUpReason;
    HarnessErrorCode? giveUpCode;
    var attempt = 0;

    while (outcome.assistantMessage == null && giveUpReason == null) {
      attempt++;
      final assistantMsgId =
          'asst_${DateTime.now().microsecondsSinceEpoch}_$attempt';
      yield TurnStartEvent(assistantMsgId);
      if (isCancelled()) return;

      final turnResult = HarnessTurnStreamResult();
      yield* streamTurn(
        request: request,
        requestMessages: request.buildRequestMessages(),
        wrapCancellable: wrapCancellable,
        out: turnResult,
      );
      outcome.truncatedReason = turnResult.truncatedReason;

      if (isCancelled()) {
        if (turnResult.content.isNotEmpty ||
            turnResult.thoughts.isNotEmpty ||
            turnResult.reasoningRecords.isNotEmpty) {
          onCancelledPartial(
            AgentMessage(
              id: assistantMsgId,
              replyNumber: request.nextReplySequence(),
              role: AgentRole.assistant,
              content: ReplyMarker.strip(turnResult.content),
              thoughts: turnResult.thoughts,
              thoughtSignature: turnResult.thoughtSignature,
              reasoningRecords: turnResult.reasoningRecords,
              usage: turnResult.usage,
              provider: request.providerLabel,
              model: request.provider.modelId,
              imageEpoch: request.sendEpoch,
            ),
          );
        }
        return;
      }

      final decision = HarnessRetryPolicy.evaluate(
        attempt: attempt,
        config: retryConfig,
        overflowRecoveryAttempted: outcome.overflowRecoveryAttempted,
        result: turnResult,
      );

      switch (decision) {
        case HarnessCompactAndRetry(:final fallbackErrorMessage):
          outcome.overflowRecoveryAttempted = true;
          final evt = await waitCancellable(forceCompact());
          if (isCancelled()) return;
          if (evt != null) {
            yield evt;
            attempt--;
            continue;
          }
          giveUpReason = fallbackErrorMessage != null
              ? '上下文溢出且自动压缩未能释放足够空间: $fallbackErrorMessage'
              : '上下文可能已静默溢出模型窗口上限，请释放旧回复或手动压缩后重试。';
          giveUpCode = HarnessErrorCode.contextWindowInsufficient;
        case HarnessRetryWithDelay(:final delay, :final reason):
          yield RetryEvent(
            attempt: attempt + 1,
            maxAttempts: retryConfig.maxRetryAttempts,
            reason: reason,
            delay: delay,
            unlimited: retryConfig.retryUntilSuccess,
          );
          if (waitRetryDelay != null) {
            await waitRetryDelay(delay);
          } else {
            await waitCancellable(Future<void>.delayed(delay));
          }
          if (isCancelled()) return;
        case HarnessGiveUp(:final reason, :final code):
          giveUpReason = reason;
          giveUpCode = code;
        case HarnessAcceptTurn():
          outcome.assistantMessage = AgentMessage(
            id: assistantMsgId,
            replyNumber: request.nextReplySequence(),
            role: AgentRole.assistant,
            content: ReplyMarker.strip(turnResult.content),
            thoughts: turnResult.thoughts,
            thoughtSignature: turnResult.thoughtSignature,
            reasoningRecords: turnResult.reasoningRecords,
            toolCalls: turnResult.toolCalls.isNotEmpty
                ? turnResult.toolCalls
                : null,
            usage: turnResult.usage,
            provider: request.providerLabel,
            model: request.provider.modelId,
            imageEpoch: request.sendEpoch,
          );
      }
    }

    if (outcome.assistantMessage == null) {
      yield ErrorEvent(
        giveUpReason ?? '模型请求失败',
        code:
            giveUpCode ??
            (giveUpReason == null ? HarnessErrorCode.modelRequestFailed : null),
      );
    }
  }

  /// 发起并消费单轮 LLM 流式响应，按原始顺序透传增量/工具/用量事件，
  /// 并将聚合结果写入 [out]。
  static Stream<HarnessEvent> streamTurn({
    required HarnessTurnRequest request,
    required List<AgentMessage> requestMessages,
    required Stream<HarnessEvent> Function(Stream<HarnessEvent>)
    wrapCancellable,
    required HarnessTurnStreamResult out,
  }) async* {
    final contentFilter = ReplyMarkerStreamFilter();
    final thoughtFilter = ReplyMarkerStreamFilter();

    final stream = switch (request.provider) {
      final LlmMidConversationCapable capable
          when request.wrapUpMode && request.useMidConv =>
        capable.streamChatWithOptions(
          messages: requestMessages,
          tools: request.activeTools,
          temperature: request.temperature,
          promptCacheKey: request.promptCacheKey,
          disableToolCalling: true,
        ),
      final p => p.streamChat(
        messages: requestMessages,
        tools: request.toolsForTurn,
        temperature: request.temperature,
        promptCacheKey: request.promptCacheKey,
      ),
    };

    await for (final event in wrapCancellable(stream)) {
      if (event is ThoughtDeltaEvent) {
        final chunk = thoughtFilter.add(event.delta);
        if (chunk.isNotEmpty) {
          out.appendThoughts(chunk);
          yield ThoughtDeltaEvent(chunk);
        }
      } else if (event is ThoughtSignatureEvent) {
        if (event.signature.isNotEmpty) {
          out.thoughtSignature = event.signature;
        }
      } else if (event is ReasoningSnapshotEvent) {
        if (event.records.isNotEmpty) {
          out.reasoningRecords = event.records;
        }
      } else if (event is ContentDeltaEvent) {
        final chunk = contentFilter.add(event.delta);
        if (chunk.isNotEmpty) {
          out.appendContent(chunk);
          yield ContentDeltaEvent(chunk);
        }
      } else if (event is ToolCallEvent) {
        out.toolCalls.add(event.toolCall);
        if (out.thoughtSignature == null &&
            event.toolCall.thoughtSignature != null &&
            event.toolCall.thoughtSignature!.isNotEmpty) {
          out.thoughtSignature = event.toolCall.thoughtSignature;
        }
        yield event;
      } else if (event is ResponseTruncatedEvent) {
        out.truncatedReason = event.reason;
        yield event;
      } else if (event is UsageEvent) {
        out.usage = event.usage;
        yield event;
      } else if (event is ErrorEvent) {
        // 错误不直接透传：可重试时用 RetryEvent 呈现，彻底失败才统一报错
        out.errorMessage = event.error;
        out.errorTransient = event.transient;
        out.errorCode = event.code;
        out.errorRetryAfter = event.retryAfter;
        out.errorServerShouldRetry = event.serverShouldRetry;
      }
    }

    // 流结束：冲刷被扣在过滤缓冲里的尾巴 (残缺标记直接丢弃)
    final contentTail = contentFilter.flush();
    if (contentTail.isNotEmpty) {
      out.appendContent(contentTail);
      yield ContentDeltaEvent(contentTail);
    }
    final thoughtTail = thoughtFilter.flush();
    if (thoughtTail.isNotEmpty) {
      out.appendThoughts(thoughtTail);
      yield ThoughtDeltaEvent(thoughtTail);
    }
  }
}
