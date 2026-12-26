import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai/novelai_history_store.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/image_edit_service.dart';
import 'package:novelai_harness/data/services/image_metadata_service.dart';
import 'package:novelai_harness/data/services/image_save_path_service.dart';
import 'package:novelai_harness/data/services/inpaint_service.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/skia_image_codec.dart'
    show RawRgbaImage;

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

typedef PreparedInpaintRequest = ({
  NaiGenerationParams requestParams,
  int seed,
  bool isFocus,
  InpaintGeometry geometry,
  Uint8List requestSourceBytes,
  Uint8List requestMaskBytes,
  RawRgbaImage sourceMask,
  int srcW,
  int srcH,
});

/// 局部修复 / 焦点特写 / AI 整图编辑仓储流程编排器
class NovelAiInpaintFlow {
  const NovelAiInpaintFlow({
    required this.service,
    required this.imageEditService,
    required this.historyStore,
    required this.resolveFocusedGeometry,
    required this.makeStandardGeometry,
  });

  final NovelAiService service;
  final ImageEditService imageEditService;
  final NovelAiHistoryStore historyStore;
  final InpaintGeometry Function({
    required int sourceWidth,
    required int sourceHeight,
    required InpaintParams inpaintParams,
  })
  resolveFocusedGeometry;
  final InpaintGeometry Function({
    required int sourceWidth,
    required int sourceHeight,
    required int requestWidth,
    required int requestHeight,
  })
  makeStandardGeometry;

  Future<PreparedInpaintRequest> _prepareInpaintRequest({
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

    final sourceMask = await InpaintService.buildSourceMaskAsync(
      sourceWidth: srcW,
      sourceHeight: srcH,
      brushStrokes: inpaintParams.brushStrokes,
      selectionRect: isFocus
          ? inpaintParams.effectiveSelectionRect
          : inpaintParams.selectionRect,
    );

    final InpaintGeometry geometry;
    final ({Uint8List sourceBytes, Uint8List maskBytes}) reqData;
    if (isFocus) {
      geometry = resolveFocusedGeometry(
        sourceWidth: srcW,
        sourceHeight: srcH,
        inpaintParams: inpaintParams,
      );
      reqData = await InpaintService.prepareFocusedRequestData(
        sourceImageBytes: sourceImageBytes,
        geometry: geometry,
        sourceMask: sourceMask,
      );
    } else {
      final reqSize = InpaintService.resolveStandardRequestSize(srcW, srcH);
      geometry = makeStandardGeometry(
        sourceWidth: srcW,
        sourceHeight: srcH,
        requestWidth: reqSize.width,
        requestHeight: reqSize.height,
      );
      reqData = await InpaintService.prepareStandardRequestData(
        sourceImageBytes: sourceImageBytes,
        requestWidth: reqSize.width,
        requestHeight: reqSize.height,
        sourceMask: sourceMask,
      );
    }

    final requestParams = generationParams.copyWith(
      prompt: effectivePrompt,
      negativePrompt: effectiveNegative,
      model: effectiveModel,
      steps: effectiveSteps,
      scale: effectiveScale,
      width: geometry.requestWidth,
      height: geometry.requestHeight,
      seed: effectiveSeed,
    );

    return (
      requestParams: requestParams,
      seed: effectiveSeed,
      isFocus: isFocus,
      geometry: geometry,
      requestSourceBytes: reqData.sourceBytes,
      requestMaskBytes: reqData.maskBytes,
      sourceMask: sourceMask,
      srcW: srcW,
      srcH: srcH,
    );
  }

  Future<Uint8List> _compositeInpaintResult({
    required Uint8List sourceImageBytes,
    required PreparedInpaintRequest prepared,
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

    final files = await historyStore.persistImageFiles(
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
    final generatedImage = await historyStore.recordGenerated(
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
      await historyStore.finalizeHistoryUpdate(
        saveDir: saveDir,
        enablePersistence: enablePersistence,
        maxImages: maxImages,
      );
    }
    return generatedImage;
  }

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

    final stream = service.generateInfillStream(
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

    final imageBytesList = await service.generateInfill(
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

    final result = await imageEditService.editImage(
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
    final savedImages = await _persistAiEditImages(
      images: result.images,
      trimmedPrompt: trimmedPrompt,
      task: task,
      modelId: modelId,
      baseSeed: baseSeed,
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

    final svgFilePaths = await _writeSvgOutputs(
      svgOutputs: result.svgOutputs,
      saveDir: saveDir,
      baseSeed: baseSeed,
    );

    return AiImageEditOutcome(
      images: savedImages,
      svgFilePaths: svgFilePaths,
      interactionId: result.interactionId,
      textReply: result.textReply,
    );
  }

  Future<List<NaiGeneratedImage>> _persistAiEditImages({
    required List<Uint8List> images,
    required String trimmedPrompt,
    required AiImageEditTask task,
    required String modelId,
    required int baseSeed,
    required NaiGenerationParams generationParams,
    required String saveDir,
    required bool enablePersistence,
    required int maxImages,
    required bool stripMetadata,
    required bool enableWatermark,
    required bool keepOriginalImage,
    WatermarkConfig? watermarkConfig,
    Uint8List? watermarkBytes,
    required bool autoSave,
    required String imageSaveTemplate,
  }) async {
    final totalImages = images.length;
    final persisted = List<NaiGeneratedImage?>.filled(totalImages, null);

    // 倒序入史，使 _history.insert(0, ...) 后 Layer 0 / 主图排在历史最前。
    for (var i = totalImages - 1; i >= 0; i--) {
      final bytes = images[i];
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
      await historyStore.finalizeHistoryUpdate(
        saveDir: saveDir,
        enablePersistence: enablePersistence,
        maxImages: maxImages,
      );
    }
    return savedImages;
  }

  Future<List<String>> _writeSvgOutputs({
    required List<Uint8List> svgOutputs,
    required String saveDir,
    required int baseSeed,
  }) async {
    final svgFilePaths = <String>[];
    if (svgOutputs.isEmpty || saveDir.isEmpty) return svgFilePaths;

    final timeStr = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final totalSvgs = svgOutputs.length;
    for (var i = 0; i < totalSvgs; i++) {
      final fileName = totalSvgs == 1
          ? 'nai_ai_edit_${timeStr}_$baseSeed.svg'
          : 'nai_ai_edit_${timeStr}_${baseSeed}_$i.svg';
      final written = await historyStore.writeImageFile(
        saveDir,
        fileName,
        svgOutputs[i],
      );
      if (written != null) {
        svgFilePaths.add(written);
      }
    }
    return svgFilePaths;
  }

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
