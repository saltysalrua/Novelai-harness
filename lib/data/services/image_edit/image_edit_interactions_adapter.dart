import 'dart:convert';
import 'dart:typed_data';

import 'package:novelai_harness/core/utils/llm_endpoint_normalizer.dart';
import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_media_helper.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_openai_chat_adapter.dart';

/// Google Interactions API (`/v1beta/interactions`) 图像编辑协议适配器
abstract final class GoogleInteractionsImageEditAdapter {
  /// 计算 Google Interactions API `/interactions` 完整端点
  static String endpoint(String baseUrl) => normalizeGoogleInteractionsEndpoint(
    baseUrl,
    stripChatCompletions: true,
    emptyReturnsEmpty: true,
  );

  /// 构建 Google Interactions API 请求体 (供发送与单测共用)
  static Map<String, dynamic> buildRequestBody({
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
    final normalizedModel = normalizeGoogleImageModelId(modelId);
    final trimmedPrompt = prompt.trim();
    final trimmedPrevId = previousInteractionId?.trim() ?? '';
    final normalizedThinking = normalizeImageEditThinkingLevel(thinkingLevel);
    final inputMime = detectImageEditMimeType(imageBytes);
    final inputBase64 = base64Encode(imageBytes);

    // 仅标准编辑允许透传 previous_interaction_id：
    // upscale 仅接收图片，svg_layering 官方规定单轮，decompose 面向当前底图拆层。
    final usePrevId = task == AiImageEditTask.edit && trimmedPrevId.isNotEmpty;

    final inputBlocks = _buildInputBlocks(
      task: task,
      usePrevId: usePrevId,
      inputMime: inputMime,
      inputBase64: inputBase64,
      trimmedPrompt: trimmedPrompt,
    );

    final responseFormat = _buildResponseFormat(
      task: task,
      imageResolution: imageResolution,
      aspectRatio: aspectRatio,
      transparentBackground: transparentBackground,
    );

    final imageConfig = <String, dynamic>{
      if (task == AiImageEditTask.upscale) 'task': 'upscale',
      if (task == AiImageEditTask.svgLayering) 'task': 'svg_layering',
    };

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

  static List<Map<String, dynamic>> _buildInputBlocks({
    required AiImageEditTask task,
    required bool usePrevId,
    required String inputMime,
    required String inputBase64,
    required String trimmedPrompt,
  }) {
    switch (task) {
      case AiImageEditTask.upscale:
        // 官方硬约束：task = "upscale" 仅允许传图片，带文本会触发 HTTP 400。
        return [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
        ];
      case AiImageEditTask.edit:
        if (usePrevId) {
          return [
            {'type': 'text', 'text': trimmedPrompt},
          ];
        }
        return [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
          {'type': 'text', 'text': trimmedPrompt},
        ];
      case AiImageEditTask.decompose:
        final effectivePrompt = trimmedPrompt.isNotEmpty
            ? trimmedPrompt
            : kDefaultDecomposePrompt;
        return [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
          {'type': 'text', 'text': effectivePrompt},
        ];
      case AiImageEditTask.svgLayering:
        final effectivePrompt = trimmedPrompt.isNotEmpty
            ? trimmedPrompt
            : kDefaultSvgLayeringPrompt;
        return [
          {'type': 'image', 'mime_type': inputMime, 'data': inputBase64},
          {'type': 'text', 'text': effectivePrompt},
        ];
    }
  }

  static Map<String, dynamic> _buildResponseFormat({
    required AiImageEditTask task,
    required String imageResolution,
    required String aspectRatio,
    required bool transparentBackground,
  }) {
    final responseFormat = <String, dynamic>{'type': 'image'};
    if (task == AiImageEditTask.upscale) {
      responseFormat['image_size'] = normalizeUpscaleImageResolution(
        imageResolution,
      );
      return responseFormat;
    }

    final normRes = normalizeImageEditResolution(imageResolution);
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
    return responseFormat;
  }

  /// 从 Google Interactions API / Gemini 原生响应中提取全部位图、SVG 与文本
  static ExtractedImageEditAssets extractAssets(Object? decoded) {
    if (decoded is! Map<String, dynamic>) {
      return (candidates: const [], textReply: null, interactionId: null);
    }

    final interactionObj = decoded['interaction'] is Map<String, dynamic>
        ? decoded['interaction'] as Map<String, dynamic>
        : null;
    final interactionId =
        (decoded['id'] as String?) ?? (interactionObj?['id'] as String?);

    final collector = _InteractionsAssetCollector();

    // 1. steps[].content[] (Interactions API 标准结构)
    _collectFromSteps(decoded['steps'] ?? interactionObj?['steps'], collector);

    // 2. outputs[] (Interactions API 另一种顶层扁平输出形态)
    final outputs = decoded['outputs'] ?? interactionObj?['outputs'];
    if (outputs is List) {
      for (final block in outputs) {
        collector.inspectBlock(block);
      }
    }

    // 3. output_image 顶层便捷对象
    final outputImage =
        decoded['output_image'] ?? interactionObj?['output_image'];
    if (outputImage is Map) {
      collector.inspectBlock(outputImage);
    }

    // 4. candidates[0].content.parts[] (Gemini generateContent 兜底)
    _collectFromGenerateContentCandidates(decoded['candidates'], collector);

    // 5. 若反代把 Interactions 包装回 OpenAI choices 结构，最后再兜底一次
    if (collector.candidates.isEmpty && decoded['choices'] is List) {
      final fallback = OpenAiChatImageEditAdapter.extractAssets(decoded);
      return (
        candidates: fallback.candidates,
        textReply:
            fallback.textReply ??
            (collector.texts.isEmpty ? null : collector.texts.join('\n')),
        interactionId: interactionId,
      );
    }

    final joinedText = collector.texts.join('\n').trim();
    return (
      candidates: collector.candidates,
      textReply: joinedText.isEmpty ? null : joinedText,
      interactionId: interactionId,
    );
  }

  static void _collectFromSteps(
    Object? steps,
    _InteractionsAssetCollector collector,
  ) {
    if (steps is! List<Object?>) return;
    for (final step in steps) {
      if (step is! Map<Object?, Object?>) continue;
      final stepType = (step['type'] as String? ?? '').toLowerCase();
      if (stepType == 'thought') continue;
      final content = step['content'];
      if (content is List<Object?>) {
        for (final block in content) {
          collector.inspectBlock(block);
        }
      } else if (content is String && content.isNotEmpty) {
        collector.collectText(content);
      }
    }
  }

  static void _collectFromGenerateContentCandidates(
    Object? cands,
    _InteractionsAssetCollector collector,
  ) {
    if (cands is! List<Object?> || cands.isEmpty) return;
    final first = cands[0];
    if (first is! Map<Object?, Object?>) return;
    if (first['content'] case final Map<Object?, Object?> content) {
      if (content['parts'] case final List<Object?> parts) {
        for (final part in parts) {
          collector.inspectBlock(part);
        }
      }
    }
  }
}

class _InteractionsAssetCollector {
  final List<ImageEditMediaCandidate> candidates = <ImageEditMediaCandidate>[];
  final Set<String> _seenSources = <String>{};
  final List<String> texts = <String>[];

  void addCandidate(ImageEditMediaCandidate candidate) {
    if (candidate.source.isEmpty) return;
    if (_seenSources.add(candidate.source)) {
      candidates.add(candidate);
    }
  }

  void collectText(String rawText) {
    for (final svg in extractInlineSvgs(rawText)) {
      addCandidate(
        ImageEditMediaCandidate(
          source: svg,
          mimeType: 'image/svg+xml',
          isInlineSvgText: true,
        ),
      );
    }
    final cleaned = stripInlineMediaFromText(rawText);
    if (cleaned.isNotEmpty) texts.add(cleaned);
  }

  void inspectBlock(Object? block) {
    if (block is! Map<Object?, Object?> || block['thought'] == true) return;
    final type = (block['type'] as String? ?? '').toLowerCase();
    if (type == 'thought') return;
    if (type == 'text') {
      final text = block['text'];
      if (text is String && text.isNotEmpty) collectText(text);
      return;
    }

    final mimeType =
        (block['mime_type'] as String?) ?? (block['mimeType'] as String?);
    if (_tryAddDirectData(block, mimeType)) return;
    if (_tryAddInlineOrFileData(block)) return;

    final directUrl = (block['uri'] as String?) ?? urlOfImageEntry(block);
    if (directUrl != null && directUrl.isNotEmpty) {
      addCandidate(
        ImageEditMediaCandidate(source: directUrl, mimeType: mimeType),
      );
      return;
    }

    // 无 type 字段但含 text (如 generateContent text part)
    if (type.isEmpty && block['text'] is String) {
      final t = block['text'] as String;
      if (t.isNotEmpty) collectText(t);
    }
  }

  bool _tryAddDirectData(Map<Object?, Object?> block, String? mimeType) {
    final data = block['data'];
    if (data is String && data.isNotEmpty) {
      final effectiveMime = (mimeType != null && mimeType.isNotEmpty)
          ? mimeType
          : 'image/png';
      final source = data.startsWith('data:')
          ? data
          : 'data:$effectiveMime;base64,$data';
      addCandidate(
        ImageEditMediaCandidate(source: source, mimeType: effectiveMime),
      );
      return true;
    }

    // 部分 SVG 响应直接通过 text 字段下发 XML
    if (mimeType != null &&
        mimeType.toLowerCase().contains('svg') &&
        block['text'] is String &&
        (block['text'] as String).trim().isNotEmpty) {
      addCandidate(
        ImageEditMediaCandidate(
          source: (block['text'] as String).trim(),
          mimeType: 'image/svg+xml',
          isInlineSvgText: true,
        ),
      );
      return true;
    }
    return false;
  }

  bool _tryAddInlineOrFileData(Map<Object?, Object?> block) {
    final inlineData = block['inlineData'] ?? block['inline_data'];
    if (inlineData is Map) {
      final inlineMime =
          (inlineData['mimeType'] as String?) ??
          (inlineData['mime_type'] as String?) ??
          'image/png';
      final inlineB64 = inlineData['data'];
      if (inlineB64 is String && inlineB64.isNotEmpty) {
        addCandidate(
          ImageEditMediaCandidate(
            source: 'data:$inlineMime;base64,$inlineB64',
            mimeType: inlineMime,
          ),
        );
        return true;
      }
    }

    final fileData = block['fileData'] ?? block['file_data'];
    if (fileData is Map) {
      final uri = (fileData['fileUri'] ?? fileData['file_uri']) as String?;
      final fMime = (fileData['mimeType'] ?? fileData['mime_type']) as String?;
      if (uri != null && uri.isNotEmpty) {
        addCandidate(ImageEditMediaCandidate(source: uri, mimeType: fMime));
        return true;
      }
    }
    return false;
  }
}
