import 'dart:async';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/repositories/novelai_repository.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/inpaint_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_mode_controller.dart';

/// 修复结果预览与对比模式
enum InpaintCompareViewMode {
  /// 仅展示当前选中的修复结果
  result,

  /// 垂直分屏拉帘对比 (左侧原图 / 右侧修复结果)
  split,

  /// 临时查看干净原图 (隐藏蒙版，便于原图 ↔ 结果闪切对比)
  original,
}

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

  factory _InpaintMaskSnapshot.fromParams(InpaintParams params) =>
      _InpaintMaskSnapshot(
        selectionRect: params.selectionRect,
        brushStrokes: List<InpaintBrushStroke>.unmodifiable(
          params.brushStrokes,
        ),
        maskBounds: params.maskBounds,
      );

  InpaintParams applyTo(InpaintParams params) => params.copyWith(
    selectionRect: selectionRect,
    clearSelectionRect: selectionRect == null,
    brushStrokes: brushStrokes,
    clearBrushStrokes: brushStrokes.isEmpty,
    maskBounds: maskBounds,
    clearMaskBounds: maskBounds == null,
  );
}

/// 蒙版撤销/重做历史栈内部协作者（封装快照捕获与上限裁剪）
class _InpaintMaskHistory {
  static const int _maxHistory = 50;

  final List<_InpaintMaskSnapshot> _undoStack = [];
  final List<_InpaintMaskSnapshot> _redoStack = [];

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void push(InpaintParams current) {
    _undoStack.add(_InpaintMaskSnapshot.fromParams(current));
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  InpaintParams? undo(InpaintParams current) {
    if (_undoStack.isEmpty) return null;
    _redoStack.add(_InpaintMaskSnapshot.fromParams(current));
    return _undoStack.removeLast().applyTo(current);
  }

  InpaintParams? redo(InpaintParams current) {
    if (_redoStack.isEmpty) return null;
    _undoStack.add(_InpaintMaskSnapshot.fromParams(current));
    return _redoStack.removeLast().applyTo(current);
  }

  void clear() {
    _undoStack.clear();
    _redoStack.clear();
  }
}

/// 修复候选结果与对比视图内部协作者（封装候选环形窗口、选中索引与对比态）
class _InpaintResultReviewStore {
  static const int _maxCandidates = 12;

  final List<NaiGeneratedImage> _candidates = [];
  int _activeIndex = -1;
  bool _isReviewing = false;
  InpaintCompareViewMode _compareViewMode = InpaintCompareViewMode.result;

  List<NaiGeneratedImage> get candidates => List.unmodifiable(_candidates);
  bool get hasResults => _candidates.isNotEmpty;
  int get count => _candidates.length;
  int get activeIndex => _activeIndex;
  NaiGeneratedImage? get activeResult =>
      (_activeIndex >= 0 && _activeIndex < _candidates.length)
      ? _candidates[_activeIndex]
      : null;
  bool get isReviewing => _isReviewing && activeResult != null;
  bool get rawIsReviewing => _isReviewing;
  InpaintCompareViewMode get compareViewMode => _compareViewMode;

  void record(NaiGeneratedImage result) {
    _candidates.add(result);
    if (_candidates.length > _maxCandidates) {
      _candidates.removeAt(0);
    }
    _activeIndex = _candidates.length - 1;
    _isReviewing = true;
    _compareViewMode = InpaintCompareViewMode.result;
  }

  bool clear() {
    if (_candidates.isEmpty && !_isReviewing) return false;
    _candidates.clear();
    _activeIndex = -1;
    _isReviewing = false;
    _compareViewMode = InpaintCompareViewMode.result;
    return true;
  }

  bool setReviewing(bool reviewing) {
    if (reviewing && activeResult == null) return false;
    if (_isReviewing == reviewing) return false;
    _isReviewing = reviewing;
    return true;
  }

  void exitReview() {
    _isReviewing = false;
  }

  bool setCompareViewMode(InpaintCompareViewMode mode) {
    if (activeResult == null) return false;
    if (_isReviewing && _compareViewMode == mode) return false;
    _isReviewing = true;
    _compareViewMode = mode;
    return true;
  }

  bool selectAt(int index) {
    if (_candidates.isEmpty) return false;
    final clamped = index.clamp(0, _candidates.length - 1);
    if (_activeIndex == clamped && _isReviewing) return false;
    _activeIndex = clamped;
    _isReviewing = true;
    return true;
  }

