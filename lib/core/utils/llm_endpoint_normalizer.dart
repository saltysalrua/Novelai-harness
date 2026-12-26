/// 纯 Dart LLM 协议端点 URL 规范化模块（零 Flutter 依赖，零 `lib/data/` 依赖）。
///
/// 统一收口尾斜杠裁剪、协议路径后缀常量、后缀剥离与 Google Host 路径改写，
/// 供 `lib/core/harness/providers/` 与 `lib/data/` 共同复用，消除跨模块漂移。
library;

const String kChatCompletionsPath = '/chat/completions';
const String kResponsesPath = '/responses';
const String kMessagesPath = '/messages';
const String kInteractionsPath = '/interactions';
const String kImagesGenerationsPath = '/images/generations';
const String kOpenAiModelsPath = '/models';
const String kOllamaTagsPath = '/api/tags';
const String kGoogleGenerativeLanguageHost =
    'generativelanguage.googleapis.com';

/// 全部 LLM 对话与图像协议路径后缀（供 `/models` 推导时剥离）。
const List<String> kLlmEndpointSuffixes = [
  kChatCompletionsPath,
  kResponsesPath,
  kMessagesPath,
  kInteractionsPath,
  kImagesGenerationsPath,
];

/// 非图像协议路径后缀（供 `/images/generations` 推导时剥离）。
const List<String> kLlmNonImageEndpointSuffixes = [
  kChatCompletionsPath,
  kResponsesPath,
  kMessagesPath,
  kInteractionsPath,
];

/// OpenAI 兼容 Provider 支持的完整协议路径后缀。
const List<String> kOpenAiCompatibleChatSuffixes = [
  kChatCompletionsPath,
  kResponsesPath,
  kMessagesPath,
];

