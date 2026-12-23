part of '../inpaint_canvas_overlay.dart';

extension _InpaintCanvasGestures on _InpaintRepairCanvasState {
  void _paintStrokeOn(
    ui.Canvas canvas,
    List<Offset> points,
    double radiusPx,
    Rect rect, {
    required bool isEraser,
    required Color maskColor,
  }) {
    if (points.isEmpty || radiusPx <= 0) return;
    final ui.Color color = isEraser
        ? const ui.Color(0xFF000000)
        : maskColor.withValues(alpha: 0.42);
    final ui.BlendMode blend = isEraser
        ? ui.BlendMode.clear
        : ui.BlendMode.srcOver;
    Offset toCanvas(Offset p) =>
        Offset(rect.left + p.dx * rect.width, rect.top + p.dy * rect.height);

    if (points.length == 1) {
      canvas.drawCircle(
        toCanvas(points.first),
        radiusPx,
        ui.Paint()
          ..style = ui.PaintingStyle.fill
          ..color = color
          ..blendMode = blend
          ..isAntiAlias = true,
      );
      return;
    }

    final path = ui.Path()
      ..moveTo(toCanvas(points.first).dx, toCanvas(points.first).dy);
    for (final p in points.skip(1)) {
      path.lineTo(toCanvas(p).dx, toCanvas(p).dy);
    }
    final paint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = radiusPx * 2
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..color = color
      ..blendMode = blend
      ..isAntiAlias = true;
    canvas.drawPath(path, paint);
  }

  // ---------------------------------------------------------------------------
  // 指针状态机 (单指绘制 / 单点盖章 / 空格与中右键漫游 / 双指捏合缩放与平移)
  // ---------------------------------------------------------------------------

  void _handleCanvasPointerDown(
    PointerDownEvent e, {
    required Size canvasSize,
    required Rect imageRect,
    required InpaintParams inpaint,
    required InpaintTool tool,
    required bool isAiEdit,
    required bool isExecuting,
    required bool isReviewing,
    required InpaintCompareViewMode compareMode,
  }) {
    _activePointers[e.pointer] = e.localPosition;

    // 第二指落下：取消可能误触的单指起笔或拉帘拖拽，无缝切入双指缩放与平移
    if (_activePointers.length >= 2) {
      _cancelActiveDrawing();
      _isDraggingCompareSplit = false;
      _compareSplitPointerId = null;
      _isViewportPanning = false;
      _panPointerId = null;
      _isActivelyPanningNotifier.value = false;
      _isPinchZooming = true;
      final pts = _activePointers.values.take(2).toList(growable: false);
      _lastPinchFocal = (pts[0] + pts[1]) / 2;
      _lastPinchSpan = (pts[0] - pts[1]).distance;
      _syncCanvasMotionHold();
      return;
    }

    final isMiddleOrRight =
        (e.buttons & kMiddleMouseButton) != 0 ||
        (e.buttons & kSecondaryMouseButton) != 0;

    // 分屏拉帘对比态：命中分隔线附近 (±28px) 优先接管拉帘滑动
    if (!isMiddleOrRight &&
        !isExecuting &&
        isReviewing &&
        compareMode == InpaintCompareViewMode.split &&
        !_isSpacePressedNotifier.value) {
      final matrix = _transformController.value;
      final imgViewport = MatrixUtils.transformRect(matrix, imageRect);
      final splitSceneX =
          imageRect.left + _compareSplitNotifier.value * imageRect.width;
      final splitViewportX = MatrixUtils.transformPoint(
        matrix,
        Offset(splitSceneX, imageRect.top),
      ).dx;
      if ((e.localPosition.dx - splitViewportX).abs() <= 28.0 &&
          e.localPosition.dy >= imgViewport.top - 16.0 &&
          e.localPosition.dy <= imgViewport.bottom + 16.0) {
        _isDraggingCompareSplit = true;
        _compareSplitPointerId = e.pointer;
        _syncCanvasMotionHold();
        return;
      }
    }

    final shouldPan =
        isMiddleOrRight ||
        _isSpacePressedNotifier.value ||
        _isPanModeNotifier.value ||
        isAiEdit ||
        isExecuting ||
        isReviewing;

    if (shouldPan) {
      _isViewportPanning = true;
      _panPointerId = e.pointer;
      _lastPanPos = e.localPosition;
      _isActivelyPanningNotifier.value = true;
      _syncCanvasMotionHold();
      return;
    }

    final scenePos = _transformController.toScene(e.localPosition);

    // 画笔与橡皮仅在底图区域内起笔，避免点击画布空白边距误盖章
    if ((tool == InpaintTool.brush || tool == InpaintTool.eraser) &&
        !imageRect.contains(scenePos)) {
      return;
    }

    // 隐藏蒙版状态下起笔自动恢复显示，避免盲涂
    if (!_maskVisibleNotifier.value) {
      _maskVisibleNotifier.value = true;
    }

    _drawPointerId = e.pointer;
    _syncCanvasMotionHold();
    _onDrawStart(scenePos, imageRect, _currentDisplaySelNorm(inpaint, tool));
  }