  int? previousIndex() {
    if (_candidates.length <= 1) return null;
    return (_activeIndex - 1 + _candidates.length) % _candidates.length;
  }

  int? nextIndex() {
    if (_candidates.length <= 1) return null;
    return (_activeIndex + 1) % _candidates.length;
  }
}

/// 局部修复 / AI 整图编辑领域控制器的宿主最小接口。
abstract interface class InpaintControllerHost {
  AppConfig get config;
  NaiGenerationParams get generationParams;
  AppLocalizations get l10n;
  NaiGeneratedImage? get selectedImage;
  bool get isGenerating;

  /// 复用工作台生图的种子控制，确保连续修复遵循 seedMode/seedTiming。
  void applySeedMutationBefore();
  void applySeedMutationAfter(int generatedSeed);

  Future<Uint8List?> ensureImageLoaded(NaiGeneratedImage image);
  Future<void> updateConfig(AppConfig newConfig);
  void scheduleParameterSave();
  void applyGeneratedImage(
    NaiGeneratedImage image, {
    required bool wasViewingLatest,
  });
  void switchToInpaintTab();
  void setStatusMessage(String? message);
  void clearErrorMessage();
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.inpaint,
    bool notify = true,
  });
  void requestGlobalNotify();
}

/// 局部修复 / 焦点特写 / AI 整图编辑独立领域控制器。
///
/// 通知分级策略 (与 BoardController 对齐)：
/// - 蒙版描边、框选、撤销/重做、滑块微调、工具切换等局部变更只触发自身
///   `super.notifyListeners()`，由修复页与修复画板局部消费，不触发全工作台重建；
/// - 执行态启停 (`isExecutingInpaint` / `isExecutingAiEdit`) 等需外壳同步的
///   低频状态变更经 [_broadcastShell] 同步触发局部通知与宿主壳通知。
class InpaintController extends ChangeNotifier with SafeChangeNotifierMixin {
  InpaintController({
    required this._host,
    required this._repository,
    CanvasModeController? canvasMode,
  }) : _canvasMode = canvasMode ?? CanvasModeController(),
       _ownsCanvasMode = canvasMode == null;

  final InpaintControllerHost _host;
  final NovelAiRepository _repository;
  final CanvasModeController _canvasMode;
  final bool _ownsCanvasMode;

  InpaintParams _params = const InpaintParams();
  final _InpaintMaskHistory _maskHistory = _InpaintMaskHistory();
  final _InpaintResultReviewStore _results = _InpaintResultReviewStore();
  bool _isExecutingInpaint = false;
  bool _isExecutingAiEdit = false;
  NaiGeneratedImage? _sourceImage;
  InpaintTool _tool = InpaintTool.rect;

  // Google Interactions API 多轮连续编辑会话锚点
  String? _lastInteractionId;
  String? _lastInteractionImageId;
  String? _lastInteractionProviderKey;

  final ValueNotifier<Uint8List?> previewNotifier = ValueNotifier(null);

  InpaintParams get params => _params;
  bool get isExecutingInpaint => _isExecutingInpaint;
  bool get isExecutingAiEdit => _isExecutingAiEdit;
  InpaintTool get tool => _tool;
  bool get canUndoMask => _maskHistory.canUndo;
  bool get canRedoMask => _maskHistory.canRedo;

  /// 围绕当前底图生成的所有候选修复结果 (默认保留原底图，重绘不覆盖原图)
  List<NaiGeneratedImage> get resultCandidates => _results.candidates;
  bool get hasResults => _results.hasResults;
  int get resultCount => _results.count;
  int get activeResultIndex => _results.activeIndex;

  /// 当前正在检视/对比的修复结果
  NaiGeneratedImage? get activeResult => _results.activeResult;

  /// 画布当前是否处于「结果检视/对比」态 (false 表示处于原图蒙版编辑态)
  bool get isReviewingResult => _results.isReviewing;

  /// 结果检视态下的对比显示方式 (结果 / 分屏 / 原图)
  InpaintCompareViewMode get compareViewMode => _results.compareViewMode;

  /// 修复执行中的中间帧预览 (仅修复画板展示，完成后清空)
  Uint8List? get previewBytes => previewNotifier.value;
  set _previewBytes(Uint8List? bytes) {
    if (isAlive) previewNotifier.value = bytes;
  }

