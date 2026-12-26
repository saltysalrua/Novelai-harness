import 'dart:convert';
import 'dart:typed_data';

import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_media_helper.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_models.dart';

/// OpenAI 兼容 `/chat/completions` 图像编辑协议适配器 (OpenRouter / new-api)
abstract final class OpenAiChatImageEditAdapter {
  /// 计算 /chat/completions 完整端点 (复用 LlmProviderConfig 的拼接语义)
  static String endpoint(String baseUrl) {
    var base = baseUrl.trim();
    if (base.isEmpty) return '';
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    if (base.endsWith('/chat/completions')) return base;
    return '$base/chat/completions';
  }

  /// 构建 OpenAI 兼容 `/chat/completions` 请求体 (兼容 OpenRouter / new-api)
  static Map<String, dynamic> buildRequestBody({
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
        trimmedPrompt.isNotEmpty ? trimmedPrompt : kDefaultUpscaleChatPrompt,
      AiImageEditTask.decompose =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : kDefaultDecomposePrompt,
      AiImageEditTask.svgLayering =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : kDefaultSvgLayeringPrompt,
      AiImageEditTask.edit => trimmedPrompt,
    };

    final inputMime = detectImageEditMimeType(imageBytes);
    final dataUrl = 'data:$inputMime;base64,${base64Encode(imageBytes)}';

    final effectiveAspect = task == AiImageEditTask.upscale
        ? ''
        : aspectRatio.trim();
    final effectiveResolution = task == AiImageEditTask.upscale
        ? normalizeUpscaleImageResolution(imageResolution)
        : normalizeImageEditResolution(imageResolution);
    final enableTransparent =
        transparentBackground &&
        task != AiImageEditTask.decompose &&
        task != AiImageEditTask.upscale;
    final normalizedThinking = task == AiImageEditTask.upscale
        ? ''
        : normalizeImageEditThinkingLevel(thinkingLevel);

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
        'extra_body': {'google': extraGoogle},
      if (effectiveAspect.isNotEmpty) ...{
        'aspect_ratio': effectiveAspect,
        'size': effectiveAspect,
      },
    };
  }

  /// 从完整响应 JSON 中提取全部图片 URL 候选 (data URL 与 http 链接)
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
        final url = urlOfImageEntry(item);
        if (url != null && !candidates.contains(url)) candidates.add(url);
      }
    }

    // 2. content 内容块数组
    final content = message['content'];
    if (content is List) {
      for (final part in content) {
        if (part is Map<String, dynamic>) {
          final url = urlOfImageEntry(part);
          if (url != null && !candidates.contains(url)) candidates.add(url);
        }
      }
    }

    // 3. content 字符串：markdown 图片 + 裸 data URL
    if (content is String && content.isNotEmpty) {
      candidates.addAll(extractUrlsFromText(content, candidates));
    }

    return candidates;
  }

  /// 从 OpenAI 兼容 `/chat/completions` 响应提取全部位图与 SVG 候选
  static ExtractedImageEditAssets extractAssets(dynamic decoded) {
    final urls = extractImageCandidates(decoded);
    final candidates = <ImageEditMediaCandidate>[];
    final seen = <String>{};

    void addCandidate(ImageEditMediaCandidate c) {
      if (c.source.isEmpty) return;
      if (seen.add(c.source)) candidates.add(c);
    }

    for (final url in urls) {
      addCandidate(ImageEditMediaCandidate(source: url));
    }

    if (decoded is Map<String, dynamic>) {
      _collectSvgCandidatesFromChoices(decoded, addCandidate);
    }

    return (
      candidates: candidates,
      textReply: _extractPlainText(decoded),
      interactionId: null,
    );
  }

  static void _collectSvgCandidatesFromChoices(
    Map<String, dynamic> decoded,
    void Function(ImageEditMediaCandidate) addCandidate,
  ) {
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty || choices[0] is! Map) return;
    final message = (choices[0] as Map)['message'];
    if (message is! Map) return;
    final content = message['content'];
    if (content is String && content.isNotEmpty) {
      for (final svg in extractInlineSvgs(content)) {
        addCandidate(
          ImageEditMediaCandidate(
            source: svg,
            mimeType: 'image/svg+xml',
            isInlineSvgText: true,
          ),
        );
      }
      return;
    }
    if (content is! List) return;
    for (final part in content) {
      if (part is! Map) continue;
      final mime = (part['mime_type'] ?? part['mimeType']) as String?;
      if (mime != null &&
          mime.toLowerCase().contains('svg') &&
          part['data'] is String &&
          (part['data'] as String).isNotEmpty) {
        addCandidate(
          ImageEditMediaCandidate(
            source: 'data:image/svg+xml;base64,${part['data']}',
            mimeType: 'image/svg+xml',
          ),
        );
      } else if (part['type'] == 'text' && part['text'] is String) {
        for (final svg in extractInlineSvgs(part['text'] as String)) {
          addCandidate(
            ImageEditMediaCandidate(
              source: svg,
              mimeType: 'image/svg+xml',
              isInlineSvgText: true,
            ),
          );
        }
      }
    }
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
      final text = stripInlineMediaFromText(content);
      return text.isEmpty ? null : text;
    }
    if (content is List) {
      final buffer = StringBuffer();
      for (final part in content) {
        if (part is Map<String, dynamic> && part['type'] == 'text') {
          final text = part['text'];
          if (text is String) {
            final cleaned = stripInlineMediaFromText(text);
            if (cleaned.isNotEmpty) buffer.write(cleaned);
          }
        }
      }
      final text = buffer.toString().trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }
}
