import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:path/path.dart' as p;

/// 会话外置附件垃圾回收与临时文件清理协作者
abstract final class SessionAttachmentGc {
  static const String attachmentsDirName = 'attachments';

  static final RegExp _attachmentRefPattern = RegExp(
    r'"attachment"\s*:\s*"([^"\\/]+)"',
  );

  /// 校验并返回合法的外置附件绝对路径（单段文件名防路径穿越）
  static String? resolveAttachmentPath(
    String? attachmentName,
    String? baseDirPath,
  ) {
    if (attachmentName == null ||
        attachmentName.isEmpty ||
        baseDirPath == null ||
        baseDirPath.isEmpty) {
      return null;
    }
    if (p.basename(attachmentName) != attachmentName) return null;
    final fullPath = p.join(baseDirPath, attachmentsDirName, attachmentName);
    return File(fullPath).existsSync() ? fullPath : null;
  }

  /// 检查 `attachments/` 目录是否存在至少一个文件
  static bool hasAttachmentFiles(String baseDirPath) {
    final attDir = Directory(p.join(baseDirPath, attachmentsDirName));
    if (!attDir.existsSync()) return false;
    try {
      for (final entity in attDir.listSync(followLinks: false)) {
        if (entity is File) return true;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionAttachmentGc',
        operation: 'hasAttachmentFiles',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return false;
  }

  /// 扫描会话目录中所有现存 `.jsonl` 引用的附件名，删除 `attachments/` 下的孤儿文件。
  /// 若任意 `.jsonl` 读取失败则保守放弃本次清理，防止误删仍在使用的附件。
  static int pruneOrphanedAttachmentsInDir(String baseDirPath) {
    final attDir = Directory(p.join(baseDirPath, attachmentsDirName));
    if (!attDir.existsSync()) return 0;

    final attachmentFiles = <File>[];
    try {
      for (final entity in attDir.listSync(followLinks: false)) {
        if (entity is File && !entity.path.endsWith('.tmp')) {
          attachmentFiles.add(entity);
        }
      }
    } catch (_) {
      return 0;
    }
    if (attachmentFiles.isEmpty) return 0;

    final referenced = <String>{};
    try {
      final dir = Directory(baseDirPath);
      if (!dir.existsSync()) return 0;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
        final content = entity.readAsStringSync();
        if (!content.contains('"attachment"')) continue;
        for (final match in _attachmentRefPattern.allMatches(content)) {
          final name = match.group(1);
          if (name != null && name.isNotEmpty) {
            referenced.add(name);
          }
        }
      }
    } catch (_) {
      return 0;
    }

    var removed = 0;
    for (final file in attachmentFiles) {
      final name = p.basename(file.path);
      if (referenced.contains(name)) continue;
      try {
        file.deleteSync();
        removed++;
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'SessionAttachmentGc',
          operation: 'deleteOrphanedAttachment',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return removed;
  }

  /// 清理会话目录及 `attachments/` 中历史异常中断残留的 `.tmp` 临时文件
  static Future<int> cleanupStaleTempFiles(
    Directory baseDir, {
    Duration minAge = const Duration(minutes: 5),
  }) async {
    if (!baseDir.existsSync()) return 0;
    final cutoff = DateTime.now().subtract(minAge);
    var removed = 0;
    try {
      for (final targetDir in [
        baseDir,
        Directory(p.join(baseDir.path, attachmentsDirName)),
      ]) {
        if (!await targetDir.exists()) continue;
        await for (final entity in targetDir.list(followLinks: false)) {
          if (entity is! File) continue;
          if (!entity.path.endsWith('.tmp')) continue;
          try {
            final stat = await entity.stat();
            if (minAge > Duration.zero && stat.modified.isAfter(cutoff)) {
              continue;
            }
            await entity.delete();
            removed++;
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'SessionAttachmentGc',
              operation: 'deleteStaleTempFile',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionAttachmentGc',
        operation: 'cleanupStaleTempFiles',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return removed;
  }

  /// 后台 Isolate 单次目录扫描批量删除指定会话及其附属 sidecar 文件
  static ({List<String> deletedPaths, bool hasAttachments}) deleteSessionsInDir(
    ({String directory, List<String> sessionIds}) task,
  ) {
    final dir = Directory(task.directory);
    if (!dir.existsSync()) {
      return (deletedPaths: const [], hasAttachments: false);
    }
    final targetIds = task.sessionIds.toSet();
    final deletedPaths = <String>[];

    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.jsonl')) continue;
        final id = extractSessionIdFromFile(entity);
        if (id == null || !targetIds.contains(id)) continue;
        try {
          entity.deleteSync();
          deletedPaths.add(entity.path);
          for (final suffix in [
            '.context.json',
            '.context.json.tmp',
            '.sync.tmp',
          ]) {
            final sidecar = File('${entity.path}$suffix');
            if (sidecar.existsSync()) {
              try {
                sidecar.deleteSync();
              } catch (error, stackTrace) {
                DiagnosticLogger.logError(
                  scope: 'SessionAttachmentGc',
                  operation: 'deleteSessionSidecar',
                  error: error,
                  stackTrace: stackTrace,
                );
              }
            }
          }
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'SessionAttachmentGc',
            operation: 'deleteSessionFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'SessionAttachmentGc',
        operation: 'deleteSessionsInDir',
        error: error,
        stackTrace: stackTrace,
      );
    }

    return (
      deletedPaths: deletedPaths,
      hasAttachments:
          deletedPaths.isNotEmpty && hasAttachmentFiles(task.directory),
    );
  }

  /// 从会话文件名或首行 session 头提取 sessionId
  static String? extractSessionIdFromFile(
    File file, {
    String logScope = 'SessionAttachmentGc',
  }) {
    final base = p.basenameWithoutExtension(file.path);
    if (base.contains('_')) {
      return base.substring(base.indexOf('_') + 1);
    }
    try {
      final line = file.readAsLinesSync().firstOrNull;
      if (line != null) {
        final header = jsonDecode(line) as Map<String, dynamic>;
        return header['id'] as String?;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: logScope,
        operation: 'extractSessionIdFromFile',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }
}
