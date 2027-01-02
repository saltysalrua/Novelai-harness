import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:path/path.dart' as p;

/// 可丢弃的 ≤240px 缩略图缓存，版本由原图路径、大小与修改时间决定。
/// 原图解码/降采样使用引擎 IO 线程；不再用 Dart 全尺寸 PNG 解码器重建历史。
abstract final class ImageThumbnailService {
  static const maxSide = 240;

  /// 目录级前缀索引：normalizedCacheDir -> (sourceHashPrefix -> cachedPngFileNames)
  static final Map<String, Map<String, Set<String>>> _dirIndex = {};
  static final Map<String, Future<Map<String, Set<String>>>>
  _pendingIndexLoads = {};
  static final Set<String> _createdDirs = {};

  /// 测试可观测计数：目录全量列举次数（仅在启用 assert 的调试/测试环境下递增，Release 构建零开销）
  @visibleForTesting
  static int debugDirectoryListCount = 0;

  @visibleForTesting
  static void clearIndexForTesting() {
    _dirIndex.clear();
    _pendingIndexLoads.clear();
    _createdDirs.clear();
    debugDirectoryListCount = 0;
  }

  static String _normalizeDir(String cacheDirectory) =>
      p.normalize(p.absolute(cacheDirectory));

  static Future<Map<String, Set<String>>> _ensureIndex(String cacheDirectory) {
    final dirKey = _normalizeDir(cacheDirectory);
    final existing = _dirIndex[dirKey];
    if (existing != null) return Future.value(existing);
    final pending = _pendingIndexLoads[dirKey];
    if (pending != null) return pending;

    final future = _scanDirectoryIndex(cacheDirectory, dirKey).whenComplete(() {
      unawaited(_pendingIndexLoads.remove(dirKey));
    });
    _pendingIndexLoads[dirKey] = future;
    return future;
  }

  static Future<Map<String, Set<String>>> _scanDirectoryIndex(
    String cacheDirectory,
    String dirKey,
  ) async {
    final index = <String, Set<String>>{};
    final dir = Directory(cacheDirectory);
    try {
      if (await dir.exists()) {
        _createdDirs.add(dirKey);
        assert(() {
          debugDirectoryListCount++;
          return true;
        }());
        await for (final entry in dir.list()) {
          if (entry is! File) continue;
          final base = p.basename(entry.path);
          if (!base.endsWith('.png')) continue;
          final sep = base.indexOf('_');
          if (sep <= 0) continue;
          final prefix = base.substring(0, sep);
          (index[prefix] ??= <String>{}).add(base);
        }
      }
    } on FileSystemException catch (error, stackTrace) {
      // 目录不可读或尚未创建时视为空索引，写入时按需创建
      DiagnosticLogger.logError(
        scope: 'ImageThumbnailService',
        operation: 'scanDirectoryIndex',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _dirIndex[dirKey] = index;
    return index;
  }

  static Future<Uint8List?> fromBytes(Uint8List bytes) async {
    if (bytes.isEmpty) return null;
    ui.Codec? codec;
    try {
      // 注：ui.instantiateImageCodecWithSize 内部通过 ImageDescriptor.encoded 接管并自动释放 ImmutableBuffer，
      // 二次调用 buffer.dispose() 会触发 dart:ui 断言异常。
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final scale = maxSide / (width > height ? width : height);
          return ui.TargetImageSize(
            width: scale >= 1
                ? width
                : (width * scale).round().clamp(1, maxSide),
            height: scale >= 1
                ? height
                : (height * scale).round().clamp(1, maxSide),
          );
        },
      );
      final frame = await codec.getNextFrame();
      try {
        final data = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        frame.image.dispose();
      }
    } catch (_) {
      return null;
    } finally {
      codec?.dispose();
    }
  }

  static String _prefix(String sourcePath) => sha256
      .convert(utf8.encode(p.normalize(p.absolute(sourcePath))))
      .toString();

  static Future<Uint8List?> load({
    required String sourcePath,
    required String cacheDirectory,
    Uint8List? sourceBytes,
  }) async {
    try {
      final stat = await File(sourcePath).stat();
      if (stat.type != FileSystemEntityType.file) return null;
      final dirKey = _normalizeDir(cacheDirectory);
      final index = await _ensureIndex(cacheDirectory);
      final prefix = _prefix(sourcePath);
      final name =
          '${prefix}_${stat.size}_${stat.modified.microsecondsSinceEpoch}.png';
      final cache = File(p.join(cacheDirectory, name));
      if (await cache.exists()) {
        final bytes = await cache.readAsBytes();
        if (_validThumbnail(bytes)) {
          (index[prefix] ??= <String>{}).add(name);
          return bytes;
        }
      }
      final thumb = await fromBytes(
        sourceBytes ?? await File(sourcePath).readAsBytes(),
      );
      if (thumb == null) return null;
      try {
        if (!_createdDirs.contains(dirKey)) {
          await Directory(cacheDirectory).create(recursive: true);
          _createdDirs.add(dirKey);
        }
        // 独占创建，不覆盖其他正在写的缓存；可丢弃缓存不强制 fsync，依赖原子重命名保证一致性。
        await AtomicFileWriter.writeBytes(cache, thumb, flush: false);
        final existingNames = index[prefix];
        if (existingNames != null && existingNames.isNotEmpty) {
          final stale = existingNames
              .where((fileName) => fileName != name)
              .toList(growable: false);
          for (final oldName in stale) {
            try {
              await File(p.join(cacheDirectory, oldName)).delete();
            } on FileSystemException catch (error, stackTrace) {
              // 外部或并发清理已删除旧文件属正常情况
              DiagnosticLogger.logError(
                scope: 'ImageThumbnailService',
                operation: 'load.deleteStaleThumbnail',
                error: error,
                stackTrace: stackTrace,
              );
            }
            existingNames.remove(oldName);
          }
        }
        (index[prefix] ??= <String>{}).add(name);
      } on FileSystemException {
        _createdDirs.remove(dirKey);
        /* 缓存是可丢弃的 */
      }
      return thumb;
    } on FileSystemException {
      return null;
    }
  }

  static bool _validThumbnail(Uint8List bytes) {
    if (bytes.length < 33 || bytes.length > 512 * 1024) return false;
    const header = [137, 80, 78, 71, 13, 10, 26, 10];
    for (var i = 0; i < header.length; i++) {
      if (bytes[i] != header[i]) return false;
    }
    const end = [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130];
    for (var i = 0; i < end.length; i++) {
      if (bytes[bytes.length - end.length + i] != end[i]) return false;
    }
    final data = ByteData.sublistView(bytes);
    final width = data.getUint32(16), height = data.getUint32(20);
    return width > 0 && height > 0 && width <= maxSide && height <= maxSide;
  }

  static Future<void> remove(String sourcePath, String cacheDirectory) async {
    try {
      final dirKey = _normalizeDir(cacheDirectory);
      final prefix = _prefix(sourcePath);
      final index = _dirIndex[dirKey] ?? await _ensureIndex(cacheDirectory);
      final names = index.remove(prefix);
      if (names == null || names.isEmpty) return;
      for (final fileName in names) {
        try {
          await File(p.join(cacheDirectory, fileName)).delete();
        } on FileSystemException catch (error, stackTrace) {
          // 外部或并发已移除
          DiagnosticLogger.logError(
            scope: 'ImageThumbnailService',
            operation: 'remove.deleteThumbnailFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    } on FileSystemException catch (error, stackTrace) {
      // 不阻塞历史删除
      DiagnosticLogger.logError(
        scope: 'ImageThumbnailService',
        operation: 'remove',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
