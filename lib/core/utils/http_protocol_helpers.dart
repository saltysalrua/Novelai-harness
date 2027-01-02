/// 纯 Dart HTTP 协议辅助模块（零 Flutter 依赖）。
///
/// 供 Data 服务层与 Core Harness Provider 层共同复用：
/// 参数化 JSON/纯文本 HTTP 错误信息提取（严格保留各调用方的输出格式与截断规则）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';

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
  } on FormatException catch (error, stackTrace) {
    // 非 JSON 错误响应体，回退到原始文本。
    DiagnosticLogger.logError(
      scope: 'HttpProtocolHelpers',
      operation: 'extractHttpErrorMessage.decodeJson',
      error: error,
      stackTrace: stackTrace,
    );
  }

  final fallback = trimFallback ? trimmed : rawBody;
  if (maxFallbackLength != null && fallback.length > maxFallbackLength) {
    return '${fallback.substring(0, maxFallbackLength)}$truncationSuffix';
  }
  return fallback;
}

/// 发送 JSON GET 请求并按状态码映射异常，返回解码后的 JSON 值（对象或列表等）。
Future<Object?> getJsonWithStatusMapping<TException extends Exception>({
  required http.Client client,
  required Uri uri,
  Map<String, String>? headers,
  required Duration timeout,
  required String Function(int statusCode) statusPrefixBuilder,
  String? invalidJsonMessage,
  required String timeoutMessage,
  required String failurePrefix,
  required TException Function(String message, {int? statusCode})
  exceptionBuilder,
  bool expectJsonObject = false,
  bool decodeNon200AsEnvelope = false,
  TException Function()? timeoutExceptionBuilder,
  TException Function(http.ClientException error)? clientExceptionBuilder,
  TException Function(int statusCode, String rawBody)? statusErrorBuilder,
  TException Function(int statusCode, FormatException error)?
  formatExceptionBuilder,
  void Function(Map<String, dynamic> decoded, int statusCode)?
  envelopeValidator,
  List<Duration> retryDelays = const [],
  bool Function(int statusCode)? isTransientStatus,
  bool retryOnDecodeError = false,
  bool retryOnTransportError = false,
  bool Function(String trimmedBody)? isRetryableHtmlBody,
  String? htmlBodyErrorMessage,
}) {
  return _sendJsonWithStatusMapping<TException>(
    send: () => client.get(uri, headers: headers),
    timeout: timeout,
    statusPrefixBuilder: statusPrefixBuilder,
    invalidJsonMessage: invalidJsonMessage,
    timeoutMessage: timeoutMessage,
    failurePrefix: failurePrefix,
    exceptionBuilder: exceptionBuilder,
    expectJsonObject: expectJsonObject,
    decodeNon200AsEnvelope: decodeNon200AsEnvelope,
    timeoutExceptionBuilder: timeoutExceptionBuilder,
    clientExceptionBuilder: clientExceptionBuilder,
    statusErrorBuilder: statusErrorBuilder,
    formatExceptionBuilder: formatExceptionBuilder,
    envelopeValidator: envelopeValidator,
    retryDelays: retryDelays,
    isTransientStatus: isTransientStatus,
    retryOnDecodeError: retryOnDecodeError,
    retryOnTransportError: retryOnTransportError,
    isRetryableHtmlBody: isRetryableHtmlBody,
    htmlBodyErrorMessage: htmlBodyErrorMessage,
  );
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
  bool decodeNon200AsEnvelope = false,
  TException Function()? timeoutExceptionBuilder,
  TException Function(http.ClientException error)? clientExceptionBuilder,
  TException Function(int statusCode, String rawBody)? statusErrorBuilder,
  TException Function(int statusCode, FormatException error)?
  formatExceptionBuilder,
  void Function(Map<String, dynamic> decoded, int statusCode)?
  envelopeValidator,
  List<Duration> retryDelays = const [],
  bool Function(int statusCode)? isTransientStatus,
  bool retryOnDecodeError = false,
  bool retryOnTransportError = false,
  bool Function(String trimmedBody)? isRetryableHtmlBody,
  String? htmlBodyErrorMessage,
}) async {
  final encodedBody = jsonEncode(body);
  final decoded = await _sendJsonWithStatusMapping<TException>(
    send: () => client.post(uri, headers: headers, body: encodedBody),
    timeout: timeout,
    statusPrefixBuilder: statusPrefixBuilder,
    invalidJsonMessage: invalidJsonMessage,
    timeoutMessage: timeoutMessage,
    failurePrefix: failurePrefix,
    exceptionBuilder: exceptionBuilder,
    expectJsonObject: true,
    decodeNon200AsEnvelope: decodeNon200AsEnvelope,
    timeoutExceptionBuilder: timeoutExceptionBuilder,
    clientExceptionBuilder: clientExceptionBuilder,
    statusErrorBuilder: statusErrorBuilder,
    formatExceptionBuilder: formatExceptionBuilder,
    envelopeValidator: envelopeValidator,
    retryDelays: retryDelays,
    isTransientStatus: isTransientStatus,
    retryOnDecodeError: retryOnDecodeError,
    retryOnTransportError: retryOnTransportError,
    isRetryableHtmlBody: isRetryableHtmlBody,
    htmlBodyErrorMessage: htmlBodyErrorMessage,
  );
  return decoded! as Map<String, dynamic>;
}

