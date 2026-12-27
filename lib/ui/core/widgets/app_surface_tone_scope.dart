import 'package:flutter/widgets.dart';

/// 语义表面底色层级，供嵌套其中的无框输入控件（如 `AppTextField` /
/// `appSoftInputDecoration`）自动选用与外层容器形成清晰对比的填充色，
/// 避免输入框与外层 `elevatedBackground` 容器同色融为一体。
enum AppSurfaceTone {
  /// 默认卡片/画布底色 (`cardBackground` / `canvasBackground`)
  card,

  /// 浅底分组容器 (`elevatedBackground`，如 `AppSettingGroup` / `AppGroupedSection` / `AppSoftContainer`)
  elevated,
}

/// 向下传递当前容器表面底色层级的 [InheritedWidget]。
class AppSurfaceToneScope extends InheritedWidget {
  final AppSurfaceTone tone;

  const AppSurfaceToneScope({
    super.key,
    required this.tone,
    required super.child,
  });

  static AppSurfaceTone? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSurfaceToneScope>()?.tone;

  static bool isOnElevatedSurface(BuildContext context) =>
      maybeOf(context) == AppSurfaceTone.elevated;

  @override
  bool updateShouldNotify(covariant AppSurfaceToneScope oldWidget) =>
      tone != oldWidget.tone;
}
