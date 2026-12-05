import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import '../models/novelai_models.dart';
import '../services/anlas_calculator.dart';
import '../services/image_metadata_service.dart';
import '../services/image_file_store.dart';
import '../services/image_save_path_service.dart';
import '../services/inpaint_service.dart';
import '../services/image_thumbnail_service.dart';
import '../services/isolated_compute.dart';
import '../services/media_store_service.dart' show MediaGalleryExportFn;
import '../services/skia_image_codec.dart' show RawRgbaImage;
import '../services/watermark_service.dart';
import '../services/novelai_service.dart';
import '../services/image_edit_service.dart';
import '../services/rtx_upscale_service.dart';

class NovelAiRepository {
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
  static const int maxLruCacheSize = 5;
  static const int maxLruCacheBytes = 64 * 1024 * 1024;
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

  NovelAiRepository({
    NovelAiService? service,
    ImageEditService? imageEditService,
    RtxUpscaleService? rtxUpscaleService,
  }) : _service = service ?? NovelAiService(),
       _imageEditService = imageEditService ?? ImageEditService(),
       _rtxUpscaleService = rtxUpscaleService ?? RtxUpscaleService(),
       _ownsService = service == null,
       _ownsImageEditService = imageEditService == null;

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
    while (_lruImageCache.length > maxLruCacheSize ||
        (_lruImageCache.length > 1 &&
            cachedImageByteCount > maxLruCacheBytes)) {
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
      if (identical(_imageLoads[image.id], task)) _imageLoads.remove(image.id);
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

  NaiGeneratedImage _historySnapshot(NaiGeneratedImage image) {
    final path = image.displayFilePath;
    return path == null || path.isEmpty
        ? image
        : image.copyWith(bytes: Uint8List(0));
  }

  /// 大画布布局持久化文件名 (与图片历史同目录)
  static const String kBoardLayoutFileName = 'canvas_board.json';

  /// 大画布参考图存子目录 (仅画布使用，不进入生图历史)
  static const String kBoardRefsDirName = 'board_refs';

  /// 工作台原图缓存子目录 (不论自动/手动保存，无水印无导出处理)
  static const String kCacheDirName = 'cache';

  /// 解析存储目录对应的缓存目录 (存储目录为空时返回空串，表示不落盘)
  static String cacheDirOf(String saveDir) =>
      saveDir.isEmpty ? '' : p.join(saveDir, kCacheDirName);

  /// 判断文件路径是否位于缓存目录内
  static bool isCacheFilePath(String saveDir, String filePath) {
    final cacheDir = cacheDirOf(saveDir);
    return cacheDir.isNotEmpty &&
        p.equals(p.dirname(filePath), p.normalize(cacheDir));
  }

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
    } catch (_) {}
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

  static String thumbnailDirOf(String saveDir) =>
      p.join(cacheDirOf(saveDir), 'thumbnails');