  /// 当前修复底图引用（未显式指定时回退宿主选中图 / 历史首图）
  NaiGeneratedImage? get sourceImage =>
      _sourceImage ??
      _host.selectedImage ??
      (_repository.history.isNotEmpty ? _repository.history.first : null);

  /// 仅当显式固定了底图时返回该引用（供宿主字节缓存按需驻留用）
  NaiGeneratedImage? get pinnedSourceImage => _sourceImage;

  /// 若图片已落盘则剥离内存中的完整字节，保持磁盘优先，避免多轮修复在 Dart 堆长期驻留大图。
  static NaiGeneratedImage _stripDiskBackedBytes(NaiGeneratedImage image) {
    final diskPath = image.displayFilePath;
    if (image.bytes.isNotEmpty && diskPath != null && diskPath.isNotEmpty) {
      return image.copyWith(bytes: Uint8List(0));
    }
    return image;
  }

  /// 宿主按需加载底图字节后回写驻留副本 (已落盘图片交由仓储 LRU 治理，避免常驻内存)
  void hydratePinnedSourceBytes(String imageId, Uint8List bytes) {
    final pinned = _sourceImage;
    if (pinned != null && pinned.id == imageId) {
      final diskPath = pinned.displayFilePath;
      if (diskPath == null || diskPath.isEmpty) {
        _sourceImage = pinned.copyWith(bytes: bytes);
      }
    }
  }

  /// 宿主启动恢复持久化修复参数时注入（不触发二次写盘）
  void restoreParams(InpaintParams restored) {
    _params = restored;
    notifyListeners();
  }

  /// 计算焦点特写的外延裁剪与蒙版几何信息。
  InpaintGeometry resolveGeometry({
    required int sourceWidth,
    required int sourceHeight,
    required Rect selectionRect,
    required double contextPadding,
  }) => InpaintService.resolveGeometry(
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    selectionRect: selectionRect,
    contextPadding: contextPadding,
  );

  void _broadcastShell() {
    if (!isAlive) return;
    notifyListeners();
    _host.requestGlobalNotify();
  }

  void _pushMaskUndoSnapshot() => _maskHistory.push(_params);

  void _clearMaskHistory() => _maskHistory.clear();

  void _clearResultCandidates() => _results.clear();

  void _recordResultCandidate(NaiGeneratedImage result) =>
      _results.record(_stripDiskBackedBytes(result));

  /// 在「结果检视/对比」与「原图蒙版编辑」之间切换 (保留本轮候选结果)
  void setReviewingResult(bool reviewing) {
    if (!_results.setReviewing(reviewing)) return;
    notifyListeners();
  }

  /// 切换对比视图模式 (结果 / 分屏拉帘 / 干净原图)
  void setCompareViewMode(InpaintCompareViewMode mode) {
    if (!_results.setCompareViewMode(mode)) return;
    notifyListeners();
  }

  /// 切换当前检视的候选结果索引
  void selectResultAt(int index) {
    if (!_results.selectAt(index)) return;
    notifyListeners();
  }

  void selectPreviousResult() {
    final next = _results.previousIndex();
    if (next == null) return;
    selectResultAt(next);
  }

  void selectNextResult() {
    final next = _results.nextIndex();
    if (next == null) return;
    selectResultAt(next);
  }

  /// 显式将当前选中的修复结果设为新的修复底图 (供多步连续修复使用)
  ///
  /// 默认清理旧蒙版并压入撤销栈 (若需沿用旧蒙版，一键撤销即可恢复)。
  void adoptActiveResultAsSource({bool clearMask = true}) {
    final adopted = activeResult;
    if (adopted == null) return;
    _clearAiEditSession();
    _sourceImage = adopted;
    _clearResultCandidates();
    if (clearMask &&
        (_params.brushStrokes.isNotEmpty || _params.selectionRect != null)) {
      _pushMaskUndoSnapshot();
      _params = _params.copyWith(
        brushStrokes: const [],
        clearBrushStrokes: true,
        clearSelectionRect: true,
        clearMaskBounds: true,
      );
    }
    _host.setStatusMessage(_host.l10n.inpaintAdoptedAsSource);
    _broadcastShell();
  }

