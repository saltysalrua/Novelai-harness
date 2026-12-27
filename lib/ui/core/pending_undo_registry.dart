import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';

/// 全局待提交删除队列（用于软删 + 限时撤回弹窗的生命周期兜底）。
///
/// 当应用关闭、刷新落盘或撤回通知被淘汰时，统一冲刷执行所有尚未撤回的 `onCommit`，
/// 避免未到期的删除在重启后“复活”或遗留孤立磁盘文件。
class PendingUndoRegistry {
  PendingUndoRegistry._();

  static final PendingUndoRegistry instance = PendingUndoRegistry._();

  final Map<String, FutureOr<void> Function()> _pending =
      <String, FutureOr<void> Function()>{};
  int _seq = 0;

  /// 当前待提交任务数量
  int get pendingCount => _pending.length;

  /// 注册一个待提交的删除回调，返回唯一任务 ID。
  String register(FutureOr<void> Function() onCommit) {
    final id = 'undo_${++_seq}';
    _pending[id] = onCommit;
    return id;
  }

  /// 用户点击撤回时注销任务，阻止后续提交执行。
  bool cancel(String id) => _pending.remove(id) != null;

  /// 幂等提交指定任务（计时到期、手动关闭或被新通知挤出时调用）。
  Future<void> commit(String id) async {
    final task = _pending.remove(id);
    if (task == null) return;
    try {
      await task();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PendingUndoRegistry',
        operation: 'commit($id)',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 应用退出或统一落盘前立刻执行全部尚未提交的删除任务。
  Future<void> flushAll() async {
    if (_pending.isEmpty) return;
    final entries = _pending.entries.toList(growable: false);
    _pending.clear();
    for (final entry in entries) {
      try {
        await entry.value();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'PendingUndoRegistry',
          operation: 'flushAll(${entry.key})',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  @visibleForTesting
  void reset() {
    _pending.clear();
  }
}
