import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart'
    show ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_bottom_controls_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_compact_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_cost_badge.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_result_review_pill.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_tool_dock.dart';

/// 修复画板：以当前修复底图为中心的独立画布
///
/// 替代修复页签下的一般图像瀑布流——支持自由缩放与漫游平移、
/// 选区/画笔与源图像素严格对齐。支持四种交互：
/// - 漫游：滚轮/双指以焦点缩放；中键/右键/空格+左键/抓手模式/双指拖拽平移
/// - 框选：空白处拖出新选区 / 选区内拖动移动 / 四角手柄缩放
/// - 画笔：自由绘制蒙版描边 (提交为归一化轨迹，单击盖章一个圆点，支持实时笔刷圆环预览)
/// - 橡皮：反向画笔，在蒙版上打黑抵消先前笔迹；覆盖层渲染上用
///   saveLayer 隔离 + BlendMode.clear 让橡皮真正"打穿"粉笔迹
///
/// 性能要点：已提交描边一次性录制为 ui.Picture 缓存 (列表身份变化才
/// 重录)，缩放/平移由 TransformationController + RepaintBoundary 驱动，
/// 每帧零 notifyListeners、零整树重建。

part 'inpaint/inpaint_canvas_controls.dart';
part 'inpaint/inpaint_canvas_painters.dart';
part 'inpaint/inpaint_canvas_state_holders.dart';

part 'inpaint/inpaint_canvas_gestures.dart';
part 'inpaint/inpaint_canvas_layout.dart';

class InpaintRepairCanvas extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;
  final VoidCallback? onExit;
  final bool paramsExpanded;
  final VoidCallback? onToggleParams;

  const InpaintRepairCanvas({
    super.key,
    required this.viewModel,
    this.compact = false,
    this.onExit,
    this.paramsExpanded = false,
    this.onToggleParams,
  });

  @override
  State<InpaintRepairCanvas> createState() => _InpaintRepairCanvasState();
}

class _InpaintRepairCanvasState extends State<InpaintRepairCanvas> {
  static const double _minZoom = 0.5;
  static const double _maxZoom = 12.0;
  static const double _minBrushRadius = 0.003;
  static const double _maxBrushRadius = 0.25;

  // 顶部为浮动工具坞预留的高度 (工具坞 top:14 + 高度约 36 + 间隙)，
  // 保证初始 contain 居中的图片不会被工具坞遮挡
  static const double _dockTopReserve = 56.0;

  // 聚焦内部状态持有者 (由本 State 统一拥有并在 dispose 中释放)
  final _InpaintViewportState _viewport = _InpaintViewportState();
  final _InpaintPointerState _pointer = _InpaintPointerState();
  final _InpaintMaskRenderState _maskRender = _InpaintMaskRenderState();

  // 蒙版本体层只监听笔迹/选区/显隐变化，与视口平移缩放彻底解耦：
  // 画布平移或缩放时直接复用 GPU 缓存图层，避免带橡皮擦笔迹时每帧触发 saveLayer。
  late final Listenable _maskLayerListenable = Listenable.merge([
    _pointer.livePaintRevision,
    _pointer.liveSelectionNotifier,
    _pointer.maskVisibleNotifier,
  ]);
  // 矩形选区描边层单独监听视口缩放以做 2px 反缩放描边，仅 2 个 drawRect 零 saveLayer
  late final Listenable _selectionBorderListenable = Listenable.merge([
    _pointer.liveSelectionNotifier,
    _pointer.maskVisibleNotifier,
    _viewport.transformController,
  ]);
  // 焦点模式视口空间上下文外延框监听集合 (与蒙版本体层解耦)
  late final Listenable _viewportOverlayListenable = Listenable.merge([
    _pointer.livePaintRevision,
    _pointer.liveSelectionNotifier,
    _pointer.maskVisibleNotifier,
    _viewport.transformController,
  ]);
  late final Listenable _cursorVisualListenable = Listenable.merge([
    _pointer.hoverCanvasPosNotifier,
    _pointer.brushSliderPreviewNotifier,
    _pointer.compareSplitNotifier,
    _viewport.transformController,
    _pointer.isSpacePressedNotifier,
    _pointer.isPanModeNotifier,
    _pointer.isActivelyPanningNotifier,
  ]);
  late final Listenable _compareOverlayListenable = Listenable.merge([
    _pointer.compareSplitNotifier,
    _viewport.transformController,
  ]);
  late final Listenable _cornerHandlesListenable = Listenable.merge([
    _pointer.liveSelectionNotifier,
    _pointer.activeHandleNotifier,
    _viewport.transformController,
    _pointer.maskVisibleNotifier,
    _pointer.isPanModeNotifier,
    _pointer.isSpacePressedNotifier,
  ]);
  late Listenable _overlayListenable;