  /// 放弃检视当前候选结果并回到原底图编辑 (已生成图片仍保留在历史画廊)
  void dismissResults() {
    if (!_results.clear()) return;
    _broadcastShell();
  }

  /// AI 整图编辑可选供应商列表
  List<LlmProviderConfig> get availableImageEditProviders {
    final providers = _host.config.llmProviders;
    return providers.isNotEmpty
        ? providers
        : LlmProviderConfig.defaultProviders;
  }

  /// 当前选中的 AI 整图编辑供应商 ID (未配置或已失效时为空串)
  String get imageEditProviderId {
    final id = _host.config.imageEditProviderId;
    if (id.isEmpty) return '';
    return availableImageEditProviders.any((p) => p.id == id) ? id : '';
  }

  /// 当前选中的 AI 整图编辑模型 ID
  String get imageEditModelId =>
      imageEditProviderId.isEmpty ? '' : _host.config.imageEditModelId;

  /// 当前选中供应商下具备图像输出能力的绘图模型列表
  List<LlmModelConfig> get imageEditProviderModels {
    final pid = imageEditProviderId;
    if (pid.isEmpty) return const [];
    final provider = availableImageEditProviders
        .where((p) => p.id == pid)
        .firstOrNull;
    if (provider == null) return const [];
    if (provider.protocol == LlmProtocol.openAiImages) {
      return List<LlmModelConfig>.unmodifiable(provider.models);
    }
    return provider.models.where((m) => m.imageOutput).toList(growable: false);
  }

  /// 在修复页直接切换 AI 整图编辑供应商 (自动回落到该供应商首个绘图模型并持久化)
  Future<void> setImageEditProvider(String providerId) async {
    final providers = availableImageEditProviders;
    final target = providers.where((p) => p.id == providerId).firstOrNull;
    final nextProviderId = target?.id ?? '';
    final nextModelId = target == null
        ? ''
        : (target.protocol == LlmProtocol.openAiImages
                  ? target.models.firstOrNull?.id
                  : target.models
                        .where((m) => m.imageOutput)
                        .firstOrNull
                        ?.id) ??
              '';
    if (_host.config.imageEditProviderId == nextProviderId &&
        _host.config.imageEditModelId == nextModelId) {
      return;
    }
    _clearAiEditSession();
    await _host.updateConfig(
      _host.config.copyWith(
        imageEditProviderId: nextProviderId,
        imageEditModelId: nextModelId,
      ),
    );
    notifyListeners();
  }

  /// 在修复页直接切换 AI 整图编辑绘图模型 (立即持久化)
  Future<void> setImageEditModel(String modelId) async {
    if (_host.config.imageEditModelId == modelId) return;
    _clearAiEditSession();
    await _host.updateConfig(_host.config.copyWith(imageEditModelId: modelId));
    notifyListeners();
  }

  /// AI 整图编辑的绘图模型信息 (未配置时返回 null，修复页信息卡展示用)
  ({String providerName, String modelName, String modelId})?
  get imageEditModelInfo {
    final cfg = _host.config;
    final provider = cfg.imageEditProvider;
    if (provider == null) return null;
    final model = cfg.imageEditModel;
    return (
      providerName: provider.name,
      modelName: model?.name ?? cfg.imageEditModelId,
      modelId: cfg.imageEditModelId,
    );
  }

  /// 当前 AI 整图编辑供应商是否使用 Google Interactions 原生协议
  bool get isInteractionsImageEditProvider =>
      _host.config.imageEditProvider?.protocol ==
      LlmProtocol.googleInteractions;

  String? get _currentImageEditProviderKey {
    final cfg = _host.config;
    final provider = cfg.imageEditProvider;
    if (provider == null) return null;
    return '${provider.id}|${cfg.imageEditModelId}|${provider.protocol.id}';
  }

  /// 当前是否已建立有效的 Google Interactions 多轮连续编辑上下文
  bool get hasActiveAiEditSession =>
      isInteractionsImageEditProvider &&
      _params.aiEditMultiTurn &&
      _params.aiEditTask == AiImageEditTask.edit &&
      _lastInteractionId != null &&
      _lastInteractionId!.isNotEmpty &&
      sourceImage?.id == _lastInteractionImageId &&
      _currentImageEditProviderKey == _lastInteractionProviderKey;

  void _clearAiEditSession() {
    _lastInteractionId = null;
    _lastInteractionImageId = null;
    _lastInteractionProviderKey = null;
  }

