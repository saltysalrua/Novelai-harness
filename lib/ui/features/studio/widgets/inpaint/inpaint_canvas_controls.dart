part of '../inpaint_canvas_overlay.dart';

/// 局部修复画板工具坞、费用标签与底部控制栏薄适配分部：
/// 负责将 [StudioViewModel] 与画布本地 [ValueNotifier] 快照转换为纯参数 + 回调传入独立无状态组件。
extension _InpaintCanvasControls on _InpaintRepairCanvasState {
  bool _isCurrentOpusFree(StudioViewModel vm, InpaintParams inpaint) {
    final inpaintModel = inpaint.customModel ?? vm.params.model;
    return resolveInpaintIsOpusFree(
      geometryIsOpusFree: vm.inpaint.geometry.isOpusFree,
      effectiveModel: inpaintModel,
      isMediumEffort: vm.params.isMediumEffort,
      effectiveSteps: inpaint.customSteps ?? vm.params.steps,
    );
  }

  VoidCallback _resolveExitCallback(StudioViewModel vm) {
    return widget.onExit ??
        () => vm.layout.exitInpaintMode(expandSidebar: false);
  }

  Widget _buildCostBadge(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint,
  ) {
    return InpaintCostBadge(isFree: _isCurrentOpusFree(vm, inpaint));
  }

