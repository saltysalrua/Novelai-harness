import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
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
/// - 橡皮：反向画笔，在蒙版上打黑抵消先前笔迹；已提交描边在单次临时
///   PictureRecorder 中以 BlendMode.clear 光栅化为有界 ui.Image，常规画笔
///   逐帧零 saveLayer，仅实时橡皮拖拽时按橡皮包围盒局部 saveLayer 隔离。
///
/// 性能要点：已提交描边一次性光栅化为有界 ui.Image 缓存 (列表身份、源图尺寸或
/// 主题色变化才重建)，实时笔迹增量维护 ui.Path 与归一化包围盒，缩放/平移由
/// TransformationController + RepaintBoundary 驱动，每帧零 notifyListeners、零整树重建。

part 'inpaint/inpaint_canvas_controls.dart';
part 'inpaint/inpaint_canvas_painters.dart';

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
  static const int _maxCommittedMaskDim = 2048;

  // 顶部为浮动工具坞预留的高度 (工具坞 top:14 + 高度约 36 + 间隙)，
  // 保证初始 contain 居中的图片不会被工具坞遮挡
  static const double _dockTopReserve = 56.0;

  // 视口缩放/平移矩阵 (ValueNotifier 驱动 Transform，零整树 rebuild)
  final TransformationController _transformController =
      TransformationController();
  final BackdropKey _backdropKey = BackdropKey();
  final AppFloatingDockMotionController _blurMotionController =
      AppFloatingDockMotionController();
  AppFloatingDockMotionController? _parentBlurMotionController;
  bool _isMotionHoldActive = false;
  bool _suppressMotionPulse = false;
  final ValueNotifier<double> _imageLodNotifier = ValueNotifier<double>(1.0);
  // 1x 浏览态高水位解码尺寸缓存 (仅记录当前底图/候选结果，防止侧栏收展与拖拽分页来回降档重解码)
  final Map<String, ({int w, int h})> _baseDecodeSizeByImageId = {};

  // 交互模式与光标/显隐局部状态 (全用 ValueNotifier，高频交互零 setState)
  final ValueNotifier<bool> _isSpacePressedNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> _isPanModeNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isActivelyPanningNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> _maskVisibleNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<Offset?> _hoverCanvasPosNotifier = ValueNotifier<Offset?>(
    null,
  );
  final ValueNotifier<double?> _brushSliderPreviewNotifier =
      ValueNotifier<double?>(null);
  final ValueNotifier<double> _compareSplitNotifier = ValueNotifier<double>(
    0.5,
  );

  // 原始多指/鼠标状态机 (同时处理单指绘制、单点盖章、中/右键平移、双指捏合缩放平移、分屏拉帘拖拽)
  final Map<int, Offset> _activePointers = {};
  bool _isPinchZooming = false;
  Offset _lastPinchFocal = Offset.zero;
  double _lastPinchSpan = 1.0;
  bool _isViewportPanning = false;
  int? _panPointerId;
  Offset _lastPanPos = Offset.zero;
  int? _drawPointerId;
  bool _isDraggingCompareSplit = false;
  int? _compareSplitPointerId;

  // 最新画布几何缓存 (供键盘快捷键与指针事件读取)
  Size _canvasSize = Size.zero;
  Rect _imageRect = Rect.zero;
  double _topSafeInset = 0.0;
  double _bottomSafeInset = 0.0;
  int _srcW = 1024;
  int _srcH = 1024;
  int? _lastTrackedSrcW;
  int? _lastTrackedSrcH;
  bool _tickerEnabled = true;

  // 框选交互状态 (起点 + 增量模式，避免手柄/选区随拖拽坐标漂移)
  _RectDragMode _rectDragMode = _RectDragMode.none;
  final ValueNotifier<int> _activeHandleNotifier = ValueNotifier<int>(-1);
  final ValueNotifier<Rect?> _liveSelectionNotifier = ValueNotifier<Rect?>(
    null,
  ); // 拖拽中的实时选区 (归一化)
  Rect? _dragBaseRect; // 拖拽开始时的选区
  Offset? _dragStartNorm; // 拖拽起点的归一化坐标
  Offset? _handleDragStartGlobal; // 手柄缩放起点的全局坐标 (State 级缓存)

  // 画笔交互状态 (使用局部 notifier 驱动重绘，拖拽期间零整树 setState)
  final _LiveStrokeState _liveStroke = _LiveStrokeState();
  final ValueNotifier<int> _livePaintRevision = ValueNotifier<int>(0);
  // 蒙版本体层只监听笔迹/选区/显隐变化，与视口平移缩放彻底解耦：
  // 画布平移或缩放时直接复用 GPU 缓存图层，避免带橡皮擦笔迹时每帧触发 saveLayer。
  late final Listenable _maskLayerListenable = Listenable.merge([
    _livePaintRevision,
    _liveSelectionNotifier,
    _maskVisibleNotifier,
  ]);
  // 矩形选区描边层单独监听视口缩放以做 2px 反缩放描边，仅 2 个 drawRect 零 saveLayer
  late final Listenable _selectionBorderListenable = Listenable.merge([
    _liveSelectionNotifier,
    _maskVisibleNotifier,
    _transformController,
  ]);
  // 焦点模式视口空间上下文外延框监听集合 (与蒙版本体层解耦)
  late final Listenable _viewportOverlayListenable = Listenable.merge([
    _livePaintRevision,
    _liveSelectionNotifier,
    _maskVisibleNotifier,
    _transformController,
  ]);
  late final Listenable _cursorVisualListenable = Listenable.merge([
    _hoverCanvasPosNotifier,
    _brushSliderPreviewNotifier,
    _compareSplitNotifier,
    _transformController,
    _isSpacePressedNotifier,
    _isPanModeNotifier,
    _isActivelyPanningNotifier,
  ]);
  late final Listenable _compareOverlayListenable = Listenable.merge([
    _compareSplitNotifier,
    _transformController,
  ]);
  late final Listenable _cornerHandlesListenable = Listenable.merge([
    _liveSelectionNotifier,
    _activeHandleNotifier,
    _transformController,
    _maskVisibleNotifier,
    _isPanModeNotifier,
    _isSpacePressedNotifier,
  ]);
  late Listenable _overlayListenable;

  // 已提交描边的有界光栅 ui.Image 缓存 (消除带橡皮历史后的逐帧 saveLayer 与重放)
  ui.Image? _committedMaskImage;
  int _committedMaskRevision = 0;
  List<InpaintBrushStroke>? _committedCacheKey;
  int _committedCacheBufferW = 0;
  int _committedCacheBufferH = 0;
  Color? _committedCacheColor;

  @override
  void initState() {
    super.initState();
    _overlayListenable = Listenable.merge([
      widget.viewModel,
      widget.viewModel.inpaint,
      widget.viewModel.canvas,
    ]);
    _syncTrackedImageDims(resetOnChange: false);
    _transformController.addListener(_onTransformChanged);
    widget.viewModel.addListener(_onViewModelChanged);
    widget.viewModel.inpaint.addListener(_onViewModelChanged);
    widget.viewModel.canvas.addListener(_onViewModelChanged);
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final nextParentController = AppFloatingDockBlurScope.maybeControllerOf(
      context,
    );
    if (!identical(_parentBlurMotionController, nextParentController)) {
      if (_isMotionHoldActive) {
        _parentBlurMotionController?.endMotion();
        nextParentController?.beginMotion();
      }
      _parentBlurMotionController = nextParentController;
    }
  }

  @override
  void didUpdateWidget(covariant InpaintRepairCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.removeListener(_onViewModelChanged);
      oldWidget.viewModel.inpaint.removeListener(_onViewModelChanged);
      oldWidget.viewModel.canvas.removeListener(_onViewModelChanged);
      widget.viewModel.addListener(_onViewModelChanged);
      widget.viewModel.inpaint.addListener(_onViewModelChanged);
      widget.viewModel.canvas.addListener(_onViewModelChanged);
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
    if (_isMotionHoldActive) {
      _isMotionHoldActive = false;
      _blurMotionController.endMotion();
      _parentBlurMotionController?.endMotion();
    }
    _parentBlurMotionController = null;
    _blurMotionController.dispose();
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    widget.viewModel.removeListener(_onViewModelChanged);
    widget.viewModel.inpaint.removeListener(_onViewModelChanged);
    widget.viewModel.canvas.removeListener(_onViewModelChanged);
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    _imageLodNotifier.dispose();
    _isSpacePressedNotifier.dispose();
    _isPanModeNotifier.dispose();
    _isActivelyPanningNotifier.dispose();
    _maskVisibleNotifier.dispose();
    _hoverCanvasPosNotifier.dispose();
    _brushSliderPreviewNotifier.dispose();
    _compareSplitNotifier.dispose();
    _activeHandleNotifier.dispose();
    _liveSelectionNotifier.dispose();
    _livePaintRevision.dispose();
    _disposeCommittedMaskImage();
    _baseDecodeSizeByImageId.clear();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 视口矩阵与缩放/平移控制
  // ---------------------------------------------------------------------------

  double get _currentScale {
    final s = _transformController.value.entry(0, 0);
    return (s.isFinite && s > 0) ? s : 1.0;
  }

  void _syncCanvasMotionHold() {
    final active =
        _isViewportPanning ||
        _isPinchZooming ||
        _isDraggingCompareSplit ||
        _drawPointerId != null;
    if (active == _isMotionHoldActive) return;
    _isMotionHoldActive = active;
    if (active) {
      _blurMotionController.beginMotion();
      _parentBlurMotionController?.beginMotion();
    } else {
      _blurMotionController.endMotion();
      _parentBlurMotionController?.endMotion();
    }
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

  void _resetTransformWithoutMotionPulse() {
    _suppressMotionPulse = true;
    try {
      _transformController.value = Matrix4.identity();
    } finally {
      _suppressMotionPulse = false;
    }
  }

  void _onTransformChanged() {
    if (!_suppressMotionPulse) {
      _blurMotionController.pulseMotion();
      _parentBlurMotionController?.pulseMotion();
    }
    if (_isPinchZooming) return;
    _syncImageLod();
  }

  void _onViewModelChanged() {
    if (!mounted) return;
    _syncTrackedImageDims(resetOnChange: true);
  }

  void _syncTrackedImageDims({required bool resetOnChange}) {
    final image = widget.viewModel.inpaint.sourceImage;
    if (image == null) {
      _lastTrackedSrcW = null;
      _lastTrackedSrcH = null;
      if (resetOnChange && _transformController.value != Matrix4.identity()) {
        _resetTransformWithoutMotionPulse();
      }
      return;
    }
    final w = image.params.width > 0 ? image.params.width : 1024;
    final h = image.params.height > 0 ? image.params.height : 1024;
    final dimsChanged =
        _lastTrackedSrcW != null &&
        (_lastTrackedSrcW != w || _lastTrackedSrcH != h);
    _lastTrackedSrcW = w;
    _lastTrackedSrcH = h;
    if (resetOnChange &&
        dimsChanged &&
        _transformController.value != Matrix4.identity()) {
      _resetTransformWithoutMotionPulse();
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
        ? (_topSafeInset + _dockTopReserve)
        : _dockTopReserve;
    final bottomBound = widget.compact
        ? math.max(
            topBound + 40.0,
            canvasSize.height - (_bottomSafeInset + 76.0),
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
    final scenePoint = _transformController.toScene(anchor);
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
    if (_canvasSize.isEmpty || _imageRect.isEmpty) return;
    final topReserve = widget.compact
        ? (_topSafeInset + _dockTopReserve)
        : _dockTopReserve;
    final bottomReserve = widget.compact ? (_bottomSafeInset + 76.0) : 0.0;
    final anchor = Offset(
      _canvasSize.width / 2,
      topReserve +
          math.max(0.0, _canvasSize.height - topReserve - bottomReserve) / 2,
    );
    _transformController.value = _scaleAround(
      _currentScale * factor,
      anchor,
      canvasSize: _canvasSize,
      imageRect: _imageRect,
    );
  }

  void _resetViewport() {
    _transformController.value = Matrix4.identity();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (_canvasSize.isEmpty || _imageRect.isEmpty) return;
    if (event is PointerScrollEvent) {
      final dy = event.scrollDelta.dy;
      if (!dy.isFinite || dy == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        final factor = math.exp(-dy / 460).clamp(0.65, 1.55);
        _transformController.value = _scaleAround(
          _currentScale * factor,
          event.localPosition,
          canvasSize: _canvasSize,
          imageRect: _imageRect,
        );
      });
    } else if (event is PointerScaleEvent) {
      if (!event.scale.isFinite || event.scale <= 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        _transformController.value = _scaleAround(
          _currentScale * event.scale,
          event.localPosition,
          canvasSize: _canvasSize,
          imageRect: _imageRect,
        );
      });
    }
  }

  // ---------------------------------------------------------------------------
  // 键盘快捷键 (非文本输入态且修复画板激活时生效)
  // ---------------------------------------------------------------------------

  bool _isCanvasActiveForKeys() {
    if (!mounted || !_tickerEnabled) return false;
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
      if (_isSpacePressedNotifier.value) {
        _isSpacePressedNotifier.value = false;
      }
      return false;
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyUpEvent) {
        if (_isSpacePressedNotifier.value) {
          _isSpacePressedNotifier.value = false;
          return true;
        }
        return false;
      }
      if (isEditingTextFocus()) return false;
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        if (!_isSpacePressedNotifier.value) {
          _isSpacePressedNotifier.value = true;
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
      _isPanModeNotifier.value = !_isPanModeNotifier.value;
      return true;
    }
    if (key == LogicalKeyboardKey.keyR) {
      _isPanModeNotifier.value = false;
      vm.inpaint.setTool(InpaintTool.rect);
      return true;
    }
    if (key == LogicalKeyboardKey.keyB) {
      _isPanModeNotifier.value = false;
      vm.inpaint.setTool(InpaintTool.brush);
      return true;
    }
    if (key == LogicalKeyboardKey.keyE) {
      _isPanModeNotifier.value = false;
      vm.inpaint.setTool(InpaintTool.eraser);
      return true;
    }
    if (key == LogicalKeyboardKey.keyV) {
      _maskVisibleNotifier.value = !_maskVisibleNotifier.value;
      return true;
    }

    return false;
  }

  // ---------------------------------------------------------------------------
  // 几何换算
  // ---------------------------------------------------------------------------

  Rect _imageRectOf(Size canvas, int srcW, int srcH) {
    if (widget.compact) {
      final topReserve = _topSafeInset + 56.0;
      final bottomReserve = _bottomSafeInset + 76.0;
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
  // 生效选区与已提交描边 ui.Image 缓存
  // ---------------------------------------------------------------------------

  void _disposeCommittedMaskImage({bool defer = false}) {
    final oldImage = _committedMaskImage;
    if (oldImage != null) {
      _committedMaskImage = null;
      _committedMaskRevision++;
      if (defer) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          oldImage.dispose();
        });
      } else {
        oldImage.dispose();
      }
    }
    _committedCacheKey = null;
    _committedCacheBufferW = 0;
    _committedCacheBufferH = 0;
    _committedCacheColor = null;
  }

  static ({int width, int height}) _resolveCommittedMaskBufferSize(
    int srcW,
    int srcH,
  ) {
    final safeW = math.max(1, srcW);
    final safeH = math.max(1, srcH);
    final longEdge = math.max(safeW, safeH);
    if (longEdge <= _maxCommittedMaskDim) {
      return (width: safeW, height: safeH);
    }
    final scale = _maxCommittedMaskDim / longEdge;
    return (
      width: math.max(1, (safeW * scale).round()),
      height: math.max(1, (safeH * scale).round()),
    );
  }

  Rect? _currentDisplaySelNorm(InpaintParams inpaint, InpaintTool tool) {
    if (tool != InpaintTool.rect) return null;
    if (inpaint.hasEffectiveBrushMask && _liveSelectionNotifier.value == null) {
      return null;
    }
    return _liveSelectionNotifier.value ?? inpaint.selectionRect;
  }

  /// 生效选区的实时值：画笔拖拽中与已有有效画笔蒙版取并集，避免画第二笔时
  /// 外延裁剪框跳动；橡皮只做减法不改变修复区，拖拽中沿用已提交的生效选区。
  Rect? _liveEffectiveSelNorm(InpaintParams inpaint) {
    final tool = widget.viewModel.inpaint.tool;
    final existing = inpaint.hasEffectiveBrushMask
        ? inpaint.effectiveSelectionRect
        : (_liveSelectionNotifier.value ?? inpaint.selectionRect);

    if (tool == InpaintTool.brush) {
      final liveBbox = _liveStroke.expandedNormBounds(inpaint.brushRadius);
      if (liveBbox != null) {
        if (existing != null && inpaint.hasEffectiveBrushMask) {
          return existing.expandToInclude(liveBbox);
        }
        return liveBbox;
      }
    }
    return existing;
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

  /// 把已提交描边光栅化为有界 ui.Image (仅在描边列表身份、缓冲尺寸或主题色变化时重建)
  ui.Image? _buildCommittedMaskImage(
    List<InpaintBrushStroke> strokes, {
    required int srcW,
    required int srcH,
    required Color maskColor,
  }) {
    final bufferSize = _resolveCommittedMaskBufferSize(srcW, srcH);
    if (strokes.isEmpty) {
      if (_committedMaskImage != null) {
        _committedMaskImage?.dispose();
        _committedMaskImage = null;
        _committedMaskRevision++;
      }
      _committedCacheKey = strokes;
      _committedCacheBufferW = bufferSize.width;
      _committedCacheBufferH = bufferSize.height;
      _committedCacheColor = maskColor;
      return null;
    }
    if (identical(strokes, _committedCacheKey) &&
        _committedCacheBufferW == bufferSize.width &&
        _committedCacheBufferH == bufferSize.height &&
        _committedCacheColor == maskColor &&
        _committedMaskImage != null) {
      return _committedMaskImage;
    }

    _committedMaskImage?.dispose();
    _committedMaskImage = null;
    final recorder = ui.PictureRecorder();
    final bufferRect = Rect.fromLTWH(
      0,
      0,
      bufferSize.width.toDouble(),
      bufferSize.height.toDouble(),
    );
    final canvas = ui.Canvas(recorder, bufferRect);

    final shortSide = math.min(bufferRect.width, bufferRect.height);
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      _paintStrokeOn(
        canvas,
        stroke.points,
        stroke.radius * shortSide,
        bufferRect,
        isEraser: stroke.isEraser,
        maskColor: maskColor,
      );
    }

    final picture = recorder.endRecording();
    try {
      _committedMaskImage = picture.toImageSync(
        bufferSize.width,
        bufferSize.height,
      );
    } finally {
      picture.dispose();
    }
    _committedMaskRevision++;
    _committedCacheKey = strokes;
    _committedCacheBufferW = bufferSize.width;
    _committedCacheBufferH = bufferSize.height;
    _committedCacheColor = maskColor;
    return _committedMaskImage;
  }

  @override
  Widget build(BuildContext context) => _buildOverlayBody(context);
}
