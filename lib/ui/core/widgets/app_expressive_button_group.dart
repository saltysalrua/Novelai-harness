import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';

/// [AppExpressiveButtonGroup] 中的单个交互条目描述（纯数据，零业务耦合）
class AppExpressiveGroupItem {
  /// 可选测试/定位 Key
  final Key? key;

  /// 图标或自定义子内容
  final Widget child;

  /// 点击回调（为 null 时视为禁用态）
  final VoidCallback? onTap;

  /// 可选长按回调
  final VoidCallback? onLongPress;

  /// 悬浮/长按提示文本
  final String? tooltip;

  /// 无障碍语义标签
  final String? semanticsLabel;

  /// 静息宽度（逻辑像素 dp）；缺省等于组高度（正圆/正方形按钮）
  final double? width;

  /// 是否处于选中/激活态
  final bool isSelected;

  /// 自定义静息背景色（为 null 时按选中态自动取色）
  final Color? backgroundColor;

  /// 自定义选中背景色（为 null 时默认取 `colors.primaryTint`）
  final Color? selectedBackgroundColor;

  const AppExpressiveGroupItem({
    this.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.tooltip,
    this.semanticsLabel,
    this.width,
    this.isSelected = false,
    this.backgroundColor,
    this.selectedBackgroundColor,
  });

  bool get isEnabled => onTap != null || onLongPress != null;
}

/// M3 Expressive × 3D 液态触感融合按钮组（主从双弹簧推挤 + 圆角形变 + 横扫滑选）
///
/// 交互物理（独立于玻璃效果开关，仅受「减少动画」控制）：
/// 1. **主从推挤（Actor / Reactor）**：按压项沿主轴微扩（默认 1.12×）并将圆角收紧至
///    [AppPressShape.pressedCorner]；左右邻居由更软弹的弹簧（stiffness 60, damping 0.45）
///    让出空间、整组总宽严格守恒，松手后邻居微过冲回弹；
/// 2. **融合 3D 微倾**：按压同时叠加基于触点坐标的轻量 3D 透视微倾，延续应用触感语言；
/// 3. **75% 最小按压阈值**：快点轻触同样完整打出按压幅度后再回正；
/// 4. **横扫滑选 + 间隙粘滞命中**：开启 [enableSweepPress] 后按住手指横扫可无缝切换按压项并伴随逐格轻触感。
class AppExpressiveButtonGroup extends StatefulWidget {
  final List<AppExpressiveGroupItem> items;

  /// 按钮统一高度（逻辑像素 dp），默认 36.0
  final double height;

  /// 相邻按钮静息间距，默认 [AppSpacing.xs] (4.0)
  final double gap;

  /// 静息圆角半径，默认 [AppRadius.pill]（自动夹至高度一半形成正圆/药丸）
  final double restingRadius;

  /// 选中态圆角半径（为 null 时沿用 [restingRadius]；可传入更紧圆角以表达“状态即形状”）
  final double? selectedRadius;

  /// 按压时最大 3D 微倾角（度），默认 6.5；传 0 关闭 3D 倾斜
  final double maxTiltDeg;

  /// 是否允许按住横向扫过兄弟项切换按压并松手触发，默认 true
  final bool enableSweepPress;

  /// 触发点击时的触感档位，默认 [AppHapticTier.light]
  final AppHapticTier hapticTier;

  const AppExpressiveButtonGroup({
    super.key,
    required this.items,
    this.height = 36.0,
    this.gap = AppSpacing.xs,
    this.restingRadius = AppRadius.pill,
    this.selectedRadius,
    this.maxTiltDeg = 6.5,
    this.enableSweepPress = true,
    this.hapticTier = AppHapticTier.light,
  });

  @override
  State<AppExpressiveButtonGroup> createState() =>
      _AppExpressiveButtonGroupState();
}

class _SlotSpring {
  final AnimationController press;
  final AnimationController shove;
  bool pendingRelease = false;
  double targetRotX = 0.0;
  double targetRotY = 0.0;

  _SlotSpring({required TickerProvider vsync})
    : press = AnimationController.unbounded(vsync: vsync, value: 0.0),
      shove = AnimationController.unbounded(vsync: vsync, value: 0.0);

