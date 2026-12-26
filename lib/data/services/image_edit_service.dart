library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/utils/http_protocol_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_images_adapter.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_interactions_adapter.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_media_helper.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_openai_chat_adapter.dart';

export 'package:novelai_harness/data/services/image_edit/image_edit_models.dart'
    show ImageEditResult;

/// AI 整图编辑服务：支持三协议调用外部绘图 / 图像编辑模型
///
/// 1. **Google Interactions API (`LlmProtocol.googleInteractions`)**
/// 2. **OpenAI 兼容接口 (`/chat/completions`)**
/// 3. **图像生成协议 (`LlmProtocol.openAiImages` / `/images/generations`)**
class ImageEditService {
  /// Google Interactions API Nano Banana 3 推荐修订版本头
  static const String googleInteractionsApiRevision =
      kGoogleInteractionsApiRevision;

  /// 图层拆分模式未填写自定义指令时的默认拆层提示词
  static const String defaultDecomposePrompt = kDefaultDecomposePrompt;

  /// OpenAI 兼容网关执行直接超分且未填指令时的默认提示词
  static const String defaultUpscaleChatPrompt = kDefaultUpscaleChatPrompt;

  /// 分层 SVG 模式未填写自定义指令时的默认提示词
  static const String defaultSvgLayeringPrompt = kDefaultSvgLayeringPrompt;

  /// 远程媒体下载默认体积上限 (50 MiB)
  static const int defaultMaxMediaDownloadBytes = kDefaultMaxMediaDownloadBytes;

  final http.Client _client;
  final bool _ownsClient;
  late final ImageEditMediaDownloader _mediaDownloader;

  /// 远程媒体下载体积上限 (默认 50 MiB，测试可注入较小阈值)
  final int maxMediaDownloadBytes;

  /// 429 频控重试前的等待时长 (测试可注入短时长)
  final Duration retryDelay;

