import 'package:flutter/foundation.dart';

/// 本地可同步业务域的变更来源。
enum SyncChangeSource { config, library, sessions }

/// 本地可同步数据变更信号总线（底层基础 DP，零上层业务依赖）。
///
/// 各业务控制器（`config` / `library` / `chat`）只单向发布脏信号，
/// 完全不感知 `CloudSyncController` 的存在；
/// `CloudSyncController` 作为纯下游订阅者单向消费，并在应用远端同步期间静默抑制回声。
class SyncChangeBus extends ChangeNotifier {
  SyncChangeSource? _lastSource;
  bool _disposed = false;

  SyncChangeSource? get lastSource => _lastSource;

  void markDirty(SyncChangeSource source) {
    if (_disposed) return;
    _lastSource = source;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