  void dispose() {
    press.dispose();
    shove.dispose();
  }
}

class _AppExpressiveButtonGroupState extends State<AppExpressiveButtonGroup>
    with TickerProviderStateMixin {
  final List<_SlotSpring> _slots = <_SlotSpring>[];
  late Listenable _mergedListenable;

  int? _activePointer;
  int? _pressedIndex;
  int? _hoveredIndex;
  bool _longPressTriggered = false;
  bool _reduceMotion = false;
  Offset _pointerDownGlobal = Offset.zero;
  bool _insideScrollable = false;

  @override
  void initState() {
    super.initState();
    _syncSlotCount(widget.items.length);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    _insideScrollable = Scrollable.maybeOf(context) != null;
    if (_reduceMotion) {
      _resetAllImmediate();
    }
  }

  @override
  void didUpdateWidget(covariant AppExpressiveButtonGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.length != _slots.length) {
      _pressedIndex = null;
      _activePointer = null;
      _hoveredIndex = null;
      _syncSlotCount(widget.items.length);
    }
  }

  @override
  void dispose() {
    for (final slot in _slots) {
      slot.dispose();
    }
    _slots.clear();
    super.dispose();
  }

  void _syncSlotCount(int count) {
    while (_slots.length > count) {
      _slots.removeLast().dispose();
    }
    while (_slots.length < count) {
      final idx = _slots.length;
      final slot = _SlotSpring(vsync: this);
      slot.press.addListener(() => _onSlotPressTick(idx));
      _slots.add(slot);
    }
    _mergedListenable = Listenable.merge([
      for (final slot in _slots) ...[slot.press, slot.shove],
    ]);
  }

  void _onSlotPressTick(int index) {
    if (index < 0 || index >= _slots.length) return;
    final slot = _slots[index];
    if (slot.pendingRelease &&
        slot.press.value >= AppExpressiveSprings.pressReleaseThreshold) {
      slot.pendingRelease = false;
      _animateRelease(slot);
    }
  }

  void _resetAllImmediate() {
    _activePointer = null;
    _pressedIndex = null;
    for (final slot in _slots) {
      slot.pendingRelease = false;
      slot.press.value = 0.0;
      slot.shove.value = 0.0;
      slot.targetRotX = 0.0;
      slot.targetRotY = 0.0;
    }
  }

  void _animatePress(_SlotSpring slot) {
    if (_reduceMotion) {
      slot.press.value = 0.0;
      slot.shove.value = 0.0;
      return;
    }
    slot.pendingRelease = false;
    slot.press.animateWith(
      SpringSimulation(
        AppExpressiveSprings.actorPress,
        slot.press.value,
        1.0,
        slot.press.velocity,
      ),
    );
    slot.shove.animateWith(
      SpringSimulation(
        AppExpressiveSprings.reactorShove,
        slot.shove.value,
        1.0,
        slot.shove.velocity,
      ),
    );
  }

  void _requestRelease(_SlotSpring slot) {
    if (_reduceMotion) {
      slot.press.value = 0.0;
      slot.shove.value = 0.0;
      return;
    }
    if (slot.press.value < AppExpressiveSprings.pressReleaseThreshold &&
        slot.press.isAnimating) {
      slot.pendingRelease = true;
      return;
    }
    slot.pendingRelease = false;
    _animateRelease(slot);
  }

  void _animateRelease(_SlotSpring slot) {
    slot.press.animateWith(
      SpringSimulation(
        AppExpressiveSprings.actorPress,
        slot.press.value,
        0.0,
        slot.press.velocity,
      ),
    );
    slot.shove.animateWith(
      SpringSimulation(
        AppExpressiveSprings.reactorShove,
        slot.shove.value,
        0.0,
        slot.shove.velocity,
      ),
    );
  }

  List<double> _baseWidths() => [
    for (final item in widget.items) item.width ?? widget.height,
  ];

  /// 根据当前各槽位 `press` / `shove` 值计算每一项的起止坐标（总宽严格守恒）。
  ///
  /// 遵循 MaterialGlass `motion.md §3 & §10`：
  /// - 按压项沿主轴增长 `growth`，空间由相邻左右项按 `shove` 让出；
  /// - 邻居未让出前先轻微挤压间隙，松手时 `shove` 允许负向微过冲实现弹性回弹。
  List<({double left, double width})> _computeLayoutMetrics(
    List<double> baseWidths,
  ) {
    final n = baseWidths.length;
    if (n == 0) return const [];
    final gap = widget.gap;
    final totalBaseWidth =
        baseWidths.fold<double>(0.0, (sum, w) => sum + w) + gap * (n - 1);
    if (_reduceMotion) {
      var x = 0.0;
      return [
        for (var i = 0; i < n; i++)
          () {
            final left = x;
            final w = baseWidths[i];
            x += w + gap;
            return (left: left, width: w);
          }(),
      ];
    }

    // 每项的静态起止边界
    final restLefts = List<double>.filled(n, 0.0);
    var cursor = 0.0;
    for (var i = 0; i < n; i++) {
      restLefts[i] = cursor;
      cursor += baseWidths[i] + gap;
    }

    // 计算每项实际宽度：自身按压生长（>= 0），扣除左右邻居按压通过 shove 借走的空间
    final actualWidths = List<double>.from(baseWidths);
    final centerShifts = List<double>.filled(n, 0.0);

    for (var i = 0; i < n; i++) {
      final slot = _slots[i];
      final pressVal = slot.press.value.clamp(0.0, 1.25);
      // reactor shove 刻意不截断 < 0，让松手时邻居能回弹微过冲
      final shoveVal = slot.shove.value.clamp(-0.35, 1.25);
      if (pressVal == 0.0 && shoveVal == 0.0) continue;

      final maxGrowth = math.min(
        baseWidths[i] * (AppPressShape.pressGrowthScale - 1.0),
        10.0,
      );
      final selfGrow = maxGrowth * pressVal;
      actualWidths[i] += selfGrow;

      final hasLeft = i > 0;
      final hasRight = i < n - 1;
      if (hasLeft && hasRight) {
        final takeEach = (maxGrowth * 0.5) * shoveVal;
        actualWidths[i - 1] = math.max(16.0, actualWidths[i - 1] - takeEach);
        actualWidths[i + 1] = math.max(16.0, actualWidths[i + 1] - takeEach);
        centerShifts[i - 1] -= takeEach * 0.5;
        centerShifts[i + 1] += takeEach * 0.5;
      } else if (hasLeft) {
        final take = maxGrowth * shoveVal;
        actualWidths[i - 1] = math.max(16.0, actualWidths[i - 1] - take);
        centerShifts[i - 1] -= take * 0.5;
        centerShifts[i] -= selfGrow * 0.5;
      } else if (hasRight) {
        final take = maxGrowth * shoveVal;
        actualWidths[i + 1] = math.max(16.0, actualWidths[i + 1] - take);
        centerShifts[i + 1] += take * 0.5;
        centerShifts[i] += selfGrow * 0.5;
      }
    }

    // 由中心与偏移还原边界并夹在总宽范围内，保证总宽守恒不撑破外层容器
    return [
      for (var i = 0; i < n; i++)
        () {
          final restCenter = restLefts[i] + baseWidths[i] * 0.5;
          final w = actualWidths[i];
          final center = restCenter + centerShifts[i];
          final left = (center - w * 0.5)
              .clamp(0.0, math.max(0.0, totalBaseWidth - w))
              .toDouble();
          return (left: left, width: w);
        }(),
    ];
  }

  /// 粘滞命中测试：优先检测当前已按住项（含半个 gap），避免在接缝处横扫抖动
  int? _hitTestSlot(Offset localPos, List<double> baseWidths) {
    if (localPos.dy < -16.0 || localPos.dy > widget.height + 16.0) {
      return null;
    }
    final metrics = _computeLayoutMetrics(baseWidths);
    final halfGap = widget.gap * 0.5 + 1.0;

    final current = _pressedIndex;
    if (current != null && current >= 0 && current < metrics.length) {
      final m = metrics[current];
      if (localPos.dx >= m.left - halfGap &&
          localPos.dx <= m.left + m.width + halfGap) {
        return current;
      }
    }

    for (var i = 0; i < metrics.length; i++) {
      final m = metrics[i];
      if (localPos.dx >= m.left - halfGap &&
          localPos.dx <= m.left + m.width + halfGap) {
        return i;
      }
    }
    return null;
  }

  void _updateTiltForSlot(int index, Offset localPos, List<double> baseWidths) {
    if (widget.maxTiltDeg <= 0.0 || _reduceMotion) return;
    final metrics = _computeLayoutMetrics(baseWidths);
    if (index < 0 || index >= metrics.length) return;
    final m = metrics[index];
    final nx = (((localPos.dx - m.left) / m.width) * 2.0 - 1.0).clamp(
      -1.0,
      1.0,
    );
    final ny = ((localPos.dy / widget.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final maxRad = widget.maxTiltDeg * math.pi / 180.0;
    _slots[index]
      ..targetRotY = -nx * maxRad
      ..targetRotX = ny * maxRad;
  }

  void _handlePointerDown(PointerDownEvent event, List<double> baseWidths) {
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }
    if (_activePointer != null) return;
    final hit = _hitTestSlot(event.localPosition, baseWidths);
    if (hit == null || !widget.items[hit].isEnabled) return;

    _activePointer = event.pointer;
    _pointerDownGlobal = event.position;
    _pressedIndex = hit;
    _longPressTriggered = false;
    _updateTiltForSlot(hit, event.localPosition, baseWidths);
    _animatePress(_slots[hit]);
  }

  void _handlePointerMove(PointerMoveEvent event, List<double> baseWidths) {
    if (_activePointer != event.pointer) return;

    if (_insideScrollable &&
        (event.position - _pointerDownGlobal).distance > kTouchSlop * 2.0 &&
        (event.position.dy - _pointerDownGlobal.dy).abs() >
            (event.position.dx - _pointerDownGlobal.dx).abs()) {
      _cancelActivePress();
      return;
    }

    final hit = _hitTestSlot(event.localPosition, baseWidths);
    if (!widget.enableSweepPress) {
      if (hit != _pressedIndex) {
        _cancelActivePress();
      } else if (hit != null) {
        _updateTiltForSlot(hit, event.localPosition, baseWidths);
      }
      return;
    }

    if (hit != _pressedIndex) {
      final prev = _pressedIndex;
      if (prev != null && prev >= 0 && prev < _slots.length) {
        _requestRelease(_slots[prev]);
      }
      if (hit != null && widget.items[hit].isEnabled) {
        _pressedIndex = hit;
        _updateTiltForSlot(hit, event.localPosition, baseWidths);
        _animatePress(_slots[hit]);
        AppHaptics.selection();
      } else {
        _pressedIndex = null;
      }
    } else if (hit != null) {
      _updateTiltForSlot(hit, event.localPosition, baseWidths);
    }
  }

  void _handlePointerUp(PointerUpEvent event, List<double> baseWidths) {
    if (_activePointer != event.pointer) return;
    final chosen =
        _pressedIndex ?? _hitTestSlot(event.localPosition, baseWidths);
    final suppressTap = _longPressTriggered;
    _activePointer = null;
    _longPressTriggered = false;
    if (_pressedIndex != null &&
        _pressedIndex! >= 0 &&
        _pressedIndex! < _slots.length) {
      _requestRelease(_slots[_pressedIndex!]);
    }
    _pressedIndex = null;

    if (!suppressTap &&
        chosen != null &&
        chosen >= 0 &&
        chosen < widget.items.length) {
      final item = widget.items[chosen];
      if (item.onTap != null) {
        AppHaptics.trigger(widget.hapticTier);
        item.onTap!();
      }
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (_activePointer != event.pointer) return;
    _cancelActivePress();
  }

  void _cancelActivePress() {
    _activePointer = null;
    final prev = _pressedIndex;
    _pressedIndex = null;
    if (prev != null && prev >= 0 && prev < _slots.length) {
      _requestRelease(_slots[prev]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();

    final baseWidths = _baseWidths();
    final totalWidth =
        baseWidths.fold<double>(0.0, (sum, w) => sum + w) +
        widget.gap * (items.length - 1);
    final maxRestingRadius = math.min(
      widget.restingRadius,
      widget.height * 0.5,
    );
    final pressedCorner = AppPressShape.pressedCorner(widget.height);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _handlePointerDown(e, baseWidths),
      onPointerMove: (e) => _handlePointerMove(e, baseWidths),
      onPointerUp: (e) => _handlePointerUp(e, baseWidths),
      onPointerCancel: _handlePointerCancel,
      child: SizedBox(
        width: totalWidth,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _mergedListenable,
          builder: (context, _) {
            final metrics = _computeLayoutMetrics(baseWidths);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < items.length; i++)
                  _buildSlot(
                    context,
                    index: i,
                    item: items[i],
                    left: metrics[i].left,
                    width: metrics[i].width,
                    maxRestingRadius: maxRestingRadius,
                    pressedCorner: pressedCorner,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSlot(
    BuildContext context, {
    required int index,
    required AppExpressiveGroupItem item,
    required double left,
    required double width,
    required double maxRestingRadius,
    required double pressedCorner,
  }) {
    final slot = _slots[index];
    final pressT = _reduceMotion ? 0.0 : slot.press.value.clamp(0.0, 1.25);
    final selectedRestRadius = widget.selectedRadius != null
        ? math.min(widget.selectedRadius!, widget.height * 0.5)
        : maxRestingRadius;
    final restRadius = item.isSelected ? selectedRestRadius : maxRestingRadius;
    final currentRadius =
        (restRadius + (pressedCorner - restRadius) * pressT.clamp(0.0, 1.0))
            .clamp(0.0, widget.height * 0.5);
    final isHovered = _hoveredIndex == index && item.isEnabled;

    final Color bg;
    if (item.isSelected) {
      bg = item.selectedBackgroundColor ?? context.colors.primaryTint;
    } else if (item.backgroundColor != null) {
      bg = item.backgroundColor!;
    } else if (pressT > 0.05) {
      bg = context.colors.textPrimary.withValues(alpha: AppOpacity.tintSubtle);
    } else if (isHovered) {
      bg = context.ghostHoverColor;
    } else {
      bg = Colors.transparent;
    }

    // 融合按压微倾 + 垂直轻扩，与主轴推挤形成立体饱满的液态按压手感
    final scaleY = 1.0 + 0.06 * pressT.clamp(0.0, 1.0);
    final rotX = slot.targetRotX * pressT.clamp(0.0, 1.0);
    final rotY = slot.targetRotY * pressT.clamp(0.0, 1.0);
    final Matrix4 matrix = (rotX == 0.0 && rotY == 0.0)
        ? Matrix4.diagonal3Values(1.0, scaleY, 1.0)
        : (Matrix4.identity()
            ..setEntry(3, 2, AppMotionTilts.perspective)
            ..rotateX(rotX)
            ..rotateY(rotY)
            ..multiply(Matrix4.diagonal3Values(1.0, scaleY, 1.0)));

    Widget buttonBody = Transform(
      alignment: Alignment.center,
      transform: matrix,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(currentRadius),
        ),
        child: SizedBox(
          width: width,
          height: widget.height,
          child: Center(child: item.child),
        ),
      ),
    );

    if (item.onLongPress != null) {
      buttonBody = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () {
          _longPressTriggered = true;
          AppHaptics.medium();
          item.onLongPress!();
        },
        child: buttonBody,
      );
    }

    buttonBody = MouseRegion(
      cursor: item.isEnabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        if (_hoveredIndex != index) setState(() => _hoveredIndex = index);
      },
      onExit: (_) {
        if (_hoveredIndex == index) setState(() => _hoveredIndex = null);
      },
      child: Semantics(
        key: item.key,
        button: true,
        enabled: item.isEnabled,
        selected: item.isSelected,
        label: item.semanticsLabel ?? item.tooltip,
        onTap: item.onTap,
        child: buttonBody,
      ),
    );

    if (item.tooltip != null && item.tooltip!.isNotEmpty) {
      buttonBody = AppTooltip(message: item.tooltip!, child: buttonBody);
    }

    return Positioned(left: left, top: 0, child: buttonBody);
  }
}
