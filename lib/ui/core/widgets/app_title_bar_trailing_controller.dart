import 'package:flutter/widgets.dart';

/// 顶层壳层标题栏尾部插槽控制器
///
/// 供 macOS 根级 CustomTitleBar 在路由树之外动态挂载工作台状态条，
/// 保持核心标题栏组件零业务耦合。
class AppTitleBarTrailingController {
  AppTitleBarTrailingController._();

  static final AppTitleBarTrailingController instance =
      AppTitleBarTrailingController._();

  final ValueNotifier<WidgetBuilder?> trailing = ValueNotifier<WidgetBuilder?>(
    null,
  );

  void setTrailing(WidgetBuilder? builder) {
    if (!identical(trailing.value, builder)) {
      trailing.value = builder;
    }
  }

  void clear(WidgetBuilder? expected) {
    if (expected == null || identical(trailing.value, expected)) {
      trailing.value = null;
    }
  }
}
