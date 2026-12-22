import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

export 'package:novelai_harness/ui/core/widgets/zoom_safe_scrollable_selection.dart';

const double _kEdgeScrollMaxStep = 8;
const double _kEdgeScrollMinSpeed = 80;
const double _kEdgeScrollMaxSpeed = 500;

double _edgeScrollStep(double overshoot, double seconds) {
  final speed = (overshoot * 14).clamp(
    _kEdgeScrollMinSpeed,
    _kEdgeScrollMaxSpeed,
  );
  return math.min(_kEdgeScrollMaxStep, speed * seconds);
}

/// 文本框自身仍可滚轮、拖滚动条，并按 [suppressImplicitScrolling] 动态控制光标隐式滚动。
///
/// 拖选越过边缘时，框架会按「每个指针事件一行」把视口 `jumpTo`，
/// 并在帧末用 `animateTo` 重启动画。速度随指针离边缘的距离暴涨，
/// 视口就一帧一顿地抽搐，选区也停在半路。指针按住期间关闭隐式滚动，
/// 由 [StableEdgeSelection] 按封顶速度自己滚；松手后恢复默认以保证输入超行自动跟进光标。
class StableSelectionScrollPhysics extends ScrollPhysics {
  final ValueListenable<bool>? suppressImplicitScrolling;

  const StableSelectionScrollPhysics({
    super.parent,
    this.suppressImplicitScrolling,
  });

  @override
  StableSelectionScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return StableSelectionScrollPhysics(
      parent: buildParent(ancestor),
      suppressImplicitScrolling: suppressImplicitScrolling,
    );
  }

  @override
  bool get allowImplicitScrolling =>
      (parent?.allowImplicitScrolling ?? true) &&
      !(suppressImplicitScrolling?.value ?? true);
}

class _StableSelectionScrollBehavior extends ScrollBehavior {
  final ScrollBehavior delegate;
  final ValueListenable<bool> suppressImplicitScrolling;

  const _StableSelectionScrollBehavior({
    required this.delegate,
    required this.suppressImplicitScrolling,
  });

  @override
  TargetPlatform getPlatform(BuildContext context) =>
      delegate.getPlatform(context);

  @override
  Set<PointerDeviceKind> get dragDevices => delegate.dragDevices;

  @override
  MultitouchDragStrategy getMultitouchDragStrategy(BuildContext context) =>
      delegate.getMultitouchDragStrategy(context);

  @override
  Set<LogicalKeyboardKey> get pointerAxisModifiers =>
      delegate.pointerAxisModifiers;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => delegate.buildScrollbar(context, child, details);

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => delegate.buildOverscrollIndicator(context, child, details);

  @override
  GestureVelocityTrackerBuilder velocityTrackerBuilder(BuildContext context) =>
      delegate.velocityTrackerBuilder(context);

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      StableSelectionScrollPhysics(
        parent: delegate.getScrollPhysics(context),
        suppressImplicitScrolling: suppressImplicitScrolling,
      );

  @override
  bool shouldNotify(covariant _StableSelectionScrollBehavior oldDelegate) {
    return !identical(
          oldDelegate.suppressImplicitScrolling,
          suppressImplicitScrolling,
        ) ||
        oldDelegate.delegate.runtimeType != delegate.runtimeType ||
        oldDelegate.delegate.shouldNotify(delegate);
  }
}

/// 指针按住并越出盒子边缘时，沿 [axis] 以封顶速度滚动 [controller]，
/// 并把选区延伸到新露出的文本。指针停在边缘外也会继续，直到内容尽头。
///
/// 拖选期间吞掉子树的 `showOnScreen`，避免请求继续冒泡到外层列表或
/// PageView，和盒子自己的滚动对打。
class StableEdgeSelection extends StatefulWidget {
  final ScrollController controller;
  final Axis axis;
  final Widget child;

  const StableEdgeSelection({
    super.key,
    required this.controller,
    required this.child,
    this.axis = Axis.vertical,
  });

  @override
  State<StableEdgeSelection> createState() => _StableEdgeSelectionState();
}

enum _SelectionDragEdge { auto, start, end }

