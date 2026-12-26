import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/img2img_image_service.dart';
import 'package:novelai_harness/data/services/novelai/async_lock.dart';
import 'package:novelai_harness/data/services/novelai/novelai_msgpack_stream.dart';
import 'package:novelai_harness/data/services/novelai/novelai_zip_extractor.dart';
import 'package:novelai_harness/data/services/precise_reference_image_service.dart';
import 'package:novelai_harness/data/services/vibe_transfer_service.dart';

export 'package:novelai_harness/data/services/novelai/async_lock.dart'
    show AsyncLock;
export 'package:novelai_harness/data/services/novelai/novelai_zip_extractor.dart'
    show extractImagesFromNovelAiZipBytes;

/// NovelAI 官方 API 服务
class NovelAiService {
  static const String _host = 'https://image.novelai.net';
  static const String _generateEndpoint = '$_host/ai/generate-image';
  static const String _generateStreamEndpoint =
      '$_host/ai/generate-image-stream';
  static const String _encodeVibeEndpoint = '$_host/ai/encode-vibe';
  static const String _upscaleEndpoint = '$_host/ai/upscale';

  /// V5 换代后 /ai/upscale 使用的固定模型与去模糊参数 (服务端不再接受 scale)
  static const String _upscaleModel = 'nai-diffusion-5-curated';
  static const int _upscaleDeclaredBlurSigma = 0;
  static const String _tagsEndpoint = '$_host/ai/generate-image/suggest-tags';
  static const String _userDataEndpoint = '$_host/user/data';

  static const Duration defaultRequestTimeout = Duration(seconds: 120);
  static const Duration defaultStreamIdleTimeout = Duration(seconds: 90);
  static const Duration defaultMetaTimeout = Duration(seconds: 25);

  final AsyncLock _lock = AsyncLock();
  final http.Client _httpClient;
  final bool _ownsClient;
  final Duration requestTimeout;
  final Duration streamIdleTimeout;
  final Duration metaTimeout;
  final Duration retryDelay;
  late final NovelAiMsgpackStreamExecutor _streamExecutor;

