import 'package:flutter/material.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';

/// 开发者画板展示故事分组（按架构层级单向排列）。
enum DevStoryCategory {
  core,
  motion,
  layout,
  shared,
  settings,
  studio;

  String labelOf(AppLocalizations l10n) => switch (this) {
    DevStoryCategory.core => l10n.devBoardCategoryCore,
    DevStoryCategory.motion => l10n.devBoardCategoryMotion,
    DevStoryCategory.layout => l10n.devBoardCategoryLayout,
    DevStoryCategory.shared => l10n.devBoardCategoryShared,
    DevStoryCategory.settings => l10n.devBoardCategorySettings,
    DevStoryCategory.studio => l10n.devBoardCategoryStudio,
  };
}

/// 传递给每个开发者故事的运行期上下文。
@immutable
class DevStoryContext {
  /// 全局“触发全部动画”递增代次，故事组件可在 `didUpdateWidget` 中响应。
  final int triggerAllEpoch;

  const DevStoryContext({required this.triggerAllEpoch});
}

typedef DevStoryBuilder = Widget Function(
  BuildContext context,
  DevStoryContext storyContext,
);

/// 开发者画板故事声明注解。
///
/// 标注在 `lib/ui/developer/stories/` 下的顶层函数：
/// ```dart
/// @DevStory(
///   id: 'studio.inpaint',
///   category: DevStoryCategory.studio,
///   title: 'Studio · Inpaint Controls',
///   icon: Icons.brush_outlined,
/// )
/// Widget buildStudioInpaintStory(BuildContext context, DevStoryContext ctx) { ... }
/// ```
/// 运行 `dart run tool/gen_dev_stories.dart` 后将自动扫描并注册到画板，
/// 无需手工维护画板主页面的节点列表与分发逻辑。
class DevStory {
  final String id;
  final DevStoryCategory category;
  final String title;
  final String? subtitle;
  final IconData icon;
  final double width;
  final double estimatedHeight;
  final int order;

  /// 标记该故事直接复用真实生产组件而非抽象示例。
  final bool isRealComponent;

  const DevStory({
    required this.id,
    required this.category,
    required this.title,
    this.subtitle,
    required this.icon,
    this.width = 416,
    this.estimatedHeight = 520,
    this.order = 100,
    this.isRealComponent = true,
  });
}

/// 自动生成的开发者画板故事注册条目。
@immutable
class DevStoryEntry {
  final String id;
  final DevStoryCategory category;
  final String title;
  final String? subtitle;
  final IconData icon;
  final double width;
  final double estimatedHeight;
  final int order;
  final bool isRealComponent;
  final String sourcePath;
  final DevStoryBuilder builder;

  const DevStoryEntry({
    required this.id,
    required this.category,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.width,
    required this.estimatedHeight,
    required this.order,
    required this.isRealComponent,
    required this.sourcePath,
    required this.builder,
  });
}
