import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/features/studio/view_models/canvas/canvas_gallery_controller.dart';

// ==================== 水印 2D 位置与自由缩放画板交互层 ====================

/// 水印位置与缩放画板交互层 (直接在画板图像上拖动位置、拖拽边框/角点自由缩放、滚轮微调与实时预览)
class WatermarkPositionOverlay extends StatefulWidget {
  final CanvasGalleryController controller;

  const WatermarkPositionOverlay({super.key, required this.controller});

  @override
  State<WatermarkPositionOverlay> createState() =>
      _WatermarkPositionOverlayState();
}

class _WatermarkPositionOverlayState extends State<WatermarkPositionOverlay> {
  bool _isDragging = false;
  bool _isResizing = false;
  double _dragX = 0.5;
  double _dragY = 0.5;
  double _dragScale = 12.0;
  double _imageAspectRatio = 1.0;
  Uint8List? _lastImageBytes;

  // 缩放开始时锚定的左上角物理坐标，确保向右下拖动时左上角固定
  double _resizePinLeft = 0.0;
  double _resizePinTop = 0.0;

  @override
  void initState() {
    super.initState();
    _resolveImageAspect();
  }

  @override
  void didUpdateWidget(WatermarkPositionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller.watermarkConfig.imageBytes != _lastImageBytes) {
      _resolveImageAspect();
    }
  }

  void _resolveImageAspect() {
    final bytes = widget.controller.watermarkConfig.imageBytes;
    _lastImageBytes = bytes;
    if (bytes == null || bytes.isEmpty) {
      _imageAspectRatio = 1.0;
      return;
    }
    final probed = PromptImageProbe.probeBytes(bytes);
    if (probed != null && probed > 0) {
      _imageAspectRatio = probed;
      return;
    }
    decodeImageFromList(bytes)
        .then((img) {
          try {
            if (mounted && img.width > 0 && img.height > 0) {
              setState(() {
                _imageAspectRatio = img.width / img.height;
              });
            }
          } finally {
            img.dispose();
          }
        })
        .catchError((_) {});
  }

  void _handleCanvasTapUp(
    TapUpDetails details,
    WatermarkConfig config,
    _WatermarkOverlayMetrics metrics,
  ) {
    if (metrics.availW <= 0 && metrics.availH <= 0) return;
    final clickX =
        details.localPosition.dx - metrics.marginPx - metrics.targetWmW / 2;
    final clickY =
        details.localPosition.dy - metrics.marginPx - metrics.targetWmH / 2;
    final newX = metrics.availW > 0
        ? (clickX / metrics.availW).clamp(0.0, 1.0)
        : config.posX;
    final newY = metrics.availH > 0
        ? (clickY / metrics.availH).clamp(0.0, 1.0)
        : config.posY;
    widget.controller.updateWatermarkConfig(
      config.copyWith(posX: newX, posY: newY),
    );
  }

  void _handleScrollZoom(
    PointerScrollEvent event,
    WatermarkConfig config,
    _WatermarkOverlayMetrics metrics,
  ) {
    final delta = event.scrollDelta.dy > 0 ? -1.0 : 1.0;
    final newScale = (config.scalePercent + delta).clamp(1.0, 50.0);
    final aspect = _imageAspectRatio > 0 ? _imageAspectRatio : 1.0;
    final newTargetWmW = (metrics.shortSide * (newScale / 100.0)).clamp(
      24.0,
      metrics.canvasSize.width,
    );
    final newTargetWmH = (newTargetWmW / aspect).clamp(
      16.0,
      metrics.canvasSize.height,
    );
    final newAvailW = math.max(
      0.0,
      metrics.canvasSize.width - 2 * metrics.marginPx - newTargetWmW,
    );
    final newAvailH = math.max(
      0.0,
      metrics.canvasSize.height - 2 * metrics.marginPx - newTargetWmH,
    );
    final newX = newAvailW > 0
        ? ((metrics.left - metrics.marginPx) / newAvailW).clamp(0.0, 1.0)
        : config.posX;
    final newY = newAvailH > 0
        ? ((metrics.top - metrics.marginPx) / newAvailH).clamp(0.0, 1.0)
        : config.posY;
    widget.controller.updateWatermarkConfig(
      config.copyWith(scalePercent: newScale, posX: newX, posY: newY),
    );
  }

  void _handleMoveUpdate(
    DragUpdateDetails details,
    _WatermarkOverlayMetrics metrics,
  ) {
    if (metrics.availW <= 0 && metrics.availH <= 0) return;
    setState(() {
      if (metrics.availW > 0) {
        _dragX = (_dragX + details.delta.dx / metrics.availW).clamp(0.0, 1.0);
      }
      if (metrics.availH > 0) {
        _dragY = (_dragY + details.delta.dy / metrics.availH).clamp(0.0, 1.0);
      }
    });
  }

  void _handleResizeUpdate(
    DragUpdateDetails details,
    _WatermarkOverlayMetrics metrics,
  ) {
    setState(() {
      final delta = (details.delta.dx / metrics.shortSide) * 100.0;
      _dragScale = (_dragScale + delta).clamp(1.0, 50.0);
      final aspect = _imageAspectRatio > 0 ? _imageAspectRatio : 1.0;
      final newW = (metrics.shortSide * (_dragScale / 100.0)).clamp(
        24.0,
        metrics.canvasSize.width,
      );
      final newH = (newW / aspect).clamp(16.0, metrics.canvasSize.height);
      final newAvailW = math.max(
        0.0,
        metrics.canvasSize.width - 2 * metrics.marginPx - newW,
      );
      final newAvailH = math.max(
        0.0,
        metrics.canvasSize.height - 2 * metrics.marginPx - newH,
      );
      _dragX = newAvailW > 0
          ? ((_resizePinLeft - metrics.marginPx) / newAvailW).clamp(0.0, 1.0)
          : 0.0;
      _dragY = newAvailH > 0
          ? ((_resizePinTop - metrics.marginPx) / newAvailH).clamp(0.0, 1.0)
          : 0.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return ValueListenableBuilder<WatermarkConfig>(
      valueListenable: controller.watermarkNotifier,
      builder: (context, config, _) {
        if (config.imageBytes != _lastImageBytes) {
          _lastImageBytes = config.imageBytes;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _resolveImageAspect();
          });
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final canvasSize = constraints.biggest;
            if (canvasSize.width <= 0 || canvasSize.height <= 0) {
              return const SizedBox.shrink();
            }
            final metrics = _WatermarkOverlayMetrics.compute(
              canvasSize: canvasSize,
              config: config,
              imageAspectRatio: _imageAspectRatio,
              isDragging: _isDragging,
              isResizing: _isResizing,
              dragX: _dragX,
              dragY: _dragY,
              dragScale: _dragScale,
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0x38000000)),
                CustomPaint(painter: _WatermarkGridGuidePainter()),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _handleCanvasTapUp(d, config, metrics),
                ),
                Positioned(
                  left: metrics.left,
                  top: metrics.top,
                  width: metrics.targetWmW,
                  height: metrics.targetWmH,
                  child: _buildEntityHandle(
                    config: config,
                    canvasSize: canvasSize,
                    metrics: metrics,
                  ),
                ),
                if (_isDragging || _isResizing)
                  Positioned(
                    left: (metrics.left + metrics.targetWmW / 2 - 50).clamp(
                      8.0,
                      math.max(8.0, canvasSize.width - 108),
                    ),
                    top: (metrics.top - 36).clamp(
                      8.0,
                      math.max(8.0, canvasSize.height - 36),
                    ),
                    child: _WatermarkHudBadge(
                      isResizing: _isResizing,
                      currentScale: metrics.currentScale,
                      posX: metrics.posX,
                      posY: metrics.posY,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildEntityHandle({
    required WatermarkConfig config,
    required Size canvasSize,
    required _WatermarkOverlayMetrics metrics,
  }) {
    final controller = widget.controller;
    return _WatermarkEntityHandle(
      config: config,
      canvasWidth: canvasSize.width,
      onScrollZoom: (e) => _handleScrollZoom(e, config, metrics),
      onMoveStart: (_) => setState(() {
        _isDragging = true;
        _dragX = config.posX;
        _dragY = config.posY;
      }),
      onMoveUpdate: (d) => _handleMoveUpdate(d, metrics),
      onMoveEnd: (_) {
        setState(() => _isDragging = false);
        controller.updateWatermarkConfig(
          config.copyWith(posX: _dragX, posY: _dragY),
        );
      },
      onMoveCancel: () => setState(() => _isDragging = false),
      onResizeStart: (_) => setState(() {
        _isResizing = true;
        _dragScale = config.scalePercent;
        _dragX = config.posX;
        _dragY = config.posY;
        _resizePinLeft = metrics.left;
        _resizePinTop = metrics.top;
      }),
      onResizeUpdate: (d) => _handleResizeUpdate(d, metrics),
      onResizeEnd: (_) {
        setState(() => _isResizing = false);
        controller.updateWatermarkConfig(
          config.copyWith(scalePercent: _dragScale, posX: _dragX, posY: _dragY),
        );
      },
      onResizeCancel: () => setState(() => _isResizing = false),
    );
  }
}

class _WatermarkOverlayMetrics {
  final Size canvasSize;
  final double shortSide;
  final double marginPx;
  final double currentScale;
  final double targetWmW;
  final double targetWmH;
  final double availW;
  final double availH;
  final double posX;
  final double posY;
  final double left;
  final double top;

  const _WatermarkOverlayMetrics({
    required this.canvasSize,
    required this.shortSide,
    required this.marginPx,
    required this.currentScale,
    required this.targetWmW,
    required this.targetWmH,
    required this.availW,
    required this.availH,
    required this.posX,
    required this.posY,
    required this.left,
    required this.top,
  });

  factory _WatermarkOverlayMetrics.compute({
    required Size canvasSize,
    required WatermarkConfig config,
    required double imageAspectRatio,
    required bool isDragging,
    required bool isResizing,
    required double dragX,
    required double dragY,
    required double dragScale,
  }) {
    final shortSide = math.min(canvasSize.width, canvasSize.height);
    final marginPx = (shortSide * config.marginPercent) / 100.0;
    final currentScale = isResizing ? dragScale : config.scalePercent;
    final aspect = imageAspectRatio > 0 ? imageAspectRatio : 1.0;
    final targetWmW = (shortSide * (currentScale / 100.0)).clamp(
      24.0,
      canvasSize.width,
    );
    final targetWmH = (targetWmW / aspect).clamp(16.0, canvasSize.height);
    final availW = math.max(0.0, canvasSize.width - 2 * marginPx - targetWmW);
    final availH = math.max(0.0, canvasSize.height - 2 * marginPx - targetWmH);
    final posX = (isDragging || isResizing)
        ? dragX
        : config.posX.clamp(0.0, 1.0);
    final posY = (isDragging || isResizing)
        ? dragY
        : config.posY.clamp(0.0, 1.0);
    return _WatermarkOverlayMetrics(
      canvasSize: canvasSize,
      shortSide: shortSide,
      marginPx: marginPx,
      currentScale: currentScale,
      targetWmW: targetWmW,
      targetWmH: targetWmH,
      availW: availW,
      availH: availH,
      posX: posX,
      posY: posY,
      left: marginPx + availW * posX,
      top: marginPx + availH * posY,
    );
  }
}

class _WatermarkEntityHandle extends StatelessWidget {
  final WatermarkConfig config;
  final double canvasWidth;
  final ValueChanged<PointerScrollEvent> onScrollZoom;
  final GestureDragStartCallback onMoveStart;
  final GestureDragUpdateCallback onMoveUpdate;
  final GestureDragEndCallback onMoveEnd;
  final VoidCallback onMoveCancel;
  final GestureDragStartCallback onResizeStart;
  final GestureDragUpdateCallback onResizeUpdate;
  final GestureDragEndCallback onResizeEnd;
  final VoidCallback onResizeCancel;

  const _WatermarkEntityHandle({
    required this.config,
    required this.canvasWidth,
    required this.onScrollZoom,
    required this.onMoveStart,
    required this.onMoveUpdate,
    required this.onMoveEnd,
    required this.onMoveCancel,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeEnd,
    required this.onResizeCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) onScrollZoom(event);
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: _WatermarkMoveSurface(
              config: config,
              canvasWidth: canvasWidth,
              onPanStart: onMoveStart,
              onPanUpdate: onMoveUpdate,
              onPanEnd: onMoveEnd,
              onPanCancel: onMoveCancel,
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: _WatermarkResizeHandle(
              onPanStart: onResizeStart,
              onPanUpdate: onResizeUpdate,
              onPanEnd: onResizeEnd,
              onPanCancel: onResizeCancel,
            ),
          ),
          const _WatermarkCornerGrip(top: -3, left: -3),
          const _WatermarkCornerGrip(left: -3, right: -3),
          const _WatermarkCornerGrip(top: -3, bottom: -3),
        ],
      ),
    );
  }
}