  NovelAiService({
    http.Client? httpClient,
    this.requestTimeout = defaultRequestTimeout,
    this.streamIdleTimeout = defaultStreamIdleTimeout,
    this.metaTimeout = defaultMetaTimeout,
    this.retryDelay = const Duration(milliseconds: 2500),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null {
    _streamExecutor = NovelAiMsgpackStreamExecutor(
      httpClient: _httpClient,
      streamEndpoint: _generateStreamEndpoint,
      requestTimeout: requestTimeout,
      streamIdleTimeout: streamIdleTimeout,
      metaTimeout: metaTimeout,
      retryDelay: retryDelay,
    );
  }

  /// 关闭内部自建的 HTTP 客户端；若由外部注入客户端则交由调用方管理。
  void close() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  /// 实时流式生成插画 (输出中间去噪步数预览与最终成图)
  Stream<NaiStreamProgress> generateImageStream({
    required String apiKey,
    required NaiGenerationParams params,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key，请在设置中输入有效的 Token。');
    }

    // 官方流式端点仅支持 V4+ 模型，旧模型静默降级为标准 ZIP 归档模式
    // (必须在拿锁前判断：generateImage 内部会自行加锁，不可重入)
    if (!params.model.isV4OrAbove) {
      final images = await generateImage(apiKey: apiKey, params: params);
      if (images.isEmpty) {
        yield NaiStreamProgress.error('生图响应中未包含任何图片。');
      } else {
        yield NaiStreamProgress.finalResult(
          finalImage: images.first,
          totalSteps: params.effectiveSteps,
        );
      }
      return;
    }

    await _lock.acquire();
    try {
      final preparedRefs = await _preparePreciseReferences(
        params,
        forInpaint: false,
      );
      final preparedVibes = await _prepareVibeImagesLocked(
        apiKey: apiKey,
        params: params,
      );
      final preparedImg2Img = await _prepareImg2ImgImage(params);
      final payload = params.toApiPayload(
        streaming: true,
        preparedReferenceImages: preparedRefs,
        preparedVibeImages: preparedVibes,
        preparedImg2ImgImage: preparedImg2Img,
      );
      final body = await jsonEncodeIsolated(payload);
      yield* _streamExecutor.execute(
        apiKey: apiKey,
        body: body,
        totalSteps: params.effectiveSteps,
        httpErrorPrefix: '流式生图请求失败',
        streamErrorFallback: '生图流异常中断',
        emptyStreamMessage: '流式响应已结束，但未收到任何成图数据。',
      );
    } finally {
      _lock.release();
    }
  }

  /// 生成插画 (标准 ZIP 归档模式)
  Future<List<Uint8List>> generateImage({
    required String apiKey,
    required NaiGenerationParams params,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key，请在设置中输入有效的 Token。');
    }

    return _lock.runExclusive(() async {
      final preparedRefs = await _preparePreciseReferences(
        params,
        forInpaint: false,
      );
      final preparedVibes = await _prepareVibeImagesLocked(
        apiKey: apiKey,
        params: params,
      );
      final preparedImg2Img = await _prepareImg2ImgImage(params);
      final payload = params.toApiPayload(
        preparedReferenceImages: preparedRefs,
        preparedVibeImages: preparedVibes,
        preparedImg2ImgImage: preparedImg2Img,
      );
      final body = await jsonEncodeIsolated(payload);

      http.Response response = await _postWithAuth(
        _generateEndpoint,
        apiKey,
        body,
      );

      // 429 智能重试
      if (response.statusCode == 429) {
        await Future<void>.delayed(retryDelay);
        response = await _postWithAuth(_generateEndpoint, apiKey, body);
      }

      if (response.statusCode != 200) {
        throw parseNovelAiHttpError(response, '生图请求失败');
      }

      return extractImagesFromNovelAiZipIsolated(response.bodyBytes);
    });
  }

  /// 调用 NovelAI 官方 `/ai/encode-vibe` 对参考图进行编码 (仅 V4 / V4.5，每次消耗 2 Anlas)。
  /// 返回 Base64 编码字符串，可缓存复用避免重复扣费。
  Future<String> encodeVibe({
    required String apiKey,
    required Uint8List imageBytes,
    required NaiModel model,
    double informationExtracted = 1.0,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key，请在设置中输入有效的 Token。');
    }
    if (!model.usesEncodedVibeTransfer) {
      throw StateError('当前模型 (${model.label}) 不使用服务端 Vibe 编码。');
    }
    return _lock.runExclusive(
      () => _encodeVibeLocked(
        apiKey: apiKey,
        imageBytes: imageBytes,
        model: model,
        informationExtracted: informationExtracted,
      ),
    );
  }

  static String _encodeVibeRequestWorker(
    ({IsolateBytes imageBytes, String modelId, double informationExtracted})
    args,
  ) {
    return jsonEncode({
      'image': base64Encode(args.imageBytes.materialize()),
      'model': args.modelId,
      'information_extracted': args.informationExtracted,
    });
  }

  Future<String> _encodeVibeLocked({
    required String apiKey,
    required Uint8List imageBytes,
    required NaiModel model,
    required double informationExtracted,
  }) async {
    final clampedInfo = informationExtracted.clamp(0.01, 1.0);
    final String body;
    if (imageBytes.length < kIsolateBase64ThresholdBytes) {
      body = jsonEncode({
        'image': base64Encode(imageBytes),
        'model': model.id,
        'information_extracted': clampedInfo,
      });
    } else {
      body = await runIsolated(_encodeVibeRequestWorker, (
        imageBytes: IsolateBytes(imageBytes),
        modelId: model.id,
        informationExtracted: clampedInfo,
      ));
    }

    http.Response response = await _postWithAuth(
      _encodeVibeEndpoint,
      apiKey,
      body,
    );

    if (response.statusCode == 429) {
      await Future<void>.delayed(retryDelay);
      response = await _postWithAuth(_encodeVibeEndpoint, apiKey, body);
    }

    if (response.statusCode != 200) {
      throw parseNovelAiHttpError(response, 'Vibe 编码请求失败');
    }

    if (response.bodyBytes.isEmpty) {
      throw Exception('Vibe 编码响应为空。');
    }
    return base64EncodeIsolated(response.bodyBytes);
  }

  Future<List<String>?> _prepareVibeImagesLocked({
    required String apiKey,
    required NaiGenerationParams params,
  }) async {
    final activeVibes = params.effectiveVibeReferences();
    if (activeVibes.isEmpty) return null;

    if (!params.model.usesEncodedVibeTransfer) {
      return VibeTransferService.prepareV3Images(activeVibes);
    }

    final results = <String>[];
    for (final vibe in activeVibes) {
      final cached = vibe.resolveEncodingFor(params.model);
      if (cached != null && cached.isNotEmpty) {
        results.add(cached);
        continue;
      }
      final raw = vibe.rawImageBytes;
      if (raw == null || raw.isEmpty) {
        throw StateError('Vibe「${vibe.displayName}」缺少当前模型编码且无原始图片。');
      }
      final encoding = await _encodeVibeLocked(
        apiKey: apiKey,
        imageBytes: raw,
        model: params.model,
        informationExtracted: vibe.informationExtracted,
      );
      results.add(encoding);
    }
    return results;
  }

  /// 实时流式局部重绘 (Infill)
  Stream<NaiStreamProgress> generateInfillStream({
    required String apiKey,
    required NaiGenerationParams params,
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key，请在设置中输入有效的 Token。');
    }

    if (!params.model.isV4OrAbove) {
      final images = await generateInfill(
        apiKey: apiKey,
        params: params,
        sourceBytes: sourceBytes,
        maskBytes: maskBytes,
        requestWidth: requestWidth,
        requestHeight: requestHeight,
        strength: strength,
        noise: noise,
      );
      if (images.isEmpty) {
        yield NaiStreamProgress.error('重绘响应中未包含任何图片。');
      } else {
        yield NaiStreamProgress.finalResult(
          finalImage: images.first,
          totalSteps: params.effectiveSteps,
        );
      }
      return;
    }

    await _lock.acquire();
    try {
      final preparedRefs = await _preparePreciseReferences(
        params,
        forInpaint: true,
      );
      final body = await params.encodeInfillApiBodyAsync(
        sourceBytes: sourceBytes,
        maskBytes: maskBytes,
        requestWidth: requestWidth,
        requestHeight: requestHeight,
        strength: strength,
        noise: noise,
        streaming: true,
        preparedReferenceImages: preparedRefs,
      );
      yield* _streamExecutor.execute(
        apiKey: apiKey,
        body: body,
        totalSteps: params.effectiveSteps,
        httpErrorPrefix: '流式重绘请求失败',
        streamErrorFallback: '重绘流异常中断',
        emptyStreamMessage: '流式重绘响应已结束，但未收到任何成图数据。',
      );
    } finally {
      _lock.release();
    }
  }

  Future<String?> _prepareImg2ImgImage(NaiGenerationParams params) async {
    final img2img = params.img2imgReference;
    if (img2img == null || !img2img.isEffective) return null;
    return Img2ImgImageService.prepareImageForRequest(
      imageBytes: img2img.imageBytes,
      targetWidth: params.width,
      targetHeight: params.height,
    );
  }

  Future<List<String>?> _preparePreciseReferences(
    NaiGenerationParams params, {
    required bool forInpaint,
  }) async {
    final activeRefs = params.effectivePreciseReferences(
      forInpaint: forInpaint,
    );
    if (activeRefs.isEmpty) return null;
    return PreciseReferenceImageService.prepareImagesForModel(
      references: activeRefs,
      model: params.model,
    );
  }

  /// 执行局部重绘 (标准 ZIP 归档模式)
  Future<List<Uint8List>> generateInfill({
    required String apiKey,
    required NaiGenerationParams params,
    required Uint8List sourceBytes,
    required Uint8List maskBytes,
    required int requestWidth,
    required int requestHeight,
    double strength = 0.70,
    double noise = 0.00,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key，请在设置中输入有效的 Token。');
    }

    final preparedRefs = await _preparePreciseReferences(
      params,
      forInpaint: true,
    );
    final body = await params.encodeInfillApiBodyAsync(
      sourceBytes: sourceBytes,
      maskBytes: maskBytes,
      requestWidth: requestWidth,
      requestHeight: requestHeight,
      strength: strength,
      noise: noise,
      streaming: false,
      preparedReferenceImages: preparedRefs,
    );

    return _lock.runExclusive(() async {
      http.Response response = await _postWithAuth(
        _generateEndpoint,
        apiKey,
        body,
      );

      if (response.statusCode == 429) {
        await Future<void>.delayed(retryDelay);
        response = await _postWithAuth(_generateEndpoint, apiKey, body);
      }

      if (response.statusCode != 200) {
        throw parseNovelAiHttpError(response, '局部重绘请求失败');
      }

      return extractImagesFromNovelAiZipIsolated(response.bodyBytes);
    });
  }

  /// 图像超分放大 (V5 换代后的官方新超分模型，固定倍率输出)
  Future<Uint8List> upscaleImage({
    required String apiKey,
    required Uint8List imageBytes,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key。');
    }

    return _lock.runExclusive(() async {
      http.Response response = await _postMultipartUpscale(
        apiKey: apiKey,
        imageBytes: imageBytes,
      );

      if (response.statusCode == 429) {
        await Future<void>.delayed(retryDelay);
        response = await _postMultipartUpscale(
          apiKey: apiKey,
          imageBytes: imageBytes,
        );
      }

      if (response.statusCode != 200) {
        throw parseNovelAiHttpError(response, '图片放大失败');
      }

      final raw = response.bodyBytes;
      if (raw.isEmpty) {
        throw Exception('未从返回数据中解析到放大后的图片。');
      }

      // 优先按 ZIP 归档解包；非打包响应则直接作为裸图片字节返回
      if (isNovelAiZipBytes(raw)) {
        try {
          final extracted = await extractImagesFromNovelAiZipIsolated(raw);
          if (extracted.isNotEmpty) return extracted.first;
        } catch (e, st) {
          // 非标准 ZIP，走裸字节回退
          DiagnosticLogger.logError(
            scope: 'NovelAiService',
            operation: 'upscaleImage.extractZip',
            error: e,
            stackTrace: st,
          );
        }
      }
      return raw;
    });
  }

  /// 构建并发送 V5 换代后的 multipart 超分请求
  Future<http.Response> _postMultipartUpscale({
    required String apiKey,
    required Uint8List imageBytes,
  }) async {
    final requestJson = jsonEncode({
      'image': 'image',
      'model': _upscaleModel,
      'declared_blur_sigma': _upscaleDeclaredBlurSigma,
    });

    final request = http.MultipartRequest('POST', Uri.parse(_upscaleEndpoint))
      ..headers['Authorization'] = 'Bearer ${apiKey.trim()}'
      ..headers['Accept'] = 'application/x-zip-compressed'
      ..files.add(
        http.MultipartFile.fromBytes(
          'image',
          imageBytes,
          filename: 'blob',
          contentType: http.MediaType('image', 'png'),
        ),
      )
      ..files.add(
        http.MultipartFile.fromBytes(
          'request',
          utf8.encode(requestJson),
          filename: 'blob',
          contentType: http.MediaType('application', 'json'),
        ),
      );

    final streamed = await _httpClient.send(request).timeout(requestTimeout);
    return http.Response.fromStream(streamed).timeout(requestTimeout);
  }

  /// 查询 Danbooru 标签联想建议
  Future<List<NaiTagSuggestion>> suggestTags({
    required String apiKey,
    required String query,
    NaiModel model = NaiModel.v5Full,
  }) async {
    if (apiKey.trim().isEmpty || query.trim().isEmpty) {
      return [];
    }

    final uri = Uri.parse(
      '$_tagsEndpoint?model=${model.id}&prompt=${Uri.encodeComponent(query.trim())}',
    );

    try {
      final response = await _httpClient
          .get(uri, headers: {'Authorization': 'Bearer ${apiKey.trim()}'})
          .timeout(metaTimeout);

      if (response.statusCode != 200) {
        return [];
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final rawList = data['tags'] as List<dynamic>? ?? [];
      return rawList
          .map(
            (item) => NaiTagSuggestion.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// 查询账号与 V5 体力池信息
  Future<NaiAccountInfo> fetchAccountInfo({required String apiKey}) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('未配置 NovelAI API Key。');
    }

    final uri = Uri.parse(_userDataEndpoint);
    final response = await _httpClient
        .get(uri, headers: {'Authorization': 'Bearer ${apiKey.trim()}'})
        .timeout(metaTimeout);

    if (response.statusCode != 200) {
      throw parseNovelAiHttpError(response, '查询账号信息失败');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return NaiAccountInfo.fromJson(data);
  }

  Future<http.Response> _postWithAuth(
    String endpoint,
    String apiKey,
    String body,
  ) async {
    return _httpClient
        .post(
          Uri.parse(endpoint),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${apiKey.trim()}',
          },
          body: body,
        )
        .timeout(requestTimeout);
  }
}
