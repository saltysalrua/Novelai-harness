import 'dart:math' as math;

import 'package:novelai_harness/core/harness/providers/context_overflow.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 单轮流式请求结束后的重试/收尾决策
sealed class HarnessRetryDecision {
  const HarnessRetryDecision();
}

/// 正常产出助手消息
class HarnessAcceptTurn extends HarnessRetryDecision {
  const HarnessAcceptTurn();
}

/// 触发强制上下文压缩后重试（不消耗常规重试次数）
class HarnessCompactAndRetry extends HarnessRetryDecision {
  final String? fallbackErrorMessage;
  const HarnessCompactAndRetry({this.fallbackErrorMessage});
}

/// 退避等待后发起下一次尝试
class HarnessRetryWithDelay extends HarnessRetryDecision {
  final Duration delay;
  final String reason;
  const HarnessRetryWithDelay({required this.delay, required this.reason});
}

/// 放弃重试并向调用方发出错误事件
class HarnessGiveUp extends HarnessRetryDecision {
  final String reason;
  final HarnessErrorCode? code;
  const HarnessGiveUp({required this.reason, this.code});
}

/// 单轮流式请求的退避计算与失败分类策略（纯 Dart，无 Flutter 依赖）
abstract final class HarnessRetryPolicy {
  /// 计算本地指数退避时长 (baseDelay * 2^(attempt-1)) 并叠加 0–25% jitter
  static Duration computeBackoffDelay({
    required int attempt,
    required Duration retryBaseDelay,
    required Duration maxRetryDelay,
    required math.Random random,
  }) {
    if (retryBaseDelay == Duration.zero) return Duration.zero;
    final rawUs = retryBaseDelay.inMicroseconds * (1 << (attempt - 1));
    final jitterFactor = 0.75 + random.nextDouble() * 0.25;
    final jittered = Duration(microseconds: (rawUs * jitterFactor).round());
    return jittered > maxRetryDelay ? maxRetryDelay : jittered;
  }

  /// 评估单轮流式响应结果，决定接受、强制压缩重试、退避重试或终止报错
  static HarnessRetryDecision evaluate({
    required int attempt,
    required int maxRetryAttempts,
    required Duration retryBaseDelay,
    required Duration maxRetryDelay,
    required math.Random random,
    required bool compactionEnabled,
    required bool overflowRecoveryAttempted,
    required int contextWindowTokens,
    required String content,
    required String thoughts,
    required List<ToolCall> toolCalls,
    required List<ReasoningRecord> reasoningRecords,
    required TokenUsage? usage,
    required String? truncatedReason,
    required String? errorMessage,
    required bool errorTransient,
    required HarnessErrorCode? errorCode,
    required Duration? errorRetryAfter,
    required bool? errorServerShouldRetry,
  }) {
    // 1. 显式上下文溢出检测 + 单次「强制压缩并重试」兜底
    if (errorMessage != null && isExplicitContextOverflow(errorMessage)) {
      if (compactionEnabled && !overflowRecoveryAttempted) {
        return HarnessCompactAndRetry(fallbackErrorMessage: errorMessage);
      }
      return HarnessGiveUp(
        reason: '上下文溢出: $errorMessage',
        code: HarnessErrorCode.contextWindowInsufficient,
      );
    }

    // 2. 瞬态错误: 尊重服务端退避信号，否则本地指数退避 + 0–25% jitter 后重试
    if (errorMessage != null) {
      if (errorServerShouldRetry == false) {
        return HarnessGiveUp(reason: errorMessage, code: errorCode);
      }
      final canRetry =
          (errorTransient || errorServerShouldRetry == true) &&
          attempt < maxRetryAttempts;
      if (canRetry) {
        final serverDelay = errorRetryAfter;
        if (serverDelay != null && serverDelay > maxRetryDelay) {
          return HarnessGiveUp(
            reason:
                '服务端要求等待 ${serverDelay.inSeconds} 秒（超过上限 ${maxRetryDelay.inSeconds} 秒），已终止重试: $errorMessage',
            code: errorCode,
          );
        }
        final delay =
            serverDelay ??
            computeBackoffDelay(
              attempt: attempt,
              retryBaseDelay: retryBaseDelay,
              maxRetryDelay: maxRetryDelay,
              random: random,
            );
        return HarnessRetryWithDelay(delay: delay, reason: errorMessage);
      }
      return HarnessGiveUp(
        reason: errorTransient
            ? '连续 $maxRetryAttempts 次请求失败: $errorMessage'
            : errorMessage,
        code: errorCode,
      );
    }

    final isEmptyResponse =
        content.isEmpty &&
        thoughts.isEmpty &&
        toolCalls.isEmpty &&
        reasoningRecords.isEmpty;

    // 3. 静默上下文溢出（例如输出 0 token 且输入接近/超过窗口上限）
    if (isEmptyResponse &&
        isSilentContextOverflow(
          usage,
          contextWindowTokens,
          truncatedByLength: truncatedReason != null,
        )) {
      if (compactionEnabled && !overflowRecoveryAttempted) {
        return const HarnessCompactAndRetry();
      }
      return const HarnessGiveUp(
        reason: '上下文可能已静默溢出模型窗口上限，请释放旧回复或手动压缩后重试。',
        code: HarnessErrorCode.contextWindowInsufficient,
      );
    }

    // 4. 空响应保护: 无正文无思考无工具调用视为异常响应，占用同一重试预算
    if (isEmptyResponse) {
      if (attempt < maxRetryAttempts) {
        final delay = computeBackoffDelay(
          attempt: attempt,
          retryBaseDelay: retryBaseDelay,
          maxRetryDelay: maxRetryDelay,
          random: random,
        );
        return HarnessRetryWithDelay(delay: delay, reason: '模型返回空响应');
      }
      return HarnessGiveUp(
        reason: '模型连续 $maxRetryAttempts 次返回空响应，请检查模型配置或稍后重试。',
        code: HarnessErrorCode.modelRequestFailed,
      );
    }

    return const HarnessAcceptTurn();
  }
}
