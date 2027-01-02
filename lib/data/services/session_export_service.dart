import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/context_export_formatter.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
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

  /// 将选定上下文安全写入工作区文件（无覆盖独占占位，避免静默覆盖已有文件）。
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
    final exportableCount = ContextExportFormatter.filterExportableMessages(
      request.messages,
      includeToolCalls: request.includeToolCalls,
    ).length;
    final bytes = buildContextBytes(
      messages: request.messages,
      format: request.format,
      includeThoughts: request.includeThoughts,
      includeToolCalls: request.includeToolCalls,
      title: request.title,
      exportedAt: ts,
    );

    final actualRelPath = await _writeWorkspaceBytesExclusive(
      workspaceRoot: workspaceRoot,
      relativePath: relPath,
      bytes: bytes,
    );

    return ContextExportResult(
      relativePath: actualRelPath,
      messageCount: exportableCount,
      byteLength: bytes.length,
    );
  }

  /// 构建包含 `conversation.md`、`images/` 与 `manifest.json` 的 ZIP 归档字节（后台 Isolate 编码）。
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
    final zipEntries = <_ZipEntryPayload>[];
    final entryPaths = <String>[];
    final usedNames = <String>{};
    final messageImagePaths = <String, Map<int, String>>{};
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

        zipEntries.add(
          _ZipEntryPayload(
            path: zipPath,
            bytes: IsolateBytes(bytes),
            compress: false,
          ),
        );
        entryPaths.add(zipPath);
        messageImagePaths.putIfAbsent(
          entry.message.id,
          () => <int, String>{},
        )[entry.imageIndex] = zipPath;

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

      zipEntries.add(
        _ZipEntryPayload(
          path: zipPath,
          bytes: IsolateBytes(exportedBytes),
          compress: false,
        ),
      );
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

    final exportableMessages = (includeContext && messages.isNotEmpty)
        ? ContextExportFormatter.filterExportableMessages(
            messages,
            includeToolCalls: includeToolCalls,
          )
        : const <AgentMessage>[];
    final exportedMessageCount = exportableMessages.length;

    if (exportedMessageCount == 0 &&
        chatImageCount == 0 &&
        canvasImageCount == 0) {
      throw StateError('没有可打包的上下文或图片内容');
    }

    if (exportedMessageCount > 0) {
      final markdown = ContextExportFormatter.formatMarkdown(
        exportableMessages,
        includeThoughts: includeThoughts,
        includeToolCalls: includeToolCalls,
        messageImagePaths: messageImagePaths,
        title: title,
        exportedAt: ts,
      );
      final mdBytes = Uint8List.fromList(utf8.encode(markdown));
      const mdPath = 'conversation.md';
      zipEntries.insert(
        0,
        _ZipEntryPayload(
          path: mdPath,
          bytes: IsolateBytes(mdBytes),
          compress: true,
        ),
      );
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
    zipEntries.add(
      _ZipEntryPayload(
        path: manifestPath,
        bytes: IsolateBytes(manifestBytes),
        compress: true,
      ),
    );
    entryPaths.add(manifestPath);

    final zipBytes = await runIsolated(_encodeZipArchiveWorker, zipEntries);

    return SessionAssetZipPayload(
      zipBytes: zipBytes,
      messageCount: exportedMessageCount,
      chatImageCount: chatImageCount,
      canvasImageCount: canvasImageCount,
      entryPaths: List<String>.unmodifiable(entryPaths),
    );
  }

  /// 将图文资产打包为 ZIP 并安全写入工作区（无覆盖独占占位）。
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
    // 提前校验工作区路径安全性，越界路径无需先做耗时的图片与 ZIP 打包。
    WorkspacePathGuard.resolveContainedPath(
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

    final actualRelPath = await _writeWorkspaceBytesExclusive(
      workspaceRoot: workspaceRoot,
      relativePath: relPath,
      bytes: payload.zipBytes,
    );

    return AssetBundleResult(
      relativePath: actualRelPath,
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
    if (rawPath == null) return defaultRelativePath;
    final trimmed = rawPath.trim().replaceAll('\\', '/');
    if (trimmed.isEmpty) {
      return defaultRelativePath;
    }
    if (p.windows.isAbsolute(rawPath) ||
        p.posix.isAbsolute(trimmed) ||
        trimmed.startsWith('/')) {
      throw FormatException('禁止访问工作区外绝对路径: $rawPath');
    }
    if (trimmed.endsWith('/')) {
      throw FormatException('导出路径不能以斜杠结尾，请指定文件名: $rawPath');
    }
    final segments = trimmed.split('/');
    if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw FormatException('路径包含非法目录引用 (. 或 ..): $rawPath');
    }
    final normalized = segments.join('/');
    if (enforceExtension) {
      final suffix = '.$requiredExtension';
      return normalized.toLowerCase().endsWith(suffix)
          ? normalized
          : '$normalized$suffix';
    }
    final ext = p.posix.extension(normalized);
    if (ext.isEmpty) {
      return '$normalized.$requiredExtension';
    }
    return normalized;
  }

  /// 在工作区内执行无覆盖独占落盘：目标文件已存在时自动追加 `_2` / `_3` 序号，
  /// 防止模型或用户误覆盖工作区中已有文件。
  static Future<String> _writeWorkspaceBytesExclusive({
    required String workspaceRoot,
    required String relativePath,
    required Uint8List bytes,
  }) async {
    final dir = p.posix.dirname(relativePath);
    final stem = p.posix.basenameWithoutExtension(relativePath);
    final ext = p.posix.extension(relativePath);

    File? reservedFile;
    String? reservedRelPath;
    for (var index = 1; index <= 10000; index++) {
      final candidateName = index == 1 ? '$stem$ext' : '${stem}_$index$ext';
      final candidateRel = dir == '.' ? candidateName : '$dir/$candidateName';
      final absPath = WorkspacePathGuard.resolveContainedPath(
        workspaceRoot: workspaceRoot,
        relativePath: candidateRel,
      );
      final target = File(absPath);
      await target.parent.create(recursive: true);
      try {
        target.createSync(exclusive: true);
        reservedFile = target;
        reservedRelPath = candidateRel;
        break;
      } on FileSystemException {
        if (FileSystemEntity.typeSync(absPath, followLinks: false) ==
            FileSystemEntityType.notFound) {
          rethrow;
        }
      }
    }

    if (reservedFile == null || reservedRelPath == null) {
      throw FileSystemException('无法为导出文件分配唯一文件名', relativePath);
    }

    try {
      await reservedFile.writeAsBytes(bytes, flush: true);
      return reservedRelPath;
    } catch (_) {
      try {
        await reservedFile.delete();
      } on FileSystemException catch (cleanupError, cleanupStack) {
        DiagnosticLogger.logError(
          scope: 'SessionExportService',
          operation: 'cleanupFailedExportFile',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
      rethrow;
    }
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

class _ZipEntryPayload {
  final String path;
  final IsolateBytes bytes;
  final bool compress;

  const _ZipEntryPayload({
    required this.path,
    required this.bytes,
    required this.compress,
  });
}

Uint8List _encodeZipArchiveWorker(List<_ZipEntryPayload> entries) {
  final archive = Archive();
  for (final entry in entries) {
    final raw = entry.bytes.materialize();
    final file = ArchiveFile(entry.path, raw.length, raw)
      ..compress = entry.compress;
    archive.addFile(file);
  }
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('ZIP 归档编码失败');
  }
  return encoded is Uint8List ? encoded : Uint8List.fromList(encoded);
}
