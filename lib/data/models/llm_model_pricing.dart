import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/core/harness/types.dart';

/// 模型单价配置 (单位：USD / 1M tokens)
@immutable
class LlmModelPricing {
  final double? inputPerMillion;
  final double? outputPerMillion;
  final double? cacheReadPerMillion;
  final double? cacheWritePerMillion;

  const LlmModelPricing({
    this.inputPerMillion,
    this.outputPerMillion,
    this.cacheReadPerMillion,
    this.cacheWritePerMillion,
  });

  bool get hasAnyPrice =>
      inputPerMillion != null ||
      outputPerMillion != null ||
      cacheReadPerMillion != null ||
      cacheWritePerMillion != null;

  /// 按当前单价计算 [TokenUsage] 的美元费用；若完全无可用定价则返回 null。
  ///
  /// - `input`: 未缓存输入，按 [inputPerMillion] 计费
  /// - `output`: 输出，按 [outputPerMillion] 计费
  /// - `cacheRead`: 优先按 [cacheReadPerMillion] 计费，未配置时回退 [inputPerMillion]
  /// - `cacheWrite`: 优先按 [cacheWritePerMillion] 计费，未配置时回退 [inputPerMillion]
  double? estimateCostUsd(TokenUsage usage) {
    if (!hasAnyPrice) return null;
    final inRate = inputPerMillion ?? 0.0;
    final outRate = outputPerMillion ?? 0.0;
    final cacheReadRate = cacheReadPerMillion ?? inRate;
    final cacheWriteRate = cacheWritePerMillion ?? inRate;
    return (usage.input * inRate +
            usage.output * outRate +
            usage.cacheRead * cacheReadRate +
            usage.cacheWrite * cacheWriteRate) /
        1000000.0;
  }

  /// 格式化单价为紧凑小数字符串 (去除末尾多余的 0)
  static String formatRate(double? rate) {
    if (rate == null || !rate.isFinite) return '';
    if (rate == 0) return '0';
    var text = rate.toStringAsFixed(6);
    text = text.replaceFirst(RegExp(r'0+$'), '');
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    return text;
  }

  /// 从 models.dev 或兼容网关的 `cost` 对象解析 (单位：USD / 1M tokens)
  static LlmModelPricing? fromPerMillionMap(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final pricing = LlmModelPricing(
      inputPerMillion: _parseRate(raw['input'] ?? raw['prompt']),
      outputPerMillion: _parseRate(raw['output'] ?? raw['completion']),
      cacheReadPerMillion: _parseRate(
        raw['cache_read'] ?? raw['cacheRead'] ?? raw['input_cache_read'],
      ),
      cacheWritePerMillion: _parseRate(
        raw['cache_write'] ?? raw['cacheWrite'] ?? raw['input_cache_write'],
      ),
    );
    return pricing.hasAnyPrice ? pricing : null;
  }

  /// 从 OpenRouter 等网关的 `pricing` 对象解析 (单位：USD / 1 token -> 换算为 USD / 1M tokens)
  static LlmModelPricing? fromPerTokenMap(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final pricing = LlmModelPricing(
      inputPerMillion: _parseRate(
        raw['prompt'] ?? raw['input'],
        scale: 1000000.0,
      ),
      outputPerMillion: _parseRate(
        raw['completion'] ?? raw['output'],
        scale: 1000000.0,
      ),
      cacheReadPerMillion: _parseRate(
        raw['input_cache_read'] ?? raw['cache_read'] ?? raw['cacheRead'],
        scale: 1000000.0,
      ),
      cacheWritePerMillion: _parseRate(
        raw['input_cache_write'] ?? raw['cache_write'] ?? raw['cacheWrite'],
        scale: 1000000.0,
      ),
    );
    return pricing.hasAnyPrice ? pricing : null;
  }

  static double? _parseRate(Object? raw, {double scale = 1.0}) {
    final double? parsed = switch (raw) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s.trim()),
      _ => null,
    };
    if (parsed == null || !parsed.isFinite || parsed < 0) return null;
    final scaled = parsed * scale;
    if (!scaled.isFinite || scaled < 0) return null;
    // 消除浮点乘以 1e6 带来的尾数抖动 (如 2.5000000000000004)
    return (scaled * 1000000.0).round() / 1000000.0;
  }

  Map<String, dynamic> toJson() => {
    if (inputPerMillion != null) 'inputPerMillion': inputPerMillion,
    if (outputPerMillion != null) 'outputPerMillion': outputPerMillion,
    if (cacheReadPerMillion != null) 'cacheReadPerMillion': cacheReadPerMillion,
    if (cacheWritePerMillion != null)
      'cacheWritePerMillion': cacheWritePerMillion,
  };

  static LlmModelPricing? fromJson(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final pricing = LlmModelPricing(
      inputPerMillion: _parseRate(raw['inputPerMillion']),
      outputPerMillion: _parseRate(raw['outputPerMillion']),
      cacheReadPerMillion: _parseRate(raw['cacheReadPerMillion']),
      cacheWritePerMillion: _parseRate(raw['cacheWritePerMillion']),
    );
    return pricing.hasAnyPrice ? pricing : null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LlmModelPricing &&
        other.inputPerMillion == inputPerMillion &&
        other.outputPerMillion == outputPerMillion &&
        other.cacheReadPerMillion == cacheReadPerMillion &&
        other.cacheWritePerMillion == cacheWritePerMillion;
  }

  @override
  int get hashCode => Object.hash(
    inputPerMillion,
    outputPerMillion,
    cacheReadPerMillion,
    cacheWritePerMillion,
  );
}
