import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/focus_utils.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_scale_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/board_dot_grid_painter.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/developer/developer_board_toolbar.dart';
import 'package:novelai_harness/ui/developer/generated_story_registry.g.dart';

/// 开发者组件与真实业务 UI 自由画板引擎（消费 `@DevStory` 自动生成注册表）。
///
/// - 零手工注册节点：新增故事只需在 `lib/ui/developer/stories/` 声明 `@DevStory` 并运行 `dart run tool/gen_dev_stories.dart`；
/// - 空白区域拖拽、中键/右键、按住空格或切换漫游模式均可平滑平移；
/// - 滚轮/双指以光标或质心为不动点精准缩放；
/// - 支持按架构层级分类筛选、顶部飞镜跳转与一键触发全部动画。
class DeveloperShowcaseBoardPage extends StatefulWidget {
  final Future<void> Function()? onCloseWindow;

  const DeveloperShowcaseBoardPage({super.key, this.onCloseWindow});

  static Future<void> show(
    BuildContext context, {
    Future<void> Function()? onCloseWindow,
  }) {
    return showAppModalPage<void>(
      context: context,
      builder: (_) => DeveloperShowcaseBoardPage(onCloseWindow: onCloseWindow),
    );
  }

  @override
  State<DeveloperShowcaseBoardPage> createState() =>
      _DeveloperShowcaseBoardPageState();
}

