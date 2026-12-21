import 'package:novelai_harness/core/harness/types.dart';

/// 多供应商上下文溢出报错正则表（移植自 `pi/packages/ai/src/utils/overflow.ts`）。
final List<RegExp> kOverflowPatterns = [
  // Anthropic
  RegExp(r'prompt is too long', caseSensitive: false),
  RegExp(r'request_too_large', caseSensitive: false),
  // OpenAI / Azure
  RegExp(r'exceeds the context window', caseSensitive: false),
  RegExp(r'maximum context length', caseSensitive: false),
  RegExp(r'context_length_exceeded', caseSensitive: false),
  RegExp(r'too many tokens', caseSensitive: false),
  // Google Gemini
  RegExp(r'input token count.*exceeds', caseSensitive: false),
  RegExp(r'exceeds the maximum number of tokens allowed', caseSensitive: false),
  // DashScope / Qwen
  RegExp(r'range of input length', caseSensitive: false),
  // HTTP 413 Payload Too Large
  RegExp(
    r'\b413\b|payload too large|request entity too large',
    caseSensitive: false,
  ),
  // LiteLLM / OpenRouter / DeepSeek / z.ai / Ollama / vLLM / Bedrock
  RegExp(r'prompt too long', caseSensitive: false),
  RegExp(
    r'max_tokens.*exceeded|context window.*exceeded',
    caseSensitive: false,
  ),
  RegExp(r'input is too long', caseSensitive: false),
  RegExp(r'token limit exceeded', caseSensitive: false),
  RegExp(r'num_ctx.*exceed', caseSensitive: false),
];

/// 明确不属于上下文溢出的报错排除表（如限流、节流、并发限制），防止误触发强制压缩。
final List<RegExp> kNonOverflowPatterns = [
  RegExp(r'rate[_ ]?limit', caseSensitive: false),
  RegExp(r'too many requests', caseSensitive: false),
  RegExp(r'\bthrottl(e|ed|ing)\b', caseSensitive: false),
  RegExp(r'quota exceeded', caseSensitive: false),
  RegExp(r'tokens per min(ute)?\b', caseSensitive: false),
  RegExp(r'\bTPM\b|\bRPM\b'),
];

/// 判断错误文本是否明确属于「请求上下文超出模型窗口上限」。
bool isExplicitContextOverflow(String errorMessage) {
  final trimmed = errorMessage.trim();
  if (trimmed.isEmpty) return false;
  if (kNonOverflowPatterns.any((re) => re.hasMatch(trimmed))) {
    return false;
  }
  return kOverflowPatterns.any((re) => re.hasMatch(trimmed));
}

/// 静默上下文溢出检测（部分网关不返回明确错误，而是直接截断且输出为 0 Token）。
bool isSilentContextOverflow(
  TokenUsage? usage,
  int contextWindowTokens, {
  required bool truncatedByLength,
}) {
  if (usage == null || contextWindowTokens <= 0) return false;
  if (usage.totalInput > contextWindowTokens) return true;
  if (truncatedByLength &&
      usage.output == 0 &&
      usage.totalInput >= contextWindowTokens * 0.99) {
    return true;
  }
  return false;
}
