import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/tools/vision_image_codec.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_media_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:novelai_harness/data/services/workspace/workspace_shell_service.dart';
import 'package:novelai_harness/data/tools/tool_image_helpers.dart';
import 'package:path/path.dart' as p;

/// 专用于将图片、GIF 动图或视频分帧直接发送到聊天区展示给用户的工具。
///
/// 与 `view_canvas_image` / `workspace_media_bridge(inspect_workspace)` 严格解耦：
/// - 后两者仅供 Agent 内部视觉自检（`displayInChat: false`），不会把巨图贴在聊天区底端；
/// - 本工具显式将产物以 `displayInChat: true` 直出到对话消息正文区，支持从编程工作区直接发图
///   （无需先导入画板），GIF 原样动态播放，MP4/WebM/MOV 等视频自动抽帧拼图或分帧发送。
class SendChatImageTool extends AgentTool {
  SendChatImageTool({
    required this._repository,
    required this._configService,
    this._resolveWorkspaceRoot,
    this._shellExecutor,
    this._getConfig,
    WorkspaceMediaService? mediaService,
  }) : _mediaService = mediaService ?? const WorkspaceMediaService(),
       super(
         name: 'send_chat_image',
         label: '发送图片到聊天区',
         description:
             '直接将工作区图片/GIF 动图/视频文件或画板图片发送到聊天区展示给用户（无需先导入画板）。'
             '支持 path/paths（工作区相对路径，最多 4 个）或 image_index/image_path（画板历史图）。'
             'GIF 默认原样动图发送；MP4/MOV/WebM 等视频默认以真实视频卡片直发聊天区（含高清封面，支持用户点击播放与长按下载原视频），也可用 mode="storyboard" 发分帧拼图或 mode="frames" 返回多帧。',
         parameters: const {
           'type': 'object',
           'properties': {
             'path': {
               'type': 'string',
               'description': '工作区相对路径（PNG/JPG/WebP/BMP/GIF/MP4/MOV/WebM 等）',
             },
             'paths': {
               'type': 'array',
               'items': {'type': 'string'},
               'maxItems': 4,
               'description': '批量发送工作区图片/媒体相对路径（最多 4 个）',
             },
             'image_index': {
               'type': 'integer',
               'description': '发送画板历史图索引（0=最新；未传 path/paths 时生效）',
             },
             'image_path': {
               'type': 'string',
               'description': '发送画板已保存图片路径（未传 path/paths 时生效）',
             },
             'caption': {'type': 'string', 'description': '可选，展示在图片或视频下方的简短说明'},
             'mode': {
               'type': 'string',
               'enum': ['auto', 'video', 'storyboard', 'frames'],
               'description':
                   'GIF/视频发送形态：auto（默认：GIF 原样播放、视频直发可播放/可下载的原视频卡片）、video（强制直发原视频卡片）、storyboard（分帧拼图）、frames（最多 4 张单帧）',
             },
             'max_frames': {
               'type': 'integer',
               'description': '视频或拼图模式采样帧数（默认 6，范围 1–16；frames 模式上限 4）',
             },
             'start_sec': {
               'type': 'number',
               'description': '视频/GIF 采样起始时间（秒，可选）',
             },
             'end_sec': {
               'type': 'number',
               'description': '视频/GIF 采样结束时间（秒，可选）',
             },
             'timestamps': {
               'type': 'array',
               'items': {'type': 'number'},
               'description': '指定提取的精确时间点列表（秒，可选）',
             },
           },
         },
       );

  final NovelAiRepository _repository;
  final ConfigService _configService;
  final Future<String> Function()? _resolveWorkspaceRoot;
  final WorkspaceShellExecutor? _shellExecutor;
  final AppConfig Function()? _getConfig;
  final WorkspaceMediaService _mediaService;

  static const int maxChatGifBytes = 24 * 1024 * 1024;
  static const int maxChatStaticBytes = 24 * 1024 * 1024;

