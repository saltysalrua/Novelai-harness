import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/context_export_formatter.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/watermark_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
import 'package:path/path.dart' as p;

/// 内存态图文资产 ZIP 打包产物（供工作区落盘或系统另存为对话框共用）。
class SessionAssetZipPayload {
  final Uint8List zipBytes;
  final int messageCount;
  final int chatImageCount;
  final int canvasImageCount;
  final List<String> entryPaths;

  const SessionAssetZipPayload({
    required this.zipBytes,
    required this.messageCount,
    required this.chatImageCount,
    required this.canvasImageCount,
    required this.entryPaths,
  });
}

/// 会话上下文导出与图文资产 ZIP 打包服务。
///
/// 职责边界：
/// - 所有工作区落盘路径统一经 [WorkspacePathGuard.resolveContainedPath] 校验防越界；
/// - 画板图片导出严格遵循项目统一管道：
///   可见水印合成 -> 元数据脱敏/嵌入 -> DCT 盲水印嵌入。
abstract final class SessionExportService {
  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  /// 将选定消息编码为 UTF-8 字节（Markdown 或 JSON）。
  static Uint8List buildContextBytes({
    required List<AgentMessage> messages,
    ContextExportFormat format = ContextExportFormat.markdown,
    bool includeThoughts = false,
    bool includeToolCalls = true,
    String? title,
    DateTime? exportedAt,
  }) {
    final text = switch (format) {
      ContextExportFormat.markdown => ContextExportFormatter.formatMarkdown(
        messages,
        includeThoughts: includeThoughts,
        includeToolCalls: includeToolCalls,
        title: title,
        exportedAt: exportedAt,
      ),
      ContextExportFormat.json => ContextExportFormatter.formatJson(
        messages,
        includeThoughts: includeThoughts,
        includeToolCalls: includeToolCalls,
        title: title,
        exportedAt: exportedAt,
      ),
    };
    return Uint8List.fromList(utf8.encode(text));
  }

  /// 生成默认导出文件名（不含目录前缀）。
  static String defaultContextFileName(
    ContextExportFormat format, {
    DateTime? now,
  }) =>
      'context_${_formatTimestamp(now ?? DateTime.now())}.${format.extension}';

  /// 生成默认资产打包 ZIP 文件名（不含目录前缀）。
  static String defaultBundleFileName({DateTime? now}) =>
      'session_bundle_${_formatTimestamp(now ?? DateTime.now())}.zip';

