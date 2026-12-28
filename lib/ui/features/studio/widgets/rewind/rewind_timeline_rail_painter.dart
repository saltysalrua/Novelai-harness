import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';

/// Git Graph 多轨分支绘制器：
/// - 活跃主轨（Root → HEAD）用主色实线 + 实心节点；
/// - 历史支线从父轨道顶部经三阶贝塞尔曲线平滑滑入子轨道；
/// - HEAD 下方的历史延续用柔和虚线延续；
/// - HEAD 节点采用双环高亮圆点，节点层铺底遮罩防穿线。
class RewindGitGraphPainter extends CustomPainter {
  static const double laneWidth = 15.0;
  static const double railPaddingLeft = 4.0;
  static const double railPaddingRight = 4.0;

  static double graphWidthFor(int laneCount) {
    final clamped = laneCount.clamp(1, 6);
    return railPaddingLeft + clamped * laneWidth + railPaddingRight;
  }

  static double xForLane(int lane) =>
      railPaddingLeft + lane * laneWidth + laneWidth / 2;

  final SessionGraphRow row;
  final bool isSelected;
  final double nodeCenterY;
  final Color primaryColor;
  final Color cardBackground;
  final Color mutedRailColor;
  final List<Color> branchLaneColors;

  const RewindGitGraphPainter({
    required this.row,
    required this.isSelected,
    required this.nodeCenterY,
    required this.primaryColor,
    required this.cardBackground,
    required this.mutedRailColor,
    required this.branchLaneColors,
  });

  Color _colorForLane(
    int lane, {
    required bool isActive,
    required bool dashed,
  }) {
    if (isActive) return primaryColor;
    if (dashed || lane == 0) return mutedRailColor;
    if (branchLaneColors.isEmpty) return mutedRailColor;
    return branchLaneColors[(lane - 1) % branchLaneColors.length];
  }

  void _drawVerticalDashedLine(
    Canvas canvas,
    double x,
    double startY,
    double endY,
    Paint paint,
  ) {
    if (endY <= startY) return;
    const dash = 3.5;
    const gap = 3.0;
    var y = startY;
    while (y < endY) {
      final segEnd = (y + dash).clamp(startY, endY).toDouble();
      canvas.drawLine(Offset(x, y), Offset(x, segEnd), paint);
      y += dash + gap;
    }
  }

