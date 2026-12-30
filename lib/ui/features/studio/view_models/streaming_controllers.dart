import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';

/// 增量流式文本缓冲：使用 [StringBuffer] 避免每 token 拷贝整段字符串，
/// 并随增量 O(delta) 维护括号计数与标记特征位，干净文本零全量 `ReplyMarker.strip` 扫描。
class _IncrementalStreamingBuffer {
  final StringBuffer _buffer = StringBuffer();
  String _snapshot = '';
  String _strippedSnapshot = '';
  bool _snapshotDirty = false;
  bool _strippedDirty = false;

  int _openBrackets = 0;
  int _closeBrackets = 0;
  bool _hasHui = false;
  bool _hasHash = false;
  bool _leadingDebrisChecked = false;
  bool _hasLeadingDebrisCandidate = false;
  int _leadingAsteriskCount = 0;

  void append(String delta) {
    if (delta.isEmpty) return;
    _buffer.write(delta);
    _snapshotDirty = true;
    _strippedDirty = true;

    for (var i = 0; i < delta.length; i++) {
      final cu = delta.codeUnitAt(i);
      if (!_leadingDebrisChecked) {
        if (cu == 0x2A && _leadingAsteriskCount < 2) {
          _leadingAsteriskCount++;
        } else if (cu == 0x20 || cu == 0x09 || cu == 0x3000) {
          // 前导空白，继续观察首个有效字符
        } else {
          _leadingDebrisChecked = true;
          _hasLeadingDebrisCandidate = cu == 0x5D || cu == 0xFF3D;
        }
      }
      if (cu == 0x5B || cu == 0xFF3B) {
        _openBrackets++;
      } else if (cu == 0x5D || cu == 0xFF3D) {
        _closeBrackets++;
      } else if (cu == 0x56DE) {
        _hasHui = true;
      } else if (cu == 0x23 || cu == 0xFF03) {
        _hasHash = true;
      }
    }
  }

  String get raw {
    if (_snapshotDirty) {
      _snapshot = _buffer.toString();
      _snapshotDirty = false;
    }
    return _snapshot;
  }

  bool get mayNeedStrip =>
      (_hasHui && _hasHash) ||
      _hasLeadingDebrisCandidate ||
      _closeBrackets > _openBrackets;

  String get stripped {
    if (!_strippedDirty) return _strippedSnapshot;
    final text = raw;
    _strippedSnapshot = mayNeedStrip ? ReplyMarker.strip(text) : text;
    _strippedDirty = false;
    return _strippedSnapshot;
  }

  void clear() {
    _buffer.clear();
    _snapshot = '';
    _strippedSnapshot = '';
    _snapshotDirty = false;
    _strippedDirty = false;
    _openBrackets = 0;
    _closeBrackets = 0;
    _hasHui = false;
    _hasHash = false;
    _leadingDebrisChecked = false;
    _hasLeadingDebrisCandidate = false;
    _leadingAsteriskCount = 0;
  }
}

