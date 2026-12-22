import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;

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
class AppBannerController extends ChangeNotifier {
  final List<AppBannerItem> _items = [];
  final Map<String, Timer> _timers = {};
  int _seq = 0;

  /// 当前可见队列 (最新条目位于索引 0)
  List<AppBannerItem> get items => List.unmodifiable(_items);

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
      _timers[resolvedId] = Timer(autoDismiss, () => dismiss(resolvedId));
    }
    notifyListeners();
    return resolvedId;
  }

  /// 移除指定 ID 的横幅
  void dismiss(String id) {
    _timers.remove(id)?.cancel();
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
    _timers.clear();
    if (_items.isNotEmpty) {
      _items.clear();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    super.dispose();
  }
}
