import 'dart:async';

/// 统一的自动同步周期定时器重配工具，供全量云同步与词库云同步控制器复用。
abstract final class AutoSyncTimerHelper {
  /// 按最新配置重建或停止周期定时器；禁用时调用 [onDisabled] 清理防抖与挂起状态。
  static Timer? reconfigure({
    required Timer? currentPeriodicTimer,
    required bool canRunAutoSync,
    required int intervalMinutes,
    required void Function() onDisabled,
    required Future<void> Function() onPeriodicTrigger,
    required bool triggerImmediateIfEnabled,
    required Future<void> Function() onImmediateTrigger,
  }) {
    currentPeriodicTimer?.cancel();

    if (!canRunAutoSync) {
      onDisabled();
      return null;
    }

    Timer? nextPeriodicTimer;
    if (intervalMinutes > 0) {
      nextPeriodicTimer = Timer.periodic(
        Duration(minutes: intervalMinutes),
        (_) => unawaited(onPeriodicTrigger()),
      );
    }

    if (triggerImmediateIfEnabled) {
      unawaited(onImmediateTrigger());
    }
    return nextPeriodicTimer;
  }
}
