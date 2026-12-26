part of '../novelai_inpaint_tool.dart';

/// 局部修复 / 焦点特写重绘工具
class NovelAiInpaintTool extends AgentTool {
  final NovelAiRepository _repository;
  final ConfigService _configService;
  final NaiGenerationParams Function() _getCurrentParams;
  final OnImageGeneratedCallback? _onGenerated;
  final OnStreamProgressCallback? _onProgress;
  final OnConfirmPaidGenerationCallback? _onConfirmPaidGeneration;
  final CurrentAccountInfoGetter? _getAccountInfo;
  final OnBeforeGenerateCallback? _onBeforeGenerate;

  NovelAiInpaintTool({
    required this._repository,
    required this._configService,
    required this._getCurrentParams,
    this._onGenerated,
    this._onProgress,
    this._onConfirmPaidGeneration,
    this._getAccountInfo,
    this._onBeforeGenerate,
  }) : super(
         name: 'novelai_inpaint',
         label: '局部修复 / 焦点特写重绘',
         executionMode: ToolExecutionMode.sequential,
         description:
             '对画板图片或本地图片执行局部修复：focus（默认，自动外延并上采样至 1MP 潜空间，适合五官/手部/细节，须传 rect 或 annotation_id）或 standard（大面积重绘）。\n'
             '选区二选一：rect（自动识别归一化 [ymin,xmin,ymax,xmax]、百分比 0~100、像素坐标或 {left,top,width,height}）或 annotation_id（来自 image_annotations(action: "view")）。\n'
             '批注只提供几何选区，批注文字不会自动作为提示词；需按批注意见修改时请将其转为绘制描述传入 prompt，留空则复用工作台提示词。',
         parameters: {
           'type': 'object',
           'properties': {
             'mode': {
               'type': 'string',
               'enum': ['focus', 'standard'],
               'description': '修复模式：focus (焦点特写修复，默认) 或 standard (常规局部重绘)',
             },
             'rect': {
               'description':
                   '待修复选区坐标，自动识别三种坐标系：归一化数组 [ymin, xmin, ymax, xmax] (0.0~1.0，推荐)、百分比数组 (0~100)、像素坐标；对象写法支持 left/top/width/height 或 left/top/right/bottom',
             },
             'annotation_id': {
               'type': 'string',
               'description':
                   '画板上既有批注的 ID (矩形批注直用其选区；图钉锚点自动转为以锚点为中心的小选区)。批注只提供修复区域，批注文字不会自动作为提示词；需按批注意见修复时请把意见翻译成绘制描述后显式传 prompt',
             },
             'prompt': {
               'type': 'string',
               'description': '局部修复的正向提示词 (留空则复用工作台当前提示词)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '局部修复的负向提示词 (留空则复用工作台当前负向词)',
             },
             'strength': {
               'type': 'number',
               'description': '重绘去噪强度 (0.0 ~ 1.0，默认 0.70)',
             },
             'noise': {
               'type': 'number',
               'description': '重绘附加噪声 (0.0 ~ 1.0，默认 0.00)',
             },
             'context_padding': {
               'type': 'number',
               'description': '焦点特写模式下的外延上下文内边距像素 (默认 64，范围 16~192)',
             },
             'image_index': {
               'type': 'integer',
               'description': '历史图片索引 (0 表示最新图，1 表示次新图，默认 0)',
             },
             'image_path': {
               'type': 'string',
               'description': '本地图片绝对路径 (若指定则优先使用该图片)',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    try {
      final config = await _configService.loadConfig();
      if (config.novelAiKey.trim().isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未配置 NovelAI API Key，请先在设置中填写 Token。',
        );
      }

      // 1-2. 解析目标底图并按实际字节解码尺寸
      final decoded = await _decodeTargetImage(toolCallId, args, config);
      if (decoded.error != null) return decoded.error!;
      final targetImage = decoded.image!;
      final targetBytes = decoded.bytes!;
      final srcW = decoded.width!;
      final srcH = decoded.height!;

      // 3. 解析选区 Rect 与修复模式
      final selection = _resolveSelection(
        toolCallId,
        args,
        targetImage,
        srcW,
        srcH,
      );
      if (selection.error != null) return selection.error!;

      final mode = selection.mode!;
      final selectionRect = selection.rect;
      final contextPadding = parseDoubleArg(args['context_padding'], 64.0);
      final strength = parseDoubleArg(args['strength'], 0.70);
      final noise = parseDoubleArg(args['noise'], 0.00);
      final customPrompt = parseOptionalStringArg(args['prompt']);
      final customNegative = parseOptionalStringArg(args['negative_prompt']);

      // 批注文字是用户修改意见 (如「手画歪了」)，不是生图提示词，
      // 禁止自动拿来当修复提示词顶掉用户预期的工作台提示词——
      // agent 想用批注意见时应自己翻译后显式传 prompt
      final effectivePrompt =
          (customPrompt != null && customPrompt.trim().isNotEmpty)
          ? customPrompt
          : null;

      final inpaintParams = InpaintParams(
        mode: mode,
        selectionRect: selectionRect,
        contextPadding: contextPadding,
        strength: strength,
        noise: noise,
        customPrompt: effectivePrompt ?? '',
        customNegativePrompt: customNegative ?? '',
        useMainPrompt:
            effectivePrompt == null || effectivePrompt.trim().isEmpty,
        useMainNegative:
            customNegative == null || customNegative.trim().isEmpty,
      );

      final currentParams = _getCurrentParams();

      // 4. 计算几何与点数估算闸门
      final costGate = await _confirmCostAndResolveGeometry(
        toolCallId: toolCallId,
        config: config,
        currentParams: currentParams,
        mode: mode,
        selectionRect: selectionRect,
        srcW: srcW,
        srcH: srcH,
        contextPadding: contextPadding,
      );
      if (costGate.error != null) return costGate.error!;
      final geometry = costGate.geometry!;
      final estimatedCost = costGate.estimatedCost!;

      _onBeforeGenerate?.call();

      // 5. 执行流式或非流式修复
      final exec = await _executeInpaintRequest(
        config: config,
        targetBytes: targetBytes,
        inpaintParams: inpaintParams,
        currentParams: currentParams,
      );
      if (exec.image == null) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: exec.streamError != null
              ? '局部修复失败：${exec.streamError}'
              : '错误：未能生成修复图像。',
        );
      }

      _onGenerated?.call(exec.image!);

      // 6. 格式化返回摘要
      return ToolResult(
        toolCallId: toolCallId,
        content: _formatInpaintSummary(
          mode: mode,
          srcW: srcW,
          srcH: srcH,
          geometry: geometry,
          strength: strength,
          noise: noise,
          estimatedCost: estimatedCost,
          annotationIdUsed: selection.annotationIdUsed,
          annotationNote: selection.annotationNote,
          rectFormatUsed: selection.rectFormatUsed,
          effectivePrompt: effectivePrompt,
        ),
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '局部修复失败: $e');
    }
  }

