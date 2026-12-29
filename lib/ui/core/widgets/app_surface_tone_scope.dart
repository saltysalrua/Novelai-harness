import 'package:flutter/widgets.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 语义表面底色层级，供嵌套其中的无框控件（如 `AppTextField` / `AppSearchField` /
/// `AppActionButton` / `AppDropdown` / `AppIconButton`）自动选用与外层容器形成
/// 清晰柔和对比的填充色，避免亮色浅底上出现脏深灰或暗色容器内与底色融为一体。
enum AppSurfaceTone {
  /// 默认卡片/画布底色 (`cardBackground` / `canvasBackground`)
  card,

  /// 浅底分组容器 (`elevatedBackground`，如 `AppSettingGroup` / `AppSoftContainer`)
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

  /// 当前承载面的实际不透明底色（供半透明淡彩表面合成实色用）。
  static Color surfaceColorOf(BuildContext context) {
    final colors = context.colors;
    return isOnElevatedSurface(context)
        ? colors.elevatedBackground
        : colors.cardBackground;
  }

  /// 当前承载面上次级交互控件（按钮 / 下拉框 / 图标钮 / 搜索框）的标准静止底色：
  /// - 位于浅底分组 (`elevated`) 上：亮色使用纯白 `cardBackground` 轻浮起，暗色使用 `mutedBackground` 轻浮起；
  /// - 位于卡片/画布 (`card`) 上：亮暗均使用柔和 `elevatedBackground`，避免亮色底面上出现突兀深灰。
  static Color controlFillOf(BuildContext context) {
    final colors = context.colors;
    if (isOnElevatedSurface(context)) {
      return context.isDarkMode
          ? colors.mutedBackground
          : colors.cardBackground;
    }
    return colors.elevatedBackground;
  }

  @override
  bool updateShouldNotify(covariant AppSurfaceToneScope oldWidget) =>
      tone != oldWidget.tone;
}
