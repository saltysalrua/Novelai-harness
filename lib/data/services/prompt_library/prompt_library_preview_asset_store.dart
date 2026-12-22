import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:novelai_harness/data/services/prompt_image_probe.dart';

/// 词库托管预览图、参考图与孤儿文件清理存储。
class PromptLibraryPreviewAssetStore {
  PromptLibraryPreviewAssetStore({
    required Future<String?> Function() resolveBaseDirectoryPath,
    required Future<Directory> Function() resolvePreviewDirectory,
  }) : _resolveBaseDirectoryPath = resolveBaseDirectoryPath,
       _resolvePreviewDirectory = resolvePreviewDirectory;

  final Future<String?> Function() _resolveBaseDirectoryPath;
  final Future<Directory> Function() _resolvePreviewDirectory;

  Future<Directory> getPreviewDirectory() => _resolvePreviewDirectory();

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
    } catch (_) {}
  }

  Future<void> pruneOrphanedManagedPreviews(
    Set<String> activePaths, {
    Duration minAge = Duration.zero,
  }) async {
    try {
      final previewDir = await _resolvePreviewDirectory();
      if (!previewDir.existsSync()) return;
      final normalizedActive = activePaths.map(p.normalize).toSet();
      final cutoff = DateTime.now().subtract(minAge);
      await for (final entity in previewDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final normalized = p.normalize(entity.path);
        if (normalizedActive.contains(normalized)) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete();
          PromptImageProbe.invalidate(entity.path);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<int> cleanupStaleFiles({
    Duration minAge = const Duration(minutes: 10),
  }) async {
    final baseDirPath = await _resolveBaseDirectoryPath();
    if (baseDirPath == null) return 0;

    final baseDir = Directory(baseDirPath);
    if (!await baseDir.exists()) return 0;
    final previewDir = Directory(p.join(baseDirPath, 'prompt_previews'));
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

    final normalizedActive = activePaths.map(p.normalize).toSet();
    try {
      await for (final entity in previewDir.list(followLinks: false)) {
        if (entity is! File || entity.path.endsWith('.tmp')) continue;
        if (normalizedActive.contains(p.normalize(entity.path))) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete();
          PromptImageProbe.invalidate(entity.path);
          removed++;
        } catch (_) {}
      }
    } catch (_) {}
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
          } catch (_) {}
        }
      } catch (_) {}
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
