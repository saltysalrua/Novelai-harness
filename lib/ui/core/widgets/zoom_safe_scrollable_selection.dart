import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// 缩放感知的可滚动选区容器：
///
/// Flutter 原生 `_ScrollableSelectionContainerDelegate` 在计算滚动锚点时混合了
/// 全局坐标与未缩放的局部 `scrollOffset`（`box.localToGlobal(local + pixels) - pixels`），
/// 当外层存在 [AppUiZoomScope] (`FittedBox` 缩放 `zoom != 1.0`) 且列表发生滚动后，
/// 拖动多选的命中坐标会向下偏移 `pixels * (zoom - 1)`，甚至直接触发边缘自动滚动把列表带跑；
/// 而双击选词绕过了该公式所以正常。
///
/// 本组件将起止锚点全程保留在 Scrollable 局部坐标系 (`local + deltaToOrigin`)，
/// 回算全局坐标时再统一经 `box.localToGlobal(anchor - deltaToOrigin)` 变换，
/// 在任意缩放倍率与任意滚动深度下均实现 0px 错位，且完整保留拖出边缘自动续选能力。
class ZoomSafeScrollableSelection extends StatelessWidget {
  final ScrollController controller;
  final ValueChanged<SelectedContent?>? onSelectionChanged;
  final Widget child;

  const ZoomSafeScrollableSelection({
    super.key,
    required this.controller,
    required this.child,
    this.onSelectionChanged,
  });

  /// 供列表内部条目取回被 `SelectionContainer.disabled` 隔离前的缩放安全选区注册器
  static SelectionRegistrar? maybeRegistrarOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_ZoomSafeRegistrarBridge>()
        ?.registrar;
  }

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      onSelectionChanged: onSelectionChanged,
      child: _ZoomSafeSelectionContainerHost(
        controller: controller,
        child: child,
      ),
    );
  }
}

/// 将列表内普通条目重新挂载回 [ZoomSafeScrollableSelection] 的注册器
class ZoomSafeSelectableItem extends StatelessWidget {
  final Widget child;

  const ZoomSafeSelectableItem({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final registrar =
        ZoomSafeScrollableSelection.maybeRegistrarOf(context) ??
        SelectionContainer.maybeOf(context);
    if (registrar == null) return child;
    return SelectionRegistrarScope(registrar: registrar, child: child);
  }
}

class _ZoomSafeRegistrarBridge extends InheritedWidget {
  final SelectionRegistrar? registrar;

  const _ZoomSafeRegistrarBridge({
    required this.registrar,
    required super.child,
  });

  @override
  bool updateShouldNotify(_ZoomSafeRegistrarBridge oldWidget) =>
      !identical(oldWidget.registrar, registrar);
}

class _ZoomSafeSelectionContainerHost extends StatefulWidget {
  final ScrollController controller;
  final Widget child;

  const _ZoomSafeSelectionContainerHost({
    required this.controller,
    required this.child,
  });

  @override
  State<_ZoomSafeSelectionContainerHost> createState() =>
      _ZoomSafeSelectionContainerHostState();
}

class _ZoomSafeSelectionContainerHostState
    extends State<_ZoomSafeSelectionContainerHost> {
  late final _ZoomSafeScrollableSelectionDelegate _delegate =
      _ZoomSafeScrollableSelectionDelegate(controller: widget.controller);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_delegate.scheduleLayoutChange);
  }

  @override
  void didUpdateWidget(covariant _ZoomSafeSelectionContainerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.removeListener(_delegate.scheduleLayoutChange);
      _delegate.controller = widget.controller;
      widget.controller.addListener(_delegate.scheduleLayoutChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_delegate.scheduleLayoutChange);
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parentRegistrar = SelectionContainer.maybeOf(context);
    if (parentRegistrar == null) return widget.child;
    return SelectionContainer(
      registrar: parentRegistrar,
      delegate: _delegate,
      child: Builder(
        builder: (innerContext) {
          final delegateRegistrar = SelectionContainer.maybeOf(innerContext);
          return _ZoomSafeRegistrarBridge(
            registrar: delegateRegistrar,
            // 阻断内部 ListView 的 ScrollableState.build 自动插入原生 _ScrollableSelectionHandler
            child: SelectionContainer.disabled(child: widget.child),
          );
        },
      ),
    );
  }
}

