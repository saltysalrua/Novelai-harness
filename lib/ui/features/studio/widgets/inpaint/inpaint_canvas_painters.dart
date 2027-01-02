part of '../inpaint_repair_canvas.dart';

enum _RectDragMode { none, marquee, move }

/// 画笔 / 橡皮光标实时预览绘制器 (视口坐标，零 rebuild)
class _BrushCursorPainter extends CustomPainter {
  final ValueNotifier<Offset?> hoverPos;
  final ValueNotifier<double?> sliderPreviewRadius;
  final TransformationController transformController;
  final ValueNotifier<bool> isSpacePressed;
  final ValueNotifier<bool> isPanMode;
  final ValueNotifier<bool> isActivelyPanning;
  final InpaintTool tool;
  final double brushRadius;
  final Rect imageRect;
  final int srcW;
  final int srcH;
  final Color maskColor;

  _BrushCursorPainter({
    required Listenable repaint,
    required this.hoverPos,
    required this.sliderPreviewRadius,
    required this.transformController,
    required this.isSpacePressed,
    required this.isPanMode,
    required this.isActivelyPanning,
    required this.tool,
    required this.brushRadius,
    required this.imageRect,
    required this.srcW,
    required this.srcH,
    required this.maskColor,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = transformController.value.entry(0, 0);
    final safeScale = (scale.isFinite && scale > 0) ? scale : 1.0;
    final shortSide = math.min(imageRect.width, imageRect.height);

    // 拖动笔刷滑条时在画布居中展示当前笔刷真实半径预览
    final previewNorm = sliderPreviewRadius.value;
    if (previewNorm != null) {
      final center = Offset(size.width / 2, size.height / 2);
      final rPx = previewNorm * shortSide * safeScale;
      _drawBrushRing(
        canvas,
        center,
        rPx,
        isEraser: tool == InpaintTool.eraser,
        pixelLabel: '${(previewNorm * math.min(srcW, srcH) * 2).round()} px',
      );
      return;
    }

    if (tool != InpaintTool.brush && tool != InpaintTool.eraser) return;
    if (isSpacePressed.value || isPanMode.value || isActivelyPanning.value) {
      return;
    }
    final pos = hoverPos.value;
    if (pos == null) return;
    if (!imageRect.contains(transformController.toScene(pos))) return;

    final rPx = brushRadius * shortSide * safeScale;
    _drawBrushRing(canvas, pos, rPx, isEraser: tool == InpaintTool.eraser);
  }

  void _drawBrushRing(
    Canvas canvas,
    Offset center,
    double radiusPx, {
    required bool isEraser,
    String? pixelLabel,
  }) {
    final r = math.max(2.0, radiusPx);
    // 外阴影对比环，保证亮暗底图均清晰可见
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..color = AppChromeColors.black.withValues(alpha: AppOpacity.disabled)
        ..isAntiAlias = true,
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = isEraser ? AppChromeColors.white : maskColor
        ..isAntiAlias = true,
    );
    // 中心精准准星小点
    canvas.drawCircle(
      center,
      1.6,
      Paint()..color = isEraser ? AppChromeColors.white : maskColor,
    );

    if (pixelLabel != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: pixelLabel,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppChromeColors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      try {
        final pillRect = Rect.fromCenter(
          center: Offset(center.dx, center.dy + r + 16),
          width: tp.width + 12,
          height: tp.height + 6,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            pillRect,
            const Radius.circular(AppRadius.md),
          ),
          Paint()..color = AppChromeColors.overlayPillBackdrop,
        );
        tp.paint(canvas, Offset(pillRect.left + 6, pillRect.top + 3));
      } finally {
        tp.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BrushCursorPainter old) =>
      old.tool != tool ||
      old.brushRadius != brushRadius ||
      old.imageRect != imageRect ||
      old.srcW != srcW ||
      old.srcH != srcH ||
      old.maskColor != maskColor;
}

/// 实时描边增量状态：每帧 O(1) 追加点、增量维护 ui.Path 与归一化包围盒
class _LiveStrokeState {
  final List<Offset> points = [];
  ui.Path? path;
  Size pathSize = Size.zero;
  Rect? normBounds;