  void _handleCanvasPointerMove(
    PointerMoveEvent e, {
    required Size canvasSize,
    required Rect imageRect,
  }) {
    _activePointers[e.pointer] = e.localPosition;
    if (e.kind == PointerDeviceKind.mouse) {
      _hoverCanvasPosNotifier.value = e.localPosition;
    }

    if (_isPinchZooming && _activePointers.length >= 2) {
      final pts = _activePointers.values.take(2).toList(growable: false);
      final newFocal = (pts[0] + pts[1]) / 2;
      final newSpan = (pts[0] - pts[1]).distance;
      final scaleDelta = (_lastPinchSpan > 4.0 && newSpan > 4.0)
          ? (newSpan / _lastPinchSpan)
          : 1.0;
      _transformController.value = _scaleAround(
        _currentScale * scaleDelta,
        _lastPinchFocal,
        nextAnchor: newFocal,
        canvasSize: canvasSize,
        imageRect: imageRect,
      );
      _lastPinchFocal = newFocal;
      _lastPinchSpan = newSpan;
      return;
    }

    if (_isDraggingCompareSplit && e.pointer == _compareSplitPointerId) {
      if (imageRect.width > 0) {
        final sceneX = _transformController.toScene(e.localPosition).dx;
        _compareSplitNotifier.value =
            ((sceneX - imageRect.left) / imageRect.width).clamp(0.0, 1.0);
      }
      return;
    }

    if (_isViewportPanning && e.pointer == _panPointerId) {
      final delta = e.localPosition - _lastPanPos;
      _lastPanPos = e.localPosition;
      final next = Matrix4.copy(_transformController.value)
        ..storage[12] += delta.dx
        ..storage[13] += delta.dy;
      _transformController.value = _clampTransform(next, canvasSize, imageRect);
      return;
    }

    if (_drawPointerId == e.pointer) {
      final scenePos = _transformController.toScene(e.localPosition);
      _onDrawUpdate(scenePos, imageRect);
    }
  }

  void _handleCanvasPointerUpOrCancel(
    PointerEvent e, {
    required bool cancelled,
  }) {
    _activePointers.remove(e.pointer);

    if (_isPinchZooming) {
      if (_activePointers.length < 2) {
        _isPinchZooming = false;
        _syncCanvasMotionHold();
        _syncImageLod();
      }
      return;
    }

    if (_isDraggingCompareSplit && e.pointer == _compareSplitPointerId) {
      _isDraggingCompareSplit = false;
      _compareSplitPointerId = null;
      _syncCanvasMotionHold();
      return;
    }

    if (_isViewportPanning && e.pointer == _panPointerId) {
      _isViewportPanning = false;
      _panPointerId = null;
      _isActivelyPanningNotifier.value = false;
      _syncCanvasMotionHold();
      return;
    }

    if (_drawPointerId == e.pointer) {
      _drawPointerId = null;
      _syncCanvasMotionHold();
      if (cancelled) {
        _cancelActiveDrawing();
      } else {
        _onDrawEnd();
      }
    }
  }

  void _cancelActiveDrawing() {
    _drawPointerId = null;
    _syncCanvasMotionHold();
    if (_liveStrokePoints.isNotEmpty) {
      _liveStrokePoints.clear();
      _livePaintRevision.value++;
    }
    if (_rectDragMode != _RectDragMode.none ||
        _liveSelectionNotifier.value != null) {
      _resetRectDrag();
    }
  }

  void _onDrawStart(Offset scenePoint, Rect imageRect, Rect? selNorm) {
    final vm = widget.viewModel;
    final norm = _sceneToNormalized(scenePoint, imageRect);
    switch (vm.inpaint.tool) {
      case InpaintTool.rect:
        final inside =
            !vm.inpaint.params.hasEffectiveBrushMask &&
            selNorm != null &&
            Rect.fromLTWH(
              imageRect.left + selNorm.left * imageRect.width,
              imageRect.top + selNorm.top * imageRect.height,
              selNorm.width * imageRect.width,
              selNorm.height * imageRect.height,
            ).contains(scenePoint);
        _rectDragMode = inside ? _RectDragMode.move : _RectDragMode.marquee;
        _dragBaseRect = selNorm;
        _dragStartNorm = norm;
        if (_rectDragMode == _RectDragMode.marquee) {
          _liveSelectionNotifier.value = Rect.fromPoints(norm, norm);
        }
      case InpaintTool.brush:
      case InpaintTool.eraser:
        _liveStrokePoints.clear();
        _liveStrokePoints.add(norm);
        _livePaintRevision.value++;
    }
  }