  /// 渐进填充缩略图，不阻塞首屏；代次校验防止切目录/删除后晚到数据复活。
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
    var changes = 0;
    for (final image in List.of(_history)) {
      if (epoch != _cacheEpoch) return;
      if (image.thumbnailBytes != null) continue;
      final path = image.displayFilePath;
      if (path == null) continue;
      final thumb = await ImageThumbnailService.load(
        sourcePath: path,
        cacheDirectory: thumbnailDirOf(saveDir),
      );
      if (epoch != _cacheEpoch) return;
      final index = _history.indexWhere((entry) => entry.id == image.id);
      if (thumb == null || index < 0) continue;
      _history[index] = _history[index].copyWith(thumbnailBytes: thumb);
      if (++changes % 4 == 0) onUpdated?.call();
    }
    if (changes % 4 != 0) onUpdated?.call();
  }

  /// 将当前历史记录保存至本地存储目录 (自动裁剪至 maxImages)。
  /// [enabled] 为 false 时删除持久化文件 (设置页关闭持久化时调用)。
  Future<void> savePersistedHistory({
    required String saveDir,
    int maxImages = 50,
    bool enabled = true,
  }) async {
    if (saveDir.isEmpty) return;
    final historyFile = File(p.join(saveDir, 'image_history.json'));
    if (!enabled) {
      if (historyFile.existsSync()) {
        try {
          historyFile.deleteSync();
        } catch (_) {}
      }
      return;
    }

    if (_history.length > maxImages) {
      final removed = _history.sublist(maxImages);
      _history.removeRange(maxImages, _history.length);
      // 淘汰工作台原图缓存，但保留正式导出文件。
      var evictedFromLru = false;
      for (final image in removed) {
        if (_lruImageCache.remove(image.id) != null) {
          evictedFromLru = true;
        }
        await _deleteImageCache(image, saveDir);
      }
      if (evictedFromLru) {
        _publishImageCache();
      }
    }

    try {
      final jsonList = _history.map((img) => img.toJson()).toList();
      await _atomicWriteString(historyFile, jsonEncode(jsonList));
    } catch (_) {}
  }

  /// 原子写入文本文件 (先写同目录 `.tmp` 并 flush，再原子重命名覆盖目标)
  Future<void> _atomicWriteString(File file, String content) async {
    final parent = file.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(file.path);
  }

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
      p.join(cacheDirOf(saveDir), p.basename(exported)),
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
        await ImageThumbnailService.remove(path, thumbnailDirOf(saveDir));
      }
      if (path != null && isCacheFilePath(saveDir, path)) {
        await _deleteIfExists(File(path));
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
        await _writeImageFile(cacheDirOf(saveDir), '$baseName.png', rawBytes);
    if (saveDir.isNotEmpty && originalPath == null) {
      throw FileSystemException('无法保存工作台原图缓存', cacheDirOf(saveDir));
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
      } catch (error) {
        debugPrint('公共图库导出失败: $error');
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
    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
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
          pngBytes: Uint8List.fromList(progress.finalImage!),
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
        if (enablePersistence && saveDir.isNotEmpty) {
          await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
        }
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
        pngBytes: Uint8List.fromList(imageBytesList[i]),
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

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }

    return results;
  }

  // --------------------------------------------------------------------------
  // 局部修复 / 焦点特写 (共享管线)
  // --------------------------------------------------------------------------

  /// 修复管线共享准备结果：几何、请求源图/蒙版、源图尺寸蒙版与生效参数
  ///
  /// generateInpaintStream 与 generateInpaint 共用这一份单一事实源：
  /// 提示词/模型/步数/CFG 覆盖链 → 源图尺寸蒙版 (画笔描边优先) →
  /// 焦点几何 (1MP 超采样) 或常规请求尺寸 (源图分辨率 64 网格对齐)。
  Future<
    ({
      NaiGenerationParams requestParams,
      int seed,
      bool isFocus,
      InpaintGeometry geometry,
      Uint8List requestSourceBytes,
      Uint8List requestMaskBytes,
      RawRgbaImage sourceMask,
      int srcW,
      int srcH,
    })
  >
  _prepareInpaintRequest({
    required Uint8List sourceImageBytes,
    required InpaintParams inpaintParams,
    required NaiGenerationParams generationParams,
  }) async {
    final effectiveSeed = generationParams.seed < 0
        ? generateRandomSeed()
        : generationParams.seed;

    final effectivePrompt = inpaintParams.useMainPrompt
        ? generationParams.prompt
        : inpaintParams.customPrompt;
    final effectiveNegative = inpaintParams.useMainNegative
        ? generationParams.negativePrompt
        : inpaintParams.customNegativePrompt;
    final effectiveModel = inpaintParams.customModel ?? generationParams.model;
    final effectiveSteps = inpaintParams.customSteps ?? generationParams.steps;
    final effectiveScale = inpaintParams.customScale ?? generationParams.scale;

    final resolvedDims = await AnlasCalculator.decodeImageDimensions(
      sourceImageBytes,
    );
    final srcW = resolvedDims?.width ?? generationParams.width;
    final srcH = resolvedDims?.height ?? generationParams.height;

    final isFocus = inpaintParams.mode == InpaintMode.focus;

    // 1. 源图尺寸蒙版：画笔描边优先；无描边时焦点模式用生效选区、
    //    常规模式无选区则整图重绘
    final sourceMask = await InpaintService.buildSourceMaskAsync(
      sourceWidth: srcW,
      sourceHeight: srcH,
      brushStrokes: inpaintParams.brushStrokes,
      selectionRect: isFocus
          ? inpaintParams.effectiveSelectionRect
          : inpaintParams.selectionRect,
    );

    // 2. 几何与请求数据
    final InpaintGeometry geometry;
    final int reqW;
    final int reqH;
    final Uint8List requestSourceBytes;
    final Uint8List requestMaskBytes;

    if (isFocus) {
      final pixelRect = Rect.fromLTWH(
        inpaintParams.effectiveSelectionRect.left * srcW,
        inpaintParams.effectiveSelectionRect.top * srcH,
        inpaintParams.effectiveSelectionRect.width * srcW,
        inpaintParams.effectiveSelectionRect.height * srcH,
      );
      geometry = InpaintService.resolveGeometry(
        sourceWidth: srcW,
        sourceHeight: srcH,
        selectionRect: pixelRect,
        contextPadding: inpaintParams.contextPadding,
      );
      final reqData = await InpaintService.prepareFocusedRequestData(
        sourceImageBytes: sourceImageBytes,
        geometry: geometry,
        sourceMask: sourceMask,
      );
      requestSourceBytes = reqData.sourceBytes;
      requestMaskBytes = reqData.maskBytes;
      reqW = geometry.requestWidth;
      reqH = geometry.requestHeight;
    } else {
      final reqSize = InpaintService.resolveStandardRequestSize(srcW, srcH);
      geometry = InpaintGeometry(
        focusBounds: Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        contextCrop: Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        requestWidth: reqSize.width,
        requestHeight: reqSize.height,
        scale: 1.0,
      );
      final reqData = await InpaintService.prepareStandardRequestData(
        sourceImageBytes: sourceImageBytes,
        requestWidth: reqSize.width,
        requestHeight: reqSize.height,
        sourceMask: sourceMask,
      );
      requestSourceBytes = reqData.sourceBytes;
      requestMaskBytes = reqData.maskBytes;
      reqW = reqSize.width;
      reqH = reqSize.height;
    }

    final requestParams = generationParams.copyWith(
      prompt: effectivePrompt,
      negativePrompt: effectiveNegative,
      model: effectiveModel,
      steps: effectiveSteps,
      scale: effectiveScale,
      width: reqW,
      height: reqH,
      seed: effectiveSeed,
    );

    return (
      requestParams: requestParams,
      seed: effectiveSeed,
      isFocus: isFocus,
      geometry: geometry,
      requestSourceBytes: requestSourceBytes,
      requestMaskBytes: requestMaskBytes,
      sourceMask: sourceMask,
      srcW: srcW,
      srcH: srcH,
    );
  }

  /// 将生成补丁按蒙版回贴合成并嵌入元数据
  Future<Uint8List> _compositeInpaintResult({
    required Uint8List sourceImageBytes,
    required ({
      NaiGenerationParams requestParams,
      int seed,
      bool isFocus,
      InpaintGeometry geometry,
      Uint8List requestSourceBytes,
      Uint8List requestMaskBytes,
      RawRgbaImage sourceMask,
      int srcW,
      int srcH,
    })
    prepared,
    required Uint8List generatedBytes,
  }) async {
    final compositedBytes = prepared.isFocus
        ? await InpaintService.compositeFocusedResult(
            originalSourceBytes: sourceImageBytes,
            generatedPatchBytes: generatedBytes,
            geometry: prepared.geometry,
            sourceMask: prepared.sourceMask,
          )
        : await InpaintService.compositeStandardResult(
            originalSourceBytes: sourceImageBytes,
            generatedImageBytes: generatedBytes,
            maskBytes: prepared.requestMaskBytes,
          );

    return ImageMetadataService.embedNovelAiMetadata(
      pngBytes: compositedBytes,
      params: prepared.requestParams.copyWith(
        width: prepared.srcW,
        height: prepared.srcH,
      ),
      seed: prepared.seed,
    );
  }

  /// 修复 / AI 编辑结果统一落盘入史 (原图缓存与正式导出分离)
  ///
  /// [filePrefix] 与 [isAiEdited] 区分 NovelAI 修复与外部绘图模型整图编辑。
  Future<NaiGeneratedImage> _persistInpaintResult({
    required List<int> rawFinal,
    required NaiGenerationParams requestParams,
    required int seed,
    required int srcW,
    required int srcH,
    required String saveDir,
    required bool enablePersistence,
    required int maxImages,
    required bool stripMetadata,
    required bool enableWatermark,
    required bool keepOriginalImage,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    required bool autoSave,
    String imageSaveTemplate = '',
    String filePrefix = 'nai_inpaint',
    String? outputModel,
    bool isAiEdited = false,
  }) async {
    final now = DateTime.now();
    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
    final displayParams = requestParams.copyWith(width: srcW, height: srcH);

    final files = await _persistImageFiles(
      rawBytes: rawFinal,
      saveDir: saveDir,
      baseName: '${filePrefix}_${timeStr}_$seed',
      namingContext: ImageSaveContext(
        params: displayParams,
        createdAt: now,
        seed: seed,
        prefix: filePrefix,
        outputModel: outputModel,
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
      id: '${now.millisecondsSinceEpoch}_inpaint',
      createdAt: now,
      bytes: rawFinal,
      filePath: files.filePath,
      originalFilePath: files.originalFilePath,
      params: displayParams,
      seed: seed,
      isUnsaved: files.isUnsaved,
      isInpainted: !isAiEdited,
      isAiEdited: isAiEdited,
      outputModel: outputModel,
    );

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return generatedImage;
  }

  /// 执行局部修复 / 焦点特写流式生成
  Stream<NaiStreamProgress> generateInpaintStream({
    required String apiKey,
    required Uint8List sourceImageBytes,
    required InpaintParams inpaintParams,
    required NaiGenerationParams generationParams,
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
    final prepared = await _prepareInpaintRequest(
      sourceImageBytes: sourceImageBytes,
      inpaintParams: inpaintParams,
      generationParams: generationParams,
    );

    final stream = _service.generateInfillStream(
      apiKey: apiKey,
      params: prepared.requestParams,
      sourceBytes: prepared.requestSourceBytes,
      maskBytes: prepared.requestMaskBytes,
      requestWidth: prepared.requestParams.width,
      requestHeight: prepared.requestParams.height,
      strength: inpaintParams.strength,
      noise: inpaintParams.noise,
    );

    await for (final progress in stream) {
      if (progress.isFinal && progress.finalImage != null) {
        final rawFinal = await _compositeInpaintResult(
          sourceImageBytes: sourceImageBytes,
          prepared: prepared,
          generatedBytes: Uint8List.fromList(progress.finalImage!),
        );
        final generatedImage = await _persistInpaintResult(
          rawFinal: rawFinal,
          requestParams: prepared.requestParams,
          seed: prepared.seed,
          srcW: prepared.srcW,
          srcH: prepared.srcH,
          saveDir: saveDir,
          enablePersistence: enablePersistence,
          maxImages: maxImages,
          stripMetadata: stripMetadata,
          enableWatermark: enableWatermark,
          keepOriginalImage: keepOriginalImage,
          watermarkConfig: watermarkConfig,
          watermarkBytes: watermarkBytes,
          autoSave: autoSave,
          imageSaveTemplate: imageSaveTemplate,
        );
        yield NaiStreamProgress.finalResult(
          finalImage: rawFinal,
          generatedImage: generatedImage,
          totalSteps: prepared.requestParams.steps,
        );
      } else {
        yield progress;
      }
    }
  }

  /// 执行局部修复 / 焦点特写生成 (标准归档模式)
  Future<NaiGeneratedImage> generateInpaint({
    required String apiKey,
    required Uint8List sourceImageBytes,
    required InpaintParams inpaintParams,
    required NaiGenerationParams generationParams,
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
    final prepared = await _prepareInpaintRequest(
      sourceImageBytes: sourceImageBytes,
      inpaintParams: inpaintParams,
      generationParams: generationParams,
    );

    final imageBytesList = await _service.generateInfill(
      apiKey: apiKey,
      params: prepared.requestParams,
      sourceBytes: prepared.requestSourceBytes,
      maskBytes: prepared.requestMaskBytes,
      requestWidth: prepared.requestParams.width,
      requestHeight: prepared.requestParams.height,
      strength: inpaintParams.strength,
      noise: inpaintParams.noise,
    );

    if (imageBytesList.isEmpty) {
      throw StateError('局部重绘未返回有效图像。');
    }

    final rawFinal = await _compositeInpaintResult(
      sourceImageBytes: sourceImageBytes,
      prepared: prepared,
      generatedBytes: imageBytesList.first,
    );

    return _persistInpaintResult(
      rawFinal: rawFinal,
      requestParams: prepared.requestParams,
      seed: prepared.seed,
      srcW: prepared.srcW,
      srcH: prepared.srcH,
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
      autoSave: autoSave,
      imageSaveTemplate: imageSaveTemplate,
    );
  }

  /// AI 整图编辑：把整张图片发给外部绘图模型 (如 nano banana) 按指令重绘
  ///
  /// 不消耗 Anlas 点数 (计费走绘图模型供应商)，结果带 isAiEdited 标记入史。
  Future<NaiGeneratedImage> editImageAi({
    required LlmProviderConfig provider,
    required String modelId,
    required String prompt,
    required Uint8List sourceImageBytes,
    required NaiGenerationParams generationParams,
    String aspectRatio = '',
    String imageResolution = '',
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
    if (prompt.trim().isEmpty) {
      throw StateError('请输入 AI 整图编辑的修改指令。');
    }

    final result = await _imageEditService.editImage(
      baseUrl: provider.baseUrl,
      apiKey: provider.apiKey,
      modelId: modelId,
      prompt: prompt.trim(),
      imageBytes: sourceImageBytes,
      aspectRatio: aspectRatio,
      imageResolution: imageResolution,
    );

    // 以真实字节解码分辨率为准 (导入图 / 修复图 params 可能是假宽高)
    final dims = await AnlasCalculator.decodeImageDimensions(result.imageBytes);
    final srcW = dims?.width ?? generationParams.width;
    final srcH = dims?.height ?? generationParams.height;

    final displayParams = generationParams.copyWith(
      prompt: prompt.trim(),
      width: srcW,
      height: srcH,
    );
    final seed = generateRandomSeed();

    return _persistInpaintResult(
      rawFinal: result.imageBytes,
      requestParams: displayParams,
      seed: seed,
      srcW: srcW,
      srcH: srcH,
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
      autoSave: autoSave,
      imageSaveTemplate: imageSaveTemplate,
      filePrefix: 'nai_ai_edit',
      outputModel: modelId,
      isAiEdited: true,
    );
  }

  /// 图像超分放大：默认官方接口；rtxScale 指定 Windows 本地 2×/4×。
  /// 两种后端复用原图缓存、导出处理、命名与历史管线。
  Future<NaiGeneratedImage> upscale({
    required String apiKey,
    required NaiGeneratedImage sourceImage,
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
    int? rtxScale,
  }) async {
    final rtxEpoch = rtxScale == null ? null : _rtxEpoch;
    final srcBytes = sourceImage.bytes.isNotEmpty
        ? sourceImage.bytes
        : (await loadHistoryImageBytes(sourceImage) ?? sourceImage.bytes);
    _checkRtxEpoch(rtxEpoch);
    if (srcBytes.isEmpty) {
      throw const RtxUpscaleException('Source image is missing or empty');
    }
    final resultBytes = rtxScale == null
        ? await _service.upscaleImage(apiKey: apiKey, imageBytes: srcBytes)
        : await _rtxUpscaleService.upscale(srcBytes, scale: rtxScale);

    // 新超分不再接受 scale 参数：以解码出的真实输出尺寸为准
    final resultDims = await AnlasCalculator.decodeImageDimensions(resultBytes);
    if (resultDims == null) {
      throw const RtxUpscaleException('Cannot decode upscaled image');
    }
    final outWidth = resultDims.width;
    final outHeight = resultDims.height;
    final displayParams = sourceImage.params.copyWith(
      width: outWidth,
      height: outHeight,
    );
    final upscaledBytes = rtxScale == null
        ? resultBytes
        : ImageMetadataService.embedNovelAiMetadata(
            pngBytes: resultBytes,
            params: displayParams,
            seed: sourceImage.seed,
          );
    // 松手/关闭期间取消也覆盖懒加载与输出解码阶段；落盘开始后为提交阶段。
    _checkRtxEpoch(rtxEpoch);
    final prefix = rtxScale == null ? 'nai_upscaled' : 'rtx_upscaled';
    final now = DateTime.now();
    final baseName =
        '${prefix}_${now.microsecondsSinceEpoch}_${sourceImage.seed}';

    final files = await _persistImageFiles(
      rawBytes: upscaledBytes,
      saveDir: saveDir,
      baseName: baseName,
      namingContext: ImageSaveContext(
        params: sourceImage.params.copyWith(width: outWidth, height: outHeight),
        createdAt: now,
        seed: sourceImage.seed,
        prefix: prefix,
        outputModel: sourceImage.outputModel,
      ),
      autoSave: autoSave,
      imageSaveTemplate: imageSaveTemplate,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
    );

    final thumb = files.originalFilePath == null
        ? await ImageThumbnailService.fromBytes(upscaledBytes)
        : await ImageThumbnailService.load(
            sourcePath: files.originalFilePath!,
            cacheDirectory: p.join(
              p.dirname(files.originalFilePath!),
              'thumbnails',
            ),
            sourceBytes: upscaledBytes,
          );

    final upscaledImage = NaiGeneratedImage(
      id: '${rtxScale == null ? 'nai' : 'rtx'}_${now.microsecondsSinceEpoch}_upscaled',
      bytes: upscaledBytes,
      thumbnailBytes: thumb,
      localFilePath: files.filePath,
      originalFilePath: files.originalFilePath,
      params: sourceImage.params.copyWith(width: outWidth, height: outHeight),
      outputModel: sourceImage.outputModel,
      createdAt: now,
      seed: sourceImage.seed,
      isOpusFree: false,
      isImportedReference: sourceImage.isImportedReference,
      isUpscaled: true,
      isUnsaved: files.isUnsaved,
    );

    _cacheImageBytes(upscaledImage.id, upscaledBytes);
    _history.insert(0, _historySnapshot(upscaledImage));

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }

    return upscaledImage;
  }

  /// 手动保存未保存 (缓存) 图片到本地存储目录 (自动保存关闭时画板保存按钮专用)。
  ///
  /// 按全局导出设置处理元数据与水印后写入存储目录，保留原图缓存，
  /// 并把历史条目标记为已保存；返回更新后的图片 (未找到或无存储目录时返回 null)。
  Future<NaiGeneratedImage?> saveUnsavedImageToDisk({
    required String imageId,
    required String saveDir,
    String imageSaveTemplate = '',
    bool enablePersistence = true,
    int maxImages = 50,
    bool stripMetadata = false,
    bool enableWatermark = false,
    bool keepOriginalImage = false,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
  }) async {
    final index = _history.indexWhere((img) => img.id == imageId);
    if (index < 0) return null;

    final image = _history[index];
    if (!image.isUnsaved) return image;
    if (saveDir.isEmpty) return null;

    final now = DateTime.now();
    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
    final baseName = 'nai_${timeStr}_${image.seed}';
    final rawBytes = image.bytes.isNotEmpty
        ? image.bytes
        : (await loadHistoryImageBytes(image) ?? image.bytes);

    if (rawBytes.isEmpty) return null;
    final existingPath = image.displayFilePath;
    final files = await _persistImageFiles(
      rawBytes: rawBytes,
      saveDir: saveDir,
      baseName: baseName,
      namingContext: ImageSaveContext.fromImage(image),
      autoSave: true,
      imageSaveTemplate: imageSaveTemplate,
      stripMetadata: stripMetadata,
      enableWatermark: enableWatermark,
      keepOriginalImage: keepOriginalImage,
      watermarkConfig: watermarkConfig,
      watermarkBytes: watermarkBytes,
      existingOriginalPath:
          existingPath != null &&
              isCacheFilePath(saveDir, existingPath) &&
              File(existingPath).existsSync()
          ? existingPath
          : null,
    );
    if (files.isUnsaved) return null;
    final updated = image.copyWith(
      bytes: rawBytes,
      localFilePath: files.filePath,
      originalFilePath: files.originalFilePath,
      isUnsaved: false,
    );
    _history[index] = _historySnapshot(updated);
    _cacheImageBytes(updated.id, rawBytes);

    if (enablePersistence) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return updated;
  }

  /// 查询 Danbooru Tag 建议
  Future<List<NaiTagSuggestion>> suggestTags({
    required String apiKey,
    required String query,
    NaiModel model = NaiModel.v5Full,
  }) async {
    return await _service.suggestTags(
      apiKey: apiKey,
      query: query,
      model: model,
    );
  }

  /// 查询账号体力池
  Future<NaiAccountInfo> fetchAccountInfo({required String apiKey}) async {
    return await _service.fetchAccountInfo(apiKey: apiKey);
  }

  /// 更新指定图片的批注列表并自动落盘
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
    _history[index] = _historySnapshot(updated);

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return updated;
  }

  /// 将外部导入图片直接放入工作台画板与历史记录 (原图存入 cache 且标记为未保存，
  /// 供直接加水印、保存/导出、超分放大或查看调色盘，不覆盖目标导出目录)
  Future<NaiGeneratedImage> importImageToCanvas({
    required Uint8List bytes,
    required int width,
    required int height,
    required String saveDir,
    String? originalFileName,
    bool enablePersistence = true,
    int maxImages = 50,
  }) async {
    final now = DateTime.now();
    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
    final rawExt = originalFileName != null && originalFileName.contains('.')
        ? p.extension(originalFileName).toLowerCase()
        : '.png';
    final ext = rawExt.isNotEmpty && rawExt.length <= 6 ? rawExt : '.png';
    final id = 'import_${now.microsecondsSinceEpoch}';
    final cacheFileName =
        'nai_import_${timeStr}_${now.millisecondsSinceEpoch % 10000}$ext';
    final cachePath = saveDir.isNotEmpty
        ? await _writeImageFile(cacheDirOf(saveDir), cacheFileName, bytes)
        : null;

    final image = await _recordGenerated(
      id: id,
      bytes: bytes,
      filePath: cachePath,
      originalFilePath: cachePath,
      params: NaiGenerationParams(
        prompt: originalFileName?.trim() ?? '',
        width: width > 0 ? width : 1024,
        height: height > 0 ? height : 1024,
      ),
      outputModel: 'import',
      seed: -1,
      createdAt: now,
      isUnsaved: true,
      isImportedReference: true,
    );

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }
    return image;
  }

  /// 导入外部参考图片 (从外部拖入、粘贴或文件选择) 并写入历史记录
  Future<NaiGeneratedImage> importReferenceImage({
    required List<int> bytes,
    required int width,
    required int height,
    required String saveDir,
    String? originalFileName,
    bool enablePersistence = true,
    int maxImages = 50,
  }) async {
    final now = DateTime.now();
    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
    final ext = originalFileName != null && originalFileName.contains('.')
        ? p.extension(originalFileName)
        : '.png';
    final fileName =
        'nai_ref_${timeStr}_${now.millisecondsSinceEpoch % 10000}$ext';

    final filePath = await _writeImageFile(saveDir, fileName, bytes);
    final uBytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

    final image = NaiGeneratedImage(
      id: 'ref_${now.millisecondsSinceEpoch}',
      bytes: uBytes,
      localFilePath: filePath,
      params: NaiGenerationParams(
        prompt: '导入参考图',
        width: width > 0 ? width : 1024,
        height: height > 0 ? height : 1024,
      ),
      createdAt: now,
      seed: -1,
      isOpusFree: false,
      isImportedReference: true,
    );

    _history.insert(0, _historySnapshot(image));
    _cacheImageBytes(image.id, uBytes);

    if (enablePersistence && saveDir.isNotEmpty) {
      await savePersistedHistory(saveDir: saveDir, maxImages: maxImages);
    }

    return image;
  }

  /// 从历史记录中删除单张图片，同步更新持久化 JSON，并可选择是否删除本地文件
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
      _publishImageCache();
    }
    final removedImage = _history.removeAt(index);
    await _deleteImageCache(removedImage, saveDir);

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

  /// 清理历史 (传 saveDir 时一并删除持久化索引文件)
  void clearHistory({String? saveDir}) {
    _history.clear();
    _clearImageCache();
    if (saveDir != null && saveDir.isNotEmpty) {
      final historyFile = File(p.join(saveDir, 'image_history.json'));
      if (historyFile.existsSync()) {
        try {
          historyFile.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// 一键清空全部历史图片：清空内存历史并移除持久化索引。
  ///
  /// [autoSave] 为 true (自动保存开启) 时仅清空界面记录，本地已保存的
  /// 图片文件全部保留；为 false (手动保存模式) 时一并删除缓存目录中的
  /// 未保存图片 (右键菜单「清空历史记录」专用)。
  Future<void> clearAllHistory({
    String? saveDir,
    bool enablePersistence = true,
    bool autoSave = false,
  }) async {
    if (saveDir != null && saveDir.isNotEmpty && !autoSave) {
      await _deleteIfExists(Directory(cacheDirOf(saveDir)));
    }
    clearHistory(saveDir: (enablePersistence ? saveDir : null));
  }

  // ==================== 自由大画布布局持久化 ====================

  /// 将大画布布局 (节点位置尺寸/便利贴/连线/视口) 写入 canvas_board.json
  ///
  /// [enabled] 为 false 时删除布局文件与 board_refs 目录 (关闭持久化时调用)。
  /// 同时清理 board_refs 下不再被任何节点引用的孤立参考图文件。
  Future<void> saveBoardLayout(
    CanvasBoardData data, {
    required String saveDir,
    bool enabled = true,
  }) async {
    if (saveDir.isEmpty) return;
    final layoutFile = File(p.join(saveDir, kBoardLayoutFileName));
    if (!enabled) {
      await _deleteIfExists(layoutFile);
      await _deleteIfExists(Directory(p.join(saveDir, kBoardRefsDirName)));
      return;
    }

    try {
      await _atomicWriteString(layoutFile, jsonEncode(data.toJson()));
      await _pruneBoardRefs(data, saveDir);
    } catch (_) {}
  }

  /// 从 canvas_board.json 恢复大画布布局。
  ///
  /// 图片节点优先按 imageId 从历史记录解析 (主图与历史生图)；
  /// 不在历史里的参考图按 imageFilePath + imageMeta 从磁盘重建。
  Future<CanvasBoardData?> loadBoardLayout({required String saveDir}) async {
    if (saveDir.isEmpty) return null;
    final layoutFile = File(p.join(saveDir, kBoardLayoutFileName));
    if (!layoutFile.existsSync()) return null;

    try {
      final decoded = jsonDecode(await layoutFile.readAsString());
      if (decoded is! Map<String, dynamic>) return null;

      final rawImages = decoded['imageNodes'];
      if (rawImages is! List) return null;
      final imageMap = {for (final img in _history) img.id: img};

      final imageNodes = <CanvasImageNode>[];
      for (final raw in rawImages) {
        if (raw is! Map<String, dynamic>) continue;
        final imgId = raw['imageId'] as String? ?? raw['id'] as String?;
        final image = imageMap[imgId] ?? await _rebuildBoardImageFromFile(raw);
        if (image == null) continue;
        try {
          imageNodes.add(CanvasImageNode.fromJson(raw, image: image));
        } catch (_) {}
      }

      final rawNotes = decoded['noteNodes'];
      final noteNodes = rawNotes is List
          ? rawNotes
                .whereType<Map<String, dynamic>>()
                .map(CanvasNoteNode.fromJson)
                .toList()
          : <CanvasNoteNode>[];

      final rawLinks = decoded['imageLinks'];
      final imageLinks = rawLinks is List
          ? rawLinks
                .whereType<Map<String, dynamic>>()
                .map(CanvasImageLink.fromJson)
                .where(
                  (l) =>
                      l.sourceImageId.isNotEmpty &&
                      l.targetImageId.isNotEmpty &&
                      l.targetAnnotationId.isNotEmpty,
                )
                .toList()
          : <CanvasImageLink>[];

      return CanvasBoardData(
        imageNodes: imageNodes,
        noteNodes: noteNodes,
        imageLinks: imageLinks,
        viewScale: (decoded['viewScale'] as num?)?.toDouble() ?? 1.0,
        viewTx: (decoded['viewTx'] as num?)?.toDouble() ?? 0.0,
        viewTy: (decoded['viewTy'] as num?)?.toDouble() ?? 0.0,
      );
    } catch (_) {
      return null;
    }
  }

  /// 按节点 JSON 中的文件路径与元信息重建参考图 (不在历史记录里的画布参考图)
  Future<NaiGeneratedImage?> _rebuildBoardImageFromFile(
    Map<String, dynamic> raw,
  ) async {
    final filePath =
        raw['imageOriginalFilePath'] as String? ??
        raw['imageFilePath'] as String?;
    if (filePath == null || filePath.isEmpty) return null;
    final file = File(filePath);
    if (!file.existsSync()) return null;

    try {
      final meta = (raw['imageMeta'] as Map?)?.cast<String, dynamic>() ?? {};
      final createdAtStr = meta['createdAt'] as String?;
      final imgId = raw['imageId'] as String? ?? raw['id'] as String? ?? '';
      return NaiGeneratedImage(
        id: imgId.isNotEmpty
            ? imgId
            : 'ref-${DateTime.now().millisecondsSinceEpoch}',
        bytes: Uint8List(0),
        localFilePath: raw['imageFilePath'] as String?,
        originalFilePath: raw['imageOriginalFilePath'] as String?,
        params: NaiGenerationParams(
          prompt: meta['prompt'] as String? ?? '参考图',
          width: (meta['width'] as num?)?.toInt() ?? 1024,
          height: (meta['height'] as num?)?.toInt() ?? 1024,
        ),
        createdAt: createdAtStr != null
            ? (DateTime.tryParse(createdAtStr) ?? DateTime.now())
            : DateTime.now(),
        seed: (meta['seed'] as num?)?.toInt() ?? -1,
        isOpusFree: false,
        isImportedReference: meta['isImportedReference'] as bool? ?? true,
      );
    } catch (_) {
      return null;
    }
  }

  /// 把参考图字节写入 board_refs 子目录 (纯画布卡片，不进生图历史)
  String? writeBoardReferenceImage(
    List<int> bytes, {
    required String saveDir,
    required String imageId,
    String ext = '.png',
  }) {
    if (saveDir.isEmpty || bytes.isEmpty) return null;
    final refsDir = Directory(p.join(saveDir, kBoardRefsDirName));
    if (!refsDir.existsSync()) {
      refsDir.createSync(recursive: true);
    }
    final safeId = imageId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final normalizedExt = ext.startsWith('.') ? ext : '.$ext';
    final filePath = p.join(refsDir.path, '$safeId$normalizedExt');
    try {
      File(filePath).writeAsBytesSync(bytes);
      return filePath;
    } catch (_) {
      return null;
    }
  }

  /// 清理 board_refs 下不再被任何画布节点引用的孤立参考图文件
  Future<void> _pruneBoardRefs(CanvasBoardData data, String saveDir) async {
    final refsDir = Directory(p.join(saveDir, kBoardRefsDirName));
    if (!refsDir.existsSync()) return;
    final referenced = <String>{};
    for (final node in data.imageNodes) {
      final path = node.image.localFilePath;
      if (path != null &&
          path.isNotEmpty &&
          p.equals(p.dirname(path), refsDir.path)) {
        referenced.add(p.normalize(path));
      }
    }
    try {
      await for (final entity in refsDir.list()) {
        if (entity is! File) continue;
        if (!referenced.contains(p.normalize(entity.path))) {
          await _deleteIfExists(entity);
        }
      }
    } catch (_) {}
  }

  Future<void> _deleteIfExists(FileSystemEntity entity) async {
    try {
      if (entity.existsSync()) {
        await entity.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// 测试专用：直接向历史中注入图片
  @visibleForTesting
  void addImageForTesting(NaiGeneratedImage image) {
    _history.insert(0, _historySnapshot(image));
    if (image.bytes.isNotEmpty) {
      _cacheImageBytes(image.id, image.bytes);
    }
  }
}