  bool get isEmpty => points.isEmpty;
  bool get isNotEmpty => points.isNotEmpty;
  int get length => points.length;
  Offset get first => points.first;
  Offset get last => points.last;

  void start(Offset norm, Size imageSize) {
    points
      ..clear()
      ..add(norm);
    normBounds = Rect.fromLTRB(norm.dx, norm.dy, norm.dx, norm.dy);
    pathSize = imageSize;
    if (!imageSize.isEmpty) {
      path = ui.Path()
        ..moveTo(norm.dx * imageSize.width, norm.dy * imageSize.height);
    } else {
      path = null;
    }
  }

  void append(Offset norm, Size imageSize) {
    points.add(norm);
    final bounds = normBounds;
    normBounds = bounds == null
        ? Rect.fromLTRB(norm.dx, norm.dy, norm.dx, norm.dy)
        : Rect.fromLTRB(
            math.min(bounds.left, norm.dx),
            math.min(bounds.top, norm.dy),
            math.max(bounds.right, norm.dx),
            math.max(bounds.bottom, norm.dy),
          );
    if (imageSize.isEmpty) {
      path = null;
      pathSize = Size.zero;
    } else if (path == null || pathSize != imageSize) {
      _rebuildPath(imageSize);
    } else {
      path!.lineTo(norm.dx * imageSize.width, norm.dy * imageSize.height);
    }
  }

  void ensurePathForSize(Size imageSize) {
    if (points.isEmpty || imageSize.isEmpty) return;
    if (path == null || pathSize != imageSize) {
      _rebuildPath(imageSize);
    }
  }

  void _rebuildPath(Size imageSize) {
    pathSize = imageSize;
    if (points.isEmpty || imageSize.isEmpty) {
      path = null;
      return;
    }
    final nextPath = ui.Path()
      ..moveTo(
        points.first.dx * imageSize.width,
        points.first.dy * imageSize.height,
      );
    for (final p in points.skip(1)) {
      nextPath.lineTo(p.dx * imageSize.width, p.dy * imageSize.height);
    }
    path = nextPath;
  }

  void clear() {
    points.clear();
    path = null;
    pathSize = Size.zero;
    normBounds = null;
  }

  Rect? expandedNormBounds(double radius) {
    final bounds = normBounds;
    if (bounds == null) return null;
    return Rect.fromLTRB(
      (bounds.left - radius).clamp(0.0, 1.0),
      (bounds.top - radius).clamp(0.0, 1.0),
      (bounds.right + radius).clamp(0.0, 1.0),
      (bounds.bottom + radius).clamp(0.0, 1.0),
    );
  }

  Rect? expandedCanvasBounds(Size size, double padPx) {
    final bounds = normBounds;
    if (bounds == null || size.isEmpty) return null;
    final raw = Rect.fromLTRB(
      (bounds.left * size.width - padPx).floorToDouble(),
      (bounds.top * size.height - padPx).floorToDouble(),
      (bounds.right * size.width + padPx).ceilToDouble(),
      (bounds.bottom * size.height + padPx).ceilToDouble(),
    );
    final clipped = raw.intersect(Offset.zero & size);
    return clipped.isEmpty ? null : clipped;
  }
}

/// 蒙版可视化绘制器：外延框外压暗环带 + 已提交光栅 ui.Image + 增量实时描边
class _InpaintMaskPainter extends CustomPainter {
  final ui.Image? committedMaskImage;
  final int committedRevision;
  final _LiveStrokeState liveStroke;
  final bool liveStrokeIsEraser;
  final double liveBrushRadius;
  final InpaintTool tool;
  final Rect? baseSelectionRect;
  final Rect? effectiveBrushSelectionRect;
  final ValueNotifier<Rect?> liveSelection;
  final bool hasEffectiveBrushMask;
  final ValueNotifier<bool> maskVisible;
  final bool isFocus;
  final double contextPadding;
  final int srcW;
  final int srcH;
  final Rect? Function(Rect? selNorm) computeCropNorm;

