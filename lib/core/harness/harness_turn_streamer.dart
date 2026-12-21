import 'dart:math';

import 'package:novelai_harness/core/harness/harness_retry_policy.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 单轮流式请求的聚合输出（供重试策略评估与助手消息落盘使用）
class HarnessTurnStreamResult {
  final StringBuffer _contentBuffer = StringBuffer();
  final StringBuffer _thoughtsBuffer = StringBuffer();

  String? thoughtSignature;
  List<ReasoningRecord> reasoningRecords = const [];
  TokenUsage? usage;
  String? errorMessage;
  bool errorTransient = false;
  HarnessErrorCode? errorCode;
  Duration? errorRetryAfter;
  bool? errorServerShouldRetry;
  String? truncatedReason;
  final List<ToolCall> toolCalls = [];

  String get content => _contentBuffer.toString();
  String get thoughts => _thoughtsBuffer.toString();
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
    required LlmProvider provider,
    required List<AgentMessage> Function() buildRequestMessages,
    required List<AgentTool> activeTools,
    required List<AgentTool> toolsForTurn,
    required bool wrapUpMode,
    required bool useMidConv,
    required double temperature,
    required String? promptCacheKey,
    required String? providerLabel,
    required int sendEpoch,
    required int maxRetryAttempts,
    required Duration retryBaseDelay,
    required Duration maxRetryDelay,
    required Random retryRandom,
    required bool compactionEnabled,
    required int contextWindowTokens,
    required bool Function() isCancelled,
    required Stream<HarnessEvent> Function(Stream<HarnessEvent>)
    wrapCancellable,
    required Future<T?> Function<T>(Future<T>) waitCancellable,
    required Future<CompactionEvent?> Function() forceCompact,
    required int Function() nextReplySequence,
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
        provider: provider,
        requestMessages: buildRequestMessages(),
        activeTools: activeTools,
        toolsForTurn: toolsForTurn,
        wrapUpMode: wrapUpMode,
        useMidConv: useMidConv,
        temperature: temperature,
        promptCacheKey: promptCacheKey,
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
              replyNumber: nextReplySequence(),
              role: AgentRole.assistant,
              content: ReplyMarker.strip(turnResult.content),
              thoughts: turnResult.thoughts,
              thoughtSignature: turnResult.thoughtSignature,
              reasoningRecords: turnResult.reasoningRecords,
              usage: turnResult.usage,
              provider: providerLabel,
              model: provider.modelId,
              imageEpoch: sendEpoch,
            ),
          );
        }
        return;
      }

      final decision = HarnessRetryPolicy.evaluate(
        attempt: attempt,
        maxRetryAttempts: maxRetryAttempts,
        retryBaseDelay: retryBaseDelay,
        maxRetryDelay: maxRetryDelay,
        random: retryRandom,
        compactionEnabled: compactionEnabled,
        overflowRecoveryAttempted: outcome.overflowRecoveryAttempted,
        contextWindowTokens: contextWindowTokens,
        content: turnResult.content,
        thoughts: turnResult.thoughts,
        toolCalls: turnResult.toolCalls,
        reasoningRecords: turnResult.reasoningRecords,
        usage: turnResult.usage,
        truncatedReason: outcome.truncatedReason,
        errorMessage: turnResult.errorMessage,
        errorTransient: turnResult.errorTransient,
        errorCode: turnResult.errorCode,
        errorRetryAfter: turnResult.errorRetryAfter,
        errorServerShouldRetry: turnResult.errorServerShouldRetry,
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
            maxAttempts: maxRetryAttempts,
            reason: reason,
            delay: delay,
          );
          await waitCancellable(Future<void>.delayed(delay));
          if (isCancelled()) return;
        case HarnessGiveUp(:final reason, :final code):
          giveUpReason = reason;
          giveUpCode = code;
        case HarnessAcceptTurn():
          outcome.assistantMessage = AgentMessage(
            id: assistantMsgId,
            replyNumber: nextReplySequence(),
            role: AgentRole.assistant,
            content: ReplyMarker.strip(turnResult.content),
            thoughts: turnResult.thoughts,
            thoughtSignature: turnResult.thoughtSignature,
            reasoningRecords: turnResult.reasoningRecords,
            toolCalls: turnResult.toolCalls.isNotEmpty
                ? turnResult.toolCalls
                : null,
            usage: turnResult.usage,
            provider: providerLabel,
            model: provider.modelId,
            imageEpoch: sendEpoch,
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
    required LlmProvider provider,
    required List<AgentMessage> requestMessages,
    required List<AgentTool> activeTools,
    required List<AgentTool> toolsForTurn,
    required bool wrapUpMode,
    required bool useMidConv,
    required double temperature,
    required String? promptCacheKey,
    required Stream<HarnessEvent> Function(Stream<HarnessEvent>)
    wrapCancellable,
    required HarnessTurnStreamResult out,
  }) async* {
    final contentFilter = ReplyMarkerStreamFilter();
    final thoughtFilter = ReplyMarkerStreamFilter();

    final stream = switch (provider) {
      final LlmMidConversationCapable capable when wrapUpMode && useMidConv =>
        capable.streamChatWithOptions(
          messages: requestMessages,
          tools: activeTools,
          temperature: temperature,
          promptCacheKey: promptCacheKey,
          disableToolCalling: true,
        ),
      final p => p.streamChat(
        messages: requestMessages,
        tools: toolsForTurn,
        temperature: temperature,
        promptCacheKey: promptCacheKey,
      ),
    };

    await for (final event in wrapCancellable(stream)) {
      if (event is ThoughtDeltaEvent) {
        final chunk = thoughtFilter.add(event.delta);
        if (chunk.isNotEmpty) {
          out._thoughtsBuffer.write(chunk);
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
          out._contentBuffer.write(chunk);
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
      out._contentBuffer.write(contentTail);
      yield ContentDeltaEvent(contentTail);
    }
    final thoughtTail = thoughtFilter.flush();
    if (thoughtTail.isNotEmpty) {
      out._thoughtsBuffer.write(thoughtTail);
      yield ThoughtDeltaEvent(thoughtTail);
    }
  }
}
