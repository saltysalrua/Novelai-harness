import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/board_layout_store.dart';
import 'package:novelai_harness/data/repositories/novelai/novelai_history_store.dart';
import 'package:novelai_harness/data/repositories/novelai/novelai_inpaint_flow.dart';
import 'package:novelai_harness/data/repositories/novelai/novelai_upscale_flow.dart';
import 'package:novelai_harness/data/services/image_edit_service.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/image_save_path_service.dart';
import 'package:novelai_harness/data/services/inpaint_service.dart';
import 'package:novelai_harness/data/services/media_store_service.dart'
    show MediaGalleryExportFn;
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/rtx_upscale_service.dart';

export 'package:novelai_harness/data/repositories/board_layout_store.dart';
export 'package:novelai_harness/data/repositories/novelai/novelai_inpaint_flow.dart'
    show AiImageEditOutcome;

class NovelAiRepository {
  static const int maxLruCacheSize = NovelAiHistoryStore.maxLruCacheSize;
  static const int maxLruCacheBytes = NovelAiHistoryStore.maxLruCacheBytes;
  static const String kBoardLayoutFileName =
      BoardLayoutStore.kBoardLayoutFileName;
  static const String kBoardRefsDirName = BoardLayoutStore.kBoardRefsDirName;
  static const String kCacheDirName = NovelAiHistoryStore.kCacheDirName;

  static String cacheDirOf(String saveDir) =>
      NovelAiHistoryStore.cacheDirOf(saveDir);

  static bool isCacheFilePath(String saveDir, String filePath) =>
      NovelAiHistoryStore.isCacheFilePath(saveDir, filePath);

  static String thumbnailDirOf(String saveDir) =>
      NovelAiHistoryStore.thumbnailDirOf(saveDir);

  NovelAiRepository({
    NovelAiService? service,
    ImageEditService? imageEditService,
    RtxUpscaleService? rtxUpscaleService,
  }) : _service = service ?? NovelAiService(),
       _imageEditService = imageEditService ?? ImageEditService(),
       _rtxUpscaleService = rtxUpscaleService ?? RtxUpscaleService(),
       _ownsService = service == null,
       _ownsImageEditService = imageEditService == null {
    _inpaintFlow = NovelAiInpaintFlow(
      service: _service,
      imageEditService: _imageEditService,
      historyStore: _historyStore,
      resolveFocusedGeometry: _resolveFocusedGeometry,
      makeStandardGeometry: _makeStandardGeometry,
    );
    _upscaleFlow = NovelAiUpscaleFlow(
      service: _service,
      rtxUpscaleService: _rtxUpscaleService,
      historyStore: _historyStore,
    );
  }

  final NovelAiService _service;
  final ImageEditService _imageEditService;
  final RtxUpscaleService _rtxUpscaleService;
  final bool _ownsService;
  final bool _ownsImageEditService;
  final NovelAiHistoryStore _historyStore = NovelAiHistoryStore();
  late final NovelAiInpaintFlow _inpaintFlow;
  late final NovelAiUpscaleFlow _upscaleFlow;
  bool _disposed = false;

  static InpaintGeometry _resolveFocusedGeometry({
    required int sourceWidth,
    required int sourceHeight,
    required InpaintParams inpaintParams,
  }) {
    final pixelRect = Rect.fromLTWH(
      inpaintParams.effectiveSelectionRect.left * sourceWidth,
      inpaintParams.effectiveSelectionRect.top * sourceHeight,
      inpaintParams.effectiveSelectionRect.width * sourceWidth,
      inpaintParams.effectiveSelectionRect.height * sourceHeight,
    );
    return InpaintService.resolveGeometry(
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      selectionRect: pixelRect,
      contextPadding: inpaintParams.contextPadding,
    );
  }

  static InpaintGeometry _makeStandardGeometry({
    required int sourceWidth,
    required int sourceHeight,
    required int requestWidth,
    required int requestHeight,
  }) {
    final bounds = Rect.fromLTWH(
      0,
      0,
      sourceWidth.toDouble(),
      sourceHeight.toDouble(),
    );
    return InpaintGeometry(
      focusBounds: bounds,
      contextCrop: bounds,
      requestWidth: requestWidth,
      requestHeight: requestHeight,
      scale: 1.0,
    );
  }

  bool get supportsRtxUpscale => _upscaleFlow.supportsRtxUpscale;

  void cancelRtxUpscale() => _upscaleFlow.cancelRtxUpscale();

  ValueNotifier<Map<String, Uint8List>> get imageBytesNotifier =>
      _historyStore.imageBytesNotifier;

  MediaGalleryExportFn? get galleryExportFn => _historyStore.galleryExportFn;
  set galleryExportFn(MediaGalleryExportFn? value) =>
      _historyStore.galleryExportFn = value;

  List<NaiGeneratedImage> get history => _historyStore.history;

  Map<String, Uint8List> get lruImageCache => _historyStore.lruImageCache;

  int get cachedImageByteCount => _historyStore.cachedImageByteCount;

  /// 中止尚未开始的后台缩略图渐进解码与旧代次读图写入（关闭窗口前调用，避免空等几十张缩略图）。
  void cancelPendingImageLoads() => _historyStore.cancelPendingImageLoads();