class _ZoomSafeScrollableSelectionDelegate
    extends MultiSelectableSelectionContainerDelegate {
  static const double _kAutoScrollVelocityScalar = 30;

  ScrollController controller;
  EdgeDraggingAutoScroller? _autoScroller;
  ScrollableState? _autoScrollerState;
  bool _scheduledLayoutChange = false;
  Offset? _currentDragStartLocalToOrigin;
  Offset? _currentDragEndLocalToOrigin;
  bool _selectionStartsInScrollable = false;

  final Map<Selectable, double> _selectableStartEdgeRecords =
      <Selectable, double>{};
  final Map<Selectable, double> _selectableEndEdgeRecords =
      <Selectable, double>{};

  _ZoomSafeScrollableSelectionDelegate({required this.controller});

  (ScrollableState, RenderBox)? _resolveScrollable() {
    if (!controller.hasClients || controller.positions.length != 1) {
      return null;
    }
    final pos = controller.position;
    if (!pos.hasPixels) return null;
    final ctx = pos.context;
    if (ctx is! ScrollableState || !ctx.mounted) return null;
    final ro = ctx.context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    return (ctx, ro);
  }

  EdgeDraggingAutoScroller _ensureAutoScroller(ScrollableState state) {
    if (!identical(_autoScrollerState, state) || _autoScroller == null) {
      _autoScroller?.stopAutoScroll();
      _autoScrollerState = state;
      _autoScroller = EdgeDraggingAutoScroller(
        state,
        velocityScalar: _kAutoScrollVelocityScalar,
      );
    }
    return _autoScroller!;
  }

  Offset _deltaToScrollOrigin(ScrollableState state) {
    final pixels = state.position.pixels;
    return switch (state.axisDirection) {
      AxisDirection.up => Offset(0, -pixels),
      AxisDirection.down => Offset(0, pixels),
      AxisDirection.left => Offset(-pixels, 0),
      AxisDirection.right => Offset(pixels, 0),
    };
  }

  bool _isGlobalInBox(RenderBox box, Offset globalPosition) {
    final local = box.globalToLocal(globalPosition);
    return Rect.fromLTWH(0, 0, box.size.width, box.size.height).contains(local);
  }

  Offset _inferLocalToOrigin(
    ScrollableState state,
    RenderBox box,
    Offset globalPosition,
  ) {
    final local = box.globalToLocal(globalPosition);
    if (!_selectionStartsInScrollable) {
      if (local.dy < 0 || local.dx < 0) return Offset.zero;
      if (local.dy > box.size.height || local.dx > box.size.width) {
        return Offset.infinite;
      }
    }
    final delta = _deltaToScrollOrigin(state);
    return local.translate(delta.dx, delta.dy);
  }

  Offset _toGlobal(ScrollableState state, RenderBox box, Offset localToOrigin) {
    if (!localToOrigin.isFinite) return localToOrigin;
    final delta = _deltaToScrollOrigin(state);
    return box.localToGlobal(localToOrigin.translate(-delta.dx, -delta.dy));
  }

  void scheduleLayoutChange() {
    if (_scheduledLayoutChange) return;
    _scheduledLayoutChange = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_scheduledLayoutChange) return;
      _scheduledLayoutChange = false;
      layoutDidChange();
    }, debugLabel: 'ZoomSafeScrollableSelection.layoutDidChange');
  }

  @override
  void didChangeSelectables() {
    final set = selectables.toSet();
    _selectableStartEdgeRecords.removeWhere((key, _) => !set.contains(key));
    _selectableEndEdgeRecords.removeWhere((key, _) => !set.contains(key));
    super.didChangeSelectables();
  }

  @override
  SelectionResult handleClearSelection(ClearSelectionEvent event) {
    _selectableStartEdgeRecords.clear();
    _selectableEndEdgeRecords.clear();
    _currentDragStartLocalToOrigin = null;
    _currentDragEndLocalToOrigin = null;
    _selectionStartsInScrollable = false;
    _autoScroller?.stopAutoScroll();
    return super.handleClearSelection(event);
  }

  @override
  SelectionResult handleSelectionEdgeUpdate(SelectionEdgeUpdateEvent event) {
    final resolved = _resolveScrollable();
    if (resolved == null) return super.handleSelectionEdgeUpdate(event);
    final (state, box) = resolved;

    if (_currentDragStartLocalToOrigin == null &&
        _currentDragEndLocalToOrigin == null) {
      _selectionStartsInScrollable = _isGlobalInBox(box, event.globalPosition);
    }

    final SelectionEdgeUpdateEvent normalizedEvent;
    if (event.type == SelectionEventType.endEdgeUpdate) {
      _currentDragEndLocalToOrigin = _inferLocalToOrigin(
        state,
        box,
        event.globalPosition,
      );
      final globalEnd = _toGlobal(state, box, _currentDragEndLocalToOrigin!);
      normalizedEvent = SelectionEdgeUpdateEvent.forEnd(
        globalPosition: globalEnd,
        granularity: event.granularity,
      );
    } else {
      _currentDragStartLocalToOrigin = _inferLocalToOrigin(
        state,
        box,
        event.globalPosition,
      );
      final globalStart = _toGlobal(
        state,
        box,
        _currentDragStartLocalToOrigin!,
      );
      normalizedEvent = SelectionEdgeUpdateEvent.forStart(
        globalPosition: globalStart,
        granularity: event.granularity,
      );
    }

    final result = super.handleSelectionEdgeUpdate(normalizedEvent);
    if (result == SelectionResult.pending) {
      _autoScroller?.stopAutoScroll();
      return result;
    }
    if (_selectionStartsInScrollable) {
      final scroller = _ensureAutoScroller(state);
      scroller.startAutoScrollIfNecessary(
        Rect.fromCenter(
          center: normalizedEvent.globalPosition,
          width: 0,
          height: 0,
        ),
      );
      if (scroller.scrolling) {
        return SelectionResult.pending;
      }
    }
    return result;
  }

  SelectionPoint? _findFiniteSelectionPoint({required bool forEnd}) {
    if (selectables.isEmpty ||
        currentSelectionStartIndex < 0 ||
        currentSelectionEndIndex < 0) {
      return null;
    }
    final maxIndex = selectables.length - 1;
    final startIdx = currentSelectionStartIndex.clamp(0, maxIndex);
    final endIdx = currentSelectionEndIndex.clamp(0, maxIndex);
    final forward = endIdx >= startIdx;
    final int from = forEnd ? endIdx : startIdx;
    final int to = forEnd ? startIdx : endIdx;
    final int step = forEnd ? (forward ? -1 : 1) : (forward ? 1 : -1);

    for (var i = from; ; i += step) {
      final selectable = selectables[i];
      if (selectable case final RenderObject ro when !ro.attached) {
        if (i == to) break;
        continue;
      }
      if (selectable case final RenderBox rb when !rb.hasSize) {
        if (i == to) break;
        continue;
      }
      final geometry = selectable.value;
      final point = forEnd
          ? geometry.endSelectionPoint
          : geometry.startSelectionPoint;
      if (point != null && point.lineHeight.isFinite) {
        final transformed = MatrixUtils.transformPoint(
          getTransformFrom(selectable),
          point.localPosition,
        );
        if (transformed.isFinite) {
          return SelectionPoint(
            localPosition: transformed,
            lineHeight: point.lineHeight,
            handleType: point.handleType,
          );
        }
      }
      if (i == to) break;
    }
    return null;
  }

  Offset? _findFiniteLocalEdge(RenderBox box, {required bool forEnd}) {
    if (selectables.isEmpty ||
        currentSelectionStartIndex < 0 ||
        currentSelectionEndIndex < 0) {
      return null;
    }
    final maxIndex = selectables.length - 1;
    final startIdx = currentSelectionStartIndex.clamp(0, maxIndex);
    final endIdx = currentSelectionEndIndex.clamp(0, maxIndex);
    final forward = endIdx >= startIdx;
    final int from = forEnd ? endIdx : startIdx;
    final int to = forEnd ? startIdx : endIdx;
    final int step = forEnd ? (forward ? -1 : 1) : (forward ? 1 : -1);

    for (var i = from; ; i += step) {
      final selectable = selectables[i];
      if (selectable case final RenderObject ro when !ro.attached) {
        if (i == to) break;
        continue;
      }
      if (selectable case final RenderBox rb when !rb.hasSize) {
        if (i == to) break;
        continue;
      }
      final geometry = selectable.value;
      final point = forEnd
          ? geometry.endSelectionPoint
          : geometry.startSelectionPoint;
      if (geometry.hasSelection && point != null && point.lineHeight.isFinite) {
        final localEdge = MatrixUtils.transformPoint(
          selectable.getTransformTo(box),
          point.localPosition + Offset(0, -point.lineHeight / 2),
        );
        if (localEdge.isFinite) {
          return localEdge;
        }
      }
      if (i == to) break;
    }
    return null;
  }

  @override
  SelectionGeometry getSelectionGeometry() {
    final base = super.getSelectionGeometry();
    if (!base.hasSelection) return base;
    if (base.startSelectionPoint != null && base.endSelectionPoint != null) {
      return base;
    }

    // 规避 Flutter `MultiSelectableSelectionContainerDelegate.getSelectionGeometry` 缺陷：
    // 首/尾 Selectable 处于离屏 KeepAlive 或奇异变换导致 `getTransformFrom` 产出非有限坐标时，
    // 基类不会继续向内寻找首个有限端点，而是返回 `hasSelection == true` 但端点为 `null` 的几何；
    // 外层 `StaticSelectionContainerDelegate._updateLastSelectionEdgeLocationsFromGeometries`
    // 在全选/边界选区回调中对其 `!` 强解包会直接抛出空指针异常。
    final resolvedStart =
        base.startSelectionPoint ?? _findFiniteSelectionPoint(forEnd: false);
    final resolvedEnd =
        base.endSelectionPoint ?? _findFiniteSelectionPoint(forEnd: true);
    if (resolvedStart == null || resolvedEnd == null) {
      return SelectionGeometry(
        status: SelectionStatus.none,
        hasContent: selectables.isNotEmpty,
      );
    }
    return base.copyWith(
      startSelectionPoint: resolvedStart,
      endSelectionPoint: resolvedEnd,
    );
  }

  void _updateDragLocationsFromGeometries({
    bool forceUpdateStart = true,
    bool forceUpdateEnd = true,
  }) {
    final resolved = _resolveScrollable();
    if (resolved == null || selectables.isEmpty) return;
    final (state, box) = resolved;
    final delta = _deltaToScrollOrigin(state);

    if (currentSelectionStartIndex != -1 &&
        (_currentDragStartLocalToOrigin == null || forceUpdateStart)) {
      final localDragStart = _findFiniteLocalEdge(box, forEnd: false);
      if (localDragStart != null) {
        _currentDragStartLocalToOrigin = localDragStart + delta;
      }
    }

    if (currentSelectionEndIndex != -1 &&
        (_currentDragEndLocalToOrigin == null || forceUpdateEnd)) {
      final localDragEnd = _findFiniteLocalEdge(box, forEnd: true);
      if (localDragEnd != null) {
        _currentDragEndLocalToOrigin = localDragEnd + delta;
      }
    }
  }

  @override
  SelectionResult handleSelectAll(SelectAllSelectionEvent event) {
    if (selectables.isEmpty) {
      currentSelectionStartIndex = -1;
      currentSelectionEndIndex = -1;
      return SelectionResult.none;
    }
    final result = super.handleSelectAll(event);
    if (currentSelectionStartIndex != -1) {
      _updateDragLocationsFromGeometries();
    }
    return result;
  }

  /// 安全版边界选词/选段分发：
  /// 规避 Flutter `MultiSelectableSelectionContainerDelegate._handleSelectBoundary`
  /// 在遇到非有限 (`NaN`/`Infinity`) 或反向 (`left > right` / `top > bottom`)
  /// `boundingBoxes` 时直接调用 `clampDouble` 触发 `min <= max` 断言崩溃的问题。
  SelectionResult _handleSelectBoundarySafe(SelectionEvent event) {
    final Offset effectiveGlobalPosition = switch (event) {
      SelectWordSelectionEvent(:final globalPosition) => globalPosition,
      SelectParagraphSelectionEvent(:final globalPosition) => globalPosition,
      _ => throw ArgumentError('Unsupported selection event: $event'),
    };
    if (!effectiveGlobalPosition.dx.isFinite ||
        !effectiveGlobalPosition.dy.isFinite) {
      return SelectionResult.none;
    }

    SelectionResult? lastSelectionResult;
    var minDistanceSquared = double.infinity;
    var nearestIndex = -1;

    for (var index = 0; index < selectables.length; index += 1) {
      final selectable = selectables[index];
      if (selectable case final RenderObject ro when !ro.attached) {
        continue;
      }
      if (selectable case final RenderBox rb when !rb.hasSize) {
        continue;
      }

      var globalRectsContainPosition = false;
      final Matrix4 transform = selectable.getTransformTo(null);
      for (final Rect rect in selectable.boundingBoxes) {
        final Rect globalRect = MatrixUtils.transformRect(transform, rect);
        final left = globalRect.left;
        final right = globalRect.right;
        final top = globalRect.top;
        final bottom = globalRect.bottom;
        if (!left.isFinite ||
            !right.isFinite ||
            !top.isFinite ||
            !bottom.isFinite) {
          continue;
        }
        final minX = math.min(left, right);
        final maxX = math.max(left, right);
        final minY = math.min(top, bottom);
        final maxY = math.max(top, bottom);
        if (Rect.fromLTRB(
          minX,
          minY,
          maxX,
          maxY,
        ).contains(effectiveGlobalPosition)) {
          globalRectsContainPosition = true;
          break;
        }
        final double dx =
            effectiveGlobalPosition.dx -
            clampDouble(effectiveGlobalPosition.dx, minX, maxX);
        final double dy =
            effectiveGlobalPosition.dy -
            clampDouble(effectiveGlobalPosition.dy, minY, maxY);
        final double distanceSquared = dx * dx + dy * dy;
        if (distanceSquared < minDistanceSquared) {
          minDistanceSquared = distanceSquared;
          nearestIndex = index;
        }
      }

      if (globalRectsContainPosition) {
        final SelectionGeometry existingGeometry = selectable.value;
        lastSelectionResult = dispatchSelectionEventToChild(selectable, event);
        if (index == selectables.length - 1 &&
            lastSelectionResult == SelectionResult.next) {
          return SelectionResult.next;
        }
        if (lastSelectionResult == SelectionResult.next) {
          continue;
        }
        if (index == 0 && lastSelectionResult == SelectionResult.previous) {
          return SelectionResult.previous;
        }
        if (selectable.value != existingGeometry) {
          _clearOtherSelectables(skipIndex: index);
          currentSelectionStartIndex = currentSelectionEndIndex = index;
        }
        return SelectionResult.end;
      } else if (lastSelectionResult == SelectionResult.next) {
        currentSelectionStartIndex = currentSelectionEndIndex = index - 1;
        return SelectionResult.end;
      }
    }

    if (nearestIndex >= 0 && nearestIndex < selectables.length) {
      final nearest = selectables[nearestIndex];
      final SelectionGeometry existingGeometry = nearest.value;
      dispatchSelectionEventToChild(nearest, event);
      if (nearest.value != existingGeometry) {
        _clearOtherSelectables(skipIndex: nearestIndex);
        currentSelectionStartIndex = currentSelectionEndIndex = nearestIndex;
      }
      return SelectionResult.end;
    }
    return SelectionResult.none;
  }

  void _clearOtherSelectables({required int skipIndex}) {
    const clearEvent = ClearSelectionEvent();
    for (var i = 0; i < selectables.length; i += 1) {
      if (i == skipIndex) continue;
      dispatchSelectionEventToChild(selectables[i], clearEvent);
    }
  }

  @override
  SelectionResult handleSelectWord(SelectWordSelectionEvent event) {
    final resolved = _resolveScrollable();
    if (resolved != null) {
      _selectionStartsInScrollable = _isGlobalInBox(
        resolved.$2,
        event.globalPosition,
      );
    }
    final result = _handleSelectBoundarySafe(event);
    _updateDragLocationsFromGeometries();
    return result;
  }

  @override
  SelectionResult handleSelectParagraph(SelectParagraphSelectionEvent event) {
    final resolved = _resolveScrollable();
    if (resolved != null) {
      _selectionStartsInScrollable = _isGlobalInBox(
        resolved.$2,
        event.globalPosition,
      );
    }
    final result = _handleSelectBoundarySafe(event);
    _updateDragLocationsFromGeometries();
    return result;
  }

  @override
  SelectionResult handleGranularlyExtendSelection(
    GranularlyExtendSelectionEvent event,
  ) {
    final result = super.handleGranularlyExtendSelection(event);
    _updateDragLocationsFromGeometries(
      forceUpdateStart: !event.isEnd,
      forceUpdateEnd: event.isEnd,
    );
    return result;
  }

  @override
  SelectionResult handleDirectionallyExtendSelection(
    DirectionallyExtendSelectionEvent event,
  ) {
    final result = super.handleDirectionallyExtendSelection(event);
    _updateDragLocationsFromGeometries(
      forceUpdateStart: !event.isEnd,
      forceUpdateEnd: event.isEnd,
    );
    return result;
  }

  @override
  SelectionResult dispatchSelectionEventToChild(
    Selectable selectable,
    SelectionEvent event,
  ) {
    final pixels = controller.hasClients && controller.positions.length == 1
        ? controller.position.pixels
        : null;
    if (pixels != null) {
      switch (event.type) {
        case SelectionEventType.startEdgeUpdate:
          _selectableStartEdgeRecords[selectable] = pixels;
          ensureChildUpdated(selectable);
        case SelectionEventType.endEdgeUpdate:
          _selectableEndEdgeRecords[selectable] = pixels;
          ensureChildUpdated(selectable);
        case SelectionEventType.granularlyExtendSelection:
        case SelectionEventType.directionallyExtendSelection:
          ensureChildUpdated(selectable);
          _selectableStartEdgeRecords[selectable] = pixels;
          _selectableEndEdgeRecords[selectable] = pixels;
        case SelectionEventType.clear:
          _selectableStartEdgeRecords.remove(selectable);
          _selectableEndEdgeRecords.remove(selectable);
        case SelectionEventType.selectAll:
        case SelectionEventType.selectWord:
        case SelectionEventType.selectParagraph:
          _selectableStartEdgeRecords[selectable] = pixels;
          _selectableEndEdgeRecords[selectable] = pixels;
      }
    }
    return super.dispatchSelectionEventToChild(selectable, event);
  }

  @override
  void ensureChildUpdated(Selectable selectable) {
    final resolved = _resolveScrollable();
    if (resolved == null) return;
    final (state, box) = resolved;
    final currentPixels = state.position.pixels;

    final prevStart = _selectableStartEdgeRecords[selectable];
    if (_currentDragStartLocalToOrigin != null &&
        (prevStart == null ||
            (currentPixels - prevStart).abs() > precisionErrorTolerance)) {
      selectable.dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forStart(
          globalPosition: _toGlobal(
            state,
            box,
            _currentDragStartLocalToOrigin!,
          ),
        ),
      );
      _selectableStartEdgeRecords[selectable] = currentPixels;
    }

    final prevEnd = _selectableEndEdgeRecords[selectable];
    if (_currentDragEndLocalToOrigin != null &&
        (prevEnd == null ||
            (currentPixels - prevEnd).abs() > precisionErrorTolerance)) {
      selectable.dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forEnd(
          globalPosition: _toGlobal(state, box, _currentDragEndLocalToOrigin!),
        ),
      );
      _selectableEndEdgeRecords[selectable] = currentPixels;
    }
  }

  @override
  void dispose() {
    _selectableStartEdgeRecords.clear();
    _selectableEndEdgeRecords.clear();
    _scheduledLayoutChange = false;
    _autoScroller?.stopAutoScroll();
    _autoScroller = null;
    _autoScrollerState = null;
    super.dispose();
  }
}
