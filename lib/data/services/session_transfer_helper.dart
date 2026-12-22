import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/image_binary_helpers.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/session_attachment_gc.dart';
import 'package:path/path.dart' as p;

/// 会话云同步导入/导出协作者（外置附件内联/哈希替换与安全路径写入）
abstract final class SessionTransferHelper {
  /// 合法会话 ID 仅允许单个安全文件名段（拒绝路径分隔符、`.`、`..` 及空串）。
  static final RegExp validSessionIdPattern = RegExp(r'^[a-zA-Z0-9._-]+$');

  static bool isValidSessionId(String sessionId) {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty ||
        trimmed != sessionId ||
        trimmed == '.' ||
        trimmed == '..' ||
        trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\')) {
      return false;
    }
    return validSessionIdPattern.hasMatch(trimmed);
  }

  /// Pi 风格文件名时间戳: 2026-08-29T15-40-19-709Z
  static String formatFileTimestamp(DateTime utc) {
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${utc.year}-${two(utc.month)}-${two(utc.day)}'
        'T${two(utc.hour)}-${two(utc.minute)}-${two(utc.second)}-${three(utc.millisecond)}Z';
  }

  /// 导出指定会话文件的原始 JSONL 与可选上下文检查点
  static Future<
    ({String fileName, String jsonl, String? contextJson, DateTime modifiedAt})?
  >
  exportSessionFile({
    required File file,
    required String baseDirPath,
    bool includeImages = true,
    List<SessionExternalAttachmentMeta>? externalAttachmentsOut,
    void Function()? onExportRead,
    void Function()? onAttachmentRead,
  }) async {
    if (!file.existsSync()) return null;
    final stat = await file.stat();
    final rawJsonl = await file.readAsString();
    onExportRead?.call();
    final jsonl = inlineExternalAttachmentsForExport(
      rawJsonl,
      baseDirPath,
      includeImages: includeImages,
      externalAttachmentsOut: externalAttachmentsOut,
      onAttachmentRead: onAttachmentRead,
    );
    final ctxFile = File('${file.path}.context.json');
    String? ctxJson;
    if (ctxFile.existsSync()) {
      try {
        ctxJson = await ctxFile.readAsString();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'SessionLogService',
          operation: 'readContextJsonForExport',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return (
      fileName: p.basename(file.path),
      jsonl: jsonl,
      contextJson: ctxJson,
      modifiedAt: stat.modified.toUtc(),
    );
  }

  /// 写入从云端同步下来的会话 JSONL 与上下文检查点（安全净化文件名并严格约束目录边界），
  /// 返回实际写入的会话文件路径。
  static Future<String> writeImportedSessionFiles({
    required Directory baseDir,
    required File? existingFile,
    required String sessionId,
    required String fileName,
    required String jsonlContent,
    String? contextJsonContent,
  }) async {
    final canonicalBase = p.canonicalize(baseDir.path);
    final normalizedFileName = fileName.replaceAll('\\', '/');
    final safeBase = p
        .basename(normalizedFileName)
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final candidateName =
        safeBase.endsWith('.jsonl') &&
            safeBase.contains(sessionId) &&
            !safeBase.contains('..')
        ? safeBase
        : '${formatFileTimestamp(DateTime.now().toUtc())}_$sessionId.jsonl';
    final resolvedName = p.basename(candidateName);
    final target = existingFile ?? File(p.join(canonicalBase, resolvedName));
    final canonicalTarget = p.canonicalize(target.path);
    if (!p.isWithin(canonicalBase, canonicalTarget)) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'Resolved session path escapes base directory.',
      );
    }

    final ctxFile = File('${target.path}.context.json');
    final canonicalCtx = p.canonicalize(ctxFile.path);
    if (!p.isWithin(canonicalBase, canonicalCtx)) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'Resolved session context path escapes base directory.',
      );
    }

    await AtomicFileWriter.writeString(target, jsonlContent);

    if (contextJsonContent != null && contextJsonContent.trim().isNotEmpty) {
      await AtomicFileWriter.writeString(ctxFile, contextJsonContent);
    } else if (ctxFile.existsSync()) {
      try {
        ctxFile.deleteSync();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'SessionTransferHelper',
          operation: 'deleteStaleContextSidecar',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return target.path;
  }

  /// 云同步导出时处理外置 attachment 引用：
  /// - [includeImages] 为 false 时直接替换为 `cloud_omitted_image://<mime>`，不读附件磁盘字节；
  /// - [externalAttachmentsOut] 非空时直接对原始文件字节求 SHA-256 并替换为
  ///   `cloud_blob_raw://<hash>/<mime>`，消除 Base64 编解码往返；
  /// - 其余情况保持兼容展开为标准 data Base64。
  static String inlineExternalAttachmentsForExport(
    String jsonl,
    String baseDirPath, {
    bool includeImages = true,
    List<SessionExternalAttachmentMeta>? externalAttachmentsOut,
    void Function()? onAttachmentRead,
    String omittedImagePrefix = 'cloud_omitted_image://',
    String rawBlobPrefix = 'cloud_blob_raw://',
  }) {
    return rewriteJsonlMessageImages(
      jsonl,
      linePreFilter: '"attachment"',
      logScope: 'SessionLogCodec',
      logOperation: 'inlineExternalAttachmentsForExport',
      onImagePart: (part, effectiveMime) {
        final att = part['attachment'] as String?;
        final path = SessionAttachmentGc.resolveAttachmentPath(
          att,
          baseDirPath,
        );
        if (path == null) return false;
        if (!includeImages) {
          part.remove('attachment');
          part['data'] = '$omittedImagePrefix$effectiveMime';
          return true;
        }
        final bytes = File(path).readAsBytesSync();
        onAttachmentRead?.call();
        if (bytes.isEmpty) return false;
        part.remove('attachment');
        if (externalAttachmentsOut != null) {
          final hash = sha256.convert(bytes).toString();
          final ext = imageExtensionFromMimeType(effectiveMime);
          externalAttachmentsOut.add((
            hash: hash,
            sizeBytes: bytes.length,
            filePath: path,
            ext: ext,
            mimeType: effectiveMime,
          ));
          part['data'] = '$rawBlobPrefix$hash/$effectiveMime';
        } else {
          part['data'] = base64Encode(bytes);
        }
        return true;
      },
    );
  }

  /// 遍历 JSONL 会话消息中的 `type == "image"` 内容块并按回调原位改写。
  static String rewriteJsonlMessageImages(
    String jsonl, {
    required String linePreFilter,
    required bool Function(Map<String, dynamic> part, String effectiveMime)
    onImagePart,
    required String logScope,
    required String logOperation,
  }) {
    if (!jsonl.contains(linePreFilter)) return jsonl;
    final lines = jsonl.split('\n');
    var changed = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.contains(linePreFilter)) continue;
      final trimmed = line.trim();
      if (trimmed.isEmpty || !trimmed.startsWith('{')) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, dynamic>) continue;
        final msg = decoded['message'];
        if (msg is! Map<String, dynamic>) continue;
        final content = msg['content'];
        if (content is! List) continue;
        var lineChanged = false;
        for (final part in content) {
          if (part is! Map<String, dynamic>) continue;
          if (part['type'] != 'image') continue;
          final mime = (part['mimeType'] as String?)?.trim();
          final effectiveMime = (mime != null && mime.isNotEmpty)
              ? mime
              : 'image/png';
          if (onImagePart(part, effectiveMime)) {
            lineChanged = true;
          }
        }
        if (lineChanged) {
          lines[i] = jsonEncode(decoded);
          changed = true;
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: logScope,
          operation: logOperation,
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return changed ? lines.join('\n') : jsonl;
  }
}
