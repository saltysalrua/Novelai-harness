part of 'novelai_repository.dart';

/// AI 整图编辑批次结果 (支持图层拆分多 PNG 入史、SVG 旁路落盘与多轮会话 ID)
class AiImageEditOutcome {
  /// 生成并入史的全部位图 (按模型返回顺序排列，首张为 Layer 0 / 主图)
  final List<NaiGeneratedImage> images;

  /// 旁路落盘到保存目录的可编辑 SVG 文件路径列表
  final List<String> svgFilePaths;

  /// Google Interactions API 返回的 interaction.id (供多轮连续编辑回传)
  final String? interactionId;

  /// 模型附带的文字回复
  final String? textReply;

  const AiImageEditOutcome({
    required this.images,
    this.svgFilePaths = const [],
    this.interactionId,
    this.textReply,
  });

  /// 首张生成图 (纯 SVG 无位图预览时为 null)
  NaiGeneratedImage? get primaryImage =>
      images.isNotEmpty ? images.first : null;
}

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
    String idSuffix = 'inpaint',
    bool persistHistoryNow = true,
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
      id: '${now.millisecondsSinceEpoch}_$idSuffix',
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

    if (persistHistoryNow) {
      await _finalizeHistoryUpdate(
        saveDir: saveDir,
        enablePersistence: enablePersistence,
        maxImages: maxImages,
      );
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

  /// AI 整图编辑 (完整批次版)：支持双协议、多图层返回、可编辑 SVG 旁路落盘与多轮会话 ID
  ///
  /// 不消耗 Anlas 点数 (计费走绘图模型供应商)，全部位图带 isAiEdited 标记入史。
  /// 当单次请求返回多张图层时，按倒序写入历史头部，确保历史列表从左到右保持
  /// `Layer 0 -> Layer 1 -> ...` 的原始顺序。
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
  }) async {
    final trimmedPrompt = prompt.trim();
    if (task == AiImageEditTask.edit && trimmedPrompt.isEmpty) {
      throw StateError('请输入 AI 整图编辑的修改指令。');
    }

    final result = await _imageEditService.editImage(
      baseUrl: provider.baseUrl,
      apiKey: provider.apiKey,
      modelId: modelId,
      prompt: trimmedPrompt,
      imageBytes: sourceImageBytes,
      protocol: provider.protocol,
      aspectRatio: aspectRatio,
      imageResolution: imageResolution,
      task: task,
      transparentBackground: transparentBackground,
      thinkingLevel: thinkingLevel,
      previousInteractionId: previousInteractionId,
    );

    final baseSeed = generateRandomSeed();
    final totalImages = result.images.length;
    final persisted = List<NaiGeneratedImage?>.filled(totalImages, null);

    // 倒序入史，使 _history.insert(0, ...) 后 Layer 0 / 主图排在历史最前。
    for (var i = totalImages - 1; i >= 0; i--) {
      final bytes = result.images[i];
      // 以真实字节解码分辨率为准 (导入图 / 修复图 params 可能是假宽高)
      final dims = await AnlasCalculator.decodeImageDimensions(bytes);
      final srcW = dims?.width ?? generationParams.width;
      final srcH = dims?.height ?? generationParams.height;
      final displayPrompt = trimmedPrompt.isNotEmpty
          ? trimmedPrompt
          : '[${task.id}]';
      final displayParams = generationParams.copyWith(
        prompt: displayPrompt,
        width: srcW,
        height: srcH,
      );
      final isMultiLayer = totalImages > 1;
      persisted[i] = await _persistInpaintResult(
        rawFinal: bytes,
        requestParams: displayParams,
        seed: baseSeed + i,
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
        filePrefix: isMultiLayer ? 'nai_ai_edit_layer$i' : 'nai_ai_edit',
        idSuffix: isMultiLayer ? 'ai_edit_layer$i' : 'ai_edit',
        persistHistoryNow: false,
        outputModel: modelId,
        isAiEdited: true,
      );
    }

    final savedImages = persisted.whereType<NaiGeneratedImage>().toList(
      growable: false,
    );
    if (savedImages.isNotEmpty) {
      await _finalizeHistoryUpdate(
        saveDir: saveDir,
        enablePersistence: enablePersistence,
        maxImages: maxImages,
      );
    }

    // 分层 SVG 旁路导出到保存目录 (保留完整可编辑 <text>/<g> 矢量源码)
    final svgFilePaths = <String>[];
    if (result.svgOutputs.isNotEmpty && saveDir.isNotEmpty) {
      final timeStr = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final totalSvgs = result.svgOutputs.length;
      for (var i = 0; i < totalSvgs; i++) {
        final fileName = totalSvgs == 1
            ? 'nai_ai_edit_${timeStr}_$baseSeed.svg'
            : 'nai_ai_edit_${timeStr}_${baseSeed}_$i.svg';
        final written = await _writeImageFile(
          saveDir,
          fileName,
          result.svgOutputs[i],
        );
        if (written != null) {
          svgFilePaths.add(written);
        }
      }
    }

    return AiImageEditOutcome(
      images: savedImages,
      svgFilePaths: svgFilePaths,
      interactionId: result.interactionId,
      textReply: result.textReply,
    );
  }

  /// AI 整图编辑 (单图兼容封装)：委托 [editImageAiBatch] 并返回主图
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
  }) async {
    final outcome = await editImageAiBatch(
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
    final primary = outcome.primaryImage;
    if (primary == null) {
      throw StateError('绘图模型仅返回了 SVG 矢量文件，未包含位图预览。');
    }
    return primary;
  }
}
