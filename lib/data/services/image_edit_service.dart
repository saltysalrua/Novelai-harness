library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/inpaint_models.dart';
import '../models/llm_models.dart';

/// AI 整图编辑结果：支持多张位图 (如图层拆分)、可编辑 SVG 旁路资产与多轮会话 ID
class ImageEditResult {
  /// 生成的全部位图字节列表 (标准编辑通常 1 张，图层拆分返回 3~6 张)
  final List<Uint8List> images;

  /// 生成的可编辑 SVG 字节列表 (`image/svg+xml`)
  final List<Uint8List> svgOutputs;

  /// 模型附带的文字回复
  final String? textReply;

  /// Google Interactions API 返回的 interaction.id (供多轮连续编辑回传)
  final String? interactionId;

  const ImageEditResult({
    required this.images,
    this.svgOutputs = const [],
    this.textReply,
    this.interactionId,
  });

  /// 首张生成位图 (向后兼容单图调用方；纯 SVG 无位图预览时为空字节)
  Uint8List get imageBytes => images.isNotEmpty ? images.first : Uint8List(0);

  bool get hasRasterImages => images.isNotEmpty;
  bool get hasSvgOutputs => svgOutputs.isNotEmpty;
}

/// 解析出的单个媒体候选 (区分位图与 SVG)
class _MediaCandidate {
  final String source;
  final String? mimeType;
  final bool isInlineSvgText;

  const _MediaCandidate({
    required this.source,
    this.mimeType,
    this.isInlineSvgText = false,
  });

  bool get isSvg =>
      isInlineSvgText ||
      (mimeType != null && mimeType!.toLowerCase().contains('svg')) ||
      source.toLowerCase().startsWith('data:image/svg+xml');
}

/// AI 整图编辑服务：支持双协议调用外部绘图 / 图像编辑模型
///
/// 1. **Google Interactions API (`LlmProtocol.googleInteractions`)**：
///    原生对接 `gemini-nano-banana-3` 等模型的 `/v1beta/interactions` 接口，
///    支持 `Api-Revision: 2026-05-20`、`response_format` (`1K`~`8K`、扩展比例、
///    `background: "transparent"` RGBA 透明背景)、`generation_config.image_config.task`
///    (`upscale` / `svg_layering`)、`thinking_level`、图层拆分多 PNG 返回、
///    `image/svg+xml` 分层矢量导出与 `previous_interaction_id` 多轮连续编辑。
/// 2. **OpenAI 兼容接口 (`/chat/completions`)**：
///    兼容 OpenRouter / new-api 等网关，附带 `modalities: ['image', 'text']`、
///    顶层 `image_config` 与 `extra_body.google`，并提取全部返回图片与 SVG。
class ImageEditService {
  /// Google Interactions API Nano Banana 3 推荐修订版本头
  static const String googleInteractionsApiRevision = '2026-05-20';

  /// 图层拆分模式未填写自定义指令时的默认拆层提示词
  static const String defaultDecomposePrompt =
      'Decompose this image into separate full-canvas registered RGBA PNG '
      'layers, keeping every element at its exact original coordinates and '
      'scale: Layer 0 as the clean inpainted background plate, followed by '
      'distinct foreground subjects, props, and text on transparent '
      'backgrounds.';

  /// OpenAI 兼容网关执行直接超分且未填指令时的默认提示词
  static const String defaultUpscaleChatPrompt =
      'Upscale this image to higher resolution with crisp details while '
      'strictly preserving the exact original layout, colors, and content.';

  /// 分层 SVG 模式未填写自定义指令时的默认提示词
  static const String defaultSvgLayeringPrompt =
      'Convert this image into a self-contained editable layered SVG with '
      'semantic groups and live editable text while preserving the layout.';

  final http.Client _client;
  final bool _ownsClient;

  /// 429 频控重试前的等待时长 (测试可注入短时长)
  final Duration retryDelay;

