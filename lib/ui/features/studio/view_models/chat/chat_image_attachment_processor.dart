import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show Canvas, Paint, Rect;
import 'package:novelai_harness/core/harness/tools/media_storyboard_codec.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';

/// 对话视觉附件上传上限 (一次最多随消息发送的图片/动图/视频分帧数)
const int kMaxChatImageAttachments = 4;

/// 对话文本/代码文件附件上传上限
const int kMaxChatFileAttachments = 4;

/// 单个文本/代码文件读取字节上限 (2 MB，防止超大日志/二进制卡死内存)
const int kMaxChatTextFileBytes = 2 * 1024 * 1024;

/// 单个文本/代码文件注入上下文的字符上限（超出自动截断并标记 truncated）
const int kMaxChatTextFileChars = 60000;

/// 桌面端对话附件选择器支持的全部文件扩展名（图片 / 动图 / 视频 / 文本与代码）
const List<String> kChatAttachmentAllowedExtensions = [
  // 图片与动图
  'png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif', 'heic', 'heif',
  // 视频（自动分帧拼图）
  'mp4', 'mov', 'webm', 'mkv', 'avi', 'm4v',
  // 文本、提示词、配置、数据与代码
  'txt', 'md', 'markdown', 'json', 'jsonl', 'yaml', 'yml', 'toml', 'ini',
  'cfg', 'csv', 'tsv', 'xml', 'svg', 'html', 'htm', 'css', 'js', 'mjs', 'cjs',
  'ts', 'tsx', 'jsx', 'py', 'dart', 'java', 'kt', 'swift', 'c', 'cpp', 'h',
  'hpp', 'cs', 'go', 'rs', 'rb', 'php', 'sh', 'bash', 'zsh', 'ps1', 'bat',
  'cmd', 'sql', 'log', 'diff', 'patch', 'prompt',
];

/// 附件归一化后的最长边像素 (粘贴/上传的图统一缩到此上限内，控制请求体大小)
const int kChatImageMaxSide = 1024;

/// 同步解析图片文件头里的画布尺寸 (PNG / JPEG / GIF / WebP)。
///
/// 图片 Widget 异步解码完成前没有内在尺寸，宽高未知时布局高度先按 0
/// 再突然撑开，滚动历史消息会一跳一跳；用本函数在 build 阶段同步读出
/// 宽高后以 AspectRatio 预留空间即可彻底消除跳动。解析失败 (格式不支持
/// 或数据损坏) 返回 null，调用方回退到不预留布局的旧行为。
({int width, int height})? probeImageHeaderSize(Uint8List bytes) =>
    parseImageHeaderDimensions(bytes);