class _WatermarkMoveSurface extends StatelessWidget {
  final WatermarkConfig config;
  final double canvasWidth;
  final GestureDragStartCallback onPanStart;
  final GestureDragUpdateCallback onPanUpdate;
  final GestureDragEndCallback onPanEnd;
  final VoidCallback onPanCancel;

  const _WatermarkMoveSurface({
    required this.config,
    required this.canvasWidth,
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
    required this.onPanCancel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppPanGestureRegion(
      key: const ValueKey('watermark_move_surface'),
      behavior: HitTestBehavior.opaque,
      onPanStart: onPanStart,
      onPanUpdate: onPanUpdate,
      onPanEnd: onPanEnd,
      onPanCancel: onPanCancel,
      child: MouseRegion(
        cursor: SystemMouseCursors.move,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: colors.primary, width: 1.5),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            boxShadow: context.isDarkMode
                ? context.shadowSubtle
                : [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              child: Opacity(
                opacity: config.opacity.clamp(0.1, 1.0),
                child:
                    config.imageBytes != null && config.imageBytes!.isNotEmpty
                    ? Image.memory(
                        config.imageBytes!,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        cacheWidth:
                            (canvasWidth *
                                    MediaQuery.devicePixelRatioOf(context))
                                .round()
                                .clamp(128, 1024),
                      )
                    : Container(
                        color: colors.cardBackground,
                        child: Center(
                          child: Icon(
                            Icons.branding_watermark,
                            size: 28,
                            color: colors.primary,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WatermarkResizeHandle extends StatelessWidget {
  final GestureDragStartCallback onPanStart;
  final GestureDragUpdateCallback onPanUpdate;
  final GestureDragEndCallback onPanEnd;
  final VoidCallback onPanCancel;

  const _WatermarkResizeHandle({
    required this.onPanStart,
    required this.onPanUpdate,
    required this.onPanEnd,
    required this.onPanCancel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppPanGestureRegion(
      key: const ValueKey('watermark_resize_surface'),
      behavior: HitTestBehavior.opaque,
      onPanStart: onPanStart,
      onPanUpdate: onPanUpdate,
      onPanEnd: onPanEnd,
      onPanCancel: onPanCancel,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeDownRight,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: colors.cardBackground,
            shape: BoxShape.circle,
            border: Border.all(color: colors.primary, width: 2.0),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: Icon(
              Icons.aspect_ratio_rounded,
              size: 10,
              color: colors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _WatermarkCornerGrip extends StatelessWidget {
  final double? top;
  final double? left;
  final double? right;
  final double? bottom;

  const _WatermarkCornerGrip({this.top, this.left, this.right, this.bottom});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Positioned(
      top: top,
      left: left,
      right: right,
      bottom: bottom,
      child: IgnorePointer(
        child: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: colors.primary,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.0),
          ),
        ),
      ),
    );
  }
}

class _WatermarkHudBadge extends StatelessWidget {
  final bool isResizing;
  final double currentScale;
  final double posX;
  final double posY;

  const _WatermarkHudBadge({
    required this.isResizing,
    required this.currentScale,
    required this.posX,
    required this.posY,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xEE1A1A1A),
          borderRadius: BorderRadius.circular(AppRadius.smMd),
          border: Border.all(color: Colors.white24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          isResizing
              ? l10n.watermarkOverlayScale(currentScale.toStringAsFixed(1))
              : l10n.watermarkOverlayPosition(
                  (posX * 100).toInt(),
                  (posY * 100).toInt(),
                ),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _WatermarkGridGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 1.0;

    // 垂直三等分线
    canvas.drawLine(
      Offset(size.width / 3, 0),
      Offset(size.width / 3, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 2 / 3, 0),
      Offset(size.width * 2 / 3, size.height),
      paint,
    );

    // 水平三等分线
    canvas.drawLine(
      Offset(0, size.height / 3),
      Offset(size.width, size.height / 3),
      paint,
    );
    canvas.drawLine(
      Offset(0, size.height * 2 / 3),
      Offset(size.width, size.height * 2 / 3),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