  Widget _buildToolDock(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required int srcW,
    required int srcH,
    required double btnSize,
  }) {
    final hasMask =
        inpaint.selectionRect != null || inpaint.brushStrokes.isNotEmpty;
    return InpaintToolDock(
      mode: inpaint.mode,
      activeTool: vm.inpaint.tool,
      hasMask: hasMask,
      isReviewingResult: vm.inpaint.isReviewingResult,
      brushRadius: inpaint.brushRadius,
      minBrushRadius: _InpaintRepairCanvasState._minBrushRadius,
      maxBrushRadius: _InpaintRepairCanvasState._maxBrushRadius,
      minSide: math.min(srcW, srcH),
      btnSize: btnSize,
      isPanModeListenable: _pointer.isPanModeNotifier,
      brushPreviewListenable: _pointer.brushSliderPreviewNotifier,
      onTogglePanMode: () =>
          _pointer.isPanModeNotifier.value = !_pointer.isPanModeNotifier.value,
      onSelectTool: (tool) {
        _pointer.isPanModeNotifier.value = false;
        vm.inpaint.setTool(tool);
      },
      onClearMask: vm.inpaint.clearMask,
      onBrushPreviewChanged: (v) =>
          _pointer.brushSliderPreviewNotifier.value = v,
      onBrushCommit: (v) {
        _pointer.brushSliderPreviewNotifier.value = null;
        vm.inpaint.setBrushRadius(v);
      },
    );
  }

  Widget _buildResultReviewPill(
    BuildContext context,
    StudioViewModel vm, {
    required bool isAiEdit,
    required bool glass,
  }) {
    final ctrl = vm.inpaint;
    return InpaintResultReviewPill(
      isReviewingResult: ctrl.isReviewingResult,
      resultCount: ctrl.resultCount,
      activeResultIndex: ctrl.activeResultIndex,
      compareViewMode: ctrl.compareViewMode,
      compact: widget.compact,
      isAiEdit: isAiEdit,
      glass: glass,
      onEnterReview: () => ctrl.setReviewingResult(true),
      onDismissResults: ctrl.dismissResults,
      onSelectPrevious: ctrl.selectPreviousResult,
      onSelectNext: ctrl.selectNextResult,
      onSelectCompareMode: ctrl.setCompareViewMode,
      onEditMask: () => ctrl.setReviewingResult(false),
      onAdoptAsSource: ctrl.adoptActiveResultAsSource,
    );
  }

  Widget _buildBottomControlsBar(
    BuildContext context,
    StudioViewModel vm, {
    required double canvasWidth,
    required double edge,
    required double btnSize,
    required bool isAiEdit,
    required bool isExecuting,
    required bool showStartAction,
  }) {
    return InpaintBottomControlsBar(
      canvasWidth: canvasWidth,
      edge: edge,
      btnSize: btnSize,
      compact: widget.compact,
      isAiEdit: isAiEdit,
      isExecuting: isExecuting,
      isGenerating: vm.isGenerating,
      hasResults: vm.inpaint.hasResults,
      showStartAction: showStartAction,
      canUndoMask: vm.inpaint.canUndoMask,
      canRedoMask: vm.inpaint.canRedoMask,
      minZoom: _InpaintRepairCanvasState._minZoom,
      maxZoom: _InpaintRepairCanvasState._maxZoom,
      transformListenable: _viewport.transformController,
      maskVisibleListenable: _pointer.maskVisibleNotifier,
      resultReviewPill: !isExecuting && vm.inpaint.hasResults
          ? _buildResultReviewPill(
              context,
              vm,
              isAiEdit: isAiEdit,
              glass: false,
            )
          : null,
      onZoomBy: _zoomBy,
      onResetViewport: _resetViewport,
      onUndoMask: vm.inpaint.undoMask,
      onRedoMask: vm.inpaint.redoMask,
      onToggleMaskVisibility: () => _pointer.maskVisibleNotifier.value =
          !_pointer.maskVisibleNotifier.value,
      onExit: _resolveExitCallback(vm),
      onExecute: () => vm.inpaint.executeInpaint(),
    );
  }

  Widget _buildBottomActionCard(
    BuildContext context,
    StudioViewModel vm, {
    required bool isAiEdit,
    required bool isExecuting,
    required bool showStartAction,
    required double btnSize,
  }) {
    return InpaintBottomActionCard(
      isAiEdit: isAiEdit,
      isExecuting: isExecuting,
      isGenerating: vm.isGenerating,
      hasResults: vm.inpaint.hasResults,
      showStartAction: showStartAction,
      btnSize: btnSize,
      onExit: _resolveExitCallback(vm),
      onExecute: () => vm.inpaint.executeInpaint(),
    );
  }

  Widget _buildCompactTopBar(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required bool isAiEdit,
    required bool isExecuting,
    required bool hasImage,
  }) {
    final activeResult = vm.inpaint.activeResult;
    final hasMask =
        inpaint.selectionRect != null || inpaint.brushStrokes.isNotEmpty;
    final canSaveActiveResult = activeResult != null && activeResult.isUnsaved;

    return InpaintCompactTopBar(
      topSafeInset: _viewport.topSafeInset,
      mode: inpaint.mode,
      isAiEdit: isAiEdit,
      isFree: !isAiEdit && _isCurrentOpusFree(vm, inpaint),
      isExecuting: isExecuting,
      hasImage: hasImage,
      isReviewingResult: vm.inpaint.isReviewingResult,
      canSaveActiveResult: canSaveActiveResult,
      hasMask: hasMask,
      canUndoMask: vm.inpaint.canUndoMask,
      canRedoMask: vm.inpaint.canRedoMask,
      maskVisibleListenable: _pointer.maskVisibleNotifier,
      onExit: _resolveExitCallback(vm),
      onToggleParams: widget.onToggleParams,
      onUndoMask: vm.inpaint.undoMask,
      onRedoMask: vm.inpaint.redoMask,
      onToggleMaskVisibility: () => _pointer.maskVisibleNotifier.value =
          !_pointer.maskVisibleNotifier.value,
      onClearMask: vm.inpaint.clearMask,
      onSaveActiveResult: canSaveActiveResult
          ? () {
              if (vm.canvas.selectedImage?.id != activeResult.id) {
                vm.canvas.selectImage(activeResult);
              }
              saveOrExportSelectedCanvasImage(context, vm);
            }
          : null,
    );
  }

  Widget _buildCompactZoomResetPill(BuildContext context) {
    return InpaintCompactZoomResetPill(
      topSafeInset: _viewport.topSafeInset,
      transformListenable: _viewport.transformController,
      onResetViewport: _resetViewport,
    );
  }

  Widget _buildCompactBottomStack(
    BuildContext context,
    StudioViewModel vm,
    InpaintParams inpaint, {
    required int srcW,
    required int srcH,
    required bool isAiEdit,
    required bool isExecuting,
    required bool hasImage,
  }) {
    return InpaintCompactBottomStack(
      bottomSafeInset: _viewport.bottomSafeInset,
      activeTool: vm.inpaint.tool,
      brushRadius: inpaint.brushRadius,
      minBrushRadius: _InpaintRepairCanvasState._minBrushRadius,
      maxBrushRadius: _InpaintRepairCanvasState._maxBrushRadius,
      minSide: math.min(srcW, srcH),
      isAiEdit: isAiEdit,
      isExecuting: isExecuting,
      isGenerating: vm.isGenerating,
      hasImage: hasImage,
      hasResults: vm.inpaint.hasResults,
      isReviewingResult: vm.inpaint.isReviewingResult,
      paramsExpanded: widget.paramsExpanded,
      isPanModeListenable: _pointer.isPanModeNotifier,
      brushPreviewListenable: _pointer.brushSliderPreviewNotifier,
      resultReviewPill: !isExecuting && hasImage && vm.inpaint.hasResults
          ? _buildResultReviewPill(context, vm, isAiEdit: isAiEdit, glass: true)
          : null,
      onTogglePanMode: () =>
          _pointer.isPanModeNotifier.value = !_pointer.isPanModeNotifier.value,
      onSelectTool: (tool) {
        _pointer.isPanModeNotifier.value = false;
        vm.inpaint.setTool(tool);
      },
      onImportImage: () => pickAndImportImageForInpaint(context, vm),
      onToggleParams: widget.onToggleParams,
      onExecute: () => vm.inpaint.executeInpaint(),
      onBrushPreviewChanged: (v) =>
          _pointer.brushSliderPreviewNotifier.value = v,
      onBrushCommit: (v) {
        _pointer.brushSliderPreviewNotifier.value = null;
        vm.inpaint.setBrushRadius(v);
      },
    );
  }
}