  /// 将选定上下文安全写入工作区文件。
  static Future<ContextExportResult> saveContextToWorkspace({
    required String workspaceRoot,
    required ContextExportRequest request,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final relPath = _normalizeRelativePath(
      rawPath: request.relativePath,
      defaultRelativePath:
          'context_exports/${defaultContextFileName(request.format, now: ts)}',
      requiredExtension: request.format.extension,
      enforceExtension: false,
    );
    final absPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relPath,
    );
    final bytes = buildContextBytes(
      messages: request.messages,
      format: request.format,
      includeThoughts: request.includeThoughts,
      includeToolCalls: request.includeToolCalls,
      title: request.title,
      exportedAt: ts,
    );

    final outFile = File(absPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(bytes, flush: true);

    return ContextExportResult(
      relativePath: relPath,
      messageCount: request.messages.length,
      byteLength: bytes.length,
    );
  }

  /// 构建包含 `conversation.md`、`images/` 与 `manifest.json` 的 ZIP 归档字节。
  static Future<SessionAssetZipPayload> buildAssetBundleZip({
    required List<AgentMessage> messages,
    required bool includeContext,
    required bool includeChatImages,
    required List<NaiGeneratedImage> canvasImages,
    required AppConfig config,
    required Future<Uint8List?> Function(NaiGeneratedImage image)
    loadCanvasBytes,
    bool includeThoughts = false,
    bool includeToolCalls = true,
    String? title,
    DateTime? exportedAt,
  }) async {
    final ts = exportedAt ?? DateTime.now();
    final archive = Archive();
    final entryPaths = <String>[];
    final usedNames = <String>{};
    final messageImagePaths = <String, List<String>>{};
    final chatManifestEntries = <Map<String, dynamic>>[];
    final canvasManifestEntries = <Map<String, dynamic>>[];

    var chatImageCount = 0;
    if (includeChatImages && messages.isNotEmpty) {
      final chatImages = ContextExportFormatter.collectChatImages(messages);
      for (final entry in chatImages) {
        final bytes = await _loadChatImageBytes(entry.image);
        if (bytes == null || bytes.isEmpty) continue;

        chatImageCount++;
        final ext = _resolveMediaExtension(
          mimeType: entry.image.mimeType,
          fileName: entry.image.fileName ?? entry.image.filePath,
        );
        final stem = _sanitizeFileStem(
          entry.image.fileName != null
              ? p.basenameWithoutExtension(entry.image.fileName!)
              : (entry.isUserAttachment ? 'user' : 'chat'),
          fallback: entry.isUserAttachment ? 'user' : 'chat',
        );
        final seq = chatImageCount.toString().padLeft(2, '0');
        final zipPath = _uniqueArchivePath(
          usedNames,
          'images/chat_${seq}_$stem.$ext',
        );

        final file = ArchiveFile(zipPath, bytes.length, bytes)
          ..compress = false;
        archive.addFile(file);
        entryPaths.add(zipPath);
        messageImagePaths
            .putIfAbsent(entry.message.id, () => <String>[])
            .add(zipPath);

        chatManifestEntries.add({
          'path': zipPath,
          'source': entry.isUserAttachment
              ? 'user_attachment'
              : 'chat_tool_media',
          'messageId': entry.message.id,
          'mimeType': entry.image.mimeType,
          if (entry.image.fileName != null && entry.image.fileName!.isNotEmpty)
            'fileName': entry.image.fileName,
          if (entry.image.caption != null && entry.image.caption!.isNotEmpty)
            'caption': entry.image.caption,
          'bytes': bytes.length,
        });
      }
    }

    var canvasImageCount = 0;
    for (final image in canvasImages) {
      final rawBytes = await loadCanvasBytes(image) ?? image.bytes;
      if (rawBytes.isEmpty) continue;

      final exportedBytes = await _processCanvasExportImage(
        image: image,
        rawBytes: rawBytes,
        config: config,
      );
      if (exportedBytes.isEmpty) continue;

      canvasImageCount++;
      final seq = canvasImageCount.toString().padLeft(2, '0');
      final shortId = _sanitizeFileStem(
        image.id.length > 8 ? image.id.substring(0, 8) : image.id,
        fallback: 'img',
      );
      final seedPart = image.seed >= 0 ? '${image.seed}_' : '';
      final zipPath = _uniqueArchivePath(
        usedNames,
        'images/canvas_${seq}_$seedPart$shortId.png',
      );

      final file = ArchiveFile(zipPath, exportedBytes.length, exportedBytes)
        ..compress = false;
      archive.addFile(file);
      entryPaths.add(zipPath);

      canvasManifestEntries.add({
        'path': zipPath,
        'id': image.id,
        'seed': image.seed,
        'model': image.outputModel ?? image.params.model.id,
        'width': image.params.width,
        'height': image.params.height,
        'createdAt': image.createdAt.toIso8601String(),
        if (image.provenance != null) 'provenance': image.provenance!.name,
        if (!config.stripMetadata) ...{
          'prompt': image.params.prompt,
          'negativePrompt': image.params.negativePrompt,
        },
        'bytes': exportedBytes.length,
      });
    }

    final exportedMessageCount = (includeContext && messages.isNotEmpty)
        ? messages.length
        : 0;
    if (includeContext && messages.isNotEmpty) {
      final markdown = ContextExportFormatter.formatMarkdown(
        messages,
        includeThoughts: includeThoughts,
        includeToolCalls: includeToolCalls,
        messageImagePaths: messageImagePaths,
        title: title,
        exportedAt: ts,
      );
      final mdBytes = Uint8List.fromList(utf8.encode(markdown));
      const mdPath = 'conversation.md';
      archive.addFile(ArchiveFile(mdPath, mdBytes.length, mdBytes));
      entryPaths.insert(0, mdPath);
    }

    const manifestPath = 'manifest.json';
    final manifest = <String, dynamic>{
      'version': 1,
      'title': (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : 'Session Asset Bundle',
      'exportedAt': ts.toIso8601String(),
      'counts': {
        'messages': exportedMessageCount,
        'chatImages': chatImageCount,
        'canvasImages': canvasImageCount,
      },
      'chatImages': chatManifestEntries,
      'canvasImages': canvasManifestEntries,
      'entries': [...entryPaths, manifestPath],
    };
    final manifestBytes = Uint8List.fromList(
      utf8.encode('${_prettyJson.convert(manifest)}\n'),
    );
    archive.addFile(
      ArchiveFile(manifestPath, manifestBytes.length, manifestBytes),
    );
    entryPaths.add(manifestPath);

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('ZIP 归档编码失败');
    }

    return SessionAssetZipPayload(
      zipBytes: Uint8List.fromList(encoded),
      messageCount: exportedMessageCount,
      chatImageCount: chatImageCount,
      canvasImageCount: canvasImageCount,
      entryPaths: List<String>.unmodifiable(entryPaths),
    );
  }

  /// 将图文资产打包为 ZIP 并安全写入工作区。
  static Future<AssetBundleResult> saveAssetBundleToWorkspace({
    required String workspaceRoot,
    required AssetBundleRequest request,
    required List<NaiGeneratedImage> canvasImages,
    required AppConfig config,
    required Future<Uint8List?> Function(NaiGeneratedImage image)
    loadCanvasBytes,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final relPath = _normalizeRelativePath(
      rawPath: request.relativePath,
      defaultRelativePath: 'exports/${defaultBundleFileName(now: ts)}',
      requiredExtension: 'zip',
      enforceExtension: true,
    );
    final absPath = WorkspacePathGuard.resolveContainedPath(
      workspaceRoot: workspaceRoot,
      relativePath: relPath,
    );

    final payload = await buildAssetBundleZip(
      messages: request.messages,
      includeContext: request.includeContext,
      includeChatImages: request.includeChatImages,
      canvasImages: canvasImages,
      config: config,
      loadCanvasBytes: loadCanvasBytes,
      includeThoughts: request.includeThoughts,
      includeToolCalls: request.includeToolCalls,
      title: request.title,
      exportedAt: ts,
    );

    final outFile = File(absPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(payload.zipBytes, flush: true);

    return AssetBundleResult(
      relativePath: relPath,
      messageCount: payload.messageCount,
      chatImageCount: payload.chatImageCount,
      canvasImageCount: payload.canvasImageCount,
      byteLength: payload.zipBytes.length,
      entryPaths: payload.entryPaths,
    );
  }

  /// 与 [CanvasGalleryController.getExportImageBytes] 保持完全一致的画板导出管线：
  /// 可见水印合成 -> 元数据脱敏/嵌入 -> DCT 盲水印嵌入。
  static Future<Uint8List> _processCanvasExportImage({
    required NaiGeneratedImage image,
    required Uint8List rawBytes,
    required AppConfig config,
  }) async {
    final exported = await WatermarkService.processExportImage(
      rawBytes: rawBytes,
      stripMetadata: config.stripMetadata,
      enableWatermark: config.enableWatermark,
      watermarkConfig: config.watermarkConfig,
      watermarkBytes: config.watermarkConfig.imageBytes,
    );
    if (config.stripMetadata || !identical(exported, rawBytes)) {
      return exported;
    }
    if (image.isImportedReference) return rawBytes;
    return ImageMetadataService.embedNovelAiMetadata(
      pngBytes: rawBytes,
      params: image.params,
      seed: image.seed,
    );
  }

  static Future<Uint8List?> _loadChatImageBytes(AgentMessageImage image) async {
    try {
      final loaded = await image.loadBytes();
      if (loaded.isNotEmpty) return loaded;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionExportService',
        operation: 'loadChatImageBytes',
        error: error,
        stackTrace: stackTrace,
      );
    }
    final sourcePath = image.sourceFilePath?.trim();
    if (sourcePath != null && sourcePath.isNotEmpty) {
      try {
        final file = File(sourcePath);
        if (await file.exists()) {
          final raw = await file.readAsBytes();
          if (raw.isNotEmpty) return raw;
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'SessionExportService',
          operation: 'loadChatImageSourceFile',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return null;
  }

  static String _normalizeRelativePath({
    required String? rawPath,
    required String defaultRelativePath,
    required String requiredExtension,
    required bool enforceExtension,
  }) {
    final trimmed = rawPath?.trim().replaceAll('\\', '/');
    if (trimmed == null || trimmed.isEmpty) {
      return defaultRelativePath;
    }
    if (enforceExtension) {
      final suffix = '.$requiredExtension';
      return trimmed.toLowerCase().endsWith(suffix)
          ? trimmed
          : '$trimmed$suffix';
    }
    final ext = p.posix.extension(trimmed);
    if (ext.isEmpty) {
      return '$trimmed.$requiredExtension';
    }
    return trimmed;
  }

  static String _uniqueArchivePath(Set<String> used, String candidate) {
    if (used.add(candidate)) return candidate;
    final dir = p.posix.dirname(candidate);
    final stem = p.posix.basenameWithoutExtension(candidate);
    final ext = p.posix.extension(candidate);
    var suffix = 2;
    while (true) {
      final next = dir == '.'
          ? '${stem}_$suffix$ext'
          : '$dir/${stem}_$suffix$ext';
      if (used.add(next)) return next;
      suffix++;
    }
  }

  static String _resolveMediaExtension({
    required String mimeType,
    String? fileName,
  }) {
    final normalizedMime = mimeType.trim().toLowerCase();
    switch (normalizedMime) {
      case 'image/png':
        return 'png';
      case 'image/jpeg' || 'image/jpg':
        return 'jpg';
      case 'image/webp':
        return 'webp';
      case 'image/gif':
        return 'gif';
      default:
        if (fileName != null && fileName.trim().isNotEmpty) {
          final ext = p
              .extension(fileName.trim())
              .replaceFirst('.', '')
              .toLowerCase();
          if (ext.isNotEmpty && RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext)) {
            return ext;
          }
        }
        return 'png';
    }
  }

  static String _sanitizeFileStem(String raw, {required String fallback}) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-\u4e00-\u9fa5]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 36 ? cleaned.substring(0, 36) : cleaned;
  }

  static String _formatTimestamp(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$y$mo${d}_$h$mi$s';
  }
}
