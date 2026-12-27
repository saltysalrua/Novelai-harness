/// 轻量异步请求代次守卫：为重叠异步操作提供单调递增令牌，丢弃过期的晚到响应。
///
/// 典型用法：
/// ```dart
/// final token = _refreshGuard.next();
/// final result = await fetchRemote();
/// if (!isAlive || !_refreshGuard.isCurrent(token)) return;
/// ```
class AsyncRequestGuard {
  int _token = 0;

  /// 当前最新令牌值（可供外部监听代次变化）。
  int get current => _token;

  /// 签发一个新的单调递增令牌，同时令此前所有在途令牌失效。
  int next() => ++_token;

  /// 判断 [token] 是否仍为当前最新令牌。
  bool isCurrent(int token) => token == _token;

  /// 使所有当前在途令牌立即失效（如模式关闭、端点切换或状态重置时）。
  void invalidate() {
    _token++;
  }
}
