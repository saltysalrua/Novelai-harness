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
    _pointer.activePointers[e.pointer] = e.localPosition;

    // 第二指落下：取消可能误触的单指起笔或拉帘拖拽，无缝切入双指缩放与平移
    if (_pointer.activePointers.length >= 2) {
      _cancelActiveDrawing();
      _pointer.isDraggingCompareSplit = false;
      _pointer.compareSplitPointerId = null;
      _pointer.isViewportPanning = false;
      _pointer.panPointerId = null;
      _pointer.isActivelyPanningNotifier.value = false;
      _pointer.isPinchZooming = true;
      final pts = _pointer.activePointers.values
          .take(2)
          .toList(growable: false);
      _pointer.lastPinchFocal = (pts[0] + pts[1]) / 2;
      _pointer.lastPinchSpan = (pts[0] - pts[1]).distance;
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
        !_pointer.isSpacePressedNotifier.value) {
      final matrix = _viewport.transformController.value;
      final imgViewport = MatrixUtils.transformRect(matrix, imageRect);
      final splitSceneX =
          imageRect.left +
          _pointer.compareSplitNotifier.value * imageRect.width;
      final splitViewportX = MatrixUtils.transformPoint(
        matrix,
        Offset(splitSceneX, imageRect.top),
      ).dx;
      if ((e.localPosition.dx - splitViewportX).abs() <= 28.0 &&
          e.localPosition.dy >= imgViewport.top - 16.0 &&
          e.localPosition.dy <= imgViewport.bottom + 16.0) {
        _pointer.isDraggingCompareSplit = true;
        _pointer.compareSplitPointerId = e.pointer;
        _syncCanvasMotionHold();
        return;
      }
    }

    final shouldPan =
        isMiddleOrRight ||
        _pointer.isSpacePressedNotifier.value ||
        _pointer.isPanModeNotifier.value ||
        isAiEdit ||
        isExecuting ||
        isReviewing;

    if (shouldPan) {
      _pointer.isViewportPanning = true;
      _pointer.panPointerId = e.pointer;
      _pointer.lastPanPos = e.localPosition;
      _pointer.isActivelyPanningNotifier.value = true;
      _syncCanvasMotionHold();
      return;
    }

    final scenePos = _viewport.transformController.toScene(e.localPosition);

    // 画笔与橡皮仅在底图区域内起笔，避免点击画布空白边距误盖章
    if ((tool == InpaintTool.brush || tool == InpaintTool.eraser) &&
        !imageRect.contains(scenePos)) {
      return;
    }

    // 隐藏蒙版状态下起笔自动恢复显示，避免盲涂
    if (!_pointer.maskVisibleNotifier.value) {
      _pointer.maskVisibleNotifier.value = true;
    }

    _pointer.drawPointerId = e.pointer;
    _syncCanvasMotionHold();
    _onDrawStart(scenePos, imageRect, _currentDisplaySelNorm(inpaint, tool));
  }

  void _handleCanvasPointerMove(
    PointerMoveEvent e, {
    required Size canvasSize,
    required Rect imageRect,
  }) {
    _pointer.activePointers[e.pointer] = e.localPosition;
    if (e.kind == PointerDeviceKind.mouse) {
      _pointer.hoverCanvasPosNotifier.value = e.localPosition;
    }

    if (_pointer.isPinchZooming && _pointer.activePointers.length >= 2) {
      final pts = _pointer.activePointers.values
          .take(2)
          .toList(growable: false);
      final newFocal = (pts[0] + pts[1]) / 2;
      final newSpan = (pts[0] - pts[1]).distance;
      final scaleDelta = (_pointer.lastPinchSpan > 4.0 && newSpan > 4.0)
          ? (newSpan / _pointer.lastPinchSpan)
          : 1.0;
      _viewport.transformController.value = _scaleAround(
        _currentScale * scaleDelta,
        _pointer.lastPinchFocal,
        nextAnchor: newFocal,
        canvasSize: canvasSize,
        imageRect: imageRect,
      );
      _pointer.lastPinchFocal = newFocal;
      _pointer.lastPinchSpan = newSpan;
      return;
    }

    if (_pointer.isDraggingCompareSplit &&
        e.pointer == _pointer.compareSplitPointerId) {
      if (imageRect.width > 0) {
        final sceneX = _viewport.transformController
            .toScene(e.localPosition)
            .dx;
        _pointer.compareSplitNotifier.value =
            ((sceneX - imageRect.left) / imageRect.width).clamp(0.0, 1.0);
      }
      return;
    }

    if (_pointer.isViewportPanning && e.pointer == _pointer.panPointerId) {
      final delta = e.localPosition - _pointer.lastPanPos;
      _pointer.lastPanPos = e.localPosition;
      final next = Matrix4.copy(_viewport.transformController.value)
        ..storage[12] += delta.dx
        ..storage[13] += delta.dy;
      _viewport.transformController.value = _clampTransform(
        next,
        canvasSize,
        imageRect,
      );
      return;
    }

    if (_pointer.drawPointerId == e.pointer) {
      final scenePos = _viewport.transformController.toScene(e.localPosition);
      _onDrawUpdate(scenePos, imageRect);
    }
  }

  void _handleCanvasPointerUpOrCancel(
    PointerEvent e, {
    required bool cancelled,
  }) {
    _pointer.activePointers.remove(e.pointer);

    if (_pointer.isPinchZooming) {
      if (_pointer.activePointers.length < 2) {
        _pointer.isPinchZooming = false;
        _syncCanvasMotionHold();
        _syncImageLod();
      }
      return;
    }

    if (_pointer.isDraggingCompareSplit &&
        e.pointer == _pointer.compareSplitPointerId) {
      _pointer.isDraggingCompareSplit = false;
      _pointer.compareSplitPointerId = null;
      _syncCanvasMotionHold();
      return;
    }

    if (_pointer.isViewportPanning && e.pointer == _pointer.panPointerId) {
      _pointer.isViewportPanning = false;
      _pointer.panPointerId = null;
      _pointer.isActivelyPanningNotifier.value = false;
      _syncCanvasMotionHold();
      return;
    }

    if (_pointer.drawPointerId == e.pointer) {
      _pointer.drawPointerId = null;
      _syncCanvasMotionHold();
      if (cancelled) {
        _cancelActiveDrawing();
      } else {
        _onDrawEnd();
      }
    }
  }

  void _cancelActiveDrawing() {
    _pointer.drawPointerId = null;
    _syncCanvasMotionHold();
    if (_pointer.liveStrokePoints.isNotEmpty) {
      _pointer.liveStrokePoints.clear();
      _pointer.livePaintRevision.value++;
    }
    if (_pointer.rectDragMode != _RectDragMode.none ||
        _pointer.liveSelectionNotifier.value != null) {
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
        _pointer.rectDragMode = inside
            ? _RectDragMode.move
            : _RectDragMode.marquee;
        _pointer.dragBaseRect = selNorm;
        _pointer.dragStartNorm = norm;
        if (_pointer.rectDragMode == _RectDragMode.marquee) {
          _pointer.liveSelectionNotifier.value = Rect.fromPoints(norm, norm);
        }
      case InpaintTool.brush:
      case InpaintTool.eraser:
        _pointer.liveStrokePoints.clear();
        _pointer.liveStrokePoints.add(norm);
        _pointer.livePaintRevision.value++;
    }
  }

  void _onDrawUpdate(Offset scenePoint, Rect imageRect) {
    final vm = widget.viewModel;
    final norm = _sceneToNormalized(scenePoint, imageRect);
    switch (vm.inpaint.tool) {
      case InpaintTool.rect:
        final start = _pointer.dragStartNorm;
        if (start == null) return;
        if (_pointer.rectDragMode == _RectDragMode.marquee) {
          _pointer.liveSelectionNotifier.value = Rect.fromPoints(start, norm);
        } else if (_pointer.rectDragMode == _RectDragMode.move) {
          final base = _pointer.dragBaseRect;
          if (base == null) return;
          final dx = norm.dx - start.dx;
          final dy = norm.dy - start.dy;
          _pointer.liveSelectionNotifier.value = Rect.fromLTWH(
            (base.left + dx).clamp(0.0, 1.0 - base.width),
            (base.top + dy).clamp(0.0, 1.0 - base.height),
            base.width,
            base.height,
          );
        }
      case InpaintTool.brush:
      case InpaintTool.eraser:
        if (_pointer.liveStrokePoints.isNotEmpty) {
          // 轻微抽稀：放大慢画时不产生冗余重复点，同时保留足够密度
          final minDelta = 1.0 / math.max(_viewport.srcW, _viewport.srcH);
          if ((norm - _pointer.liveStrokePoints.last).distance < minDelta) {
            return;
          }
        }
        _pointer.liveStrokePoints.add(norm);
        _pointer.livePaintRevision.value++;
    }
  }

  void _onDrawEnd() {
    final vm = widget.viewModel;
    switch (vm.inpaint.tool) {
      case InpaintTool.rect:
        final r = _pointer.liveSelectionNotifier.value;
        if (r != null && r.width > 0.008 && r.height > 0.008) {
          vm.inpaint.setSelectionRect(_normRectInside(r));
        }
        _resetRectDrag();
      case InpaintTool.brush:
      case InpaintTool.eraser:
        if (_pointer.liveStrokePoints.isNotEmpty) {
          vm.inpaint.commitStroke(
            List<Offset>.of(_pointer.liveStrokePoints),
            erase: vm.inpaint.tool == InpaintTool.eraser,
          );
        }
        _pointer.liveStrokePoints.clear();
        _pointer.livePaintRevision.value++;
    }
  }

  void _resetRectDrag() => _pointer.resetRectDrag();

  MouseCursor _resolveCanvasCursor({
    required InpaintParams inpaint,
    required InpaintTool tool,
    required bool isAiEdit,
    required bool isExecuting,
    required bool isReviewing,
    required InpaintCompareViewMode compareMode,
    required Rect imageRect,
  }) {
    if (_pointer.isDraggingCompareSplit) {
      return SystemMouseCursors.resizeLeftRight;
    }
    if (_pointer.isActivelyPanningNotifier.value) {
      return SystemMouseCursors.grabbing;
    }
    final hover = _pointer.hoverCanvasPosNotifier.value;
    if (isReviewing &&
        !isExecuting &&
        compareMode == InpaintCompareViewMode.split &&
        hover != null &&
        !_pointer.isSpacePressedNotifier.value) {
      final matrix = _viewport.transformController.value;
      final imgViewport = MatrixUtils.transformRect(matrix, imageRect);
      final splitSceneX =
          imageRect.left +
          _pointer.compareSplitNotifier.value * imageRect.width;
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
    if (_pointer.isSpacePressedNotifier.value ||
        _pointer.isPanModeNotifier.value ||
        isAiEdit ||
        isExecuting ||
        isReviewing) {
      return SystemMouseCursors.grab;
    }
    if (tool == InpaintTool.brush || tool == InpaintTool.eraser) {
      if (hover != null &&
          imageRect.contains(_viewport.transformController.toScene(hover))) {
        return SystemMouseCursors.none;
      }
      return SystemMouseCursors.basic;
    }
    if (tool == InpaintTool.rect && hover != null) {
      final selNorm = _currentDisplaySelNorm(inpaint, tool);
      if (selNorm != null) {
        final scenePos = _viewport.transformController.toScene(hover);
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
