part of 'studio_view_model.dart';

/// 局部修复蒙版快照 (用于撤销/重做画笔、橡皮、框选与清除操作)
class _InpaintMaskSnapshot {
  final Rect? selectionRect;
  final List<InpaintBrushStroke> brushStrokes;
  final Rect? maskBounds;

  const _InpaintMaskSnapshot({
    required this.selectionRect,
    required this.brushStrokes,
    required this.maskBounds,
  });
}

/// 局部修复 / 焦点特写状态管理 Mixin
mixin _StudioInpaintMixin on _StudioCore {
  static const int _maxMaskHistory = 50;

  InpaintParams get inpaintParams => _inpaintParams;
  bool get isExecutingInpaint => _isExecutingInpaint;
  bool get isExecutingAiEdit => _isExecutingAiEdit;
  InpaintTool get inpaintTool => _inpaintTool;
  bool get canUndoInpaintMask => _inpaintMaskUndoStack.isNotEmpty;
  bool get canRedoInpaintMask => _inpaintMaskRedoStack.isNotEmpty;

  _InpaintMaskSnapshot _captureMaskSnapshot() => _InpaintMaskSnapshot(
    selectionRect: _inpaintParams.selectionRect,
    brushStrokes: List<InpaintBrushStroke>.unmodifiable(
      _inpaintParams.brushStrokes,
    ),
    maskBounds: _inpaintParams.maskBounds,
  );

  void _pushMaskUndoSnapshot() {
    _inpaintMaskUndoStack.add(_captureMaskSnapshot());
    if (_inpaintMaskUndoStack.length > _maxMaskHistory) {
      _inpaintMaskUndoStack.removeAt(0);
    }
    _inpaintMaskRedoStack.clear();
  }

  void _applyMaskSnapshot(_InpaintMaskSnapshot snap) {
    _inpaintParams = _inpaintParams.copyWith(
      selectionRect: snap.selectionRect,
      clearSelectionRect: snap.selectionRect == null,
      brushStrokes: snap.brushStrokes,
      clearBrushStrokes: snap.brushStrokes.isEmpty,
      maskBounds: snap.maskBounds,
      clearMaskBounds: snap.maskBounds == null,
    );
  }

  void _clearMaskHistory() {
    _inpaintMaskUndoStack.clear();
    _inpaintMaskRedoStack.clear();
  }

  /// AI 整图编辑的绘图模型信息 (未配置时返回 null，修复页信息卡展示用)
  ({String providerName, String modelName, String modelId})?
  get imageEditModelInfo {
    final provider = _config.imageEditProvider;
    if (provider == null) return null;
    final model = _config.imageEditModel;
    return (
      providerName: provider.name,
      modelName: model?.name ?? _config.imageEditModelId,
      modelId: _config.imageEditModelId,
    );
  }

  /// 修复执行中的中间帧预览 (仅修复画板展示，完成后清空)
  Uint8List? get inpaintPreviewBytes => _inpaintPreviewBytes;

  NaiGeneratedImage? get inpaintSourceImage =>
      _inpaintSourceImage ??
      _selectedImage ??
      (_repository.history.isNotEmpty ? _repository.history.first : null);

  /// 修复底图的实际像素尺寸 (params 异常时回退工作台参数)
  ({int width, int height}) _inpaintSourceDims() {
    final src = inpaintSourceImage;
    return (
      width: (src?.params.width ?? 0) > 0 ? src!.params.width : _params.width,
      height: (src?.params.height ?? 0) > 0
          ? src!.params.height
          : _params.height,
    );
  }

  /// 计算当前生效选区 (画笔描边优先) 对应的焦点几何信息
  InpaintGeometry get inpaintGeometry {
    final dims = _inpaintSourceDims();
    final srcW = dims.width;
    final srcH = dims.height;
    final selRect = _inpaintParams.effectiveSelectionRect;

    if (_inpaintParams.mode == InpaintMode.focus) {
      final pixelRect = Rect.fromLTWH(
        selRect.left * srcW,
        selRect.top * srcH,
        selRect.width * srcW,
        selRect.height * srcH,
      );
      return InpaintService.resolveGeometry(
        sourceWidth: srcW,
        sourceHeight: srcH,
        selectionRect: pixelRect,
        contextPadding: _inpaintParams.contextPadding,
      );
    }

    final reqSize = InpaintService.resolveStandardRequestSize(srcW, srcH);
    return InpaintGeometry(
      focusBounds: Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
      contextCrop: Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
      requestWidth: reqSize.width,
      requestHeight: reqSize.height,
      scale: 1.0,
    );
  }

  void updateInpaintParams(InpaintParams newParams) {
    _inpaintParams = newParams;
    _scheduleParameterSave();
    notifyListeners();
  }

  void setInpaintMode(InpaintMode mode) {
    if (_inpaintParams.mode == mode) return;
    updateInpaintParams(_inpaintParams.copyWith(mode: mode));
  }

  void setInpaintTool(InpaintTool tool) {
    if (_inpaintTool == tool) return;
    _inpaintTool = tool;
    notifyListeners();
  }

  void setInpaintSelectionRect(Rect? rect) {
    if (_inpaintParams.selectionRect == rect &&
        (rect == null || _inpaintParams.brushStrokes.isEmpty)) {
      return;
    }
    _pushMaskUndoSnapshot();
    final clearStaleStrokes =
        rect != null && _inpaintParams.brushStrokes.isNotEmpty;
    _inpaintParams = _inpaintParams.copyWith(
      selectionRect: rect,
      clearSelectionRect: rect == null,
      brushStrokes: clearStaleStrokes ? const [] : null,
      clearBrushStrokes: clearStaleStrokes,
      clearMaskBounds: clearStaleStrokes,
    );
    notifyListeners();
  }

  void setInpaintContextPadding(double padding) {
    if (_inpaintParams.contextPadding == padding) return;
    updateInpaintParams(_inpaintParams.copyWith(contextPadding: padding));
  }

  void setInpaintStrength(double strength) {
    if (_inpaintParams.strength == strength) return;
    updateInpaintParams(_inpaintParams.copyWith(strength: strength));
  }

  void setInpaintNoise(double noise) {
    if (_inpaintParams.noise == noise) return;
    updateInpaintParams(_inpaintParams.copyWith(noise: noise));
  }

  void setInpaintBrushRadius(double radius) {
    final clamped = radius.clamp(0.003, 0.25);
    if ((_inpaintParams.brushRadius - clamped).abs() < 0.0001) return;
    updateInpaintParams(_inpaintParams.copyWith(brushRadius: clamped));
  }

  /// 提交一条画笔描边 (归一化轨迹点，来自修复画板拖拽；单点 = 盖章一个圆点)。
  /// [erase] 为 true 时是反向画笔：在蒙版上打黑，抵消先前笔迹。
  ///
  /// 提交时一次性栅格化计算剩余蒙版包围盒 (非实时)，橡皮擦除后
  /// 生效选区/外延裁剪框随之收缩；拖拽中沿用旧包围盒不跳动。
  void commitInpaintStroke(List<Offset> points, {bool erase = false}) {
    if (points.isEmpty) return;
    _pushMaskUndoSnapshot();
    final strokes = List<InpaintBrushStroke>.from(_inpaintParams.brushStrokes)
      ..add(
        InpaintBrushStroke(
          points: List.unmodifiable(points),
          radius: _inpaintParams.brushRadius,
          isEraser: erase,
        ),
      );
    final bounds = InpaintService.computeStrokeMaskBounds(strokes);
    _inpaintParams = _inpaintParams.copyWith(
      brushStrokes: strokes,
      maskBounds: bounds,
      clearMaskBounds: bounds == null,
    );
    notifyListeners();
  }

  /// 撤销上一步蒙版编辑 (画笔 / 橡皮 / 框选 / 清除蒙版)
  void undoInpaintMask() {
    if (_inpaintMaskUndoStack.isEmpty) return;
    _inpaintMaskRedoStack.add(_captureMaskSnapshot());
    final previous = _inpaintMaskUndoStack.removeLast();
    _applyMaskSnapshot(previous);
    notifyListeners();
  }

  /// 重做已撤销的蒙版编辑
  void redoInpaintMask() {
    if (_inpaintMaskRedoStack.isEmpty) return;
    _inpaintMaskUndoStack.add(_captureMaskSnapshot());
    final next = _inpaintMaskRedoStack.removeLast();
    _applyMaskSnapshot(next);
    notifyListeners();
  }

  /// 清空修复蒙版 (画笔描边与矩形选区一并清除；支持 Ctrl+Z 撤销恢复)
  void clearInpaintMask() {
    if (_inpaintParams.brushStrokes.isEmpty &&
        _inpaintParams.selectionRect == null) {
      return;
    }
    _pushMaskUndoSnapshot();
    _inpaintParams = _inpaintParams.copyWith(
      brushStrokes: const [],
      clearBrushStrokes: true,
      clearSelectionRect: true,
      clearMaskBounds: true,
    );
    notifyListeners();
  }

  void setInpaintCustomPrompt(String prompt) {
    updateInpaintParams(_inpaintParams.copyWith(customPrompt: prompt));
  }

  void setInpaintCustomNegativePrompt(String negPrompt) {
    updateInpaintParams(
      _inpaintParams.copyWith(customNegativePrompt: negPrompt),
    );
  }

  void setInpaintUseMainPrompt(bool use) {
    if (_inpaintParams.useMainPrompt == use) return;
    updateInpaintParams(_inpaintParams.copyWith(useMainPrompt: use));
  }

  void setInpaintUseMainNegative(bool use) {
    if (_inpaintParams.useMainNegative == use) return;
    updateInpaintParams(_inpaintParams.copyWith(useMainNegative: use));
  }

  void setInpaintCustomModel(NaiModel? model) {
    updateInpaintParams(
      _inpaintParams.copyWith(
        customModel: model,
        clearCustomModel: model == null,
      ),
    );
  }

  /// AI 整图编辑生图比例 (空 = 跟随原图)
  void setInpaintAiEditAspectRatio(String ratio) {
    if (_inpaintParams.aiEditAspectRatio == ratio) return;
    updateInpaintParams(_inpaintParams.copyWith(aiEditAspectRatio: ratio));
  }

  /// AI 整图编辑生图分辨率 (空 = 默认)
  void setInpaintAiEditResolution(String resolution) {
    if (_inpaintParams.aiEditResolution == resolution) return;
    updateInpaintParams(_inpaintParams.copyWith(aiEditResolution: resolution));
  }

  void setInpaintSourceImage(NaiGeneratedImage? img) {
    _inpaintSourceImage = img;
    notifyListeners();
  }

  /// 一键将画板上的批注转换为修复选区
  void useAnnotationAsInpaintRect(ImageAnnotation annotation) {
    if (annotation.type == AnnotationType.rect && annotation.rect != null) {
      setInpaintSelectionRect(annotation.rect);
      if (annotation.note.trim().isNotEmpty) {
        setInpaintCustomPrompt(annotation.note.trim());
        setInpaintUseMainPrompt(false);
      }
      _statusMessage = vmL10n.vmInpaintConverted;
      notifyListeners();
    }
  }

  /// 图片右键「发送到修复」：设为修复底图并切换到修复页签
  void sendImageToInpaint(NaiGeneratedImage image) {
    _inpaintSourceImage = image;
    _statusMessage = vmL10n.vmInpaintSentToBoard(
      image.localFilePath ?? image.id,
    );
    setActiveSidebarTab(StudioSidebarTab.inpaint);
  }

  /// 将外部导入图片字节设为修复底图并切换到修复页签 (不污染生图历史)
  @override
  Future<bool> sendBytesToInpaint(
    Uint8List bytes, {
    String? fileName,
  }) async {
    if (bytes.isEmpty) return false;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (_disposed) return false;
    final imported = NaiGeneratedImage(
      id: 'inpaint_ext_${DateTime.now().microsecondsSinceEpoch}',
      bytes: bytes,
      params: _params.copyWith(
        width: dims?.width ?? _params.width,
        height: dims?.height ?? _params.height,
      ),
      seed: -1,
      isOpusFree: false,
      isImportedReference: true,
      createdAt: DateTime.now(),
    );
    _inpaintSourceImage = imported;
    _clearMaskHistory();
    _inpaintParams = _inpaintParams.copyWith(
      brushStrokes: const [],
      clearBrushStrokes: true,
      clearSelectionRect: true,
      clearMaskBounds: true,
    );
    if (board.isAnnotatingImage) {
      board.setAnnotatingImage(false);
    }
    _statusMessage = vmL10n.vmInpaintSentToBoard(fileName ?? imported.id);
    setActiveSidebarTab(StudioSidebarTab.inpaint);
    return true;
  }

  /// 批注选区右键「发送到修复」：底图 + 选区 + 批注备注一并带入修复页
  void sendAnnotationToInpaint(
    NaiGeneratedImage sourceImage,
    ImageAnnotation annotation,
  ) {
    _inpaintSourceImage = sourceImage;
    _clearMaskHistory();
    _inpaintParams = _inpaintParams.copyWith(
      brushStrokes: const [],
      clearBrushStrokes: true,
      clearMaskBounds: true,
    );
    useAnnotationAsInpaintRect(annotation);
    if (board.isAnnotatingImage) {
      board.setAnnotatingImage(false);
    }
    setActiveSidebarTab(StudioSidebarTab.inpaint);
  }

  /// 执行局部修复 / 焦点特写
  Future<void> executeInpaint() async {
    // AI 整图编辑走独立的绘图模型管线，不消耗 Anlas
    if (_inpaintParams.mode == InpaintMode.aiEdit) {
      await executeAiImageEdit();
      return;
    }

    final target = inpaintSourceImage;
    if (target == null) {
      reportError(vmL10n.vmInpaintNoImage, source: AppNoticeSource.inpaint);
      return;
    }

    if (_isExecutingInpaint || _isGenerating) return;

    // 焦点模式必须先在画板框选或绘制修复区域 (常规模式无选区 = 整图重绘)
    if (_inpaintParams.mode == InpaintMode.focus &&
        _inpaintParams.selectionRect == null &&
        !_inpaintParams.hasEffectiveBrushMask) {
      reportError(vmL10n.vmInpaintNoMask, source: AppNoticeSource.inpaint);
      return;
    }

    final config = _config;
    if (config.novelAiKey.trim().isEmpty) {
      reportError(vmL10n.vmInpaintNoApiKey, source: AppNoticeSource.inpaint);
      return;
    }

    _isExecutingInpaint = true;
    _errorMessage = null;
    _inpaintPreviewBytes = null;
    _statusMessage = vmL10n.vmInpaintRunning;
    notifyListeners();

    try {
      // 历史/画布快照会清空 bytes，像素在缓存或文件里。
      // 缓存命中时 ensureImageLoaded 直接返回，不会写回 target.bytes。
      // 这里固定使用调用开始时的 target，异步加载期间换图也不改这次要修的图。
      final sourceBytes = await ensureImageLoaded(target);
      if (sourceBytes == null || sourceBytes.isEmpty) {
        reportError(
          vmL10n.vmInpaintNoImage,
          source: AppNoticeSource.inpaint,
          notify: false,
        );
        _statusMessage = null;
        return;
      }

      if (config.enableStreamPreview) {
        final stream = _repository.generateInpaintStream(
          apiKey: config.novelAiKey,
          sourceImageBytes: sourceBytes,
          inpaintParams: _inpaintParams,
          generationParams: _params,
          saveDir: config.saveDirectory,
          enablePersistence: config.enableImagePersistence,
          maxImages: config.maxPersistentImages,
          stripMetadata: config.stripMetadata,
          enableWatermark: config.enableWatermark,
          keepOriginalImage: config.keepOriginalImage,
          watermarkConfig: config.watermarkConfig,
          watermarkBytes: config.watermarkConfig.imageBytes,
          autoSave: config.autoSaveImages,
          imageSaveTemplate: config.imageSaveTemplate,
        );

        await for (final progress in stream) {
          if (progress.isFinal && progress.generatedImage != null) {
            final result = progress.generatedImage!;
            // 修复完成直接跳到新图：选中新图 (不弹「有新图」横幅)，
            // 并把修复底图切到新图，画板立即展示修复结果，便于继续迭代
            _applyGeneratedImage(result, wasViewingLatest: true);
            _inpaintSourceImage = result;
          } else if (!progress.isFinal && progress.previewImage != null) {
            // 修复中间帧预览只驱动修复画板，不占用生图预览通道
            _inpaintPreviewBytes = progress.previewImage;
          }
        }
      } else {
        final result = await _repository.generateInpaint(
          apiKey: config.novelAiKey,
          sourceImageBytes: sourceBytes,
          inpaintParams: _inpaintParams,
          generationParams: _params,
          saveDir: config.saveDirectory,
          enablePersistence: config.enableImagePersistence,
          maxImages: config.maxPersistentImages,
          stripMetadata: config.stripMetadata,
          enableWatermark: config.enableWatermark,
          keepOriginalImage: config.keepOriginalImage,
          watermarkConfig: config.watermarkConfig,
          watermarkBytes: config.watermarkConfig.imageBytes,
          autoSave: config.autoSaveImages,
          imageSaveTemplate: config.imageSaveTemplate,
        );
        // 同上：完成即跳到新图，不弹「有新图」横幅
        _applyGeneratedImage(result, wasViewingLatest: true);
        _inpaintSourceImage = result;
      }

      _inpaintPreviewBytes = null;
      _statusMessage = vmL10n.vmInpaintDone;
    } catch (e) {
      reportError(
        vmL10n.vmInpaintFailed('$e'),
        source: AppNoticeSource.inpaint,
        notify: false,
      );
    } finally {
      _isExecutingInpaint = false;
      notifyListeners();
    }
  }

  /// 执行 AI 整图编辑：把修复底图整张发给外部绘图模型 (如 nano banana)
  /// 按自然语言指令重绘整图 (不消耗 Anlas，计费走绘图模型供应商)
  Future<void> executeAiImageEdit() async {
    final target = inpaintSourceImage;
    if (target == null) {
      reportError(vmL10n.vmAiEditNoImage, source: AppNoticeSource.inpaint);
      return;
    }

    if (_isExecutingAiEdit || _isGenerating || _isExecutingInpaint) return;

    final config = _config;
    final provider = config.imageEditProvider;
    if (provider == null) {
      reportError(vmL10n.vmAiEditNoModel, source: AppNoticeSource.inpaint);
      return;
    }
    if (provider.apiKey.trim().isEmpty) {
      reportError(
        vmL10n.vmAiEditNoKey(provider.name),
        source: AppNoticeSource.inpaint,
      );
      return;
    }

    // 提示词链与 NovelAI 修复同语义：复用主工作台提示词或修复专属指令
    final prompt = _inpaintParams.useMainPrompt
        ? _params.prompt
        : _inpaintParams.customPrompt;
    if (prompt.trim().isEmpty) {
      reportError(vmL10n.vmAiEditEmptyPrompt, source: AppNoticeSource.inpaint);
      return;
    }

    _isExecutingAiEdit = true;
    _errorMessage = null;
    _statusMessage = vmL10n.vmAiEditRunning;
    notifyListeners();

    try {
      final sourceBytes = await ensureImageLoaded(target);
      if (sourceBytes == null || sourceBytes.isEmpty) {
        reportError(
          vmL10n.vmAiEditNoImage,
          source: AppNoticeSource.inpaint,
          notify: false,
        );
        _statusMessage = null;
        return;
      }

      final result = await _repository.editImageAi(
        provider: provider,
        modelId: config.imageEditModelId,
        prompt: prompt,
        sourceImageBytes: sourceBytes,
        generationParams: _params,
        aspectRatio: _inpaintParams.aiEditAspectRatio,
        imageResolution: _inpaintParams.aiEditResolution,
        saveDir: config.saveDirectory,
        enablePersistence: config.enableImagePersistence,
        maxImages: config.maxPersistentImages,
        stripMetadata: config.stripMetadata,
        enableWatermark: config.enableWatermark,
        keepOriginalImage: config.keepOriginalImage,
        watermarkConfig: config.watermarkConfig,
        watermarkBytes: config.watermarkConfig.imageBytes,
        autoSave: config.autoSaveImages,
        imageSaveTemplate: config.imageSaveTemplate,
      );

      // 完成直接跳到新图：选中新图并把编辑底图切到新图，便于继续迭代
      _applyGeneratedImage(result, wasViewingLatest: true);
      _inpaintSourceImage = result;
      _statusMessage = vmL10n.vmAiEditDone;
    } catch (e) {
      reportError(
        vmL10n.vmAiEditFailed('$e'),
        source: AppNoticeSource.inpaint,
        notify: false,
      );
    } finally {
      _isExecutingAiEdit = false;
      notifyListeners();
    }
  }
}