  void _drawCurve(
    Canvas canvas,
    double startX,
    double endX,
    double endY,
    Paint paint, {
    required bool dashed,
  }) {
    final path = Path()
      ..moveTo(startX, 0)
      ..cubicTo(startX, endY * 0.62, endX, endY * 0.28, endX, endY);
    if (!dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    for (final metric in path.computeMetrics()) {
      const dash = 3.5;
      const gap = 3.0;
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + dash).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dash + gap;
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cy = nodeCenterY.clamp(8.0, size.height - 8.0).toDouble();
    final cx = xForLane(row.lane);

    // 1. 贯穿本行的祖先轨道（在分叉曲线与节点下方）
    for (final pass in row.passThroughLanes) {
      final px = xForLane(pass.lane);
      final paint = Paint()
        ..color = _colorForLane(
          pass.lane,
          isActive: pass.isActive,
          dashed: pass.isDashed,
        )
        ..strokeWidth = pass.isActive ? 2.0 : 1.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      if (pass.isDashed) {
        _drawVerticalDashedLine(canvas, px, 0, size.height, paint);
      } else {
        canvas.drawLine(Offset(px, 0), Offset(px, size.height), paint);
      }
    }

    // 2. 入边（直线接父节点或从父轨道平滑分叉拐入）
    final pLane = row.parentLane;
    if (pLane != null) {
      final edgeColor = _colorForLane(
        row.lane,
        isActive: row.parentEdgeActive,
        dashed: row.parentEdgeDashed,
      );
      final edgePaint = Paint()
        ..color = edgeColor
        ..strokeWidth = row.parentEdgeActive ? 2.0 : 1.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      if (pLane == row.lane) {
        if (row.parentEdgeDashed) {
          _drawVerticalDashedLine(canvas, cx, 0, cy, edgePaint);
        } else {
          canvas.drawLine(Offset(cx, 0), Offset(cx, cy), edgePaint);
        }
      } else {
        _drawCurve(
          canvas,
          xForLane(pLane),
          cx,
          cy,
          edgePaint,
          dashed: row.parentEdgeDashed,
        );
      }
    }

    // 3. 出边（沿当前轨道继续向下连接子节点）
    if (row.hasBottomEdge && cy < size.height) {
      final bottomPaint = Paint()
        ..color = _colorForLane(
          row.lane,
          isActive: row.bottomEdgeActive,
          dashed: row.bottomEdgeDashed,
        )
        ..strokeWidth = row.bottomEdgeActive ? 2.0 : 1.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      if (row.bottomEdgeDashed) {
        _drawVerticalDashedLine(canvas, cx, cy, size.height, bottomPaint);
      } else {
        canvas.drawLine(Offset(cx, cy), Offset(cx, size.height), bottomPaint);
      }
    }

    // 4. 节点圆点（铺底遮罩防穿线）
    final node = row.node;
    final nodeColor = node.isOnActivePath || isSelected
        ? primaryColor
        : _colorForLane(
            row.lane,
            isActive: false,
            dashed: node.isHeadContinuation,
          );
    final baseRadius = node.isReplyBranch ? 2.8 : 3.4;

    if (node.isHead) {
      canvas.drawCircle(
        Offset(cx, cy),
        7.2,
        Paint()..color = primaryColor.withValues(alpha: 0.16),
      );
      canvas.drawCircle(Offset(cx, cy), 5.0, Paint()..color = cardBackground);
      canvas.drawCircle(Offset(cx, cy), 3.7, Paint()..color = primaryColor);
      return;
    }

    if (isSelected) {
      canvas.drawCircle(
        Offset(cx, cy),
        6.6,
        Paint()..color = primaryColor.withValues(alpha: 0.14),
      );
      canvas.drawCircle(Offset(cx, cy), 4.6, Paint()..color = cardBackground);
      canvas.drawCircle(Offset(cx, cy), 3.4, Paint()..color = primaryColor);
      return;
    }

    if (node.isOnActivePath) {
      canvas.drawCircle(
        Offset(cx, cy),
        baseRadius + 1.3,
        Paint()..color = cardBackground,
      );
      canvas.drawCircle(Offset(cx, cy), baseRadius, Paint()..color = nodeColor);
      return;
    }

    // 非活跃支线 / 历史延续：空心圆环节点
    canvas.drawCircle(
      Offset(cx, cy),
      baseRadius + 0.8,
      Paint()..color = cardBackground,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      baseRadius,
      Paint()
        ..color = nodeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant RewindGitGraphPainter oldDelegate) =>
      row.rowIndex != oldDelegate.row.rowIndex ||
      row.lane != oldDelegate.row.lane ||
      row.parentLane != oldDelegate.row.parentLane ||
      row.parentEdgeActive != oldDelegate.row.parentEdgeActive ||
      row.parentEdgeDashed != oldDelegate.row.parentEdgeDashed ||
      row.hasBottomEdge != oldDelegate.row.hasBottomEdge ||
      row.bottomEdgeActive != oldDelegate.row.bottomEdgeActive ||
      row.bottomEdgeDashed != oldDelegate.row.bottomEdgeDashed ||
      row.passThroughLanes.length != oldDelegate.row.passThroughLanes.length ||
      row.node.isHead != oldDelegate.row.node.isHead ||
      row.node.isOnActivePath != oldDelegate.row.node.isOnActivePath ||
      isSelected != oldDelegate.isSelected ||
      nodeCenterY != oldDelegate.nodeCenterY ||
      primaryColor != oldDelegate.primaryColor ||
      cardBackground != oldDelegate.cardBackground ||
      mutedRailColor != oldDelegate.mutedRailColor;
}
