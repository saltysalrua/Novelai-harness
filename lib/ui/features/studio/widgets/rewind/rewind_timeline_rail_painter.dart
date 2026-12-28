import 'package:flutter/material.dart';

/// 回溯时间线单条轮次所处阶段：保留 / 回溯目标 / 将撤回。
enum RewindCheckpointStage { kept, target, discarded }

/// 时间线左轨自绘器：连接上下轮次、渲染高亮目标光晕、分支分叉支轨及下游虚线。
class RewindTimelineRailPainter extends CustomPainter {
  final bool isFirst;
  final bool isLast;
  final RewindCheckpointStage stage;
  final bool nextIsTarget;
  final bool hasBranches;
  final bool hasContinuationBelow;
  final Color primaryColor;
  final Color borderColor;
  final Color mutedNodeColor;
  final Color discardColor;
  final Color? branchColor;
  final double nodeCenterY;

  const RewindTimelineRailPainter({
    required this.isFirst,
    required this.isLast,
    required this.stage,
    required this.nextIsTarget,
    this.hasBranches = false,
    this.hasContinuationBelow = false,
    required this.primaryColor,
    required this.borderColor,
    required this.mutedNodeColor,
    required this.discardColor,
    this.branchColor,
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

    final shouldDrawBottom =
        (!isLast || hasContinuationBelow) && cy + gapFromNode < size.height;
    if (shouldDrawBottom) {
      final isCutBelow =
          stage == RewindCheckpointStage.target ||
          stage == RewindCheckpointStage.discarded;
      final isContinuationTail = isLast && hasContinuationBelow;
      final bottomPaint = Paint()
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = isCutBelow
            ? discardColor
            : (isContinuationTail
                  ? (branchColor ?? primaryColor.withValues(alpha: 0.55))
                  : (nextIsTarget
                        ? primaryColor.withValues(alpha: 0.65)
                        : borderColor));
      if (isCutBelow || isContinuationTail) {
        _drawDashedLine(canvas, cx, cy + gapFromNode, size.height, bottomPaint);
      } else {
        canvas.drawLine(
          Offset(cx, cy + gapFromNode),
          Offset(cx, size.height),
          bottomPaint,
        );
      }
    }

    // 存在多版本分叉时，从主轨节点向右侧绘出柔和支路弧线与小支点
    if (hasBranches) {
      final resolvedBranchColor =
          branchColor ?? primaryColor.withValues(alpha: 0.72);
      final spurPaint = Paint()
        ..color = resolvedBranchColor
        ..strokeWidth = 1.35
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final tipX = (cx + 7.5).clamp(cx + 4.0, size.width - 2.2).toDouble();
      final tipY = (cy + 9.5).clamp(cy + 4.0, size.height - 3.0).toDouble();
      final path = Path()
        ..moveTo(cx + nodeRadius * 0.55, cy + nodeRadius * 0.45)
        ..quadraticBezierTo(cx + 6.8, cy + 2.2, tipX, tipY);
      canvas.drawPath(path, spurPaint);
      canvas.drawCircle(
        Offset(tipX, tipY),
        2.1,
        Paint()..color = resolvedBranchColor,
      );
    }

    switch (stage) {
      case RewindCheckpointStage.kept:
        if (hasBranches) {
          canvas.drawCircle(
            Offset(cx, cy),
            nodeRadius + 2.4,
            Paint()..color = primaryColor.withValues(alpha: 0.14),
          );
          canvas.drawCircle(
            Offset(cx, cy),
            nodeRadius,
            Paint()..color = primaryColor.withValues(alpha: 0.85),
          );
        } else {
          canvas.drawCircle(
            Offset(cx, cy),
            nodeRadius,
            Paint()..color = mutedNodeColor,
          );
        }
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
      hasBranches != oldDelegate.hasBranches ||
      hasContinuationBelow != oldDelegate.hasContinuationBelow ||
      primaryColor != oldDelegate.primaryColor ||
      borderColor != oldDelegate.borderColor ||
      mutedNodeColor != oldDelegate.mutedNodeColor ||
      discardColor != oldDelegate.discardColor ||
      branchColor != oldDelegate.branchColor ||
      nodeCenterY != oldDelegate.nodeCenterY;
}

/// 后续保留分支区块左侧的分叉虚线轨道自绘器。
class RewindContinuationRailPainter extends CustomPainter {
  final bool connectTop;
  final Color branchColor;
  final double nodeCenterY;

  const RewindContinuationRailPainter({
    required this.connectTop,
    required this.branchColor,
    required this.nodeCenterY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = nodeCenterY.clamp(8.0, size.height - 8.0).toDouble();
    final linePaint = Paint()
      ..color = branchColor.withValues(alpha: 0.55)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    if (connectTop && cy - 7 > 0) {
      const dash = 3.5;
      const gap = 3.0;
      var y = 0.0;
      while (y < cy - 7) {
        final segEnd = (y + dash).clamp(0.0, cy - 7).toDouble();
        canvas.drawLine(Offset(cx, y), Offset(cx, segEnd), linePaint);
        y += dash + gap;
      }
    }

    // 空心分叉节点 + 向右小引线
    canvas.drawCircle(
      Offset(cx, cy),
      6.5,
      Paint()..color = branchColor.withValues(alpha: 0.14),
    );
    canvas.drawCircle(
      Offset(cx, cy),
      3.5,
      Paint()
        ..color = branchColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawLine(
      Offset(cx + 4.5, cy),
      Offset(size.width - 1.5, cy),
      Paint()
        ..color = branchColor.withValues(alpha: 0.55)
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant RewindContinuationRailPainter oldDelegate) =>
      connectTop != oldDelegate.connectTop ||
      branchColor != oldDelegate.branchColor ||
      nodeCenterY != oldDelegate.nodeCenterY;
}
