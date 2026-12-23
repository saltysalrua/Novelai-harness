import 'package:flutter/material.dart';

/// 回溯时间线单条轮次所处阶段：保留 / 回溯目标 / 将撤回。
enum RewindCheckpointStage { kept, target, discarded }

/// 时间线左轨自绘器：连接上下轮次、渲染高亮目标光晕及下游撤回虚线。
class RewindTimelineRailPainter extends CustomPainter {
  final bool isFirst;
  final bool isLast;
  final RewindCheckpointStage stage;
  final bool nextIsTarget;
  final Color primaryColor;
  final Color borderColor;
  final Color mutedNodeColor;
  final Color discardColor;
  final double nodeCenterY;

  const RewindTimelineRailPainter({
    required this.isFirst,
    required this.isLast,
    required this.stage,
    required this.nextIsTarget,
    required this.primaryColor,
    required this.borderColor,
    required this.mutedNodeColor,
    required this.discardColor,
    required this.nodeCenterY,
  });

  void _drawDashedLine(
    Canvas canvas,
    double x,
    double startY,
    double endY,
    Paint paint,
  ) {
    const dash = 3.5;
    const gap = 3.0;
    var y = startY;
    while (y < endY) {
      final segEnd = (y + dash).clamp(startY, endY).toDouble();
      canvas.drawLine(Offset(x, y), Offset(x, segEnd), paint);
      y += dash + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = nodeCenterY.clamp(8.0, size.height - 8.0).toDouble();
    final nodeRadius = stage == RewindCheckpointStage.target ? 4.2 : 3.2;
    final gapFromNode = nodeRadius + 3.5;

    if (!isFirst && cy - gapFromNode > 0) {
      final topPaint = Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = switch (stage) {
          RewindCheckpointStage.kept => borderColor,
          RewindCheckpointStage.target => primaryColor.withValues(alpha: 0.65),
          RewindCheckpointStage.discarded => discardColor,
        };
      if (stage == RewindCheckpointStage.discarded) {
        _drawDashedLine(canvas, cx, 0, cy - gapFromNode, topPaint);
      } else {
        canvas.drawLine(Offset(cx, 0), Offset(cx, cy - gapFromNode), topPaint);
      }
    }

    if (!isLast && cy + gapFromNode < size.height) {
      final isCutBelow =
          stage == RewindCheckpointStage.target ||
          stage == RewindCheckpointStage.discarded;
      final bottomPaint = Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = isCutBelow
            ? discardColor
            : (nextIsTarget
                  ? primaryColor.withValues(alpha: 0.65)
                  : borderColor);
      if (isCutBelow) {
        _drawDashedLine(canvas, cx, cy + gapFromNode, size.height, bottomPaint);
      } else {
        canvas.drawLine(
          Offset(cx, cy + gapFromNode),
          Offset(cx, size.height),
          bottomPaint,
        );
      }
    }

    switch (stage) {
      case RewindCheckpointStage.kept:
        canvas.drawCircle(
          Offset(cx, cy),
          nodeRadius,
          Paint()..color = mutedNodeColor,
        );
      case RewindCheckpointStage.target:
        canvas.drawCircle(
          Offset(cx, cy),
          8.0,
          Paint()..color = primaryColor.withValues(alpha: 0.16),
        );
        canvas.drawCircle(
          Offset(cx, cy),
          nodeRadius,
          Paint()..color = primaryColor,
        );
      case RewindCheckpointStage.discarded:
        canvas.drawCircle(
          Offset(cx, cy),
          nodeRadius,
          Paint()
            ..color = discardColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }
  }

  @override
  bool shouldRepaint(covariant RewindTimelineRailPainter oldDelegate) =>
      isFirst != oldDelegate.isFirst ||
      isLast != oldDelegate.isLast ||
      stage != oldDelegate.stage ||
      nextIsTarget != oldDelegate.nextIsTarget ||
      primaryColor != oldDelegate.primaryColor ||
      borderColor != oldDelegate.borderColor ||
      mutedNodeColor != oldDelegate.mutedNodeColor ||
      discardColor != oldDelegate.discardColor ||
      nodeCenterY != oldDelegate.nodeCenterY;
}
