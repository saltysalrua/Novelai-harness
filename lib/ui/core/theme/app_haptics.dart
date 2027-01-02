import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/app_config.dart';

/// 移动端分级触感反馈强度枚举
enum AppHapticTier {
  /// 无触感反馈
  none,

  /// 极轻刻度反馈：分段滑块划过档位、步进刻度、复选/开关关闭、折叠展开、列表点击
  selection,

  /// 轻触确认：常规按钮点击、分段滑块松手落定、开关开启、画幅卡片切换、下拉选项确认
  light,

  /// 中等强调：主生成按钮、收藏心形弹跳、作品悬浮菜单触发、警告提示
  medium,

  /// 强力确认：破坏性二次确认（删除作品、清空历史等）
  heavy,
}

/// 全局触感反馈统一入口（桌面端自动静默降级，避免无意义通道调用）
abstract final class AppHaptics {
  /// 全局开关，默认开启；可在测试或设置中统一关闭
  static bool enabled = true;

  /// 防同一次点击链路内多处叠加触发导致 Android 马达连振的最小间隔
  static const Duration _minTriggerInterval = Duration(milliseconds: 35);
  static DateTime? _lastTriggerAt;

  @visibleForTesting
  static void resetCooldownForTest() {
    _lastTriggerAt = null;
  }

  /// 根据全局配置同步触感反馈开关（关闭振动 = 禁用触感）
  static void syncFromConfig(AppConfig config) {
    enabled = !config.disableHaptics;
  }

  static bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// 触发指定分级的触感反馈
  static void trigger(AppHapticTier tier) {
    if (!enabled || tier == AppHapticTier.none || !_isMobilePlatform) {
      return;
    }
    final now = DateTime.now();
    final prev = _lastTriggerAt;
    if (prev != null && now.difference(prev) < _minTriggerInterval) {
      return;
    }
    _lastTriggerAt = now;
    switch (tier) {
      case AppHapticTier.none:
        return;
      case AppHapticTier.selection:
        unawaited(HapticFeedback.selectionClick());
      case AppHapticTier.light:
        unawaited(HapticFeedback.lightImpact());
      case AppHapticTier.medium:
        unawaited(HapticFeedback.mediumImpact());
      case AppHapticTier.heavy:
        unawaited(HapticFeedback.heavyImpact());
    }
  }

  static void selection() => trigger(AppHapticTier.selection);
  static void light() => trigger(AppHapticTier.light);
  static void medium() => trigger(AppHapticTier.medium);
  static void heavy() => trigger(AppHapticTier.heavy);
}