  Future<
    ({
      NaiGeneratedImage? image,
      Uint8List? bytes,
      int? width,
      int? height,
      ToolResult? error,
    })
  >
  _decodeTargetImage(
    String toolCallId,
    Map<String, dynamic> args,
    AppConfig config,
  ) async {
    final targetResult = await resolveToolTargetImage(
      toolCallId: toolCallId,
      args: args,
      allowedRoots: [config.saveDirectory],
      history: _repository.history,
      missingTargetMessage: '错误：未找到可供修复的底图，请先生成图片或提供本地图片路径。',
      failOnMissingPath: true,
    );
    if (targetResult.error != null) {
      return (
        image: null,
        bytes: null,
        width: null,
        height: null,
        error: targetResult.error,
      );
    }
    var targetImage = targetResult.image!;

    // 按实际图片字节解码尺寸 (导入图 params 可能是假宽高；
    // rect 像素坐标换算也依赖真实尺寸，必须先于选区解析)
    final targetBytes =
        await _repository.loadHistoryImageBytes(targetImage) ??
        targetImage.bytes;
    if (targetBytes.isEmpty) throw StateError('待修复原图缺失或为空');
    targetImage = targetImage.copyWith(bytes: targetBytes);
    final resolvedDims = await AnlasCalculator.decodeImageDimensions(
      targetBytes,
    );
    return (
      image: targetImage,
      bytes: targetBytes,
      width: resolvedDims?.width ?? targetImage.params.width,
      height: resolvedDims?.height ?? targetImage.params.height,
      error: null,
    );
  }

