import 'dart:math' as math;

import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/widgets.dart';

import 'package:novelai_harness/ui/core/theme/app_motion.dart';

/// 共享滑动胶囊/卡片指示器动画状态 Mixin。
///
/// 统一封装：
/// - `AnimationController` 与 `CurvedAnimation` 的生命周期管理；
/// - 帧后测量合并 (pending-animate coalescing)，避免同一帧多次触发布局回调丢失动画意图；
/// - 中途改选时的视觉矩形插值捕获 (`currentPillVisualRect`)；
/// - 前沿/后沿双弹簧果冻拉伸与连续跟手拖拽（速度驱动拉伸 + 按压微压缩 + 贴边撞墙微压扁 + 松手无缝双弹簧吸附），
///   拖拽帧循环仅通知局部 `ValueNotifier`，零全局 `setState`；
/// - 滚动条显隐等布局尺寸微调时的在途保护 (scrollbar-shift protection)，
///   动画进行中仅修正终点矩形而不掐断滑移动效。
mixin SlidingPillIndicatorMixin<T extends StatefulWidget>
    on SingleTickerProviderStateMixin<T> {
  late final AnimationController _pillSlideController;
  late CurvedAnimation _pillCurvedAnimation;
  late final ValueNotifier<int> _pillDragTick;
  late Listenable _pillVisualListenable;

  Rect? _pillFromRect;
  Rect? _pillToRect;
  Rect? _pillTrackBounds;
  bool _pillMeasureScheduled = false;
  bool _pillPendingAnimate = false;
  Rect? _pillPendingFromOverride;

  // --- 连续跟手弹性拖拽状态 ---
  bool _isPillDragging = false;
  Rect? _dragVisualRect;
  double _dragVelocityPx = 0.0;
  double _dragAnchorOffsetX = 0.0;

  /// 物理双弹簧果冻拉伸模拟：前沿更硬更快率先冲出，后沿更软稍慢追击收拢。
  static final SpringSimulation _leadingSpring = SpringSimulation(
    AppExpressiveSprings.pillLeading,
    0.0,
    1.0,
    0.0,
  );
  static final SpringSimulation _trailingSpring = SpringSimulation(
    AppExpressiveSprings.pillTrailing,
    0.0,
    1.0,
    0.0,
  );

  /// 弹簧采样物理时长窗口（秒）：在 0.42s 内完成前沿拉伸与后沿落位
  static const double _springSampleSeconds = 0.42;

  /// 初始滑移时长，子类可覆写。
  Duration get pillSlideDuration => AppMotionDurations.elasticPillGlide;

  /// 初始滑移曲线，子类可覆写。
  Curve get pillSlideCurve => AppMotionCurves.linear;

  /// 是否启用前沿/后沿双弹簧果冻拉伸（默认开启，子类可覆写关闭回落统一矩形插值）。
  bool get useElasticPillStretch => true;

  /// 测量目标指示器矩形返回 `null` 时是否清空既有指示器矩形。
  bool get clearPillOnNullTarget => true;

  /// 驱动指示器位置插值与连续拖拽局部重绘的合并 Listenable。
  Listenable get pillAnimation => _pillVisualListenable;

  /// 当前是否正处于连续跟手拖拽态。
  bool get isPillDragging => _isPillDragging;

  /// 当前终点矩形。
  Rect? get pillToRect => _pillToRect;

  /// 是否已测量出有效目标矩形。
  bool get hasPillRect => _pillToRect != null;

  @override
  void initState() {
    super.initState();
    _pillSlideController = AnimationController(
      vsync: this,
      duration: pillSlideDuration,
    );
    _pillCurvedAnimation = CurvedAnimation(
      parent: _pillSlideController,
      curve: pillSlideCurve,
    );
    _pillDragTick = ValueNotifier<int>(0);
    _pillVisualListenable = Listenable.merge([
      _pillCurvedAnimation,
      _pillDragTick,
    ]);
  }

  @override
  void dispose() {
    _pillDragTick.dispose();
    _pillCurvedAnimation.dispose();
    _pillSlideController.dispose();
    super.dispose();
  }

  /// 动态更新滑移时长或曲线（供参数可变的滑动条在 `didUpdateWidget` 中调用）。
  void updatePillAnimation({Duration? duration, Curve? curve}) {
    if (duration != null && _pillSlideController.duration != duration) {
      _pillSlideController.duration = duration;
    }
    if (curve != null && _pillCurvedAnimation.curve != curve) {
      _pillCurvedAnimation.dispose();
      _pillCurvedAnimation = CurvedAnimation(
        parent: _pillSlideController,
        curve: curve,
      );
      _pillVisualListenable = Listenable.merge([
        _pillCurvedAnimation,
        _pillDragTick,
      ]);
    }
  }

  /// 开启连续跟手弹性拖拽（仅在未开启减弱动画时生效）。
  void beginPillDrag({required double pointerDx, Rect? fallbackRect}) {
    if (AppMotion.shouldReduceMotion(context)) return;
    final current = currentPillVisualRect() ?? fallbackRect ?? _pillToRect;
    if (current == null) return;
    _pillSlideController.stop();
    _isPillDragging = true;
    _dragVelocityPx = 0.0;
    // 如果指针落在当前滑块内部，保留相对偏移防止首帧突跳；否则直接吸附到指针中心
    if (pointerDx >= current.left && pointerDx <= current.right) {
      _dragAnchorOffsetX = pointerDx - current.center.dx;
    } else {
      _dragAnchorOffsetX = 0.0;
    }
    _dragVisualRect = _shapeDraggedPill(
      current,
      trackLeft: current.left,
      trackRight: current.right,
      stretchLeft: 0.0,
      stretchRight: 0.0,
      edgeSquashLeft: 0.0,
      edgeSquashRight: 0.0,
    );
    _pillDragTick.value++;
  }

  /// 逐帧更新连续拖拽矩形：按压向内压缩 + 速度驱动轨内拉伸 + 贴边撞墙微压扁（严格不越界）。
  void updatePillDrag({
    required double pointerDx,
    required double deltaDx,
    required List<Rect> itemRects,
  }) {
    if (!_isPillDragging || itemRects.isEmpty) return;

    final trackLeft = itemRects.first.left;
    final trackRight = itemRects.last.right;
    // 随手指位置在相邻槽位间平滑插值滑块基准宽高，适配不等宽选项
    final rawCenter = pointerDx - _dragAnchorOffsetX;
    final baseRect = _interpolateSlotRect(rawCenter, itemRects);
    final halfW = baseRect.width * 0.5;
    final minCenter = trackLeft + halfW;
    final maxCenter = trackRight - halfW;
    final clampedCenter = minCenter <= maxCenter
        ? rawCenter.clamp(minCenter, maxCenter).toDouble()
        : (trackLeft + trackRight) * 0.5;

    // 超出轨道左右端时严禁冲出边框：贴边一侧锁死在边界，另一侧随外拉力度轻微撞墙压扁
    double edgeSquashLeft = 0.0;
    double edgeSquashRight = 0.0;
    if (rawCenter < minCenter) {
      edgeSquashLeft = ((minCenter - rawCenter) * 0.12).clamp(
        0.0,
        math.min(6.0, baseRect.width * 0.12),
      );
    } else if (rawCenter > maxCenter) {
      edgeSquashRight = ((rawCenter - maxCenter) * 0.12).clamp(
        0.0,
        math.min(6.0, baseRect.width * 0.12),
      );
    }

    // 一阶低通滤波平滑瞬时速度，形成轨内柔和的顺向拉伸
    _dragVelocityPx = _dragVelocityPx * 0.62 + deltaDx * 0.38;
    final maxStretch = (baseRect.width * 0.22).clamp(2.0, 14.0);
    final speedStretch = (_dragVelocityPx.abs() * 0.75).clamp(0.0, maxStretch);

    var stretchLeft = 0.0;
    var stretchRight = 0.0;
    if (edgeSquashLeft == 0.0 && edgeSquashRight == 0.0) {
      if (_dragVelocityPx >= 0) {
        stretchRight = speedStretch * 0.7;
        stretchLeft = speedStretch * 0.3;
      } else {
        stretchLeft = speedStretch * 0.7;
        stretchRight = speedStretch * 0.3;
      }
    }

    final centered = Rect.fromCenter(
      center: Offset(clampedCenter, baseRect.center.dy),
      width: baseRect.width,
      height: baseRect.height,
    );
    _dragVisualRect = _shapeDraggedPill(
      centered,
      trackLeft: trackLeft,
      trackRight: trackRight,
      stretchLeft: stretchLeft,
      stretchRight: stretchRight,
      edgeSquashLeft: edgeSquashLeft,
      edgeSquashRight: edgeSquashRight,
    );
    _pillDragTick.value++;
  }

  /// 结束连续拖拽，从当前压缩/拉伸形态无缝衔接双弹簧回弹落位。
  void endPillDrag({Rect? snapTargetRect}) {
    if (!_isPillDragging) return;
    final releaseRect = _dragVisualRect ?? _pillToRect;
    _isPillDragging = false;
    _dragVisualRect = null;
    _dragVelocityPx = 0.0;
    _dragAnchorOffsetX = 0.0;
    _pillDragTick.value++;

    final target = snapTargetRect ?? _pillToRect;
    if (target == null) return;
    if (releaseRect == null || AppMotion.shouldReduceMotion(context)) {
      _pillFromRect = target;
      _pillToRect = target;
      _pillSlideController.value = 1.0;
      return;
    }

    _pillFromRect = releaseRect;
    _pillToRect = target;
    _pillSlideController.forward(from: 0.0);
  }

  /// 外部状态变化（禁用拖拽、切换滚动或选项数量变更）导致手势被中断时，
  /// 安全清理拖拽态并可选地回弹/归位到当前目标槽位。
  void cancelPillDrag({bool snapToTarget = true}) {
    if (!_isPillDragging) return;
    final releaseRect = _dragVisualRect ?? _pillToRect;
    _isPillDragging = false;
    _dragVisualRect = null;
    _dragVelocityPx = 0.0;
    _dragAnchorOffsetX = 0.0;
    _pillDragTick.value++;

    if (!snapToTarget) return;
    final target = _pillToRect;
    if (target == null) return;
    if (releaseRect == null || AppMotion.shouldReduceMotion(context)) {
      _pillSlideController.stop();
      _pillFromRect = target;
      _pillToRect = target;
      _pillSlideController.value = 1.0;
      return;
    }

    _pillFromRect = releaseRect;
    _pillToRect = target;
    _pillSlideController.forward(from: 0.0);
  }

  Rect _shapeDraggedPill(
    Rect base, {
    required double trackLeft,
    required double trackRight,
    required double stretchLeft,
    required double stretchRight,
    required double edgeSquashLeft,
    required double edgeSquashRight,
  }) {
    const compressRatio = 1.0 - AppMotionScales.pillDragCompress;
    final insetV = (base.height * compressRatio * 0.5).clamp(0.5, 2.0);
    final insetH = (base.width * compressRatio * 0.25).clamp(0.5, 2.5);
    final minWidth = math.min(
      base.width * 0.65,
      math.max(12.0, trackRight - trackLeft),
    );

    var left = base.left + insetH - stretchLeft + edgeSquashRight;
    var right = base.right - insetH + stretchRight - edgeSquashLeft;

    // 严格锁定在轨道左右边界内，绝不溢出外框
    if (left < trackLeft) {
      left = trackLeft;
    }
    if (right > trackRight) {
      right = trackRight;
    }
    if (right - left < minWidth) {
      if (left <= trackLeft + 0.5) {
        right = math.min(trackRight, left + minWidth);
      } else if (right >= trackRight - 0.5) {
        left = math.max(trackLeft, right - minWidth);
      } else {
        final mid = (left + right) * 0.5;
        left = (mid - minWidth * 0.5).clamp(trackLeft, trackRight - minWidth);
        right = left + minWidth;
      }
    }

    return Rect.fromLTRB(left, base.top + insetV, right, base.bottom - insetV);
  }

  Rect _interpolateSlotRect(double centerX, List<Rect> itemRects) {
    if (itemRects.length == 1) return itemRects.first;
    if (centerX <= itemRects.first.center.dx) return itemRects.first;
    if (centerX >= itemRects.last.center.dx) return itemRects.last;
    for (var i = 0; i < itemRects.length - 1; i++) {
      final a = itemRects[i];
      final b = itemRects[i + 1];
      if (centerX >= a.center.dx && centerX <= b.center.dx) {
        final span = b.center.dx - a.center.dx;
        final t = span > 0.001 ? ((centerX - a.center.dx) / span) : 0.0;
        return Rect.lerp(a, b, t.clamp(0.0, 1.0)) ?? a;
      }
    }
    return itemRects.last;
  }

  Rect _evaluatePillRect(Rect from, Rect to, double rawProgress) {
    if (!useElasticPillStretch) {
      return Rect.lerp(from, to, _pillCurvedAnimation.value) ?? to;
    }
    if (rawProgress <= 0.0) return from;
    if (rawProgress >= 1.0) return to;

    final seconds = rawProgress * _springSampleSeconds;
    final leadT = _leadingSpring.x(seconds);
    final trailT = _trailingSpring.x(seconds);

    final movingRight = to.center.dx >= from.center.dx;
    final movingDown = to.center.dy >= from.center.dy;

    final leftT = movingRight ? trailT : leadT;
    final rightT = movingRight ? leadT : trailT;
    final topT = movingDown ? trailT : leadT;
    final bottomT = movingDown ? leadT : trailT;

    final l = from.left + (to.left - from.left) * leftT;
    final r = from.right + (to.right - from.right) * rightT;
    final t = from.top + (to.top - from.top) * topT;
    final b = from.bottom + (to.bottom - from.bottom) * bottomT;

    var left = math.min(l, r);
    var right = math.max(l, r);
    final top = math.min(t, b);
    final bottom = math.max(t, b);

    final bounds = _pillTrackBounds;
    if (bounds != null) {
      if (left < bounds.left) left = bounds.left;
      if (right > bounds.right) right = bounds.right;
      if (right < left) {
        right = left;
      }
    }

    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// 捕获当前帧视觉矩形；拖拽中直接返回当前拖拽矩形，动画进行中做插值，静止时返回目标矩形。
  Rect? currentPillVisualRect() {
    if (_isPillDragging && _dragVisualRect != null) {
      return _dragVisualRect;
    }
    if (_pillFromRect != null &&
        _pillToRect != null &&
        _pillSlideController.isAnimating) {
      return _evaluatePillRect(
        _pillFromRect!,
        _pillToRect!,
        _pillSlideController.value,
      );
    }
    return _pillToRect;
  }

  /// 供 `AnimatedBuilder` 渲染当前插值矩形或实时拖拽矩形使用。
  Rect? get renderedPillRect {
    if (_isPillDragging && _dragVisualRect != null) {
      return _dragVisualRect;
    }
    if (_pillFromRect != null && _pillToRect != null) {
      return _evaluatePillRect(
        _pillFromRect!,
        _pillToRect!,
        _pillSlideController.value,
      );
    }
    return _pillToRect;
  }

  /// 调度一次帧后测量并合并同一帧内的多次请求：
  /// 若同一帧内既有非动画布局回调又有选中项切换，保留动画意图与起点覆写。
  void schedulePillMeasure({required bool animate, Rect? fromOverride}) {
    if (_pillMeasureScheduled) {
      if (animate) {
        _pillPendingAnimate = true;
        _pillPendingFromOverride = fromOverride;
      }
      return;
    }
    _pillMeasureScheduled = true;
    _pillPendingAnimate = animate;
    _pillPendingFromOverride = fromOverride;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shouldAnimate = _pillPendingAnimate;
      final overrideRect = _pillPendingFromOverride;
      _pillMeasureScheduled = false;
      _pillPendingAnimate = false;
      _pillPendingFromOverride = null;
      if (!mounted) return;
      onMeasurePillIndicator(
        animate: shouldAnimate,
        fromOverride: overrideRect,
      );
    });
  }

  /// 测量当前选中项相对于容器 `Stack` 的目标矩形。
  ///
  /// 仅需测量单个选中项的子类直接覆写本方法即可；若需同时缓存全部子项矩形
  /// （如拖拽命中检测），可覆写 [onMeasurePillIndicator] 并调用 [applyPillTargetRect]。
  Rect? measurePillTargetRect() => null;

  /// 帧后测量入口，默认调用 [measurePillTargetRect] 并同步指示器。
  void onMeasurePillIndicator({required bool animate, Rect? fromOverride}) {
    applyPillTargetRect(
      measurePillTargetRect(),
      animate: animate,
      fromOverride: fromOverride,
    );
  }

  /// 根据最新测量到的 [targetRect] 更新指示器起止矩形并驱动/修正动画。
  /// 可选传入 [trackBounds] 以将拖拽与回弹微过冲严格约束在轨道外框以内。
  void applyPillTargetRect(
    Rect? targetRect, {
    required bool animate,
    Rect? fromOverride,
    Rect? trackBounds,
    VoidCallback? onStateUpdate,
    bool hasExtraChange = false,
  }) {
    if (trackBounds != null) {
      _pillTrackBounds = trackBounds;
    }
    if (targetRect == null) {
      if (!clearPillOnNullTarget) return;
      if (_isPillDragging) {
        cancelPillDrag(snapToTarget: false);
      }
      if (_pillToRect != null || _pillFromRect != null || hasExtraChange) {
        setState(() {
          onStateUpdate?.call();
          _pillFromRect = null;
          _pillToRect = null;
        });
      }
      return;
    }

    // 连续跟手拖拽进行中：仅静默更新最新目标格坐标，不打断手指正在拖动的滑块
    if (_isPillDragging) {
      if (_pillToRect != targetRect || hasExtraChange) {
        setState(() {
          onStateUpdate?.call();
          _pillToRect = targetRect;
        });
      }
      return;
    }

    final disableAnimations = AppMotion.shouldReduceMotion(context);
    final startRect = fromOverride ?? _pillToRect;

    if (!animate || disableAnimations || startRect == null) {
      // 布局尺寸微调（如滚动条显隐）若发生在滑动动画进行中，仅修正终点矩形而不掐断动画
      if (!disableAnimations &&
          _pillSlideController.isAnimating &&
          startRect != null) {
        if (_pillToRect != targetRect || hasExtraChange) {
          setState(() {
            onStateUpdate?.call();
            _pillToRect = targetRect;
          });
        }
        return;
      }
      _pillSlideController.stop();
      if (_pillFromRect != targetRect ||
          _pillToRect != targetRect ||
          hasExtraChange) {
        setState(() {
          onStateUpdate?.call();
          _pillFromRect = targetRect;
          _pillToRect = targetRect;
        });
      }
      _pillSlideController.value = 1.0;
      return;
    }

    if (startRect == targetRect) {
      if (hasExtraChange) {
        setState(() => onStateUpdate?.call());
      }
      return;
    }

    setState(() {
      onStateUpdate?.call();
      _pillFromRect = startRect;
      _pillToRect = targetRect;
    });
    _pillSlideController.forward(from: 0.0);
  }
}