  /// 手动重置多轮连续编辑会话，下一轮将重新发送当前底图
  void resetAiEditSession() {
    if (_lastInteractionId == null) return;
    _clearAiEditSession();
    notifyListeners();
  }

  ({int width, int height}) _sourceDims() {
    final src = sourceImage;
    final genParams = _host.generationParams;
    return (
      width: (src?.params.width ?? 0) > 0 ? src!.params.width : genParams.width,
      height: (src?.params.height ?? 0) > 0
          ? src!.params.height
          : genParams.height,
    );
  }

  /// 计算当前生效选区 (画笔描边优先) 对应的焦点几何信息
  InpaintGeometry get geometry {
    final dims = _sourceDims();
    final srcW = dims.width;
    final srcH = dims.height;
    final selRect = _params.effectiveSelectionRect;

    if (_params.mode == InpaintMode.focus) {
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
        contextPadding: _params.contextPadding,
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

  void updateParams(InpaintParams newParams) {
    _params = newParams;
    _host.scheduleParameterSave();
    notifyListeners();
  }

  void setMode(InpaintMode mode) {
    if (_params.mode == mode) return;
    updateParams(_params.copyWith(mode: mode));
  }

  void setTool(InpaintTool tool) {
    final changed = _tool != tool || _results.rawIsReviewing;
    if (!changed) return;
    _tool = tool;
    _results.exitReview();
    notifyListeners();
  }

  void setSelectionRect(Rect? rect) {
    if (_params.selectionRect == rect &&
        (rect == null || _params.brushStrokes.isEmpty)) {
      return;
    }
    _results.exitReview();
    _pushMaskUndoSnapshot();
    final clearStaleStrokes =
        rect != null && _params.brushStrokes.isEmpty == false;
    _params = _params.copyWith(
      selectionRect: rect,
      clearSelectionRect: rect == null,
      brushStrokes: clearStaleStrokes ? const [] : null,
      clearBrushStrokes: clearStaleStrokes,
      clearMaskBounds: clearStaleStrokes,
    );
    notifyListeners();
  }

  void setContextPadding(double padding) {
    if (_params.contextPadding == padding) return;
    updateParams(_params.copyWith(contextPadding: padding));
  }

  void setStrength(double strength) {
    if (_params.strength == strength) return;
    updateParams(_params.copyWith(strength: strength));
  }

  void setNoise(double noise) {
    if (_params.noise == noise) return;
    updateParams(_params.copyWith(noise: noise));
  }

  void setBrushRadius(double radius) {
    final clamped = radius.clamp(0.003, 0.25);
    if ((_params.brushRadius - clamped).abs() < 0.0001) return;
    updateParams(_params.copyWith(brushRadius: clamped));
  }

  void commitStroke(List<Offset> points, {bool erase = false}) {
    if (points.isEmpty) return;
    _results.exitReview();
    _pushMaskUndoSnapshot();
    final strokes = List<InpaintBrushStroke>.from(_params.brushStrokes)
      ..add(
        InpaintBrushStroke(
          points: List.unmodifiable(points),
          radius: _params.brushRadius,
          isEraser: erase,
        ),
      );
    final bounds = InpaintService.computeStrokeMaskBounds(strokes);
    _params = _params.copyWith(
      brushStrokes: strokes,
      maskBounds: bounds,
      clearMaskBounds: bounds == null,
    );
    notifyListeners();
  }

  void undoMask() {
    final restored = _maskHistory.undo(_params);
    if (restored == null) return;
    _results.exitReview();
    _params = restored;
    notifyListeners();
  }

  void redoMask() {
    final restored = _maskHistory.redo(_params);
    if (restored == null) return;
    _results.exitReview();
    _params = restored;
    notifyListeners();
  }

  void clearMask() {
    if (_params.brushStrokes.isEmpty && _params.selectionRect == null) {
      return;
    }
    _results.exitReview();
    _pushMaskUndoSnapshot();
    _params = _params.copyWith(
      brushStrokes: const [],
      clearBrushStrokes: true,
      clearSelectionRect: true,
      clearMaskBounds: true,
    );
    notifyListeners();
  }

  void setCustomPrompt(String prompt) {
    updateParams(_params.copyWith(customPrompt: prompt));
  }

  void setCustomNegativePrompt(String negPrompt) {
    updateParams(_params.copyWith(customNegativePrompt: negPrompt));
  }

  void setUseMainPrompt(bool use) {
    if (_params.useMainPrompt == use) return;
    updateParams(_params.copyWith(useMainPrompt: use));
  }

  void setUseMainNegative(bool use) {
    if (_params.useMainNegative == use) return;
    updateParams(_params.copyWith(useMainNegative: use));
  }

  void setCustomModel(NaiModel? model) {
    updateParams(
      _params.copyWith(customModel: model, clearCustomModel: model == null),
    );
  }

  void setAiEditAspectRatio(String ratio) {
    if (_params.aiEditAspectRatio == ratio) return;
    updateParams(_params.copyWith(aiEditAspectRatio: ratio));
  }

  void setAiEditResolution(String resolution) {
    if (_params.aiEditResolution == resolution) return;
    updateParams(_params.copyWith(aiEditResolution: resolution));
  }

  void setAiEditTask(AiImageEditTask task) {
    if (_params.aiEditTask == task) return;
    updateParams(_params.copyWith(aiEditTask: task));
  }

  void setAiEditTransparentBackground(bool enabled) {
    if (_params.aiEditTransparentBackground == enabled) return;
    updateParams(_params.copyWith(aiEditTransparentBackground: enabled));
  }

  void setAiEditThinkingLevel(String level) {
    if (_params.aiEditThinkingLevel == level) return;
    updateParams(_params.copyWith(aiEditThinkingLevel: level));
  }

  void setAiEditMultiTurn(bool enabled) {
    if (_params.aiEditMultiTurn == enabled) return;
    if (!enabled) _clearAiEditSession();
    updateParams(_params.copyWith(aiEditMultiTurn: enabled));
  }

  void setSourceImage(NaiGeneratedImage? img) {
    if (img?.id != _lastInteractionImageId) {
      _clearAiEditSession();
    }
    if (img?.id != _sourceImage?.id) {
      _clearResultCandidates();
    }
    _sourceImage = img;
    notifyListeners();
  }

  /// 一键将画板上的批注转换为修复选区（合并单次通知，避免连续多发）
  void useAnnotationAsRect(ImageAnnotation annotation, {bool notify = true}) {
    if (annotation.type == AnnotationType.rect && annotation.rect != null) {
      final trimmedNote = annotation.note.trim();
      _params = _params.copyWith(
        selectionRect: annotation.rect,
        customPrompt: trimmedNote.isNotEmpty ? trimmedNote : null,
        useMainPrompt: trimmedNote.isNotEmpty ? false : null,
      );
      _host.setStatusMessage(_host.l10n.vmInpaintConverted);
      if (notify) {
        _broadcastShell();
      }
    }
  }

  /// 图片右键「发送到修复」：设为修复底图并切换到修复页签
  void sendImage(NaiGeneratedImage image) {
    if (image.id != _lastInteractionImageId) {
      _clearAiEditSession();
    }
    _clearResultCandidates();
    _sourceImage = image;
    _host.setStatusMessage(
      _host.l10n.vmInpaintSentToBoard(image.localFilePath ?? image.id),
    );
    notifyListeners();
    _host.switchToInpaintTab();
  }

  /// 将外部导入图片字节设为修复底图并切换到修复页签 (不污染生图历史)
  Future<bool> sendBytes(Uint8List bytes, {String? fileName}) async {
    if (bytes.isEmpty) return false;
    final dims = await AnlasCalculator.decodeImageDimensions(bytes);
    if (!isAlive) return false;
    final genParams = _host.generationParams;
    final imported = NaiGeneratedImage(
      id: 'inpaint_ext_${DateTime.now().microsecondsSinceEpoch}',
      bytes: bytes,
      params: genParams.copyWith(
        width: dims?.width ?? genParams.width,
        height: dims?.height ?? genParams.height,
      ),
      seed: -1,
      isOpusFree: false,
      isImportedReference: true,
      createdAt: DateTime.now(),
    );
    _clearAiEditSession();
    _clearResultCandidates();
    _sourceImage = imported;
    _clearMaskHistory();
    _params = _params.copyWith(
      brushStrokes: const [],
      clearBrushStrokes: true,
      clearSelectionRect: true,
      clearMaskBounds: true,
    );
    _canvasMode.exit(CanvasInteractionMode.boardAnnotation);
    _host.setStatusMessage(
      _host.l10n.vmInpaintSentToBoard(fileName ?? imported.id),
    );
    notifyListeners();
    _host.switchToInpaintTab();
    return true;
  }

  /// 批注选区右键「发送到修复」：底图 + 选区 + 批注备注一并带入修复页
  void sendAnnotation(
    NaiGeneratedImage sourceImage,
    ImageAnnotation annotation,
  ) {
    if (sourceImage.id != _lastInteractionImageId) {
      _clearAiEditSession();
    }
    _clearResultCandidates();
    _sourceImage = sourceImage;
    _clearMaskHistory();
    _params = _params.copyWith(
      brushStrokes: const [],
      clearBrushStrokes: true,
      clearMaskBounds: true,
    );
    useAnnotationAsRect(annotation);
    _canvasMode.exit(CanvasInteractionMode.boardAnnotation);
    _host.switchToInpaintTab();
  }

  /// 执行局部修复 / 焦点特写
  Future<void> executeInpaint() async {
    if (_params.mode == InpaintMode.aiEdit) {
      await executeAiImageEdit();
      return;
    }

    final target = sourceImage;
    if (target == null) {
      _host.reportError(_host.l10n.vmInpaintNoImage);
      return;
    }

    if (_isExecutingInpaint || _host.isGenerating) return;

    if (_params.mode == InpaintMode.focus &&
        _params.selectionRect == null &&
        !_params.hasEffectiveBrushMask) {
      _host.reportError(_host.l10n.vmInpaintNoMask);
      return;
    }

    final config = _host.config;
    if (config.novelAiKey.trim().isEmpty) {
      _host.reportError(_host.l10n.vmInpaintNoApiKey);
      return;
    }

    // 固定本轮修复的原始底图引用，防止结果写入主画廊改变 selectedImage 后
    // 意外将下一次重绘的底图替换成已修复图导致画面退化
    _sourceImage ??= target;
    _results.exitReview();
    _isExecutingInpaint = true;
    _host.clearErrorMessage();
    _previewBytes = null;
    _host.setStatusMessage(_host.l10n.vmInpaintRunning);
    _broadcastShell();

    try {
      final sourceBytes = await _host.ensureImageLoaded(target);
      if (!isAlive) return;
      if (sourceBytes == null || sourceBytes.isEmpty) {
        _host.reportError(_host.l10n.vmInpaintNoImage, notify: false);
        _host.setStatusMessage(null);
        return;
      }

      // 修复页也属于一次图像生成。连续点击修复时，必须沿用工作台的
      // seedMode/seedTiming，否则每次请求都会复用同一个种子。
      if (_host.generationParams.seedTiming == NaiSeedTiming.before) {
        _host.applySeedMutationBefore();
      }

      if (config.enableStreamPreview) {
        final stream = _repository.generateInpaintStream(
          apiKey: config.novelAiKey,
          sourceImageBytes: sourceBytes,
          inpaintParams: _params,
          generationParams: _host.generationParams,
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
          if (!isAlive) return;
          if (progress.isFinal && progress.generatedImage != null) {
            final result = progress.generatedImage!;
            _host.applyGeneratedImage(result, wasViewingLatest: true);
            if (_sourceImage?.id == target.id) {
              _recordResultCandidate(result);
            }
            if (_host.generationParams.seedTiming == NaiSeedTiming.after) {
              _host.applySeedMutationAfter(result.seed);
            }
          } else if (!progress.isFinal && progress.previewImage != null) {
            _previewBytes = progress.previewImage;
          }
        }
      } else {
        final result = await _repository.generateInpaint(
          apiKey: config.novelAiKey,
          sourceImageBytes: sourceBytes,
          inpaintParams: _params,
          generationParams: _host.generationParams,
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
        if (!isAlive) return;
        _host.applyGeneratedImage(result, wasViewingLatest: true);
        if (_sourceImage?.id == target.id) {
          _recordResultCandidate(result);
        }
        if (_host.generationParams.seedTiming == NaiSeedTiming.after) {
          _host.applySeedMutationAfter(result.seed);
        }
      }

      _previewBytes = null;
      _host.setStatusMessage(_host.l10n.vmInpaintDone);
    } catch (e) {
      if (isAlive) {
        _host.reportError(_host.l10n.vmInpaintFailed('$e'), notify: false);
      }
    } finally {
      _isExecutingInpaint = false;
      _broadcastShell();
    }
  }

  /// 执行 AI 整图编辑
  Future<void> executeAiImageEdit() async {
    final target = sourceImage;
    if (target == null) {
      _host.reportError(_host.l10n.vmAiEditNoImage);
      return;
    }

    if (_isExecutingAiEdit || _host.isGenerating || _isExecutingInpaint) return;

    final config = _host.config;
    final provider = config.imageEditProvider;
    if (provider == null) {
      _host.reportError(_host.l10n.vmAiEditNoModel);
      return;
    }
    if (provider.apiKey.trim().isEmpty) {
      _host.reportError(_host.l10n.vmAiEditNoKey(provider.name));
      return;
    }

    final task = _params.aiEditTask;
    final prompt = _params.useMainPrompt
        ? _host.generationParams.prompt
        : _params.customPrompt;
    if (task == AiImageEditTask.edit && prompt.trim().isEmpty) {
      _host.reportError(_host.l10n.vmAiEditEmptyPrompt);
      return;
    }

    _sourceImage ??= target;
    _results.exitReview();
    _isExecutingAiEdit = true;
    _host.clearErrorMessage();
    _host.setStatusMessage(_host.l10n.vmAiEditRunning);
    _broadcastShell();

    try {
      final sourceBytes = await _host.ensureImageLoaded(target);
      if (!isAlive) return;
      if (sourceBytes == null || sourceBytes.isEmpty) {
        _host.reportError(_host.l10n.vmAiEditNoImage, notify: false);
        _host.setStatusMessage(null);
        return;
      }

      final previousInteractionId = hasActiveAiEditSession
          ? _lastInteractionId
          : null;
      final providerKey = _currentImageEditProviderKey;

      final outcome = await _repository.editImageAiBatch(
        provider: provider,
        modelId: config.imageEditModelId,
        prompt: prompt,
        sourceImageBytes: sourceBytes,
        generationParams: _host.generationParams,
        aspectRatio: _params.aiEditAspectRatio,
        imageResolution: _params.aiEditResolution,
        task: task,
        transparentBackground: _params.aiEditTransparentBackground,
        thinkingLevel: _params.aiEditThinkingLevel,
        previousInteractionId: previousInteractionId,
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
      if (!isAlive) return;

      final primary = outcome.primaryImage;
      if (primary != null) {
        _host.applyGeneratedImage(primary, wasViewingLatest: true);
        final isMultiTurnContinuation =
            provider.protocol == LlmProtocol.googleInteractions &&
            _params.aiEditMultiTurn &&
            task == AiImageEditTask.edit &&
            outcome.interactionId != null &&
            outcome.interactionId!.isNotEmpty;
        if (isMultiTurnContinuation) {
          _clearResultCandidates();
          _sourceImage = _stripDiskBackedBytes(primary);
          _lastInteractionId = outcome.interactionId;
          _lastInteractionImageId = primary.id;
          _lastInteractionProviderKey = providerKey;
        } else {
          _clearAiEditSession();
          if (_sourceImage?.id == target.id) {
            _recordResultCandidate(primary);
          }
        }
      } else {
        _clearAiEditSession();
      }

      final layerCount = outcome.images.length;
      final svgCount = outcome.svgFilePaths.length;
      if (layerCount > 1 && svgCount > 0) {
        _host.setStatusMessage(
          _host.l10n.vmAiEditDoneLayersAndSvg(layerCount, svgCount),
        );
      } else if (layerCount > 1) {
        _host.setStatusMessage(_host.l10n.vmAiEditDoneLayers(layerCount));
      } else if (svgCount > 0) {
        _host.setStatusMessage(_host.l10n.vmAiEditDoneSvg(svgCount));
      } else {
        _host.setStatusMessage(_host.l10n.vmAiEditDone);
      }
    } catch (e) {
      if (isAlive) {
        _host.reportError(_host.l10n.vmAiEditFailed('$e'), notify: false);
      }
    } finally {
      _isExecutingAiEdit = false;
      _broadcastShell();
    }
  }

  @override
  void dispose() {
    markDisposed();
    if (_ownsCanvasMode) {
      _canvasMode.dispose();
    }
    previewNotifier.dispose();
    super.dispose();
  }
}