class _StableEdgeSelectionState extends State<StableEdgeSelection>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final GlobalKey _gateKey = GlobalKey();
  final ValueNotifier<bool> _pointerActive = ValueNotifier<bool>(false);
  int? _pointer;
  PointerDeviceKind? _pointerKind;
  Offset? _position;
  int? _anchorOffset;
  _SelectionDragEdge _dragEdge = _SelectionDragEdge.auto;
  Duration _lastTick = Duration.zero;
  bool _blockShowOnScreen = false;

  // 聚焦期间的轻量全局观察（仅触控/手写笔）：用于捕捉落在根 Overlay 选区水滴手柄上的拖拽。
  // Android 拖动左水滴手柄向上越出输入框顶边时，PointerDown 命中在根 Overlay 而非本子树，
  // 且框架只更新 baseOffset 而 _scheduleShowCaretOnScreen 仍死盯底部的 extentOffset，
  // 导致视口反复被拉回底部。通过观察「本框聚焦 + 触控水滴手柄拖动」即时接管。
  bool _hasFocus = false;
  bool _globalWatcherAttached = false;
  TextEditingController? _watchedController;
  TextSelection? _lastObservedSelection;
  int? _candidatePointer;
  PointerDeviceKind? _candidateKind;
  Offset? _candidatePosition;

  bool _isTouchLike(PointerDeviceKind? kind) => switch (kind) {
    PointerDeviceKind.touch ||
    PointerDeviceKind.stylus ||
    PointerDeviceKind.invertedStylus => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _detachFocusWatchers();
    _stopTracking();
    _pointerActive.dispose();
    _ticker.dispose();
    super.dispose();
  }

  void _onFocusChange(bool hasFocus) {
    _hasFocus = hasFocus;
    if (hasFocus) {
      _attachFocusWatchers();
    } else {
      _detachFocusWatchers();
      if (_pointer != null) _stopTracking();
    }
  }

  void _attachFocusWatchers() {
    if (!mounted) return;
    if (!_globalWatcherAttached) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
      _globalWatcherAttached = true;
    }
    _syncWatchedController();
  }

  void _detachFocusWatchers() {
    if (_globalWatcherAttached) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
      _globalWatcherAttached = false;
    }
    _watchedController?.removeListener(_onControllerChanged);
    _watchedController = null;
    _lastObservedSelection = null;
    _candidatePointer = null;
    _candidateKind = null;
    _candidatePosition = null;
  }

  void _syncWatchedController() {
    if (!mounted) return;
    final editable = _findEditableText(context as Element);
    final controller = editable?.widget.controller;
    if (identical(controller, _watchedController)) return;
    _watchedController?.removeListener(_onControllerChanged);
    _watchedController = controller;
    _lastObservedSelection = controller?.selection;
    _watchedController?.addListener(_onControllerChanged);
  }

  _SelectionDragEdge? _hitTestSelectionHandle(
    Offset globalPos,
    TextSelection selection,
  ) {
    if (!selection.isValid || selection.isCollapsed) return null;
    final editable = _findEditableText(context as Element);
    final render = editable?.renderEditable;
    if (editable == null ||
        render == null ||
        !render.attached ||
        !render.hasSize) {
      return null;
    }
    final endpoints = render.getEndpointsForSelection(selection);
    if (endpoints.isEmpty) return null;

    // Android/iOS 水滴手柄绘制在选区端点文字基线正下方，热区约 48×48，
    // 中心大致在 endpoint.point 下方约 16px 处。
    const maxHandleDist = 52.0;
    final startGlobal = render.localToGlobal(endpoints.first.point);
    final endGlobal = render.localToGlobal(endpoints.last.point);
    final startCenter = startGlobal + const Offset(0, 16);
    final endCenter = endGlobal + const Offset(0, 16);
    final distStart = (globalPos - startCenter).distance;
    final distEnd = (globalPos - endCenter).distance;

    if (distStart <= maxHandleDist && distStart <= distEnd) {
      return _SelectionDragEdge.start;
    }
    if (distEnd <= maxHandleDist) {
      return _SelectionDragEdge.end;
    }
    return null;
  }

  void _onGlobalPointer(PointerEvent event) {
    if (!_hasFocus || !mounted) return;
    if (event is PointerDownEvent) {
      // 仅触控/手写笔才有 Overlay 水滴手柄；鼠标/触控板绝不进入此路径
      if (!_isTouchLike(event.kind)) return;
      // 若 PointerDown 落在框内，局部 Listener 会走 _onPointerDown，这里只处理框外指针（如 Overlay 水滴手柄）
      if (_pointer == event.pointer) return;
      _syncWatchedController();
      final currentSel = _watchedController?.selection;
      if (currentSel != null && currentSel.isValid && !currentSel.isCollapsed) {
        final hitEdge = _hitTestSelectionHandle(event.position, currentSel);
        if (hitEdge != null) {
          _candidatePointer = null;
          _candidateKind = null;
          _candidatePosition = null;
          _engageHandleTracking(
            pointer: event.pointer,
            kind: event.kind,
            position: event.position,
            edge: hitEdge,
          );
          return;
        }
        _candidatePointer = event.pointer;
        _candidateKind = event.kind;
        _candidatePosition = event.position;
        _lastObservedSelection = currentSel;
      } else {
        _candidatePointer = null;
        _candidateKind = null;
        _candidatePosition = null;
      }
      return;
    }

    if (event.pointer == _candidatePointer) {
      if (event is PointerUpEvent || event is PointerCancelEvent) {
        _candidatePointer = null;
        _candidateKind = null;
        _candidatePosition = null;
      } else if (event is PointerMoveEvent || event is PointerHoverEvent) {
        _candidatePosition = event.position;
      }
    }
  }

  void _onControllerChanged() {
    final controller = _watchedController;
    if (controller == null || !mounted) return;
    final next = controller.selection;
    final prev = _lastObservedSelection;
    _lastObservedSelection = next;

    if (!next.isValid) return;

    // 1. 已有外部触控候选指针（Overlay 水滴手柄）按下：通过哪一端发生变化精确识别 Start / End 手柄
    if (_pointer == null &&
        _candidatePointer != null &&
        _candidatePosition != null &&
        _isTouchLike(_candidateKind) &&
        prev != null &&
        prev.isValid &&
        prev != next) {
      final baseChanged = next.baseOffset != prev.baseOffset;
      final extentChanged = next.extentOffset != prev.extentOffset;
      if (baseChanged && !extentChanged) {
        _engageHandleTracking(
          pointer: _candidatePointer!,
          kind: _candidateKind!,
          position: _candidatePosition!,
          edge: _SelectionDragEdge.start,
        );
      } else if (extentChanged && !baseChanged) {
        _engageHandleTracking(
          pointer: _candidatePointer!,
          kind: _candidateKind!,
          position: _candidatePosition!,
          edge: _SelectionDragEdge.end,
        );
      }
      return;
    }

    // 2. 触控追踪中：若尚未锁定拖动端点，根据选区实际变动端自动对齐
    if (_pointer != null &&
        _isTouchLike(_pointerKind) &&
        _dragEdge == _SelectionDragEdge.auto &&
        prev != null &&
        prev.isValid &&
        prev != next) {
      if (next.baseOffset != prev.baseOffset &&
          next.extentOffset == prev.extentOffset) {
        _dragEdge = _SelectionDragEdge.start;
      } else if (next.extentOffset != prev.extentOffset &&
          next.baseOffset == prev.baseOffset) {
        _dragEdge = _SelectionDragEdge.end;
      }
    }
  }

  void _engageHandleTracking({
    required int pointer,
    required PointerDeviceKind kind,
    required Offset position,
    required _SelectionDragEdge edge,
  }) {
    _stopTracking();
    _pointer = pointer;
    _pointerKind = kind;
    _position = position;
    _dragEdge = edge;
    _lastTick = Duration.zero;
    _pointerActive.value = true;
    _setBlocking(true);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _ticker.start();
  }

  void _stopTracking() {
    if (_pointer != null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    }
    _pointer = null;
    _pointerKind = null;
    _position = null;
    _anchorOffset = null;
    _dragEdge = _SelectionDragEdge.auto;
    _pointerActive.value = false;
    _ticker.stop();
    _setBlocking(false);
  }

  /// 直接改渲染对象，不 setState。拖选中重建 TextField 会拆掉手势，
  /// 选区停在半路。通过 [_gateKey] 精准定位门控节点，不受外层 Focus/Semantics 包装影响。
  void _setBlocking(bool value) {
    if (_blockShowOnScreen == value) return;
    _blockShowOnScreen = value;
    if (!mounted) return;
    final gate = _gateKey.currentContext?.findRenderObject();
    if (gate is _RenderShowOnScreenGate) {
      gate.block = value;
    }
  }

  bool _accepts(PointerDownEvent event) {
    return switch (event.kind) {
      PointerDeviceKind.touch ||
      PointerDeviceKind.stylus ||
      PointerDeviceKind.invertedStylus => true,
      PointerDeviceKind.mouse ||
      PointerDeviceKind.trackpad ||
      PointerDeviceKind.unknown => event.buttons == kPrimaryButton,
    };
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_accepts(event)) return;
    _candidatePointer = null;
    _candidateKind = null;
    _candidatePosition = null;
    _stopTracking();
    _syncWatchedController();
    final isTouch = _isTouchLike(event.kind);
    final currentSel = _watchedController?.selection;
    final hitEdge = isTouch && currentSel != null
        ? _hitTestSelectionHandle(event.position, currentSel)
        : null;
    _pointer = event.pointer;
    _pointerKind = event.kind;
    _position = event.position;
    _anchorOffset = _offsetAt(event.position);
    _dragEdge = hitEdge ?? _SelectionDragEdge.auto;
    _lastTick = Duration.zero;
    _pointerActive.value = true;
    _setBlocking(true);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _ticker.start();
  }

  void _onPointer(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _stopTracking();
      return;
    }
    if (event is PointerMoveEvent || event is PointerHoverEvent) {
      _position = event.position;
    }
  }

  void _onTick(Duration elapsed) {
    final pointer = _position;
    final dt = elapsed - _lastTick;
    _lastTick = elapsed;
    if (!mounted || pointer == null || dt <= Duration.zero) return;

    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(Offset(box.size.width, box.size.height)),
    );

    final overshoot = _overshoot(rect, pointer);
    if (overshoot == null) return;

    final seconds = dt.inMicroseconds / Duration.microsecondsPerSecond;
    final step = _edgeScrollStep(overshoot.distance, seconds);
    if (step <= 0) return;

    _scrollBy(overshoot.towardEnd ? step : -step);
    _extendSelection(rect, overshoot.towardEnd);
  }

  _EdgeOvershoot? _overshoot(Rect rect, Offset pointer) {
    final reversed = widget.controller.hasClients
        ? axisDirectionIsReversed(widget.controller.position.axisDirection)
        : false;
    // 移动端拖动左水滴手柄时手指按在手柄球体上（略低于文字基线），
    // 给上边缘预留 10px 触发带，手指顶到输入框上沿即可顺滑向上滚屏。
    final topInset =
        _isTouchLike(_pointerKind) && _dragEdge == _SelectionDragEdge.start
        ? 10.0
        : 0.0;
    if (widget.axis == Axis.vertical) {
      if (pointer.dy > rect.bottom) {
        return _EdgeOvershoot(
          distance: pointer.dy - rect.bottom,
          towardEnd: !reversed,
        );
      }
      final topEdge = rect.top + topInset;
      if (pointer.dy < topEdge) {
        return _EdgeOvershoot(
          distance: topEdge - pointer.dy,
          towardEnd: reversed,
        );
      }
      return null;
    }
    if (pointer.dx > rect.right) {
      return _EdgeOvershoot(
        distance: pointer.dx - rect.right,
        towardEnd: !reversed,
      );
    }
    if (pointer.dx < rect.left) {
      return _EdgeOvershoot(
        distance: rect.left - pointer.dx,
        towardEnd: reversed,
      );
    }
    return null;
  }

  void _scrollBy(double delta) {
    final controller = widget.controller;
    if (!controller.hasClients || !controller.position.hasContentDimensions) {
      return;
    }
    final position = controller.position;
    final target = (position.pixels + delta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((target - position.pixels).abs() < 0.5) return;
    position.jumpTo(target);
  }

  void _extendSelection(Rect rect, bool towardEnd) {
    final editable = _findEditableText(context as Element);
    if (editable == null || !editable.mounted) return;
    final render = editable.renderEditable;
    if (!render.attached || !render.hasSize) return;

    final edge = widget.axis == Axis.vertical
        ? Offset(rect.center.dx, towardEnd ? rect.bottom - 2 : rect.top + 2)
        : Offset(towardEnd ? rect.right - 2 : rect.left + 2, rect.center.dy);
    final value = editable.textEditingValue;
    var target = render.getPositionForPoint(edge).offset;
    final scroll = widget.controller;
    if (scroll.hasClients && scroll.position.hasContentDimensions) {
      final pixels = scroll.position.pixels;
      // 命中测试贴不住盒子内边距里的最后几个字符，滚到底后收到文档边界。
      if (towardEnd && pixels >= scroll.position.maxScrollExtent - 0.5) {
        target = value.text.length;
      } else if (!towardEnd &&
          pixels <= scroll.position.minScrollExtent + 0.5) {
        target = 0;
      }
    }
    final selection = value.selection;
    if (!selection.isValid) {
      final base = _anchorOffset ?? target;
      if (base == target) return;
      editable.userUpdateTextEditingValue(
        value.copyWith(
          selection: TextSelection(baseOffset: base, extentOffset: target),
        ),
        SelectionChangedCause.drag,
      );
      return;
    }

    // 1. 触控拖动左水滴手柄（Start Handle）：保持 extentOffset 不动，向顶部平滑延伸 baseOffset
    if (_isTouchLike(_pointerKind) && _dragEdge == _SelectionDragEdge.start) {
      if (towardEnd) return;
      if (target >= selection.baseOffset || target >= selection.extentOffset) {
        return;
      }
      editable.userUpdateTextEditingValue(
        value.copyWith(selection: selection.copyWith(baseOffset: target)),
        SelectionChangedCause.drag,
      );
      return;
    }

    // 2. 移动端触控长按选词（初始为正向 base < extent）后直接向上越出顶边：
    //    不再因符号反转而拒绝延伸，直接把 baseOffset 向上推至新露出的文字（保持 base <= extent）。
    if (_isTouchLike(_pointerKind) &&
        !towardEnd &&
        !selection.isCollapsed &&
        selection.baseOffset < selection.extentOffset &&
        target < selection.baseOffset) {
      editable.userUpdateTextEditingValue(
        value.copyWith(selection: selection.copyWith(baseOffset: target)),
        SelectionChangedCause.drag,
      );
      return;
    }

    if (target == selection.extentOffset) return;

    final base = selection.baseOffset;
    final nextDistance = (target - base).abs();
    final currentDistance = (selection.extentOffset - base).abs();
    if (nextDistance <= currentDistance) return;
    if (!selection.isCollapsed &&
        (target - base).sign != (selection.extentOffset - base).sign) {
      return;
    }

    editable.userUpdateTextEditingValue(
      value.copyWith(selection: selection.copyWith(extentOffset: target)),
      SelectionChangedCause.drag,
    );
  }

  int? _offsetAt(Offset global) {
    final editable = _findEditableText(context as Element);
    final render = editable?.renderEditable;
    if (editable == null ||
        render == null ||
        !render.attached ||
        !render.hasSize) {
      return null;
    }
    return render.getPositionForPoint(global).offset;
  }

  EditableTextState? _findEditableText(Element element) {
    EditableTextState? found;
    element.visitChildren((child) {
      if (found != null) return;
      if (child is StatefulElement && child.state is EditableTextState) {
        found = child.state as EditableTextState;
        return;
      }
      found = _findEditableText(child);
    });
    return found;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onFocusChange: _onFocusChange,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        child: ScrollConfiguration(
          behavior: _StableSelectionScrollBehavior(
            delegate: ScrollConfiguration.of(context),
            suppressImplicitScrolling: _pointerActive,
          ),
          child: _ShowOnScreenGate(
            key: _gateKey,
            block: _blockShowOnScreen,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _EdgeOvershoot {
  final double distance;
  final bool towardEnd;
  const _EdgeOvershoot({required this.distance, required this.towardEnd});
}

class _ShowOnScreenGate extends SingleChildRenderObjectWidget {
  final bool block;

  const _ShowOnScreenGate({
    super.key,
    required this.block,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderShowOnScreenGate(block: block);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderShowOnScreenGate renderObject,
  ) {
    renderObject.block = block;
  }
}

class _RenderShowOnScreenGate extends RenderProxyBox {
  _RenderShowOnScreenGate({required this._block});

  bool _block;
  set block(bool value) {
    if (_block == value) return;
    _block = value;
  }

  bool get block => _block;

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    if (_block && descendant != null) return;
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }
}

/// 高度受限的只读文本：内部滚动不再把 `showOnScreen` 传给外层列表。
class BoundedSelectableText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final double maxHeight;

  const BoundedSelectableText({
    super.key,
    required this.text,
    required this.style,
    required this.maxHeight,
  });

  @override
  State<BoundedSelectableText> createState() => _BoundedSelectableTextState();
}

class _BoundedSelectableTextState extends State<BoundedSelectableText> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StableEdgeSelection(
      controller: _controller,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: SingleChildScrollView(
          controller: _controller,
          physics: const StableSelectionScrollPhysics(),
          child: SelectableText(
            widget.text,
            style: widget.style,
            scrollPhysics: const StableSelectionScrollPhysics(),
          ),
        ),
      ),
    );
  }
}