  /// 选区描框主题色 (由当前主题注入)
  final Color selectionColor;

  /// 蒙版笔迹主题色 (由当前主题注入)
  final Color maskColor;

  _InpaintMaskPainter({
    required Listenable repaint,
    required this.committedMaskImage,
    required this.committedRevision,
    required this.liveStroke,
    required this.liveStrokeIsEraser,
    required this.liveBrushRadius,
    required this.tool,
    required this.baseSelectionRect,
    required this.effectiveBrushSelectionRect,
    required this.liveSelection,
    required this.hasEffectiveBrushMask,
    required this.maskVisible,
    required this.isFocus,
    required this.contextPadding,
    required this.srcW,
    required this.srcH,
    required this.computeCropNorm,
    required this.selectionColor,
    required this.maskColor,
  }) : super(repaint: repaint);

  Rect? _resolveLiveEffectiveSelection() {
    final existing = hasEffectiveBrushMask
        ? effectiveBrushSelectionRect
        : (liveSelection.value ?? baseSelectionRect);

    if (tool == InpaintTool.brush) {
      final liveBbox = liveStroke.expandedNormBounds(liveBrushRadius);
      if (liveBbox != null) {
        if (existing != null && hasEffectiveBrushMask) {
          return existing.expandToInclude(liveBbox);
        }
        return liveBbox;
      }
    }
    return existing;
  }

  void _drawCommittedImage(Canvas canvas, Size size, ui.Image image) {
    final srcRect = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      srcRect,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  void _drawLiveStroke(Canvas canvas, Size size, double radius) {
    final Color strokeColor = liveStrokeIsEraser
        ? AppChromeColors.black
        : maskColor.withValues(alpha: AppOpacity.disabled);
    final BlendMode strokeBlend = liveStrokeIsEraser
        ? BlendMode.clear
        : BlendMode.srcOver;
    if (liveStroke.length == 1) {
      canvas.drawCircle(
        Offset(
          liveStroke.first.dx * size.width,
          liveStroke.first.dy * size.height,
        ),
        radius,
        Paint()
          ..style = PaintingStyle.fill
          ..color = strokeColor
          ..blendMode = strokeBlend
          ..isAntiAlias = true,
      );
      return;
    }
    liveStroke.ensurePathForSize(size);
    final path = liveStroke.path;
    if (path == null) return;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = strokeColor
        ..blendMode = strokeBlend
        ..isAntiAlias = true,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!maskVisible.value) return;

    final dim = isFocus
        ? computeCropNorm(_resolveLiveEffectiveSelection())
        : null;

    // 1. 焦点模式：外延裁剪框外压暗 (外矩形+内矩形 even-odd 只填环带)
    if (dim != null) {
      final dimPath = ui.Path()
        ..addRect(Offset.zero & size)
        ..addRect(
          Rect.fromLTWH(
            dim.left * size.width,
            dim.top * size.height,
            dim.width * size.width,
            dim.height * size.height,
          ),
        )
        ..fillType = ui.PathFillType.evenOdd;
      canvas.drawPath(
        dimPath,
        Paint()
          ..color = AppChromeColors.black.withValues(
            alpha: AppOpacity.borderSubtle,
          ),
      );
    }

    // 2+3. 笔迹层：已提交蒙版已光栅化为 ui.Image，常规画笔零 saveLayer；
    // 仅实时橡皮擦除且存在已提交蒙版时，按橡皮包围盒局部 saveLayer 隔离。
    final committed = committedMaskImage;
    if (committed == null && liveStroke.isEmpty) return;

    if (liveStroke.isNotEmpty && liveStrokeIsEraser) {
      if (committed == null) return;
      final shortSide = math.min(size.width, size.height);
      final radius = liveBrushRadius.clamp(0.003, 0.25) * shortSide;
      final layerBounds = liveStroke.expandedCanvasBounds(size, radius + 2.0);
      if (layerBounds == null) {
        _drawCommittedImage(canvas, size, committed);
        return;
      }
      // 橡皮包围盒之外直接绘制光栅底图，关闭抗锯齿裁剪避免与局部 saveLayer 产生互补半透明接缝
      canvas.save();
      canvas.clipRect(
        layerBounds,
        clipOp: ui.ClipOp.difference,
        doAntiAlias: false,
      );
      _drawCommittedImage(canvas, size, committed);
      canvas.restore();

      // 仅对橡皮局部包围盒硬裁剪并分配离屏层执行 BlendMode.clear，防止外缘像素双重混合
      canvas.save();
      canvas.clipRect(layerBounds, doAntiAlias: false);
      canvas.saveLayer(layerBounds, Paint());
      _drawCommittedImage(canvas, size, committed);
      _drawLiveStroke(canvas, size, radius);
      canvas.restore();
      canvas.restore();
      return;
    }

    if (committed != null) {
      _drawCommittedImage(canvas, size, committed);
    }
    if (liveStroke.isNotEmpty) {
      final shortSide = math.min(size.width, size.height);
      final radius = liveBrushRadius.clamp(0.003, 0.25) * shortSide;
      _drawLiveStroke(canvas, size, radius);
    }
  }