  @override
  void initState() {
    super.initState();
    _overlayListenable = Listenable.merge([
      widget.viewModel,
      widget.viewModel.inpaint,
      widget.viewModel.canvas,
    ]);
    _syncTrackedImageDims(resetOnChange: false);
    _viewport.transformController.addListener(_onTransformChanged);
    widget.viewModel.addListener(_onViewModelChanged);
    widget.viewModel.inpaint.addListener(_onViewModelChanged);
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _viewport.tickerEnabled = TickerMode.valuesOf(context).enabled;
    _viewport.syncParentBlurController(
      AppFloatingDockBlurScope.maybeControllerOf(context),
    );
  }

  @override
  void didUpdateWidget(covariant InpaintRepairCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.removeListener(_onViewModelChanged);
      oldWidget.viewModel.inpaint.removeListener(_onViewModelChanged);
      widget.viewModel.addListener(_onViewModelChanged);
      widget.viewModel.inpaint.addListener(_onViewModelChanged);
      _overlayListenable = Listenable.merge([
        widget.viewModel,
        widget.viewModel.inpaint,
        widget.viewModel.canvas,
      ]);
      _syncTrackedImageDims(resetOnChange: true);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    widget.viewModel.removeListener(_onViewModelChanged);
    widget.viewModel.inpaint.removeListener(_onViewModelChanged);
    _viewport.transformController.removeListener(_onTransformChanged);
    _viewport.dispose();
    _pointer.dispose();
    _maskRender.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 视口矩阵与缩放/平移控制
  // ---------------------------------------------------------------------------

  double get _currentScale => _viewport.currentScale;

  void _syncCanvasMotionHold() =>
      _viewport.syncMotionHold(_pointer.isAnyMotionActive);

  void _syncImageLod() => _viewport.syncImageLod();

  void _onTransformChanged() {
    _viewport.pulseMotionIfAllowed();
    if (_pointer.isPinchZooming) return;
    _syncImageLod();
  }

  void _onViewModelChanged() {
    if (!mounted) return;
    _syncTrackedImageDims(resetOnChange: true);
  }

  void _syncTrackedImageDims({required bool resetOnChange}) {
    final image = widget.viewModel.inpaint.sourceImage;
    if (image == null) {
      _viewport.lastTrackedSrcW = null;
      _viewport.lastTrackedSrcH = null;
      if (resetOnChange &&
          _viewport.transformController.value != Matrix4.identity()) {
        _viewport.resetTransformWithoutMotionPulse();
      }
      return;
    }
    final w = image.params.width > 0 ? image.params.width : 1024;
    final h = image.params.height > 0 ? image.params.height : 1024;
    final dimsChanged =
        _viewport.lastTrackedSrcW != null &&
        (_viewport.lastTrackedSrcW != w || _viewport.lastTrackedSrcH != h);
    _viewport.lastTrackedSrcW = w;
    _viewport.lastTrackedSrcH = h;
    if (resetOnChange &&
        dimsChanged &&
        _viewport.transformController.value != Matrix4.identity()) {
      _viewport.resetTransformWithoutMotionPulse();
    }
  }

  Matrix4 _clampTransform(Matrix4 matrix, Size canvasSize, Rect imageRect) {
    if (canvasSize.isEmpty || imageRect.isEmpty) return matrix;
    final scaled = MatrixUtils.transformRect(matrix, imageRect);
    final marginX = math.min(80.0, scaled.width * 0.5);
    final marginY = math.min(80.0, scaled.height * 0.5);
    var tx = matrix.storage[12];
    var ty = matrix.storage[13];

    if (scaled.right < marginX) {
      tx += marginX - scaled.right;
    } else if (scaled.left > canvasSize.width - marginX) {
      tx -= scaled.left - (canvasSize.width - marginX);
    }

    final topBound = widget.compact
        ? (_viewport.topSafeInset + _dockTopReserve)
        : _dockTopReserve;
    final bottomBound = widget.compact
        ? math.max(
            topBound + 40.0,
            canvasSize.height - (_viewport.bottomSafeInset + 76.0),
          )
        : canvasSize.height;
    if (scaled.bottom < topBound + marginY) {
      ty += (topBound + marginY) - scaled.bottom;
    } else if (scaled.top > bottomBound - marginY) {
      ty -= scaled.top - (bottomBound - marginY);
    }

    if (tx == matrix.storage[12] && ty == matrix.storage[13]) {
      return matrix;
    }
    return Matrix4.copy(matrix)
      ..storage[12] = tx
      ..storage[13] = ty;
  }

  Matrix4 _scaleAround(
    double targetScale,
    Offset anchor, {
    Offset? nextAnchor,
    required Size canvasSize,
    required Rect imageRect,
  }) {
    final scale = targetScale.clamp(_minZoom, _maxZoom);
    final scenePoint = _viewport.transformController.toScene(anchor);
    final destination = nextAnchor ?? anchor;
    final matrix = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(
        destination.dx - scenePoint.dx * scale,
        destination.dy - scenePoint.dy * scale,
        0,
      );
    return _clampTransform(matrix, canvasSize, imageRect);
  }

  void _zoomBy(double factor) {
    if (_viewport.canvasSize.isEmpty || _viewport.imageRect.isEmpty) return;
    final topReserve = widget.compact
        ? (_viewport.topSafeInset + _dockTopReserve)
        : _dockTopReserve;
    final bottomReserve = widget.compact
        ? (_viewport.bottomSafeInset + 76.0)
        : 0.0;
    final anchor = Offset(
      _viewport.canvasSize.width / 2,
      topReserve +
          math.max(
                0.0,
                _viewport.canvasSize.height - topReserve - bottomReserve,
              ) /
              2,
    );
    _viewport.transformController.value = _scaleAround(
      _currentScale * factor,
      anchor,
      canvasSize: _viewport.canvasSize,
      imageRect: _viewport.imageRect,
    );
  }

  void _resetViewport() {
    _viewport.transformController.value = Matrix4.identity();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (_viewport.canvasSize.isEmpty || _viewport.imageRect.isEmpty) return;
    if (event is PointerScrollEvent) {
      final dy = event.scrollDelta.dy;
      if (!dy.isFinite || dy == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        final factor = math.exp(-dy / 460).clamp(0.65, 1.55);
        _viewport.transformController.value = _scaleAround(
          _currentScale * factor,
          event.localPosition,
          canvasSize: _viewport.canvasSize,
          imageRect: _viewport.imageRect,
        );
      });
    } else if (event is PointerScaleEvent) {
      if (!event.scale.isFinite || event.scale <= 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        _viewport.transformController.value = _scaleAround(
          _currentScale * event.scale,
          event.localPosition,
          canvasSize: _viewport.canvasSize,
          imageRect: _viewport.imageRect,
        );
      });
    }
  }

  // ---------------------------------------------------------------------------
  // 键盘快捷键 (非文本输入态且修复画板激活时生效)
  // ---------------------------------------------------------------------------

  bool _isCanvasActiveForKeys() {
    if (!mounted || !_viewport.tickerEnabled) return false;
    final vm = widget.viewModel;
    if (vm.layout.activeSidebarTab != StudioSidebarTab.inpaint) return false;
    if (vm.board.isAnnotatingImage ||
        vm.workbench.isEditingCharacterPositions ||
        vm.canvas.isEditingWatermarkPosition) {
      return false;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    return true;
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (!_isCanvasActiveForKeys()) {
      if (_pointer.isSpacePressedNotifier.value) {
        _pointer.isSpacePressedNotifier.value = false;
      }
      return false;
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyUpEvent) {
        if (_pointer.isSpacePressedNotifier.value) {
          _pointer.isSpacePressedNotifier.value = false;
          return true;
        }
        return false;
      }
      if (isEditingTextFocus()) return false;
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        if (!_pointer.isSpacePressedNotifier.value) {
          _pointer.isSpacePressedNotifier.value = true;
        }
        return true;
      }
      return false;
    }

    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (isEditingTextFocus()) return false;

    final vm = widget.viewModel;
    final isAiEdit = vm.inpaint.params.mode == InpaintMode.aiEdit;
    final isExecuting =
        vm.inpaint.isExecutingInpaint || vm.inpaint.isExecutingAiEdit;
    final isCtrlOrCmd =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final key = event.logicalKey;

    // Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y 撤销重做蒙版
    if (isCtrlOrCmd && !isAlt && !isAiEdit && !isExecuting) {
      if (key == LogicalKeyboardKey.keyZ) {
        if (isShift) {
          vm.inpaint.redoMask();
        } else {
          vm.inpaint.undoMask();
        }
        return true;
      }
      if (key == LogicalKeyboardKey.keyY && !isShift) {
        vm.inpaint.redoMask();
        return true;
      }
    }

    if (isCtrlOrCmd || isAlt) return false;

    // [ / ] 调整笔刷半径 (允许长按连续微调)
    if (!isAiEdit && !isExecuting) {
      if (key == LogicalKeyboardKey.bracketLeft) {
        final cur = vm.inpaint.params.brushRadius;
        vm.inpaint.setBrushRadius(math.min(cur - 0.002, cur * 0.85));
        return true;
      }
      if (key == LogicalKeyboardKey.bracketRight) {
        final cur = vm.inpaint.params.brushRadius;
        vm.inpaint.setBrushRadius(math.max(cur + 0.002, cur * 1.18));
        return true;
      }
    }

    if (event is! KeyDownEvent) return false;

    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      _resetViewport();
      return true;
    }
    if (!isExecuting && vm.inpaint.isReviewingResult) {
      if (key == LogicalKeyboardKey.keyC) {
        vm.inpaint.setCompareViewMode(
          vm.inpaint.compareViewMode == InpaintCompareViewMode.split
              ? InpaintCompareViewMode.result
              : InpaintCompareViewMode.split,
        );
        return true;
      }
      if (vm.inpaint.resultCount > 1 && key == LogicalKeyboardKey.arrowLeft) {
        vm.inpaint.selectPreviousResult();
        return true;
      }
      if (vm.inpaint.resultCount > 1 && key == LogicalKeyboardKey.arrowRight) {
        vm.inpaint.selectNextResult();
        return true;
      }
    }
    if (isAiEdit || isExecuting) return false;

    if (key == LogicalKeyboardKey.keyH) {
      _pointer.isPanModeNotifier.value = !_pointer.isPanModeNotifier.value;
      return true;
    }
    if (key == LogicalKeyboardKey.keyR) {
      _pointer.isPanModeNotifier.value = false;
      vm.inpaint.setTool(InpaintTool.rect);
      return true;
    }
    if (key == LogicalKeyboardKey.keyB) {
      _pointer.isPanModeNotifier.value = false;
      vm.inpaint.setTool(InpaintTool.brush);
      return true;
    }
    if (key == LogicalKeyboardKey.keyE) {
      _pointer.isPanModeNotifier.value = false;
      vm.inpaint.setTool(InpaintTool.eraser);
      return true;
    }
    if (key == LogicalKeyboardKey.keyV) {
      _pointer.maskVisibleNotifier.value = !_pointer.maskVisibleNotifier.value;
      return true;
    }

    return false;
  }

  // ---------------------------------------------------------------------------
  // 几何换算
  // ---------------------------------------------------------------------------

  Rect _imageRectOf(Size canvas, int srcW, int srcH) {
    if (widget.compact) {
      final topReserve = _viewport.topSafeInset + 56.0;
      final bottomReserve = _viewport.bottomSafeInset + 76.0;
      const sidePad = 10.0;
      final availW = math.max(0.0, canvas.width - sidePad * 2);
      final availH = math.max(0.0, canvas.height - topReserve - bottomReserve);
      final fitScale = math.min(availW / srcW, availH / srcH);
      final w = srcW * fitScale;
      final h = srcH * fitScale;
      return Rect.fromLTWH(
        sidePad + (availW - w) / 2,
        topReserve + (availH - h) / 2,
        w,
        h,
      );
    }
    final availH = math.max(0.0, canvas.height - _dockTopReserve);
    final fitScale = math.min(canvas.width / srcW, availH / srcH);
    final w = srcW * fitScale;
    final h = srcH * fitScale;
    return Rect.fromLTWH(
      (canvas.width - w) / 2,
      _dockTopReserve + (availH - h) / 2,
      w,
      h,
    );
  }

  Offset _sceneToNormalized(Offset scenePoint, Rect imageRect) => Offset(
    ((scenePoint.dx - imageRect.left) / imageRect.width).clamp(0.0, 1.0),
    ((scenePoint.dy - imageRect.top) / imageRect.height).clamp(0.0, 1.0),
  );

  Rect _normRectInside(Rect r) => Rect.fromLTRB(
    r.left.clamp(0.0, 1.0),
    r.top.clamp(0.0, 1.0),
    r.right.clamp(0.0, 1.0),
    r.bottom.clamp(0.0, 1.0),
  );

  // ---------------------------------------------------------------------------
  // 生效选区与已提交描边 Picture 缓存
  // ---------------------------------------------------------------------------

  Rect? _currentDisplaySelNorm(InpaintParams inpaint, InpaintTool tool) {
    if (tool != InpaintTool.rect) return null;
    if (inpaint.hasEffectiveBrushMask &&
        _pointer.liveSelectionNotifier.value == null) {
      return null;
    }
    return _pointer.liveSelectionNotifier.value ?? inpaint.selectionRect;
  }

  /// 生效选区的实时值：画笔拖拽中与已有有效画笔蒙版取并集，避免画第二笔时
  /// 外延裁剪框跳动；橡皮只做减法不改变修复区，拖拽中沿用已提交的生效选区。
  Rect? _liveEffectiveSelNorm(InpaintParams inpaint) {
    final tool = widget.viewModel.inpaint.tool;
    final existing = inpaint.hasEffectiveBrushMask
        ? inpaint.effectiveSelectionRect
        : (_pointer.liveSelectionNotifier.value ?? inpaint.selectionRect);

    if (tool == InpaintTool.brush && _pointer.liveStrokePoints.isNotEmpty) {
      final liveBbox = _strokeBboxNorm(
        _pointer.liveStrokePoints,
        inpaint.brushRadius,
      );
      if (existing != null && inpaint.hasEffectiveBrushMask) {
        return existing.expandToInclude(liveBbox);
      }
      return liveBbox;
    }
    return existing;
  }

  Rect _strokeBboxNorm(List<Offset> points, double radius) {
    var l = points.first.dx;
    var t = points.first.dy;
    var r = l;
    var b = t;
    for (final p in points.skip(1)) {
      l = math.min(l, p.dx);
      t = math.min(t, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(
      (l - radius).clamp(0.0, 1.0),
      (t - radius).clamp(0.0, 1.0),
      (r + radius).clamp(0.0, 1.0),
      (b + radius).clamp(0.0, 1.0),
    );
  }

  /// 焦点模式外延裁剪框的归一化矩形 (拖拽中实时跟随，常规模式返回 null)
  Rect? _liveContextCropNorm(Rect? selNormLive, int srcW, int srcH) {
    if (widget.viewModel.inpaint.params.mode != InpaintMode.focus) return null;
    if (selNormLive == null) return null;
    final geometry = widget.viewModel.inpaint.resolveGeometry(
      sourceWidth: srcW,
      sourceHeight: srcH,
      selectionRect: Rect.fromLTWH(
        selNormLive.left * srcW,
        selNormLive.top * srcH,
        selNormLive.width * srcW,
        selNormLive.height * srcH,
      ),
      contextPadding: widget.viewModel.inpaint.params.contextPadding,
    );
    return Rect.fromLTWH(
      geometry.contextCrop.left / srcW,
      geometry.contextCrop.top / srcH,
      geometry.contextCrop.width / srcW,
      geometry.contextCrop.height / srcH,
    );
  }

  /// 把已提交描边录制为 Picture (仅在描边列表身份、画布尺寸或主题色变化时重录)
  ui.Picture? _buildCommittedPicture(
    List<InpaintBrushStroke> strokes,
    Rect imageRect, {
    required Color maskColor,
  }) {
    return _maskRender.buildCommittedPicture(
      strokes,
      imageRect,
      maskColor: maskColor,
      paintStroke: _paintStrokeOn,
    );
  }

  @override
  Widget build(BuildContext context) => _buildOverlayBody(context);
}
