import 'dart:async';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';

/// 共享的合并异步 JSON 落盘协调器：
/// 管理脏标记、可选防抖定时器、在途写入合并、后台 Isolate 编码与原子重命名，
/// 避免各持久化服务重复实现 `_dirty` / `_pendingWrite` / `flush()` 循环。
class CoalescedJsonWriter {
  CoalescedJsonWriter({
    required this._resolveFile,
    required this._buildPayload,
    required this._logScope,
    this._debounce,
    this._trailingNewline = true,
  });

  final File? Function() _resolveFile;
  final Object? Function() _buildPayload;
  final String _logScope;
  final Duration? _debounce;
  final bool _trailingNewline;

  Future<void>? _pendingWrite;
  Timer? _debounceTimer;
  bool _dirty = false;

  /// 标记内存状态已变更并按配置（立即或防抖）调度合并写盘。
  void markDirty() {
    _dirty = true;
    _schedulePersist();
  }

  /// 等待所有挂起及防抖中的写盘完成（用于测试与优雅退出）。
  Future<void> flush() async {
    if (_debounceTimer != null) {
      _debounceTimer!.cancel();
      _debounceTimer = null;
      if (_dirty) {
        _startPersistNow();
      }
    } else if (_dirty && _resolveFile() != null && _pendingWrite == null) {
      _startPersistNow();
    }
    while (_pendingWrite != null) {
      await _pendingWrite;
    }
  }

  void _schedulePersist() {
    if (_resolveFile() == null) return;
    if (_pendingWrite != null) return;
    final debounce = _debounce;
    if (debounce == null || debounce <= Duration.zero) {
      _startPersistNow();
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      if (_dirty) _startPersistNow();
    });
  }

  void _startPersistNow() {
    if (_resolveFile() == null) return;
    _pendingWrite ??= _persist().whenComplete(() {
      _pendingWrite = null;
      if (_dirty) _schedulePersist();
    });
  }

  Future<void> _persist() async {
    final file = _resolveFile();
    if (file == null) return;
    while (_dirty) {
      _dirty = false;
      try {
        // isolate 消息复制得到此时的快照，编码期间的新变更由下一次循环保存。
        final payload = _buildPayload();
        final encoded = await jsonEncodeIsolated(payload);
        await AtomicFileWriter.writeString(
          file,
          _trailingNewline ? '$encoded\n' : encoded,
        );
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: _logScope,
          operation: 'persist',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }
}
