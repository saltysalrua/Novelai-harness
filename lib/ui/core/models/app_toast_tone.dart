import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';

/// Toast 与堆叠横幅的语义色调
enum AppToastTone {
  /// 常规信息提示
  info,

  /// 成功完成反馈
  success,

  /// 警告提醒
  warning,

  /// 错误阻断提示
  error,
}

/// 堆叠横幅条目的数据模型 (`32-banner-stacking`)
class AppBannerItem {
  /// 唯一标识
  final String id;

  /// 主内容文本
  final String message;

  /// 可选标题
  final String? title;

  /// 语义色调
  final AppToastTone tone;

  /// 可选图标
  final IconData? icon;

  /// 可选操作按钮
  final String? actionLabel;

  /// 操作按钮回调
  final VoidCallback? onAction;

  const AppBannerItem({
    required this.id,
    required this.message,
    this.title,
    this.tone = AppToastTone.info,
    this.icon,
    this.actionLabel,
    this.onAction,
  });
}

/// 堆叠横幅队列控制器 (`32-banner-stacking`)
///
/// 按最新优先排序；支持自动定时关闭与手动关闭。
class AppBannerController extends ChangeNotifier with SafeChangeNotifierMixin {
  static const Duration _minResumeGrace = Duration(milliseconds: 600);

  final List<AppBannerItem> _items = [];
  final Map<String, Timer> _timers = {};
  final Map<String, Duration> _remainingDurations = {};
  final Map<String, Stopwatch> _stopwatches = {};
  bool _autoDismissPaused = false;
  int _seq = 0;

  /// 当前可见队列 (最新条目位于索引 0)
  List<AppBannerItem> get items => List.unmodifiable(_items);

  /// 当前是否因鼠标悬停暂停了自动关闭倒计时
  bool get isAutoDismissPaused => _autoDismissPaused;

  void _scheduleDismissTimer(String id, Duration duration) {
    _timers.remove(id)?.cancel();
    _stopwatches.remove(id)?.stop();
    final stopwatch = Stopwatch()..start();
    _stopwatches[id] = stopwatch;
    _timers[id] = Timer(duration, () => dismiss(id));
  }

  /// 暂停或恢复全部横幅的自动关闭计时器（用于桌面端悬停展开阅读）。
  void setAutoDismissPaused(bool paused) {
    if (_autoDismissPaused == paused) return;
    _autoDismissPaused = paused;
    if (paused) {
      for (final id in _timers.keys.toList(growable: false)) {
        _timers.remove(id)?.cancel();
        final sw = _stopwatches.remove(id);
        sw?.stop();
        final prev = _remainingDurations[id];
        if (prev != null && sw != null) {
          final left = prev - sw.elapsed;
          _remainingDurations[id] = left > Duration.zero ? left : Duration.zero;
        }
      }
      return;
    }

    if (!hasListeners) return;
    final activeIds = {for (final item in _items) item.id};
    for (final entry in _remainingDurations.entries.toList(growable: false)) {
      if (!activeIds.contains(entry.key)) {
        _remainingDurations.remove(entry.key);
        continue;
      }
      final resumeDuration = entry.value < _minResumeGrace
          ? _minResumeGrace
          : entry.value;
      _remainingDurations[entry.key] = resumeDuration;
      _scheduleDismissTimer(entry.key, resumeDuration);
    }
  }

  /// 推入一条新横幅到栈顶，返回生成的唯一 ID
  String push({
    String? id,
    required String message,
    String? title,
    AppToastTone tone = AppToastTone.info,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? autoDismiss = const Duration(seconds: 4),
  }) {
    final resolvedId = id ?? 'banner_${++_seq}';
    _timers.remove(resolvedId)?.cancel();
    _stopwatches.remove(resolvedId)?.stop();
    _remainingDurations.remove(resolvedId);
    _items.removeWhere((item) => item.id == resolvedId);
    _items.insert(
      0,
      AppBannerItem(
        id: resolvedId,
        message: message,
        title: title,
        tone: tone,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
    );
    if (autoDismiss != null && autoDismiss > Duration.zero && hasListeners) {
      _remainingDurations[resolvedId] = autoDismiss;
      if (!_autoDismissPaused) {
        _scheduleDismissTimer(resolvedId, autoDismiss);
      }
    }
    notifyListeners();
    return resolvedId;
  }

  /// 移除指定 ID 的横幅
  void dismiss(String id) {
    _timers.remove(id)?.cancel();
    _stopwatches.remove(id)?.stop();
    _remainingDurations.remove(id);
    final before = _items.length;
    _items.removeWhere((item) => item.id == id);
    if (_items.length != before) {
      notifyListeners();
    }
  }

  /// 清空全部横幅
  void clear() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    for (final sw in _stopwatches.values) {
      sw.stop();
    }
    _timers.clear();
    _stopwatches.clear();
    _remainingDurations.clear();
    _autoDismissPaused = false;
    if (_items.isNotEmpty) {
      _items.clear();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    markDisposed();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    for (final sw in _stopwatches.values) {
      sw.stop();
    }
    _timers.clear();
    _stopwatches.clear();
    _remainingDurations.clear();
    _autoDismissPaused = false;
    super.dispose();
  }
}