  Future<String> _getRoot() async {
    final resolver = _resolveWorkspaceRoot;
    if (resolver != null) return resolver();
    final dir = await WorkspacePathGuard.resolveDefaultWorkspaceRoot();
    return dir.path;
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final caption = parseOptionalStringArg(args['caption'])?.trim();
    final mode =
        parseOptionalStringArg(args['mode'])?.trim().toLowerCase() ?? 'auto';
    final maxFrames = parseIntArg(args['max_frames'], 6).clamp(1, 16);
    final startSec = _parseOptionalDouble(args['start_sec']);
    final endSec = _parseOptionalDouble(args['end_sec']);
    final timestamps = _parseDoubleList(args['timestamps']);

    final workspacePaths = <String>[];
    final singlePath = parseOptionalStringArg(args['path'])?.trim();
    if (singlePath != null && singlePath.isNotEmpty) {
      workspacePaths.add(singlePath);
    }
    final rawPaths = args['paths'];
    if (rawPaths is List<Object?>) {
      for (final item in rawPaths) {
        if (item is String && item.trim().isNotEmpty) {
          workspacePaths.add(item.trim());
        }
      }
    }

    if (workspacePaths.isNotEmpty) {
      if (workspacePaths.length > 4) {
        return ToolResult.error(
          toolCallId: toolCallId,
          toolName: name,
          content: '错误：单次最多发送 4 个工作区媒体文件。',
        );
      }
      return _sendFromWorkspace(
        toolCallId: toolCallId,
        relativePaths: workspacePaths,
        caption: caption,
        mode: mode,
        maxFrames: maxFrames,
        startSec: startSec,
        endSec: endSec,
        timestamps: timestamps,
      );
    }

    if (args.containsKey('image_index') || args.containsKey('image_path')) {
      return _sendFromCanvas(
        toolCallId: toolCallId,
        args: args,
        caption: caption,
      );
    }

    return ToolResult.error(
      toolCallId: toolCallId,
      toolName: name,
      content: '错误：请提供工作区路径（path / paths）或画板索引（image_index / image_path）。',
    );
  }

