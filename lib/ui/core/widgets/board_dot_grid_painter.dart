import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

/// 交互画板点阵背景绘制器（视口尺寸图层，按当前变换矩阵反算可见世界区域裁剪绘制）
class BoardDotGridPainter extends CustomPainter {
  /// 网格点颜色（由当前主题注入，主题切换时参与重绘判定）
  final Color dotColor;
  final ValueListenable<Matrix4> transformListenable;
  final double canvasSize;

  BoardDotGridPainter({
    required this.dotColor,
    required this.transformListenable,
    required this.canvasSize,
  }) : super(repaint: transformListenable);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || canvasSize <= 0) return;
    final matrix = transformListenable.value;
    final scale = matrix.storage[0];
    if (!scale.isFinite || scale <= 0) return;

    // 仅计算并绘制当前视口对应的世界矩形内网格点，避免大画布全量分配
    final worldRect = MatrixUtils.transformRect(
      Matrix4.inverted(matrix),
      Offset.zero & size,
    );
    final left = worldRect.left.clamp(0.0, canvasSize);
    final right = worldRect.right.clamp(0.0, canvasSize);
    final top = worldRect.top.clamp(0.0, canvasSize);
    final bottom = worldRect.bottom.clamp(0.0, canvasSize);

    if (right <= left || bottom <= top) return;

    final dotPaint = Paint()
      ..color = dotColor
      ..strokeWidth = 1.8;

    const step = 36.0;
    final startX = (left / step).floor() * step;
    final endX = (right / step).ceil() * step;
    final startY = (top / step).floor() * step;
    final endY = (bottom / step).ceil() * step;

    final cols = ((endX - startX) / step).floor() + 1;
    final rows = ((endY - startY) / step).floor() + 1;
    if (cols <= 0 || rows <= 0) return;

    final rawPoints = Float32List(cols * rows * 2);
    var writeIdx = 0;
    for (var col = 0; col < cols; col++) {
      final x = startX + col * step;
      for (var row = 0; row < rows; row++) {
        rawPoints[writeIdx++] = x;
        rawPoints[writeIdx++] = startY + row * step;
      }
    }
    if (writeIdx > 0) {
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.transform(matrix.storage);
      canvas.drawRawPoints(ui.PointMode.points, rawPoints, dotPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant BoardDotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor ||
      oldDelegate.transformListenable != transformListenable ||
      oldDelegate.canvasSize != canvasSize;
}
