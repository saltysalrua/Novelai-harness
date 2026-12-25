part of '../inpaint_canvas_overlay.dart';

extension _InpaintCanvasLayout on _InpaintRepairCanvasState {
  Widget _buildOverlayBody(BuildContext context) {
    return BackdropGroup(
      backdropKey: _viewport.backdropKey,
      child: AppFloatingDockBlurScope(
        suspendBlur: _viewport.blurMotionController,
        controller: _viewport.blurMotionController,
        child: ListenableBuilder(
          listenable: _overlayListenable,
          builder: (context, _) {
            final vm = widget.viewModel;
            final inpaint = vm.inpaint.params;
            final image = vm.inpaint.sourceImage;
            final isAiEdit = inpaint.mode == InpaintMode.aiEdit;
            final isExecuting =
                vm.inpaint.isExecutingInpaint || vm.inpaint.isExecutingAiEdit;
            final isReviewing = vm.inpaint.isReviewingResult && !isExecuting;
            final activeResult = vm.inpaint.activeResult;
            final compareMode = vm.inpaint.compareViewMode;
            final mediaPadding = MediaQuery.paddingOf(context);
            _viewport.topSafeInset = widget.compact ? mediaPadding.top : 0.0;
            _viewport.bottomSafeInset = widget.compact
                ? mediaPadding.bottom
                : 0.0;

            final edge = widget.compact ? 10.0 : 16.0;
            const btnSize = 28.0;
            const dockHeight = btnSize + 8.0;

            if (image == null) {
              return _InpaintEmptyCanvasView(
                compact: widget.compact,
                edge: edge,
                onImportImage: () => pickAndImportImageForInpaint(context, vm),
                compactTopBar: widget.compact
                    ? _buildCompactTopBar(
                        context,
                        vm,
                        inpaint,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        hasImage: false,
                      )
                    : null,
                compactBottomStack: widget.compact
                    ? _buildCompactBottomStack(
                        context,
                        vm,
                        inpaint,
                        srcW: 1024,
                        srcH: 1024,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        hasImage: false,
                      )
                    : null,
                desktopBottomActionCard: widget.compact
                    ? null
                    : _buildBottomActionCard(
                        context,
                        vm,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        showStartAction: false,
                        btnSize: btnSize,
                      ),
              );
            }

            final srcW = image.params.width > 0 ? image.params.width : 1024;
            final srcH = image.params.height > 0 ? image.params.height : 1024;
            _viewport.srcW = srcW;
            _viewport.srcH = srcH;
            final isFocus = inpaint.mode == InpaintMode.focus;
            final tool = vm.inpaint.tool;
            final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;

            return LayoutBuilder(
              builder: (context, constraints) {
                final canvasSize = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                if (canvasSize.width <= 0 || canvasSize.height <= 0) {
                  return const SizedBox.shrink();
                }
                final imageRect = _imageRectOf(canvasSize, srcW, srcH);
                _viewport.canvasSize = canvasSize;
                _viewport.imageRect = imageRect;

                final maskColor = context.colors.coral;
                final committedPicture = _buildCommittedPicture(
                  inpaint.brushStrokes,
                  imageRect,
                  maskColor: maskColor,
                );

                return Stack(
                  children: [
                    Positioned.fill(
                      child: _InpaintCanvasViewport(
                        vm: vm,
                        inpaint: inpaint,
                        image: image,
                        activeResult: activeResult,
                        compareMode: compareMode,
                        tool: tool,
                        isFocus: isFocus,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        isReviewing: isReviewing,
                        srcW: srcW,
                        srcH: srcH,
                        dpr: dpr,
                        canvasSize: canvasSize,
                        imageRect: imageRect,
                        maskColor: maskColor,
                        committedPicture: committedPicture,
                        committedPictureRevision:
                            _maskRender.committedPictureRevision,
                        committedHasEraser: _maskRender.committedHasEraser,
                        viewport: _viewport,
                        pointer: _pointer,
                        cursorVisualListenable: _cursorVisualListenable,
                        maskLayerListenable: _maskLayerListenable,
                        selectionBorderListenable: _selectionBorderListenable,
                        viewportOverlayListenable: _viewportOverlayListenable,
                        cornerHandlesListenable: _cornerHandlesListenable,
                        compareOverlayListenable: _compareOverlayListenable,
                        onPointerSignal: _handlePointerSignal,
                        resolveCanvasCursor: () => _resolveCanvasCursor(
                          inpaint: inpaint,
                          tool: tool,
                          isAiEdit: isAiEdit,
                          isExecuting: isExecuting,
                          isReviewing: isReviewing,
                          compareMode: compareMode,
                          imageRect: imageRect,
                        ),
                        onPointerDown: (e) => _handleCanvasPointerDown(
                          e,
                          canvasSize: canvasSize,
                          imageRect: imageRect,
                          inpaint: inpaint,
                          tool: tool,
                          isAiEdit: isAiEdit,
                          isExecuting: isExecuting,
                          isReviewing: isReviewing,
                          compareMode: compareMode,
                        ),
                        onPointerMove: (e) => _handleCanvasPointerMove(
                          e,
                          canvasSize: canvasSize,
                          imageRect: imageRect,
                        ),
                        onPointerUp: (e) =>
                            _handleCanvasPointerUpOrCancel(e, cancelled: false),
                        onPointerCancel: (e) =>
                            _handleCanvasPointerUpOrCancel(e, cancelled: true),
                        liveEffectiveSelNorm: () =>
                            _liveEffectiveSelNorm(inpaint),
                        liveContextCropNorm: (selNorm) =>
                            _liveContextCropNorm(selNorm, srcW, srcH),
                        currentDisplaySelNorm: () =>
                            _currentDisplaySelNorm(inpaint, tool),
                        buildCornerHandles:
                            (displaySelNorm, displaySelViewport) =>
                                _buildCornerHandles(
                                  imageRect,
                                  displaySelNorm,
                                  displaySelViewport,
                                  _pointer.activeHandleNotifier.value,
                                ),
                      ),
                    ),
                    if (widget.compact) ...[
                      _buildCompactTopBar(
                        context,
                        vm,
                        inpaint,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        hasImage: true,
                      ),
                      _buildCompactZoomResetPill(context),
                      _buildCompactBottomStack(
                        context,
                        vm,
                        inpaint,
                        srcW: srcW,
                        srcH: srcH,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        hasImage: true,
                      ),
                    ] else ...[
                      Positioned(
                        key: const ValueKey('inpaint-dock'),
                        top: 14,
                        left: vm.layout.isLeftSidebarCollapsed ? 60 : edge,
                        right: edge,
                        child: Center(
                          child: _buildToolDock(
                            context,
                            vm,
                            inpaint,
                            srcW: srcW,
                            srcH: srcH,
                            btnSize: btnSize,
                          ),
                        ),
                      ),
                      if (!isAiEdit && canvasSize.width >= 540)
                        Positioned(
                          key: const ValueKey('inpaint-cost-badge'),
                          top: 14,
                          right: edge,
                          height: dockHeight,
                          child: Center(
                            child: _buildCostBadge(context, vm, inpaint),
                          ),
                        ),
                      _buildBottomControlsBar(
                        context,
                        vm,
                        canvasWidth: canvasSize.width,
                        edge: edge,
                        btnSize: btnSize,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        showStartAction: vm.layout.isLeftSidebarCollapsed,
                      ),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 四角手柄
  // ---------------------------------------------------------------------------

  List<Widget> _buildCornerHandles(
    Rect imageRect,
    Rect selNorm,
    Rect selViewport,
    int activeHandleIndex,
  ) {
    const handleHit = 28.0;

    Rect applyDelta(Rect base, int corner, Offset deltaNorm) {
      var l = base.left;
      var t = base.top;
      var r = base.right;
      var b = base.bottom;
      switch (corner) {
        case 0: // TL
          l = (l + deltaNorm.dx).clamp(0.0, r - 0.01);
          t = (t + deltaNorm.dy).clamp(0.0, b - 0.01);
        case 1: // TR
          r = (r + deltaNorm.dx).clamp(l + 0.01, 1.0);
          t = (t + deltaNorm.dy).clamp(0.0, b - 0.01);
        case 2: // BR
          r = (r + deltaNorm.dx).clamp(l + 0.01, 1.0);
          b = (b + deltaNorm.dy).clamp(t + 0.01, 1.0);
        case 3: // BL
          l = (l + deltaNorm.dx).clamp(0.0, r - 0.01);
          b = (b + deltaNorm.dy).clamp(t + 0.01, 1.0);
      }
      return Rect.fromLTRB(l, t, r, b);
    }

    MouseCursor cursorForCorner(int corner) => switch (corner) {
      0 || 2 => SystemMouseCursors.resizeUpLeftDownRight,
      _ => SystemMouseCursors.resizeUpRightDownLeft,
    };

    Widget handle(int corner, Offset center) {
      return Positioned(
        key: ValueKey('inpaint-handle-$corner'),
        left: center.dx - handleHit / 2,
        top: center.dy - handleHit / 2,
        width: handleHit,
        height: handleHit,
        child: MouseRegion(
          cursor: cursorForCorner(corner),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) {
              _pointer.handleDragStartGlobal = d.globalPosition;
              _pointer.dragBaseRect = selNorm;
              _pointer.activeHandleNotifier.value = corner;
              _pointer.liveSelectionNotifier.value = selNorm;
            },
            onPanUpdate: (d) {
              final start = _pointer.handleDragStartGlobal;
              final base = _pointer.dragBaseRect;
              if (start == null || base == null) return;
              final scale = _currentScale;
              final deltaNorm = Offset(
                (d.globalPosition.dx - start.dx) / (imageRect.width * scale),
                (d.globalPosition.dy - start.dy) / (imageRect.height * scale),
              );
              _pointer.liveSelectionNotifier.value = _normRectInside(
                applyDelta(base, corner, deltaNorm),
              );
            },
            onPanEnd: (_) {
              final r = _pointer.liveSelectionNotifier.value;
              if (r != null && r.width > 0.008 && r.height > 0.008) {
                widget.viewModel.inpaint.setSelectionRect(_normRectInside(r));
              }
              _resetRectDrag();
            },
            onPanCancel: _resetRectDrag,
            child: Center(
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: activeHandleIndex == corner
                        ? context.colors.error
                        : context.colors.primary,
                    width: 2.2,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 3,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return [
      handle(0, selViewport.topLeft),
      handle(1, selViewport.topRight),
      handle(2, selViewport.bottomRight),
      handle(3, selViewport.bottomLeft),
    ];
  }
}

/// 空底图时的修复画板占位视图
class _InpaintEmptyCanvasView extends StatelessWidget {
  final bool compact;
  final double edge;
  final VoidCallback onImportImage;
  final Widget? compactTopBar;
  final Widget? compactBottomStack;
  final Widget? desktopBottomActionCard;

  const _InpaintEmptyCanvasView({
    required this.compact,
    required this.edge,
    required this.onImportImage,
    this.compactTopBar,
    this.compactBottomStack,
    this.desktopBottomActionCard,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.inpaintOverlayEmptyHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                AppActionButton(
                  label: l10n.inpaintImportImage,
                  icon: Icons.add_photo_alternate_outlined,
                  variant: AppActionButtonVariant.outlined,
                  onPressed: onImportImage,
                ),
              ],
            ),
          ),
        ),
        if (compact) ...[
          ?compactTopBar,
          ?compactBottomStack,
        ] else if (desktopBottomActionCard != null)
          Positioned(
            bottom: edge,
            right: edge,
            child: desktopBottomActionCard!,
          ),
      ],
    );
  }
}

/// 可缩放画布主视口区域 (含滚轮监听、动态光标、场景变换层与视口空间叠加层)
class _InpaintCanvasViewport extends StatelessWidget {
  final StudioViewModel vm;
  final InpaintParams inpaint;
  final NaiGeneratedImage image;
  final NaiGeneratedImage? activeResult;
  final InpaintCompareViewMode compareMode;
  final InpaintTool tool;
  final bool isFocus;
  final bool isAiEdit;
  final bool isExecuting;
  final bool isReviewing;
  final int srcW;
  final int srcH;
  final double dpr;
  final Size canvasSize;
  final Rect imageRect;
  final Color maskColor;
  final ui.Picture? committedPicture;
  final int committedPictureRevision;
  final bool committedHasEraser;
  final _InpaintViewportState viewport;
  final _InpaintPointerState pointer;
  final Listenable cursorVisualListenable;
  final Listenable maskLayerListenable;
  final Listenable selectionBorderListenable;
  final Listenable viewportOverlayListenable;
  final Listenable cornerHandlesListenable;
  final Listenable compareOverlayListenable;
  final ValueChanged<PointerSignalEvent> onPointerSignal;
  final MouseCursor Function() resolveCanvasCursor;
  final PointerDownEventListener onPointerDown;
  final PointerMoveEventListener onPointerMove;
  final PointerUpEventListener onPointerUp;
  final PointerCancelEventListener onPointerCancel;
  final Rect? Function() liveEffectiveSelNorm;
  final Rect? Function(Rect? selNorm) liveContextCropNorm;
  final Rect? Function() currentDisplaySelNorm;
  final List<Widget> Function(Rect displaySelNorm, Rect displaySelViewport)
  buildCornerHandles;

  const _InpaintCanvasViewport({
    required this.vm,
    required this.inpaint,
    required this.image,
    required this.activeResult,
    required this.compareMode,
    required this.tool,
    required this.isFocus,
    required this.isAiEdit,
    required this.isExecuting,
    required this.isReviewing,
    required this.srcW,
    required this.srcH,
    required this.dpr,
    required this.canvasSize,
    required this.imageRect,
    required this.maskColor,
    required this.committedPicture,
    required this.committedPictureRevision,
    required this.committedHasEraser,
    required this.viewport,
    required this.pointer,
    required this.cursorVisualListenable,
    required this.maskLayerListenable,
    required this.selectionBorderListenable,
    required this.viewportOverlayListenable,
    required this.cornerHandlesListenable,
    required this.compareOverlayListenable,
    required this.onPointerSignal,
    required this.resolveCanvasCursor,
    required this.onPointerDown,
    required this.onPointerMove,
    required this.onPointerUp,
    required this.onPointerCancel,
    required this.liveEffectiveSelNorm,
    required this.liveContextCropNorm,
    required this.currentDisplaySelNorm,
    required this.buildCornerHandles,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ClipRect(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: onPointerSignal,
        child: ListenableBuilder(
          listenable: cursorVisualListenable,
          builder: (context, child) => MouseRegion(
            cursor: resolveCanvasCursor(),
            onHover: (e) =>
                pointer.hoverCanvasPosNotifier.value = e.localPosition,
            onExit: (_) => pointer.hoverCanvasPosNotifier.value = null,
            child: child,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildTransformedScene(),
              if (isFocus && !isReviewing)
                Positioned.fill(
                  child: _InpaintFocusCropOverlay(
                    listenable: viewportOverlayListenable,
                    maskVisibleNotifier: pointer.maskVisibleNotifier,
                    transformController: viewport.transformController,
                    imageRect: imageRect,
                    contextPadding: inpaint.contextPadding,
                    liveEffectiveSelNorm: liveEffectiveSelNorm,
                    liveContextCropNorm: liveContextCropNorm,
                  ),
                ),
              Positioned.fill(
                key: const ValueKey('inpaint-gesture'),
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: onPointerDown,
                  onPointerMove: onPointerMove,
                  onPointerUp: onPointerUp,
                  onPointerCancel: onPointerCancel,
                  child: const SizedBox.expand(),
                ),
              ),
              if (!isExecuting &&
                  !isAiEdit &&
                  !isReviewing &&
                  tool == InpaintTool.rect &&
                  !inpaint.hasEffectiveBrushMask)
                Positioned.fill(
                  child: _InpaintCornerHandlesOverlay(
                    listenable: cornerHandlesListenable,
                    maskVisibleNotifier: pointer.maskVisibleNotifier,
                    isPanModeNotifier: pointer.isPanModeNotifier,
                    isSpacePressedNotifier: pointer.isSpacePressedNotifier,
                    transformController: viewport.transformController,
                    imageRect: imageRect,
                    currentDisplaySelNorm: currentDisplaySelNorm,
                    buildCornerHandles: buildCornerHandles,
                  ),
                ),
              if (!isExecuting && !isAiEdit && !isReviewing)
                Positioned.fill(child: _buildBrushCursorOverlay()),
              if (!isExecuting &&
                  isReviewing &&
                  compareMode == InpaintCompareViewMode.split)
                Positioned.fill(
                  key: const ValueKey('inpaint-split-overlay'),
                  child: _CompareSplitOverlay(
                    listenable: compareOverlayListenable,
                    splitNotifier: pointer.compareSplitNotifier,
                    transformController: viewport.transformController,
                    imageRect: imageRect,
                    canvasSize: canvasSize,
                    beforeLabel: l10n.inpaintCompareOriginal,
                    afterLabel: l10n.inpaintCompareResult,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTransformedScene() {
    return _InpaintTransformedScene(
      vm: vm,
      inpaint: inpaint,
      image: image,
      activeResult: activeResult,
      compareMode: compareMode,
      tool: tool,
      isFocus: isFocus,
      isAiEdit: isAiEdit,
      isExecuting: isExecuting,
      isReviewing: isReviewing,
      srcW: srcW,
      srcH: srcH,
      dpr: dpr,
      imageRect: imageRect,
      maskColor: maskColor,
      committedPicture: committedPicture,
      committedPictureRevision: committedPictureRevision,
      committedHasEraser: committedHasEraser,
      viewport: viewport,
      pointer: pointer,
      maskLayerListenable: maskLayerListenable,
      selectionBorderListenable: selectionBorderListenable,
      liveEffectiveSelNorm: liveEffectiveSelNorm,
      liveContextCropNorm: liveContextCropNorm,
    );
  }

  Widget _buildBrushCursorOverlay() {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BrushCursorPainter(
            repaint: cursorVisualListenable,
            hoverPos: pointer.hoverCanvasPosNotifier,
            sliderPreviewRadius: pointer.brushSliderPreviewNotifier,
            transformController: viewport.transformController,
            isSpacePressed: pointer.isSpacePressedNotifier,
            isPanMode: pointer.isPanModeNotifier,
            isActivelyPanning: pointer.isActivelyPanningNotifier,
            tool: tool,
            brushRadius: inpaint.brushRadius,
            imageRect: imageRect,
            srcW: srcW,
            srcH: srcH,
            maskColor: maskColor,
          ),
        ),
      ),
    );
  }
}

/// 随视口矩阵整体缩放/平移的场景层 (底图 + 结果对比 + 蒙版 + 矩形边框 + 执行预览)
class _InpaintTransformedScene extends StatelessWidget {
  final StudioViewModel vm;
  final InpaintParams inpaint;
  final NaiGeneratedImage image;
  final NaiGeneratedImage? activeResult;
  final InpaintCompareViewMode compareMode;
  final InpaintTool tool;
  final bool isFocus;
  final bool isAiEdit;
  final bool isExecuting;
  final bool isReviewing;
  final int srcW;
  final int srcH;
  final double dpr;
  final Rect imageRect;
  final Color maskColor;
  final ui.Picture? committedPicture;
  final int committedPictureRevision;
  final bool committedHasEraser;
  final _InpaintViewportState viewport;
  final _InpaintPointerState pointer;
  final Listenable maskLayerListenable;
  final Listenable selectionBorderListenable;
  final Rect? Function() liveEffectiveSelNorm;
  final Rect? Function(Rect? selNorm) liveContextCropNorm;

  const _InpaintTransformedScene({
    required this.vm,
    required this.inpaint,
    required this.image,
    required this.activeResult,
    required this.compareMode,
    required this.tool,
    required this.isFocus,
    required this.isAiEdit,
    required this.isExecuting,
    required this.isReviewing,
    required this.srcW,
    required this.srcH,
    required this.dpr,
    required this.imageRect,
    required this.maskColor,
    required this.committedPicture,
    required this.committedPictureRevision,
    required this.committedHasEraser,
    required this.viewport,
    required this.pointer,
    required this.maskLayerListenable,
    required this.selectionBorderListenable,
    required this.liveEffectiveSelNorm,
    required this.liveContextCropNorm,
  });

  @override
  Widget build(BuildContext context) {
    final result = activeResult;
    return ValueListenableBuilder<Matrix4>(
      valueListenable: viewport.transformController,
      builder: (context, matrix, child) => Transform(
        transform: matrix,
        alignment: Alignment.topLeft,
        child: child,
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fromRect(
            key: const ValueKey('inpaint-src'),
            rect: imageRect,
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.smMd),
                child: _InpaintResolvedImage(
                  vm: vm,
                  image: image,
                  imageRect: imageRect,
                  nativeW: image.params.width > 0 ? image.params.width : 0,
                  nativeH: image.params.height > 0 ? image.params.height : 0,
                  dpr: dpr,
                  imageLodNotifier: viewport.imageLodNotifier,
                ),
              ),
            ),
          ),
          if (isReviewing &&
              result != null &&
              compareMode != InpaintCompareViewMode.original)
            Positioned.fromRect(
              key: const ValueKey('inpaint-result'),
              rect: imageRect,
              child: _InpaintResultImageLayer(
                vm: vm,
                activeResult: result,
                srcW: srcW,
                srcH: srcH,
                dpr: dpr,
                imageRect: imageRect,
                compareMode: compareMode,
                imageLodNotifier: viewport.imageLodNotifier,
                compareSplitNotifier: pointer.compareSplitNotifier,
              ),
            ),
          if (!isAiEdit && !isReviewing)
            Positioned.fromRect(
              key: const ValueKey('inpaint-mask'),
              rect: imageRect,
              child: _buildMaskLayer(context),
            ),
          if (!isAiEdit && !isReviewing && tool == InpaintTool.rect)
            Positioned.fromRect(
              rect: imageRect,
              child: _buildSelectionBorderLayer(context),
            ),
          if (isExecuting)
            Positioned.fill(
              child: _InpaintExecutionPreviewLayer(
                previewNotifier: vm.inpaintPreviewNotifier,
                isFocus: isFocus,
                imageRect: imageRect,
                liveEffectiveSelNorm: liveEffectiveSelNorm,
                liveContextCropNorm: liveContextCropNorm,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMaskLayer(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _InpaintMaskPainter(
            repaint: maskLayerListenable,
            committedPicture: committedPicture,
            committedRevision: committedPictureRevision,
            committedHasEraser: committedHasEraser,
            liveStroke: pointer.liveStrokePoints,
            liveStrokeIsEraser: tool == InpaintTool.eraser,
            liveBrushRadius: inpaint.brushRadius,
            tool: tool,
            baseSelectionRect: inpaint.selectionRect,
            effectiveBrushSelectionRect: inpaint.hasEffectiveBrushMask
                ? inpaint.effectiveSelectionRect
                : null,
            liveSelection: pointer.liveSelectionNotifier,
            hasEffectiveBrushMask: inpaint.hasEffectiveBrushMask,
            maskVisible: pointer.maskVisibleNotifier,
            isFocus: isFocus,
            contextPadding: inpaint.contextPadding,
            srcW: srcW,
            srcH: srcH,
            computeCropNorm: liveContextCropNorm,
            selectionColor: context.colors.primary,
            maskColor: maskColor,
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionBorderLayer(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _InpaintSelectionBorderPainter(
            repaint: selectionBorderListenable,
            baseSelectionRect: inpaint.selectionRect,
            liveSelection: pointer.liveSelectionNotifier,
            hasEffectiveBrushMask: inpaint.hasEffectiveBrushMask,
            maskVisible: pointer.maskVisibleNotifier,
            transformController: viewport.transformController,
            selectionColor: context.colors.primary,
          ),
        ),
      ),
    );
  }
}

/// 修复结果覆盖层 (结果检视 / 分屏拉帘右侧对比)
class _InpaintResultImageLayer extends StatelessWidget {
  final StudioViewModel vm;
  final NaiGeneratedImage activeResult;
  final int srcW;
  final int srcH;
  final double dpr;
  final Rect imageRect;
  final InpaintCompareViewMode compareMode;
  final ValueListenable<double> imageLodNotifier;
  final ValueListenable<double> compareSplitNotifier;

  const _InpaintResultImageLayer({
    required this.vm,
    required this.activeResult,
    required this.srcW,
    required this.srcH,
    required this.dpr,
    required this.imageRect,
    required this.compareMode,
    required this.imageLodNotifier,
    required this.compareSplitNotifier,
  });

  @override
  Widget build(BuildContext context) {
    final resW = activeResult.params.width > 0
        ? activeResult.params.width
        : srcW;
    final resH = activeResult.params.height > 0
        ? activeResult.params.height
        : srcH;
    final aspectDiff = ((resW / resH) - (srcW / srcH)).abs();
    final resultWidget = RepaintBoundary(
      child: _InpaintResolvedImage(
        vm: vm,
        image: activeResult,
        imageRect: imageRect,
        nativeW: activeResult.params.width > 0 ? activeResult.params.width : 0,
        nativeH: activeResult.params.height > 0
            ? activeResult.params.height
            : 0,
        dpr: dpr,
        imageLodNotifier: imageLodNotifier,
        fit: aspectDiff > 0.02 ? BoxFit.contain : BoxFit.fill,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.smMd),
      child: compareMode == InpaintCompareViewMode.split
          ? ValueListenableBuilder<double>(
              valueListenable: compareSplitNotifier,
              child: resultWidget,
              builder: (context, split, child) =>
                  ClipRect(clipper: _RightSplitClipper(split), child: child),
            )
          : resultWidget,
    );
  }
}

/// 执行中的中间帧预览层 (贴在外延裁剪框位置，随视口缩放)
class _InpaintExecutionPreviewLayer extends StatelessWidget {
  final ValueListenable<Uint8List?> previewNotifier;
  final bool isFocus;
  final Rect imageRect;
  final Rect? Function() liveEffectiveSelNorm;
  final Rect? Function(Rect? selNorm) liveContextCropNorm;

  const _InpaintExecutionPreviewLayer({
    required this.previewNotifier,
    required this.isFocus,
    required this.imageRect,
    required this.liveEffectiveSelNorm,
    required this.liveContextCropNorm,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: previewNotifier,
      builder: (context, bytes, _) {
        if (bytes == null) return const SizedBox.shrink();
        final cropNormRect = isFocus
            ? liveContextCropNorm(liveEffectiveSelNorm())
            : null;
        final cropCanvasRect = cropNormRect == null
            ? null
            : Rect.fromLTWH(
                imageRect.left + cropNormRect.left * imageRect.width,
                imageRect.top + cropNormRect.top * imageRect.height,
                cropNormRect.width * imageRect.width,
                cropNormRect.height * imageRect.height,
              );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fromRect(
              key: const ValueKey('inpaint-preview'),
              rect: (isFocus && cropCanvasRect != null)
                  ? cropCanvasRect
                  : imageRect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  cacheWidth: 256,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 焦点模式外延上下文框 (视口空间渲染，缩放后字号与边框始终清晰)
class _InpaintFocusCropOverlay extends StatelessWidget {
  final Listenable listenable;
  final ValueListenable<bool> maskVisibleNotifier;
  final TransformationController transformController;
  final Rect imageRect;
  final double contextPadding;
  final Rect? Function() liveEffectiveSelNorm;
  final Rect? Function(Rect? selNorm) liveContextCropNorm;

  const _InpaintFocusCropOverlay({
    required this.listenable,
    required this.maskVisibleNotifier,
    required this.transformController,
    required this.imageRect,
    required this.contextPadding,
    required this.liveEffectiveSelNorm,
    required this.liveContextCropNorm,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) {
          if (!maskVisibleNotifier.value) return const SizedBox.shrink();
          final cropNormRect = liveContextCropNorm(liveEffectiveSelNorm());
          if (cropNormRect == null) return const SizedBox.shrink();
          final cropSceneRect = Rect.fromLTWH(
            imageRect.left + cropNormRect.left * imageRect.width,
            imageRect.top + cropNormRect.top * imageRect.height,
            cropNormRect.width * imageRect.width,
            cropNormRect.height * imageRect.height,
          );
          final cropViewportRect = MatrixUtils.transformRect(
            transformController.value,
            cropSceneRect,
          );
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fromRect(
                key: const ValueKey('inpaint-crop-frame'),
                rect: cropViewportRect,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: context.colors.primary.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.primary,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(AppRadius.xs),
                          bottomRight: Radius.circular(AppRadius.xs),
                        ),
                      ),
                      child: Text(
                        l10n.inpaintOverlayContextCrop(contextPadding.round()),
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: context.colors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 四角缩放手柄叠加层 (视口空间定位，任何倍率下尺寸与命中区恒定)
class _InpaintCornerHandlesOverlay extends StatelessWidget {
  final Listenable listenable;
  final ValueListenable<bool> maskVisibleNotifier;
  final ValueListenable<bool> isPanModeNotifier;
  final ValueListenable<bool> isSpacePressedNotifier;
  final TransformationController transformController;
  final Rect imageRect;
  final Rect? Function() currentDisplaySelNorm;
  final List<Widget> Function(Rect displaySelNorm, Rect displaySelViewport)
  buildCornerHandles;

  const _InpaintCornerHandlesOverlay({
    required this.listenable,
    required this.maskVisibleNotifier,
    required this.isPanModeNotifier,
    required this.isSpacePressedNotifier,
    required this.transformController,
    required this.imageRect,
    required this.currentDisplaySelNorm,
    required this.buildCornerHandles,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        if (!maskVisibleNotifier.value ||
            isPanModeNotifier.value ||
            isSpacePressedNotifier.value) {
          return const SizedBox.shrink();
        }
        final displaySelNorm = currentDisplaySelNorm();
        if (displaySelNorm == null) return const SizedBox.shrink();
        final displaySelScene = Rect.fromLTWH(
          imageRect.left + displaySelNorm.left * imageRect.width,
          imageRect.top + displaySelNorm.top * imageRect.height,
          displaySelNorm.width * imageRect.width,
          displaySelNorm.height * imageRect.height,
        );
        final displaySelViewport = MatrixUtils.transformRect(
          transformController.value,
          displaySelScene,
        );
        return Stack(
          clipBehavior: Clip.none,
          children: buildCornerHandles(displaySelNorm, displaySelViewport),
        );
      },
    );
  }
}

/// 按当前视口缩放档位动态解码的高清图像渲染组件 (底图与候选修复结果共用，优先磁盘流式解码)
class _InpaintResolvedImage extends StatelessWidget {
  final StudioViewModel vm;
  final NaiGeneratedImage image;
  final Rect imageRect;
  final int nativeW;
  final int nativeH;
  final double dpr;
  final ValueListenable<double> imageLodNotifier;
  final BoxFit fit;

  const _InpaintResolvedImage({
    required this.vm,
    required this.image,
    required this.imageRect,
    required this.nativeW,
    required this.nativeH,
    required this.dpr,
    required this.imageLodNotifier,
    this.fit = BoxFit.fill,
  });

  Widget _buildPlaceholder(BuildContext context) {
    final thumb = image.thumbnailBytes;
    if (thumb != null && thumb.isNotEmpty) {
      return Image.memory(thumb, fit: fit, gaplessPlayback: true);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const AppSkeletonBox(
          width: double.infinity,
          height: double.infinity,
          radius: 0,
          animate: false,
        ),
        Center(
          child: AppMatrixDotLoader(
            dotSize: 3.5,
            gap: 2.5,
            variant: AppMatrixDotVariant.orbit,
            activeColor: context.colors.primary,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final diskPath = image.displayFilePath;
    final useDiskFirst =
        image.bytes.isEmpty && diskPath != null && diskPath.isNotEmpty;
    final isDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final effectiveDpr = isDesktop ? dpr : math.min(dpr, 2.0);
    final maxDecodeSide = isDesktop ? 4096 : 2048;

    return ValueListenableBuilder<double>(
      valueListenable: imageLodNotifier,
      builder: (context, lod, _) {
        int computeBoundedSide(double logicalExtent, int nativePx) {
          final upper = nativePx > 0
              ? math.min(nativePx, maxDecodeSide)
              : maxDecodeSide;
          final rawPx = logicalExtent * effectiveDpr * lod;
          if (!rawPx.isFinite || rawPx <= 0) {
            return math.min(128, upper).clamp(1, maxDecodeSide);
          }
          final quantized = ((rawPx / 128.0).ceil() * 128);
          return math
              .min(math.max(128, quantized), upper)
              .clamp(1, maxDecodeSide);
        }

        final cacheW = computeBoundedSide(imageRect.width, nativeW);
        final cacheH = computeBoundedSide(imageRect.height, nativeH);
        final filterQuality = lod > 1.0
            ? FilterQuality.medium
            : FilterQuality.low;

        if (useDiskFirst) {
          return AppBoundedImage(
            filePath: diskPath,
            cacheWidth: cacheW,
            cacheHeight: cacheH,
            fit: fit,
            filterQuality: filterQuality,
            frameBuilder: (context, child, frame, wasSync) {
              if (wasSync || frame != null) return child;
              return _buildPlaceholder(context);
            },
          );
        }

        return ValueListenableBuilder<Map<String, Uint8List>>(
          valueListenable: vm.canvas.imageBytesNotifier,
          builder: (context, bytesMap, _) {
            final fullBytes = image.bytes.isNotEmpty
                ? image.bytes
                : bytesMap[image.id];
            if (fullBytes != null && fullBytes.isNotEmpty) {
              return AppBoundedImage(
                bytes: fullBytes,
                cacheWidth: cacheW,
                cacheHeight: cacheH,
                fit: fit,
                filterQuality: filterQuality,
              );
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              vm.canvas.ensureImageLoaded(image);
            });
            return _buildPlaceholder(context);
          },
        );
      },
    );
  }
}
