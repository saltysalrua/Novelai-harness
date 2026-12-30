import 'dart:math' as math;

import 'package:novelai_harness/core/harness/providers/context_overflow.dart';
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

  void appendContent(String chunk) => _contentBuffer.write(chunk);
  void appendThoughts(String chunk) => _thoughtsBuffer.write(chunk);
}

/// 单轮流式请求的重试退避与上下文压缩配置
class HarnessRetryConfig {
  /// 持续重试模式下的默认最大退避时长（避免长挂机被指数退避拖到 60s）
  static const Duration defaultUnlimitedMaxRetryDelay = Duration(seconds: 10);

  final int maxRetryAttempts;
  final Duration retryBaseDelay;
  final Duration maxRetryDelay;
  final Duration? unlimitedMaxRetryDelay;
  final math.Random random;
  final bool compactionEnabled;
  final int contextWindowTokens;

  /// 是否启用「持续重试直到成功或取消」模式
  final bool retryUntilSuccess;

  const HarnessRetryConfig({
    required this.maxRetryAttempts,
    required this.retryBaseDelay,
    required this.maxRetryDelay,
    this.unlimitedMaxRetryDelay = defaultUnlimitedMaxRetryDelay,
    required this.random,
    required this.compactionEnabled,
    required this.contextWindowTokens,
    this.retryUntilSuccess = false,
  });