/// 裁剪 URL 首尾空白与尾部斜杠。
///
/// [singleOnly] 为 true 时仅剥离单个尾斜杠以兼容历史调用方的精确行为。
String trimTrailingSlashes(String rawUrl, {bool singleOnly = false}) {
  var value = rawUrl.trim();
  if (singleOnly) {
    if (value.endsWith('/')) {
      return value.substring(0, value.length - 1);
    }
    return value;
  }
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// 若 [url] 以 [suffixes] 中的任一后缀结尾，则剥离首个匹配后缀并返回结果。
String stripEndpointSuffix(String url, Iterable<String> suffixes) {
  for (final suffix in suffixes) {
    if (url.endsWith(suffix)) {
      return url.substring(0, url.length - suffix.length);
    }
  }
  return url;
}

/// 判断配置端点是否为 Google Interactions API (`/interactions`)。
bool isInteractionsEndpoint(String baseUrl) {
  final endpoint = baseUrl.trim();
  return endpoint.endsWith(kInteractionsPath) ||
      endpoint.endsWith('$kInteractionsPath/');
}

/// 判断路径是否指向 OpenAI Responses API (`/responses`，大小写不敏感)。
bool isResponsesEndpointPath(String path) =>
    path.toLowerCase().endsWith(kResponsesPath);

/// 判断路径是否指向 Anthropic Messages API (`/messages`，大小写不敏感)。
bool isMessagesEndpointPath(String path) =>
    path.toLowerCase().endsWith(kMessagesPath);

bool _isGoogleRootPath(Uri? uri) =>
    uri != null &&
    uri.host == kGoogleGenerativeLanguageHost &&
    (uri.path.isEmpty || uri.path == '/');

/// 规范化 Google Interactions API `/interactions` 端点地址。
///
/// - [stripChatCompletions]：为 true 时剥离尾部 `/chat/completions`（供 ImageEditService 使用）；
/// - [emptyReturnsEmpty]：为 true 时空字符串直接返回空字符串。
String normalizeGoogleInteractionsEndpoint(
  String rawBaseUrl, {
  bool stripChatCompletions = false,
  bool emptyReturnsEmpty = false,
}) {
  var endpoint = rawBaseUrl.trim();
  if (endpoint.isEmpty && emptyReturnsEmpty) return '';
  endpoint = trimTrailingSlashes(endpoint);
  if (stripChatCompletions) {
    endpoint = stripEndpointSuffix(endpoint, const [kChatCompletionsPath]);
  }
  if (endpoint.endsWith('/openai$kInteractionsPath')) {
    endpoint =
        '${endpoint.substring(0, endpoint.length - '/openai$kInteractionsPath'.length)}$kInteractionsPath';
  } else {
    endpoint = stripEndpointSuffix(endpoint, const ['/openai']);
  }
  if (endpoint.endsWith(kInteractionsPath)) {
    return endpoint;
  }
  if (_isGoogleRootPath(Uri.tryParse(endpoint))) {
    return '$endpoint/v1beta$kInteractionsPath';
  }
  return '$endpoint$kInteractionsPath';
}

/// 根据协议默认路径拼接完整 LLM 请求端点（供 `LlmProviderConfig.fullEndpointUrl` 使用）。
String normalizeLlmProtocolEndpoint(
  String baseUrl, {
  required String defaultPath,
  bool isGoogleInteractions = false,
  bool isOpenAiChat = false,
}) {
  var base = trimTrailingSlashes(baseUrl);
  if (base.isEmpty) return '';
  if (base.endsWith(defaultPath)) return base;
  if (isGoogleInteractions) {
    base = stripEndpointSuffix(base, const ['/openai']);
    if (_isGoogleRootPath(Uri.tryParse(base))) {
      return '$base/v1beta$defaultPath';
    }
  } else if (isOpenAiChat) {
    final uri = Uri.tryParse(base);
    if (uri != null &&
        uri.host == kGoogleGenerativeLanguageHost &&
        (base.endsWith('/v1beta') || base.endsWith('/v1'))) {
      return '$base/openai$defaultPath';
    }
  }
  return '$base$defaultPath';
}

/// 规范化 `/chat/completions` 完整端点（保留单尾斜杠裁剪与不自动改写 Google 路径的语义）。
String normalizeChatCompletionsEndpoint(String baseUrl) {
  final base = trimTrailingSlashes(baseUrl, singleOnly: true);
  if (base.isEmpty) return '';
  if (base.endsWith(kChatCompletionsPath)) return base;
  return '$base$kChatCompletionsPath';
}

/// 规范化 `/images/generations` 完整端点（火山方舟 Seedream / OpenAI Images）。
String normalizeImagesGenerationsEndpoint(String baseUrl) {
  var endpoint = trimTrailingSlashes(baseUrl);
  if (endpoint.isEmpty) return '';
  endpoint = stripEndpointSuffix(endpoint, kLlmNonImageEndpointSuffixes);
  if (endpoint.endsWith(kImagesGenerationsPath)) {
    return endpoint;
  }
  return '$endpoint$kImagesGenerationsPath';
}

/// 规范化远程模型列表拉取端点（`/models` 或 Ollama `/api/tags`）。
String normalizeModelsListEndpoint(
  String baseUrl, {
  required bool isGoogleInteractions,
}) {
  var base = trimTrailingSlashes(baseUrl);
  if (base.isEmpty) return '';
  base = stripEndpointSuffix(base, kLlmEndpointSuffixes);

  if (isGoogleInteractions) {
    base = stripEndpointSuffix(base, const ['/openai']);
    if (_isGoogleRootPath(Uri.tryParse(base))) {
      return '$base/v1beta$kOpenAiModelsPath';
    }
  }

  if (base.endsWith(kOpenAiModelsPath) || base.endsWith(kOllamaTagsPath)) {
    return base;
  }

  // Ollama 端口 11434 且无 /v1 时优先 /api/tags，或直接拼接 /models
  if (base.contains(':11434') && !base.contains('/v1')) {
    return '$base$kOllamaTagsPath';
  }

  return '$base$kOpenAiModelsPath';
}

/// 确保 OpenAI 兼容 Provider 的端点带有完整协议后缀；缺失时补全 `/chat/completions`。
String ensureOpenAiCompatibleChatEndpoint(String baseUrl) {
  final endpoint = baseUrl.trim();
  if (kOpenAiCompatibleChatSuffixes.any(endpoint.endsWith)) {
    return endpoint;
  }
  final clean = trimTrailingSlashes(endpoint, singleOnly: true);
  return '$clean$kChatCompletionsPath';
}

/// 裁剪全部尾斜杠并在尚未带有 [suffix] 时追加该后缀（供 Embedding 等简单端点拼接使用）。
String appendEndpointSuffix(String baseUrl, String suffix) {
  final clean = trimTrailingSlashes(baseUrl);
  if (clean.endsWith(suffix)) {
    return clean;
  }
  return '$clean$suffix';
}
