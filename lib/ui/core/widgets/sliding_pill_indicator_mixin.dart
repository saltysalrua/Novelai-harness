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
/// - 滚动条显隐等布局尺寸微调时的在途保护 (scrollbar-shift protection)，
///   动画进行中仅修正终点矩形而不掐断滑移动效。
mixin SlidingPillIndicatorMixin<T extends StatefulWidget>
    on SingleTickerProviderStateMixin<T> {
  late final AnimationController _pillSlideController;
  late CurvedAnimation _pillCurvedAnimation;

  Rect? _pillFromRect;
  Rect? _pillToRect;
  bool _pillMeasureScheduled = false;
  bool _pillPendingAnimate = false;
  Rect? _pillPendingFromOverride;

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

  /// 驱动指示器位置插值的曲线动画。
  Animation<double> get pillAnimation => _pillCurvedAnimation;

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
  }

  @override
  void dispose() {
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
    }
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

    return Rect.fromLTRB(
      math.min(l, r),
      math.min(t, b),
      math.max(l, r),
      math.max(t, b),
    );
  }

  /// 捕获当前帧视觉矩形；仅在动画进行中做插值，静止时直接返回目标矩形。
  Rect? currentPillVisualRect() {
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

  /// 供 `AnimatedBuilder` 渲染当前插值矩形使用。
  Rect? get renderedPillRect {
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
  void applyPillTargetRect(
    Rect? targetRect, {
    required bool animate,
    Rect? fromOverride,
    VoidCallback? onStateUpdate,
    bool hasExtraChange = false,
  }) {
    if (targetRect == null) {
      if (!clearPillOnNullTarget) return;
      if (_pillToRect != null || _pillFromRect != null || hasExtraChange) {
        setState(() {
          onStateUpdate?.call();
          _pillFromRect = null;
          _pillToRect = null;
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
