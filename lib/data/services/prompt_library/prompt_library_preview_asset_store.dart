import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:path/path.dart' as p;

/// 词库托管预览图、参考图与孤儿文件清理存储。
class PromptLibraryPreviewAssetStore {
  PromptLibraryPreviewAssetStore({
    required this._resolveBaseDirectoryPath,
    required this._resolvePreviewDirectory,
  });

  static const String previewDirName = 'prompt_previews';
  static const Set<String> _knownLegacyAppDirNames = {'novelai_harness'};

  final Future<String?> Function() _resolveBaseDirectoryPath;
  final Future<Directory> Function() _resolvePreviewDirectory;

  Future<Directory> getPreviewDirectory() => _resolvePreviewDirectory();

  /// 生成用于跨路径比对的规范键（Windows 下忽略大小写差异）。
  static String pathComparisonKey(String rawPath) {
    final normalized = p.normalize(rawPath.trim());
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static ({
    String fileName,
    String grandParentName,
    String greatGrandParentName,
  })?
  _parseManagedPreviewSegments(String rawPath) {
    final segments = rawPath
        .trim()
        .split(RegExp(r'[/\\]+'))
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (segments.length < 2) return null;
    final parentName = segments[segments.length - 2];
    if (parentName.toLowerCase() != previewDirName) return null;
    final fileName = segments.last;
    if (fileName.isEmpty || fileName == '.' || fileName == '..') return null;
    final grandParentName = segments.length >= 3
        ? segments[segments.length - 3]
        : '';
    final greatGrandParentName = segments.length >= 4
        ? segments[segments.length - 4]
        : '';
    return (
      fileName: fileName,
      grandParentName: grandParentName,
      greatGrandParentName: greatGrandParentName,
    );
  }

  /// 判断 [rawPath] 是否为指向 `prompt_previews/<file>` 的历史/当前托管图片路径。
  static bool looksLikeManagedPreviewPath(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return false;
    return _parseManagedPreviewSegments(rawPath) != null;
  }

  /// 将旧目录（如迁移前的 `novelai_harness/prompt_previews/<file>`）托管路径重绑定到
  /// 当前 [previewDirPath]。若路径不属于托管目录则原样返回。
  static String? rebindManagedPreviewPath(
    String? rawPath, {
    required String previewDirPath,
  }) {
    if (rawPath == null) return null;
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return rawPath;
    final segments = _parseManagedPreviewSegments(trimmed);
    if (segments == null) return rawPath;

    final candidatePath = p.join(previewDirPath, segments.fileName);
    if (pathComparisonKey(trimmed) == pathComparisonKey(candidatePath)) {
      return rawPath;
    }
    if (File(candidatePath).existsSync()) {
      return candidatePath;
    }

    final isLegacyAppDir = _knownLegacyAppDirNames.contains(
      segments.grandParentName.toLowerCase(),
    );
    final currentCompanyDir = p
        .basename(p.dirname(p.dirname(p.normalize(previewDirPath))))
        .toLowerCase();
    final sameCompanyDir =
        currentCompanyDir.isNotEmpty &&
        segments.greatGrandParentName.toLowerCase() == currentCompanyDir;
    if (!File(trimmed).existsSync() && (isLegacyAppDir || sameCompanyDir)) {
      return candidatePath;
    }
    return rawPath;
  }

  /// 重绑定单条词库条目中所有指向旧托管目录的图片路径。
  static ({PromptComboEntry entry, bool changed}) rebindEntryManagedPaths(
    PromptComboEntry entry, {
    required String previewDirPath,
  }) {
    var changed = false;

    final nextPreview = rebindManagedPreviewPath(
      entry.previewImagePath,
      previewDirPath: previewDirPath,
    );
    if (nextPreview != entry.previewImagePath) {
      changed = true;
    }

    var preciseChanged = false;
    final nextPrecise = <PromptLibraryPreciseRef>[];
    for (final ref in entry.preciseReferences) {
      final rebound =
          rebindManagedPreviewPath(
            ref.imagePath,
            previewDirPath: previewDirPath,
          ) ??
          ref.imagePath;
      if (rebound != ref.imagePath) {
        preciseChanged = true;
        nextPrecise.add(ref.copyWith(imagePath: rebound));
      } else {
        nextPrecise.add(ref);
      }
    }
    if (preciseChanged) changed = true;

    var vibesChanged = false;
    final nextVibes = <PromptLibraryVibeRef>[];
    for (final vibe in entry.vibeReferences) {
      final nextRaw = rebindManagedPreviewPath(
        vibe.rawImagePath,
        previewDirPath: previewDirPath,
      );
      final nextThumb = rebindManagedPreviewPath(
        vibe.thumbnailPath,
        previewDirPath: previewDirPath,
      );
      if (nextRaw != vibe.rawImagePath || nextThumb != vibe.thumbnailPath) {
        vibesChanged = true;
        nextVibes.add(
          vibe.copyWith(rawImagePath: nextRaw, thumbnailPath: nextThumb),
        );
      } else {
        nextVibes.add(vibe);
      }
    }
    if (vibesChanged) changed = true;

    if (!changed) {
      return (entry: entry, changed: false);
    }
    return (
      entry: entry.copyWith(
        previewImagePath: nextPreview,
        preciseReferences: preciseChanged ? nextPrecise : null,
        vibeReferences: vibesChanged ? nextVibes : null,
      ),
      changed: true,
    );
  }

  /// 重绑定单条待整理区条目的托管图片路径。
  static ({PromptInboxItem item, bool changed}) rebindInboxItemManagedPaths(
    PromptInboxItem item, {
    required String previewDirPath,
  }) {
    final nextImagePath = rebindManagedPreviewPath(
      item.imagePath,
      previewDirPath: previewDirPath,
    );
    if (nextImagePath == item.imagePath) {
      return (item: item, changed: false);
    }
    return (item: item.copyWith(imagePath: nextImagePath), changed: true);
  }

  /// 重绑定预览图哈希缓存中的旧托管目录键。
  static ({Map<String, PromptPreviewHashCacheEntry> cache, bool changed})
  rebindPreviewHashCache(
    Map<String, PromptPreviewHashCacheEntry> cache, {
    required String previewDirPath,
  }) {
    if (cache.isEmpty) {
      return (cache: cache, changed: false);
    }
    var changed = false;
    final next = <String, PromptPreviewHashCacheEntry>{};
    for (final entry in cache.entries) {
      final rebound =
          rebindManagedPreviewPath(entry.key, previewDirPath: previewDirPath) ??
          entry.key;
      if (rebound != entry.key) {
        changed = true;
      }
      if (rebound == entry.key) {
        next[rebound] = entry.value;
      } else {
        next.putIfAbsent(rebound, () => entry.value);
      }
    }
    return (cache: changed ? next : cache, changed: changed);
  }

  static Set<String> _buildActivePreviewComparisonKeys(
    Iterable<String> activePaths,
    String previewDirPath,
  ) {
    final keys = <String>{};
    for (final rawPath in activePaths) {
      final trimmed = rawPath.trim();
      if (trimmed.isEmpty) continue;
      keys.add(pathComparisonKey(trimmed));
      final segments = _parseManagedPreviewSegments(trimmed);
      if (segments != null) {
        // 即使 JSON 尚保留旧目录路径，只要文件名被引用就保护当前目录内同名文件免遭误删。
        keys.add(pathComparisonKey(p.join(previewDirPath, segments.fileName)));
      }
    }
    return keys;
  }

  Future<bool> isManagedPreviewPath(String? rawPath) async {
    if (rawPath == null || rawPath.trim().isEmpty) return false;
    final previewDir = await _resolvePreviewDirectory();
    return PathConfinement.isFileConfinedToDir(rawPath, previewDir.path);
  }

  Future<void> deleteManagedPreviewFile(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final previewDir = await _resolvePreviewDirectory();
      final canonicalDir = PathConfinement.canonicalizeExistingDir(
        previewDir.path,
      );
      if (canonicalDir == null) return;
      final confined = PathConfinement.resolveConfinedFile(path, [
        canonicalDir,
      ]);
      if (confined == null) return;
      if (confined.existsSync()) {
        confined.deleteSync();
      }
      PromptImageProbe.invalidate(path);
      if (confined.path != path) {
        PromptImageProbe.invalidate(confined.path);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryPreviewAssetStore',
        operation: 'deleteManagedPreviewFile',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> pruneOrphanedManagedPreviews(
    Set<String> activePaths, {
    Duration minAge = Duration.zero,
  }) async {
    try {
      final previewDir = await _resolvePreviewDirectory();
      if (!previewDir.existsSync()) return;
      final normalizedActive = _buildActivePreviewComparisonKeys(
        activePaths,
        previewDir.path,
      );
      final cutoff = DateTime.now().subtract(minAge);
      await for (final entity in previewDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final normalized = pathComparisonKey(entity.path);
        if (normalizedActive.contains(normalized)) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete();
          PromptImageProbe.invalidate(entity.path);
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'PromptLibraryPreviewAssetStore',
            operation: 'pruneOrphanedManagedPreviews.deleteFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryPreviewAssetStore',
        operation: 'pruneOrphanedManagedPreviews',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<int> cleanupStaleFiles({
    Duration minAge = const Duration(minutes: 10),
  }) async {
    final baseDirPath = await _resolveBaseDirectoryPath();
    if (baseDirPath == null) return 0;

    final baseDir = Directory(baseDirPath);
    if (!await baseDir.exists()) return 0;
    final previewDir = Directory(p.join(baseDirPath, previewDirName));
    final cutoff = DateTime.now().subtract(minAge);
    var removed = await _deleteStaleTempFiles(
      [baseDir, previewDir],
      minAge: minAge,
      cutoff: cutoff,
    );

    if (!await previewDir.exists()) return removed;
    final activePaths = <String>{};
    if (!await _collectManagedPathsFromJsonFile(
          File(p.join(baseDirPath, 'prompt_library.json')),
          (item) => PromptComboEntry.fromJson(item).managedImagePaths,
          activePaths,
        ) ||
        !await _collectManagedPathsFromJsonFile(
          File(p.join(baseDirPath, 'prompt_library_inbox.json')),
          (item) => PromptInboxItem.fromJson(item).managedImagePaths,
          activePaths,
        )) {
      return removed;
    }

    final normalizedActive = _buildActivePreviewComparisonKeys(
      activePaths,
      previewDir.path,
    );
    try {
      await for (final entity in previewDir.list(followLinks: false)) {
        if (entity is! File || entity.path.endsWith('.tmp')) continue;
        if (normalizedActive.contains(pathComparisonKey(entity.path))) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete();
          PromptImageProbe.invalidate(entity.path);
          removed++;
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'PromptLibraryPreviewAssetStore',
            operation: 'cleanupStaleFiles.deleteFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryPreviewAssetStore',
        operation: 'cleanupStaleFiles',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return removed;
  }

  Future<int> _deleteStaleTempFiles(
    List<Directory> dirs, {
    required Duration minAge,
    required DateTime cutoff,
  }) async {
    var removed = 0;
    for (final dir in dirs) {
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File || !entity.path.endsWith('.tmp')) continue;
          try {
            if (minAge > Duration.zero) {
              final stat = await entity.stat();
              if (stat.modified.isAfter(cutoff)) continue;
            }
            await entity.delete();
            removed++;
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'PromptLibraryPreviewAssetStore',
              operation: 'deleteStaleTempFiles.deleteFile',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'PromptLibraryPreviewAssetStore',
          operation: 'deleteStaleTempFiles',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return removed;
  }

  Future<bool> _collectManagedPathsFromJsonFile(
    File file,
    Iterable<String> Function(Map<String, dynamic> item) extractPaths,
    Set<String> out,
  ) async {
    if (!file.existsSync()) return true;
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return true;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) return false;
        out.addAll(extractPaths(item));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> savePreviewImageBytes(
    Uint8List bytes, {
    String extension = 'png',
    String prefix = 'preview',
  }) async {
    if (bytes.isEmpty) return null;
    try {
      final previewDir = await _resolvePreviewDirectory();
      final hash = md5.convert(bytes).toString().substring(0, 12);
      final safePrefix = prefix.trim().isEmpty ? 'preview' : prefix.trim();
      final filename = '${safePrefix}_$hash.$extension';
      final file = File(p.join(previewDir.path, filename));
      if (!await file.exists()) {
        await AtomicFileWriter.writeBytes(file, bytes);
      }
      PromptImageProbe.recordBytes(file.path, bytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> copyPreviewImageFromPath(String sourcePath) async {
    final sourceFile = File(sourcePath);
    if (!sourceFile.existsSync()) return null;
    try {
      final bytes = await sourceFile.readAsBytes();
      final ext = p.extension(sourcePath).replaceAll('.', '').toLowerCase();
      return await savePreviewImageBytes(
        bytes,
        extension: ext.isNotEmpty ? ext : 'png',
      );
    } catch (_) {
      return null;
    }
  }

  /// 清除或约束词库条目中的本地文件路径，仅保留规范位于 [canonicalPreviewDir] 内的文件。
  /// 当 [canonicalPreviewDir] 为 null 时清除所有本地路径（用于可移植 JSON 导出）。
  static PromptComboEntry sanitizeEntryLocalPaths(
    PromptComboEntry entry, {
    String? canonicalPreviewDir,
  }) {
    String? keepIfConfined(String? rawPath) {
      if (canonicalPreviewDir == null) return null;
      final resolved = PathConfinement.resolveConfinedFile(rawPath, [
        canonicalPreviewDir,
      ]);
      return resolved?.path;
    }

    final safePreview = keepIfConfined(entry.previewImagePath);

    final safePrecise = <PromptLibraryPreciseRef>[];
    for (final ref in entry.preciseReferences) {
      final resolved = keepIfConfined(ref.imagePath);
      if (resolved != null) {
        safePrecise.add(ref.copyWith(imagePath: resolved));
      }
    }

    final safeVibes = <PromptLibraryVibeRef>[];
    for (final vibe in entry.vibeReferences) {
      final safeRaw = keepIfConfined(vibe.rawImagePath);
      final safeThumb = keepIfConfined(vibe.thumbnailPath);
      final sanitized = vibe.copyWith(
        rawImagePath: safeRaw,
        clearRawImagePath: safeRaw == null,
        thumbnailPath: safeThumb,
        clearThumbnailPath: safeThumb == null,
      );
      if (sanitized.hasImageOrEncoding) {
        safeVibes.add(sanitized);
      }
    }

    return entry.copyWith(
      previewImagePath: safePreview,
      clearPreviewImage: safePreview == null,
      preciseReferences: safePrecise,
      vibeReferences: safeVibes,
    );
  }
}
