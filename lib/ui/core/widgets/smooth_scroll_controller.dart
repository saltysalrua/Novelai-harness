import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:novelai_harness/ui/core/theme/app_motion.dart';

/// 平滑滚轮滚动控制器：重写 [ScrollPosition.pointerScroll]，
/// 把 Windows 桌面端鼠标滚轮默认的"逐格瞬移"改为连续平滑滑行。
///
/// 原理：使用单一可复用的 [_SmoothWheelGlideActivity]，连续滚轮到达时直接
/// `retarget` 新累计目标而不调用 `goIdle()` 拆建活动，避免高刷滚轮初速重置
/// 与每格翻转 `isScrollingNotifier` 引发的通知风暴；外部 animateTo/jumpTo/拖拽
/// 顶替活动时自动失效旧目标，杜绝幻影瞬移。
class SmoothWheelScrollController extends ScrollController {
  SmoothWheelScrollController({super.initialScrollOffset, super.debugLabel});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _SmoothWheelScrollPosition(
      physics: physics,
      context: context,
      oldPosition: oldPosition,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      debugLabel: debugLabel,
    );
  }
}

class _SmoothWheelScrollPosition extends ScrollPositionWithSingleContext {
  _SmoothWheelScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    double? initialPixels,
    super.keepScrollOffset,
    super.debugLabel,
  }) {
    if (!hasPixels && initialPixels != null) {
      correctPixels(initialPixels);
    }
  }

  /// 单次滚轮滑动的时长与曲线
  static const Duration _glideDuration = AppMotionDurations.scrollGlide;

  /// 当前由本控制器驱动的滑行活动；外部 animateTo/jumpTo/拖拽顶替时立刻失效
  _SmoothWheelGlideActivity? _glideActivity;

  @override
  void beginActivity(ScrollActivity? newActivity) {
    if (!identical(newActivity, _glideActivity)) {
      _glideActivity = null;
    }
    super.beginActivity(newActivity);
  }

  @override
  void pointerScroll(double delta) {
    if (delta == 0.0) {
      super.pointerScroll(delta);
      return;
    }
    if (!haveDimensions) return;
    if (!physics.shouldAcceptUserOffset(this)) return;

    // 尊重系统减少动画设置；拖拽时也不启动新的滑行活动。
    if (AppMotion.shouldReduceMotion(context.storageContext) ||
        activity is DragScrollActivity) {
      super.pointerScroll(delta);
      return;
    }

    final activeGlide = identical(activity, _glideActivity)
        ? _glideActivity
        : null;
    final gliding = activeGlide != null && activeGlide.isScrolling;
    final pendingDistance = gliding ? activeGlide.target - pixels : 0.0;
    // 反向滚轮立即以当前位置为基准，丢弃尚未完成的旧方向位移
    final reversing = pendingDistance * delta < 0;
    final double base = gliding && !reversing ? activeGlide.target : pixels;
    final double target = (base + delta)
        .clamp(minScrollExtent, maxScrollExtent)
        .toDouble();

    if (!gliding && target == pixels) return;

    if (gliding) {
      // 复用同一滑行活动动态改标，不触发 goIdle() 与 ScrollEnd/Start 抖动
      activeGlide.retarget(
        from: pixels,
        to: target,
        duration: _glideDuration,
        curve: AppMotionCurves.decelerate,
      );
      return;
    }

    final nextGlide = _SmoothWheelGlideActivity(
      this,
      from: pixels,
      to: target,
      duration: _glideDuration,
      curve: AppMotionCurves.decelerate,
      vsync: context.vsync,
    );
    _glideActivity = nextGlide;
    beginActivity(nextGlide);
    nextGlide.start(_glideDuration);
  }
}

/// 可动态 retarget 的平滑滚轮滑行活动：连续滚轮复用单一 AnimationController。
class _SmoothWheelGlideActivity extends ScrollActivity {
  _SmoothWheelGlideActivity(
    super.delegate, {
    required this._from,
    required this._to,
    required Duration duration,
    required this._curve,
    required TickerProvider vsync,
  }) {
    _controller = AnimationController(vsync: vsync, duration: duration)
      ..addListener(_tick);
  }

  late final AnimationController _controller;
  double _from;
  double _to;
  Curve _curve;
  int _runToken = 0;
  bool _suppressTick = false;
  bool _disposed = false;

  double get target => _to;

  void start(Duration duration) {
    if (_disposed) return;
    _startGlide(duration);
  }

  void retarget({
    required double from,
    required double to,
    required Duration duration,
    required Curve curve,
  }) {
    if (_disposed) return;
    _from = from;
    _to = to;
    _curve = curve;
    if ((_to - _from).abs() < 1e-6) {
      _runToken++;
      delegate.setPixels(_to);
      delegate.goIdle();
      return;
    }
    _startGlide(duration);
  }

  void _startGlide(Duration duration) {
    final token = ++_runToken;
    _controller.duration = duration;
    _suppressTick = true;
    _controller.value = 0.0;
    _suppressTick = false;
    // 与 Flutter 原生 DrivenScrollActivity 一致：在 TickerFuture 完成后再 goIdle，
    // 避免在 AnimationController.notifyStatusListeners() 同步回调栈内 dispose 自身。
    unawaited(
      _controller.forward().whenComplete(() {
        if (_disposed || token != _runToken) return;
        delegate.setPixels(_to);
        delegate.goIdle();
      }),
    );
  }

  void _tick() {
    if (_disposed || _suppressTick) return;
    final t = _curve.transform(_controller.value.clamp(0.0, 1.0));
    final nextPixels = _from + (_to - _from) * t;
    delegate.setPixels(nextPixels);
  }

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => !_disposed;

  @override
  double get velocity => _disposed ? 0.0 : (_to - _from) * _controller.velocity;

  @override
  void dispose() {
    _disposed = true;
    _runToken++;
    _controller.removeListener(_tick);
    _controller.dispose();
    super.dispose();
  }
}