  Future<ToolResult> _sendFromWorkspace({
    required String toolCallId,
    required List<String> relativePaths,
    String? caption,
    required String mode,
    required int maxFrames,
    double? startSec,
    double? endSec,
    List<double>? timestamps,
  }) async {
    try {
      final root = await _getRoot();
      final images = <AgentMessageImage>[];
      final summaryLines = <String>[];
      final androidDistro =
          _getConfig?.call().androidLinuxDistro ?? AndroidLinuxDistro.ubuntu;

      for (final rel in relativePaths) {
        final fullPath = WorkspacePathGuard.resolveContainedPath(
          workspaceRoot: root,
          relativePath: rel,
        );
        final file = File(fullPath);
        if (!await file.exists()) {
          return ToolResult.error(
            toolCallId: toolCallId,
            toolName: name,
            content: '错误：工作区文件不存在：$rel',
          );
        }

        final displayRel = WorkspacePathGuard.toRelativeDisplayPath(
          root,
          fullPath,
        );
        final fileName = p.basename(fullPath);
        final isVideo = WorkspaceMediaService.isVideoPath(fullPath);

        if (isVideo) {
          if (mode == 'auto' || mode == 'video') {
            final stat = await file.stat();
            if (stat.size <= 0) {
              return ToolResult.error(
                toolCallId: toolCallId,
                toolName: name,
                content: '错误：视频文件为空：$displayRel',
              );
            }
            Uint8List coverBytes;
            String coverMime = 'image/jpeg';
            var dimText = '';
            var durText = '';
            try {
              final inspected = await _mediaService.inspectMediaFile(
                filePath: fullPath,
                workspaceRoot: root,
                maxFrames: 1,
                startSec: startSec,
                endSec: endSec,
                timestamps: timestamps,
                shellExecutor: _shellExecutor,
                androidDistro: androidDistro,
              );
              if (inspected.width > 0 && inspected.height > 0) {
                dimText = '${inspected.width}x${inspected.height}';
              }
              if (inspected.durationSec > 0) {
                durText = '${inspected.durationSec.toStringAsFixed(1)}s';
              }
              if (inspected.frames.isNotEmpty) {
                coverBytes = inspected.frames.first.bytes;
                coverMime = inspected.frames.first.mimeType;
              } else {
                coverBytes = _buildVideoPlaceholderCoverPng();
                coverMime = 'image/png';
              }
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'SendChatImageTool',
                operation: 'extractVideoCover',
                error: error,
                stackTrace: stackTrace,
              );
              coverBytes = _buildVideoPlaceholderCoverPng();
              coverMime = 'image/png';
            }

            final sizeLabel = _formatFileSize(stat.size);
            final metaParts = <String>[
              if (dimText.isNotEmpty) dimText,
              if (durText.isNotEmpty) durText,
              sizeLabel,
            ];
            final defaultCaption = '$fileName (${metaParts.join(', ')})';
            images.add(
              await AgentMessageImage.fromBytesAsync(
                bytes: coverBytes,
                mimeType: coverMime,
                fileName: fileName,
                caption: caption ?? defaultCaption,
                mediaKind: 'video',
                sourceFilePath: fullPath,
              ),
            );
            summaryLines.add(
              '• 视频 $displayRel (${metaParts.join(', ')}) → 已作为可播放/可下载视频发送到聊天区',
            );
            continue;
          }

          final inspected = await _mediaService.inspectMediaFile(
            filePath: fullPath,
            workspaceRoot: root,
            maxFrames: mode == 'frames' ? maxFrames.clamp(1, 4) : maxFrames,
            startSec: startSec,
            endSec: endSec,
            timestamps: timestamps,
            shellExecutor: _shellExecutor,
            androidDistro: androidDistro,
          );
          final durText = inspected.durationSec > 0
              ? '${inspected.durationSec.toStringAsFixed(1)}s'
              : '未知时长';
          final dimText = inspected.width > 0 && inspected.height > 0
              ? '${inspected.width}x${inspected.height}'
              : '未知尺寸';
          final defaultCaption =
              '$fileName ($dimText, $durText, ${inspected.frames.length} 帧)';

          if (mode == 'frames') {
            for (final frame in inspected.frames.take(4)) {
              images.add(
                await AgentMessageImage.fromBytesAsync(
                  bytes: frame.bytes,
                  mimeType: frame.mimeType,
                  fileName: fileName,
                  caption: caption ?? '$fileName · ${frame.label}',
                  mediaKind: 'video_storyboard',
                  sourceFilePath: fullPath,
                ),
              );
            }
          } else {
            final board = inspected.storyboard;
            if (board == null || board.bytes.isEmpty) {
              return ToolResult.error(
                toolCallId: toolCallId,
                toolName: name,
                content: '错误：未能生成视频分帧拼图：$displayRel',
              );
            }
            images.add(
              await AgentMessageImage.fromBytesAsync(
                bytes: board.bytes,
                mimeType: board.mimeType,
                fileName: fileName,
                caption: caption ?? defaultCaption,
                mediaKind: 'video_storyboard',
                sourceFilePath: fullPath,
              ),
            );
          }
          summaryLines.add(
            '• 视频 $displayRel ($dimText, $durText) → 已发送 ${mode == 'frames' ? '${inspected.frames.take(4).length} 张单帧' : '分帧拼图 (${inspected.frames.length} 帧)'} 到聊天区',
          );
          continue;
        }

        final stat = await file.stat();
        if (stat.size <= 0) {
          return ToolResult.error(
            toolCallId: toolCallId,
            toolName: name,
            content: '错误：文件为空：$displayRel',
          );
        }
        if (stat.size > maxChatStaticBytes) {
          return ToolResult.error(
            toolCallId: toolCallId,
            toolName: name,
            content: '错误：媒体文件过大（超过 24 MB），请先压缩后再发送到聊天区：$displayRel',
          );
        }

        final bytes = await file.readAsBytes();
        final mime = detectSupportedImageMimeType(bytes, allowBmp: true);
        if (mime == null) {
          return ToolResult.error(
            toolCallId: toolCallId,
            toolName: name,
            content:
                '错误："$displayRel" 不是受支持的图片/动图/视频格式（支持 PNG/JPG/WebP/BMP/GIF/MP4/MOV/WebM/MKV/AVI）。',
          );
        }

        if (mime == 'image/gif' && (mode == 'storyboard' || mode == 'frames')) {
          final inspected = await _mediaService.inspectImageOrGifBytes(
            bytes: bytes,
            fileName: fileName,
            maxFrames: mode == 'frames' ? maxFrames.clamp(1, 4) : maxFrames,
            startSec: startSec,
            endSec: endSec,
            timestamps: timestamps,
          );
          if (inspected.kind == WorkspaceMediaKind.gif) {
            final durText = inspected.durationSec > 0
                ? '${inspected.durationSec.toStringAsFixed(1)}s'
                : '';
            if (mode == 'frames') {
              for (final frame in inspected.frames.take(4)) {
                images.add(
                  await AgentMessageImage.fromBytesAsync(
                    bytes: frame.bytes,
                    mimeType: frame.mimeType,
                    fileName: fileName,
                    caption: caption ?? '$fileName · ${frame.label}',
                    mediaKind: 'gif',
                    sourceFilePath: fullPath,
                  ),
                );
              }
            } else if (inspected.storyboard != null) {
              images.add(
                await AgentMessageImage.fromBytesAsync(
                  bytes: inspected.storyboard!.bytes,
                  mimeType: inspected.storyboard!.mimeType,
                  fileName: fileName,
                  caption:
                      caption ??
                      '$fileName (${inspected.width}x${inspected.height}, '
                          '${inspected.totalFrames} 帧${durText.isNotEmpty ? ', $durText' : ''})',
                  mediaKind: 'gif',
                  sourceFilePath: fullPath,
                ),
              );
            }
            summaryLines.add(
              '• GIF $displayRel (${inspected.width}x${inspected.height}, ${inspected.totalFrames} 帧) → 已按 $mode 发送到聊天区',
            );
            continue;
          }
        }

        // GIF 默认保留原始动图字节，聊天区直接流畅播放；BMP 转 PNG 保证通用解码
        Uint8List outBytes = bytes;
        String outMime = mime;
        final mediaKind = mime == 'image/gif' ? 'gif' : 'image';
        if (mime == 'image/bmp') {
          final converted = await runIsolated(_encodeBmpToPngIsolate, bytes);
          if (converted == null || converted.isEmpty) {
            return ToolResult.error(
              toolCallId: toolCallId,
              toolName: name,
              content: '错误：无法解码 BMP 图片：$displayRel',
            );
          }
          outBytes = converted;
          outMime = 'image/png';
        } else if (mime == 'image/gif' &&
            bytes.lengthInBytes > maxChatGifBytes) {
          return ToolResult.error(
            toolCallId: toolCallId,
            toolName: name,
            content: '错误：GIF 动图超过 24 MB 上限，请先优化体积或使用 mode="storyboard" 发送分帧拼图。',
          );
        }

        final dims = parseImageHeaderDimensions(outBytes);
        images.add(
          await AgentMessageImage.fromBytesAsync(
            bytes: outBytes,
            mimeType: outMime,
            fileName: fileName,
            caption: caption,
            mediaKind: mediaKind,
            sourceFilePath: fullPath,
          ),
        );
        final dimLabel = dims != null ? '${dims.width}x${dims.height}, ' : '';
        summaryLines.add(
          '• $displayRel ($outMime, $dimLabel${(outBytes.lengthInBytes / 1024).toStringAsFixed(1)} KB) → 已发送到聊天区',
        );
      }

      if (images.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          toolName: name,
          content: '错误：没有可发送到聊天区的有效媒体文件。',
        );
      }

