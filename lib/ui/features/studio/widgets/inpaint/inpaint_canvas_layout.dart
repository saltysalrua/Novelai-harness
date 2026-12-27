part of '../inpaint_canvas_overlay.dart';

extension _InpaintCanvasLayout on _InpaintRepairCanvasState {
  Widget _buildOverlayBody(BuildContext context) {
    final l10n = context.l10n;
    return BackdropGroup(
      backdropKey: _backdropKey,
      child: AppFloatingDockBlurScope(
        suspendBlur: _blurMotionController,
        controller: _blurMotionController,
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
            _topSafeInset = widget.compact ? mediaPadding.top : 0.0;
            _bottomSafeInset = widget.compact ? mediaPadding.bottom : 0.0;

            final edge = widget.compact ? 10.0 : 16.0;
            const btnSize = 28.0;
            const dockHeight = btnSize + 8.0;

            if (image == null) {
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
                            label: l10n.importImageDialogTitle,
                            icon: Icons.add_photo_alternate_outlined,
                            variant: AppActionButtonVariant.outlined,
                            onPressed: () =>
                                pickAndImportImageForInpaint(context, vm),
                          ),
                        ],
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
                      hasImage: false,
                    ),
                    _buildCompactBottomStack(
                      context,
                      vm,
                      inpaint,
                      srcW: 1024,
                      srcH: 1024,
                      isAiEdit: isAiEdit,
                      isExecuting: isExecuting,
                      hasImage: false,
                    ),
                  ] else
                    Positioned(
                      bottom: edge,
                      right: edge,
                      child: _buildBottomActionCard(
                        context,
                        vm,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        showStartAction: false,
                        btnSize: btnSize,
                      ),
                    ),
                ],
              );
            }

            final srcW = image.params.width > 0 ? image.params.width : 1024;
            final srcH = image.params.height > 0 ? image.params.height : 1024;
            _srcW = srcW;
            _srcH = srcH;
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
                _canvasSize = canvasSize;
                _imageRect = imageRect;

                final maskColor = context.colors.coral;
                final committedPicture = _buildCommittedPicture(
                  inpaint.brushStrokes,
                  imageRect,
                  maskColor: maskColor,
                );

                return Stack(
                  children: [
                    // 0. 可缩放画布主区域 (严格裁剪在画板内，滚轮全区生效)
                    Positioned.fill(
                      child: ClipRect(
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerSignal: _handlePointerSignal,
                          child: ListenableBuilder(
                            listenable: _cursorVisualListenable,
                            builder: (context, child) {
                              final cursor = _resolveCanvasCursor(
                                inpaint: inpaint,
                                tool: tool,
                                isAiEdit: isAiEdit,
                                isExecuting: isExecuting,
                                isReviewing: isReviewing,
                                compareMode: compareMode,
                                imageRect: imageRect,
                              );
                              return MouseRegion(
                                cursor: cursor,
                                onHover: (e) => _hoverCanvasPosNotifier.value =
                                    e.localPosition,
                                onExit: (_) =>
                                    _hoverCanvasPosNotifier.value = null,
                                child: child,
                              );
                            },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                // 1+2+4. 随视口矩阵整体缩放/平移的场景层 (零重建、GPU 变换)
                                ValueListenableBuilder<Matrix4>(
                                  valueListenable: _transformController,
                                  builder: (context, matrix, child) =>
                                      Transform(
                                        transform: matrix,
                                        alignment: Alignment.topLeft,
                                        child: child,
                                      ),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      // 1. 源图 (按缩放档位动态解码高分辨率，放大不糊)
                                      Positioned.fromRect(
                                        key: const ValueKey('inpaint-src'),
                                        rect: imageRect,
                                        child: RepaintBoundary(
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              AppRadius.smMd,
                                            ),
                                            child: _buildResolvedImageWidget(
                                              context,
                                              vm,
                                              image: image,
                                              imageRect: imageRect,
                                              nativeW: image.params.width > 0
                                                  ? image.params.width
                                                  : 0,
                                              nativeH: image.params.height > 0
                                                  ? image.params.height
                                                  : 0,
                                              dpr: dpr,
                                            ),
                                          ),
                                        ),
                                      ),

                                      // 1b. 修复结果覆盖层 (结果检视 / 分屏拉帘右侧对比)
                                      // 将 RepaintBoundary 置于 ClipRect 内层，拖动分屏拉帘时复用结果图纹理不重光栅化
                                      if (isReviewing &&
                                          activeResult != null &&
                                          compareMode !=
                                              InpaintCompareViewMode.original)
                                        Positioned.fromRect(
                                          key: const ValueKey('inpaint-result'),
                                          rect: imageRect,
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              AppRadius.smMd,
                                            ),
                                            child: Builder(
                                              builder: (context) {
                                                final resW =
                                                    activeResult.params.width >
                                                        0
                                                    ? activeResult.params.width
                                                    : srcW;
                                                final resH =
                                                    activeResult.params.height >
                                                        0
                                                    ? activeResult.params.height
                                                    : srcH;
                                                final aspectDiff =
                                                    ((resW / resH) -
                                                            (srcW / srcH))
                                                        .abs();
                                                final resultWidget = RepaintBoundary(
                                                  child:
                                                      _buildResolvedImageWidget(
                                                        context,
                                                        vm,
                                                        image: activeResult,
                                                        imageRect: imageRect,
                                                        nativeW:
                                                            activeResult
                                                                    .params
                                                                    .width >
                                                                0
                                                            ? activeResult
                                                                  .params
                                                                  .width
                                                            : 0,
                                                        nativeH:
                                                            activeResult
                                                                    .params
                                                                    .height >
                                                                0
                                                            ? activeResult
                                                                  .params
                                                                  .height
                                                            : 0,
                                                        dpr: dpr,
                                                        fit: aspectDiff > 0.02
                                                            ? BoxFit.contain
                                                            : BoxFit.fill,
                                                      ),
                                                );
                                                if (compareMode ==
                                                    InpaintCompareViewMode
                                                        .split) {
                                                  return ValueListenableBuilder<
                                                    double
                                                  >(
                                                    valueListenable:
                                                        _compareSplitNotifier,
                                                    child: resultWidget,
                                                    builder:
                                                        (
                                                          context,
                                                          split,
                                                          child,
                                                        ) => ClipRect(
                                                          clipper:
                                                              _RightSplitClipper(
                                                                split,
                                                              ),
                                                          child: child,
                                                        ),
                                                  );
                                                }
                                                return resultWidget;
                                              },
                                            ),
                                          ),
                                        ),

                                      // 2. 蒙版层：外延框外压暗 + 已提交描边 Picture + 实时描边 (与视口平移/缩放解耦)
                                      if (!isAiEdit && !isReviewing)
                                        Positioned.fromRect(
                                          key: const ValueKey('inpaint-mask'),
                                          rect: imageRect,
                                          child: IgnorePointer(
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                painter: _InpaintMaskPainter(
                                                  repaint: _maskLayerListenable,
                                                  committedPicture:
                                                      committedPicture,
                                                  committedRevision:
                                                      _committedPictureRevision,
                                                  committedHasEraser:
                                                      _committedHasEraser,
                                                  liveStroke: _liveStrokePoints,
                                                  liveStrokeIsEraser:
                                                      tool ==
                                                      InpaintTool.eraser,
                                                  liveBrushRadius:
                                                      inpaint.brushRadius,
                                                  tool: tool,
                                                  baseSelectionRect:
                                                      inpaint.selectionRect,
                                                  effectiveBrushSelectionRect:
                                                      inpaint
                                                          .hasEffectiveBrushMask
                                                      ? inpaint
                                                            .effectiveSelectionRect
                                                      : null,
                                                  liveSelection:
                                                      _liveSelectionNotifier,
                                                  hasEffectiveBrushMask: inpaint
                                                      .hasEffectiveBrushMask,
                                                  maskVisible:
                                                      _maskVisibleNotifier,
                                                  isFocus: isFocus,
                                                  contextPadding:
                                                      inpaint.contextPadding,
                                                  srcW: srcW,
                                                  srcH: srcH,
                                                  computeCropNorm: (selNorm) =>
                                                      _liveContextCropNorm(
                                                        selNorm,
                                                        srcW,
                                                        srcH,
                                                      ),
                                                  selectionColor:
                                                      context.colors.primary,
                                                  maskColor: maskColor,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),

                                      // 2b. 独立轻量矩形选区边框层 (仅 2 个 drawRect，随缩放反算 2px 线宽，不牵连蒙版 saveLayer)
                                      if (!isAiEdit &&
                                          !isReviewing &&
                                          tool == InpaintTool.rect)
                                        Positioned.fromRect(
                                          rect: imageRect,
                                          child: IgnorePointer(
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                painter: _InpaintSelectionBorderPainter(
                                                  repaint:
                                                      _selectionBorderListenable,
                                                  baseSelectionRect:
                                                      inpaint.selectionRect,
                                                  liveSelection:
                                                      _liveSelectionNotifier,
                                                  hasEffectiveBrushMask: inpaint
                                                      .hasEffectiveBrushMask,
                                                  maskVisible:
                                                      _maskVisibleNotifier,
                                                  transformController:
                                                      _transformController,
                                                  selectionColor:
                                                      context.colors.primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),

                                      // 4. 执行中的中间帧预览 (贴在外延裁剪框位置，随视口缩放)
                                      if (isExecuting)
                                        ValueListenableBuilder<Uint8List?>(
                                          valueListenable:
                                              vm.inpaintPreviewNotifier,
                                          builder: (context, bytes, _) {
                                            if (bytes == null) {
                                              return const SizedBox.shrink();
                                            }
                                            final cropNormRect = isFocus
                                                ? _liveContextCropNorm(
                                                    _liveEffectiveSelNorm(
                                                      inpaint,
                                                    ),
                                                    srcW,
                                                    srcH,
                                                  )
                                                : null;
                                            final cropCanvasRect =
                                                cropNormRect == null
                                                ? null
                                                : Rect.fromLTWH(
                                                    imageRect.left +
                                                        cropNormRect.left *
                                                            imageRect.width,
                                                    imageRect.top +
                                                        cropNormRect.top *
                                                            imageRect.height,
                                                    cropNormRect.width *
                                                        imageRect.width,
                                                    cropNormRect.height *
                                                        imageRect.height,
                                                  );
                                            return Positioned.fromRect(
                                              key: const ValueKey(
                                                'inpaint-preview',
                                              ),
                                              rect:
                                                  (isFocus &&
                                                      cropCanvasRect != null)
                                                  ? cropCanvasRect
                                                  : imageRect,
                                              child: RepaintBoundary(
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppRadius.sm,
                                                      ),
                                                  child: AppBoundedImage(
                                                    bytes: bytes,
                                                    fit: BoxFit.contain,
                                                    cacheWidth: 256,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                ),

                                // 3. 焦点模式外延上下文框 (视口空间渲染，缩放后字号与边框始终清晰)
                                if (isFocus && !isReviewing)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: RepaintBoundary(
                                        child: ListenableBuilder(
                                          listenable:
                                              _viewportOverlayListenable,
                                          builder: (context, _) {
                                            if (!_maskVisibleNotifier.value) {
                                              return const SizedBox.shrink();
                                            }
                                            final liveEffectiveSel =
                                                _liveEffectiveSelNorm(inpaint);
                                            final cropNormRect =
                                                _liveContextCropNorm(
                                                  liveEffectiveSel,
                                                  srcW,
                                                  srcH,
                                                );
                                            if (cropNormRect == null) {
                                              return const SizedBox.shrink();
                                            }
                                            final cropSceneRect = Rect.fromLTWH(
                                              imageRect.left +
                                                  cropNormRect.left *
                                                      imageRect.width,
                                              imageRect.top +
                                                  cropNormRect.top *
                                                      imageRect.height,
                                              cropNormRect.width *
                                                  imageRect.width,
                                              cropNormRect.height *
                                                  imageRect.height,
                                            );
                                            final cropViewportRect =
                                                MatrixUtils.transformRect(
                                                  _transformController.value,
                                                  cropSceneRect,
                                                );
                                            return Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                Positioned.fromRect(
                                                  key: const ValueKey(
                                                    'inpaint-crop-frame',
                                                  ),
                                                  rect: cropViewportRect,
                                                  child: DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      border: Border.all(
                                                        color: context
                                                            .colors
                                                            .primary
                                                            .withValues(
                                                              alpha: 0.45,
                                                            ),
                                                        width: 1.2,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            AppRadius.sm,
                                                          ),
                                                    ),
                                                    child: Align(
                                                      alignment:
                                                          Alignment.topLeft,
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 5,
                                                              vertical: 2,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: context
                                                              .colors
                                                              .primary,
                                                          borderRadius:
                                                              const BorderRadius.only(
                                                                topLeft:
                                                                    Radius.circular(
                                                                      3,
                                                                    ),
                                                                bottomRight:
                                                                    Radius.circular(
                                                                      3,
                                                                    ),
                                                              ),
                                                        ),
                                                        child: Text(
                                                          l10n.inpaintOverlayContextCrop(
                                                            inpaint
                                                                .contextPadding
                                                                .round(),
                                                          ),
                                                          style: TextStyle(
                                                            fontSize: 9,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: context
                                                                .colors
                                                                .onPrimary,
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
                                      ),
                                    ),
                                  ),

                                // 5. 全画布原始指针交互层 (边缘起手框选 / 漫游平移 / 双指缩放 / 单击盖章)
                                Positioned.fill(
                                  key: const ValueKey('inpaint-gesture'),
                                  child: Listener(
                                    behavior: HitTestBehavior.opaque,
                                    onPointerDown: (e) =>
                                        _handleCanvasPointerDown(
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
                                    onPointerMove: (e) =>
                                        _handleCanvasPointerMove(
                                          e,
                                          canvasSize: canvasSize,
                                          imageRect: imageRect,
                                        ),
                                    onPointerUp: (e) =>
                                        _handleCanvasPointerUpOrCancel(
                                          e,
                                          cancelled: false,
                                        ),
                                    onPointerCancel: (e) =>
                                        _handleCanvasPointerUpOrCancel(
                                          e,
                                          cancelled: true,
                                        ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),

                                // 6. 四角缩放手柄 (视口空间定位，任何倍率下尺寸与命中区恒定)
                                if (!isExecuting &&
                                    !isAiEdit &&
                                    !isReviewing &&
                                    tool == InpaintTool.rect &&
                                    !inpaint.hasEffectiveBrushMask)
                                  Positioned.fill(
                                    child: RepaintBoundary(
                                      child: ListenableBuilder(
                                        listenable: _cornerHandlesListenable,
                                        builder: (context, _) {
                                          if (!_maskVisibleNotifier.value ||
                                              _isPanModeNotifier.value ||
                                              _isSpacePressedNotifier.value) {
                                            return const SizedBox.shrink();
                                          }
                                          final displaySelNorm =
                                              _currentDisplaySelNorm(
                                                inpaint,
                                                tool,
                                              );
                                          if (displaySelNorm == null) {
                                            return const SizedBox.shrink();
                                          }
                                          final displaySelScene = Rect.fromLTWH(
                                            imageRect.left +
                                                displaySelNorm.left *
                                                    imageRect.width,
                                            imageRect.top +
                                                displaySelNorm.top *
                                                    imageRect.height,
                                            displaySelNorm.width *
                                                imageRect.width,
                                            displaySelNorm.height *
                                                imageRect.height,
                                          );
                                          final displaySelViewport =
                                              MatrixUtils.transformRect(
                                                _transformController.value,
                                                displaySelScene,
                                              );
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: _buildCornerHandles(
                                              imageRect,
                                              displaySelNorm,
                                              displaySelViewport,
                                              _activeHandleNotifier.value,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),

                                // 6b. 画笔 / 橡皮实时圆形光标与滑条大小预览层 (独立 RepaintBoundary，鼠标移动零波及底图)
                                if (!isExecuting && !isAiEdit && !isReviewing)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: RepaintBoundary(
                                        child: CustomPaint(
                                          painter: _BrushCursorPainter(
                                            repaint: _cursorVisualListenable,
                                            hoverPos: _hoverCanvasPosNotifier,
                                            sliderPreviewRadius:
                                                _brushSliderPreviewNotifier,
                                            transformController:
                                                _transformController,
                                            isSpacePressed:
                                                _isSpacePressedNotifier,
                                            isPanMode: _isPanModeNotifier,
                                            isActivelyPanning:
                                                _isActivelyPanningNotifier,
                                            tool: tool,
                                            brushRadius: inpaint.brushRadius,
                                            imageRect: imageRect,
                                            srcW: srcW,
                                            srcH: srcH,
                                            maskColor: maskColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),

                                // 6c. 分屏拉帘对比装饰层 (视口空间，任意倍率下线条与手柄保持清晰)
                                if (!isExecuting &&
                                    isReviewing &&
                                    compareMode == InpaintCompareViewMode.split)
                                  Positioned.fill(
                                    key: const ValueKey(
                                      'inpaint-split-overlay',
                                    ),
                                    child: _CompareSplitOverlay(
                                      listenable: _compareOverlayListenable,
                                      splitNotifier: _compareSplitNotifier,
                                      transformController: _transformController,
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
                      ),
                    ),

                    if (widget.compact) ...[
                      // 7m. 移动端顶部毛玻璃栏 (返回 + 模式/费用胶囊 + 撤销/显隐/清除)
                      _buildCompactTopBar(
                        context,
                        vm,
                        inpaint,
                        isAiEdit: isAiEdit,
                        isExecuting: isExecuting,
                        hasImage: true,
                      ),
                      // 7m-zoom. 缩放偏离默认视图时浮现的轻量复位胶囊
                      _buildCompactZoomResetPill(context),
                      // 8m. 移动端底部融合毛玻璃工具坞 + 条件二级浮条 (结果对比 / 笔刷尺寸)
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
                      // 7. 桌面端顶部浮动工具坞 (主工具栏精简不截断，笔刷滑条以二级迷你胶囊折在正下方)
                      AnimatedPositioned(
                        key: const ValueKey('inpaint-dock'),
                        duration: AppMotion.resolveDuration(
                          context,
                          AppMotionDurations.fast,
                        ),
                        curve: AppMotion.resolveCurve(
                          context,
                          AppMotionCurves.smoothOut,
                        ),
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

                      // 7b. 桌面端右上角点数标识 (与主工具坞严格同一水平中轴，与底部右侧同边距对齐)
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

                      // 8. 桌面端底部响应式控制区 (含结果对比应用浮条)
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

  /// 按当前视口缩放档位动态解码的高清图像渲染组件 (底图与候选修复结果共用，优先磁盘流式解码)
  Widget _buildResolvedImageWidget(
    BuildContext context,
    StudioViewModel vm, {
    required NaiGeneratedImage image,
    required Rect imageRect,
    required int nativeW,
    required int nativeH,
    required double dpr,
    BoxFit fit = BoxFit.fill,
  }) {
    final diskPath = image.displayFilePath;
    final useDiskFirst =
        image.bytes.isEmpty && diskPath != null && diskPath.isNotEmpty;
    final isDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final effectiveDpr = isDesktop ? dpr : math.min(dpr, 2.0);
    // 统一按平台设上限 (桌面 4096px / 移动 2048px)，不在原图/结果/分屏模式切换时动态降档触发重解码。
    final maxDecodeSide = isDesktop ? 4096 : 2048;

    Widget buildPlaceholder() {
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

    return ValueListenableBuilder<double>(
      valueListenable: _imageLodNotifier,
      builder: (context, lod, _) {
        int upperFor(int nativePx) =>
            nativePx > 0 ? math.min(nativePx, maxDecodeSide) : maxDecodeSide;

        int computeBoundedSide(double logicalExtent, int nativePx) {
          final upper = upperFor(nativePx);
          final rawPx = logicalExtent * effectiveDpr * lod;
          if (!rawPx.isFinite || rawPx <= 0) {
            return math.min(256, upper).clamp(1, maxDecodeSide);
          }
          final quantized = (rawPx / 256.0).ceil() * 256;
          return math
              .min(math.max(256, quantized), upper)
              .clamp(1, maxDecodeSide);
        }

        var cacheW = computeBoundedSide(imageRect.width, nativeW);
        var cacheH = computeBoundedSide(imageRect.height, nativeH);
        if (lod <= 1.0) {
          final activeIds = <String>{
            if (vm.inpaint.sourceImage != null) vm.inpaint.sourceImage!.id,
            if (vm.inpaint.activeResult != null) vm.inpaint.activeResult!.id,
          };
          _baseDecodeSizeByImageId.removeWhere(
            (id, _) => !activeIds.contains(id),
          );
          final upperW = upperFor(nativeW);
          final upperH = upperFor(nativeH);
          final prev = _baseDecodeSizeByImageId[image.id];
          if (prev != null) {
            cacheW = math.max(cacheW, math.min(prev.w, upperW));
            cacheH = math.max(cacheH, math.min(prev.h, upperH));
          }
          _baseDecodeSizeByImageId[image.id] = (w: cacheW, h: cacheH);
        }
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
              return buildPlaceholder();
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
              if (!mounted) return;
              unawaited(vm.canvas.ensureImageLoaded(image));
            });

            return buildPlaceholder();
          },
        );
      },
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
              _handleDragStartGlobal = d.globalPosition;
              _dragBaseRect = selNorm;
              _activeHandleNotifier.value = corner;
              _liveSelectionNotifier.value = selNorm;
            },
            onPanUpdate: (d) {
              final start = _handleDragStartGlobal;
              final base = _dragBaseRect;
              if (start == null || base == null) return;
              final scale = _currentScale;
              final deltaNorm = Offset(
                (d.globalPosition.dx - start.dx) / (imageRect.width * scale),
                (d.globalPosition.dy - start.dy) / (imageRect.height * scale),
              );
              _liveSelectionNotifier.value = _normRectInside(
                applyDelta(base, corner, deltaNorm),
              );
            },
            onPanEnd: (_) {
              final r = _liveSelectionNotifier.value;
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