  void _onDrawUpdate(Offset scenePoint, Rect imageRect) {
    final vm = widget.viewModel;
    final norm = _sceneToNormalized(scenePoint, imageRect);
    switch (vm.inpaint.tool) {
      case InpaintTool.rect:
        final start = _dragStartNorm;
        if (start == null) return;
        if (_rectDragMode == _RectDragMode.marquee) {
          _liveSelectionNotifier.value = Rect.fromPoints(start, norm);
        } else if (_rectDragMode == _RectDragMode.move) {
          final base = _dragBaseRect;
          if (base == null) return;
          final dx = norm.dx - start.dx;
          final dy = norm.dy - start.dy;
          _liveSelectionNotifier.value = Rect.fromLTWH(
            (base.left + dx).clamp(0.0, 1.0 - base.width),
            (base.top + dy).clamp(0.0, 1.0 - base.height),
            base.width,
            base.height,
          );
        }
      case InpaintTool.brush:
      case InpaintTool.eraser:
        if (_liveStrokePoints.isNotEmpty) {
          // 轻微抽稀：放大慢画时不产生冗余重复点，同时保留足够密度
          final minDelta = 1.0 / math.max(_srcW, _srcH);
          if ((norm - _liveStrokePoints.last).distance < minDelta) return;
        }
        _liveStrokePoints.add(norm);
        _livePaintRevision.value++;
    }
  }

  void _onDrawEnd() {
    final vm = widget.viewModel;
    switch (vm.inpaint.tool) {
      case InpaintTool.rect:
        final r = _liveSelectionNotifier.value;
        if (r != null && r.width > 0.008 && r.height > 0.008) {
          vm.inpaint.setSelectionRect(_normRectInside(r));
        }
        _resetRectDrag();
      case InpaintTool.brush:
      case InpaintTool.eraser:
        if (_liveStrokePoints.isNotEmpty) {
          vm.inpaint.commitStroke(
            List<Offset>.of(_liveStrokePoints),
            erase: vm.inpaint.tool == InpaintTool.eraser,
          );
        }
        _liveStrokePoints.clear();
        _livePaintRevision.value++;
    }
  }

  void _resetRectDrag() {
    _rectDragMode = _RectDragMode.none;
    _activeHandleNotifier.value = -1;
    _liveSelectionNotifier.value = null;
    _dragBaseRect = null;
    _dragStartNorm = null;
    _handleDragStartGlobal = null;
  }

  MouseCursor _resolveCanvasCursor({
    required InpaintParams inpaint,
    required InpaintTool tool,
    required bool isAiEdit,
    required bool isExecuting,
    required bool isReviewing,
    required InpaintCompareViewMode compareMode,
    required Rect imageRect,
  }) {
    if (_isDraggingCompareSplit) return SystemMouseCursors.resizeLeftRight;
    if (_isActivelyPanningNotifier.value) return SystemMouseCursors.grabbing;
    final hover = _hoverCanvasPosNotifier.value;
    if (isReviewing &&
        !isExecuting &&
        compareMode == InpaintCompareViewMode.split &&
        hover != null &&
        !_isSpacePressedNotifier.value) {
      final matrix = _transformController.value;
      final imgViewport = MatrixUtils.transformRect(matrix, imageRect);
      final splitSceneX =
          imageRect.left + _compareSplitNotifier.value * imageRect.width;
      final splitViewportX = MatrixUtils.transformPoint(
        matrix,
        Offset(splitSceneX, imageRect.top),
      ).dx;
      if ((hover.dx - splitViewportX).abs() <= 24.0 &&
          hover.dy >= imgViewport.top - 12.0 &&
          hover.dy <= imgViewport.bottom + 12.0) {
        return SystemMouseCursors.resizeLeftRight;
      }
    }
    if (_isSpacePressedNotifier.value ||
        _isPanModeNotifier.value ||
        isAiEdit ||
        isExecuting ||
        isReviewing) {
      return SystemMouseCursors.grab;
    }
    if (tool == InpaintTool.brush || tool == InpaintTool.eraser) {
      if (hover != null &&
          imageRect.contains(_transformController.toScene(hover))) {
        return SystemMouseCursors.none;
      }
      return SystemMouseCursors.basic;
    }
    if (tool == InpaintTool.rect && hover != null) {
      final selNorm = _currentDisplaySelNorm(inpaint, tool);
      if (selNorm != null) {
        final scenePos = _transformController.toScene(hover);
        final selScene = Rect.fromLTWH(
          imageRect.left + selNorm.left * imageRect.width,
          imageRect.top + selNorm.top * imageRect.height,
          selNorm.width * imageRect.width,
          selNorm.height * imageRect.height,
        );
        if (selScene.contains(scenePos)) return SystemMouseCursors.move;
      }
      return SystemMouseCursors.precise;
    }
    return SystemMouseCursors.basic;
  }

  // ---------------------------------------------------------------------------
  // build
  // ---------------------------------------------------------------------------
}
