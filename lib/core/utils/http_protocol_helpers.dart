/// 纯 Dart HTTP 协议辅助模块（零 Flutter 依赖）。
///
/// 供 Data 服务层与 Core Harness Provider 层共同复用：
/// 1. 参数化 JSON/纯文本 HTTP 错误信息提取（严格保留各调用方的输出格式与截断规则）；
/// 2. Google Interactions API `/interactions` 端点 URL 规范化。
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// 从已解码的 JSON 对象中提取错误信息，供不同协议按需配置匹配规则。
String? extractJsonErrorMessage(
  Map<String, dynamic> json, {
  bool includeStatusPrefix = false,
  bool acceptErrorString = true,
  bool acceptTopLevelMessage = true,
  bool requireErrorTypeForTopLevelMessage = false,
  bool checkNestedResponseError = false,
  bool trimMessage = false,
  bool allowEmptyMessage = false,
}) {
  final direct = formatJsonErrorValue(
    json['error'],
    includeStatusPrefix: includeStatusPrefix,
    acceptString: acceptErrorString,
    trimMessage: trimMessage,
    allowEmptyMessage: allowEmptyMessage,
  );
  if (direct != null) return direct;

  if (acceptTopLevelMessage) {
    final topLevel = _formatErrorMap(
      json,
      includeStatusPrefix: includeStatusPrefix,
      trimMessage: trimMessage,
      allowEmptyMessage: allowEmptyMessage,
    );
    if (topLevel != null) return topLevel;
  } else if (requireErrorTypeForTopLevelMessage && json['type'] == 'error') {
    final topLevel = _formatErrorMap(
      json,
      includeStatusPrefix: includeStatusPrefix,
      trimMessage: trimMessage,
      allowEmptyMessage: allowEmptyMessage,
    );
    if (topLevel != null) return topLevel;
  }

  if (checkNestedResponseError) {
    final response = json['response'];
    if (response is Map<Object?, Object?>) {
      final nested = formatJsonErrorValue(
        response['error'],
        includeStatusPrefix: includeStatusPrefix,
        acceptString: acceptErrorString,
        trimMessage: trimMessage,
        allowEmptyMessage: allowEmptyMessage,
      );
      if (nested != null) return nested;
      if (response['status'] == 'failed') {
        final failedMsg = _formatErrorMap(
          response,
          includeStatusPrefix: includeStatusPrefix,
          trimMessage: trimMessage,
          allowEmptyMessage: allowEmptyMessage,
        );
        if (failedMsg != null) return failedMsg;
      }
    }
  }

  return null;
}

/// 从原始 HTTP 响应体中提取错误信息；非 JSON 或未命中字段时回退到截断后的原文。
String extractHttpErrorMessage(
  String rawBody, {
  bool includeStatusPrefix = false,
  bool acceptErrorString = true,
  bool acceptTopLevelMessage = true,
  bool requireErrorTypeForTopLevelMessage = false,
  bool checkNestedResponseError = false,
  bool trimMessage = false,
  bool allowEmptyMessage = false,
  String? emptyFallback,
  bool trimFallback = true,
  int? maxFallbackLength,
  String truncationSuffix = '',
}) {
  final trimmed = rawBody.trim();
  if (emptyFallback != null && trimmed.isEmpty) {
    return emptyFallback;
  }

  try {
    final decoded = jsonDecode(trimFallback ? trimmed : rawBody);
    if (decoded is Map<String, dynamic>) {
      final extracted = extractJsonErrorMessage(
        decoded,
        includeStatusPrefix: includeStatusPrefix,
        acceptErrorString: acceptErrorString,
        acceptTopLevelMessage: acceptTopLevelMessage,
        requireErrorTypeForTopLevelMessage: requireErrorTypeForTopLevelMessage,
        checkNestedResponseError: checkNestedResponseError,
        trimMessage: trimMessage,
        allowEmptyMessage: allowEmptyMessage,
      );
      if (extracted != null) return extracted;
    }
  } on FormatException {
    // 非 JSON 错误响应体，回退到原始文本。
  }

  final fallback = trimFallback ? trimmed : rawBody;
  if (maxFallbackLength != null && fallback.length > maxFallbackLength) {
    return '${fallback.substring(0, maxFallbackLength)}$truncationSuffix';
  }
  return fallback;
}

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
  while (endpoint.endsWith('/')) {
    endpoint = endpoint.substring(0, endpoint.length - 1);
  }
  if (stripChatCompletions && endpoint.endsWith('/chat/completions')) {
    endpoint = endpoint.substring(
      0,
      endpoint.length - '/chat/completions'.length,
    );
  }
  if (endpoint.endsWith('/openai/interactions')) {
    endpoint =
        '${endpoint.substring(0, endpoint.length - '/openai/interactions'.length)}/interactions';
  } else if (endpoint.endsWith('/openai')) {
    endpoint = endpoint.substring(0, endpoint.length - '/openai'.length);
  }
  if (endpoint.endsWith('/interactions')) {
    return endpoint;
  }
  final uri = Uri.tryParse(endpoint);
  if (uri != null &&
      uri.host == 'generativelanguage.googleapis.com' &&
      (uri.path.isEmpty || uri.path == '/')) {
    return '$endpoint/v1beta/interactions';
  }
  return '$endpoint/interactions';
}

