library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/http_protocol_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/models/llm_models.dart';

part 'image_edit_response_parser.dart';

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

/// AI 整图编辑服务：支持三协议调用外部绘图 / 图像编辑模型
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
/// 3. **图像生成协议 (`LlmProtocol.openAiImages` / `/images/generations`)**：
///    原生对接火山方舟 AgentPlan Seedream 5.0 (`doubao-seedream-5-0-flash` /
///    `doubao-seedream-5.0-pro`) 及标准 OpenAI Images 接口，支持图生图编辑、
///    `1K`/`1.5K`/`2K` 与按比例换算 `WxH`、透明背景编辑与 `layer_decomposition`
///    多图层拆分（按 `z_index` 排序返回）。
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

  /// 远程媒体下载默认体积上限 (50 MiB)
  static const int defaultMaxMediaDownloadBytes = 50 * 1024 * 1024;

  final http.Client _client;
  final bool _ownsClient;
  final Future<List<InternetAddress>> Function(String host) _hostLookup;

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
       _ownsClient = client == null,
       _hostLookup = hostLookup ?? InternetAddress.lookup;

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
  static String interactionsEndpoint(String baseUrl) =>
      normalizeGoogleInteractionsEndpoint(
        baseUrl,
        stripChatCompletions: true,
        emptyReturnsEmpty: true,
      );

  /// 计算 `/images/generations` 完整端点 (火山方舟 Seedream / OpenAI Images)
  static String imagesGenerationsEndpoint(String baseUrl) {
    var endpoint = baseUrl.trim();
    if (endpoint.isEmpty) return '';
    while (endpoint.endsWith('/')) {
      endpoint = endpoint.substring(0, endpoint.length - 1);
    }
    for (final suffix in const [
      '/chat/completions',
      '/responses',
      '/messages',
      '/interactions',
    ]) {
      if (endpoint.endsWith(suffix)) {
        endpoint = endpoint.substring(0, endpoint.length - suffix.length);
        break;
      }
    }
    if (endpoint.endsWith('/images/generations')) {
      return endpoint;
    }
    return '$endpoint/images/generations';
  }

  /// 是否为火山方舟 Seedream 系列模型 ID
  static bool isSeedreamModel(String modelId) {
    return modelId.trim().toLowerCase().contains('seedream');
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
  static String detectImageMimeType(Uint8List bytes) =>
      sniffSupportedImageMimeType(bytes, strict: true);

  /// 校验字节是否为受支持的位图格式 (PNG / JPEG / WebP / GIF)
  static bool looksLikeImage(Uint8List bytes) =>
      looksLikeSupportedRasterImage(bytes);

  /// SVG 魔数探测时最多解码的头部 UTF-8 字节数 (覆盖 BOM、XML 声明、注释与 DOCTYPE)
  static const int _svgSniffPrefixBytes = 4096;

  /// 多图层 HTTP 并发下载上限 (避免顺序串行阻塞，同时避免瞬时连接风暴)
  static const int _maxConcurrentDownloads = 4;

  static final RegExp _svgRootPattern = RegExp(
    r'^(?:<\?xml[\s\S]*?\?>\s*|<!--[\s\S]*?-->\s*|<!DOCTYPE[\s\S]*?>\s*)*<svg\b',
    caseSensitive: false,
  );

  /// 校验字节是否为有效的 SVG XML 文本
  static bool looksLikeSvg(Uint8List bytes) {
    if (bytes.length < 10) return false;
    if (looksLikeImage(bytes)) return false;
    final prefix = bytes.length <= _svgSniffPrefixBytes
        ? bytes
        : Uint8List.sublistView(bytes, 0, _svgSniffPrefixBytes);
    final text = utf8.decode(prefix, allowMalformed: true).trimLeft();
    final cleaned = text.startsWith('\uFEFF')
        ? text.substring(1).trimLeft()
        : text;
    return _svgRootPattern.hasMatch(cleaned);
  }

  /// 规范化 upscale 档位 (upscale 至少 2K，支持 2K / 4K / 8K)
  static String _normalizeUpscaleResolution(String raw) {
    final upper = raw.trim().toUpperCase();
    return switch (upper) {
      '2K' || '4K' || '8K' => upper,
      _ => '2K',
    };
  }

  /// 规范化分辨率档位 (1K / 2K / 4K / 8K，用于 Interactions 与 Chat 协议)
  static String _normalizeResolution(String raw) {
    final upper = raw.trim().toUpperCase();
    return switch (upper) {
      '1K' || '2K' || '4K' || '8K' => upper,
      _ => '',
    };
  }

  /// 规范化图像生成协议分辨率档位 (含 Seedream 专属 1.5K 与 auto)
  static String _normalizeImagesResolution(String raw) {
    final upper = raw.trim().toUpperCase();
    return switch (upper) {
      'AUTO' => 'auto',
      '1K' || '1.5K' || '2K' || '4K' || '8K' => upper,
      _ => '',
    };
  }

  /// 按目标比例 (`W:H`) 与分辨率档位计算合规像素尺寸 (`WxH`)
  ///
  /// Seedream 5.0 自定义尺寸要求：像素总量 `[921600, 4624220]`、宽高比 `[1/16, 16]`。
  static String? _computeSizedDimensions({
    required String aspectRatio,
    required String resolution,
    required bool clampSeedreamPixels,
  }) {
    final parts = aspectRatio.trim().split(':');
    if (parts.length != 2) return null;
    final rw = double.tryParse(parts[0].trim());
    final rh = double.tryParse(parts[1].trim());
    if (rw == null || rh == null || rw <= 0 || rh <= 0) return null;

    final ratio = rw / rh;
    if (ratio < 1 / 16 || ratio > 16) return null;

    final baseSide = switch (resolution.toUpperCase()) {
      '1K' => 1024.0,
      '1.5K' => 1536.0,
      '4K' => 4096.0,
      '8K' => 8192.0,
      _ => 2048.0,
    };
    var targetArea = baseSide * baseSide;
    const minSeedreamPixels = 921600.0;
    const maxSeedreamPixels = 4624220.0;
    final shouldClamp =
        clampSeedreamPixels &&
        resolution.toUpperCase() != '4K' &&
        resolution.toUpperCase() != '8K';
    if (shouldClamp) {
      targetArea = targetArea.clamp(minSeedreamPixels, maxSeedreamPixels);
    }

    int align16(double value) => math.max(16, (value / 16.0).round() * 16);
    var width = align16(math.sqrt(targetArea * ratio));
    var height = align16(math.sqrt(targetArea / ratio));

    if (shouldClamp) {
      while (width * height > maxSeedreamPixels && width > 16 && height > 16) {
        if (width >= height) {
          width -= 16;
        } else {
          height -= 16;
        }
      }
      while (width * height < minSeedreamPixels) {
        if (width <= height) {
          height += 16;
        } else {
          width += 16;
        }
      }
    }
    return '${width}x$height';
  }

  /// 计算 `/images/generations` 协议的 `size` 参数
  static String _resolveImagesSize({
    required String modelId,
    required String aspectRatio,
    required String imageResolution,
    required AiImageEditTask task,
  }) {
    final isSeedream = isSeedreamModel(modelId);
    final normRes = _normalizeImagesResolution(imageResolution);

    if (task == AiImageEditTask.decompose) {
      // Seedream 图层拆分仅支持 auto / 1K / 1.5K / 2K 预设，不允许自定义 WxH
      if (isSeedream) {
        return switch (normRes) {
          '1K' || '1.5K' || '2K' || 'auto' => normRes,
          _ => 'auto',
        };
      }
      return normRes;
    }

    if (task == AiImageEditTask.upscale) {
      return switch (normRes) {
        '2K' || '4K' || '8K' => normRes,
        _ => '2K',
      };
    }

    final trimmedAspect = aspectRatio.trim();
    if (trimmedAspect.isNotEmpty) {
      final computed = _computeSizedDimensions(
        aspectRatio: trimmedAspect,
        resolution: normRes,
        clampSeedreamPixels: isSeedream,
      );
      if (computed != null) return computed;
    }

    if (normRes.isNotEmpty && normRes != 'auto') {
      return normRes;
    }
    return isSeedream ? '2K' : '';
  }

  /// 构建 `/images/generations` 请求体 (火山方舟 Seedream 5.0 / OpenAI Images)
  static Map<String, dynamic> buildImagesGenerationsRequestBody({
    required String modelId,
    required String prompt,
    required Uint8List imageBytes,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
  }) {
    if (task == AiImageEditTask.svgLayering) {
      throw Exception('当前 /images/generations 协议不支持分层 SVG 导出，请切换到标准编辑或图层拆分。');
    }

    final trimmedModel = modelId.trim();
    final trimmedPrompt = prompt.trim();
    final isSeedream = isSeedreamModel(trimmedModel);
    final isDecompose = task == AiImageEditTask.decompose;
    final enableTransparent =
        transparentBackground &&
        !isDecompose &&
        task != AiImageEditTask.upscale;

    final effectivePrompt = switch (task) {
      AiImageEditTask.upscale =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : defaultUpscaleChatPrompt,
      // Seedream 图层拆分允许省略 prompt 自动全拆
      AiImageEditTask.decompose => trimmedPrompt,
      AiImageEditTask.edit => trimmedPrompt,
      AiImageEditTask.svgLayering => trimmedPrompt,
    };

    final size = _resolveImagesSize(
      modelId: trimmedModel,
      aspectRatio: aspectRatio,
      imageResolution: imageResolution,
      task: task,
    );

    final body = <String, dynamic>{
      'model': trimmedModel,
      if (effectivePrompt.isNotEmpty) 'prompt': effectivePrompt,
      if (size.isNotEmpty) 'size': size,
      'response_format': 'url',
    };

    if (imageBytes.isNotEmpty) {
      final inputMime = detectImageMimeType(imageBytes);
      body['image'] = 'data:$inputMime;base64,${base64Encode(imageBytes)}';
    }

    if (isSeedream) {
      body['output_format'] = 'png';
      body['watermark'] = false;
    } else if (enableTransparent || isDecompose) {
      body['output_format'] = 'png';
    }

    if (isDecompose) {
      body['layer_decomposition'] = true;
    }
    if (enableTransparent) {
      body['background'] = 'transparent';
    }

    return body;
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
    final usePrevId = task == AiImageEditTask.edit && trimmedPrevId.isNotEmpty;

    final List<Map<String, dynamic>> inputBlocks;
    switch (task) {
      case AiImageEditTask.upscale:
        // 官方硬约束：task = "upscale" 仅允许传图片，带文本会触发 HTTP 400。
        inputBlocks = [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
        ];
      case AiImageEditTask.edit:
        if (usePrevId) {
          inputBlocks = [
            {'type': 'text', 'text': trimmedPrompt},
          ];
        } else {
          inputBlocks = [
            {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
            {'type': 'text', 'text': trimmedPrompt},
          ];
        }
      case AiImageEditTask.decompose:
        final effectivePrompt = trimmedPrompt.isNotEmpty
            ? trimmedPrompt
            : defaultDecomposePrompt;
        inputBlocks = [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
          {'type': 'text', 'text': effectivePrompt},
        ];
      case AiImageEditTask.svgLayering:
        final effectivePrompt = trimmedPrompt.isNotEmpty
            ? trimmedPrompt
            : defaultSvgLayeringPrompt;
        inputBlocks = [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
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
      List<({int index, _MediaCandidate candidate})> pendingDownloads,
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
    List<({int index, _MediaCandidate candidate})> pendingDownloads,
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
        ? _ImageEditMediaResolverExt._extractInteractionsAssets(decoded)
        : args.useImagesApi
        ? _ImageEditMediaResolverExt._extractImagesGenerationsAssets(decoded)
        : _ImageEditMediaResolverExt._extractChatAssets(decoded);

    final resolvedSlots = List<({Uint8List bytes, bool isSvg})?>.filled(
      extracted.candidates.length,
      null,
    );
    final pendingDownloads = <({int index, _MediaCandidate candidate})>[];

    for (var i = 0; i < extracted.candidates.length; i++) {
      final candidate = extracted.candidates[i];
      if (candidate.isInlineSvgText || candidate.source.startsWith('data:')) {
        resolvedSlots[i] = _ImageEditMediaResolverExt._resolveInlineCandidate(
          candidate,
        );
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

  /// 执行整图编辑 / 直接超分 / 图层拆分 / 分层 SVG 导出
  ///
  /// [protocol] 决定走 Google 原生 `/interactions`、OpenAI 兼容
  /// `/chat/completions`，还是图像生成 `/images/generations` (Seedream 等)。
  /// [aspectRatio] 生图比例 (如 "16:9" / "1:4" / "8:1"，空 = 跟随原图)。
  /// [imageResolution] 分辨率档位 ("1K" / "1.5K" / "2K" / "4K" / "8K"，空 = 默认)。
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
      final detail = extractHttpErrorMessage(
        errBody,
        acceptErrorString: false,
        allowEmptyMessage: true,
        trimFallback: false,
        maxFallbackLength: 200,
      );
      throw Exception('服务端响应错误 (HTTP ${response.statusCode}): $detail');
    }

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
    final pendingDownloads = parsed.pendingDownloads;
    if (pendingDownloads.isNotEmpty) {
      final workerCount = math.min(
        _maxConcurrentDownloads,
        pendingDownloads.length,
      );
      var nextCursor = 0;
      await Future.wait(
        List.generate(workerCount, (_) async {
          while (true) {
            final cursor = nextCursor;
            if (cursor >= pendingDownloads.length) break;
            nextCursor = cursor + 1;
            final job = pendingDownloads[cursor];
            resolvedSlots[job.index] = await _resolveMediaCandidate(
              job.candidate,
              sourceUri: endpointUri,
              headers: headers,
              timeout: timeout,
            );
          }
        }),
      );
    }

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
      textReply: parsed.textReply,
      interactionId: parsed.interactionId,
    );
  }

  static List<String> extractImageCandidates(dynamic decoded) =>
      _ImageEditResponseParser.extractImageCandidates(decoded);

  static Uint8List? base64TryDecode(String input) =>
      _ImageEditResponseParser.base64TryDecode(input);
}
