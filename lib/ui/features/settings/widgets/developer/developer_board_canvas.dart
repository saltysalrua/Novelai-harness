import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 开发者自由画板尺寸与缩放边界（与批注画板保持同一交互手感）
const double kDevBoardCanvasSize = 6000.0;
const double kDevBoardOrigin = 2100.0;
const double kDevBoardMinScale = 0.2;
const double kDevBoardMaxScale = 2.4;

/// 开发者画板点阵背景绘制器（按当前变换矩阵反算可见世界区域裁剪绘制）
class DeveloperBoardGridPainter extends CustomPainter {
  final Color dotColor;
  final ValueListenable<Matrix4> transformListenable;
  final double canvasSize;

  DeveloperBoardGridPainter({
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
  bool shouldRepaint(covariant DeveloperBoardGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor ||
      oldDelegate.transformListenable != transformListenable ||
      oldDelegate.canvasSize != canvasSize;
}

/// 开发者画板可拖拽展示节点外壳（对齐批注画板卡片交互与质感）
///
/// 顶部把手支持按住拖拽自由排布；内容区保持完整组件交互（点击、输入、滑块、滚动）。
/// 位移增量按当前画板缩放比例换算，经由外部 [ValueNotifier] 局部驱动重排，不重建整棵画板。
class DeveloperBoardCard extends StatefulWidget {
  final String nodeId;
  final String title;
  final IconData icon;
  final double width;
  final Color? accentColor;
  final Widget? headerTrailing;
  final Widget child;
  final bool isPanMode;
  final ValueListenable<Matrix4> transformListenable;
  final void Function(String nodeId, Offset boardDelta) onDragDelta;
  final ValueChanged<String> onBringToFront;

  const DeveloperBoardCard({
    super.key,
    required this.nodeId,
    required this.title,
    required this.icon,
    required this.width,
    this.accentColor,
    this.headerTrailing,
    required this.child,
    required this.isPanMode,
    required this.transformListenable,
    required this.onDragDelta,
    required this.onBringToFront,
  });

  @override
  State<DeveloperBoardCard> createState() => _DeveloperBoardCardState();
}

class _DeveloperBoardCardState extends State<DeveloperBoardCard> {
  bool _isDragging = false;
  bool _isHeaderHovered = false;

  void _handleDragStart(DragStartDetails details) {
    if (widget.isPanMode) return;
    AppHaptics.selection();
    widget.onBringToFront(widget.nodeId);
    setState(() => _isDragging = true);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (widget.isPanMode || !_isDragging) return;
    final scale = widget.transformListenable.value.storage[0];
    final safeScale = (scale.isFinite && scale > 0.05) ? scale : 1.0;
    widget.onDragDelta(widget.nodeId, details.delta / safeScale);
  }

  void _handleDragEnd([DragEndDetails? _]) {
    if (!_isDragging) return;
    setState(() => _isDragging = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = widget.accentColor ?? colors.primary;

    return RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(
              color: _isDragging
                  ? accent
                  : (_isHeaderHovered
                        ? colors.borderHover
                        : colors.borderDefault),
              width: _isDragging ? 1.5 : 1.0,
            ),
            boxShadow: context.isFlatShadowMode
                ? const <BoxShadow>[]
                : (_isDragging
                      ? context.shadowElevated
                      : context.shadowSurface),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部拖拽把手栏
              MouseRegion(
                cursor: widget.isPanMode
                    ? MouseCursor.defer
                    : (_isDragging
                          ? SystemMouseCursors.grabbing
                          : SystemMouseCursors.grab),
                onEnter: (_) => setState(() => _isHeaderHovered = true),
                onExit: (_) => setState(() => _isHeaderHovered = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onBringToFront(widget.nodeId),
                  onPanStart: widget.isPanMode ? null : _handleDragStart,
                  onPanUpdate: widget.isPanMode ? null : _handleDragUpdate,
                  onPanEnd: widget.isPanMode ? null : _handleDragEnd,
                  onPanCancel: widget.isPanMode ? null : _handleDragEnd,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.mdLg,
                      vertical: AppSpacing.smMd,
                    ),
                    decoration: BoxDecoration(
                      color: _isDragging
                          ? accent.withValues(alpha: AppOpacity.tintMedium)
                          : colors.elevatedBackground,
                      border: Border(
                        bottom: BorderSide(color: colors.borderSubtle),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: AppOpacity.tintMedium,
                            ),
                            borderRadius: BorderRadius.circular(AppRadius.smMd),
                          ),
                          child: Icon(widget.icon, size: 14, color: accent),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        if (widget.headerTrailing != null) ...[
                          const SizedBox(width: AppSpacing.sm),
                          widget.headerTrailing!,
                        ],
                        const SizedBox(width: AppSpacing.xs),
                        Icon(
                          Icons.drag_indicator_rounded,
                          size: 15,
                          color: _isDragging ? accent : colors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // 节点主体展示区（漫游模式下拦截指针避免误触发控件）
              IgnorePointer(
                ignoring: widget.isPanMode,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 展示板内部统一的节标题行
class DeveloperSectionLabel extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const DeveloperSectionLabel({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
