import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/board_layout_store.dart';
import 'package:novelai_harness/data/services/image_file_store.dart';
import 'package:novelai_harness/data/services/image_save_path_service.dart';
import 'package:novelai_harness/data/services/image_thumbnail_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart'
    show MediaGalleryExportFn;
import 'package:novelai_harness/data/services/novelai/async_lock.dart';
import 'package:novelai_harness/data/services/watermark_service.dart';
import 'package:path/path.dart' as p;

/// 图像历史记录、原图 LRU 缓存、缩略图懒加载与落盘持久化管理器
class NovelAiHistoryStore {
  static const int maxLruCacheSize = 5;
  static const int maxLruCacheBytes = 64 * 1024 * 1024;
  static const String kCacheDirName = 'cache';
  static const int _thumbnailLoadConcurrency = 4;

  static String cacheDirOf(String saveDir) =>
      saveDir.isEmpty ? '' : p.join(saveDir, kCacheDirName);

  static bool isCacheFilePath(String saveDir, String filePath) {
    final cacheDir = cacheDirOf(saveDir);
    return cacheDir.isNotEmpty &&
        p.equals(p.dirname(filePath), p.normalize(cacheDir));
  }

  static String thumbnailDirOf(String saveDir) =>
      p.join(cacheDirOf(saveDir), 'thumbnails');

  final List<NaiGeneratedImage> _history = [];
  final LinkedHashMap<String, Uint8List> _lruImageCache =
      LinkedHashMap<String, Uint8List>();
  final ValueNotifier<Map<String, Uint8List>> imageBytesNotifier =
      ValueNotifier(const {});
  final Map<String, Future<Uint8List?>> _imageLoads = {};
  final Set<Future<void>> _thumbnailTasks = {};
  final Set<Future<Uint8List?>> _imageReadTasks = {};
  final AsyncLock _historyPersistLock = AsyncLock();

  int _cacheEpoch = 0;
  bool _disposed = false;
  MediaGalleryExportFn? galleryExportFn;

  List<NaiGeneratedImage> get history => List.unmodifiable(_history);

  List<NaiGeneratedImage> get rawHistory => _history;

  Map<String, Uint8List> get lruImageCache =>
      UnmodifiableMapView(_lruImageCache);

  int get cachedImageByteCount => _lruImageCache.values.fold(
    0,
    (total, bytes) => total + bytes.lengthInBytes,
  );

  void cancelPendingImageLoads() {
    _cacheEpoch++;
  }

  Future<void> flushPendingImageLoads() async {
    await Future.wait(List.of(_thumbnailTasks));
    await Future.wait(List.of(_imageReadTasks));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    imageBytesNotifier.dispose();
  }

  void evictImageCache() => clearImageCache();

  void clearImageCache() {
    _cacheEpoch++;
    _lruImageCache.clear();
    _imageLoads.clear();
    publishImageCache();
  }

  void publishImageCache() {
    if (_disposed) return;
    imageBytesNotifier.value = Map.unmodifiable(_lruImageCache);
  }

  void cacheImageBytes(String id, Uint8List bytes) {
    if (bytes.isEmpty) return;
    _lruImageCache.remove(id);
    _lruImageCache[id] = bytes;
    while (_lruImageCache.length > maxLruCacheSize ||
        (_lruImageCache.length > 1 &&
            cachedImageByteCount > maxLruCacheBytes)) {
      _lruImageCache.remove(_lruImageCache.keys.first);
    }
    publishImageCache();
  }

  Future<Uint8List?> loadHistoryImageBytes(NaiGeneratedImage image) {
    final cached = _lruImageCache.remove(image.id);
    if (cached != null) {
      _lruImageCache[image.id] = cached;
      return Future.value(cached);
    }
    final pending = _imageLoads[image.id];
    if (pending != null) return pending;
    final epoch = _cacheEpoch;
    final task = _readHistoryImageBytes(image, epoch);
    _imageLoads[image.id] = task;
    _imageReadTasks.add(task);
    return task.whenComplete(() {
      _imageReadTasks.remove(task);
      if (identical(_imageLoads[image.id], task)) {
        unawaited(_imageLoads.remove(image.id));
      }
    });
  }

