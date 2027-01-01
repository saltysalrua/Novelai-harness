import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey,
        Uint8List;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_scale_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// 全屏大图查看器：自由平移缩放画板 (滚轮纯缩放、不随鼠标偏移) + 顶部关闭按钮
void showImageLightbox(
  BuildContext context,
  NaiGeneratedImage image, {
  Future<Uint8List?> Function()? loader,
}) {
  if (image.bytes.isNotEmpty) {
    showImageLightboxBytes(context, image.bytes);
  } else {
    unawaited(
      showAppModalDialog<void>(
        context: context,
        barrierColor: AppChromeColors.lightboxBarrier,
        barrierDismissible: true,
        builder: (ctx) => ImageLightboxDialog(
          bytes: null,
          placeholderBytes: image.thumbnailBytes,
          loader: loader,
        ),
      ),
    );
  }
}

/// 裸字节版全屏大图查看器 (对话卡图片附件/工具结果图等无参数模型场景共用)
void showImageLightboxBytes(
  BuildContext context,
  Uint8List bytes, {
  Future<void> Function()? onSave,
}) {
  unawaited(
    showAppModalDialog<void>(
      context: context,
      barrierColor: AppChromeColors.lightboxBarrier,
      barrierDismissible: true,
      builder: (ctx) => ImageLightboxDialog(bytes: bytes, onSave: onSave),
    ),
  );
}

/// 异步加载版全屏大图查看器 (外置对话图片/工具结果图，避免在 UI 线程同步读盘)
void showImageLightboxLoader(
  BuildContext context, {
  Uint8List? bytes,
  Future<Uint8List?> Function()? loader,
  Future<void> Function()? onSave,
}) {
  unawaited(
    showAppModalDialog<void>(
      context: context,
      barrierColor: AppChromeColors.lightboxBarrier,
      barrierDismissible: true,
      builder: (ctx) =>
          ImageLightboxDialog(bytes: bytes, loader: loader, onSave: onSave),
    ),
  );
}

class ImageLightboxDialog extends StatefulWidget {
  final Uint8List? bytes;
  final Uint8List? placeholderBytes;
  final Future<Uint8List?> Function()? loader;
  final Future<void> Function()? onSave;

  const ImageLightboxDialog({
    super.key,
    this.bytes,
    this.placeholderBytes,
    this.loader,
    this.onSave,
  });

  @override
  State<ImageLightboxDialog> createState() => _ImageLightboxDialogState();
}