Future<Object?> _sendJsonWithStatusMapping<TException extends Exception>({
  required Future<http.Response> Function() send,
  required Duration timeout,
  required String Function(int statusCode) statusPrefixBuilder,
  required String? invalidJsonMessage,
  required String timeoutMessage,
  required String failurePrefix,
  required TException Function(String message, {int? statusCode})
  exceptionBuilder,
  required bool expectJsonObject,
  required bool decodeNon200AsEnvelope,
  TException Function()? timeoutExceptionBuilder,
  TException Function(http.ClientException error)? clientExceptionBuilder,
  TException Function(int statusCode, String rawBody)? statusErrorBuilder,
  TException Function(int statusCode, FormatException error)?
  formatExceptionBuilder,
  void Function(Map<String, dynamic> decoded, int statusCode)?
  envelopeValidator,
  required List<Duration> retryDelays,
  bool Function(int statusCode)? isTransientStatus,
  required bool retryOnDecodeError,
  required bool retryOnTransportError,
  bool Function(String trimmedBody)? isRetryableHtmlBody,
  String? htmlBodyErrorMessage,
}) async {
  final maxAttempts = retryDelays.length + 1;
  for (var attempt = 0; attempt < maxAttempts; attempt++) {
    final hasRetryLeft = attempt < retryDelays.length;
    try {
      final resp = await send().timeout(timeout);
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (resp.statusCode != 200 && !decodeNon200AsEnvelope) {
        if (hasRetryLeft &&
            isTransientStatus != null &&
            isTransientStatus(resp.statusCode)) {
          await Future<void>.delayed(retryDelays[attempt]);
          continue;
        }
        if (statusErrorBuilder != null) {
          throw statusErrorBuilder(resp.statusCode, text);
        }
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

      if (isRetryableHtmlBody != null && isRetryableHtmlBody(text.trim())) {
        if (hasRetryLeft) {
          await Future<void>.delayed(retryDelays[attempt]);
          continue;
        }
        throw exceptionBuilder(
          htmlBodyErrorMessage ?? (invalidJsonMessage ?? '服务返回非 JSON 响应'),
          statusCode: resp.statusCode,
        );
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException catch (e) {
        if (retryOnDecodeError && hasRetryLeft) {
          await Future<void>.delayed(retryDelays[attempt]);
          continue;
        }
        if (formatExceptionBuilder != null) {
          throw formatExceptionBuilder(resp.statusCode, e);
        }
        if (invalidJsonMessage != null && !retryOnDecodeError) {
          rethrow;
        }
        throw exceptionBuilder(
          invalidJsonMessage ?? '$failurePrefix: $e',
          statusCode: resp.statusCode,
        );
      }

      if (expectJsonObject && decoded is! Map<String, dynamic>) {
        throw exceptionBuilder(
          invalidJsonMessage ?? '响应不是有效的 JSON 对象',
          statusCode: resp.statusCode,
        );
      }
      if (envelopeValidator != null && decoded is Map<String, dynamic>) {
        envelopeValidator(decoded, resp.statusCode);
      }
      return decoded;
    } on TException {
      rethrow;
    } on TimeoutException {
      if (timeoutExceptionBuilder != null) {
        throw timeoutExceptionBuilder();
      }
      throw exceptionBuilder(timeoutMessage);
    } on http.ClientException catch (e) {
      if (retryOnTransportError && hasRetryLeft) {
        await Future<void>.delayed(retryDelays[attempt]);
        continue;
      }
      if (clientExceptionBuilder != null) {
        throw clientExceptionBuilder(e);
      }
      throw exceptionBuilder('$failurePrefix: $e');
    } catch (e) {
      if (retryOnTransportError && hasRetryLeft) {
        await Future<void>.delayed(retryDelays[attempt]);
        continue;
      }
      throw exceptionBuilder('$failurePrefix: $e');
    }
  }

  throw exceptionBuilder(failurePrefix);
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
