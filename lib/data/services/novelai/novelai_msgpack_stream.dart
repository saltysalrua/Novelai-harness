import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:msgpack_dart/msgpack_dart.dart' as msgpack;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/novelai/byte_frame_buffer.dart';
import 'package:novelai_harness/data/services/novelai/novelai_zip_extractor.dart';

/// 解析 NovelAI HTTP 状态码为可读异常
NovelAiException parseNovelAiHttpError(
  http.Response response,
  String defaultPrefix,
) {
  final status = response.statusCode;
  final body = response.body;

  if (status == 401) {
    return NovelAiException(
      '$defaultPrefix: API Key 无效或已过期 (HTTP 401)',
      statusCode: status,
    );
  }
  if (status == 402) {
    return NovelAiException(
      '$defaultPrefix: Anlas 点数不足或需要激活订阅 (HTTP 402)',
      statusCode: status,
    );
  }
  if (status == 429) {
    return NovelAiException(
      '$defaultPrefix: 官方并发超限，请稍后重试 (HTTP 429)',
      statusCode: status,
    );
  }
  if (status == 400) {
    return NovelAiException(
      '$defaultPrefix: 参数校验失败 (HTTP 400): $body',
      statusCode: status,
    );
  }
  return NovelAiException(
    '$defaultPrefix (HTTP $status): $body',
    statusCode: status,
  );
}

/// NovelAI Msgpack 流式生图/重绘执行器
class NovelAiMsgpackStreamExecutor {
  NovelAiMsgpackStreamExecutor({
    required this.httpClient,
    required this.streamEndpoint,
    required this.requestTimeout,
    required this.streamIdleTimeout,
    required this.metaTimeout,
    required this.retryDelay,
  });

  static const String _correlationChars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  static final Random _random = Random.secure();

  final http.Client httpClient;
  final String streamEndpoint;
  final Duration requestTimeout;
  final Duration streamIdleTimeout;
  final Duration metaTimeout;
  final Duration retryDelay;

  Stream<NaiStreamProgress> execute({
    required String apiKey,
    required String body,
    required int totalSteps,
    required String httpErrorPrefix,
    required String streamErrorFallback,
    required String emptyStreamMessage,
  }) async* {
    final streamedResponse = await _openStreamWithRetry(
      apiKey: apiKey,
      body: body,
      httpErrorPrefix: httpErrorPrefix,
    );

    final buffer = ByteFrameBuffer();
    var messageCount = 0;
    var hasYieldedFinal = false;
    Uint8List? lastReceivedImage;

    await for (final chunk in streamedResponse.stream.timeout(
      streamIdleTimeout,
    )) {
      buffer.append(chunk);

      while (buffer.available >= 4) {
        final messageLength = buffer.peekUint32BE();
        if (buffer.available < 4 + messageLength) break;

        final messageBytes = buffer.takeFrame(messageLength);
        messageCount += 1;

        final event = _decodeMsgpackFrame(
          messageBytes: messageBytes,
          messageCount: messageCount,
          totalSteps: totalSteps,
          streamErrorFallback: streamErrorFallback,
        );
        if (event == null) continue;

        if (event.error != null) {
          yield event.progress!;
          return;
        }
        if (event.imageBytes != null) {
          lastReceivedImage = event.imageBytes;
        }
        if (event.progress != null) {
          if (event.isFinal) hasYieldedFinal = true;
          yield event.progress!;
        }
      }
    }

    if (!hasYieldedFinal) {
      final fallback = await _resolveFallbackFinal(
        buffer: buffer,
        lastReceivedImage: lastReceivedImage,
        totalSteps: totalSteps,
      );
      if (fallback != null) {
        hasYieldedFinal = true;
        yield fallback;
        return;
      }
    }

    if (!hasYieldedFinal) {
      yield NaiStreamProgress.error(emptyStreamMessage);
    }
  }

  Future<http.StreamedResponse> _openStreamWithRetry({
    required String apiKey,
    required String body,
    required String httpErrorPrefix,
  }) async {
    final requestHeaders = {
      'Content-Type': 'application/json',
      'Accept': 'application/x-msgpack',
      'Authorization': 'Bearer ${apiKey.trim()}',
      'x-correlation-id': _generateCorrelationId(),
      'x-initiated-at': DateTime.now().toUtc().toIso8601String(),
    };
    final uri = Uri.parse(streamEndpoint);

    http.Request createRequest() {
      final req = http.Request('POST', uri);
      req.headers.addAll(requestHeaders);
      req.body = body;
      return req;
    }

    http.StreamedResponse streamedResponse = await httpClient
        .send(createRequest())
        .timeout(requestTimeout);

    // 429 智能重试：先消费/取消废弃响应流，防止泄漏底层 socket 连接
    if (streamedResponse.statusCode == 429) {
      await _discardResponseStream(streamedResponse);
      await Future<void>.delayed(retryDelay);
      streamedResponse = await httpClient
          .send(createRequest())
          .timeout(requestTimeout);
    }

    if (streamedResponse.statusCode != 200) {
      final errorBytes = await streamedResponse.stream.toBytes().timeout(
        metaTimeout,
      );
      final errorBody = utf8.decode(errorBytes, allowMalformed: true);
      throw parseNovelAiHttpError(
        http.Response(errorBody, streamedResponse.statusCode),
        httpErrorPrefix,
      );
    }
    return streamedResponse;
  }