      return ToolResult(
        toolCallId: toolCallId,
        toolName: name,
        content: '已发送 ${images.length} 项媒体到聊天区：\n${summaryLines.join('\n')}',
        images: images,
        displayInChat: true,
        sendImageToLlm: false,
      );
    } catch (e) {
      return ToolResult.error(
        toolCallId: toolCallId,
        toolName: name,
        content: '发送图片到聊天区失败: $e',
      );
    }
  }

  Future<ToolResult> _sendFromCanvas({
    required String toolCallId,
    required Map<String, dynamic> args,
    String? caption,
  }) async {
    try {
      final config = await _configService.loadConfig();
      final resolved = await resolveToolTargetImage(
        toolCallId: toolCallId,
        args: args,
        allowedRoots: [config.saveDirectory],
        history: _repository.history,
        missingTargetMessage: '错误：画板当前没有可发送的图片。',
        failOnMissingPath: true,
      );
      if (resolved.error != null) return resolved.error!;
      final target = resolved.image!;
      final bytes = await _repository.loadHistoryImageBytes(target);
      if (bytes == null || bytes.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          toolName: name,
          content: '错误：无法读取目标画板图片数据。',
        );
      }

      final mime = sniffImageMimeType(bytes);
      final mediaKind = mime == 'image/gif' ? 'gif' : 'image';
      final image = await AgentMessageImage.fromBytesAsync(
        bytes: bytes,
        mimeType: mime,
        fileName: target.displayFilePath != null
            ? p.basename(target.displayFilePath!)
            : null,
        caption: caption,
        mediaKind: mediaKind,
      );
      final dims = parseImageHeaderDimensions(bytes);
      final dimLabel = dims != null
          ? '${dims.width}x${dims.height}'
          : '${target.params.width}x${target.params.height}';

      return ToolResult(
        toolCallId: toolCallId,
        toolName: name,
        content: '已将画板图片 ($dimLabel, $mime) 直接发送到聊天区。',
        images: [image],
        displayInChat: true,
        sendImageToLlm: false,
      );
    } catch (e) {
      return ToolResult.error(
        toolCallId: toolCallId,
        toolName: name,
        content: '发送画板图片到聊天区失败: $e',
      );
    }
  }
}

Uint8List _buildVideoPlaceholderCoverPng() {
  final canvas = img.Image(width: 640, height: 360, numChannels: 3);
  img.fill(canvas, color: img.ColorRgb8(24, 26, 32));
  return Uint8List.fromList(img.encodePng(canvas));
}

String _formatFileSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

Uint8List? _encodeBmpToPngIsolate(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodePng(decoded));
}

double? _parseOptionalDouble(Object? raw) => switch (raw) {
  final double d when d.isFinite => d,
  final int i => i.toDouble(),
  final String s => double.tryParse(s.trim()),
  _ => null,
};

List<double>? _parseDoubleList(Object? raw) {
  if (raw is! List<Object?> || raw.isEmpty) return null;
  final result = <double>[];
  for (final item in raw) {
    final v = _parseOptionalDouble(item);
    if (v != null && v.isFinite && v >= 0) {
      result.add(v);
    }
  }
  return result.isEmpty ? null : result;
}
