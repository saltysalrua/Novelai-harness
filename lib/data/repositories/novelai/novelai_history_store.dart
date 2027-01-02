import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/image_save_path_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/board_layout_store.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/image_file_store.dart';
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
  static const int maxThumbnailCacheSize = 64;
  static const int maxThumbnailCacheBytes = 8 * 1024 * 1024;
  static const int initialThumbnailPreloadCount = 24;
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

  static bool _isDiskBacked(NaiGeneratedImage image) =>
      image.displayFilePath != null && image.displayFilePath!.isNotEmpty;

  final List<NaiGeneratedImage> _history = [];
  final LinkedHashMap<String, Uint8List> _lruImageCache =
      LinkedHashMap<String, Uint8List>();
  final LinkedHashMap<String, Uint8List> _lruThumbnailCache =
      LinkedHashMap<String, Uint8List>();
  final ValueNotifier<Map<String, Uint8List>> imageBytesNotifier =
      ValueNotifier(const {});
  final ValueNotifier<Map<String, Uint8List>> thumbnailBytesNotifier =
      ValueNotifier(const {});
  final Map<String, Future<Uint8List?>> _imageLoads = {};
  final Map<String, Future<Uint8List?>> _thumbnailLoads = {};
  final Set<Future<void>> _thumbnailTasks = {};
  final Set<Future<Uint8List?>> _imageReadTasks = {};
  final AsyncLock _historyPersistLock = AsyncLock();

  int _cacheEpoch = 0;
  bool _disposed = false;
  String _lastThumbnailSaveDir = '';
  Directory? _unbackedSpillDir;
  int _spillSeq = 0;
  final Set<String> _spilledFilePaths = {};
  MediaGalleryExportFn? galleryExportFn;

  String? Function(String imageId, Uint8List bytes)?
  spillUnbackedWriterForTesting;

  List<NaiGeneratedImage> get history => List.unmodifiable(_history);

  List<NaiGeneratedImage> get rawHistory => _history;

  Map<String, Uint8List> get lruImageCache =>
      UnmodifiableMapView(_lruImageCache);

  Map<String, Uint8List> get lruThumbnailCache =>
      UnmodifiableMapView(_lruThumbnailCache);

  int get cachedImageByteCount => _lruImageCache.values.fold(
    0,
    (total, bytes) => total + bytes.lengthInBytes,
  );

  int get cachedThumbnailByteCount => _lruThumbnailCache.values.fold(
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
    _cleanupAllSpilledFilesSync();
    imageBytesNotifier.dispose();
    thumbnailBytesNotifier.dispose();
  }

  void evictImageCache() => clearImageCache();

  void clearImageCache() {
    _cacheEpoch++;
    _lruImageCache.clear();
    _imageLoads.clear();
    _lruThumbnailCache.clear();
    _thumbnailLoads.clear();
    for (var i = 0; i < _history.length; i++) {
      final item = _history[i];
      if (_isDiskBacked(item) && item.thumbnailBytes != null) {
        _history[i] = item.copyWith(clearThumbnailBytes: true);
      }
    }
    publishImageCache();
    publishThumbnailCache();
  }

  void publishImageCache() {
    if (_disposed) return;
    imageBytesNotifier.value = Map.unmodifiable(_lruImageCache);
  }

  void publishThumbnailCache() {
    if (_disposed) return;
    thumbnailBytesNotifier.value = Map.unmodifiable(_lruThumbnailCache);
  }

  Uint8List? getThumbnailBytes(NaiGeneratedImage image) {
    final cached = _lruThumbnailCache.remove(image.id);
    if (cached != null) {
      _lruThumbnailCache[image.id] = cached;
      return cached;
    }
    final inline = image.thumbnailBytes;
    if (inline != null && inline.isNotEmpty) {
      return inline;
    }
    return null;
  }

  void cacheThumbnailBytes(String id, Uint8List bytes, {bool publish = true}) {
    if (bytes.isEmpty) return;
    _lruThumbnailCache.remove(id);
    _lruThumbnailCache[id] = bytes;
    final idx = _history.indexWhere((img) => img.id == id);
    if (idx >= 0) {
      _history[idx] = _history[idx].copyWith(thumbnailBytes: bytes);
    }
    while (_lruThumbnailCache.length > maxThumbnailCacheSize ||
        (_lruThumbnailCache.length > 1 &&
            cachedThumbnailByteCount > maxThumbnailCacheBytes)) {
      final evictedId = _lruThumbnailCache.keys.first;
      _lruThumbnailCache.remove(evictedId);
      final evictedIdx = _history.indexWhere((img) => img.id == evictedId);
      if (evictedIdx >= 0 && _isDiskBacked(_history[evictedIdx])) {
        _history[evictedIdx] = _history[evictedIdx].copyWith(
          clearThumbnailBytes: true,
        );
      }
    }
    if (publish) {
      publishThumbnailCache();
    }
  }

  Future<Uint8List?> loadThumbnailBytes(
    NaiGeneratedImage image, {
    String? saveDir,
  }) {
    final cached = _lruThumbnailCache.remove(image.id);
    if (cached != null) {
      _lruThumbnailCache[image.id] = cached;
      return Future.value(cached);
    }
    final path = image.displayFilePath;
    if (path == null || path.isEmpty) {
      final inline = image.thumbnailBytes;
      return Future.value(inline != null && inline.isNotEmpty ? inline : null);
    }
    final pending = _thumbnailLoads[image.id];
    if (pending != null) return pending;

    final epoch = _cacheEpoch;
    final effectiveSaveDir = (saveDir != null && saveDir.isNotEmpty)
        ? saveDir
        : _lastThumbnailSaveDir;
    final cacheDir = effectiveSaveDir.isNotEmpty
        ? thumbnailDirOf(effectiveSaveDir)
        : p.join(p.dirname(path), 'thumbnails');

    final task = _readThumbnailBytes(image.id, path, cacheDir, epoch);
    _thumbnailLoads[image.id] = task;
    final tracked = task.then<void>((_) {});
    _thumbnailTasks.add(tracked);
    return task.whenComplete(() {
      _thumbnailTasks.remove(tracked);
      if (identical(_thumbnailLoads[image.id], task)) {
        unawaited(_thumbnailLoads.remove(image.id));
      }
    });
  }

  Future<Uint8List?> _readThumbnailBytes(
    String id,
    String sourcePath,
    String cacheDir,
    int epoch,
  ) async {
    await Future<void>.value();
    if (epoch != _cacheEpoch || _disposed) return null;
    final thumb = await ImageThumbnailService.load(
      sourcePath: sourcePath,
      cacheDirectory: cacheDir,
    );
    if (thumb != null &&
        thumb.isNotEmpty &&
        epoch == _cacheEpoch &&
        !_disposed) {
      cacheThumbnailBytes(id, thumb);
    }
    return thumb;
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
    int? limit,
  }) {
    if (saveDir.isNotEmpty) {
      _lastThumbnailSaveDir = saveDir;
    }
    final task = _loadHistoryThumbnails(saveDir, onUpdated, limit: limit);
    _thumbnailTasks.add(task);
    return task.whenComplete(() => _thumbnailTasks.remove(task));
  }

  Future<void> _loadHistoryThumbnails(
    String saveDir,
    VoidCallback? onUpdated, {
    int? limit,
  }) async {
    final epoch = _cacheEpoch;
    final allPending = <({String id, String path})>[
      for (final image in _history)
        if (!_lruThumbnailCache.containsKey(image.id) &&
            image.thumbnailBytes == null &&
            image.displayFilePath != null)
          (id: image.id, path: image.displayFilePath!),
    ];
    final pending = (limit != null && limit >= 0 && allPending.length > limit)
        ? allPending.sublist(0, limit)
        : allPending;
    if (pending.isEmpty) return;

    final thumbDir = thumbnailDirOf(saveDir);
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
        if (thumb == null || thumb.isEmpty) continue;
        cacheThumbnailBytes(item.id, thumb, publish: false);
        if (++changes % 4 == 0) {
          publishThumbnailCache();
          onUpdated?.call();
        }
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    if (epoch == _cacheEpoch && !_disposed && changes % 4 != 0) {
      publishThumbnailCache();
      onUpdated?.call();
    }
  }

  Directory _ensureUnbackedSpillDir() {
    final existing = _unbackedSpillDir;
    if (existing != null && existing.existsSync()) return existing;
    final created = Directory.systemTemp.createTempSync('nai_unbacked_spill_');
    _unbackedSpillDir = created;
    return created;
  }

  File _nextSpillFile(String imageId) {
    final dir = _ensureUnbackedSpillDir();
    final safeId = imageId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File(p.join(dir.path, '${++_spillSeq}_$safeId.bin'));
  }

  String? _spillUnbackedImageSync(NaiGeneratedImage item) {
    try {
      final writer = spillUnbackedWriterForTesting;
      if (writer != null) {
        final path = writer(item.id, item.bytes);
        if (path != null && path.isNotEmpty) {
          _spilledFilePaths.add(path);
          return path;
        }
        return null;
      }
      final file = _nextSpillFile(item.id);
      AtomicFileWriter.writeBytesSync(file, item.bytes);
      _spilledFilePaths.add(file.path);
      return file.path;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'NovelAiHistoryStore',
        operation: 'spillUnbackedImageSync',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<String?> _spillUnbackedImageAsync(NaiGeneratedImage item) async {
    try {
      final writer = spillUnbackedWriterForTesting;
      if (writer != null) {
        final path = writer(item.id, item.bytes);
        if (path != null && path.isNotEmpty) {
          _spilledFilePaths.add(path);
          return path;
        }
        return null;
      }
      final file = _nextSpillFile(item.id);
      await AtomicFileWriter.writeBytes(file, item.bytes);
      _spilledFilePaths.add(file.path);
      return file.path;
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'NovelAiHistoryStore',
        operation: 'spillUnbackedImageAsync',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> _deleteSpilledFileAsync(NaiGeneratedImage image) async {
    final path = image.originalFilePath;
    if (path != null && _spilledFilePaths.remove(path)) {
      await BoardLayoutStore.deleteIfExists(File(path));
    }
  }

  void _cleanupAllSpilledFilesSync() {
    _spilledFilePaths.clear();
    final dir = _unbackedSpillDir;
    _unbackedSpillDir = null;
    if (dir != null && dir.existsSync()) {
      try {
        dir.deleteSync(recursive: true);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'NovelAiHistoryStore',
          operation: 'cleanupSpilledFiles',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  void _enforceUnbackedHistoryMemoryCapSync({String? protectedImageId}) {
    var totalUnbackedBytes = 0;
    for (final item in _history) {
      if (!_isDiskBacked(item) && item.bytes.isNotEmpty) {
        totalUnbackedBytes += item.bytes.lengthInBytes;
      }
    }
    if (totalUnbackedBytes <= maxLruCacheBytes) return;

    for (var i = _history.length - 1; i >= 0; i--) {
      if (totalUnbackedBytes <= maxLruCacheBytes) break;
      final item = _history[i];
      if (_isDiskBacked(item) ||
          item.bytes.isEmpty ||
          item.id == protectedImageId) {
        continue;
      }
      final spillPath = _spillUnbackedImageSync(item);
      if (spillPath == null) continue;
      totalUnbackedBytes -= item.bytes.lengthInBytes;
      _history[i] = item.copyWith(
        bytes: Uint8List(0),
        originalFilePath: spillPath,
      );
    }
  }

  Future<void> _enforceUnbackedHistoryMemoryCapAsync({
    String? protectedImageId,
  }) async {
    var totalUnbackedBytes = 0;
    final candidates = <NaiGeneratedImage>[];
    for (var i = _history.length - 1; i >= 0; i--) {
      final item = _history[i];
      if (!_isDiskBacked(item) && item.bytes.isNotEmpty) {
        totalUnbackedBytes += item.bytes.lengthInBytes;
        if (item.id != protectedImageId) {
          candidates.add(item);
        }
      }
    }
    if (totalUnbackedBytes <= maxLruCacheBytes) return;

    for (final candidate in candidates) {
      if (totalUnbackedBytes <= maxLruCacheBytes || _disposed) break;
      final currentIdx = _history.indexWhere((img) => img.id == candidate.id);
      if (currentIdx < 0) continue;
      final current = _history[currentIdx];
      if (_isDiskBacked(current) || current.bytes.isEmpty) continue;

      final spillPath = await _spillUnbackedImageAsync(current);
      if (spillPath == null) continue;

      final postIdx = _history.indexWhere((img) => img.id == candidate.id);
      if (_disposed || postIdx < 0) {
        if (_spilledFilePaths.remove(spillPath)) {
          await BoardLayoutStore.deleteIfExists(File(spillPath));
        }
        continue;
      }
      final latest = _history[postIdx];
      if (_isDiskBacked(latest) || latest.bytes.isEmpty) {
        if (_spilledFilePaths.remove(spillPath)) {
          await BoardLayoutStore.deleteIfExists(File(spillPath));
        }
        continue;
      }
      totalUnbackedBytes -= latest.bytes.lengthInBytes;
      _history[postIdx] = latest.copyWith(
        bytes: Uint8List(0),
        originalFilePath: spillPath,
      );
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
    var evictedFromThumbLru = false;
    for (final image in removed) {
      if (_lruImageCache.remove(image.id) != null) {
        evictedFromLru = true;
      }
      if (_lruThumbnailCache.remove(image.id) != null) {
        evictedFromThumbLru = true;
      }
      if (saveDir.isNotEmpty) {
        await deleteImageCache(image, saveDir);
      } else {
        await _deleteSpilledFileAsync(image);
      }
    }
    if (evictedFromLru) {
      publishImageCache();
    }
    if (evictedFromThumbLru) {
      publishThumbnailCache();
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
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'NovelAiHistoryStore',
            operation: 'savePersistedHistory.deleteHistoryFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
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
      if (path != null &&
          (isCacheFilePath(saveDir, path) || _spilledFilePaths.remove(path))) {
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
    final ext = _detectImageFileExtension(rawBytes);
    final isPng = ext == '.png';
    final saveDir = persistence.saveDir;
    final originalPath =
        existingOriginalPath ??
        await writeImageFile(cacheDirOf(saveDir), '$baseName$ext', rawBytes);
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
        isPng &&
        (persistence.stripMetadata ||
            (persistence.enableWatermark &&
                watermarkBytes != null &&
                watermarkBytes.isNotEmpty) ||
            (watermarkConfig?.blindEnabled == true &&
                (watermarkConfig?.blindText.trim().isNotEmpty ?? false)));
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
      extension: ext,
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
      } on FileSystemException catch (error, stackTrace) {
        // 导出失败仍保留原图缓存与未保存状态，允许用户更换目录后重试。
        DiagnosticLogger.logError(
          scope: 'NovelAiHistoryStore',
          operation: 'persistImageFiles.exportImage',
          error: error,
          stackTrace: stackTrace,
        );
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
    if (thumb != null && thumb.isNotEmpty && _isDiskBacked(image)) {
      cacheThumbnailBytes(id, thumb);
    }
    await _enforceUnbackedHistoryMemoryCapAsync(protectedImageId: id);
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
    if (_lruThumbnailCache.remove(imageId) != null) {
      publishThumbnailCache();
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
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'NovelAiHistoryStore',
            operation: 'deleteImage.deleteLocalFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return true;
  }

  void clearHistory({String? saveDir}) {
    _history.clear();
    _cleanupAllSpilledFilesSync();
    clearImageCache();
    if (saveDir != null && saveDir.isNotEmpty) {
      final historyFile = File(p.join(saveDir, 'image_history.json'));
      if (historyFile.existsSync()) {
        try {
          historyFile.deleteSync();
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'NovelAiHistoryStore',
            operation: 'clearHistory.deleteHistoryFile',
            error: error,
            stackTrace: stackTrace,
          );
        }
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
    final thumb = image.thumbnailBytes;
    if (thumb != null && thumb.isNotEmpty && _isDiskBacked(image)) {
      cacheThumbnailBytes(image.id, thumb);
    }
    _enforceUnbackedHistoryMemoryCapSync(protectedImageId: image.id);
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

String _detectImageFileExtension(List<int> bytes) {
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return '.gif';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return '.webp';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return '.jpg';
  }
  return '.png';
}