class _DeveloperShowcaseBoardPageState extends State<DeveloperShowcaseBoardPage>
    with SingleTickerProviderStateMixin {
  static const double _colGap = 456.0;
  static const int _columnsPerRow = 4;
  static const double _rowVerticalGap = 56.0;
  static const double _boardEdgeMargin = 40.0;
  static const double _boardOuterPadding = 600.0;
  static const double _topChromeSafeInset = 84.0;
  static const double _bottomChromeSafeInset = 88.0;

  static const List<DevStoryEntry> _allStories = kGeneratedDevStories;
  static final Map<String, DevStoryEntry> _storyById = <String, DevStoryEntry>{
    for (final story in _allStories) story.id: story,
  };

  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _cameraAnimController = AnimationController(
    vsync: this,
    duration: AppMotionDurations.medium,
  );
  Animation<Matrix4>? _cameraAnimation;

  final ValueNotifier<bool> _isSpacePressedNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<bool> _isPanActiveNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _isBoardDraggingNotifier = ValueNotifier<bool>(
    false,
  );
  late final Listenable _panCursorListenable = Listenable.merge([
    _isSpacePressedNotifier,
    _isBoardDraggingNotifier,
  ]);
  final GlobalKey _canvasListenerKey = GlobalKey();
  final Map<String, double> _measuredHeights = <String, double>{};
  final Set<String> _manuallyMovedNodeIds = <String>{};

  DevStoryCategory? _activeCategory;
  late final Map<String, ValueNotifier<Offset>> _nodeOffsetNotifiers =
      _createOffsetNotifiers(_buildDefaultOffsets(_visibleStories));
  late final ValueNotifier<double> _boardCanvasExtentNotifier =
      ValueNotifier<double>(
        _computeCanvasExtent(_currentOffsetsSnapshot(), _visibleStories),
      );
  late final ValueNotifier<List<String>> _nodeOrderNotifier =
      ValueNotifier<List<String>>([for (final s in _allStories) s.id]);

  bool _isPanMode = false;
  int _triggerAllEpoch = 0;
  bool _hasInitialCentered = false;
  bool _hasInitialMeasuredFit = false;
  bool _initialLayoutSettled = false;
  bool _hasUserInteractedWithCamera = false;
  bool _layoutSyncScheduled = false;
  Size _viewportSize = Size.zero;

  final Set<int> _boardPointers = <int>{};
  Offset _lastViewportFocal = Offset.zero;
  double _lastGestureScale = 1.0;
  int _gesturePointerCount = 0;

  List<DevStoryEntry> get _visibleStories {
    final category = _activeCategory;
    if (category == null) return _allStories;
    return _allStories
        .where((s) => s.category == category)
        .toList(growable: false);
  }

  Map<String, ValueNotifier<Offset>> _createOffsetNotifiers(
    Map<String, Offset> initialOffsets,
  ) {
    return <String, ValueNotifier<Offset>>{
      for (final story in _allStories)
        story.id: ValueNotifier<Offset>(
          initialOffsets[story.id] ??
              const Offset(kDevBoardOrigin, kDevBoardOrigin),
        ),
    };
  }

  Map<String, Offset> _currentOffsetsSnapshot() {
    return <String, Offset>{
      for (final entry in _nodeOffsetNotifiers.entries)
        entry.key: entry.value.value,
    };
  }

  double _heightOf(DevStoryEntry story) =>
      _measuredHeights[story.id] ?? story.estimatedHeight;

  Map<String, Offset> _buildDefaultOffsets(List<DevStoryEntry> stories) {
    final offsets = <String, Offset>{};
    var currentY = kDevBoardOrigin;
    final columns = stories.length < _columnsPerRow
        ? (stories.isEmpty ? 1 : stories.length)
        : _columnsPerRow;
    for (var rowStart = 0; rowStart < stories.length; rowStart += columns) {
      final rowEnd = (rowStart + columns).clamp(0, stories.length);
      var maxRowHeight = 0.0;
      var currentX = kDevBoardOrigin;
      for (var i = rowStart; i < rowEnd; i++) {
        final story = stories[i];
        offsets[story.id] = Offset(currentX, currentY);
        currentX += story.width > _colGap - 40 ? story.width + 40 : _colGap;
        final h = _heightOf(story);
        if (h > maxRowHeight) maxRowHeight = h;
      }
      currentY += maxRowHeight + _rowVerticalGap;
    }
    return offsets;
  }

  void _syncPanActive() {
    final next = _isPanMode || _isSpacePressedNotifier.value;
    if (_isPanActiveNotifier.value != next) {
      _isPanActiveNotifier.value = next;
    }
  }

  void _setPanMode(bool value) {
    if (_isPanMode == value) return;
    setState(() => _isPanMode = value);
    _syncPanActive();
  }

  void _selectCategory(
    DevStoryCategory? category, {
    bool emitHaptic = true,
    bool fitAll = true,
  }) {
    if (_activeCategory == category) return;
    if (emitHaptic) {
      AppHaptics.selection();
    }
    setState(() => _activeCategory = category);
    _manuallyMovedNodeIds.clear();
    final visible = _visibleStories;
    final defaults = _buildDefaultOffsets(visible);
    _boardCanvasExtentNotifier.value = _computeCanvasExtent(defaults, visible);
    for (final entry in defaults.entries) {
      _nodeOffsetNotifiers[entry.key]?.value = entry.value;
    }
    if (fitAll) {
      _fitAll();
    }
  }

  double _computeCanvasExtent(
    Map<String, Offset> offsets,
    List<DevStoryEntry> stories,
  ) {
    var maxRight = 0.0;
    var maxBottom = 0.0;
    for (final story in stories) {
      final pos =
          offsets[story.id] ?? const Offset(kDevBoardOrigin, kDevBoardOrigin);
      final right = pos.dx + story.width;
      final bottom = pos.dy + _heightOf(story);
      if (right > maxRight) maxRight = right;
      if (bottom > maxBottom) maxBottom = bottom;
    }
    final requiredExtent =
        (maxRight > maxBottom ? maxRight : maxBottom) + _boardOuterPadding;
    return requiredExtent > kDevBoardCanvasSize
        ? requiredExtent
        : kDevBoardCanvasSize;
  }

  Offset _clampNodeOffset(
    Offset pos,
    DevStoryEntry story,
    double canvasExtent,
  ) {
    final maxX = (canvasExtent - story.width - _boardEdgeMargin).clamp(
      _boardEdgeMargin,
      double.infinity,
    );
    final maxY = (canvasExtent - _heightOf(story) - _boardEdgeMargin).clamp(
      _boardEdgeMargin,
      double.infinity,
    );
    return Offset(
      pos.dx.clamp(_boardEdgeMargin, maxX),
      pos.dy.clamp(_boardEdgeMargin, maxY),
    );
  }

  void _handleNodeSizeChanged(String nodeId, Size size) {
    if (!size.height.isFinite || size.height <= 0) return;
    final prev = _measuredHeights[nodeId];
    final threshold = _initialLayoutSettled ? 1.0 : 0.5;
    if (prev != null && (prev - size.height).abs() < threshold) return;
    _measuredHeights[nodeId] = size.height;
    _scheduleMeasuredLayoutSync();
  }

  void _scheduleMeasuredLayoutSync() {
    if (_layoutSyncScheduled) return;
    _layoutSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutSyncScheduled = false;
      if (!mounted) return;
      _syncMeasuredLayout();
    });
  }

  void _syncMeasuredLayout() {
    final visible = _visibleStories;
    final defaults = _buildDefaultOffsets(visible);
    final nextOffsets = <String, Offset>{};

    for (final story in visible) {
      final id = story.id;
      final existing = _nodeOffsetNotifiers[id]?.value;
      final desired = _manuallyMovedNodeIds.contains(id) && existing != null
          ? existing
          : (defaults[id] ?? const Offset(kDevBoardOrigin, kDevBoardOrigin));
      nextOffsets[id] = desired;
    }

    final nextExtent = _computeCanvasExtent(nextOffsets, visible);
    for (final id in _manuallyMovedNodeIds) {
      final pos = nextOffsets[id];
      final story = _storyById[id];
      if (pos == null || story == null) continue;
      final clamped = _clampNodeOffset(pos, story, nextExtent);
      if ((clamped - pos).distance > 0.5) {
        nextOffsets[id] = clamped;
      }
    }

    if ((_boardCanvasExtentNotifier.value - nextExtent).abs() > 0.5) {
      _boardCanvasExtentNotifier.value = nextExtent;
    }
    for (final entry in nextOffsets.entries) {
      final notifier = _nodeOffsetNotifiers[entry.key];
      if (notifier != null && (notifier.value - entry.value).distance > 0.5) {
        notifier.value = entry.value;
      }
    }
    if (!_initialLayoutSettled &&
        visible.isNotEmpty &&
        visible.every((s) => _measuredHeights.containsKey(s.id))) {
      _initialLayoutSettled = true;
      if (!_hasInitialMeasuredFit &&
          !_hasUserInteractedWithCamera &&
          !_viewportSize.isEmpty) {
        _hasInitialMeasuredFit = true;
        _fitAll(animate: false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    AppDeveloperDebugController.instance.enterBoard();
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    _isSpacePressedNotifier.addListener(_syncPanActive);
    _cameraAnimController.addListener(_onCameraTick);
  }

  @override
  void dispose() {
    AppDeveloperDebugController.instance.leaveBoard();
    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    _isSpacePressedNotifier.removeListener(_syncPanActive);
    _cameraAnimController.removeListener(_onCameraTick);
    _cameraAnimController.dispose();
    _isSpacePressedNotifier.dispose();
    _isPanActiveNotifier.dispose();
    _isBoardDraggingNotifier.dispose();
    for (final notifier in _nodeOffsetNotifiers.values) {
      notifier.dispose();
    }
    _boardCanvasExtentNotifier.dispose();
    _nodeOrderNotifier.dispose();
    _transformController.dispose();
    super.dispose();
  }

  void _onCameraTick() {
    final anim = _cameraAnimation;
    if (anim != null) {
      _transformController.value = anim.value;
    }
  }

  void _animateCameraTo(Matrix4 target) {
    if (AppMotion.shouldReduceMotion(context)) {
      _cameraAnimController.stop();
      _transformController.value = target;
      return;
    }
    _cameraAnimation =
        Matrix4Tween(
          begin: _transformController.value.clone(),
          end: target,
        ).animate(
          CurvedAnimation(
            parent: _cameraAnimController,
            curve: AppMotionCurves.smoothOut,
          ),
        );
    _cameraAnimController.forward(from: 0.0);
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (!mounted) return false;
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent == true;

    if (event.logicalKey == LogicalKeyboardKey.escape &&
        event is KeyDownEvent) {
      if (!isCurrentRoute) return false;
      if (isEditingTextFocus()) {
        FocusManager.instance.primaryFocus?.unfocus();
        return true;
      }
      Navigator.of(context).pop();
      return true;
    }

    if (event.logicalKey == LogicalKeyboardKey.space) {
      if (event is KeyUpEvent) {
        if (_isSpacePressedNotifier.value) {
          _isSpacePressedNotifier.value = false;
          return true;
        }
        return false;
      }
      if (!isCurrentRoute || isEditingTextFocus()) return false;
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        if (!_isSpacePressedNotifier.value) {
          _isSpacePressedNotifier.value = true;
        }
        return true;
      }
    }

    if (!isCurrentRoute || event is! KeyDownEvent || isEditingTextFocus()) {
      return false;
    }

    final keyboard = HardwareKeyboard.instance;
    final hasPrimaryModifier =
        keyboard.isControlPressed || keyboard.isMetaPressed;
    if (hasPrimaryModifier) {
      if (event.logicalKey == LogicalKeyboardKey.equal ||
          event.logicalKey == LogicalKeyboardKey.add ||
          event.logicalKey == LogicalKeyboardKey.numpadAdd) {
        _zoomByFactor(1.18);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.minus ||
          event.logicalKey == LogicalKeyboardKey.numpadSubtract) {
        _zoomByFactor(0.84);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.digit0 ||
          event.logicalKey == LogicalKeyboardKey.numpad0) {
        _resetZoomToOne();
        return true;
      }
    } else if (!keyboard.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.keyR) {
      _triggerAllAnimations();
      return true;
    }
    return false;
  }

  Matrix4 _clampCameraMatrix(Matrix4 matrix) {
    if (_viewportSize.isEmpty) return matrix;
    final scale = matrix.storage[0].clamp(kDevBoardMinScale, kDevBoardMaxScale);
    final extent = _boardCanvasExtentNotifier.value > kDevBoardCanvasSize
        ? _boardCanvasExtentNotifier.value
        : kDevBoardCanvasSize;
    final scaledExtent = extent * scale;
    final marginX = (_viewportSize.width * 0.45).clamp(120.0, 480.0);
    final marginY = (_viewportSize.height * 0.45).clamp(120.0, 480.0);
    final minTx = _viewportSize.width - scaledExtent - marginX;
    final maxTx = marginX;
    final minTy = _viewportSize.height - scaledExtent - marginY;
    final maxTy = marginY;
    final tx = minTx <= maxTx
        ? matrix.storage[12].clamp(minTx, maxTx)
        : (_viewportSize.width - scaledExtent) / 2;
    final ty = minTy <= maxTy
        ? matrix.storage[13].clamp(minTy, maxTy)
        : (_viewportSize.height - scaledExtent) / 2;
    return Matrix4.identity()
      ..storage[0] = scale
      ..storage[5] = scale
      ..storage[10] = 1.0
      ..storage[12] = tx
      ..storage[13] = ty
      ..storage[15] = 1.0;
  }

  Matrix4 _scaleAround(
    double targetScale,
    Offset anchor, {
    Offset? nextAnchor,
  }) {
    final current = _transformController.value;
    final scale = targetScale.clamp(kDevBoardMinScale, kDevBoardMaxScale);
    final scenePoint = MatrixUtils.transformPoint(
      Matrix4.inverted(current),
      anchor,
    );
    final destination = nextAnchor ?? anchor;
    return _clampCameraMatrix(
      Matrix4.identity()
        ..storage[0] = scale
        ..storage[5] = scale
        ..storage[10] = 1.0
        ..storage[12] = destination.dx - scenePoint.dx * scale
        ..storage[13] = destination.dy - scenePoint.dy * scale
        ..storage[15] = 1.0,
    );
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final scrollDelta = event.scrollDelta.dy;
      if (!scrollDelta.isFinite || scrollDelta == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted) return;
        _hasUserInteractedWithCamera = true;
        _cameraAnimController.stop();
        final zoomFactor = scrollDelta < 0 ? 1.08 : 0.92;
        final currentScale = _transformController.value.storage[0];
        final targetScale = (currentScale * zoomFactor).clamp(
          kDevBoardMinScale,
          kDevBoardMaxScale,
        );
        if ((targetScale / currentScale - 1.0).abs() < 0.001) return;
        _transformController.value = _scaleAround(
          targetScale,
          event.localPosition,
        );
      });
    } else if (event is PointerScaleEvent) {
      if (!event.scale.isFinite || event.scale <= 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        if (!mounted) return;
        _hasUserInteractedWithCamera = true;
        _cameraAnimController.stop();
        final currentScale = _transformController.value.storage[0];
        _transformController.value = _scaleAround(
          currentScale * event.scale,
          event.localPosition,
        );
      });
    }
  }

  Offset _viewportFocalOf(Offset globalPos) {
    final box =
        _canvasListenerKey.currentContext?.findRenderObject() as RenderBox? ??
        context.findRenderObject() as RenderBox?;
    return box != null ? box.globalToLocal(globalPos) : globalPos;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _boardPointers.add(event.pointer);
    final isMidOrRight =
        (event.buttons & kMiddleMouseButton) != 0 ||
        (event.buttons & kSecondaryMouseButton) != 0;
    final isPrimaryPan =
        (event.buttons & kPrimaryMouseButton) != 0 &&
        (_isPanMode || _isSpacePressedNotifier.value);
    if (_boardPointers.length == 1 && (isMidOrRight || isPrimaryPan)) {
      _hasUserInteractedWithCamera = true;
      _cameraAnimController.stop();
      _isBoardDraggingNotifier.value = true;
    } else if (_boardPointers.length >= 2 && _isBoardDraggingNotifier.value) {
      _isBoardDraggingNotifier.value = false;
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_isBoardDraggingNotifier.value) return;
    final m = _transformController.value.clone();
    m.storage[12] += event.localDelta.dx;
    m.storage[13] += event.localDelta.dy;
    _transformController.value = _clampCameraMatrix(m);
  }

  void _handlePointerUpOrCancel(PointerEvent event) {
    _boardPointers.remove(event.pointer);
    if (_boardPointers.isEmpty && _isBoardDraggingNotifier.value) {
      _isBoardDraggingNotifier.value = false;
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (_isBoardDraggingNotifier.value) return;
    _hasUserInteractedWithCamera = true;
    _cameraAnimController.stop();
    _lastViewportFocal = _viewportFocalOf(details.focalPoint);
    _lastGestureScale = 1.0;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (_isBoardDraggingNotifier.value) return;
    if (!details.scale.isFinite || details.scale <= 0) return;
    final viewportFocal = _viewportFocalOf(details.focalPoint);
    if (_gesturePointerCount == details.pointerCount) {
      _transformController.value = _scaleAround(
        _transformController.value.storage[0] *
            details.scale /
            _lastGestureScale,
        _lastViewportFocal,
        nextAnchor: viewportFocal,
      );
    }
    _lastViewportFocal = viewportFocal;
    _lastGestureScale = details.scale;
    _gesturePointerCount = details.pointerCount;
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _gesturePointerCount = 0;
    _lastGestureScale = 1.0;
  }

  Matrix4 _computeFitAllMatrix(Size viewSize) {
    final visible = _visibleStories;
    if (viewSize.isEmpty || visible.isEmpty) return Matrix4.identity();
    final offsets = _currentOffsetsSnapshot();
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final story in visible) {
      final pos =
          offsets[story.id] ?? const Offset(kDevBoardOrigin, kDevBoardOrigin);
      final nodeHeight = _heightOf(story);
      if (pos.dx < minX) minX = pos.dx;
      if (pos.dy < minY) minY = pos.dy;
      if (pos.dx + story.width > maxX) maxX = pos.dx + story.width;
      if (pos.dy + nodeHeight > maxY) {
        maxY = pos.dy + nodeHeight;
      }
    }
    final contentWidth = (maxX - minX).clamp(1.0, double.infinity);
    final contentHeight = (maxY - minY).clamp(1.0, double.infinity);
    final availWidth = (viewSize.width - 96).clamp(160.0, double.infinity);
    final availHeight =
        (viewSize.height - _topChromeSafeInset - _bottomChromeSafeInset).clamp(
          160.0,
          double.infinity,
        );
    final scale =
        (availWidth / contentWidth < availHeight / contentHeight
                ? availWidth / contentWidth
                : availHeight / contentHeight)
            .clamp(kDevBoardMinScale, 0.92);
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;
    final safeCenterY =
        _topChromeSafeInset +
        (viewSize.height - _topChromeSafeInset - _bottomChromeSafeInset) / 2;
    final tx = viewSize.width / 2 - centerX * scale;
    final ty = safeCenterY - centerY * scale;
    return Matrix4.identity()
      ..storage[0] = scale
      ..storage[5] = scale
      ..storage[10] = 1.0
      ..storage[12] = tx
      ..storage[13] = ty
      ..storage[15] = 1.0;
  }

  void _fitAll({bool animate = true}) {
    if (_viewportSize.isEmpty) return;
    final target = _computeFitAllMatrix(_viewportSize);
    if (animate) {
      _animateCameraTo(target);
    } else {
      _transformController.value = target;
    }
  }

  void _focusStory(DevStoryEntry story) {
    if (_viewportSize.isEmpty) return;
    if (_activeCategory != null && _activeCategory != story.category) {
      _selectCategory(null, emitHaptic: false, fitAll: false);
    }
    _hasUserInteractedWithCamera = true;
    AppHaptics.selection();
    _bringToFront(story.id);
    final pos =
        _nodeOffsetNotifiers[story.id]?.value ??
        const Offset(kDevBoardOrigin, kDevBoardOrigin);
    final nodeHeight = _heightOf(story);
    final availWidth = (_viewportSize.width - 64).clamp(160.0, double.infinity);
    final availHeight =
        (_viewportSize.height - _topChromeSafeInset - _bottomChromeSafeInset)
            .clamp(160.0, double.infinity);
    final maxFocusScale = _viewportSize.width < 600 ? 0.78 : 1.0;
    final fitWidthScale = availWidth / story.width;
    final fitHeightScale = availHeight / nodeHeight;
    final targetScale =
        (fitWidthScale < fitHeightScale ? fitWidthScale : fitHeightScale).clamp(
          kDevBoardMinScale,
          maxFocusScale,
        );
    final centerX = pos.dx + story.width / 2;
    final centerY = pos.dy + nodeHeight / 2;
    final safeCenterY =
        _topChromeSafeInset +
        (_viewportSize.height - _topChromeSafeInset - _bottomChromeSafeInset) /
            2;
    final tx = _viewportSize.width / 2 - centerX * targetScale;
    final ty = safeCenterY - centerY * targetScale;
    final target = Matrix4.identity()
      ..storage[0] = targetScale
      ..storage[5] = targetScale
      ..storage[10] = 1.0
      ..storage[12] = tx
      ..storage[13] = ty
      ..storage[15] = 1.0;
    _animateCameraTo(target);
  }

  void _zoomByFactor(double factor) {
    if (_viewportSize.isEmpty) return;
    _hasUserInteractedWithCamera = true;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final currentScale = _transformController.value.storage[0];
    final target = _scaleAround(currentScale * factor, center);
    _animateCameraTo(target);
  }

  void _resetZoomToOne() {
    if (_viewportSize.isEmpty) return;
    _hasUserInteractedWithCamera = true;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    _animateCameraTo(_scaleAround(1.0, center));
  }

  void _handleNodeDragDelta(String nodeId, Offset delta) {
    final notifier = _nodeOffsetNotifiers[nodeId];
    final story = _storyById[nodeId];
    if (notifier == null || story == null) return;
    _hasUserInteractedWithCamera = true;
    _manuallyMovedNodeIds.add(nodeId);
    final clamped = _clampNodeOffset(
      notifier.value + delta,
      story,
      _boardCanvasExtentNotifier.value,
    );
    notifier.value = clamped;
  }

  void _bringToFront(String nodeId) {
    final order = _nodeOrderNotifier.value;
    if (order.isNotEmpty && order.last == nodeId) return;
    _nodeOrderNotifier.value = <String>[
      for (final id in order)
        if (id != nodeId) id,
      nodeId,
    ];
  }

  void _resetLayout() {
    AppHaptics.light();
    _manuallyMovedNodeIds.clear();
    final visible = _visibleStories;
    final defaults = _buildDefaultOffsets(visible);
    _boardCanvasExtentNotifier.value = _computeCanvasExtent(defaults, visible);
    for (final entry in defaults.entries) {
      _nodeOffsetNotifiers[entry.key]?.value = entry.value;
    }
    _nodeOrderNotifier.value = <String>[for (final s in _allStories) s.id];
    _fitAll();
  }

  void _triggerAllAnimations() {
    AppHaptics.medium();
    setState(() => _triggerAllEpoch++);
  }

  Color _accentForCategory(BuildContext context, DevStoryCategory category) {
    final colors = context.colors;
    return switch (category) {
      DevStoryCategory.core => colors.primary,
      DevStoryCategory.motion => colors.tagCopyright,
      DevStoryCategory.layout => colors.info,
      DevStoryCategory.shared => colors.success,
      DevStoryCategory.settings => colors.warning,
      DevStoryCategory.studio => colors.coral,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final storyContext = DevStoryContext(triggerAllEpoch: _triggerAllEpoch);
    final visibleIds = <String>{for (final s in _visibleStories) s.id};
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    return Scaffold(
      backgroundColor: colors.canvasBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCustomTitleBar)
            CustomTitleBar(onCloseWindow: widget.onCloseWindow),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final nextSize = constraints.biggest;
                if (nextSize != _viewportSize && !nextSize.isEmpty) {
                  _viewportSize = nextSize;
                  if (!_hasInitialCentered) {
                    _hasInitialCentered = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _fitAll(animate: false);
                    });
                  }
                }

                final isCompactToolbar = constraints.maxWidth < 900;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ListenableBuilder(
                      listenable: _panCursorListenable,
                      builder: (context, child) {
                        final cursor = _isBoardDraggingNotifier.value
                            ? SystemMouseCursors.grabbing
                            : (_isPanMode || _isSpacePressedNotifier.value)
                            ? SystemMouseCursors.grab
                            : MouseCursor.defer;
                        return MouseRegion(cursor: cursor, child: child);
                      },
                      child: Listener(
                        key: _canvasListenerKey,
                        onPointerSignal: _handlePointerSignal,
                        onPointerDown: _handlePointerDown,
                        onPointerMove: _handlePointerMove,
                        onPointerUp: _handlePointerUpOrCancel,
                        onPointerCancel: _handlePointerUpOrCancel,
                        child: ClipRect(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: ValueListenableBuilder<double>(
                                      valueListenable:
                                          _boardCanvasExtentNotifier,
                                      builder: (context, canvasExtent, _) =>
                                          CustomPaint(
                                            isComplex: true,
                                            painter: BoardDotGridPainter(
                                              dotColor: colors.borderHover,
                                              transformListenable:
                                                  _transformController,
                                              canvasSize: canvasExtent,
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                              InteractiveViewer(
                                transformationController: _transformController,
                                constrained: false,
                                boundaryMargin: const EdgeInsets.all(
                                  double.infinity,
                                ),
                                minScale: kDevBoardMinScale,
                                maxScale: kDevBoardMaxScale,
                                panEnabled: false,
                                scaleEnabled: false,
                                child: AppScaleGestureRegion(
                                  multitouchOnly: true,
                                  onScaleStart: _handleScaleStart,
                                  onScaleUpdate: _handleScaleUpdate,
                                  onScaleEnd: _handleScaleEnd,
                                  child: ValueListenableBuilder<double>(
                                    valueListenable: _boardCanvasExtentNotifier,
                                    builder: (context, canvasExtent, child) =>
                                        SizedBox(
                                          width: canvasExtent,
                                          height: canvasExtent,
                                          child: child,
                                        ),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Positioned.fill(
                                          child: AppScaleGestureRegion(
                                            onTap: () => FocusManager
                                                .instance
                                                .primaryFocus
                                                ?.unfocus(),
                                            onScaleStart: _handleScaleStart,
                                            onScaleUpdate: _handleScaleUpdate,
                                            onScaleEnd: _handleScaleEnd,
                                            child: const SizedBox.expand(),
                                          ),
                                        ),
                                        ValueListenableBuilder<List<String>>(
                                          valueListenable: _nodeOrderNotifier,
                                          builder: (context, order, _) {
                                            return Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                for (final id in order)
                                                  if (visibleIds.contains(id))
                                                    if (_storyById[id]
                                                        case final story?)
                                                      if (_nodeOffsetNotifiers[id]
                                                          case final offsetNotifier?)
                                                        ValueListenableBuilder<
                                                          Offset
                                                        >(
                                                          key: ValueKey<String>(
                                                            'dev_node_$id',
                                                          ),
                                                          valueListenable:
                                                              offsetNotifier,
                                                          child: DeveloperBoardCard(
                                                            nodeId: id,
                                                            title: story
                                                                .titleOf(l10n),
                                                            subtitle:
                                                                story.subtitle,
                                                            sourcePath: story
                                                                .sourcePath,
                                                            icon: story.icon,
                                                            width: story.width,
                                                            accentColor:
                                                                _accentForCategory(
                                                                  context,
                                                                  story
                                                                      .category,
                                                                ),
                                                            isPanActiveListenable:
                                                                _isPanActiveNotifier,
                                                            onDragDelta:
                                                                _handleNodeDragDelta,
                                                            onBringToFront:
                                                                _bringToFront,
                                                            onSizeChanged:
                                                                _handleNodeSizeChanged,
                                                            child: story
                                                                .builder(
                                                                  context,
                                                                  storyContext,
                                                                ),
                                                          ),
                                                          builder:
                                                              (
                                                                context,
                                                                pos,
                                                                card,
                                                              ) => Positioned(
                                                                left: pos.dx,
                                                                top: pos.dy,
                                                                child: card!,
                                                              ),
                                                        ),
                                              ],
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        top: !showCustomTitleBar,
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.mdLg,
                            AppSpacing.md,
                            0,
                          ),
                          child: Center(
                            child: DeveloperBoardTopToolbar(
                              compact: isCompactToolbar,
                              isPanMode: _isPanMode,
                              activeCategory: _activeCategory,
                              allStories: _allStories,
                              transformController: _transformController,
                              onPanModeChanged: _setPanMode,
                              onCategorySelected: _selectCategory,
                              onFocusStory: _focusStory,
                              onZoomByFactor: _zoomByFactor,
                              onResetZoomToOne: _resetZoomToOne,
                              onFitAll: _fitAll,
                              onResetLayout: _resetLayout,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: SafeArea(
                        top: false,
                        left: false,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            right: AppSpacing.lg,
                            bottom: AppSpacing.lg,
                          ),
                          child: AppFloatingDock(
                            surface: AppFloatingDockSurface.glassDock,
                            padding: const EdgeInsets.all(AppSpacing.xs),
                            child: isCompactToolbar
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AppIconButton(
                                        icon: Icons.close_rounded,
                                        tooltip: l10n.devBoardExit,
                                        size: 32,
                                        variant: AppIconButtonVariant.ghost,
                                        onPressed: () =>
                                            Navigator.of(context).pop(),
                                      ),
                                      const SizedBox(width: AppSpacing.xs),
                                      AppIconButton(
                                        icon: Icons.play_arrow_rounded,
                                        tooltip: l10n.devBoardTriggerAll,
                                        size: 32,
                                        variant: AppIconButtonVariant.primary,
                                        onPressed: _triggerAllAnimations,
                                      ),
                                    ],
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AppActionButton(
                                        icon: Icons.close_rounded,
                                        label: l10n.devBoardExit,
                                        variant: AppActionButtonVariant.ghost,
                                        onPressed: () =>
                                            Navigator.of(context).pop(),
                                      ),
                                      const SizedBox(width: AppSpacing.xsSm),
                                      AppActionButton(
                                        icon: Icons.play_arrow_rounded,
                                        label: l10n.devBoardTriggerAll,
                                        variant: AppActionButtonVariant.primary,
                                        onPressed: _triggerAllAnimations,
                                      ),
                                    ],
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
      ),
    );
  }
}
