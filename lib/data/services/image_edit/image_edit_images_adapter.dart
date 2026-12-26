import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/inpaint_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_media_helper.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_models.dart';
import 'package:novelai_harness/data/services/image_edit/image_edit_openai_chat_adapter.dart';

/// `/images/generations` 协议适配器 (火山方舟 Seedream 5.0 / OpenAI Images)
abstract final class ImagesGenerationsImageEditAdapter {
  /// 计算 `/images/generations` 完整端点 (火山方舟 Seedream / OpenAI Images)
  static String endpoint(String baseUrl) {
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

  /// 构建 `/images/generations` 请求体 (火山方舟 Seedream 5.0 / OpenAI Images)
  static Map<String, dynamic> buildRequestBody({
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
    final isSeedream = isSeedreamModelId(trimmedModel);
    final isDecompose = task == AiImageEditTask.decompose;
    final enableTransparent =
        transparentBackground &&
        !isDecompose &&
        task != AiImageEditTask.upscale;

    final effectivePrompt = switch (task) {
      AiImageEditTask.upscale =>
        trimmedPrompt.isNotEmpty ? trimmedPrompt : kDefaultUpscaleChatPrompt,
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
      final inputMime = detectImageEditMimeType(imageBytes);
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

  /// 从 `/images/generations` 响应 (Seedream / OpenAI Images) 提取全部位图候选与图层描述
  ///
  /// 支持 `data[].url` 与 `data[].b64_json`；若图层拆分条目包含 `z_index`，
  /// 按 `z_index` 升序稳定排列，保证 Layer 0 (底图) 始终位于首位。
  static ExtractedImageEditAssets extractAssets(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) {
      return (candidates: const [], textReply: null, interactionId: null);
    }
    final rawData = decoded['data'];
    if (rawData is! List || rawData.isEmpty) {
      return OpenAiChatImageEditAdapter.extractAssets(decoded);
    }

    final indexed = <({int index, int? zIndex, Map<String, dynamic> item})>[];
    for (var i = 0; i < rawData.length; i++) {
      final entry = rawData[i];
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final rawZ = map['z_index'];
      final zIndex = rawZ is num ? rawZ.toInt() : null;
      indexed.add((index: i, zIndex: zIndex, item: map));
    }

    if (indexed.any((e) => e.zIndex != null)) {
      indexed.sort((a, b) {
        final za = a.zIndex ?? (1 << 30);
        final zb = b.zIndex ?? (1 << 30);
        final cmp = za.compareTo(zb);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });
    }

    final candidates = <ImageEditMediaCandidate>[];
    final seen = <String>{};
    final notes = <String>[];

    void addCandidate(ImageEditMediaCandidate candidate) {
      if (candidate.source.isEmpty) return;
      if (seen.add(candidate.source)) candidates.add(candidate);
    }

    for (final entry in indexed) {
      final item = entry.item;
      final rawFormat = (item['output_format'] as String? ?? '')
          .trim()
          .toLowerCase();
      final mime = imageMimeFromExtension(
        rawFormat,
        includeGif: false,
        fallback: (item['mime_type'] as String?) ?? 'image/png',
      );

      final url = (item['url'] as String?)?.trim() ?? '';
      final b64 = (item['b64_json'] as String?)?.trim() ?? '';
      if (url.isNotEmpty) {
        addCandidate(ImageEditMediaCandidate(source: url, mimeType: mime));
      } else if (b64.isNotEmpty) {
        final dataUrl = b64.startsWith('data:')
            ? b64
            : 'data:$mime;base64,$b64';
        addCandidate(ImageEditMediaCandidate(source: dataUrl, mimeType: mime));
      }

      final name = (item['name'] as String?)?.trim() ?? '';
      final desc = (item['description'] as String?)?.trim() ?? '';
      final revised = (item['revised_prompt'] as String?)?.trim() ?? '';
      if (name.isNotEmpty || desc.isNotEmpty) {
        final layerTag = entry.zIndex != null
            ? 'Layer ${entry.zIndex}'
            : 'Layer ${entry.index}';
        final detail = [name, desc].where((s) => s.isNotEmpty).join(' - ');
        notes.add('$layerTag: $detail');
      } else if (revised.isNotEmpty) {
        notes.add(revised);
      }
    }

    if (candidates.isEmpty) {
      return OpenAiChatImageEditAdapter.extractAssets(decoded);
    }

    return (
      candidates: candidates,
      textReply: notes.isEmpty ? null : notes.join('\n'),
      interactionId: null,
    );
  }

  /// 计算 `/images/generations` 协议的 `size` 参数
  static String _resolveImagesSize({
    required String modelId,
    required String aspectRatio,
    required String imageResolution,
    required AiImageEditTask task,
  }) {
    final isSeedream = isSeedreamModelId(modelId);
    final normRes = normalizeImagesProtocolResolution(imageResolution);

    if (task == AiImageEditTask.decompose) {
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

  /// 按目标比例 (`W:H`) 与分辨率档位计算合规像素尺寸 (`WxH`)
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
}
