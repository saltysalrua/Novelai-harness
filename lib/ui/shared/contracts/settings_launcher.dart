import 'package:flutter/widgets.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_studio_host.dart';

/// 全局设置标签页索引常量（Settings 与 Studio 共享的单一事实源）。
abstract final class SettingsTabIndex {
  static const int drawing = 0;
  static const int librarySearch = 1;
  static const int models = 2;
  static const int assistant = 3;
  static const int workspace = 4;
  static const int extensions = 5;
  static const int appearance = 6;
  static const int bill = 7;
  static const int cloudSync = 8;
  static const int about = 9;
}

typedef SettingsShowCallback = Future<void> Function(
  BuildContext context,
  SettingsStudioHost host, {
  int initialTabIndex,
});

typedef SettingsPreviewBuilder = Widget Function({
  Key? key,
  required SettingsStudioHost host,
  int initialTabIndex,
  bool previewMode,
});

/// 跨特性设置入口注册中心：由应用入口 (`lib/main.dart`) 绑定真实设置视图，
/// 使 Studio 侧零反向导入 `lib/ui/features/settings/`。
final class SettingsLauncher {
  SettingsLauncher._();

  static final SettingsLauncher instance = SettingsLauncher._();

  SettingsShowCallback? _showCallback;
  SettingsPreviewBuilder? _previewBuilder;

  bool get isRegistered => _showCallback != null;

  void register({
    required SettingsShowCallback onShow,
    required SettingsPreviewBuilder onBuildPreview,
  }) {
    _showCallback = onShow;
    _previewBuilder = onBuildPreview;
  }

  Future<void> show(
    BuildContext context,
    SettingsStudioHost host, {
    int initialTabIndex = SettingsTabIndex.drawing,
  }) {
    final callback = _showCallback;
    if (callback == null) {
      return Future<void>.value();
    }
    return callback(context, host, initialTabIndex: initialTabIndex);
  }

  Widget? buildPreview({
    Key? key,
    required SettingsStudioHost host,
    int initialTabIndex = SettingsTabIndex.drawing,
    bool previewMode = true,
  }) {
    return _previewBuilder?.call(
      key: key,
      host: host,
      initialTabIndex: initialTabIndex,
      previewMode: previewMode,
    );
  }
}
