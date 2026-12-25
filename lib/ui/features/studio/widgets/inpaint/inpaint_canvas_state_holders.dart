part of '../inpaint_canvas_overlay.dart';

/// 视口矩阵、模糊降级与画布几何状态持有者 (由 [_InpaintRepairCanvasState] 持有并释放)
class _InpaintViewportState {
  final TransformationController transformController =
      TransformationController();
  final BackdropKey backdropKey = BackdropKey();
  final AppFloatingDockMotionController blurMotionController =
      AppFloatingDockMotionController();
  AppFloatingDockMotionController? parentBlurMotionController;
  bool isMotionHoldActive = false;
  bool suppressMotionPulse = false;
  final ValueNotifier<double> imageLodNotifier = ValueNotifier<double>(1.0);

  Size canvasSize = Size.zero;
  Rect imageRect = Rect.zero;
  double topSafeInset = 0.0;
  double bottomSafeInset = 0.0;
  int srcW = 1024;
  int srcH = 1024;
  int? lastTrackedSrcW;
  int? lastTrackedSrcH;
  bool tickerEnabled = true;

  double get currentScale {
    final s = transformController.value.entry(0, 0);
    return (s.isFinite && s > 0) ? s : 1.0;
  }

  void syncParentBlurController(
    AppFloatingDockMotionController? nextParentController,
  ) {
    if (!identical(parentBlurMotionController, nextParentController)) {
      if (isMotionHoldActive) {
        parentBlurMotionController?.endMotion();
        nextParentController?.beginMotion();
      }
      parentBlurMotionController = nextParentController;
    }
  }

  void syncMotionHold(bool active) {
    if (active == isMotionHoldActive) return;
    isMotionHoldActive = active;
    if (active) {
      blurMotionController.beginMotion();
      parentBlurMotionController?.beginMotion();
    } else {
      blurMotionController.endMotion();
      parentBlurMotionController?.endMotion();
    }
  }

  void syncImageLod() {
    final lod = computeHysteresisImageLod(
      currentScale,
      currentLod: imageLodNotifier.value,
    );
    if (imageLodNotifier.value != lod) {
      imageLodNotifier.value = lod;
    }
  }

  void resetTransformWithoutMotionPulse() {
    suppressMotionPulse = true;
    try {
      transformController.value = Matrix4.identity();
    } finally {
      suppressMotionPulse = false;
    }
  }

  void pulseMotionIfAllowed() {
    if (!suppressMotionPulse) {
      blurMotionController.pulseMotion();
      parentBlurMotionController?.pulseMotion();
    }
  }

  void dispose() {
    if (isMotionHoldActive) {
      isMotionHoldActive = false;
      blurMotionController.endMotion();
      parentBlurMotionController?.endMotion();
    }
    parentBlurMotionController = null;
    blurMotionController.dispose();
    transformController.dispose();
    imageLodNotifier.dispose();
  }
}

/// 指针交互、框选拖拽、实时笔迹与光标状态持有者 (由 [_InpaintRepairCanvasState] 持有并释放)
class _InpaintPointerState {
  final ValueNotifier<bool> isSpacePressedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isPanModeNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isActivelyPanningNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> maskVisibleNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<Offset?> hoverCanvasPosNotifier = ValueNotifier<Offset?>(
    null,
  );
  final ValueNotifier<double?> brushSliderPreviewNotifier =
      ValueNotifier<double?>(null);
  final ValueNotifier<double> compareSplitNotifier = ValueNotifier<double>(0.5);

  final Map<int, Offset> activePointers = {};
  bool isPinchZooming = false;
  Offset lastPinchFocal = Offset.zero;
  double lastPinchSpan = 1.0;
  bool isViewportPanning = false;
  int? panPointerId;
  Offset lastPanPos = Offset.zero;
  int? drawPointerId;
  bool isDraggingCompareSplit = false;
  int? compareSplitPointerId;

  _RectDragMode rectDragMode = _RectDragMode.none;
  final ValueNotifier<int> activeHandleNotifier = ValueNotifier<int>(-1);
  final ValueNotifier<Rect?> liveSelectionNotifier = ValueNotifier<Rect?>(null);
  Rect? dragBaseRect;
  Offset? dragStartNorm;
  Offset? handleDragStartGlobal;

  final List<Offset> liveStrokePoints = [];
  final ValueNotifier<int> livePaintRevision = ValueNotifier<int>(0);

  bool get isAnyMotionActive =>
      isViewportPanning ||
      isPinchZooming ||
      isDraggingCompareSplit ||
      drawPointerId != null;

  void resetRectDrag() {
    rectDragMode = _RectDragMode.none;
    activeHandleNotifier.value = -1;
    liveSelectionNotifier.value = null;
    dragBaseRect = null;
    dragStartNorm = null;
    handleDragStartGlobal = null;
  }

  void dispose() {
    isSpacePressedNotifier.dispose();
    isPanModeNotifier.dispose();
    isActivelyPanningNotifier.dispose();
    maskVisibleNotifier.dispose();
    hoverCanvasPosNotifier.dispose();
    brushSliderPreviewNotifier.dispose();
    compareSplitNotifier.dispose();
    activeHandleNotifier.dispose();
    liveSelectionNotifier.dispose();
    livePaintRevision.dispose();
  }
}

/// 已提交描边的 [ui.Picture] 录制缓存持有者 (由 [_InpaintRepairCanvasState] 持有并释放)
class _InpaintMaskRenderState {
  ui.Picture? committedPicture;
  int committedPictureRevision = 0;
  bool committedHasEraser = false;
  List<InpaintBrushStroke>? committedCacheKey;
  Size committedCacheSize = Size.zero;
  Color? committedCacheColor;

  ui.Picture? buildCommittedPicture(
    List<InpaintBrushStroke> strokes,
    Rect imageRect, {
    required Color maskColor,
    required void Function(
      ui.Canvas canvas,
      List<Offset> points,
      double radiusPx,
      Rect rect, {
      required bool isEraser,
      required Color maskColor,
    })
    paintStroke,
  }) {
    if (strokes.isEmpty) {
      if (committedPicture != null) {
        committedPicture?.dispose();
        committedPicture = null;
        committedPictureRevision++;
      }
      committedHasEraser = false;
      committedCacheKey = strokes;
      committedCacheSize = imageRect.size;
      committedCacheColor = maskColor;
      return null;
    }
    if (identical(strokes, committedCacheKey) &&
        committedCacheSize == imageRect.size &&
        committedCacheColor == maskColor &&
        committedPicture != null) {
      return committedPicture;
    }

    committedPicture?.dispose();
    final recorder = ui.PictureRecorder();
    final localRect = Offset.zero & imageRect.size;
    final canvas = ui.Canvas(recorder, localRect);

    final shortSide = math.min(imageRect.width, imageRect.height);
    var hasEraser = false;
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      if (stroke.isEraser) hasEraser = true;
      paintStroke(
        canvas,
        stroke.points,
        stroke.radius * shortSide,
        localRect,
        isEraser: stroke.isEraser,
        maskColor: maskColor,
      );
    }

    committedPicture = recorder.endRecording();
    committedPictureRevision++;
    committedHasEraser = hasEraser;
    committedCacheKey = strokes;
    committedCacheSize = imageRect.size;
    committedCacheColor = maskColor;
    return committedPicture;
  }

  void dispose() {
    committedPicture?.dispose();
    committedPicture = null;
  }
}
