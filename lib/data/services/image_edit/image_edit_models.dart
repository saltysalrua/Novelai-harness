import 'dart:typed_data';

/// Google Interactions API Nano Banana 3 推荐修订版本头
const String kGoogleInteractionsApiRevision = '2026-05-20';

/// 图层拆分模式未填写自定义指令时的默认拆层提示词
const String kDefaultDecomposePrompt =
    'Decompose this image into separate full-canvas registered RGBA PNG '
    'layers, keeping every element at its exact original coordinates and '
    'scale: Layer 0 as the clean inpainted background plate, followed by '
    'distinct foreground subjects, props, and text on transparent '
    'backgrounds.';

/// OpenAI 兼容网关执行直接超分且未填指令时的默认提示词
const String kDefaultUpscaleChatPrompt =
    'Upscale this image to higher resolution with crisp details while '
    'strictly preserving the exact original layout, colors, and content.';

/// 分层 SVG 模式未填写自定义指令时的默认提示词
const String kDefaultSvgLayeringPrompt =
    'Convert this image into a self-contained editable layered SVG with '
    'semantic groups and live editable text while preserving the layout.';

/// 远程媒体下载默认体积上限 (50 MiB)
const int kDefaultMaxMediaDownloadBytes = 50 * 1024 * 1024;

/// AI 整图编辑服务调用异常（配置缺失、网络错误、HTTP 状态错误、协议不支持或响应解析失败）。
class ImageEditException implements Exception {
  final String message;

  /// HTTP 状态码（非 HTTP 错误时为 null）
  final int? statusCode;

  const ImageEditException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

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
class ImageEditMediaCandidate {
  final String source;
  final String? mimeType;
  final bool isInlineSvgText;

  const ImageEditMediaCandidate({
    required this.source,
    this.mimeType,
    this.isInlineSvgText = false,
  });

  bool get isSvg =>
      isInlineSvgText ||
      (mimeType != null && mimeType!.toLowerCase().contains('svg')) ||
      source.toLowerCase().startsWith('data:image/svg+xml');
}

typedef ExtractedImageEditAssets = ({
  List<ImageEditMediaCandidate> candidates,
  String? textReply,
  String? interactionId,
});

/// 是否为火山方舟 Seedream 系列模型 ID
bool isSeedreamModelId(String modelId) {
  return modelId.trim().toLowerCase().contains('seedream');
}

/// 规范化 Google Interactions API 模型 ID (剥离前导 `models/`)
String normalizeGoogleImageModelId(String rawModelId) {
  final trimmed = rawModelId.trim();
  if (trimmed.startsWith('models/')) {
    return trimmed.substring('models/'.length);
  }
  return trimmed;
}

/// 是否为 Nano Banana 3 系列模型 ID
bool isNanoBanana3ModelId(String modelId) {
  final lower = normalizeGoogleImageModelId(modelId).toLowerCase();
  return lower.contains('nano-banana-3');
}

/// 规范化 upscale 档位 (upscale 至少 2K，支持 2K / 4K / 8K)
String normalizeUpscaleImageResolution(String raw) {
  final upper = raw.trim().toUpperCase();
  return switch (upper) {
    '2K' || '4K' || '8K' => upper,
    _ => '2K',
  };
}

/// 规范化分辨率档位 (1K / 2K / 4K / 8K，用于 Interactions 与 Chat 协议)
String normalizeImageEditResolution(String raw) {
  final upper = raw.trim().toUpperCase();
  return switch (upper) {
    '1K' || '2K' || '4K' || '8K' => upper,
    _ => '',
  };
}

/// 规范化图像生成协议分辨率档位 (含 Seedream 专属 1.5K 与 auto)
String normalizeImagesProtocolResolution(String raw) {
  final upper = raw.trim().toUpperCase();
  return switch (upper) {
    'AUTO' => 'auto',
    '1K' || '1.5K' || '2K' || '4K' || '8K' => upper,
    _ => '',
  };
}

/// 规范化思考强度 (minimal / medium / high)
String normalizeImageEditThinkingLevel(String raw) {
  final lower = raw.trim().toLowerCase();
  return switch (lower) {
    'minimal' || 'low' => 'minimal',
    'medium' => 'medium',
    'high' => 'high',
    _ => '',
  };
}
