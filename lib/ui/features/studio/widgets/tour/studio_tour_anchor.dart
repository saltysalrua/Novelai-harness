import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 工作台功能导览的高亮锚点标识。
enum StudioTourAnchorId {
  accountStatus,
  engineSwitcher,
  modelSection,
  resolutionPicker,
  seedSection,
  settingsEntry,
  libraryNav,
  libraryHeader,
  chatStage,
  chatSessionsButton,
  chatRewindButton,
  chatNewSessionButton,
  chatPlusButton,
  chatMessageInput,
  chatModelPicker,
  chatContextStatus,
}

/// 单个已解析的导览目标（包含目标上下文与相对遮罩层坐标系的包围盒）。
class ResolvedStudioTourTarget {
  const ResolvedStudioTourTarget({required this.context, required this.rect});

  final BuildContext context;
  final Rect rect;
}

/// 工作台导览锚点注册表：
/// 避免跨组件层层透传十余个 GlobalKey，同时自动过滤隐藏页签、离屏与透明不可见子树。
class StudioTourAnchorRegistry {
  final Map<StudioTourAnchorId, Set<_StudioTourAnchorState>> _entries =
      <StudioTourAnchorId, Set<_StudioTourAnchorState>>{};

  void _register(StudioTourAnchorId id, _StudioTourAnchorState state) {
    final bucket = _entries.putIfAbsent(id, () => <_StudioTourAnchorState>{});
    bucket.add(state);
  }

  void _unregister(StudioTourAnchorId id, _StudioTourAnchorState state) {
    final bucket = _entries[id];
    if (bucket == null) return;
    bucket.remove(state);
    if (bucket.isEmpty) {
      _entries.remove(id);
    }
  }

  /// 查找当前可见且已挂载的目标上下文（可用于滚动前 `Scrollable.ensureVisible`）。
  BuildContext? resolveScrollableContext(StudioTourAnchorId id) {
    final bucket = _entries[id];
    if (bucket == null || bucket.isEmpty) return null;
    for (final state in bucket) {
      if (!state.mounted || !state._tickerEnabled) continue;
      final ctx = state.context;
      if (!_isRenderObjectVisible(ctx.findRenderObject())) continue;
      return ctx;
    }
    return null;
  }

  /// 将目标锚点解析为相对于 [overlayBox] 的可见矩形包围盒（自动裁剪至所属滚动视口）。
  ResolvedStudioTourTarget? resolve(
    StudioTourAnchorId id, {
    required RenderBox overlayBox,
  }) {
    final bucket = _entries[id];
    if (bucket == null || bucket.isEmpty) return null;
    final viewportRect = Offset.zero & overlayBox.size;
    ResolvedStudioTourTarget? fallback;

    for (final state in bucket) {
      if (!state.mounted || !state._tickerEnabled) continue;
      final ctx = state.context;
      final render = ctx.findRenderObject();
      if (render is! RenderBox ||
          !render.attached ||
          !render.hasSize ||
          render.size.isEmpty ||
          !_isRenderObjectVisible(render)) {
        continue;
      }

      var rect = _rectInOverlay(render, overlayBox);
      if (rect.isEmpty || !rect.isFinite) continue;

      // 若目标位于滚动容器内，将高亮框裁剪到最近滚动视口内，防止越界覆盖顶栏或底部操作坞。
      final scrollViewport = _findAncestorScrollViewport(render);
      if (scrollViewport != null && scrollViewport.hasSize) {
        final clipRect = _rectInOverlay(scrollViewport, overlayBox);
        if (!clipRect.isEmpty && clipRect.isFinite) {
          final intersected = rect.intersect(clipRect);
          if (intersected.width >= 8 && intersected.height >= 8) {
            rect = intersected;
          }
        }
      }

      final resolved = ResolvedStudioTourTarget(context: ctx, rect: rect);
      if (rect.overlaps(viewportRect)) {
        return resolved;
      }
      fallback ??= resolved;
    }
    return fallback;
  }

  static Rect _rectInOverlay(RenderBox box, RenderBox overlayBox) {
    final topLeft = overlayBox.globalToLocal(box.localToGlobal(Offset.zero));
    final bottomRight = overlayBox.globalToLocal(
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
    return Rect.fromPoints(topLeft, bottomRight);
  }

  static RenderBox? _findAncestorScrollViewport(RenderObject start) {
    RenderObject? current = start.parent;
    while (current != null) {
      if (current is RenderBox && current is RenderAbstractViewport) {
        return current;
      }
      current = current.parent;
    }
    return null;
  }

  static bool _isRenderObjectVisible(RenderObject? render) {
    if (render == null || !render.attached) return false;
    RenderObject? current = render;
    while (current != null) {
      if (current is RenderOffstage && current.offstage) {
        return false;
      }
      if (current is RenderOpacity && current.opacity <= 0.05) {
        return false;
      }
      if (current is RenderAnimatedOpacity && current.opacity.value <= 0.05) {
        return false;
      }
      current = current.parent;
    }
    return true;
  }
}

/// 通过 InheritedWidget 向整棵工作台子树注入导览锚点注册表。
class StudioTourAnchorScope extends InheritedWidget {
  const StudioTourAnchorScope({
    super.key,
    required this.registry,
    required super.child,
  });

  final StudioTourAnchorRegistry registry;

  /// 使用非订阅读取避免注册表引用不变时引发无关重建。
  static StudioTourAnchorRegistry? maybeOf(BuildContext context) {
    final element = context
        .getElementForInheritedWidgetOfExactType<StudioTourAnchorScope>();
    final widget = element?.widget;
    return widget is StudioTourAnchorScope ? widget.registry : null;
  }

  @override
  bool updateShouldNotify(covariant StudioTourAnchorScope oldWidget) =>
      !identical(registry, oldWidget.registry);
}

/// 声明式导览锚点包装件：仅在存在 [StudioTourAnchorScope] 时轻量注册自身，
/// 在开发者画板或隔离单元测试中零开销透传。
class StudioTourAnchor extends StatefulWidget {
  const StudioTourAnchor({super.key, required this.id, required this.child});

  final StudioTourAnchorId id;
  final Widget child;

  @override
  State<StudioTourAnchor> createState() => _StudioTourAnchorState();
}

class _StudioTourAnchorState extends State<StudioTourAnchor> {
  StudioTourAnchorRegistry? _registry;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final nextRegistry = StudioTourAnchorScope.maybeOf(context);
    if (!identical(_registry, nextRegistry)) {
      _registry?._unregister(widget.id, this);
      _registry = nextRegistry;
      _registry?._register(widget.id, this);
    }
  }

  @override
  void didUpdateWidget(covariant StudioTourAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _registry?._unregister(oldWidget.id, this);
      _registry?._register(widget.id, this);
    }
  }

  @override
  void dispose() {
    _registry?._unregister(widget.id, this);
    _registry = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