  @override
  bool shouldRepaint(covariant _InpaintMaskPainter old) =>
      old.committedRevision != committedRevision ||
      !identical(old.committedMaskImage, committedMaskImage) ||
      old.liveStrokeIsEraser != liveStrokeIsEraser ||
      old.liveBrushRadius != liveBrushRadius ||
      old.tool != tool ||
      old.baseSelectionRect != baseSelectionRect ||
      old.effectiveBrushSelectionRect != effectiveBrushSelectionRect ||
      old.hasEffectiveBrushMask != hasEffectiveBrushMask ||
      old.isFocus != isFocus ||
      old.contextPadding != contextPadding ||
      old.srcW != srcW ||
      old.srcH != srcH ||
      old.selectionColor != selectionColor ||
      old.maskColor != maskColor;
}

/// 独立轻量矩形选区描边层：仅在矩形模式下绘制 2 个矩形并按当前视口缩放反算 2px 线宽，
/// 与 [_InpaintMaskPainter] 分离，确保画布平移/缩放时不会触发蒙版整层重绘或 saveLayer。
class _InpaintSelectionBorderPainter extends CustomPainter {
  final Rect? baseSelectionRect;
  final ValueNotifier<Rect?> liveSelection;
  final bool hasEffectiveBrushMask;
  final ValueNotifier<bool> maskVisible;
  final TransformationController transformController;
  final Color selectionColor;

  _InpaintSelectionBorderPainter({
    required Listenable repaint,
    required this.baseSelectionRect,
    required this.liveSelection,
    required this.hasEffectiveBrushMask,
    required this.maskVisible,
    required this.transformController,
    required this.selectionColor,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (!maskVisible.value) return;
    if (hasEffectiveBrushMask && liveSelection.value == null) return;
    final sel = liveSelection.value ?? baseSelectionRect;
    if (sel == null || sel.isEmpty || sel.width <= 0 || sel.height <= 0) return;

    final rawScale = transformController.value.entry(0, 0);
    final viewScale = (rawScale.isFinite && rawScale > 0) ? rawScale : 1.0;
    final r = Rect.fromLTWH(
      sel.left * size.width,
      sel.top * size.height,
      sel.width * size.width,
      sel.height * size.height,
    );
    canvas.drawRect(
      r,
      Paint()
        ..color = selectionColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 / viewScale,
    );
    canvas.drawRect(
      r,
      Paint()
        ..color = selectionColor.withValues(alpha: AppOpacity.selectedTint),
    );
  }

  @override
  bool shouldRepaint(covariant _InpaintSelectionBorderPainter old) =>
      old.baseSelectionRect != baseSelectionRect ||
      old.hasEffectiveBrushMask != hasEffectiveBrushMask ||
      old.selectionColor != selectionColor;
}

/// 分屏对比右侧裁剪器：保留 [splitFraction, 1.0] 区域展示修复后结果，左侧自然透出原图
class _RightSplitClipper extends CustomClipper<Rect> {
  final double splitFraction;

