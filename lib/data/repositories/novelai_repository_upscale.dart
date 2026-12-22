part of 'novelai_repository.dart';

/// 超分放大 (官方/RTX)、手动保存、外部导入与历史清理管线分部
mixin _NovelAiRepositoryUpscaleMixin on _NovelAiRepositoryCore {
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

    await _finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );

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
    Uint8List? fallbackBytes,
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
        : (await loadHistoryImageBytes(image) ?? fallbackBytes ?? image.bytes);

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
              NovelAiRepository.isCacheFilePath(saveDir, existingPath) &&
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
    return _service.suggestTags(apiKey: apiKey, query: query, model: model);
  }

  /// 查询账号体力池
  Future<NaiAccountInfo> fetchAccountInfo({required String apiKey}) async {
    return _service.fetchAccountInfo(apiKey: apiKey);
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
        ? await _writeImageFile(
            NovelAiRepository.cacheDirOf(saveDir),
            cacheFileName,
            bytes,
          )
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

    await _finalizeHistoryUpdate(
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

    await _finalizeHistoryUpdate(
      saveDir: saveDir,
      enablePersistence: enablePersistence,
      maxImages: maxImages,
    );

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
    if (saveDir != null && saveDir.isNotEmpty) {
      if (!autoSave) {
        await BoardLayoutStore.deleteIfExists(
          Directory(NovelAiRepository.cacheDirOf(saveDir)),
        );
      } else {
        // 自动保存开启时保留 cache/ 下可能存留的原始图，仅清理派生的缩略图缓存
        await BoardLayoutStore.deleteIfExists(
          Directory(NovelAiRepository.thumbnailDirOf(saveDir)),
        );
      }
    }
    clearHistory(saveDir: (enablePersistence ? saveDir : null));
  }
}