/// 流式对话瞬态文本控制器 (阶段 2 性能治理)。
///
/// 思考链 / 正文增量与重试提示寄生在此独立轻量控制器上，由视图
/// (对话流式气泡) 通过 ListenableBuilder 局部监听刷新：
/// 流式期间 StudioViewModel 不再为每个增量执行 notifyListeners()，
/// 主工作台、参数面板与画板零重绘。阶段 4 拆解领域 Controller 时
/// 可直接整体迁移，无 ViewModel 寄生成本。
class StreamingTextController extends ChangeNotifier
    with SafeChangeNotifierMixin {
  final _IncrementalStreamingBuffer _thoughts = _IncrementalStreamingBuffer();
  final _IncrementalStreamingBuffer _content = _IncrementalStreamingBuffer();
  String? _notice;
  Timer? _noticeCountdownTimer;

  /// 增量批量刷新计时器 (40ms 窗口合并连续 token 增量)
  late final DebouncedAction _flushDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 40),
    isAlive: () => isAlive,
    onFire: _onFlush,
  );
  bool _dirty = false;

  /// 当前思考链累积文本
  String get thoughts => _thoughts.raw;

  /// 当前正文累积文本
  String get content => _content.raw;

  /// 当前已剥离回复标记的思考链快照（干净缓冲零扫描，脏数据时按需缓存一次）
  String get strippedThoughts => _thoughts.stripped;

  /// 当前已剥离回复标记的正文快照（干净缓冲零扫描，脏数据时按需缓存一次）
  String get strippedContent => _content.stripped;

  /// 流式请求自动重试提示 (null 或空串表示不展示)
  String? get notice => _notice;

  /// 是否存在待展示的重试提示
  bool get hasNotice => _notice != null && _notice!.isNotEmpty;

  /// 追加思考链增量 (并入 40ms 批量刷新窗口)
  void appendThoughts(String delta) {
    if (delta.isEmpty) return;
    _thoughts.append(delta);
    _dirty = true;
    _scheduleFlush();
  }

  /// 追加正文增量 (并入 40ms 批量刷新窗口)
  void appendContent(String delta) {
    if (delta.isEmpty) return;
    _content.append(delta);
    _dirty = true;
    _scheduleFlush();
  }

  /// 设置/清除重试提示 (低频但需即时可见，立即刷新局部监听者)
  void setNotice(String? notice) {
    _cancelNoticeCountdown();
    _notice = notice;
    _notifyNow();
  }

  /// 设置带实时读秒的重试提示：按剩余毫秒向上取整逐秒刷新，归零后切为 `buildNotice(0)`。
  /// 任何新通知、`reset()` 或 `dispose()` 都会自动取消挂起的倒计时。
  void setCountdownNotice(
    Duration delay,
    String Function(int remainingSeconds) buildNotice,
  ) {
    _cancelNoticeCountdown();
    final totalMs = delay.inMilliseconds;
    if (totalMs <= 0) {
      _notice = buildNotice(0);
      _notifyNow();
      return;
    }

    final stopwatch = Stopwatch()..start();

    void scheduleNext(int remainingMs) {
      final remainder = remainingMs % 1000;
      final waitMs = remainder == 0 ? 1000 : remainder;
      _noticeCountdownTimer = Timer(
        Duration(milliseconds: waitMs < 20 ? 20 : waitMs),
        () {
          if (!isAlive) return;
          final leftMs = totalMs - stopwatch.elapsedMilliseconds;
          if (leftMs <= 0) {
            _noticeCountdownTimer = null;
            final doneText = buildNotice(0);
            if (_notice != doneText) {
              _notice = doneText;
              _notifyNow();
            }
            return;
          }
          final nextSeconds = (leftMs + 999) ~/ 1000;
          final nextText = buildNotice(nextSeconds);
          if (_notice != nextText) {
            _notice = nextText;
            _notifyNow();
          }
          scheduleNext(leftMs);
        },
      );
    }

    final initialSeconds = (totalMs + 999) ~/ 1000;
    _notice = buildNotice(initialSeconds);
    _notifyNow();
    scheduleNext(totalMs);
  }

  void _cancelNoticeCountdown() {
    _noticeCountdownTimer?.cancel();
    _noticeCountdownTimer = null;
  }

  /// 清空全部流式文本并立即刷新 (新一轮开始 / 流结束 / 强制中止)
  void reset() {
    _cancelNoticeCountdown();
    _thoughts.clear();
    _content.clear();
    _notice = null;
    _notifyNow();
  }

  void _scheduleFlush() {
    _flushDebounce.coalesce();
  }

  void _onFlush() {
    if (!_dirty) return;
    _dirty = false;
    notifyListeners();
  }

  /// 取消挂起的批量刷新，立即通知局部监听者
  void _notifyNow() {
    _flushDebounce.cancel();
    _dirty = false;
    notifyListeners();
  }

  @override
  void dispose() {
    markDisposed();
    _cancelNoticeCountdown();
    _flushDebounce.dispose();
    super.dispose();
  }
}

/// 生图 / 修复实时进度控制器 (阶段 2 性能治理)。
///
/// 去噪预览帧与步数进度只通知局部监听者 (画板占位卡、历史缩略图、
/// 生成坞按钮文案)，中间帧不触发 StudioViewModel.notifyListeners()。
/// 生成开始/结束等结构变化仍由 ViewModel 全局通知。
class LiveProgressController extends ChangeNotifier
    with SafeChangeNotifierMixin {
  Uint8List? _previewBytes;
  int _currentStep = 0;
  int _totalSteps = 28;
  double _progress = 0.0;
  DateTime? _startTime;

  /// 当前去噪预览帧字节 (null 表示尚无预览，展示转圈占位)
  Uint8List? get previewBytes => _previewBytes;

  /// 当前已完成步数
  int get currentStep => _currentStep;

  /// 总步数
  int get totalSteps => _totalSteps;

  /// 总进度 0.0 ~ 1.0
  double get progress => _progress;

  /// 本次生成的发起时刻
  DateTime? get startTime => _startTime;

  /// 生成开始：重置进度状态 (结构变化，调用方需自行 notifyListeners)
  void begin(int totalSteps, DateTime startTime) {
    _previewBytes = null;
    _currentStep = 0;
    _totalSteps = totalSteps;
    _progress = 0.0;
    _startTime = startTime;
    notifyListeners();
  }

  /// 中间去噪帧：仅通知局部监听者，绝不触碰 ViewModel
  void updateFrame({
    Uint8List? previewBytes,
    required int currentStep,
    required int totalSteps,
    double? progress,
  }) {
    _previewBytes = previewBytes;
    _currentStep = currentStep;
    _totalSteps = totalSteps;
    _progress =
        progress ??
        (totalSteps > 0 ? (currentStep / totalSteps).clamp(0.0, 0.99) : 0.0);
    notifyListeners();
  }

  /// 正常完成：清空预览并置满进度 (结构变化，调用方需自行 notifyListeners)
  void complete() {
    _previewBytes = null;
    _progress = 1.0;
    notifyListeners();
  }

  /// 终止/收尾：清空预览与步数 (结构变化，调用方需自行 notifyListeners)
  void clear() {
    _previewBytes = null;
    _currentStep = 0;
    _progress = 0.0;
    notifyListeners();
  }
}