  const _RightSplitClipper(this.splitFraction);

  @override
  Rect getClip(Size size) {
    final x = (size.width * splitFraction).clamp(0.0, size.width);
    return Rect.fromLTRB(x, 0, size.width, size.height);
  }

  @override
  bool shouldReclip(covariant _RightSplitClipper oldClipper) =>
      oldClipper.splitFraction != splitFraction;
}

/// 分屏拉帘对比的视口空间装饰层：1:1 清晰垂直分隔线 + 拖拽手柄 + 角落「原图 / 结果」小标
class _CompareSplitOverlay extends StatelessWidget {
  final Listenable listenable;
  final ValueNotifier<double> splitNotifier;
  final TransformationController transformController;
  final Rect imageRect;
  final Size canvasSize;
  final String beforeLabel;
  final String afterLabel;

  const _CompareSplitOverlay({
    required this.listenable,
    required this.splitNotifier,
    required this.transformController,
    required this.imageRect,
    required this.canvasSize,
    required this.beforeLabel,
    required this.afterLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: listenable,
          builder: (context, _) {
            final split = splitNotifier.value.clamp(0.0, 1.0);
            final matrix = transformController.value;
            final imgViewport = MatrixUtils.transformRect(matrix, imageRect);
            final splitSceneX = imageRect.left + split * imageRect.width;
            final splitViewportX = MatrixUtils.transformPoint(
              matrix,
              Offset(splitSceneX, imageRect.top),
            ).dx;

            final visibleTop = imgViewport.top.clamp(0.0, canvasSize.height);
            final visibleBottom = imgViewport.bottom.clamp(
              0.0,
              canvasSize.height,
            );
            final lineHeight = visibleBottom - visibleTop;
            if (lineHeight <= 4.0) return const SizedBox.shrink();

            final handleY = visibleTop + lineHeight / 2;
            final leftWidth = splitViewportX - imgViewport.left;
            final rightWidth = imgViewport.right - splitViewportX;
            final labelTop = visibleTop + 8.0;

            Widget cornerBadge(String text) => Container(
              padding: AppPillMetrics.paddingForContent(
                fontSize: 10.5,
                vertical: 3.0,
                normalHorizontal: AppSpacing.xsSm,
              ),
              decoration: BoxDecoration(
                color: AppChromeColors.black.withValues(
                  alpha: AppOpacity.mutedSoft,
                ),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(
                  color: AppChromeColors.white.withValues(
                    alpha: AppOpacity.borderSubtle,
                  ),
                ),
              ),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppChromeColors.white,
                ),
              ),
            );

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // 垂直分隔线 (白色主线 + 深色外投影，明暗图均清晰可见)
                Positioned(
                  left: splitViewportX - 1.0,
                  top: visibleTop,
                  width: 2.0,
                  height: lineHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppChromeColors.white,
                      boxShadow: AppShadows.inpaintAnchor,
                    ),
                  ),
                ),

                // 中央圆形拉帘手柄
                Positioned(
                  left: splitViewportX - 16,
                  top: handleY - 16,
                  width: 32,
                  height: 32,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.cardBackground,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.primary, width: 1.8),
                      boxShadow: AppShadows.inpaintToolbar,
                    ),
                    child: Icon(
                      Icons.compare_arrows_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                  ),
                ),

                // 左侧「原图」小标
                if (leftWidth >= 56 && lineHeight >= 52)
                  Positioned(
                    left: math.max(8.0, imgViewport.left + 8.0),
                    top: labelTop,
                    child: cornerBadge(beforeLabel),
                  ),

                // 右侧「结果」小标
                if (rightWidth >= 56 && lineHeight >= 52)
                  Positioned(
                    right: math.max(
                      8.0,
                      canvasSize.width - imgViewport.right + 8.0,
                    ),
                    top: labelTop,
                    child: cornerBadge(afterLabel),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