/// 发送 JSON POST 请求并按状态码映射异常，返回解码后的 JSON 对象。
Future<Map<String, dynamic>>
postJsonObjectWithStatusMapping<TException extends Exception>({
  required http.Client client,
  required Uri uri,
  required Map<String, String> headers,
  required Map<String, dynamic> body,
  required Duration timeout,
  required String Function(int statusCode) statusPrefixBuilder,
  required String invalidJsonMessage,
  required String timeoutMessage,
  required String failurePrefix,
  required TException Function(String message, {int? statusCode})
  exceptionBuilder,
}) async {
  try {
    final resp = await client
        .post(uri, headers: headers, body: jsonEncode(body))
        .timeout(timeout);
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (resp.statusCode != 200) {
      final detail = extractHttpErrorMessage(
        text,
        trimMessage: true,
        allowEmptyMessage: true,
        maxFallbackLength: 160,
        truncationSuffix: '…',
      );
      final prefix = statusPrefixBuilder(resp.statusCode);
      throw exceptionBuilder(
        detail.isNotEmpty ? '$prefix: $detail' : prefix,
        statusCode: resp.statusCode,
      );
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw exceptionBuilder(invalidJsonMessage);
    }
    return decoded;
  } on TException {
    rethrow;
  } on TimeoutException {
    throw exceptionBuilder(timeoutMessage);
  } catch (e) {
    throw exceptionBuilder('$failurePrefix: $e');
  }
}

/// 格式化单个 JSON 错误字段（字符串或包含 `message` / `status` 的对象）。
String? formatJsonErrorValue(
  Object? errObj, {
  bool includeStatusPrefix = false,
  bool acceptString = true,
  bool trimMessage = false,
  bool allowEmptyMessage = false,
}) {
  if (acceptString && errObj is String) {
    final value = trimMessage ? errObj.trim() : errObj;
    if (value.isNotEmpty) return value;
  }
  if (errObj is Map<Object?, Object?>) {
    return _formatErrorMap(
      errObj,
      includeStatusPrefix: includeStatusPrefix,
      trimMessage: trimMessage,
      allowEmptyMessage: allowEmptyMessage,
    );
  }
  return null;
}

String? _formatErrorMap(
  Map<Object?, Object?> map, {
  required bool includeStatusPrefix,
  required bool trimMessage,
  required bool allowEmptyMessage,
}) {
  final rawMessage = map['message'];
  if (rawMessage is! String) return null;
  final message = trimMessage ? rawMessage.trim() : rawMessage;
  if (!allowEmptyMessage && message.isEmpty) return null;
  if (includeStatusPrefix) {
    final status = map['status'];
    if (status is String && status.isNotEmpty) {
      return '[$status] $message';
    }
  }
  return message;
}
