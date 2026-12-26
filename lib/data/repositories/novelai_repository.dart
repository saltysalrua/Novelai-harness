import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/board_layout_store.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/image_edit_service.dart';
import 'package:novelai_harness/data/services/image_file_store.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/image_save_path_service.dart';
import 'package:novelai_harness/data/services/image_thumbnail_service.dart';
import 'package:novelai_harness/data/services/inpaint_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart'
    show MediaGalleryExportFn;
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/rtx_upscale_service.dart';
import 'package:novelai_harness/data/services/skia_image_codec.dart'
    show RawRgbaImage;
import 'package:novelai_harness/data/services/watermark_service.dart';
import 'package:path/path.dart' as p;

export 'package:novelai_harness/data/repositories/board_layout_store.dart';

part 'novelai_repository_inpaint.dart';
part 'novelai_repository_upscale.dart';

abstract class _NovelAiRepositoryCore {
  _NovelAiRepositoryCore({
    NovelAiService? service,
    ImageEditService? imageEditService,
    RtxUpscaleService? rtxUpscaleService,
  }) : _service = service ?? NovelAiService(),
       _imageEditService = imageEditService ?? ImageEditService(),
       _rtxUpscaleService = rtxUpscaleService ?? RtxUpscaleService(),
       _ownsService = service == null,
       _ownsImageEditService = imageEditService == null;

  final NovelAiService _service;
  final ImageEditService _imageEditService;
  final RtxUpscaleService _rtxUpscaleService;
  final bool _ownsService;
  final bool _ownsImageEditService;
  bool _disposed = false;

  int _rtxEpoch = 0;
  bool get supportsRtxUpscale => _rtxUpscaleService.isSupported;

  void cancelRtxUpscale() {
    _rtxEpoch++;
    _rtxUpscaleService.cancel();
  }

  void _checkRtxEpoch(int? epoch) {
    if (epoch != null && epoch != _rtxEpoch) {
      throw const RtxUpscaleException('RTX upscale cancelled', cancelled: true);
    }
  }

  final List<NaiGeneratedImage> _history = [];

  final ValueNotifier<Map<String, Uint8List>> imageBytesNotifier =
      ValueNotifier(const {});
  final Map<String, Future<Uint8List?>> _imageLoads = {};
  int _cacheEpoch = 0;
  final Set<Future<void>> _thumbnailTasks = {};
  final Set<Future<Uint8List?>> _imageReadTasks = {};

  /// 中止尚未开始的后台缩略图渐进解码与旧代次读图写入（关闭窗口前调用，避免空等几十张缩略图）。
  void cancelPendingImageLoads() {
    _cacheEpoch++;
  }

  Future<void> flushPendingImageLoads() async {
    await Future.wait(List.of(_thumbnailTasks));
    await Future.wait(List.of(_imageReadTasks));
  }

  void _publishImageCache() {
    if (_disposed) return;
    imageBytesNotifier.value = Map.unmodifiable(_lruImageCache);
  }

