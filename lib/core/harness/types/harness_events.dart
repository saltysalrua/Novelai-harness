part of '../types.dart';

/// Harness 事件抽象
sealed class HarnessEvent {
  const HarnessEvent();
}

class TurnStartEvent extends HarnessEvent {
  final String messageId;
  TurnStartEvent(this.messageId);
}

class ThoughtDeltaEvent extends HarnessEvent {
  final String delta;
  ThoughtDeltaEvent(this.delta);
}

class ThoughtSignatureEvent extends HarnessEvent {
  final String signature;
  const ThoughtSignatureEvent(this.signature);
}

/// 一轮助手响应里按输出顺序收集到的推理项。后到的快照覆盖先前的。
class ReasoningSnapshotEvent extends HarnessEvent {
  final List<ReasoningRecord> records;
  const ReasoningSnapshotEvent(this.records);
}

class ContentDeltaEvent extends HarnessEvent {
  final String delta;
  ContentDeltaEvent(this.delta);
}

class ToolCallEvent extends HarnessEvent {
  final ToolCall toolCall;
  ToolCallEvent(this.toolCall);
}

/// 模型输出因触及最大 Token 上限被截断（如 `finish_reason: "length"` / `stop_reason: "max_tokens"`）。
class ResponseTruncatedEvent extends HarnessEvent {
  final String reason;
  const ResponseTruncatedEvent(this.reason);
}

class ToolResultEvent extends HarnessEvent {
  final ToolResult result;
  ToolResultEvent(this.result);
}

class UsageEvent extends HarnessEvent {
  final TokenUsage usage;
  UsageEvent(this.usage);
}

class TurnEndEvent extends HarnessEvent {
  final AgentMessage finalMessage;
  TurnEndEvent(this.finalMessage);
}

/// 应用自身能稳定识别、由 UI 负责本地化的 Harness 错误。
///
/// 外部供应商错误不设 code，以保留其原始详情和协议原文。
enum HarnessErrorCode {
  providerNotConfigured,
  apiKeyMissing,
  contextWindowInsufficient,
  modelRequestFailed,
}

class ErrorEvent extends HarnessEvent {
  final String error;

  /// 可本地化的应用内置错误；null 表示 [error] 应原样展示。
  final HarnessErrorCode? code;

  /// 是否为瞬态错误 (网络抖动 / 409 / 429 / 5xx / 流中断 / 空响应)。
  /// true 时 Harness 会退避自动重试，false 则直接终止本轮对话。
  final bool transient;

  /// 服务端通过 `retry-after-ms` / `retry-after` 指定的退避等待时间。
  final Duration? retryAfter;

  /// 服务端通过 `x-should-retry` 显式指示的是否允许重试标志。
  final bool? serverShouldRetry;

  const ErrorEvent(
    this.error, {
    this.transient = false,
    this.code,
    this.retryAfter,
    this.serverShouldRetry,
  });
}

/// 一轮流式请求失败后的自动重试通知 (退避等待前发出)
class RetryEvent extends HarnessEvent {
  /// 即将进行的第几次尝试 (从 2 开始计数，首次失败后为 2)
  final int attempt;

  /// 含首次请求在内的总尝试上限（[unlimited] 为 true 时仅作参考）
  final int maxAttempts;

  /// 上一次失败的简短原因
  final String reason;

  /// 本次退避等待时长
  final Duration delay;

  /// 是否处于「重试直到成功/取消」模式
  final bool unlimited;

  RetryEvent({
    required this.attempt,
    required this.maxAttempts,
    required this.reason,
    required this.delay,
    this.unlimited = false,
  });
}

/// 上下文自动压缩完成通知：更早的消息已被摘要替换。
/// 原始消息仍保留在 UI 消息流与会话落盘中，仅从 LLM 请求上下文里移出。
class CompactionEvent extends HarnessEvent {
  /// 压缩生成的结构化摘要文本
  final String summary;

  /// 压缩前的上下文 Token 估算值
  final int tokensBefore;

  /// 压缩后的上下文 Token 估算值 (含保留的近期消息窗口)
  final int tokensAfter;

  const CompactionEvent({
    required this.summary,
    required this.tokensBefore,
    required this.tokensAfter,
  });
}
