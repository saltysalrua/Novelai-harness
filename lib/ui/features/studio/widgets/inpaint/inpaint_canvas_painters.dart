part of '../inpaint_canvas_overlay.dart';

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
        ..color = Colors.black.withValues(alpha: 0.45)
        ..isAntiAlias = true,
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = isEraser ? Colors.white : maskColor
        ..isAntiAlias = true,
    );
    // 中心精准准星小点
    canvas.drawCircle(
      center,
      1.6,
      Paint()..color = isEraser ? Colors.white : maskColor,
    );

    if (pixelLabel != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: pixelLabel,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.white,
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
          Paint()..color = Colors.black.withValues(alpha: 0.72),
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

/// 蒙版可视化绘制器：外延框外压暗环带 + 已提交描边 Picture + 实时描边 + 选区框
class _InpaintMaskPainter extends CustomPainter {
  final ui.Picture? committedPicture;
  final int committedRevision;
  final bool committedHasEraser;
  final List<Offset> liveStroke;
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
    required this.committedPicture,
    required this.committedRevision,
    required this.committedHasEraser,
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

    if (tool == InpaintTool.brush && liveStroke.isNotEmpty) {
      var l = liveStroke.first.dx;
      var t = liveStroke.first.dy;
      var r = l;
      var b = t;
      for (final p in liveStroke.skip(1)) {
        l = math.min(l, p.dx);
        t = math.min(t, p.dy);
        r = math.max(r, p.dx);
        b = math.max(b, p.dy);
      }
      final liveBbox = Rect.fromLTRB(
        (l - liveBrushRadius).clamp(0.0, 1.0),
        (t - liveBrushRadius).clamp(0.0, 1.0),
        (r + liveBrushRadius).clamp(0.0, 1.0),
        (b + liveBrushRadius).clamp(0.0, 1.0),
      );
      if (existing != null && hasEffectiveBrushMask) {
        return existing.expandToInclude(liveBbox);
      }
      return liveBbox;
    }
    return existing;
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
        Paint()..color = Colors.black.withValues(alpha: 0.28),
      );
    }

    // 2+3. 笔迹层：仅当存在橡皮擦笔迹 (BlendMode.clear) 时才分配 saveLayer 隔离图层
    if (committedPicture != null || liveStroke.isNotEmpty) {
      final needsIsolationLayer =
          committedHasEraser || (liveStroke.isNotEmpty && liveStrokeIsEraser);
      if (needsIsolationLayer) {
        canvas.saveLayer(Offset.zero & size, Paint());
      }
      if (committedPicture != null) {
        canvas.drawPicture(committedPicture!);
      }
      if (liveStroke.isNotEmpty) {
        final shortSide = math.min(size.width, size.height);
        final radius = liveBrushRadius.clamp(0.003, 0.25) * shortSide;
        final Color strokeColor = liveStrokeIsEraser
            ? Colors.black
            : maskColor.withValues(alpha: 0.42);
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
        } else {
          final path = ui.Path()
            ..moveTo(
              liveStroke.first.dx * size.width,
              liveStroke.first.dy * size.height,
            );
          for (final p in liveStroke.skip(1)) {
            path.lineTo(p.dx * size.width, p.dy * size.height);
          }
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
      }
      if (needsIsolationLayer) {
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _InpaintMaskPainter old) =>
      old.committedRevision != committedRevision ||
      old.committedHasEraser != committedHasEraser ||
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
    canvas.drawRect(r, Paint()..color = selectionColor.withValues(alpha: 0.10));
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
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.56),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
              ),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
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
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.48),
                          blurRadius: 4,
                        ),
                      ],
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
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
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