  /// 释放仓储自建的网络客户端与大图缓存通知器；外部注入的服务不越权关闭。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelRtxUpscale();
    if (_ownsService) _service.close();
    if (_ownsImageEditService) _imageEditService.close();
    imageBytesNotifier.dispose();
  }

  /// 内存告警或切后台时清空内存原图 LRU 缓存并推进代次，丢弃晚到读图回填；
  /// 不删除未落盘历史项的内存字节，也不影响进行中的生图并发锁。
  void evictImageCache() => _clearImageCache();

  void _clearImageCache() {
    _cacheEpoch++;
    _lruImageCache.clear();
    _imageLoads.clear();
    _publishImageCache();
  }

  int get cachedImageByteCount => _lruImageCache.values.fold(
    0,
    (total, bytes) => total + bytes.lengthInBytes,
  );
  final LinkedHashMap<String, Uint8List> _lruImageCache =
      LinkedHashMap<String, Uint8List>();

  /// 公共图库导出钩子 (安卓自动保存联动系统媒体库)：
  ///
  /// 参数为 (处理后的成品字节, 命名模板相对路径)；由 ViewModel 在配置变化时
  /// 注入或置空。自动保存的成品会在本地落盘后调用一次，失败不阻塞主流程。
  MediaGalleryExportFn? galleryExportFn;

  List<NaiGeneratedImage> get history => List.unmodifiable(_history);

  /// 当前 LRU 大图缓存快照 (供测试与诊断观察)
  Map<String, Uint8List> get lruImageCache =>
      UnmodifiableMapView(_lruImageCache);

  /// 将大图字节存入 LRU 缓存头部 (MRU)
  void _cacheImageBytes(String id, Uint8List bytes) {
    if (bytes.isEmpty) return;
    _lruImageCache.remove(id);
    _lruImageCache[id] = bytes;
    // 单张超预算图片只允许当前一张驻留，不与其他大图一起累积。
    while (_lruImageCache.length > NovelAiRepository.maxLruCacheSize ||
        (_lruImageCache.length > 1 &&
            cachedImageByteCount > NovelAiRepository.maxLruCacheBytes)) {
      _lruImageCache.remove(_lruImageCache.keys.first);
    }
    _publishImageCache();
  }

  /// 按需异步加载历史大图完整字节 (优先内存 LRU 缓存，未命中时按磁盘路径加载)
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
    // 延后通知，调用者可以在 widget build 中触发懒加载。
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
        _cacheImageBytes(image.id, bytes);
      }
      return bytes;
    } on FileSystemException {
      return null;
    }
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

  NaiGeneratedImage _historySnapshot(NaiGeneratedImage image) {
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

  /// 大画布布局持久化文件名 (与图片历史同目录)

  /// 从本地存储目录加载持久化的图像历史记录 (后台 Isolate 读 JSON 元信息并校验文件存在性，大图按需懒加载)
  Future<List<NaiGeneratedImage>> loadPersistedHistory({
    required String saveDir,
    int maxImages = 50,
    bool includeThumbnails = true,
  }) async {
    _history.clear();
    _clearImageCache();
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

  static List<Map<String, dynamic>> _readValidHistoryEntriesTask(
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

  /// 渐进填充缩略图，不阻塞首屏；代次校验防止切目录/删除后晚到数据复活。
  Future<void> loadHistoryThumbnails({
    required String saveDir,
    VoidCallback? onUpdated,
  }) {
    final task = _loadHistoryThumbnails(saveDir, onUpdated);
    _thumbnailTasks.add(task);
    return task.whenComplete(() => _thumbnailTasks.remove(task));
  }

  static const int _thumbnailLoadConcurrency = 4;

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

    final thumbDir = NovelAiRepository.thumbnailDirOf(saveDir);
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

  final AsyncLock _historyPersistLock = AsyncLock();

  Future<void> _trimHistoryLocked({
    required int maxImages,
    required String saveDir,
  }) async {
    final effectiveMax = maxImages < 0 ? 0 : maxImages;
    if (_history.length <= effectiveMax) return;
    final removed = _history.sublist(effectiveMax);
    _history.removeRange(effectiveMax, _history.length);
    // 淘汰工作台原图缓存，但保留正式导出文件。
    var evictedFromLru = false;
    for (final image in removed) {
      if (_lruImageCache.remove(image.id) != null) {
        evictedFromLru = true;
      }
      if (saveDir.isNotEmpty) {
        await _deleteImageCache(image, saveDir);
      }
    }
    if (evictedFromLru) {
      _publishImageCache();
    }
  }

  /// 独立于磁盘持久化的内存历史裁剪（在 [_historyPersistLock] 下串行执行，不写入 image_history.json）。
  Future<void> trimHistory({int maxImages = 50, String saveDir = ''}) =>
      _historyPersistLock.runExclusive(
        () => _trimHistoryLocked(maxImages: maxImages, saveDir: saveDir),
      );

  /// 每次插入历史后统一收尾：启用持久化且有保存目录时裁剪并写盘，否则仅裁剪内存历史与淘汰缓存。
  Future<void> _finalizeHistoryUpdate({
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

  /// 将当前历史记录保存至本地存储目录 (自动裁剪至 maxImages)。
  /// [enabled] 为 false 时删除持久化文件 (设置页关闭持久化时调用)，同时仍执行内存裁剪。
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

  /// 确保保存目录存在并写入图片文件，返回落盘路径 (目录为空或写入失败返回 null)
  Future<String?> _writeImageFile(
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

  /// 兼容旧索引：优先恢复已经存在的原图缓存或用户保留的 _raw 副本。
  /// 仅剩带水印导出图的旧记录无法无损还原，不伪造原图缓存。
  static String? _resolvePersistedOriginalPath(
    Map<String, dynamic> item,
    String saveDir,
  ) {
    final original = item['originalFilePath'] as String?;
    if (original != null && original.isNotEmpty) return original;
    final exported = item['localFilePath'] as String?;
    if (exported == null || exported.isEmpty) return null;
    final candidates = [
      p.join(NovelAiRepository.cacheDirOf(saveDir), p.basename(exported)),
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

  Future<void> _deleteImageCache(
    NaiGeneratedImage image,
    String saveDir,
  ) async {
    final paths = {image.originalFilePath, image.localFilePath};
    for (final path in paths) {
      if (path != null) {
        await ImageThumbnailService.remove(
          path,
          NovelAiRepository.thumbnailDirOf(saveDir),
        );
      }
      if (path != null && NovelAiRepository.isCacheFilePath(saveDir, path)) {
        await BoardLayoutStore.deleteIfExists(File(path));
      }
    }
  }

  /// 所有生成/修复/编辑/超分共享：原图始终进 cache，只有正式导出才加水印。
  Future<({String? filePath, String? originalFilePath, bool isUnsaved})>
  _persistImageFiles({
    required List<int> rawBytes,
    required String saveDir,
    required String baseName,
    required ImageSaveContext namingContext,
    String imageSaveTemplate = '',
    required bool autoSave,
    required bool stripMetadata,
    required bool enableWatermark,
    required bool keepOriginalImage,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    String? existingOriginalPath,
  }) async {
    final originalPath =
        existingOriginalPath ??
        await _writeImageFile(
          NovelAiRepository.cacheDirOf(saveDir),
          '$baseName.png',
          rawBytes,
        );
    if (saveDir.isNotEmpty && originalPath == null) {
      throw FileSystemException(
        '无法保存工作台原图缓存',
        NovelAiRepository.cacheDirOf(saveDir),
      );
    }
    if (!autoSave) {
      return (
        filePath: originalPath,
        originalFilePath: originalPath,
        isUnsaved: true,
      );
    }
    final needsProcessing =
        stripMetadata ||
        (enableWatermark &&
            watermarkBytes != null &&
            watermarkBytes.isNotEmpty) ||
        (watermarkConfig?.blindEnabled == true &&
            (watermarkConfig?.blindText.trim().isNotEmpty ?? false));
    final fileBytes = needsProcessing
        ? await WatermarkService.processExportImage(
            rawBytes: rawBytes is Uint8List
                ? rawBytes
                : Uint8List.fromList(rawBytes),
            stripMetadata: stripMetadata,
            enableWatermark: enableWatermark,
            watermarkConfig: watermarkConfig,
            watermarkBytes: watermarkBytes,
          )
        : rawBytes;
    String? filePath;
    final relativePath = ImageSavePathService.resolve(
      imageSaveTemplate,
      namingContext,
    );
    if (saveDir.isNotEmpty) {
      try {
        filePath = await ImageFileStore.writeAsync(
          root: saveDir,
          relativePath: relativePath,
          bytes: fileBytes,
          originalBytes: needsProcessing && keepOriginalImage ? rawBytes : null,
        );
      } on FileSystemException {
        // 导出失败仍保留原图缓存与未保存状态，允许用户更换目录后重试。
      }
    }
    final galleryExport = galleryExportFn;
    if (galleryExport != null) {
      // 安卓公共图库联动：无论本地正式导出是否成功，自动保存的成品
      // 都同步写入系统媒体库；失败不阻塞主流程 (本地已有缓存兜底)。
      try {
        await galleryExport(
          fileBytes is Uint8List ? fileBytes : Uint8List.fromList(fileBytes),
          relativePath,
        );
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

  /// ComfyUI 成品同样进入原图缓存、命名导出与历史持久化管线。
  Future<NaiGeneratedImage> recordComfyUiImage({
    required String id,
    required Uint8List bytes,
    required NaiGenerationParams params,
    required int seed,
    String saveDir = '',
    String imageSaveTemplate = '',
    bool autoSave = false,
    bool enablePersistence = true,
    int maxImages = 50,
    bool stripMetadata = false,
    bool enableWatermark = false,
    bool keepOriginalImage = false,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
  }) async {
    final now = DateTime.now();
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    final displayParams = params.copyWith(
      width: dims?.width ?? params.width,
      height: dims?.height ?? params.height,
      seed: seed,
    );
    final files = await _persistImageFiles(
      rawBytes: bytes,
      saveDir: saveDir,
      baseName: 'comfy_${now.microsecondsSinceEpoch}_$seed',
      namingContext: ImageSaveContext(
        params: displayParams,
        createdAt: now,
        seed: seed,
        prefix: 'comfyui',
        outputModel: 'comfyui',
      ),
      imageSaveTemplate: imageSaveTemplate,
      autoSave: autoSave,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
    );
    final image = await _recordGenerated(
      id: id,
      bytes: bytes,
      params: displayParams,
      seed: seed,
      createdAt: now,
      outputModel: 'comfyui',
      filePath: files.filePath,
      originalFilePath: files.originalFilePath,
      isUnsaved: files.isUnsaved,
    );
    await _finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );
    return image;
  }

  /// 构造生成结果并插入历史头部
  Future<NaiGeneratedImage> _recordGenerated({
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
    _cacheImageBytes(id, uBytes);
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
    _history.insert(0, _historySnapshot(image));
    return image;
  }

  /// 生成纯内存预览图（复用底层 AsyncLock 严格串行锁，不写入画板历史也不改动工作台参数）
  Future<Uint8List?> generatePreviewImageBytes({
    required String apiKey,
    required NaiGenerationParams params,
  }) async {
    final effectiveSeed = params.seed < 0 ? generateRandomSeed() : params.seed;
    final images = await _service.generateImage(
      apiKey: apiKey,
      params: params.copyWith(seed: effectiveSeed),
    );
    if (images.isEmpty || images.first.isEmpty) return null;
    return Uint8List.fromList(images.first);
  }

  /// 调用官方 `/ai/encode-vibe` 为单张原始图生成 Vibe 编码 (仅 V4/V4.5，单次 2 Anlas)
  Future<String> encodeVibe({
    required String apiKey,
    required Uint8List imageBytes,
    required NaiModel model,
    double informationExtracted = 1.0,
  }) {
    return _service.encodeVibe(
      apiKey: apiKey,
      imageBytes: imageBytes,
      model: model,
      informationExtracted: informationExtracted,
    );
  }

  /// 执行流式生图 (实时输出中间去噪步数帧并在最终完成时落盘存入历史)
  Stream<NaiStreamProgress> generateStream({
    required String apiKey,
    required NaiGenerationParams params,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
    bool stripMetadata = false,
    bool enableWatermark = false,
    bool keepOriginalImage = false,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    bool autoSave = true,
    String imageSaveTemplate = '',
  }) async* {
    final effectiveSeed = params.seed < 0 ? generateRandomSeed() : params.seed;

    final requestParams = params.copyWith(seed: effectiveSeed);

    final stream = _service.generateImageStream(
      apiKey: apiKey,
      params: requestParams,
    );

    await for (final progress in stream) {
      if (progress.isFinal && progress.finalImage != null) {
        final now = DateTime.now();
        final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
        final rawFinal = ImageMetadataService.embedNovelAiMetadata(
          pngBytes: progress.finalImage!,
          params: requestParams,
          seed: effectiveSeed,
        );

        final files = await _persistImageFiles(
          rawBytes: rawFinal,
          saveDir: saveDir,
          baseName: 'nai_${timeStr}_$effectiveSeed',
          namingContext: ImageSaveContext(
            params: requestParams,
            createdAt: now,
            seed: effectiveSeed,
          ),
          autoSave: autoSave,
          imageSaveTemplate: imageSaveTemplate,
          stripMetadata: stripMetadata,
          enableWatermark: enableWatermark,
          keepOriginalImage: keepOriginalImage,
          watermarkConfig: watermarkConfig,
          watermarkBytes: watermarkBytes,
        );
        final generatedImage = await _recordGenerated(
          id: '${now.millisecondsSinceEpoch}_0',
          createdAt: now,
          bytes: rawFinal,
          filePath: files.filePath,
          originalFilePath: files.originalFilePath,
          params: requestParams,
          seed: effectiveSeed,
          isUnsaved: files.isUnsaved,
        );
        await _finalizeHistoryUpdate(
          saveDir: saveDir,
          enablePersistence: enablePersistence,
          maxImages: maxImages,
        );
        yield NaiStreamProgress.finalResult(
          finalImage: rawFinal,
          generatedImage: generatedImage,
          totalSteps: requestParams.steps,
        );
      } else {
        yield progress;
      }
    }
  }

  /// 执行生图并自动写入本地文件
  Future<List<NaiGeneratedImage>> generate({
    required String apiKey,
    required NaiGenerationParams params,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
    bool stripMetadata = false,
    bool enableWatermark = false,
    bool keepOriginalImage = false,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    bool autoSave = true,
    String imageSaveTemplate = '',
  }) async {
    final effectiveSeed = params.seed < 0 ? generateRandomSeed() : params.seed;

    final requestParams = params.copyWith(seed: effectiveSeed);
    final imageBytesList = await _service.generateImage(
      apiKey: apiKey,
      params: requestParams,
    );

    final now = DateTime.now();
    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
    final results = <NaiGeneratedImage>[];

    for (var i = 0; i < imageBytesList.length; i++) {
      final rawWithMeta = ImageMetadataService.embedNovelAiMetadata(
        pngBytes: imageBytesList[i],
        params: requestParams,
        seed: effectiveSeed,
      );
      final baseName = imageBytesList.length == 1
          ? 'nai_${timeStr}_$effectiveSeed'
          : 'nai_${timeStr}_${effectiveSeed}_${i + 1}';

      final files = await _persistImageFiles(
        rawBytes: rawWithMeta,
        saveDir: saveDir,
        baseName: baseName,
        namingContext: ImageSaveContext(
          params: requestParams,
          createdAt: now,
          seed: effectiveSeed,
        ),
        autoSave: autoSave,
        imageSaveTemplate: imageSaveTemplate,
        stripMetadata: stripMetadata,
        enableWatermark: enableWatermark,
        keepOriginalImage: keepOriginalImage,
        watermarkConfig: watermarkConfig,
        watermarkBytes: watermarkBytes,
      );
      results.add(
        await _recordGenerated(
          id: '${now.millisecondsSinceEpoch}_$i',
          createdAt: now,
          bytes: rawWithMeta,
          filePath: files.filePath,
          originalFilePath: files.originalFilePath,
          params: requestParams,
          seed: effectiveSeed,
          isUnsaved: files.isUnsaved,
        ),
      );
    }

    await _finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );

    return results;
  }
}

class NovelAiRepository extends _NovelAiRepositoryCore
    with _NovelAiRepositoryInpaintMixin, _NovelAiRepositoryUpscaleMixin {
  static const int maxLruCacheSize = 5;
  static const int maxLruCacheBytes = 64 * 1024 * 1024;
  static const String kBoardLayoutFileName =
      BoardLayoutStore.kBoardLayoutFileName;
  static const String kBoardRefsDirName = BoardLayoutStore.kBoardRefsDirName;
  static const String kCacheDirName = 'cache';

  static String cacheDirOf(String saveDir) =>
      saveDir.isEmpty ? '' : p.join(saveDir, kCacheDirName);

  static bool isCacheFilePath(String saveDir, String filePath) {
    final cacheDir = cacheDirOf(saveDir);
    return cacheDir.isNotEmpty &&
        p.equals(p.dirname(filePath), p.normalize(cacheDir));
  }

  static String thumbnailDirOf(String saveDir) =>
      p.join(cacheDirOf(saveDir), 'thumbnails');

  NovelAiRepository({
    super.service,
    super.imageEditService,
    super.rtxUpscaleService,
  });

  Future<void> saveBoardLayout(
    CanvasBoardData data, {
    required String saveDir,
    bool enabled = true,
  }) => BoardLayoutStore.saveBoardLayout(
    data,
    saveDir: saveDir,
    enabled: enabled,
  );

  Future<CanvasBoardData?> loadBoardLayout({required String saveDir}) =>
      BoardLayoutStore.loadBoardLayout(saveDir: saveDir, history: _history);

  Future<String?> writeBoardReferenceImageAsync(
    List<int> bytes, {
    required String saveDir,
    required String imageId,
    String ext = '.png',
  }) => BoardLayoutStore.writeBoardReferenceImageAsync(
    bytes,
    saveDir: saveDir,
    imageId: imageId,
    ext: ext,
  );

  String? writeBoardReferenceImage(
    List<int> bytes, {
    required String saveDir,
    required String imageId,
    String ext = '.png',
  }) => BoardLayoutStore.writeBoardReferenceImage(
    bytes,
    saveDir: saveDir,
    imageId: imageId,
    ext: ext,
  );

  /// 测试专用：直接向历史中注入图片
  @visibleForTesting
  void addImageForTesting(NaiGeneratedImage image) {
    _history.insert(0, _historySnapshot(image));
    if (image.bytes.isNotEmpty) {
      _cacheImageBytes(image.id, image.bytes);
    }
  }
}

String _encodeHistoryJson(List<Map<String, dynamic>> list) => jsonEncode(list);