  Future<void> flushPendingImageLoads() =>
      _historyStore.flushPendingImageLoads();

  /// 释放仓储自建的网络客户端与大图缓存通知器；外部注入的服务不越权关闭。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelRtxUpscale();
    if (_ownsService) _service.close();
    if (_ownsImageEditService) _imageEditService.close();
    _historyStore.dispose();
  }

  /// 内存告警或切后台时清空内存原图 LRU 缓存并推进代次，丢弃晚到读图回填；
  /// 不删除未落盘历史项的内存字节，也不影响进行中的生图并发锁。
  void evictImageCache() => _historyStore.evictImageCache();

  /// 按需异步加载历史大图完整字节 (优先内存 LRU 缓存，未命中时按磁盘路径加载)
  Future<Uint8List?> loadHistoryImageBytes(NaiGeneratedImage image) =>
      _historyStore.loadHistoryImageBytes(image);

  /// 从本地存储目录加载持久化的图像历史记录 (后台 Isolate 读 JSON 元信息并校验文件存在性，大图按需懒加载)
  Future<List<NaiGeneratedImage>> loadPersistedHistory({
    required String saveDir,
    int maxImages = 50,
    bool includeThumbnails = true,
  }) => _historyStore.loadPersistedHistory(
    saveDir: saveDir,
    maxImages: maxImages,
    includeThumbnails: includeThumbnails,
  );

  /// 渐进填充缩略图，不阻塞首屏；代次校验防止切目录/删除后晚到数据复活。
  Future<void> loadHistoryThumbnails({
    required String saveDir,
    VoidCallback? onUpdated,
  }) => _historyStore.loadHistoryThumbnails(
    saveDir: saveDir,
    onUpdated: onUpdated,
  );

  /// 独立于磁盘持久化的内存历史裁剪。
  Future<void> trimHistory({int maxImages = 50, String saveDir = ''}) =>
      _historyStore.trimHistory(maxImages: maxImages, saveDir: saveDir);

  /// 将当前历史记录保存至本地存储目录 (自动裁剪至 maxImages)。
  /// [enabled] 为 false 时删除持久化文件 (设置页关闭持久化时调用)，同时仍执行内存裁剪。
  Future<void> savePersistedHistory({
    required String saveDir,
    int maxImages = 50,
    bool enabled = true,
  }) => _historyStore.savePersistedHistory(
    saveDir: saveDir,
    maxImages: maxImages,
    enabled: enabled,
  );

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

  /// 查询 Danbooru Tag 建议
  Future<List<NaiTagSuggestion>> suggestTags({
    required String apiKey,
    required String query,
    NaiModel model = NaiModel.v5Full,
  }) => _service.suggestTags(apiKey: apiKey, query: query, model: model);

  /// 查询账号体力池
  Future<NaiAccountInfo> fetchAccountInfo({required String apiKey}) =>
      _service.fetchAccountInfo(apiKey: apiKey);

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

        final files = await _historyStore.persistImageFiles(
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
        final generatedImage = await _historyStore.recordGenerated(
          id: '${now.millisecondsSinceEpoch}_0',
          createdAt: now,
          bytes: rawFinal,
          filePath: files.filePath,
          originalFilePath: files.originalFilePath,
          params: requestParams,
          seed: effectiveSeed,
          isUnsaved: files.isUnsaved,
        );
        await _historyStore.finalizeHistoryUpdate(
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

      final files = await _historyStore.persistImageFiles(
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
        await _historyStore.recordGenerated(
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

    await _historyStore.finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );

    return results;
  }

  /// 流式局部重绘 / 焦点特写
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
  }) => _inpaintFlow.generateInpaintStream(
    apiKey: apiKey,
    sourceImageBytes: sourceImageBytes,
    inpaintParams: inpaintParams,
    generationParams: generationParams,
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

  /// 非流式局部重绘 / 焦点特写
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
  }) => _inpaintFlow.generateInpaint(
    apiKey: apiKey,
    sourceImageBytes: sourceImageBytes,
    inpaintParams: inpaintParams,
    generationParams: generationParams,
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

  /// AI 整图编辑批次 (支持多 PNG 图层拆分入史、SVG 旁路落盘与多轮会话 ID)
  Future<AiImageEditOutcome> editImageAiBatch({
    required LlmProviderConfig provider,
    required String modelId,
    required String prompt,
    required Uint8List sourceImageBytes,
    required NaiGenerationParams generationParams,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
    String thinkingLevel = '',
    String? previousInteractionId,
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
  }) => _inpaintFlow.editImageAiBatch(
    provider: provider,
    modelId: modelId,
    prompt: prompt,
    sourceImageBytes: sourceImageBytes,
    generationParams: generationParams,
    aspectRatio: aspectRatio,
    imageResolution: imageResolution,
    task: task,
    transparentBackground: transparentBackground,
    thinkingLevel: thinkingLevel,
    previousInteractionId: previousInteractionId,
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

  /// AI 整图编辑单图便捷入口
  Future<NaiGeneratedImage> editImageAi({
    required LlmProviderConfig provider,
    required String modelId,
    required String prompt,
    required Uint8List sourceImageBytes,
    required NaiGenerationParams generationParams,
    String aspectRatio = '',
    String imageResolution = '',
    AiImageEditTask task = AiImageEditTask.edit,
    bool transparentBackground = false,
    String thinkingLevel = '',
    String? previousInteractionId,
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
  }) => _inpaintFlow.editImageAi(
    provider: provider,
    modelId: modelId,
    prompt: prompt,
    sourceImageBytes: sourceImageBytes,
    generationParams: generationParams,
    aspectRatio: aspectRatio,
    imageResolution: imageResolution,
    task: task,
    transparentBackground: transparentBackground,
    thinkingLevel: thinkingLevel,
    previousInteractionId: previousInteractionId,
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

  /// 图像超分放大：默认官方接口；rtxScale 指定 Windows 本地 2×/4×。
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
  }) => _upscaleFlow.upscale(
    apiKey: apiKey,
    sourceImage: sourceImage,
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
    rtxScale: rtxScale,
  );

  /// 手动保存未保存 (缓存) 图片到本地存储目录 (自动保存关闭时画板保存按钮专用)。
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
    Uint8List? fallbackBytes,
  }) => _upscaleFlow.saveUnsavedImageToDisk(
    imageId: imageId,
    saveDir: saveDir,
    imageSaveTemplate: imageSaveTemplate,
    enablePersistence: enablePersistence,
    maxImages: maxImages,
    stripMetadata: stripMetadata,
    enableWatermark: enableWatermark,
    keepOriginalImage: keepOriginalImage,
    watermarkConfig: watermarkConfig,
    watermarkBytes: watermarkBytes,
    fallbackBytes: fallbackBytes,
  );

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
  }) => _upscaleFlow.recordComfyUiImage(
    id: id,
    bytes: bytes,
    params: params,
    seed: seed,
    saveDir: saveDir,
    imageSaveTemplate: imageSaveTemplate,
    autoSave: autoSave,
    enablePersistence: enablePersistence,
    maxImages: maxImages,
    stripMetadata: stripMetadata,
    enableWatermark: enableWatermark,
    keepOriginalImage: keepOriginalImage,
    watermarkConfig: watermarkConfig,
    watermarkBytes: watermarkBytes,
  );

  /// 将外部导入图片直接放入工作台画板与历史记录
  Future<NaiGeneratedImage> importImageToCanvas({
    required Uint8List bytes,
    required int width,
    required int height,
    required String saveDir,
    String? originalFileName,
    bool enablePersistence = true,
    int maxImages = 50,
  }) => _upscaleFlow.importImageToCanvas(
    bytes: bytes,
    width: width,
    height: height,
    saveDir: saveDir,
    originalFileName: originalFileName,
    enablePersistence: enablePersistence,
    maxImages: maxImages,
  );

  /// 导入外部参考图片 (从外部拖入、粘贴或文件选择) 并写入历史记录
  Future<NaiGeneratedImage> importReferenceImage({
    required List<int> bytes,
    required int width,
    required int height,
    required String saveDir,
    String? originalFileName,
    bool enablePersistence = true,
    int maxImages = 50,
  }) => _upscaleFlow.importReferenceImage(
    bytes: bytes,
    width: width,
    height: height,
    saveDir: saveDir,
    originalFileName: originalFileName,
    enablePersistence: enablePersistence,
    maxImages: maxImages,
  );

  /// 更新指定历史图片的标注列表并持久化
  Future<NaiGeneratedImage?> updateImageAnnotations({
    required String imageId,
    required List<ImageAnnotation> annotations,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
  }) => _historyStore.updateImageAnnotations(
    imageId: imageId,
    annotations: annotations,
    saveDir: saveDir,
    enablePersistence: enablePersistence,
    maxImages: maxImages,
  );

  /// 删除指定历史图片 (可选同时删除本地文件)
  Future<bool> deleteImage({
    required String imageId,
    required String saveDir,
    bool enablePersistence = true,
    int maxImages = 50,
    bool deleteLocalFile = true,
  }) => _historyStore.deleteImage(
    imageId: imageId,
    saveDir: saveDir,
    enablePersistence: enablePersistence,
    maxImages: maxImages,
    deleteLocalFile: deleteLocalFile,
  );

  /// 清空内存历史与缓存，并可选删除持久化索引文件
  void clearHistory({String? saveDir}) =>
      _historyStore.clearHistory(saveDir: saveDir);

  /// 清空全部历史记录、缩略图缓存与未保存缓存
  Future<void> clearAllHistory({
    String? saveDir,
    bool enablePersistence = true,
    bool autoSave = false,
  }) => _historyStore.clearAllHistory(
    saveDir: saveDir,
    enablePersistence: enablePersistence,
    autoSave: autoSave,
  );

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
      BoardLayoutStore.loadBoardLayout(
        saveDir: saveDir,
        history: _historyStore.rawHistory,
      );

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
  void addImageForTesting(NaiGeneratedImage image) =>
      _historyStore.addImageForTesting(image);
}