  ImageEditService({
    http.Client? client,
    this.retryDelay = const Duration(milliseconds: 2500),
    Future<List<InternetAddress>> Function(String host)? hostLookup,
    this.maxMediaDownloadBytes = defaultMaxMediaDownloadBytes,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null {
    _mediaDownloader = ImageEditMediaDownloader(
      client: _client,
      hostLookup: hostLookup ?? InternetAddress.lookup,
      maxMediaDownloadBytes: maxMediaDownloadBytes,
    );
  }

  /// 关闭内部自建的 HTTP 客户端；外部注入时保持原生命周期不变。
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// 计算 /chat/completions 完整端点 (复用 LlmProviderConfig 的拼接语义)
  static String chatCompletionsEndpoint(String baseUrl) =>
      OpenAiChatImageEditAdapter.endpoint(baseUrl);

  /// 计算 Google Interactions API `/interactions` 完整端点
  static String interactionsEndpoint(String baseUrl) =>
      GoogleInteractionsImageEditAdapter.endpoint(baseUrl);

  /// 计算 `/images/generations` 完整端点 (火山方舟 Seedream / OpenAI Images)
  static String imagesGenerationsEndpoint(String baseUrl) =>
      ImagesGenerationsImageEditAdapter.endpoint(baseUrl);

  /// 是否为火山方舟 Seedream 系列模型 ID
  static bool isSeedreamModel(String modelId) => isSeedreamModelId(modelId);

  /// 规范化 Google Interactions API 模型 ID (剥离前导 `models/`)
  static String normalizeGoogleModelId(String rawModelId) =>
      normalizeGoogleImageModelId(rawModelId);

  /// 是否为 Nano Banana 3 系列模型 ID
  static bool isNanoBanana3Model(String modelId) =>
      isNanoBanana3ModelId(modelId);

  /// 根据文件头魔数探测输入位图 MIME 类型
  static String detectImageMimeType(Uint8List bytes) =>
      detectImageEditMimeType(bytes);

  /// 校验字节是否为受支持的位图格式 (PNG / JPEG / WebP / GIF)
  static bool looksLikeImage(Uint8List bytes) => looksLikeRasterImage(bytes);

  /// 校验字节是否为有效的 SVG XML 文本
  static bool looksLikeSvg(Uint8List bytes) => looksLikeSvgBytes(bytes);

  /// 构建 `/images/generations` 请求体 (火山方舟 Seedream 5.0 / OpenAI Images)
  static Map<String, dynamic> buildImagesGenerationsRequestBody({
    required String modelId,
    required String prompt,
    required Uint8List imageBytes,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
  }) => ImagesGenerationsImageEditAdapter.buildRequestBody(
    modelId: modelId,
    prompt: prompt,
    imageBytes: imageBytes,
    aspectRatio: aspectRatio,
    imageResolution: imageResolution,
    task: task,
    transparentBackground: transparentBackground,
  );

  /// 构建 Google Interactions API 请求体 (供发送与单测共用)
  static Map<String, dynamic> buildInteractionsRequestBody({
    required String modelId,
    required String prompt,
    required Uint8List imageBytes,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
    String thinkingLevel = '',
    String? previousInteractionId,
  }) => GoogleInteractionsImageEditAdapter.buildRequestBody(
    modelId: modelId,
    prompt: prompt,
    imageBytes: imageBytes,
    aspectRatio: aspectRatio,
    imageResolution: imageResolution,
    task: task,
    transparentBackground: transparentBackground,
    thinkingLevel: thinkingLevel,
    previousInteractionId: previousInteractionId,
  );

  /// 构建 OpenAI 兼容 `/chat/completions` 请求体 (兼容 OpenRouter / new-api)
  static Map<String, dynamic> buildChatCompletionsRequestBody({
    required String modelId,
    required String prompt,
    required Uint8List imageBytes,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
    String thinkingLevel = '',
  }) => OpenAiChatImageEditAdapter.buildRequestBody(
    modelId: modelId,
    prompt: prompt,
    imageBytes: imageBytes,
    aspectRatio: aspectRatio,
    imageResolution: imageResolution,
    task: task,
    transparentBackground: transparentBackground,
    thinkingLevel: thinkingLevel,
  );

  /// 执行整图编辑 / 直接超分 / 图层拆分 / 分层 SVG 导出
  Future<ImageEditResult> editImage({
    required String baseUrl,
    required String apiKey,
    required String modelId,
    required String prompt,
    required Uint8List imageBytes,
    LlmProtocol protocol = LlmProtocol.openAiChat,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
    String thinkingLevel = '',
    String? previousInteractionId,
    Duration timeout = const Duration(seconds: 300),
  }) async {
    final useInteractions = protocol == LlmProtocol.googleInteractions;
    final useImagesApi = protocol == LlmProtocol.openAiImages;
    final endpoint = switch (protocol) {
      LlmProtocol.googleInteractions => interactionsEndpoint(baseUrl),
      LlmProtocol.openAiImages => imagesGenerationsEndpoint(baseUrl),
      _ => chatCompletionsEndpoint(baseUrl),
    };
    if (endpoint.isEmpty) {
      throw Exception('请先在设置中配置绘图模型供应商的基础 URL');
    }

    final endpointUri = Uri.parse(endpoint);
    final body = await _encodeEditRequestInIsolate(
      useInteractions: useInteractions,
      useImagesApi: useImagesApi,
      modelId: modelId,
      prompt: prompt,
      imageBytes: imageBytes,
      aspectRatio: aspectRatio,
      imageResolution: imageResolution,
      task: task,
      transparentBackground: transparentBackground,
      thinkingLevel: thinkingLevel,
      previousInteractionId: previousInteractionId,
    );

    final headers = _buildRequestHeaders(
      useInteractions: useInteractions,
      endpointUri: endpointUri,
      apiKey: apiKey,
    );
    final response = await _postWithRateLimitRetry(
      endpoint: endpoint,
      endpointUri: endpointUri,
      headers: headers,
      body: body,
      timeout: timeout,
    );

    final parsed = await _parseEditResponseInIsolate(
      responseBodyBytes: response.bodyBytes,
      useInteractions: useInteractions,
      useImagesApi: useImagesApi,
    );

    if (parsed.totalCandidates == 0) {
      throw Exception(
        '绘图模型未返回图片。请确认所选模型具备图像输出能力 (如 nano banana / gpt-image)，'
        '或查看模型文字回复: ${parsed.textReply}',
      );
    }

    final resolvedSlots = parsed.resolvedSlots;
    await _mediaDownloader.downloadPendingCandidates(
      pendingDownloads: parsed.pendingDownloads,
      resolvedSlots: resolvedSlots,
      sourceUri: endpointUri,
      headers: headers,
      timeout: timeout,
    );

    return _collectEditResult(
      resolvedSlots: resolvedSlots,
      textReply: parsed.textReply,
      interactionId: parsed.interactionId,
    );
  }

  static Map<String, String> _buildRequestHeaders({
    required bool useInteractions,
    required Uri endpointUri,
    required String apiKey,
  }) {
    final headers = <String, String>{
      // 必须显式声明 utf-8：http 包对字符串请求体默认 Latin-1 编码，
      // 中文指令会直接抛 "Contains invalid characters"
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };
    final trimmedKey = apiKey.trim();
    if (useInteractions) {
      headers['Api-Revision'] = googleInteractionsApiRevision;
      if (trimmedKey.isNotEmpty) {
        headers['x-goog-api-key'] = trimmedKey;
        if (endpointUri.host != 'generativelanguage.googleapis.com') {
          headers['Authorization'] = 'Bearer $trimmedKey';
        }
      }
    } else if (trimmedKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $trimmedKey';
    }
    return headers;
  }

  Future<http.Response> _postWithRateLimitRetry({
    required String endpoint,
    required Uri endpointUri,
    required Map<String, String> headers,
    required String body,
    required Duration timeout,
  }) async {
    http.Response response;
    try {
      response = await _client
          .post(endpointUri, headers: headers, body: body)
          .timeout(timeout);
    } catch (e) {
      throw Exception('网络连接失败 ($endpoint): $e');
    }

    // 429 频控：等待后单次重试 (与 NovelAI 请求同策略)
    if (response.statusCode == 429) {
      await Future<void>.delayed(retryDelay);
      try {
        response = await _client
            .post(endpointUri, headers: headers, body: body)
            .timeout(timeout);
      } catch (e) {
        throw Exception('网络连接失败 ($endpoint): $e');
      }
    }

    if (response.statusCode != 200) {
      final errBody = utf8.decode(response.bodyBytes, allowMalformed: true);
      final detail = extractHttpErrorMessage(
        errBody,
        acceptErrorString: false,
        allowEmptyMessage: true,
        trimFallback: false,
        maxFallbackLength: 200,
      );
      throw Exception('服务端响应错误 (HTTP ${response.statusCode}): $detail');
    }
    return response;
  }

  static ImageEditResult _collectEditResult({
    required List<({Uint8List bytes, bool isSvg})?> resolvedSlots,
    required String? textReply,
    required String? interactionId,
  }) {
    final rasterImages = <Uint8List>[];
    final svgOutputs = <Uint8List>[];
    for (final resolved in resolvedSlots) {
      if (resolved == null) continue;
      if (resolved.isSvg) {
        svgOutputs.add(resolved.bytes);
      } else {
        rasterImages.add(resolved.bytes);
      }
    }

    if (rasterImages.isEmpty && svgOutputs.isEmpty) {
      throw Exception('绘图模型返回的图片数据无法解析或下载。');
    }

    return ImageEditResult(
      images: List<Uint8List>.unmodifiable(rasterImages),
      svgOutputs: List<Uint8List>.unmodifiable(svgOutputs),
      textReply: textReply,
      interactionId: interactionId,
    );
  }

  /// 在后台 Isolate 中构造并序列化请求 JSON，避免大图 Base64 与 JSON 编码阻塞 UI 线程。
  static Future<String> _encodeEditRequestInIsolate({
    required bool useInteractions,
    required bool useImagesApi,
    required String modelId,
    required String prompt,
    required Uint8List imageBytes,
    required String aspectRatio,
    required String imageResolution,
    required AiImageEditTask task,
    required bool transparentBackground,
    required String thinkingLevel,
    required String? previousInteractionId,
  }) {
    final payloadBytes = IsolateBytes(imageBytes);
    return runIsolated(_encodeEditRequestWorker, (
      useInteractions: useInteractions,
      useImagesApi: useImagesApi,
      modelId: modelId,
      prompt: prompt,
      imageBytes: payloadBytes,
      aspectRatio: aspectRatio,
      imageResolution: imageResolution,
      task: task,
      transparentBackground: transparentBackground,
      thinkingLevel: thinkingLevel,
      previousInteractionId: previousInteractionId,
    ));
  }

  static String _encodeEditRequestWorker(
    ({
      bool useInteractions,
      bool useImagesApi,
      String modelId,
      String prompt,
      IsolateBytes imageBytes,
      String aspectRatio,
      String imageResolution,
      AiImageEditTask task,
      bool transparentBackground,
      String thinkingLevel,
      String? previousInteractionId,
    })
    args,
  ) {
    final rawBytes = args.imageBytes.materialize();
    final payload = args.useInteractions
        ? buildInteractionsRequestBody(
            modelId: args.modelId,
            prompt: args.prompt,
            imageBytes: rawBytes,
            aspectRatio: args.aspectRatio,
            imageResolution: args.imageResolution,
            task: args.task,
            transparentBackground: args.transparentBackground,
            thinkingLevel: args.thinkingLevel,
            previousInteractionId: args.previousInteractionId,
          )
        : args.useImagesApi
        ? buildImagesGenerationsRequestBody(
            modelId: args.modelId,
            prompt: args.prompt,
            imageBytes: rawBytes,
            aspectRatio: args.aspectRatio,
            imageResolution: args.imageResolution,
            task: args.task,
            transparentBackground: args.transparentBackground,
          )
        : buildChatCompletionsRequestBody(
            modelId: args.modelId,
            prompt: args.prompt,
            imageBytes: rawBytes,
            aspectRatio: args.aspectRatio,
            imageResolution: args.imageResolution,
            task: args.task,
            transparentBackground: args.transparentBackground,
            thinkingLevel: args.thinkingLevel,
          );
    return jsonEncode(payload);
  }

  /// 在后台 Isolate 中执行 UTF-8 解码、JSON 解析、候选提取与内联/data URL Base64 解码。
  static Future<
    ({
      int totalCandidates,
      List<({Uint8List bytes, bool isSvg})?> resolvedSlots,
      List<({int index, ImageEditMediaCandidate candidate})> pendingDownloads,
      String? textReply,
      String? interactionId,
    })
  >
  _parseEditResponseInIsolate({
    required Uint8List responseBodyBytes,
    required bool useInteractions,
    required bool useImagesApi,
  }) {
    return runIsolated(_parseEditResponseWorker, (
      responseBodyBytes: IsolateBytes(responseBodyBytes),
      useInteractions: useInteractions,
      useImagesApi: useImagesApi,
    ));
  }

  static ({
    int totalCandidates,
    List<({Uint8List bytes, bool isSvg})?> resolvedSlots,
    List<({int index, ImageEditMediaCandidate candidate})> pendingDownloads,
    String? textReply,
    String? interactionId,
  })
  _parseEditResponseWorker(
    ({IsolateBytes responseBodyBytes, bool useInteractions, bool useImagesApi})
    args,
  ) {
    final respBytes = args.responseBodyBytes.materialize();
    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(respBytes, allowMalformed: true));
    } catch (e) {
      throw Exception('响应不是有效的 JSON: $e');
    }

    final extracted = args.useInteractions
        ? GoogleInteractionsImageEditAdapter.extractAssets(decoded)
        : args.useImagesApi
        ? ImagesGenerationsImageEditAdapter.extractAssets(decoded)
        : OpenAiChatImageEditAdapter.extractAssets(decoded);

    final resolvedSlots = List<({Uint8List bytes, bool isSvg})?>.filled(
      extracted.candidates.length,
      null,
    );
    final pendingDownloads =
        <({int index, ImageEditMediaCandidate candidate})>[];

    for (var i = 0; i < extracted.candidates.length; i++) {
      final candidate = extracted.candidates[i];
      if (candidate.isInlineSvgText || candidate.source.startsWith('data:')) {
        resolvedSlots[i] = resolveInlineMediaCandidate(candidate);
      } else if (candidate.source.startsWith('http://') ||
          candidate.source.startsWith('https://')) {
        pendingDownloads.add((index: i, candidate: candidate));
      }
    }

    return (
      totalCandidates: extracted.candidates.length,
      resolvedSlots: resolvedSlots,
      pendingDownloads: pendingDownloads,
      textReply: extracted.textReply,
      interactionId: extracted.interactionId,
    );
  }

  static List<String> extractImageCandidates(dynamic decoded) =>
      OpenAiChatImageEditAdapter.extractImageCandidates(decoded);

  static Uint8List? base64TryDecode(String input) => tryDecodeBase64(input);
}