class _ImageLightboxDialogState extends State<ImageLightboxDialog>
    with SingleTickerProviderStateMixin {
  static const double _minScale = 0.2;
  static const double _maxScale = 10.0;

  late final TransformationController _transformationController;
  final ValueNotifier<double> _imageLodNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> _isPanningNotifier = ValueNotifier<bool>(false);
  late final AnimationController _zoomController;
  Matrix4Tween? _zoomTween;
  double? _zoomTargetScale;
  double _zoomDirection = 0;
  Offset _lastFocalPoint = Offset.zero;
  double _lastGestureScale = 1;
  int _gesturePointerCount = 0;
  bool _isScalingGesture = false;
  Size _viewportSize = Size.zero;
  Uint8List? _activeBytes;
  bool _isLoading = false;
  bool _isSaving = false;

  Future<void> _handleSave() async {
    final onSave = widget.onSave;
    if (onSave == null || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      await onSave();
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _transformationController = TransformationController()
      ..addListener(_onTransformChanged);
    _zoomController =
        AnimationController(vsync: this, duration: AppMotionDurations.quick)
          ..addListener(_handleZoomFrame)
          ..addStatusListener(_handleZoomStatus);
    _activeBytes = widget.bytes;
    if ((_activeBytes == null || _activeBytes!.isEmpty) &&
        widget.loader != null) {
      _isLoading = true;
      unawaited(_loadImage());
    }
  }

  Future<void> _loadImage() async {
    try {
      final loaded = await widget.loader!();
      if (mounted && loaded != null && loaded.isNotEmpty) {
        setState(() {
          _activeBytes = loaded;
        });
      }
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ImageLightboxDialog',
        operation: 'loadImage',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformChanged);
    _zoomController.removeStatusListener(_handleZoomStatus);
    _zoomController.dispose();
    _transformationController.dispose();
    _imageLodNotifier.dispose();
    _isPanningNotifier.dispose();
    super.dispose();
  }

  void _syncImageLod() {
    final lod = computeHysteresisImageLod(
      _currentScale,
      currentLod: _imageLodNotifier.value,
    );
    if (_imageLodNotifier.value != lod) {
      _imageLodNotifier.value = lod;
    }
  }

  void _handleZoomStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _syncImageLod();
    }
  }

  void _onTransformChanged() {
    if (_zoomController.isAnimating || _isScalingGesture) return;
    _syncImageLod();
  }

  // 此处只有二维等比缩放，Z 始终为 1。不能用 getMaxScaleOnAxis：
  // 缩至 1 以下时它仍返回 Z 轴的 1，下一次滚轮便会算错比例并跳位。
  double get _currentScale => _transformationController.value.entry(0, 0);

  Matrix4 _scaleAround(
    double targetScale,
    Offset anchor, {
    Offset? nextAnchor,
  }) {
    final scenePoint = _transformationController.toScene(anchor);
    final destination = nextAnchor ?? anchor;
    final scale = targetScale.clamp(_minScale, _maxScale);
    return Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(
      destination.dx - scenePoint.dx * scale,
      destination.dy - scenePoint.dy * scale,
      0,
    );
  }

  void _handleZoomFrame() {
    if (_zoomTween case final tween?) {
      _transformationController.value = tween.transform(
        AppMotionCurves.decelerate.transform(_zoomController.value),
      );
    }
  }

  void _animateTo(Matrix4 target) {
    if (AppMotion.shouldReduceMotion(context)) {
      _zoomController.stop();
      _zoomTween = null;
      _transformationController.value = target;
      return;
    }
    _zoomTween = Matrix4Tween(
      begin: _transformationController.value.clone(),
      end: target,
    );
    _zoomController.forward(from: 0);
  }

  void _stopZoom() {
    // 新手势从实际显示的位置接管，绝不让旧动画在下一帧写回旧平移量。
    final wasAnimating = _zoomController.isAnimating;
    _zoomController.stop();
    _zoomTween = null;
    _zoomTargetScale = null;
    _zoomDirection = 0;
    if (wasAnimating && !_isScalingGesture) {
      _syncImageLod();
    }
  }

  void _handlePointerSignal(PointerSignalEvent event, Size viewportSize) {
    if (event is PointerScrollEvent) {
      final dy = event.scrollDelta.dy;
      if (!dy.isFinite || dy == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        final multiplier = math.exp(-dy / 300).clamp(0.5, 2.0);
        final direction = dy < 0 ? 1.0 : -1.0;
        // 连续同向滚轮累加目标，不丢步；反向立即以当前画面为起点，
        // 避免用户已经缩小，画面却仍在追赶上一次放大的目标。
        final baseScale =
            _zoomController.isAnimating && _zoomDirection == direction
            ? _zoomTargetScale ?? _currentScale
            : _currentScale;
        final targetScale = (baseScale * multiplier).clamp(
          _minScale,
          _maxScale,
        );
        _zoomTargetScale = targetScale;
        _zoomDirection = direction;
        _animateTo(_scaleAround(targetScale, viewportSize.center(Offset.zero)));
      });
    } else if (event is PointerScaleEvent) {
      if (!event.scale.isFinite || event.scale <= 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        _stopZoom();
        _transformationController.value = _scaleAround(
          _currentScale * event.scale,
          event.localPosition,
        );
      });
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _isScalingGesture = true;
    _isPanningNotifier.value = true;
    _stopZoom();
    _lastFocalPoint = details.localFocalPoint;
    _lastGestureScale = 1;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (!details.scale.isFinite || details.scale <= 0) return;
    _stopZoom();
    // 手指数变化会改变质心，只重建基准，不把质心跳变误算成平移。
    if (_gesturePointerCount == details.pointerCount) {
      _transformationController.value = _scaleAround(
        _currentScale * details.scale / _lastGestureScale,
        _lastFocalPoint,
        nextAnchor: details.localFocalPoint,
      );
    }
    _lastFocalPoint = details.localFocalPoint;
    _lastGestureScale = details.scale;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _isScalingGesture = false;
    _isPanningNotifier.value = false;
    _syncImageLod();
  }

  void _zoomByKeyboard(double factor) {
    if (_viewportSize.isEmpty) return;
    final direction = factor >= 1.0 ? 1.0 : -1.0;
    final baseScale = _zoomController.isAnimating && _zoomDirection == direction
        ? _zoomTargetScale ?? _currentScale
        : _currentScale;
    final targetScale = (baseScale * factor).clamp(_minScale, _maxScale);
    _zoomTargetScale = targetScale;
    _zoomDirection = direction;
    _animateTo(_scaleAround(targetScale, _viewportSize.center(Offset.zero)));
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _zoomByKeyboard(1.25);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _zoomByKeyboard(1 / 1.25);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      _stopZoom();
      _animateTo(Matrix4.identity());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _handleDoubleTap(Size viewportSize) {
    _stopZoom();
    // 1 倍表示适应视口，并非原图像素 1:1；双击与滚轮共用中心锚点。
    _animateTo(
      (_currentScale - 1).abs() > 0.01
          ? Matrix4.identity()
          : _scaleAround(2, viewportSize.center(Offset.zero)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewportSize = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            _viewportSize = viewportSize;

            final isDesktop =
                !kIsWeb &&
                (defaultTargetPlatform == TargetPlatform.windows ||
                    defaultTargetPlatform == TargetPlatform.linux ||
                    defaultTargetPlatform == TargetPlatform.macOS);
            final rawDpr = MediaQuery.devicePixelRatioOf(context);
            final safePadding = MediaQuery.paddingOf(context);
            final effectiveDpr = isDesktop ? rawDpr : math.min(rawDpr, 2.0);
            final maxDecodeSide = isDesktop ? 4096 : 2048;

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. 全屏自由平移与滚轮纯缩放画板
                Positioned.fill(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _isPanningNotifier,
                    builder: (context, isPanning, child) => MouseRegion(
                      cursor: isPanning
                          ? SystemMouseCursors.grabbing
                          : SystemMouseCursors.grab,
                      child: child,
                    ),
                    child: Listener(
                      onPointerDown: (_) => _stopZoom(),
                      onPointerPanZoomStart: (_) => _stopZoom(),
                      onPointerSignal: (event) =>
                          _handlePointerSignal(event, viewportSize),
                      child: AppScaleGestureRegion(
                        onDoubleTap: () => _handleDoubleTap(viewportSize),
                        onScaleStart: _handleScaleStart,
                        onScaleUpdate: _handleScaleUpdate,
                        onScaleEnd: _handleScaleEnd,
                        // 手势与矩阵只有一个写入方；不叠加 InteractiveViewer 的
                        // 触控板平移和拖拽惯性。松手即停，图片解码层不逐帧重建。
                        child: ClipRect(
                          child: ValueListenableBuilder<Matrix4>(
                            valueListenable: _transformationController,
                            builder: (context, matrix, child) =>
                                Transform(transform: matrix, child: child),
                            child: RepaintBoundary(
                              child: Center(
                                child: ValueListenableBuilder<double>(
                                  valueListenable: _imageLodNotifier,
                                  builder: (context, lod, _) {
                                    final displayBytes =
                                        (_activeBytes != null &&
                                            _activeBytes!.isNotEmpty)
                                        ? _activeBytes
                                        : (widget.placeholderBytes != null &&
                                              widget
                                                  .placeholderBytes!
                                                  .isNotEmpty)
                                        ? widget.placeholderBytes
                                        : null;
                                    const brokenFallback = Center(
                                      child: Icon(
                                        Icons.broken_image_outlined,
                                        size: 48,
                                        color:
                                            AppChromeColors.onDarkOverlayMuted,
                                      ),
                                    );
                                    if (displayBytes == null) {
                                      if (_isLoading) {
                                        return const SizedBox(
                                          width: 100,
                                          height: 100,
                                        );
                                      }
                                      return brokenFallback;
                                    }

                                    int quantizeSide(double logicalExtent) {
                                      final rawPx =
                                          logicalExtent * effectiveDpr * lod;
                                      if (!rawPx.isFinite || rawPx <= 0) {
                                        return 128;
                                      }
                                      return ((rawPx / 128.0).ceil() * 128)
                                          .clamp(128, maxDecodeSide);
                                    }

                                    final isGif =
                                        displayBytes.length >= 6 &&
                                        displayBytes[0] == 0x47 &&
                                        displayBytes[1] == 0x49 &&
                                        displayBytes[2] == 0x46 &&
                                        displayBytes[3] == 0x38 &&
                                        (displayBytes[4] == 0x37 ||
                                            displayBytes[4] == 0x39) &&
                                        displayBytes[5] == 0x61;

                                    return AppBoundedImage(
                                      bytes: displayBytes,
                                      cacheWidth: isGif
                                          ? null
                                          : quantizeSide(viewportSize.width),
                                      cacheHeight: isGif
                                          ? null
                                          : quantizeSide(viewportSize.height),
                                      filterQuality: lod > 1.0
                                          ? FilterQuality.medium
                                          : FilterQuality.low,
                                      errorBuilder: (_, _, _) => brokenFallback,
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                if (_isLoading)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: Center(
                          child: AppMatrixDotLoader(
                            dotSize: 4.5,
                            gap: 3.5,
                            variant: AppMatrixDotVariant.orbit,
                            baseColor: AppChromeColors.overlayGuideLine,
                            activeColor: AppChromeColors.onDarkOverlayMuted,
                          ),
                        ),
                      ),
                    ),
                  ),

                // 2. 右上角操作区 (可选下载按钮 + 关闭按钮)
                Positioned(
                  top: 16 + safePadding.top,
                  right: 16 + safePadding.right,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onSave != null) ...[
                        AppAsyncIconButton(
                          icon: Icons.download_rounded,
                          tooltip:
                              context.maybeL10n?.lightboxDownloadTooltip ??
                              '保存图片',
                          size: 42,
                          iconSize: 22,
                          variant: AppIconButtonVariant.outlined,
                          backgroundColor: AppChromeColors.modalBarrier,
                          borderColor: AppChromeColors.overlaySubtleBorder,
                          iconColor: AppChromeColors.white,
                          isLoading: _isSaving,
                          onPressed: _isSaving ? null : _handleSave,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      AppIconButton(
                        icon: Icons.close_rounded,
                        tooltip:
                            context.maybeL10n?.lightboxCloseTooltip ?? '关闭大图展示',
                        size: 42,
                        iconSize: 26,
                        variant: AppIconButtonVariant.outlined,
                        backgroundColor: AppChromeColors.modalBarrier,
                        borderColor: AppChromeColors.overlaySubtleBorder,
                        iconColor: AppChromeColors.white,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
