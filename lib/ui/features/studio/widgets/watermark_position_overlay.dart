import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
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
  final ValueNotifier<
    ({bool isResizing, double posX, double posY, double scalePercent})?
  >
  _dragState = ValueNotifier(null);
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
  void dispose() {
    _dragState.dispose();
    super.dispose();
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
    unawaited(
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
          .catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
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

            final shortSide = math.min(canvasSize.width, canvasSize.height);
            final marginPx = (shortSide * config.marginPercent) / 100.0;
            final aspectRatio = _imageAspectRatio > 0 ? _imageAspectRatio : 1.0;
            final baseTargetWmW = (shortSide * (config.scalePercent / 100.0))
                .clamp(24.0, canvasSize.width);
            final baseTargetWmH = (baseTargetWmW / aspectRatio).clamp(
              16.0,
              canvasSize.height,
            );
            final baseAvailW = math.max(
              0.0,
              canvasSize.width - 2 * marginPx - baseTargetWmW,
            );
            final baseAvailH = math.max(
              0.0,
              canvasSize.height - 2 * marginPx - baseTargetWmH,
            );

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. 半透明暗化背景层
                const ColoredBox(color: AppChromeColors.overlayScrim),

                // 2. 九宫格辅助参考线 (独立 RepaintBoundary，拖拽水印时不重绘)
                RepaintBoundary(
                  child: CustomPaint(painter: _WatermarkGridGuidePainter()),
                ),

                // 3. 画布空白处点击直接定位
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    if (baseAvailW <= 0 && baseAvailH <= 0) return;
                    final clickX =
                        details.localPosition.dx - marginPx - baseTargetWmW / 2;
                    final clickY =
                        details.localPosition.dy - marginPx - baseTargetWmH / 2;
                    final newX = baseAvailW > 0
                        ? (clickX / baseAvailW).clamp(0.0, 1.0)
                        : config.posX;
                    final newY = baseAvailH > 0
                        ? (clickY / baseAvailH).clamp(0.0, 1.0)
                        : config.posY;
                    controller.updateWatermarkConfig(
                      config.copyWith(posX: newX, posY: newY),
                    );
                  },
                ),

                // 4 & 5. 水印实体、拖拽/缩放控制器与实时浮动 HUD (仅局部 ValueNotifier 重建)
                Positioned.fill(
                  child:
                      ValueListenableBuilder<
                        ({
                          bool isResizing,
                          double posX,
                          double posY,
                          double scalePercent,
                        })?
                      >(
                        valueListenable: _dragState,
                        builder: (context, drag, _) {
                          final isDragging = drag != null && !drag.isResizing;
                          final isResizing = drag != null && drag.isResizing;
                          final currentScale = isResizing
                              ? drag.scalePercent
                              : config.scalePercent;

                          // 目标水印尺寸与长宽比适配 (与实际合成算法完全一致)
                          final targetWmW = (shortSide * (currentScale / 100.0))
                              .clamp(24.0, canvasSize.width);
                          final targetWmH = (targetWmW / aspectRatio).clamp(
                            16.0,
                            canvasSize.height,
                          );

                          final availW = math.max(
                            0.0,
                            canvasSize.width - 2 * marginPx - targetWmW,
                          );
                          final availH = math.max(
                            0.0,
                            canvasSize.height - 2 * marginPx - targetWmH,
                          );

                          final posX = drag != null
                              ? drag.posX
                              : config.posX.clamp(0.0, 1.0);
                          final posY = drag != null
                              ? drag.posY
                              : config.posY.clamp(0.0, 1.0);

                          final left = marginPx + availW * posX;
                          final top = marginPx + availH * posY;

                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned(
                                left: left,
                                top: top,
                                width: targetWmW,
                                height: targetWmH,
                                child: Listener(
                                  // 滚轮悬停缩放 (注册 pointerSignalResolver 防止穿透滚动父图像流)
                                  onPointerSignal: (event) {
                                    if (event is! PointerScrollEvent) return;
                                    GestureBinding
                                        .instance
                                        .pointerSignalResolver
                                        .register(event, (_) {
                                          if (!mounted) return;
                                          final delta = event.scrollDelta.dy > 0
                                              ? -1.0
                                              : 1.0;
                                          final newScale =
                                              (config.scalePercent + delta)
                                                  .clamp(1.0, 50.0);
                                          final newTargetWmW =
                                              (shortSide * (newScale / 100.0))
                                                  .clamp(
                                                    24.0,
                                                    canvasSize.width,
                                                  );
                                          final newTargetWmH =
                                              (newTargetWmW / aspectRatio)
                                                  .clamp(
                                                    16.0,
                                                    canvasSize.height,
                                                  );
                                          final newAvailW = math.max(
                                            0.0,
                                            canvasSize.width -
                                                2 * marginPx -
                                                newTargetWmW,
                                          );
                                          final newAvailH = math.max(
                                            0.0,
                                            canvasSize.height -
                                                2 * marginPx -
                                                newTargetWmH,
                                          );
                                          final newX = newAvailW > 0
                                              ? ((left - marginPx) / newAvailW)
                                                    .clamp(0.0, 1.0)
                                              : config.posX;
                                          final newY = newAvailH > 0
                                              ? ((top - marginPx) / newAvailH)
                                                    .clamp(0.0, 1.0)
                                              : config.posY;
                                          controller.updateWatermarkConfig(
                                            config.copyWith(
                                              scalePercent: newScale,
                                              posX: newX,
                                              posY: newY,
                                            ),
                                          );
                                        });
                                  },
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      // 水印图像主体 (拖拽移动位置，拖拽中仅更新本地 ValueNotifier，拖拽结束统一提交)
                                      Positioned.fill(
                                        child: AppPanGestureRegion(
                                          key: const ValueKey(
                                            'watermark_move_surface',
                                          ),
                                          behavior: HitTestBehavior.opaque,
                                          onPanStart: (details) {
                                            _dragState.value = (
                                              isResizing: false,
                                              posX: config.posX,
                                              posY: config.posY,
                                              scalePercent: config.scalePercent,
                                            );
                                          },
                                          onPanUpdate: (details) {
                                            final current = _dragState.value;
                                            if (current == null ||
                                                (availW <= 0 && availH <= 0)) {
                                              return;
                                            }
                                            final nextX = availW > 0
                                                ? (current.posX +
                                                          details.delta.dx /
                                                              availW)
                                                      .clamp(0.0, 1.0)
                                                : current.posX;
                                            final nextY = availH > 0
                                                ? (current.posY +
                                                          details.delta.dy /
                                                              availH)
                                                      .clamp(0.0, 1.0)
                                                : current.posY;
                                            _dragState.value = (
                                              isResizing: false,
                                              posX: nextX,
                                              posY: nextY,
                                              scalePercent:
                                                  current.scalePercent,
                                            );
                                          },
                                          onPanEnd: (_) {
                                            final committed = _dragState.value;
                                            _dragState.value = null;
                                            if (committed != null) {
                                              controller.updateWatermarkConfig(
                                                config.copyWith(
                                                  posX: committed.posX,
                                                  posY: committed.posY,
                                                ),
                                              );
                                            }
                                          },
                                          onPanCancel: () {
                                            _dragState.value = null;
                                          },
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.move,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                border: Border.all(
                                                  color: colors.primary,
                                                  width: 1.5,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      AppRadius.sm,
                                                    ),
                                                boxShadow: context.isDarkMode
                                                    ? context.shadowSubtle
                                                    : [
                                                        BoxShadow(
                                                          color: colors.primary
                                                              .withValues(
                                                                alpha: 0.2,
                                                              ),
                                                          blurRadius: 8,
                                                          offset: const Offset(
                                                            0,
                                                            2,
                                                          ),
                                                        ),
                                                      ],
                                              ),
                                              child: RepaintBoundary(
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppRadius.xs,
                                                      ),
                                                  child: Opacity(
                                                    opacity: config.opacity
                                                        .clamp(0.1, 1.0),
                                                    child:
                                                        config.imageBytes !=
                                                                null &&
                                                            config
                                                                .imageBytes!
                                                                .isNotEmpty
                                                        ? Image.memory(
                                                            config.imageBytes!,
                                                            fit: BoxFit.contain,
                                                            gaplessPlayback:
                                                                true,
                                                            cacheWidth:
                                                                (canvasSize.width *
                                                                        MediaQuery.devicePixelRatioOf(
                                                                          context,
                                                                        ))
                                                                    .round()
                                                                    .clamp(
                                                                      128,
                                                                      1024,
                                                                    ),
                                                          )
                                                        : ColoredBox(
                                                            color: colors
                                                                .cardBackground,
                                                            child: Center(
                                                              child: Icon(
                                                                Icons
                                                                    .branding_watermark,
                                                                size: 28,
                                                                color: colors
                                                                    .primary,
                                                              ),
                                                            ),
                                                          ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                      // 右下角自由缩放控制手柄 (拖向右下时左上角锁定不动，本地流畅放大)
                                      Positioned(
                                        // 手柄必须位于父盒命中范围内，不能露出半边却点不到。
                                        right: 0,
                                        bottom: 0,
                                        child: AppPanGestureRegion(
                                          key: const ValueKey(
                                            'watermark_resize_surface',
                                          ),
                                          behavior: HitTestBehavior.opaque,
                                          onPanStart: (details) {
                                            _resizePinLeft = left;
                                            _resizePinTop = top;
                                            _dragState.value = (
                                              isResizing: true,
                                              posX: config.posX,
                                              posY: config.posY,
                                              scalePercent: config.scalePercent,
                                            );
                                          },
                                          onPanUpdate: (details) {
                                            final current = _dragState.value;
                                            if (current == null) return;
                                            final delta =
                                                (details.delta.dx / shortSide) *
                                                100.0;
                                            final nextScale =
                                                (current.scalePercent + delta)
                                                    .clamp(1.0, 50.0);

                                            final newW =
                                                (shortSide *
                                                        (nextScale / 100.0))
                                                    .clamp(
                                                      24.0,
                                                      canvasSize.width,
                                                    );
                                            final newH = (newW / aspectRatio)
                                                .clamp(16.0, canvasSize.height);

                                            final newAvailW = math.max(
                                              0.0,
                                              canvasSize.width -
                                                  2 * marginPx -
                                                  newW,
                                            );
                                            final newAvailH = math.max(
                                              0.0,
                                              canvasSize.height -
                                                  2 * marginPx -
                                                  newH,
                                            );

                                            final nextX = newAvailW > 0
                                                ? ((_resizePinLeft - marginPx) /
                                                          newAvailW)
                                                      .clamp(0.0, 1.0)
                                                : 0.0;
                                            final nextY = newAvailH > 0
                                                ? ((_resizePinTop - marginPx) /
                                                          newAvailH)
                                                      .clamp(0.0, 1.0)
                                                : 0.0;
                                            _dragState.value = (
                                              isResizing: true,
                                              posX: nextX,
                                              posY: nextY,
                                              scalePercent: nextScale,
                                            );
                                          },
                                          onPanEnd: (_) {
                                            final committed = _dragState.value;
                                            _dragState.value = null;
                                            if (committed != null) {
                                              controller.updateWatermarkConfig(
                                                config.copyWith(
                                                  scalePercent:
                                                      committed.scalePercent,
                                                  posX: committed.posX,
                                                  posY: committed.posY,
                                                ),
                                              );
                                            }
                                          },
                                          onPanCancel: () {
                                            _dragState.value = null;
                                          },
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors
                                                .resizeDownRight,
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              decoration: BoxDecoration(
                                                color: colors.cardBackground,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: colors.primary,
                                                  width: 2.0,
                                                ),
                                                boxShadow: const [
                                                  BoxShadow(
                                                    color: AppChromeColors
                                                        .overlayHandleShadow,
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
                                        ),
                                      ),

                                      // 4 个角的定位装饰微锚点
                                      _buildCornerGrip(-3, -3),
                                      _buildCornerGrip(null, -3, right: -3),
                                      _buildCornerGrip(-3, null, bottom: -3),
                                    ],
                                  ),
                                ),
                              ),

                              // 5. 拖动或缩放时的实时浮动信息标签
                              if (isDragging || isResizing)
                                Positioned(
                                  left: (left + targetWmW / 2 - 50).clamp(
                                    8.0,
                                    math.max(8.0, canvasSize.width - 108),
                                  ),
                                  top: (top - 36).clamp(
                                    8.0,
                                    math.max(8.0, canvasSize.height - 36),
                                  ),
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppChromeColors
                                            .overlayHudBackground,
                                        borderRadius: BorderRadius.circular(
                                          AppRadius.smMd,
                                        ),
                                        border: Border.all(
                                          color: Colors.white24,
                                        ),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: AppChromeColors
                                                .overlayHandleShadow,
                                            blurRadius: 6,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Text(
                                        isResizing
                                            ? l10n.watermarkOverlayScale(
                                                currentScale.toStringAsFixed(1),
                                              )
                                            : l10n.watermarkOverlayPosition(
                                                (posX * 100).toInt(),
                                                (posY * 100).toInt(),
                                              ),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontFamily: AppTheme.monoFontFamily,
                                          fontFamilyFallback:
                                              AppTheme.monoFontFamilyFallback,
                                          fontWeight: FontWeight.w600,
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
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCornerGrip(
    double? top,
    double? left, {
    double? right,
    double? bottom,
  }) {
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
