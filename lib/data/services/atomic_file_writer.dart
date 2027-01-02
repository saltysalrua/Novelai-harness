import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';

/// 统一原子落盘工具：使用进程 + 递增序号唯一临时文件，
/// `flush: true` 写完后直接原子 `rename` 覆盖目标，失败自动清理残留 `.tmp`。
///
/// 避免多个并发写入者共享固定 `.tmp` 文件名在 Windows 上触发文件占用冲突，
/// 杜绝进程异常退出产生半截损坏文件或滞留孤儿 `.tmp`。
abstract final class AtomicFileWriter {
  static int _seq = 0;

  static File _nextTempFile(File target) =>
      File('${target.path}.$pid.${++_seq}.tmp');

  /// 异步原子写入 UTF-8 文本
  static Future<void> writeString(File target, String content) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = _nextTempFile(target);
    try {
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(target.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (cleanupError, cleanupStack) {
        DiagnosticLogger.logError(
          scope: 'AtomicFileWriter',
          operation: 'writeString.cleanupTempFile',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
      rethrow;
    }
  }

  /// 异步原子写入二进制字节
  static Future<void> writeBytes(
    File target,
    List<int> bytes, {
    bool flush = true,
  }) async {
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = _nextTempFile(target);
    try {
      await tmp.writeAsBytes(bytes, flush: flush);
      await tmp.rename(target.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (cleanupError, cleanupStack) {
        DiagnosticLogger.logError(
          scope: 'AtomicFileWriter',
          operation: 'writeBytes.cleanupTempFile',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
      rethrow;
    }
  }

  /// 同步原子写入 UTF-8 文本（仅限后台 Isolate 或同步测试辅助路径使用）
  static void writeStringSync(File target, String content) {
    final parent = target.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }
    final tmp = _nextTempFile(target);
    try {
      tmp.writeAsStringSync(content, flush: true);
      tmp.renameSync(target.path);
    } catch (_) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (cleanupError, cleanupStack) {
        DiagnosticLogger.logError(
          scope: 'AtomicFileWriter',
          operation: 'writeStringSync.cleanupTempFile',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
      rethrow;
    }
  }

  /// 同步原子写入二进制字节（仅限后台 Isolate 或同步兼容路径使用）
  static void writeBytesSync(File target, List<int> bytes) {
    final parent = target.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }
    final tmp = _nextTempFile(target);
    try {
      tmp.writeAsBytesSync(bytes, flush: true);
      tmp.renameSync(target.path);
    } catch (_) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (cleanupError, cleanupStack) {
        DiagnosticLogger.logError(
          scope: 'AtomicFileWriter',
          operation: 'writeBytesSync.cleanupTempFile',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
      rethrow;
    }
  }
}
