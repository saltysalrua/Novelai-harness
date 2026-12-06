part of 'novelai_repository.dart';

/// 局部修复 / 焦点特写 / AI 整图编辑管线分部
mixin _NovelAiRepositoryInpaintMixin on _NovelAiRepositoryCore {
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
}