  ({
    NormalizedRect? rect,
    InpaintMode? mode,
    String? annotationIdUsed,
    String? annotationNote,
    String? rectFormatUsed,
    ToolResult? error,
  })
  _resolveSelection(
    String toolCallId,
    Map<String, dynamic> args,
    NaiGeneratedImage targetImage,
    int srcW,
    int srcH,
  ) {
    NormalizedRect? selectionRect;
    String? annotationIdUsed;
    String? annotationNote;
    String? rectFormatUsed;
    final annotationId = parseOptionalStringArg(args['annotation_id']);
    if (annotationId != null && annotationId.isNotEmpty) {
      final resolved = resolveAnnotationSelection(
        targetImage.annotations,
        annotationId,
      );
      if (resolved.error != null) {
        return (
          rect: null,
          mode: null,
          annotationIdUsed: null,
          annotationNote: null,
          rectFormatUsed: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：${resolved.error}',
          ),
        );
      }
      selectionRect = resolved.rect;
      annotationIdUsed = annotationId;
      final matched = targetImage.annotations
          .where((a) => a.id == annotationId)
          .first;
      final note = matched.note.trim();
      if (note.isNotEmpty) annotationNote = note;
    }

    if (selectionRect == null && args['rect'] != null) {
      final parsed = parseToolRectArg(
        args['rect'],
        imageWidth: srcW,
        imageHeight: srcH,
      );
      if (parsed.error != null) {
        return (
          rect: null,
          mode: null,
          annotationIdUsed: null,
          annotationNote: null,
          rectFormatUsed: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：${parsed.error}',
          ),
        );
      }
      if (parsed.rect == null) {
        return (
          rect: null,
          mode: null,
          annotationIdUsed: null,
          annotationNote: null,
          rectFormatUsed: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content:
                '错误：rect 参数格式无法解析。支持 [ymin, xmin, ymax, xmax] 归一化数组 (0~1)、百分比数组 (0~100)、像素坐标，或包含 left/top/width/height (或 left/top/right/bottom) 的对象。',
          ),
        );
      }
      selectionRect = parsed.rect;
      rectFormatUsed = parsed.detectedFormat;
    }

    final modeStr = parseOptionalStringArg(args['mode']) ?? 'focus';
    final mode = InpaintMode.fromId(modeStr);

    // focus 模式必须有修复区域 (与 UI 行为一致，禁止静默回退到图片中心)
    if (mode == InpaintMode.focus && selectionRect == null) {
      return (
        rect: null,
        mode: null,
        annotationIdUsed: null,
        annotationNote: null,
        rectFormatUsed: null,
        error: ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：focus 模式需要通过 rect 或 annotation_id 指定待修复区域。若想整图重绘请改用 standard 模式。',
        ),
      );
    }

    return (
      rect: selectionRect,
      mode: mode,
      annotationIdUsed: annotationIdUsed,
      annotationNote: annotationNote,
      rectFormatUsed: rectFormatUsed,
      error: null,
    );
  }

  Future<({InpaintGeometry? geometry, int? estimatedCost, ToolResult? error})>
  _confirmCostAndResolveGeometry({
    required String toolCallId,
    required AppConfig config,
    required NaiGenerationParams currentParams,
    required InpaintMode mode,
    required NormalizedRect? selectionRect,
    required int srcW,
    required int srcH,
    required double contextPadding,
  }) async {
    final InpaintGeometry geometry;
    if (mode == InpaintMode.focus) {
      final sel = selectionRect!;
      final pixelRect = rectFromLTWH(
        sel.left * srcW,
        sel.top * srcH,
        sel.width * srcW,
        sel.height * srcH,
      );
      geometry = InpaintService.resolveGeometry(
        sourceWidth: srcW,
        sourceHeight: srcH,
        selectionRect: pixelRect,
        contextPadding: contextPadding,
      );
    } else {
      final reqSize = InpaintService.resolveStandardRequestSize(srcW, srcH);
      geometry = InpaintGeometry(
        focusBounds: rectFromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        contextCrop: rectFromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
        requestWidth: reqSize.width,
        requestHeight: reqSize.height,
        scale: 1.0,
      );
    }

    final billedParams = currentParams.copyWith(
      width: geometry.requestWidth,
      height: geometry.requestHeight,
      nSamples: 1,
    );
    var account = _getAccountInfo?.call();
    if (account == null) {
      try {
        account = await _repository.fetchAccountInfo(apiKey: config.novelAiKey);
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'NovelAiInpaintTool',
          operation: 'fetchAccountInfoForCostEstimate',
          error: e,
          stackTrace: st,
        );
      }
    }

    final estimatedCost = account != null
        ? AnlasCalculator.estimateGenerationCost(
            params: billedParams,
            isOpus: account.isOpus,
            opusQuotaExhausted: account.v5QuotaExhausted,
          )
        : AnlasCalculator.invalidCost;

    if (estimatedCost != 0 && _onConfirmPaidGeneration != null) {
      final confirmed = await _onConfirmPaidGeneration(
        params: billedParams,
        estimatedCost: estimatedCost,
      );
      if (!confirmed) {
        return (
          geometry: null,
          estimatedCost: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '已取消修复：本次重绘预计消耗 $estimatedCost Anlas 点数，用户已拒绝扣费。',
          ),
        );
      }
    }

    return (geometry: geometry, estimatedCost: estimatedCost, error: null);
  }

  Future<({NaiGeneratedImage? image, String? streamError})>
  _executeInpaintRequest({
    required AppConfig config,
    required Uint8List targetBytes,
    required InpaintParams inpaintParams,
    required NaiGenerationParams currentParams,
  }) async {
    NaiGeneratedImage? resultImage;
    String? streamError;
    if (config.enableStreamPreview) {
      final stream = _repository.generateInpaintStream(
        apiKey: config.novelAiKey,
        sourceImageBytes: targetBytes,
        inpaintParams: inpaintParams,
        generationParams: currentParams,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
      );

      await for (final p in stream) {
        // 捕获流内显式报错 (服务端 error 帧/无成图数据)，不再只报笼统的
        // "未能生成修复图像"
        if (p.errorMessage != null) {
          streamError ??= p.errorMessage;
          continue;
        }
        _onProgress?.call(p);
        if (p.isFinal && p.generatedImage != null) {
          resultImage = p.generatedImage;
        }
      }
    } else {
      resultImage = await _repository.generateInpaint(
        apiKey: config.novelAiKey,
        sourceImageBytes: targetBytes,
        inpaintParams: inpaintParams,
        generationParams: currentParams,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
      );
    }
    return (image: resultImage, streamError: streamError);
  }

  String _formatInpaintSummary({
    required InpaintMode mode,
    required int srcW,
    required int srcH,
    required InpaintGeometry geometry,
    required double strength,
    required double noise,
    required int estimatedCost,
    required String? annotationIdUsed,
    required String? annotationNote,
    required String? rectFormatUsed,
    required String? effectivePrompt,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('局部修复完成：');
    buffer.writeln('• 模式: ${mode.label}');
    buffer.writeln('• 原图分辨率: ${srcW}x$srcH');
    if (annotationIdUsed != null) {
      buffer.writeln('• 修复区域来源: 批注 $annotationIdUsed');
      if (annotationNote != null) {
        buffer.writeln(
          '• 批注文字 (修改意见，仅供参考，未作为提示词): "${annotationNote.length > 40 ? '${annotationNote.substring(0, 40)}...' : annotationNote}"',
        );
      }
      buffer.writeln(
        '• 提示词来源: ${effectivePrompt != null ? '工具 prompt 参数' : '工作台当前提示词'}',
      );
    } else if (rectFormatUsed != null) {
      buffer.writeln('• rect 坐标体系: $rectFormatUsed (已自动换算为归一化坐标)');
    }
    if (mode == InpaintMode.focus) {
      buffer.writeln(
        '• 选区区域: (${geometry.focusBounds.left.round()}, ${geometry.focusBounds.top.round()}) ${geometry.focusBounds.width.round()}x${geometry.focusBounds.height.round()} px',
      );
      buffer.writeln(
        '• 外延上下文: (${geometry.contextCrop.left.round()}, ${geometry.contextCrop.top.round()}) ${geometry.contextCrop.width.round()}x${geometry.contextCrop.height.round()} px',
      );
      buffer.writeln(
        '• 请求潜空间: ${geometry.requestWidth}x${geometry.requestHeight} (${geometry.scale.toStringAsFixed(2)}x 超采样)',
      );
    }
    final costText = estimatedCost == 0
        ? '0 Anlas (Opus 免费)'
        : (estimatedCost > 0 ? '预计 $estimatedCost Anlas' : '消耗点数 (未能获取账号信息)');
    buffer.writeln('• 重绘强度: $strength (附加噪声: $noise)');
    buffer.writeln('• 点数状态: $costText');
    return buffer.toString().trim();
  }
}
