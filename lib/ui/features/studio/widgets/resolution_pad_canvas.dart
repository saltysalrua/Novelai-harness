part of 'resolution_pad_picker.dart';

/// 2D 交互式分辨率手写板画布区域、手柄命中几何与双层绘制器
extension _ResolutionPadCanvasExt on _ResolutionPadPickerState {
  Widget _buildPadCanvas(BuildContext context) {
    final colors = context.colors;
    const padMax = _ResolutionPadPickerState._padMax;

    return AspectRatio(
      aspectRatio: 1.0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.mutedBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: context.surfaceBorder,
          boxShadow: context.shadowSurface,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              const margin = 6.0;
              final side = min(
                size.width - margin * 2,
                size.height - margin * 2,
              );
              final origin = Offset(
                (size.width - side) / 2,
                size.height - (size.height - side) / 2,
              );

              return AppPanGestureRegion(
                key: const ValueKey('resolution_pan_surface'),
                onTapUp: (details) {
                  final pos = details.localPosition;
                  final handles = _getHandles(origin, side);
                  if (_hit(pos, handles.corner, 18) ||
                      _hit(pos, handles.top, 16) ||
                      _hit(pos, handles.right, 16)) {
                    return;
                  }
                  _handlePos(pos, origin, side, 'corner');
                },
                onPanDown: (details) {
                  final pos = details.localPosition;
                  final hd = _getHandles(origin, side);
                  if (_hit(pos, hd.corner, 18)) {
                    _dragMode = 'corner';
                    _previewNotifier.value = (
                      width: _width,
                      height: _height,
                      isDragging: true,
                    );
                  } else if (_hit(pos, hd.top, 16)) {
                    _dragMode = 'top';
                    _previewNotifier.value = (
                      width: _width,
                      height: _height,
                      isDragging: true,
                    );
                  } else if (_hit(pos, hd.right, 16)) {
                    _dragMode = 'right';
                    _previewNotifier.value = (
                      width: _width,
                      height: _height,
                      isDragging: true,
                    );
                  } else {
                    _dragMode = 'corner';
                    _handlePos(pos, origin, side, _dragMode!);
                  }
                },
                onPanUpdate: (details) {
                  if (_dragMode != null) {
                    _handlePos(details.localPosition, origin, side, _dragMode!);
                  }
                },
                onPanEnd: (_) => _finishDrag(),
                onPanCancel: () => _finishDrag(cancelled: true),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 静态背景点阵与坐标轴图层 (独立 RepaintBoundary，拖拽期间零重绘)
                    RepaintBoundary(
                      child: CustomPaint(
                        size: size,
                        isComplex: true,
                        painter: _ResolutionPadGridPainter(
                          padMax: padMax,
                          origin: origin,
                          side: side,
                          colors: colors,
                        ),
                      ),
                    ),
                    // 动态前景选区、尺寸徽标与手柄图层 (由 ValueNotifier 驱动重绘，零 Widget rebuild)
                    RepaintBoundary(
                      child: CustomPaint(
                        size: size,
                        painter: _ResolutionPadSelectionPainter(
                          previewListenable: _previewNotifier,
                          padMax: padMax,
                          origin: origin,
                          side: side,
                          colors: colors,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  ({Offset corner, Offset top, Offset right}) _getHandles(
    Offset origin,
    double side,
  ) {
    const padMax = _ResolutionPadPickerState._padMax;
    final fx = (_width / padMax).clamp(0.0, 1.0);
    final fy = (_height / padMax).clamp(0.0, 1.0);

    final corner = Offset(origin.dx + fx * side, origin.dy - fy * side);
    final top = Offset(origin.dx + (fx * side) / 2, corner.dy);
    final right = Offset(corner.dx, origin.dy - (fy * side) / 2);
    return (corner: corner, top: top, right: right);
  }

  bool _hit(Offset pt, Offset target, double radius) {
    return (pt - target).distance <= radius;
  }

  void _handlePos(Offset pt, Offset origin, double side, String mode) {
    const padMax = _ResolutionPadPickerState._padMax;
    const snap = _ResolutionPadPickerState._snap;
    final fx = ((pt.dx - origin.dx) / side).clamp(0.0, 1.0);
    final fy = ((origin.dy - pt.dy) / side).clamp(0.0, 1.0);

    final targetW = ((fx * padMax / snap).round() * snap).clamp(snap, padMax);
    final targetH = ((fy * padMax / snap).round() * snap).clamp(snap, padMax);

    if (mode == 'top') {
      _applyDimensions(_width, targetH);
    } else if (mode == 'right') {
      _applyDimensions(targetW, _height);
    } else {
      _applyDimensions(targetW, targetH);
    }
  }
}

/// 2D 可视化画布静态背景点阵与坐标轴绘制器 (独立 RepaintBoundary，拖拽期间零重绘)
class _ResolutionPadGridPainter extends CustomPainter {
  final int padMax;
  final Offset origin;
  final double side;
  final AppColorsExtension colors;

  const _ResolutionPadGridPainter({
    required this.padMax,
    required this.origin,
    required this.side,
    required this.colors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 批量绘制点阵 (Float32List + drawRawPoints 替代 1,089 次 drawCircle)
    final dotPaint = Paint()
      ..color = colors.textMuted.withValues(alpha: AppOpacity.disabled)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final gridStep = (64 / padMax) * side;
    final cols = (padMax / 64).round();
    final count = cols + 1;
    final rawPoints = Float32List(count * count * 2);
    var writeIdx = 0;
    for (int i = 0; i <= cols; i++) {
      final dx = origin.dx + i * gridStep;
      for (int j = 0; j <= cols; j++) {
        rawPoints[writeIdx++] = dx;
        rawPoints[writeIdx++] = origin.dy - j * gridStep;
      }
    }
    canvas.drawRawPoints(ui.PointMode.points, rawPoints, dotPaint);

    // 2. 绘制原点坐标基准线
    final axisPaint = Paint()
      ..color = colors.borderHover
      ..strokeWidth = 1.0;
    canvas.drawLine(origin, Offset(origin.dx + side, origin.dy), axisPaint);
    canvas.drawLine(origin, Offset(origin.dx, origin.dy - side), axisPaint);
  }

  @override
  bool shouldRepaint(covariant _ResolutionPadGridPainter oldDelegate) {
    return oldDelegate.padMax != padMax ||
        oldDelegate.origin != origin ||
        oldDelegate.side != side ||
        oldDelegate.colors != colors;
  }
}

/// 2D 可视化画布动态前景绘制器 (选区、尺寸徽标、交互手柄；由 ValueListenable 驱动重绘)
class _ResolutionPadSelectionPainter extends CustomPainter {
  final ValueListenable<({int width, int height, bool isDragging})>
  previewListenable;
  final int padMax;
  final Offset origin;
  final double side;
  final AppColorsExtension colors;

  _ResolutionPadSelectionPainter({
    required this.previewListenable,
    required this.padMax,
    required this.origin,
    required this.side,
    required this.colors,
  }) : super(repaint: previewListenable);

  @override
  void paint(Canvas canvas, Size size) {
    final dims = previewListenable.value;
    final width = dims.width;
    final height = dims.height;

    // 1. 计算当前尺寸矩形几何
    final fx = (width / padMax).clamp(0.0, 1.0);
    final fy = (height / padMax).clamp(0.0, 1.0);

    final rectW = fx * side;
    final rectH = fy * side;
    final rect = Rect.fromLTWH(origin.dx, origin.dy - rectH, rectW, rectH);

    // 2. 填充主色半透明选区
    final fillPaint = Paint()
      ..color = colors.primary.withValues(alpha: AppOpacity.tintStrong)
      ..style = PaintingStyle.fill;
    canvas.drawRect(rect, fillPaint);

    // 3. 绘制选区外边框 (主色)
    final borderPaint = Paint()
      ..color = colors.primary
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.drawRect(rect, borderPaint);

    // 4. 绘制选区尺寸徽标标签 (微白胶囊底色 + 主色等宽文字，严格释放 TextPainter 防止原生 Paragraph 泄漏)
    final textSpan = TextSpan(
      text: '$width × $height',
      style: TextStyle(
        color: colors.primary,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
      ),
    );
    final tp = TextPainter(text: textSpan, textDirection: TextDirection.ltr);
    try {
      tp.layout();
      final badgeRect = Rect.fromLTWH(
        (rect.right - tp.width - 8).clamp(
          origin.dx + 4,
          size.width - tp.width - 8,
        ),
        (rect.bottom - tp.height - 6).clamp(0.0, size.height - tp.height - 6),
        tp.width + 6,
        tp.height + 4,
      );
      final rBadge = RRect.fromRectAndRadius(
        badgeRect,
        const Radius.circular(AppRadius.xs),
      );
      canvas.drawRRect(rBadge, Paint()..color = colors.cardBackground);
      canvas.drawRRect(
        rBadge,
        Paint()
          ..color = colors.primary.withValues(alpha: AppOpacity.borderSubtle)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
      tp.paint(canvas, Offset(badgeRect.left + 3, badgeRect.top + 2));
    } finally {
      tp.dispose();
    }

    // 5. 绘制交互手柄 Handle
    // (1) 顶部高度手柄 (错误语义色，与宽度手柄主色形成区分)
    final topHandle = Offset(origin.dx + rectW / 2, rect.top);
    canvas.drawCircle(topHandle, 4.5, Paint()..color = colors.error);
    canvas.drawCircle(
      topHandle,
      4.5,
      Paint()
        ..color = colors.cardBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // (2) 右侧宽度手柄 (主色)
    final rightHandle = Offset(rect.right, origin.dy - rectH / 2);
    canvas.drawCircle(rightHandle, 4.5, Paint()..color = colors.primary);
    canvas.drawCircle(
      rightHandle,
      4.5,
      Paint()
        ..color = colors.cardBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // (3) 右上角双向手柄 (卡片底色填充 + 主色描边环)
    final cornerHandle = Offset(rect.right, rect.top);
    // 投影
    canvas.drawCircle(
      cornerHandle.translate(0, 0.8),
      6.0,
      Paint()
        ..color = AppChromeColors.black.withValues(
          alpha: AppOpacity.selectedHoverTint,
        ),
    );
    canvas.drawCircle(
      cornerHandle,
      6.0,
      Paint()..color = colors.cardBackground,
    );
    canvas.drawCircle(
      cornerHandle,
      6.0,
      Paint()
        ..color = colors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _ResolutionPadSelectionPainter oldDelegate) {
    return oldDelegate.previewListenable != previewListenable ||
        oldDelegate.padMax != padMax ||
        oldDelegate.origin != origin ||
        oldDelegate.side != side ||
        oldDelegate.colors != colors;
  }
}
