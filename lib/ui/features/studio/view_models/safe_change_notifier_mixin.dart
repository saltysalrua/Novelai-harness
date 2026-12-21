import 'package:flutter/foundation.dart';

/// 为领域控制器 [ChangeNotifier] 提供统一的销毁态追踪与安全通知守卫。
///
/// 在控制器 [dispose] 后静默拦截迟到的 [notifyListeners] 调用，同时暴露
/// [isAlive] / [isDisposed] / [markDisposed] 供异步回调与自定义释放顺序复用。
mixin SafeChangeNotifierMixin on ChangeNotifier {
  bool _disposed = false;

  /// 当前控制器是否仍处于存活（未销毁）状态。
  @protected
  bool get isAlive => !_disposed;

  /// 当前控制器是否已被标记为销毁。
  @protected
  bool get isDisposed => _disposed;

  /// 在子类 [dispose] 清理定时器与子资源之前提前标记销毁态，
  /// 保持原有释放次序并拦截清理过程中的重入回调。
  @protected
  void markDisposed() {
    _disposed = true;
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