  /// 当前模式下实际生效的最大退避上限（持续重试时取 [maxRetryDelay] 与 [unlimitedMaxRetryDelay] 的较小值）
  Duration get effectiveMaxRetryDelay {
    if (!retryUntilSuccess) return maxRetryDelay;
    final cap = unlimitedMaxRetryDelay;
    if (cap == null || cap >= maxRetryDelay) return maxRetryDelay;
    return cap;
  }
}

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
  static final RegExp _rateLimitPattern = RegExp(
    r'\b429\b|too many requests|rate[_\s-]?limit|resource[_\s-]?exhausted|overloaded|temporarily unavailable',
    caseSensitive: false,
  );

  /// 判断错误信息是否命中 429 / 限流 / 临时过载特征（兜底部分网关把 429 塞进 SSE 错误体的情况）
  static bool isRateLimitOrOverloadMessage(String message) =>
      _rateLimitPattern.hasMatch(message);

  static bool _isUnrecoverableConfigError(HarnessErrorCode? code) =>
      code == HarnessErrorCode.providerNotConfigured ||
      code == HarnessErrorCode.apiKeyMissing;

  /// 计算本地指数退避时长 (baseDelay * 2^(attempt-1)) 并叠加 0–25% jitter
  static Duration computeBackoffDelay({
    required int attempt,
    required Duration retryBaseDelay,
    required Duration maxRetryDelay,
    required math.Random random,
  }) {
    if (retryBaseDelay == Duration.zero) return Duration.zero;
    final shift = (attempt - 1).clamp(0, 10);
    final rawUs = retryBaseDelay.inMicroseconds * (1 << shift);
    final jitterFactor = 0.75 + random.nextDouble() * 0.25;
    final jittered = Duration(microseconds: (rawUs * jitterFactor).round());
    return jittered > maxRetryDelay ? maxRetryDelay : jittered;
  }

  /// 评估单轮流式响应结果，决定接受、强制压缩重试、退避重试或终止报错
  static HarnessRetryDecision evaluate({
    required int attempt,
    required HarnessRetryConfig config,
    required bool overflowRecoveryAttempted,
    required HarnessTurnStreamResult result,
  }) {
    final errorMessage = result.errorMessage;
    // 1. 显式上下文溢出检测 + 单次「强制压缩并重试」兜底
    if (errorMessage != null && isExplicitContextOverflow(errorMessage)) {
      if (config.compactionEnabled && !overflowRecoveryAttempted) {
        return HarnessCompactAndRetry(fallbackErrorMessage: errorMessage);
      }
      return HarnessGiveUp(
        reason: '上下文溢出: $errorMessage',
        code: HarnessErrorCode.contextWindowInsufficient,
      );
    }

    // 2. 瞬态/限流错误: 尊重服务端退避信号，否则本地指数退避 + 0–25% jitter 后重试
    if (errorMessage != null) {
      if (_isUnrecoverableConfigError(result.errorCode)) {
        return HarnessGiveUp(reason: errorMessage, code: result.errorCode);
      }
      final rateLimited = isRateLimitOrOverloadMessage(errorMessage);
      if (config.retryUntilSuccess) {
        final effectiveMaxDelay = config.effectiveMaxRetryDelay;
        final serverDelay = result.errorRetryAfter;
        final delay = serverDelay != null
            ? (serverDelay > effectiveMaxDelay
                  ? effectiveMaxDelay
                  : serverDelay)
            : computeBackoffDelay(
                attempt: attempt,
                retryBaseDelay: config.retryBaseDelay,
                maxRetryDelay: effectiveMaxDelay,
                random: config.random,
              );
        return HarnessRetryWithDelay(delay: delay, reason: errorMessage);
      }

      if (result.errorServerShouldRetry == false) {
        return HarnessGiveUp(reason: errorMessage, code: result.errorCode);
      }
      final retryable =
          result.errorTransient ||
          result.errorServerShouldRetry == true ||
          rateLimited;
      final canRetry = retryable && attempt < config.maxRetryAttempts;
      if (canRetry) {
        final serverDelay = result.errorRetryAfter;
        if (serverDelay != null && serverDelay > config.maxRetryDelay) {
          return HarnessGiveUp(
            reason:
                '服务端要求等待 ${serverDelay.inSeconds} 秒（超过上限 ${config.maxRetryDelay.inSeconds} 秒），已终止重试: $errorMessage',
            code: result.errorCode,
          );
        }
        final delay =
            serverDelay ??
            computeBackoffDelay(
              attempt: attempt,
              retryBaseDelay: config.retryBaseDelay,
              maxRetryDelay: config.maxRetryDelay,
              random: config.random,
            );
        return HarnessRetryWithDelay(delay: delay, reason: errorMessage);
      }
      return HarnessGiveUp(
        reason: retryable
            ? '连续 ${config.maxRetryAttempts} 次请求失败: $errorMessage'
            : errorMessage,
        code: result.errorCode,
      );
    }

    final isEmptyResponse =
        result.content.isEmpty &&
        result.thoughts.isEmpty &&
        result.toolCalls.isEmpty &&
        result.reasoningRecords.isEmpty;

    // 3. 静默上下文溢出（例如输出 0 token 且输入接近/超过窗口上限）
    if (isEmptyResponse &&
        isSilentContextOverflow(
          result.usage,
          config.contextWindowTokens,
          truncatedByLength: result.truncatedReason != null,
        )) {
      if (config.compactionEnabled && !overflowRecoveryAttempted) {
        return const HarnessCompactAndRetry();
      }
      return const HarnessGiveUp(
        reason: '上下文可能已静默溢出模型窗口上限，请释放旧回复或手动压缩后重试。',
        code: HarnessErrorCode.contextWindowInsufficient,
      );
    }

    // 4. 空响应保护: 无正文无思考无工具调用视为异常响应，占用同一重试预算
    if (isEmptyResponse) {
      if (config.retryUntilSuccess || attempt < config.maxRetryAttempts) {
        final delay = computeBackoffDelay(
          attempt: attempt,
          retryBaseDelay: config.retryBaseDelay,
          maxRetryDelay: config.effectiveMaxRetryDelay,
          random: config.random,
        );
        return HarnessRetryWithDelay(delay: delay, reason: '模型返回空响应');
      }
      return HarnessGiveUp(
        reason: '模型连续 ${config.maxRetryAttempts} 次返回空响应，请检查模型配置或稍后重试。',
        code: HarnessErrorCode.modelRequestFailed,
      );
    }

    return const HarnessAcceptTurn();
  }
}