  ({
    NaiStreamProgress? progress,
    Uint8List? imageBytes,
    bool isFinal,
    String? error,
  })?
  _decodeMsgpackFrame({
    required Uint8List messageBytes,
    required int messageCount,
    required int totalSteps,
    required String streamErrorFallback,
  }) {
    try {
      final decoded = msgpack.deserialize(messageBytes);
      if (decoded is! Map) return null;

      final msgMap = decoded.map(
        (key, value) => MapEntry(key.toString(), value),
      );

      final eventType = msgMap['event_type']?.toString();
      if (eventType == 'error' || msgMap.containsKey('error')) {
        final err =
            (msgMap['message'] ?? msgMap['error'] ?? streamErrorFallback)
                .toString();
        return (
          progress: NaiStreamProgress.error(err),
          imageBytes: null,
          isFinal: false,
          error: err,
        );
      }

      final imageBytes = _decodeStreamImage(msgMap['image'] ?? msgMap['data']);
      if (imageBytes == null || imageBytes.isEmpty) return null;

      if (eventType == 'final') {
        return (
          progress: NaiStreamProgress.finalResult(
            finalImage: imageBytes,
            totalSteps: totalSteps,
          ),
          imageBytes: imageBytes,
          isFinal: true,
          error: null,
        );
      }
      if (eventType == null ||
          eventType.isEmpty ||
          eventType == 'intermediate') {
        final stepIx = _asInt(msgMap['step_ix']);
        final currentStep = stepIx != null ? stepIx + 1 : messageCount;
        return (
          progress: NaiStreamProgress.intermediate(
            previewImage: imageBytes,
            currentStep: currentStep,
            totalSteps: totalSteps,
          ),
          imageBytes: imageBytes,
          isFinal: false,
          error: null,
        );
      }
      return (
        progress: null,
        imageBytes: imageBytes,
        isFinal: false,
        error: null,
      );
    } catch (error, stackTrace) {
      // 容错忽略单帧解码失败
      DiagnosticLogger.logError(
        scope: 'NovelAiService',
        operation: 'decodeStreamFrame',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<NaiStreamProgress?> _resolveFallbackFinal({
    required ByteFrameBuffer buffer,
    required Uint8List? lastReceivedImage,
    required int totalSteps,
  }) async {
    if (buffer.available > 0) {
      final leftoverBytes = buffer.takeRemaining();
      if (isNovelAiZipBytes(leftoverBytes)) {
        final images = await extractImagesFromNovelAiZipIsolated(leftoverBytes);
        if (images.isNotEmpty) {
          return NaiStreamProgress.finalResult(
            finalImage: images.first,
            totalSteps: totalSteps,
          );
        }
      }
    }

    if (lastReceivedImage != null && lastReceivedImage.isNotEmpty) {
      return NaiStreamProgress.finalResult(
        finalImage: lastReceivedImage,
        totalSteps: totalSteps,
      );
    }
    return null;
  }

  Future<void> _discardResponseStream(http.StreamedResponse response) async {
    final sub = response.stream.listen((_) {}, onError: (_) {});
    try {
      await sub.asFuture<void>().timeout(const Duration(seconds: 2));
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'NovelAiService',
        operation: 'discardResponseStream',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      await sub.cancel();
    }
  }

  static String _generateCorrelationId() {
    return List.generate(
      6,
      (_) => _correlationChars[_random.nextInt(_correlationChars.length)],
      growable: false,
    ).join();
  }

  static int? _asInt(Object? val) {
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val is String) return int.tryParse(val);
    return null;
  }

  static Uint8List? _decodeStreamImage(Object? value) {
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    if (value is String && value.isNotEmpty) {
      try {
        final str = stripDataUrlPrefix(value, prefix: 'data:image');
        return Uint8List.fromList(base64Decode(str));
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'NovelAiService',
          operation: 'decodeStreamImageBase64',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return null;
  }
}
