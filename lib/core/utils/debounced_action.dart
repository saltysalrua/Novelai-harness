import 'dart:async';

/// 可复用的纯 Dart 防抖 / 节流合并定时器助手（零 Flutter 依赖）。
///
/// 统一封装尾沿防抖 ([schedule])、固定窗口合并 ([coalesce])、
/// 宿主存活守卫 ([isAlive]) 与显式冲刷/释放语义 ([flush] / [dispose])，
/// 避免各 ViewModel 手写 `Timer?` 时出现判活遗漏或释放行为漂移。
class DebouncedAction {
  DebouncedAction({
    required this.delay,
    bool Function()? isAlive,
    void Function()? onFire,
  }) : _isAliveGuard = isAlive,
       _defaultAction = onFire;

  /// 防抖或合并窗口时长（支持运行时按配置动态调整）。
  Duration delay;

  final bool Function()? _isAliveGuard;
  final void Function()? _defaultAction;

  Timer? _timer;
  void Function()? _pendingAction;
  bool _disposed = false;

  /// 当前是否存在挂起中的定时回调。
  bool get isActive => _timer?.isActive ?? false;

  bool get _canRun => !_disposed && (_isAliveGuard?.call() ?? true);

  /// 尾沿防抖：取消前序挂起定时器并重新计时 [delay]。
  void schedule([void Function()? action]) {
    if (!_canRun) {
      cancel();
      return;
    }
    final resolved = _resolveAction(action);
    _timer?.cancel();
    _pendingAction = resolved;
    _timer = Timer(delay, _handleFire);
  }

  /// 固定窗口合并：若已有活跃定时器则保持原窗口不重置，仅更新待执行回调；否则开启新窗口。
  void coalesce([void Function()? action]) {
    if (!_canRun) {
      cancel();
      return;
    }
    final resolved = _resolveAction(action);
    _pendingAction = resolved;
    if (isActive) return;
    _timer = Timer(delay, _handleFire);
  }

  /// 取消当前挂起定时器并清空待执行回调。
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pendingAction = null;
  }

  /// 若当前存在挂起定时器则立即取消并同步执行回调；无挂起任务或已释放时返回 `false`。
  bool flush() {
    if (_disposed || !isActive) return false;
    final action = _pendingAction;
    cancel();
    action?.call();
    return true;
  }

  /// 释放定时器：默认仅取消；若 [flushPending] 为 `true` 且有挂起回调，则先同步冲刷一次再标记释放。
  void dispose({bool flushPending = false}) {
    if (_disposed) return;
    final action = flushPending && isActive ? _pendingAction : null;
    _disposed = true;
    cancel();
    action?.call();
  }

  void Function() _resolveAction(void Function()? action) {
    final resolved = action ?? _defaultAction;
    if (resolved == null) {
      throw StateError(
        'DebouncedAction requires either an onFire callback or an explicit action.',
      );
    }
    return resolved;
  }

  void _handleFire() {
    _timer = null;
    final action = _pendingAction;
    _pendingAction = null;
    if (!_canRun) return;
    action?.call();
  }
}