  Future<Uint8List?> _readHistoryImageBytes(
    NaiGeneratedImage image,
    int epoch,
  ) async {
    await Future<void>.value();
    try {
      final path = image.displayFilePath;
      final bytes = image.bytes.isNotEmpty
          ? image.bytes
          : path == null || path.isEmpty
          ? null
          : await File(path).readAsBytes();
      if (bytes != null &&
          bytes.isNotEmpty &&
          epoch == _cacheEpoch &&
          !_disposed) {
        cacheImageBytes(image.id, bytes);
      }
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  NaiGeneratedImage historySnapshot(NaiGeneratedImage image) {
    final lightParams = _stripHeavyReferences(image.params);
    final hasDiskBacking =
        image.displayFilePath != null && image.displayFilePath!.isNotEmpty;
    final clearBytes = hasDiskBacking && image.bytes.isNotEmpty;
    if (!clearBytes && identical(lightParams, image.params)) {
      return image;
    }
    return image.copyWith(
      bytes: clearBytes ? Uint8List(0) : null,
      params: lightParams,
    );
  }

  static NaiGenerationParams _stripHeavyReferences(NaiGenerationParams params) {
    if (params.preciseReferences.isEmpty &&
        params.vibeReferences.isEmpty &&
        params.img2imgReference == null) {
      return params;
    }
    return params.copyWith(
      preciseReferences: const [],
      vibeReferences: const [],
      clearImg2ImgReference: true,
    );
  }

  Future<List<NaiGeneratedImage>> loadPersistedHistory({
    required String saveDir,
    int maxImages = 50,
    bool includeThumbnails = true,
  }) async {
    _history.clear();
    clearImageCache();
    if (saveDir.isEmpty) return List.unmodifiable(_history);

    final loadEpoch = _cacheEpoch;
    try {
      final validEntries = await runIsolated(_readValidHistoryEntriesTask, (
        saveDir: saveDir,
        maxImages: maxImages,
      ));
      if (loadEpoch != _cacheEpoch || _disposed) {
        return List.unmodifiable(_history);
      }
      for (final item in validEntries) {
        _history.add(NaiGeneratedImage.fromJson(item, bytes: Uint8List(0)));
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'NovelAiRepository',
        operation: 'loadPersistedHistory',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (includeThumbnails) await loadHistoryThumbnails(saveDir: saveDir);
    return List.unmodifiable(_history);
  }

  Future<void> loadHistoryThumbnails({
    required String saveDir,
    VoidCallback? onUpdated,
  }) {
    final task = _loadHistoryThumbnails(saveDir, onUpdated);
    _thumbnailTasks.add(task);
    return task.whenComplete(() => _thumbnailTasks.remove(task));
  }

  Future<void> _loadHistoryThumbnails(
    String saveDir,
    VoidCallback? onUpdated,
  ) async {
    final epoch = _cacheEpoch;
    final pending = <({String id, String path})>[
      for (final image in _history)
        if (image.thumbnailBytes == null && image.displayFilePath != null)
          (id: image.id, path: image.displayFilePath!),
    ];
    if (pending.isEmpty) return;

    final thumbDir = thumbnailDirOf(saveDir);
    Map<String, int> buildIndex() => {
      for (var i = 0; i < _history.length; i++) _history[i].id: i,
    };
    var idToIndex = buildIndex();
    int resolveIndex(String id) {
      final cached = idToIndex[id];
      if (cached != null &&
          cached < _history.length &&
          _history[cached].id == id) {
        return cached;
      }
      idToIndex = buildIndex();
      return idToIndex[id] ?? -1;
    }

    var nextItem = 0;
    var changes = 0;
    final workerCount = math.min(_thumbnailLoadConcurrency, pending.length);

    Future<void> worker() async {
      while (true) {
        if (epoch != _cacheEpoch || _disposed) return;
        final workIdx = nextItem++;
        if (workIdx >= pending.length) return;
        final item = pending[workIdx];
        final thumb = await ImageThumbnailService.load(
          sourcePath: item.path,
          cacheDirectory: thumbDir,
        );
        if (epoch != _cacheEpoch || _disposed) return;
        if (thumb == null) continue;
        final index = resolveIndex(item.id);
        if (index < 0) continue;
        _history[index] = _history[index].copyWith(thumbnailBytes: thumb);
        if (++changes % 4 == 0) onUpdated?.call();
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    if (epoch == _cacheEpoch && !_disposed && changes % 4 != 0) {
      onUpdated?.call();
    }
  }

  Future<void> _trimHistoryLocked({
    required int maxImages,
    required String saveDir,
  }) async {
    final effectiveMax = maxImages < 0 ? 0 : maxImages;
    if (_history.length <= effectiveMax) return;
    final removed = _history.sublist(effectiveMax);
    _history.removeRange(effectiveMax, _history.length);
    var evictedFromLru = false;
    for (final image in removed) {
      if (_lruImageCache.remove(image.id) != null) {
        evictedFromLru = true;
      }
      if (saveDir.isNotEmpty) {
        await deleteImageCache(image, saveDir);
      }
    }
    if (evictedFromLru) {
      publishImageCache();
    }
  }

  Future<void> trimHistory({int maxImages = 50, String saveDir = ''}) =>
      _historyPersistLock.runExclusive(
        () => _trimHistoryLocked(maxImages: maxImages, saveDir: saveDir),
      );

  Future<void> finalizeHistoryUpdate({
    required String saveDir,
    required bool enablePersistence,
    required int maxImages,
  }) {
    if (enablePersistence && saveDir.isNotEmpty) {
      return savePersistedHistory(
        saveDir: saveDir,
        maxImages: maxImages,
        enabled: true,
      );
    }
    return trimHistory(maxImages: maxImages, saveDir: saveDir);
  }

  Future<void> savePersistedHistory({
    required String saveDir,
    int maxImages = 50,
    bool enabled = true,
  }) => _historyPersistLock.runExclusive(() async {
    await _trimHistoryLocked(maxImages: maxImages, saveDir: saveDir);
    if (saveDir.isEmpty) return;
    final historyFile = File(p.join(saveDir, 'image_history.json'));
    if (!enabled) {
      if (await historyFile.exists()) {
        try {
          await historyFile.delete();
        } catch (_) {}
      }
      return;
    }

    try {
      final jsonList = _history.map((img) => img.toJson()).toList();
      final encoded = await runIsolated(_encodeHistoryJson, jsonList);
      await BoardLayoutStore.atomicWriteString(historyFile, encoded);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'NovelAiRepository',
        operation: 'savePersistedHistory',
        error: error,
        stackTrace: stackTrace,
      );
    }
  });

  Future<String?> writeImageFile(
    String saveDir,
    String fileName,
    List<int> bytes,
  ) async {
    if (saveDir.isEmpty) return null;
    try {
      return await ImageFileStore.writeAsync(
        root: saveDir,
        relativePath: fileName,
        bytes: bytes,
      );
    } on FileSystemException {
      return null;
    }
  }

  Future<void> deleteImageCache(NaiGeneratedImage image, String saveDir) async {
    final paths = {image.originalFilePath, image.localFilePath};
    for (final path in paths) {
      if (path != null) {
        await ImageThumbnailService.remove(path, thumbnailDirOf(saveDir));
      }
      if (path != null && isCacheFilePath(saveDir, path)) {
        await BoardLayoutStore.deleteIfExists(File(path));
      }
    }
  }

  Future<({String? filePath, String? originalFilePath, bool isUnsaved})>
  persistImageFiles({
    required List<int> rawBytes,
    required String baseName,
    required ImageSaveContext namingContext,
    required ImagePersistenceOptions persistence,
    String? existingOriginalPath,
  }) async {
    final saveDir = persistence.saveDir;
    final originalPath =
        existingOriginalPath ??
        await writeImageFile(cacheDirOf(saveDir), '$baseName.png', rawBytes);
    if (saveDir.isNotEmpty && originalPath == null) {
      throw FileSystemException('无法保存工作台原图缓存', cacheDirOf(saveDir));
    }
    if (!persistence.autoSave) {
      return (
        filePath: originalPath,
        originalFilePath: originalPath,
        isUnsaved: true,
      );
    }
    final watermarkConfig = persistence.watermarkConfig;
    final watermarkBytes = persistence.watermarkBytes;
    final needsProcessing =
        persistence.stripMetadata ||
        (persistence.enableWatermark &&
            watermarkBytes != null &&
            watermarkBytes.isNotEmpty) ||
        (watermarkConfig?.blindEnabled == true &&
            (watermarkConfig?.blindText.trim().isNotEmpty ?? false));
    // 自动和手动保存共用此出口。本地文件与 SAF / MediaStore 直接使用同一份成品，
    // 缓存和可选的 _raw 副本始终保存未经处理的源图。
    final source = rawBytes is Uint8List
        ? rawBytes
        : Uint8List.fromList(rawBytes);
    final fileBytes = needsProcessing
        ? await WatermarkService.processExportImage(
            rawBytes: source,
            stripMetadata: persistence.stripMetadata,
            enableWatermark: persistence.enableWatermark,
            watermarkConfig: watermarkConfig,
            watermarkBytes: watermarkBytes,
          )
        : source;
    String? filePath;
    final relativePath = ImageSavePathService.resolve(
      persistence.imageSaveTemplate,
      namingContext,
    );
    if (saveDir.isNotEmpty) {
      try {
        filePath = await ImageFileStore.writeAsync(
          root: saveDir,
          relativePath: relativePath,
          bytes: fileBytes,
          originalBytes: needsProcessing && persistence.keepOriginalImage
              ? rawBytes
              : null,
        );
      } on FileSystemException {
        // 导出失败仍保留原图缓存与未保存状态，允许用户更换目录后重试。
      }
    }
    final galleryExport = galleryExportFn;
    if (galleryExport != null) {
      try {
        await galleryExport(fileBytes, relativePath);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'NovelAiRepository',
          operation: 'exportPublicGallery',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return (
      filePath: filePath ?? originalPath,
      originalFilePath: originalPath,
      isUnsaved: filePath == null,
    );
  }

  Future<NaiGeneratedImage> recordGenerated({
    required String id,
    required List<int> bytes,
    String? filePath,
    String? originalFilePath,
    required NaiGenerationParams params,
    required int seed,
    bool isUnsaved = false,
    bool isUpscaled = false,
    bool isInpainted = false,
    bool isAiEdited = false,
    bool isImportedReference = false,
    DateTime? createdAt,
    String? outputModel,
  }) async {
    final uBytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    cacheImageBytes(id, uBytes);
    final thumb = originalFilePath == null
        ? await ImageThumbnailService.fromBytes(uBytes)
        : await ImageThumbnailService.load(
            sourcePath: originalFilePath,
            cacheDirectory: p.join(p.dirname(originalFilePath), 'thumbnails'),
            sourceBytes: uBytes,
          );
    final image = NaiGeneratedImage(
      id: id,
      bytes: uBytes,
      thumbnailBytes: thumb,
      localFilePath: filePath,
      originalFilePath: originalFilePath,
      params: params,
      createdAt: createdAt ?? DateTime.now(),
      outputModel: outputModel,
      seed: seed,
      isOpusFree: params.isOpusFree,
      isUnsaved: isUnsaved,
      isUpscaled: isUpscaled,
      isInpainted: isInpainted,
      isAiEdited: isAiEdited,
      isImportedReference: isImportedReference,
    );
    _history.insert(0, historySnapshot(image));
    return image;
  }

  Future<NaiGeneratedImage?> updateImageAnnotations({
    required String imageId,
    required List<ImageAnnotation> annotations,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
  }) async {
    final index = _history.indexWhere((img) => img.id == imageId);
    if (index < 0) return null;

    final updated = _history[index].copyWith(annotations: annotations);
    _history[index] = historySnapshot(updated);

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return updated;
  }

  Future<bool> deleteImage({
    required String imageId,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
    bool deleteLocalFile = true,
  }) async {
    final index = _history.indexWhere((img) => img.id == imageId);
    if (index < 0) return false;

    if (_lruImageCache.remove(imageId) != null) {
      publishImageCache();
    }
    final removedImage = _history.removeAt(index);
    await deleteImageCache(removedImage, saveDir);

    if (deleteLocalFile &&
        removedImage.localFilePath != null &&
        removedImage.localFilePath!.isNotEmpty) {
      final file = File(removedImage.localFilePath!);
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    }

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return true;
  }

  void clearHistory({String? saveDir}) {
    _history.clear();
    clearImageCache();
    if (saveDir != null && saveDir.isNotEmpty) {
      final historyFile = File(p.join(saveDir, 'image_history.json'));
      if (historyFile.existsSync()) {
        try {
          historyFile.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> clearAllHistory({
    String? saveDir,
    bool enablePersistence = true,
    bool autoSave = false,
  }) async {
    if (saveDir != null && saveDir.isNotEmpty) {
      if (!autoSave) {
        await BoardLayoutStore.deleteIfExists(Directory(cacheDirOf(saveDir)));
      } else {
        await BoardLayoutStore.deleteIfExists(
          Directory(thumbnailDirOf(saveDir)),
        );
      }
    }
    clearHistory(saveDir: (enablePersistence ? saveDir : null));
  }

  void addImageForTesting(NaiGeneratedImage image) {
    _history.insert(0, historySnapshot(image));
    if (image.bytes.isNotEmpty) {
      cacheImageBytes(image.id, image.bytes);
    }
  }
}

List<Map<String, dynamic>> _readValidHistoryEntriesTask(
  ({String saveDir, int maxImages}) task,
) {
  final historyFile = File(p.join(task.saveDir, 'image_history.json'));
  if (!historyFile.existsSync()) return const [];
  try {
    final content = historyFile.readAsStringSync();
    final decoded = jsonDecode(content);
    if (decoded is! List) return const [];
    final validEntries = <Map<String, dynamic>>[];
    for (final item in decoded) {
      if (validEntries.length >= task.maxImages) break;
      if (item is Map<String, dynamic>) {
        final filePath = _resolvePersistedOriginalPath(item, task.saveDir);
        if (filePath != null &&
            filePath.isNotEmpty &&
            File(filePath).existsSync()) {
          validEntries.add(item);
        }
      }
    }
    return validEntries;
  } catch (_) {
    return const [];
  }
}

String? _resolvePersistedOriginalPath(
  Map<String, dynamic> item,
  String saveDir,
) {
  final original = item['originalFilePath'] as String?;
  if (original != null && original.isNotEmpty) return original;
  final exported = item['localFilePath'] as String?;
  if (exported == null || exported.isEmpty) return null;
  final candidates = [
    p.join(NovelAiHistoryStore.cacheDirOf(saveDir), p.basename(exported)),
    p.join(
      p.dirname(exported),
      '${p.basenameWithoutExtension(exported)}_raw${p.extension(exported)}',
    ),
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      item['originalFilePath'] = candidate;
      return candidate;
    }
  }
  return exported;
}

String _encodeHistoryJson(List<Map<String, dynamic>> list) => jsonEncode(list);