/// 把剪贴板/文件选择得到的原始图片或动图字节 (PNG/JPEG/WebP/GIF/BMP 等) 归一化为
/// Chat 附件：
/// - 多帧动图（GIF / 动态 WebP）自动均匀抽帧并合成带帧号时间戳的分帧拼图 JPEG，
///   确保 OpenAI / Anthropic / Gemini 全部多模态模型都能看到完整动态过程；
/// - 静态图最长边超过 [kChatImageMaxSide] 时等比缩小压缩；解码失败返回 null。
Future<AgentMessageImage?> processImageAttachment(
  Uint8List rawBytes, {
  String? fileName,
  String? sourceFilePath,
}) async {
  if (rawBytes.isEmpty) return null;
  final detectedMime = detectSupportedImageMimeType(rawBytes);
  if (detectedMime == 'image/gif' || detectedMime == 'image/webp') {
    final animated = await extractAnimatedImageStoryboard(
      rawBytes,
      maxFrames: 6,
    );
    if (animated != null &&
        animated.isAnimated &&
        animated.storyboard != null &&
        animated.storyboard!.bytes.isNotEmpty) {
      final dur = animated.durationSec > 0
          ? ' · ${animated.durationSec.toStringAsFixed(1)}s'
          : '';
      return AgentMessageImage.fromBytesAsync(
        bytes: animated.storyboard!.bytes,
        mimeType: animated.storyboard!.mimeType,
        fileName: fileName,
        mediaKind: 'gif',
        sourceFilePath: sourceFilePath,
        caption:
            '${fileName ?? 'GIF'} (${animated.width}x${animated.height}, '
            '${animated.totalFrames} 帧$dur)',
      );
    }
  }
  if (probeImageHeaderSize(rawBytes) != null) {
    final compressed = await compressVisionImage(
      rawBytes,
      maxSide: kChatImageMaxSide,
    );
    if (compressed.bytes.isNotEmpty) {
      return AgentMessageImage.fromBytesAsync(
        bytes: compressed.bytes,
        mimeType: compressed.mimeType,
        fileName: fileName,
        mediaKind: 'image',
        sourceFilePath: sourceFilePath,
      );
    }
  }
  ui.Codec? codec;
  ui.Image? source;
  ui.Picture? picture;
  ui.Image? target;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rawBytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (intrinsicWidth, intrinsicHeight) {
        final longest = intrinsicWidth > intrinsicHeight
            ? intrinsicWidth
            : intrinsicHeight;
        if (longest <= kChatImageMaxSide || longest <= 0) {
          return ui.TargetImageSize(
            width: intrinsicWidth,
            height: intrinsicHeight,
          );
        }
        final scale = kChatImageMaxSide / longest;
        return ui.TargetImageSize(
          width: (intrinsicWidth * scale).round().clamp(1, kChatImageMaxSide),
          height: (intrinsicHeight * scale).round().clamp(1, kChatImageMaxSide),
        );
      },
    );
    final frame = await codec.getNextFrame();
    source = frame.image;

    target = source;
    final srcW = source.width;
    final srcH = source.height;
    final longestSide = srcW > srcH ? srcW : srcH;
    if (longestSide > kChatImageMaxSide) {
      final scale = kChatImageMaxSide / longestSide;
      final newW = (srcW * scale).round().clamp(1, kChatImageMaxSide);
      final newH = (srcH * scale).round().clamp(1, kChatImageMaxSide);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        source,
        Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        Rect.fromLTWH(0, 0, newW.toDouble(), newH.toDouble()),
        Paint()..filterQuality = ui.FilterQuality.medium,
      );
      picture = recorder.endRecording();
      target = await picture.toImage(newW, newH);
    }

    final data = await target.toByteData(format: ui.ImageByteFormat.png);
    final pngBytes = data?.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (pngBytes == null || pngBytes.isEmpty) return null;
    final compressed = await compressVisionImage(
      pngBytes,
      maxSide: kChatImageMaxSide,
    );
    return await AgentMessageImage.fromBytesAsync(
      bytes: compressed.bytes,
      mimeType: compressed.mimeType,
      fileName: fileName,
      mediaKind: 'image',
      sourceFilePath: sourceFilePath,
    );
  } catch (_) {
    return null;
  } finally {
    if (target != null && !identical(target, source)) {
      target.dispose();
    }
    picture?.dispose();
    source?.dispose();
    codec?.dispose();
  }
}

/// 将用户选择的文本/代码/配置文件字节归一化为 [AgentMessageFile]；
/// 若包含 NUL 字节疑似二进制或为空，返回 `null`。
AgentMessageFile? processTextFileAttachment({
  required String fileName,
  required Uint8List rawBytes,
}) {
  if (rawBytes.isEmpty || rawBytes.lengthInBytes > kMaxChatTextFileBytes) {
    return null;
  }
  final sampleLen = math.min(rawBytes.lengthInBytes, 4096);
  for (var i = 0; i < sampleLen; i++) {
    if (rawBytes[i] == 0) return null;
  }
  final decoded = utf8.decode(rawBytes, allowMalformed: true);
  final truncated = decoded.length > kMaxChatTextFileChars;
  final content = truncated
      ? '${decoded.substring(0, kMaxChatTextFileChars)}\n...[内容已截断]...'
      : decoded;
  return AgentMessageFile(
    name: fileName,
    content: content,
    sizeBytes: rawBytes.lengthInBytes,
    mimeType: inferTextAttachmentMimeType(fileName),
    truncated: truncated,
  );
}

/// 根据文件名后缀推断常见文本/代码 MIME 类型
String inferTextAttachmentMimeType(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot >= 0 && dot + 1 < fileName.length
      ? fileName.substring(dot + 1).toLowerCase()
      : '';
  return switch (ext) {
    'md' || 'markdown' => 'text/markdown',
    'json' || 'jsonl' => 'application/json',
    'yaml' || 'yml' => 'application/yaml',
    'csv' => 'text/csv',
    'tsv' => 'text/tab-separated-values',
    'xml' => 'application/xml',
    'svg' => 'image/svg+xml',
    'html' || 'htm' => 'text/html',
    'css' => 'text/css',
    'js' || 'mjs' || 'cjs' || 'jsx' => 'text/javascript',
    'ts' || 'tsx' => 'text/typescript',
    'py' => 'text/x-python',
    'dart' => 'text/x-dart',
    'sh' || 'bash' || 'zsh' => 'text/x-shellscript',
    'sql' => 'application/sql',
    _ => 'text/plain',
  };
}

/// 格式化紧凑文件大小（供附件卡片展示）
String formatChatAttachmentSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}
