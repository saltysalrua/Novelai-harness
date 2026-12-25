import 'package:flutter/widgets.dart';
import 'package:novelai_harness/ui/core/controllers/settings_host.dart';

/// 设置页「云同步」标签索引（供工作台各入口与设置弹窗共用）。
const int kCloudSyncSettingsTabIndex = 6;

/// 打开全局设置页的回调契约（由应用根部注入 `SettingsDialog.show`，隔离 studio -> settings）。
typedef SettingsLauncher =
    Future<void> Function(
      BuildContext context,
      SettingsHost host, {
      int initialTabIndex,
    });

/// 将 [SettingsLauncher] 沿组件树注入给工作台各设置入口，避免 `studio` 直接导入 `settings_dialog.dart`。
class SettingsLauncherScope extends InheritedWidget {
  final SettingsLauncher? launcher;

  const SettingsLauncherScope({
    super.key,
    required this.launcher,
    required super.child,
  });

  static SettingsLauncher? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<SettingsLauncherScope>()
        ?.launcher;
  }

  /// 调用当前子树注入的设置启动器；若未注入则安全空返回（如隔离测试场景）。
  static Future<void> open(
    BuildContext context,
    SettingsHost host, {
    int initialTabIndex = 0,
  }) async {
    final launcher = maybeOf(context);
    if (launcher == null) return;
    await launcher(context, host, initialTabIndex: initialTabIndex);
  }

  @override
  bool updateShouldNotify(SettingsLauncherScope oldWidget) =>
      launcher != oldWidget.launcher;
}