  ImageEditService({
    http.Client? client,
    this.retryDelay = const Duration(milliseconds: 2500),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// 关闭内部自建的 HTTP 客户端；外部注入时保持原生命周期不变。
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// 计算 /chat/completions 完整端点 (复用 LlmProviderConfig 的拼接语义)
  static String chatCompletionsEndpoint(String baseUrl) {
    var base = baseUrl.trim();
    if (base.isEmpty) return '';
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    if (base.endsWith('/chat/completions')) return base;
    return '$base/chat/completions';
  }

  /// 计算 Google Interactions API `/interactions` 完整端点
  static String interactionsEndpoint(String baseUrl) {
    var endpoint = baseUrl.trim();
    if (endpoint.isEmpty) return '';
    while (endpoint.endsWith('/')) {
      endpoint = endpoint.substring(0, endpoint.length - 1);
    }
    if (endpoint.endsWith('/chat/completions')) {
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

  /// 规范化 Google Interactions API 模型 ID (剥离前导 `models/`)
  static String normalizeGoogleModelId(String rawModelId) {
    final trimmed = rawModelId.trim();
    if (trimmed.startsWith('models/')) {
      return trimmed.substring('models/'.length);
    }
    return trimmed;
  }

  /// 是否为 Nano Banana 3 系列模型 ID
  static bool isNanoBanana3Model(String modelId) {
    final lower = normalizeGoogleModelId(modelId).toLowerCase();
    return lower.contains('nano-banana-3');
  }

  /// 根据文件头魔数探测输入位图 MIME 类型
  static String detectImageMimeType(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return 'image/gif';
    }
    return 'image/png';
  }

  /// 校验字节是否为受支持的位图格式 (PNG / JPEG / WebP / GIF)
  static bool looksLikeImage(Uint8List bytes) {
    if (bytes.length < 12) return false;
    // PNG: 89 50 4E 47
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
    // WebP: RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // GIF: GIF8
    if (bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return true;
    }
    return false;
  }

  /// 校验字节是否为有效的 SVG XML 文本
  static bool looksLikeSvg(Uint8List bytes) {
    if (bytes.length < 10) return false;
    final text = utf8.decode(bytes, allowMalformed: true).trimLeft();
    final cleaned = text.startsWith('\uFEFF') ? text.substring(1).trimLeft() : text;
    return RegExp(
      r'^(?:<\?xml[\s\S]*?\?>\s*|<!--[\s\S]*?-->\s*|<!DOCTYPE[\s\S]*?>\s*)*<svg\b',
      caseSensitive: false,
    ).hasMatch(cleaned);
  }

  /// 规范化 upscale 档位 (upscale 至少 2K，支持 2K / 4K / 8K)
  static String _normalizeUpscaleResolution(String raw) {
    final upper = raw.trim().toUpperCase();
    return switch (upper) {
      '2K' || '4K' || '8K' => upper,
      _ => '2K',
    };
  }

  /// 规范化分辨率档位 (1K / 2K / 4K / 8K)
  static String _normalizeResolution(String raw) {
    final upper = raw.trim().toUpperCase();
    return switch (upper) {
      '1K' || '2K' || '4K' || '8K' => upper,
      _ => '',
    };
  }

  /// 规范化思考强度 (minimal / medium / high)
  static String _normalizeThinkingLevel(String raw) {
    final lower = raw.trim().toLowerCase();
    return switch (lower) {
      'minimal' || 'low' => 'minimal',
      'medium' => 'medium',
      'high' => 'high',
      _ => '',
    };
  }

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
  }) {
    final normalizedModel = normalizeGoogleModelId(modelId);
    final trimmedPrompt = prompt.trim();
    final trimmedPrevId = previousInteractionId?.trim() ?? '';
    final normalizedThinking = _normalizeThinkingLevel(thinkingLevel);
    final inputMime = detectImageMimeType(imageBytes);
    final inputBase64 = base64Encode(imageBytes);

    // 仅标准编辑允许透传 previous_interaction_id：
    // upscale 仅接收图片，svg_layering 官方规定单轮，decompose 面向当前底图拆层。
    final usePrevId =
        task == AiImageEditTask.edit && trimmedPrevId.isNotEmpty;

    final List<Map<String, dynamic>> inputBlocks;
    switch (task) {
      case AiImageEditTask.upscale:
        // 官方硬约束：task = "upscale" 仅允许传图片，带文本会触发 HTTP 400。
        inputBlocks = [
          {
            'type': 'image',
            'mime_type': inputMime,
            'data': inputBase64,
          },
        ];
      case AiImageEditTask.edit:
        if (usePrevId) {
          inputBlocks = [
            {'type': 'text', 'text': trimmedPrompt},
          ];
        } else {
          inputBlocks = [
            {
              'type': 'image',
              'mime_type': inputMime,
              'data': inputBase64,
            },
            {'type': 'text', 'text': trimmedPrompt},
          ];
        }
      case AiImageEditTask.decompose:
        final effectivePrompt = trimmedPrompt.isNotEmpty
            ? trimmedPrompt
            : defaultDecomposePrompt;
        inputBlocks = [
          {
            'type': 'image',
            'mime_type': inputMime,
            'data': inputBase64,
          },
          {'type': 'text', 'text': effectivePrompt},
        ];
      case AiImageEditTask.svgLayering:
        final effectivePrompt = trimmedPrompt.isNotEmpty
            ? trimmedPrompt
            : defaultSvgLayeringPrompt;
        inputBlocks = [
          {
            'type': 'image',
            'mime_type': inputMime,
            'data': inputBase64,
          },
          {'type': 'text', 'text': effectivePrompt},
        ];
    }

    final responseFormat = <String, dynamic>{'type': 'image'};
    if (task == AiImageEditTask.upscale) {
      responseFormat['image_size'] = _normalizeUpscaleResolution(
        imageResolution,
      );
    } else {
      final normRes = _normalizeResolution(imageResolution);
      if (normRes.isNotEmpty) {
        responseFormat['image_size'] = normRes;
      }
      if (aspectRatio.trim().isNotEmpty) {
        responseFormat['aspect_ratio'] = aspectRatio.trim();
      }
      if (task == AiImageEditTask.decompose) {
        // 图层拆分必须保留 Layer 0 实底背景，严禁传 background: transparent。
        responseFormat['mime_type'] = 'image/png';
      } else if (transparentBackground) {
        responseFormat['mime_type'] = 'image/png';
        responseFormat['background'] = 'transparent';
      }
    }

    final imageConfig = <String, dynamic>{};
    if (task == AiImageEditTask.upscale) {
      imageConfig['task'] = 'upscale';
    } else if (task == AiImageEditTask.svgLayering) {
      imageConfig['task'] = 'svg_layering';
    }

    final generationConfig = <String, dynamic>{
      if (normalizedThinking.isNotEmpty && task != AiImageEditTask.upscale)
        'thinking_level': normalizedThinking,
      if (imageConfig.isNotEmpty) 'image_config': imageConfig,
    };

    return <String, dynamic>{
      'model': normalizedModel,
      if (usePrevId) 'previous_interaction_id': trimmedPrevId,
      'input': inputBlocks,
      'response_format': responseFormat,
      if (generationConfig.isNotEmpty) 'generation_config': generationConfig,
    };
  }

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
  }) {
    final trimmedPrompt = prompt.trim();
    final effectivePrompt = switch (task) {
      AiImageEditTask.upscale =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : defaultUpscaleChatPrompt,
      AiImageEditTask.decompose =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : defaultDecomposePrompt,
      AiImageEditTask.svgLayering =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : defaultSvgLayeringPrompt,
      AiImageEditTask.edit => trimmedPrompt,
    };

    final inputMime = detectImageMimeType(imageBytes);
    final dataUrl = 'data:$inputMime;base64,${base64Encode(imageBytes)}';

    final effectiveAspect = task == AiImageEditTask.upscale
        ? ''
        : aspectRatio.trim();
    final effectiveResolution = task == AiImageEditTask.upscale
        ? _normalizeUpscaleResolution(imageResolution)
        : _normalizeResolution(imageResolution);
    final enableTransparent =
        transparentBackground &&
        task != AiImageEditTask.decompose &&
        task != AiImageEditTask.upscale;
    final normalizedThinking = task == AiImageEditTask.upscale
        ? ''
        : _normalizeThinkingLevel(thinkingLevel);

    final imageConfig = <String, dynamic>{
      if (effectiveAspect.isNotEmpty) 'aspect_ratio': effectiveAspect,
      if (effectiveResolution.isNotEmpty) 'image_size': effectiveResolution,
      if (enableTransparent) ...{
        'background': 'transparent',
        'mime_type': 'image/png',
      },
      if (task == AiImageEditTask.upscale) 'task': 'upscale',
      if (task == AiImageEditTask.svgLayering) 'task': 'svg_layering',
    };

    final extraGoogle = <String, dynamic>{
      if (imageConfig.isNotEmpty) 'image_config': imageConfig,
      if (normalizedThinking.isNotEmpty)
        'thinking_config': {'thinking_level': normalizedThinking},
    };

    return <String, dynamic>{
      'model': modelId,
      'messages': [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': effectivePrompt},
            {
              'type': 'image_url',
              'image_url': {'url': dataUrl},
            },
          ],
        },
      ],
      'modalities': ['image', 'text'],
      if (imageConfig.isNotEmpty) 'image_config': imageConfig,
      if (extraGoogle.isNotEmpty)
        // new-api: relaykit/relayconvert/internal/oai_chat/to_gemini_chat_req.go
        // 从此层级提取配置并转换为 generationConfig.imageConfig / thinkingConfig。
        // 这里是直接发送的 HTTP JSON，不是 OpenAI SDK 的 extra_body 合并参数。
        'extra_body': {'google': extraGoogle},
      // 保留旧代理的比例别名；new-api 的 chat 转换不依赖这两个字段
      // (其 size 比例处理属于 /images 的 imagen 分支，不能代替上述配置)。
      if (effectiveAspect.isNotEmpty) ...{
        'aspect_ratio': effectiveAspect,
        'size': effectiveAspect,
      },
    };
  }

  /// 执行整图编辑 / 直接超分 / 图层拆分 / 分层 SVG 导出
  ///
  /// [protocol] 决定走 Google 原生 `/interactions` 还是 OpenAI 兼容
  /// `/chat/completions`。
  /// [aspectRatio] 生图比例 (如 "16:9" / "1:4" / "8:1"，空 = 跟随原图)。
  /// [imageResolution] 分辨率档位 ("1K" / "2K" / "4K" / "8K"，空 = 默认)。
  /// [task] 任务类型 (标准编辑 / 直接超分 / 图层拆分 / 分层 SVG)。
  /// [transparentBackground] 透明背景 RGBA PNG (图层拆分与直接超分时忽略)。
  /// [thinkingLevel] 思考深度 ("minimal" / "medium" / "high"，空 = 默认)。
  /// [previousInteractionId] 上一轮 Interactions API 会话 ID (仅原生协议标准编辑生效)。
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
    final endpoint = useInteractions
        ? interactionsEndpoint(baseUrl)
        : chatCompletionsEndpoint(baseUrl);
    if (endpoint.isEmpty) {
      throw Exception('请先在设置中配置绘图模型供应商的基础 URL');
    }

    final endpointUri = Uri.parse(endpoint);
    final payload = useInteractions
        ? buildInteractionsRequestBody(
            modelId: modelId,
            prompt: prompt,
            imageBytes: imageBytes,
            aspectRatio: aspectRatio,
            imageResolution: imageResolution,
            task: task,
            transparentBackground: transparentBackground,
            thinkingLevel: thinkingLevel,
            previousInteractionId: previousInteractionId,
          )
        : buildChatCompletionsRequestBody(
            modelId: modelId,
            prompt: prompt,
            imageBytes: imageBytes,
            aspectRatio: aspectRatio,
            imageResolution: imageResolution,
            task: task,
            transparentBackground: transparentBackground,
            thinkingLevel: thinkingLevel,
          );
    final body = jsonEncode(payload);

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
      String? serverMessage;
      try {
        final decoded = jsonDecode(errBody);
        if (decoded is Map<String, dynamic>) {
          final err = decoded['error'];
          if (err is Map<String, dynamic> && err['message'] is String) {
            serverMessage = err['message'] as String;
          } else if (decoded['message'] is String) {
            serverMessage = decoded['message'] as String;
          }
        }
      } catch (_) {}
      throw Exception(
        serverMessage != null
            ? '服务端响应错误 (HTTP ${response.statusCode}): $serverMessage'
            : '服务端响应错误 (HTTP ${response.statusCode}): ${errBody.length > 200 ? errBody.substring(0, 200) : errBody}',
      );
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
    } catch (e) {
      throw Exception('响应不是有效的 JSON: $e');
    }

    final extracted = useInteractions
        ? _extractInteractionsAssets(decoded)
        : _extractChatAssets(decoded);

    if (extracted.candidates.isEmpty) {
      throw Exception(
        '绘图模型未返回图片。请确认所选模型具备图像输出能力 (如 nano banana / gpt-image)，'
        '或查看模型文字回复: ${extracted.textReply}',
      );
    }

    final rasterImages = <Uint8List>[];
    final svgOutputs = <Uint8List>[];

    for (final candidate in extracted.candidates) {
      final resolved = await _resolveMediaCandidate(
        candidate,
        sourceUri: endpointUri,
        headers: headers,
        timeout: timeout,
      );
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
      textReply: extracted.textReply,
      interactionId: extracted.interactionId,
    );
  }

  /// 下载或解码单个媒体候选 (data URL / http 链接 / 内联 SVG 文本)
  Future<({Uint8List bytes, bool isSvg})?> _resolveMediaCandidate(
    _MediaCandidate candidate, {
    required Uri sourceUri,
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    if (candidate.isInlineSvgText) {
      final bytes = Uint8List.fromList(utf8.encode(candidate.source.trim()));
      return looksLikeSvg(bytes) ? (bytes: bytes, isSvg: true) : null;
    }

    final src = candidate.source;
    if (src.startsWith('data:')) {
      final commaIdx = src.indexOf(',');
      if (commaIdx < 0) return null;
      final header = src.substring(5, commaIdx).toLowerCase();
      final payload = src.substring(commaIdx + 1);
      final Uint8List? bytes;
      if (header.contains(';base64')) {
        bytes = base64TryDecode(payload);
      } else {
        bytes = Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
      }
      if (bytes == null) return null;
      if (candidate.isSvg || looksLikeSvg(bytes)) {
        return looksLikeSvg(bytes) ? (bytes: bytes, isSvg: true) : null;
      }
      if (!looksLikeImage(bytes)) return null;
      return (bytes: bytes, isSvg: false);
    }

    if (src.startsWith('http://') || src.startsWith('https://')) {
      try {
        final targetUri = Uri.parse(src);
        final sameOrigin =
            targetUri.scheme == sourceUri.scheme &&
            targetUri.host.toLowerCase() == sourceUri.host.toLowerCase() &&
            targetUri.port == sourceUri.port;
        final downloadHeaders = sameOrigin
            ? headers
            : const {'Accept': 'image/*, image/svg+xml'};
        final resp = await _client
            .get(targetUri, headers: downloadHeaders)
            .timeout(timeout);
        if (resp.statusCode != 200) return null;
        final bytes = resp.bodyBytes;
        final respContentType =
            resp.headers['content-type']?.toLowerCase() ?? '';
        if (candidate.isSvg ||
            respContentType.contains('svg') ||
            looksLikeSvg(bytes)) {
          return looksLikeSvg(bytes) ? (bytes: bytes, isSvg: true) : null;
        }
        if (!looksLikeImage(bytes)) return null;
        return (bytes: bytes, isSvg: false);
      } catch (_) {
        return null;
      }
    }

    return null;
  }

  /// 从 Google Interactions API / Gemini 原生响应中提取全部位图、SVG 与文本
  static ({
    List<_MediaCandidate> candidates,
    String? textReply,
    String? interactionId,
  })
  _extractInteractionsAssets(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) {
      return (candidates: const [], textReply: null, interactionId: null);
    }

    final interactionObj = decoded['interaction'] is Map<String, dynamic>
        ? decoded['interaction'] as Map<String, dynamic>
        : null;
    final interactionId =
        (decoded['id'] as String?) ?? (interactionObj?['id'] as String?);

    final candidates = <_MediaCandidate>[];
    final seenSources = <String>{};
    final texts = <String>[];

    void addCandidate(_MediaCandidate candidate) {
      if (candidate.source.isEmpty) return;
      if (seenSources.add(candidate.source)) {
        candidates.add(candidate);
      }
    }

    void collectText(String rawText) {
      for (final svg in _extractInlineSvgs(rawText)) {
        addCandidate(_MediaCandidate(
          source: svg,
          mimeType: 'image/svg+xml',
          isInlineSvgText: true,
        ));
      }
      final cleaned = _stripInlineMediaFromText(rawText);
      if (cleaned.isNotEmpty) texts.add(cleaned);
    }

    void inspectBlock(dynamic block) {
      if (block is! Map) return;
      if (block['thought'] == true) return;
      final type = (block['type'] as String? ?? '').toLowerCase();

      if (type == 'thought') return;
      if (type == 'text') {
        final text = block['text'];
        if (text is String && text.isNotEmpty) collectText(text);
        return;
      }

      // Interactions API: {type: 'image', mime_type: 'image/png'|'image/svg+xml', data: '...', uri/url: '...'}
      final mimeType =
          (block['mime_type'] as String?) ?? (block['mimeType'] as String?);
      final data = block['data'];
      if (data is String && data.isNotEmpty) {
        final effectiveMime = (mimeType != null && mimeType.isNotEmpty)
            ? mimeType
            : 'image/png';
        if (data.startsWith('data:')) {
          addCandidate(_MediaCandidate(source: data, mimeType: effectiveMime));
        } else {
          addCandidate(
            _MediaCandidate(
              source: 'data:$effectiveMime;base64,$data',
              mimeType: effectiveMime,
            ),
          );
        }
        return;
      }

      // 部分 SVG 响应直接通过 text 字段下发 XML
      if (mimeType != null &&
          mimeType.toLowerCase().contains('svg') &&
          block['text'] is String &&
          (block['text'] as String).trim().isNotEmpty) {
        addCandidate(
          _MediaCandidate(
            source: (block['text'] as String).trim(),
            mimeType: 'image/svg+xml',
            isInlineSvgText: true,
          ),
        );
        return;
      }

      // generateContent 兼容兜底: inlineData / inline_data / fileData / file_data
      final inlineData = block['inlineData'] ?? block['inline_data'];
      if (inlineData is Map) {
        final inlineMime =
            (inlineData['mimeType'] as String?) ??
            (inlineData['mime_type'] as String?) ??
            'image/png';
        final inlineB64 = inlineData['data'];
        if (inlineB64 is String && inlineB64.isNotEmpty) {
          addCandidate(
            _MediaCandidate(
              source: 'data:$inlineMime;base64,$inlineB64',
              mimeType: inlineMime,
            ),
          );
          return;
        }
      }

      final fileData = block['fileData'] ?? block['file_data'];
      if (fileData is Map) {
        final uri = (fileData['fileUri'] ?? fileData['file_uri']) as String?;
        final fMime =
            (fileData['mimeType'] ?? fileData['mime_type']) as String?;
        if (uri != null && uri.isNotEmpty) {
          addCandidate(_MediaCandidate(source: uri, mimeType: fMime));
          return;
        }
      }

      // uri / url / image_url / b64_json
      final directUrl =
          (block['uri'] as String?) ?? _urlOfImageEntry(block);
      if (directUrl != null && directUrl.isNotEmpty) {
        addCandidate(_MediaCandidate(source: directUrl, mimeType: mimeType));
        return;
      }

      // 无 type 字段但含 text (如 generateContent text part)
      if (type.isEmpty && block['text'] is String) {
        final t = block['text'] as String;
        if (t.isNotEmpty) collectText(t);
      }
    }

    // 1. steps[].content[] (Interactions API 标准结构)
    final steps = decoded['steps'] ?? interactionObj?['steps'];
    if (steps is List) {
      for (final step in steps) {
        if (step is! Map) continue;
        final stepType = (step['type'] as String? ?? '').toLowerCase();
        if (stepType == 'thought') continue;
        final content = step['content'];
        if (content is List) {
          for (final block in content) {
            inspectBlock(block);
          }
        } else if (content is String && content.isNotEmpty) {
          collectText(content);
        }
      }
    }

    // 2. outputs[] (Interactions API 另一种顶层扁平输出形态)
    final outputs = decoded['outputs'] ?? interactionObj?['outputs'];
    if (outputs is List) {
      for (final block in outputs) {
        inspectBlock(block);
      }
    }

    // 3. output_image 顶层便捷对象
    final outputImage =
        decoded['output_image'] ?? interactionObj?['output_image'];
    if (outputImage is Map) {
      inspectBlock(outputImage);
    }

    // 4. candidates[0].content.parts[] (Gemini generateContent 兜底)
    final cands = decoded['candidates'];
    if (cands is List && cands.isNotEmpty) {
      final first = cands[0];
      if (first is Map && first['content'] is Map) {
        final parts = (first['content'] as Map)['parts'];
        if (parts is List) {
          for (final part in parts) {
            inspectBlock(part);
          }
        }
      }
    }

    // 5. 若反代把 Interactions 包装回 OpenAI choices 结构，最后再兜底一次
    if (candidates.isEmpty && decoded['choices'] is List) {
      final fallback = _extractChatAssets(decoded);
      return (
        candidates: fallback.candidates,
        textReply: fallback.textReply ?? (texts.isEmpty ? null : texts.join('\n')),
        interactionId: interactionId,
      );
    }

    final joinedText = texts.join('\n').trim();
    return (
      candidates: candidates,
      textReply: joinedText.isEmpty ? null : joinedText,
      interactionId: interactionId,
    );
  }

  /// 从 OpenAI 兼容 `/chat/completions` 响应提取全部位图与 SVG 候选
  static ({
    List<_MediaCandidate> candidates,
    String? textReply,
    String? interactionId,
  })
  _extractChatAssets(dynamic decoded) {
    final urls = extractImageCandidates(decoded);
    final candidates = <_MediaCandidate>[];
    final seen = <String>{};

    void addCandidate(_MediaCandidate c) {
      if (c.source.isEmpty) return;
      if (seen.add(c.source)) candidates.add(c);
    }

    for (final url in urls) {
      addCandidate(_MediaCandidate(source: url));
    }

    if (decoded is Map<String, dynamic>) {
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty && choices[0] is Map) {
        final message = (choices[0] as Map)['message'];
        if (message is Map) {
          final content = message['content'];
          if (content is String && content.isNotEmpty) {
            for (final svg in _extractInlineSvgs(content)) {
              addCandidate(
                _MediaCandidate(
                  source: svg,
                  mimeType: 'image/svg+xml',
                  isInlineSvgText: true,
                ),
              );
            }
          } else if (content is List) {
            for (final part in content) {
              if (part is! Map) continue;
              final mime =
                  (part['mime_type'] ?? part['mimeType']) as String?;
              if (mime != null &&
                  mime.toLowerCase().contains('svg') &&
                  part['data'] is String &&
                  (part['data'] as String).isNotEmpty) {
                addCandidate(
                  _MediaCandidate(
                    source: 'data:image/svg+xml;base64,${part['data']}',
                    mimeType: 'image/svg+xml',
                  ),
                );
              } else if (part['type'] == 'text' && part['text'] is String) {
                for (final svg in _extractInlineSvgs(part['text'] as String)) {
                  addCandidate(
                    _MediaCandidate(
                      source: svg,
                      mimeType: 'image/svg+xml',
                      isInlineSvgText: true,
                    ),
                  );
                }
              }
            }
          }
        }
      }
    }

    return (
      candidates: candidates,
      textReply: _extractPlainText(decoded),
      interactionId: null,
    );
  }

  /// 从完整响应 JSON 中提取全部图片 URL 候选 (data URL 与 http 链接)
  ///
  /// 兼容四种返回格式，按可信度从高到低排序：
  /// 1. choices[0].message.images 数组 (OpenRouter)
  /// 2. choices[0].message.content 内容块数组 (image_url / output_image)
  /// 3. choices[0].message.content 字符串 (markdown 图片 / 裸 data URL)
  static List<String> extractImageCandidates(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return const [];
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return const [];
    final first = choices[0];
    if (first is! Map<String, dynamic>) return const [];
    final message = first['message'];
    if (message is! Map<String, dynamic>) return const [];

    final candidates = <String>[];

    // 1. message.images 数组
    final images = message['images'];
    if (images is List) {
      for (final item in images) {
        final url = _urlOfImageEntry(item);
        if (url != null && !candidates.contains(url)) candidates.add(url);
      }
    }

    // 2. content 内容块数组
    final content = message['content'];
    if (content is List) {
      for (final part in content) {
        if (part is Map<String, dynamic>) {
          final url = _urlOfImageEntry(part);
          if (url != null && !candidates.contains(url)) candidates.add(url);
        }
      }
    }

    // 3. content 字符串：markdown 图片 + 裸 data URL
    if (content is String && content.isNotEmpty) {
      candidates.addAll(_extractUrlsFromText(content, candidates));
    }

    return candidates;
  }

  /// 从文本中提取完整的 `<svg ...>...</svg>` 片段 (含 fenced code block 内)
  static List<String> _extractInlineSvgs(String text) {
    if (!text.toLowerCase().contains('<svg')) return const [];
    final matches = RegExp(
      r'<svg\b[\s\S]*?</svg>',
      caseSensitive: false,
    ).allMatches(text);
    return [
      for (final m in matches)
        if ((m.group(0) ?? '').trim().isNotEmpty) m.group(0)!.trim(),
    ];
  }

  static String _stripInlineMediaFromText(String text) {
    return text
        .replaceAll(RegExp(r'```(?:svg|xml)?\s*<svg\b[\s\S]*?</svg>\s*```', caseSensitive: false), '')
        .replaceAll(RegExp(r'<svg\b[\s\S]*?</svg>', caseSensitive: false), '')
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '')
        .replaceAll(RegExp(r'data:image/[^;\s]+;base64,[A-Za-z0-9+/=]+'), '')
        .trim();
  }

  /// 从 message 中提取模型附带的纯文字回复 (去掉图片 URL 与内联 SVG，供结果摘要展示)
  static String? _extractPlainText(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return null;
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices[0];
    if (first is! Map<String, dynamic>) return null;
    final message = first['message'];
    if (message is! Map<String, dynamic>) return null;

    final content = message['content'];
    if (content is String) {
      final text = _stripInlineMediaFromText(content);
      return text.isEmpty ? null : text;
    }
    if (content is List) {
      final buffer = StringBuffer();
      for (final part in content) {
        if (part is Map<String, dynamic> && part['type'] == 'text') {
          final text = part['text'];
          if (text is String) {
            final cleaned = _stripInlineMediaFromText(text);
            if (cleaned.isNotEmpty) buffer.write(cleaned);
          }
        }
      }
      final text = buffer.toString().trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }

  /// 解析单个图片条目 / 内容块的 URL 字段
  static String? _urlOfImageEntry(dynamic item) {
    if (item is! Map) return null;
    final type = item['type'];
    if (type is String &&
        type != 'image_url' &&
        type != 'image' &&
        type != 'output_image') {
      return null;
    }
    // {image_url: {url}} 或 {url: ...} 或 {b64_json: ...}
    final imageurl = item['image_url'];
    if (imageurl is Map<String, dynamic>) {
      final url = imageurl['url'];
      if (url is String && url.isNotEmpty) return url;
    }
    if (imageurl is String && imageurl.isNotEmpty) return imageurl;
    final url = item['url'];
    if (url is String && url.isNotEmpty) return url;
    final b64 = item['b64_json'];
    if (b64 is String && b64.isNotEmpty) return 'data:image/png;base64,$b64';
    return null;
  }

  /// 从文本中提取 markdown 图片与裸 data URL
  static List<String> _extractUrlsFromText(String text, List<String> existing) {
    final result = <String>[];
    void add(String url) {
      if (url.isNotEmpty && !existing.contains(url) && !result.contains(url)) {
        result.add(url);
      }
    }

    // markdown: ![alt](url)
    for (final match in RegExp(r'!\[[^\]]*\]\(([^)]+)\)').allMatches(text)) {
      add(match.group(1)?.trim() ?? '');
    }
    // 裸 data URL (包含 image/png, image/jpeg, image/webp, image/svg+xml 等)
    for (final match in RegExp(
      r'data:image/[a-zA-Z0-9.+-]+;base64,[A-Za-z0-9+/=]+',
    ).allMatches(text)) {
      add(match.group(0) ?? '');
    }
    return result;
  }

  static Uint8List? base64TryDecode(String input) {
    try {
      return base64Decode(input.trim());
    } catch (_) {
      return null;
    }
  }
}
