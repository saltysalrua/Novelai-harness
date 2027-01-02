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

  const DevStory({
    required this.id,
    required this.category,
    required this.title,
    this.subtitle,
    required this.icon,
    this.width = 416,
    this.estimatedHeight = 520,
    this.order = 100,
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
    required this.sourcePath,
    required this.builder,
  });

  String titleOf(AppLocalizations l10n) => switch (id) {
    'core.buttons' => l10n.devStoryTitleCoreButtons,
    'core.badges' => l10n.devStoryTitleCoreBadges,
    'core.forms' => l10n.devStoryTitleCoreForms,
    'core.navigation' => l10n.devStoryTitleCoreNavigation,
    'core.containers' => l10n.devStoryTitleCoreContainers,
    'motion.states' => l10n.devStoryTitleMotionStates,
    'motion.reveal' => l10n.devStoryTitleMotionReveal,
    'motion.curves' => l10n.devStoryTitleMotionCurves,
    'layout.overlays_tokens' => l10n.devStoryTitleLayoutOverlaysTokens,
    'layout.chrome' => l10n.devStoryTitleLayoutChrome,
    'layout.media_dialogs' => l10n.devStoryTitleLayoutMediaDialogs,
    'layout.surface_dropdowns' => l10n.devStoryTitleLayoutSurfaceDropdowns,
    'layout.pan_gestures' => l10n.devStoryTitleLayoutPanGestures,
    'layout.viewport_hud' => l10n.devStoryTitleLayoutViewportHud,
    'shared.cloud_sync' => l10n.devStoryTitleSharedCloudSync,
    'shared.onboarding_steps' => l10n.devStoryTitleSharedOnboardingSteps,
    'shared.onboarding_cloud_sync' =>
      l10n.devStoryTitleSharedOnboardingCloudSync,
    'shared.onboarding_drawing' => l10n.devStoryTitleSharedOnboardingDrawing,
    'shared.onboarding_llm' => l10n.devStoryTitleSharedOnboardingLlm,
    'settings.bill_usage' => l10n.devStoryTitleSettingsBillUsage,
    'settings.models_rail_dock' => l10n.devStoryTitleSettingsModelsRailDock,
    'settings.skill_card' => l10n.devStoryTitleSettingsSkillCard,
    'settings.tool_card' => l10n.devStoryTitleSettingsToolCard,
    'settings.image_save_template' =>
      l10n.devStoryTitleSettingsImageSaveTemplate,
    'studio.chat_surfaces' => l10n.devStoryTitleStudioChatSurfaces,
    'studio.agent_process_timeline' =>
      l10n.devStoryTitleStudioAgentProcessTimeline,
    'studio.inpaint' => l10n.devStoryTitleStudioInpaint,
    'studio.rewind_graph' => l10n.devStoryTitleStudioRewindGraph,
    'studio.controls_library' => l10n.devStoryTitleStudioControlsLibrary,
    'studio.prompt_inbox_card' => l10n.devStoryTitleStudioPromptInboxCard,
    'studio.tag_autocomplete_card' =>
      l10n.devStoryTitleStudioTagAutocompleteCard,
    'studio.session_board' => l10n.devStoryTitleStudioSessionBoard,
    'studio.tour_coach_card' => l10n.devStoryTitleStudioTourCoachCard,
    _ => title,
  };
}
