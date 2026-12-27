import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai/novelai_history_store.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/image_save_path_service.dart';
import 'package:novelai_harness/data/services/image_thumbnail_service.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/rtx_upscale_service.dart';
import 'package:path/path.dart' as p;

/// 超分放大 (官方/RTX)、手动保存、外部导入与 ComfyUI 入史流程编排器
class NovelAiUpscaleFlow {
  NovelAiUpscaleFlow({
    required this.service,
    required this.rtxUpscaleService,
    required this.historyStore,
  });

  final NovelAiService service;
  final RtxUpscaleService rtxUpscaleService;
  final NovelAiHistoryStore historyStore;

  int _rtxEpoch = 0;

  bool get supportsRtxUpscale => rtxUpscaleService.isSupported;

  void cancelRtxUpscale() {
    _rtxEpoch++;
    rtxUpscaleService.cancel();
  }

  void _checkRtxEpoch(int? epoch) {
    if (epoch != null && epoch != _rtxEpoch) {
      throw const RtxUpscaleException('RTX upscale cancelled', cancelled: true);
    }
  }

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
  }) async {
    final rtxEpoch = rtxScale == null ? null : _rtxEpoch;
    final srcBytes = sourceImage.bytes.isNotEmpty
        ? sourceImage.bytes
        : (await historyStore.loadHistoryImageBytes(sourceImage) ??
              sourceImage.bytes);
    _checkRtxEpoch(rtxEpoch);
    if (srcBytes.isEmpty) {
      throw const RtxUpscaleException('Source image is missing or empty');
    }
    final resultBytes = rtxScale == null
        ? await service.upscaleImage(apiKey: apiKey, imageBytes: srcBytes)
        : await rtxUpscaleService.upscale(srcBytes, scale: rtxScale);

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
    _checkRtxEpoch(rtxEpoch);
    final prefix = rtxScale == null ? 'nai_upscaled' : 'rtx_upscaled';
    final now = DateTime.now();
    final baseName =
        '${prefix}_${now.microsecondsSinceEpoch}_${sourceImage.seed}';

    final files = await historyStore.persistImageFiles(
      rawBytes: upscaledBytes,
      saveDir: saveDir,
      baseName: baseName,
      namingContext: ImageSaveContext(
        params: displayParams,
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
      params: displayParams,
      outputModel: sourceImage.outputModel,
      createdAt: now,
      seed: sourceImage.seed,
      isOpusFree: false,
      isImportedReference: sourceImage.isImportedReference,
      isUpscaled: true,
      isUnsaved: files.isUnsaved,
    );

    historyStore.cacheImageBytes(upscaledImage.id, upscaledBytes);
    historyStore.rawHistory.insert(
      0,
      historyStore.historySnapshot(upscaledImage),
    );

    await historyStore.finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );

    return upscaledImage;
  }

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
  }) async {
    final history = historyStore.rawHistory;
    final index = history.indexWhere((img) => img.id == imageId);
    if (index < 0) return null;

    final image = history[index];
    if (!image.isUnsaved) return image;
    if (saveDir.isEmpty) return null;

    final now = DateTime.now();
    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(now);
    final baseName = 'nai_${timeStr}_${image.seed}';
    final rawBytes = image.bytes.isNotEmpty
        ? image.bytes
        : (await historyStore.loadHistoryImageBytes(image) ??
              fallbackBytes ??
              image.bytes);

    if (rawBytes.isEmpty) return null;
    final existingPath = image.displayFilePath;
    final files = await historyStore.persistImageFiles(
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
              NovelAiHistoryStore.isCacheFilePath(saveDir, existingPath) &&
              await File(existingPath).exists()
          ? existingPath
          : null,
    );
    if (files.isUnsaved) return null;
    // 等待导出、图库写入期间历史可能插入新图、更新批注或被清空。
    final currentIndex = history.indexWhere((entry) => entry.id == imageId);
    if (currentIndex < 0) return null;
    final updated = history[currentIndex].copyWith(
      bytes: rawBytes,
      localFilePath: files.filePath,
      originalFilePath: files.originalFilePath,
      isUnsaved: false,
    );
    history[currentIndex] = historyStore.historySnapshot(updated);
    historyStore.cacheImageBytes(updated.id, rawBytes);

    if (enablePersistence) {
      await historyStore.savePersistedHistory(
        saveDir: saveDir,
        maxImages: maxImages,
      );
    }
    return updated;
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
    final files = await historyStore.persistImageFiles(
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
    final image = await historyStore.recordGenerated(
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
    await historyStore.finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );
    return image;
  }

  /// 将外部导入图片直接放入工作台画板与历史记录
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
        ? await historyStore.writeImageFile(
            NovelAiHistoryStore.cacheDirOf(saveDir),
            cacheFileName,
            bytes,
          )
        : null;

    final image = await historyStore.recordGenerated(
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

    await historyStore.finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );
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

    final filePath = await historyStore.writeImageFile(
      saveDir,
      fileName,
      bytes,
    );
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

    historyStore.rawHistory.insert(0, historyStore.historySnapshot(image));
    historyStore.cacheImageBytes(image.id, uBytes);

    await historyStore.finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );

    return image;
  }
}
