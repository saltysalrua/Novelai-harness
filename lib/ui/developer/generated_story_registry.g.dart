// GENERATED CODE - DO NOT MODIFY BY HAND.
// Regenerate with: dart run tool/gen_dev_stories.dart

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/stories/core/badges_story.dart'
    as story_0;
import 'package:novelai_harness/ui/developer/stories/core/buttons_story.dart'
    as story_1;
import 'package:novelai_harness/ui/developer/stories/core/containers_story.dart'
    as story_2;
import 'package:novelai_harness/ui/developer/stories/core/forms_story.dart'
    as story_3;
import 'package:novelai_harness/ui/developer/stories/core/navigation_story.dart'
    as story_4;
import 'package:novelai_harness/ui/developer/stories/layout/layout_chrome_story.dart'
    as story_5;
import 'package:novelai_harness/ui/developer/stories/layout/media_dialogs_story.dart'
    as story_6;
import 'package:novelai_harness/ui/developer/stories/layout/overlays_tokens_story.dart'
    as story_7;
import 'package:novelai_harness/ui/developer/stories/layout/pan_gestures_story.dart'
    as story_8;
import 'package:novelai_harness/ui/developer/stories/layout/surface_dropdowns_story.dart'
    as story_9;
import 'package:novelai_harness/ui/developer/stories/layout/viewport_hud_story.dart'
    as story_10;
import 'package:novelai_harness/ui/developer/stories/motion/motion_curves_story.dart'
    as story_11;
import 'package:novelai_harness/ui/developer/stories/motion/motion_reveal_story.dart'
    as story_12;
import 'package:novelai_harness/ui/developer/stories/motion/motion_states_story.dart'
    as story_13;
import 'package:novelai_harness/ui/developer/stories/settings/image_save_template_settings_story.dart'
    as story_14;
import 'package:novelai_harness/ui/developer/stories/settings/settings_bill_story.dart'
    as story_15;
import 'package:novelai_harness/ui/developer/stories/settings/settings_models_dock_story.dart'
    as story_16;
import 'package:novelai_harness/ui/developer/stories/settings/skill_card_story.dart'
    as story_17;
import 'package:novelai_harness/ui/developer/stories/settings/tool_card_story.dart'
    as story_18;
import 'package:novelai_harness/ui/developer/stories/shared/cloud_sync_and_organizer_story.dart'
    as story_19;
import 'package:novelai_harness/ui/developer/stories/shared/onboarding_cloud_sync_step_story.dart'
    as story_20;
import 'package:novelai_harness/ui/developer/stories/shared/onboarding_drawing_step_story.dart'
    as story_21;
import 'package:novelai_harness/ui/developer/stories/shared/onboarding_llm_step_story.dart'
    as story_22;
import 'package:novelai_harness/ui/developer/stories/shared/onboarding_steps_story.dart'
    as story_23;
import 'package:novelai_harness/ui/developer/stories/studio/agent_process_timeline_story.dart'
    as story_24;
import 'package:novelai_harness/ui/developer/stories/studio/prompt_inbox_card_story.dart'
    as story_25;
import 'package:novelai_harness/ui/developer/stories/studio/studio_chat_story.dart'
    as story_26;
import 'package:novelai_harness/ui/developer/stories/studio/studio_controls_library_story.dart'
    as story_27;
import 'package:novelai_harness/ui/developer/stories/studio/studio_inpaint_story.dart'
    as story_28;
import 'package:novelai_harness/ui/developer/stories/studio/studio_rewind_story.dart'
    as story_29;
import 'package:novelai_harness/ui/developer/stories/studio/studio_session_board_story.dart'
    as story_30;
import 'package:novelai_harness/ui/developer/stories/studio/studio_tour_story.dart'
    as story_31;
import 'package:novelai_harness/ui/developer/stories/studio/tag_autocomplete_card_story.dart'
    as story_32;

const List<DevStoryEntry> kGeneratedDevStories = <DevStoryEntry>[
  DevStoryEntry(
    id: 'core.buttons',
    category: DevStoryCategory.core,
    title: 'Buttons & Tactile Semantics',
    subtitle: 'ui/core/widgets/app_{action,icon,tool,tactile}*',
    icon: Icons.touch_app_outlined,
    width: 416,
    estimatedHeight: 580,
    order: 10,
    sourcePath: 'lib/ui/developer/stories/core/buttons_story.dart',
    builder: story_1.buildCoreButtonsStory,
  ),
  DevStoryEntry(
    id: 'core.badges',
    category: DevStoryCategory.core,
    title: 'Badges, Status & Logo',
    subtitle: 'ui/core/widgets/app_{badge,logo,copyable_box}*',
    icon: Icons.verified_outlined,
    width: 416,
    estimatedHeight: 480,
    order: 20,
    sourcePath: 'lib/ui/developer/stories/core/badges_story.dart',
    builder: story_0.buildCoreBadgesStory,
  ),
  DevStoryEntry(
    id: 'core.forms',
    category: DevStoryCategory.core,
    title: 'Forms, Inputs & Sliders',
    subtitle: 'ui/core/widgets/app_{text_fields,search_field,dropdown,slider}*',
    icon: Icons.input_rounded,
    width: 416,
    estimatedHeight: 740,
    order: 30,
    sourcePath: 'lib/ui/developer/stories/core/forms_story.dart',
    builder: story_3.buildCoreFormsStory,
  ),
  DevStoryEntry(
    id: 'core.navigation',
    category: DevStoryCategory.core,
    title: 'Segmented Controls & Page Stack',
    subtitle: 'ui/core/widgets/app_{segmented,nav_tile,page_stack}*',
    icon: Icons.view_carousel_outlined,
    width: 416,
    estimatedHeight: 680,
    order: 40,
    sourcePath: 'lib/ui/developer/stories/core/navigation_story.dart',
    builder: story_4.buildCoreNavigationStory,
  ),
  DevStoryEntry(
    id: 'core.containers',
    category: DevStoryCategory.core,
    title: 'Containers, Cards & Empty States',
    subtitle:
        'ui/core/widgets/app_{card,collapsible,setting_tile,empty_state}*',
    icon: Icons.dashboard_outlined,
    width: 416,
    estimatedHeight: 760,
    order: 50,
    sourcePath: 'lib/ui/developer/stories/core/containers_story.dart',
    builder: story_2.buildCoreContainersStory,
  ),
  DevStoryEntry(
    id: 'motion.states',
    category: DevStoryCategory.motion,
    title: 'Motion Lab · State Transitions',
    subtitle: 'ui/core/widgets/app_transitions.dart',
    icon: Icons.animation_rounded,
    width: 416,
    estimatedHeight: 620,
    order: 10,
    sourcePath: 'lib/ui/developer/stories/motion/motion_states_story.dart',
    builder: story_13.buildMotionStatesStory,
  ),
  DevStoryEntry(
    id: 'motion.reveal',
    category: DevStoryCategory.motion,
    title: 'Motion Lab · Reveals & Progress',
    subtitle:
        'ui/core/widgets/app_{morph_visibility,skeleton,progress_bar,banner_stack}*',
    icon: Icons.auto_awesome_motion_rounded,
    width: 416,
    estimatedHeight: 820,
    order: 20,
    sourcePath: 'lib/ui/developer/stories/motion/motion_reveal_story.dart',
    builder: story_12.buildMotionRevealStory,
  ),
  DevStoryEntry(
    id: 'motion.curves',
    category: DevStoryCategory.motion,
    title: 'Motion Curves & Durations',
    subtitle: 'ui/core/theme/app_motion.dart',
    icon: Icons.show_chart_rounded,
    width: 416,
    estimatedHeight: 520,
    order: 30,
    sourcePath: 'lib/ui/developer/stories/motion/motion_curves_story.dart',
    builder: story_11.buildMotionCurvesStory,
  ),
  DevStoryEntry(
    id: 'layout.overlays_tokens',
    category: DevStoryCategory.layout,
    title: 'Dialogs, Sheets, Toasts & Haptics',
    subtitle:
        'ui/core/widgets/app_{confirm,prompt,bottom_sheet,toast,undo_toast}*',
    icon: Icons.layers_outlined,
    width: 416,
    estimatedHeight: 780,
    order: 10,
    sourcePath: 'lib/ui/developer/stories/layout/overlays_tokens_story.dart',
    builder: story_7.buildLayoutOverlaysTokensStory,
  ),
  DevStoryEntry(
    id: 'layout.chrome',
    category: DevStoryCategory.layout,
    title: 'Split Panes, Scrims & Floating Docks',
    subtitle: 'ui/core/widgets/{resizable_three_split_view,app_floating_dock}*',
    icon: Icons.view_column_outlined,
    width: 416,
    estimatedHeight: 860,
    order: 20,
    sourcePath: 'lib/ui/developer/stories/layout/layout_chrome_story.dart',
    builder: story_5.buildLayoutChromeStory,
  ),
  DevStoryEntry(
    id: 'layout.media_dialogs',
    category: DevStoryCategory.layout,
    title: 'Media, Thumbnails & Split Dialogs',
    subtitle:
        'ui/core/widgets/app_{bounded_image,thumbnail_card,split_preview_dialog}*',
    icon: Icons.collections_outlined,
    width: 416,
    estimatedHeight: 620,
    order: 30,
    sourcePath: 'lib/ui/developer/stories/layout/media_dialogs_story.dart',
    builder: story_6.buildLayoutMediaDialogsStory,
  ),
  DevStoryEntry(
    id: 'layout.surface_dropdowns',
    category: DevStoryCategory.layout,
    title: 'Surface Tones, Dropdowns & Popovers',
    subtitle:
        'ui/core/widgets/app_{surface_tone_scope,dropdown,popover_list_view}*',
    icon: Icons.palette_outlined,
    width: 416,
    estimatedHeight: 760,
    order: 40,
    sourcePath: 'lib/ui/developer/stories/layout/surface_dropdowns_story.dart',
    builder: story_9.buildLayoutSurfaceDropdownsStory,
  ),
  DevStoryEntry(
    id: 'layout.pan_gestures',
    category: DevStoryCategory.layout,
    title: 'Pan Gesture Region',
    subtitle: 'ui/core/widgets/app_pan_gesture_region.dart',
    icon: Icons.open_with_rounded,
    width: 416,
    estimatedHeight: 300,
    order: 50,
    sourcePath: 'lib/ui/developer/stories/layout/pan_gestures_story.dart',
    builder: story_8.buildLayoutPanGesturesStory,
  ),
  DevStoryEntry(
    id: 'layout.viewport_hud',
    category: DevStoryCategory.layout,
    title: 'Viewport & Rendering HUD',
    subtitle: 'ui/core/widgets/app_viewport_hud.dart',
    icon: Icons.monitor_heart_outlined,
    width: 416,
    estimatedHeight: 460,
    order: 60,
    sourcePath: 'lib/ui/developer/stories/layout/viewport_hud_story.dart',
    builder: story_10.buildLayoutViewportHudStory,
  ),
  DevStoryEntry(
    id: 'shared.cloud_sync',
    category: DevStoryCategory.shared,
    title: 'CloudSync & Category Organizer',
    subtitle: 'ui/shared/widgets/cloud_sync/*',
    icon: Icons.cloud_sync_outlined,
    width: 416,
    estimatedHeight: 920,
    order: 10,
    sourcePath:
        'lib/ui/developer/stories/shared/cloud_sync_and_organizer_story.dart',
    builder: story_19.buildSharedCloudSyncStory,
  ),
  DevStoryEntry(
    id: 'shared.onboarding_cloud_sync',
    category: DevStoryCategory.shared,
    title: 'Onboarding · Cloud Sync Step',
    subtitle: 'onboarding/widgets/onboarding_cloud_sync_step.dart',
    icon: Icons.cloud_sync_outlined,
    width: 560,
    estimatedHeight: 680,
    order: 25,
    sourcePath:
        'lib/ui/developer/stories/shared/onboarding_cloud_sync_step_story.dart',
    builder: story_20.buildOnboardingCloudSyncStepStory,
  ),
  DevStoryEntry(
    id: 'shared.onboarding_steps',
    category: DevStoryCategory.shared,
    title: 'Onboarding Progress & Welcome',
    subtitle: 'onboarding/widgets/*',
    icon: Icons.waving_hand_outlined,
    width: 460,
    estimatedHeight: 560,
    order: 25,
    sourcePath: 'lib/ui/developer/stories/shared/onboarding_steps_story.dart',
    builder: story_23.buildOnboardingStepsStory,
  ),
  DevStoryEntry(
    id: 'shared.onboarding_drawing',
    category: DevStoryCategory.shared,
    title: 'Onboarding · Drawing Engine Step',
    subtitle: 'onboarding/widgets/onboarding_drawing_step.dart',
    icon: Icons.brush_outlined,
    width: 560,
    estimatedHeight: 540,
    order: 28,
    sourcePath:
        'lib/ui/developer/stories/shared/onboarding_drawing_step_story.dart',
    builder: story_21.buildOnboardingDrawingStepStory,
  ),
  DevStoryEntry(
    id: 'shared.onboarding_llm',
    category: DevStoryCategory.shared,
    title: 'Onboarding · LLM Provider Step',
    subtitle: 'onboarding/widgets/onboarding_llm_step.dart',
    icon: Icons.psychology_outlined,
    width: 580,
    estimatedHeight: 680,
    order: 32,
    sourcePath:
        'lib/ui/developer/stories/shared/onboarding_llm_step_story.dart',
    builder: story_22.buildOnboardingLlmStepStory,
  ),
  DevStoryEntry(
    id: 'settings.bill_usage',
    category: DevStoryCategory.settings,
    title: 'Bill KPI & Usage Views',
    subtitle: 'settings/widgets/bill/*',
    icon: Icons.receipt_long_outlined,
    width: 416,
    estimatedHeight: 560,
    order: 10,
    sourcePath: 'lib/ui/developer/stories/settings/settings_bill_story.dart',
    builder: story_15.buildSettingsBillStory,
  ),
  DevStoryEntry(
    id: 'settings.models_rail_dock',
    category: DevStoryCategory.settings,
    title: 'ModelCard, Rail & Mobile Dock',
    subtitle: 'settings/widgets/{model_card,mobile_dock,master_rail}',
    icon: Icons.tune_rounded,
    width: 416,
    estimatedHeight: 820,
    order: 20,
    sourcePath:
        'lib/ui/developer/stories/settings/settings_models_dock_story.dart',
    builder: story_16.buildSettingsModelsDockStory,
  ),
  DevStoryEntry(
    id: 'settings.skill_card',
    category: DevStoryCategory.settings,
    title: 'Settings · Skill Card',
    subtitle: 'settings/widgets/skill_card.dart',
    icon: Icons.extension_outlined,
    width: 600,
    estimatedHeight: 420,
    order: 25,
    sourcePath: 'lib/ui/developer/stories/settings/skill_card_story.dart',
    builder: story_17.buildSkillCardStory,
  ),
  DevStoryEntry(
    id: 'settings.tool_card',
    category: DevStoryCategory.settings,
    title: 'Settings · Tool Card',
    subtitle: 'settings/widgets/tool_card.dart',
    icon: Icons.build_outlined,
    width: 600,
    estimatedHeight: 400,
    order: 28,
    sourcePath: 'lib/ui/developer/stories/settings/tool_card_story.dart',
    builder: story_18.buildToolCardStory,
  ),
  DevStoryEntry(
    id: 'settings.image_save_template',
    category: DevStoryCategory.settings,
    title: 'Settings · Image Save Template',
    subtitle: 'settings/widgets/image_save_template_settings.dart',
    icon: Icons.folder_copy_outlined,
    width: 560,
    estimatedHeight: 420,
    order: 32,
    sourcePath:
        'lib/ui/developer/stories/settings/image_save_template_settings_story.dart',
    builder: story_14.buildImageSaveTemplateSettingsStory,
  ),
  DevStoryEntry(
    id: 'studio.chat_surfaces',
    category: DevStoryCategory.studio,
    title: 'Chat Branch, Error & Actions',
    subtitle: 'studio/widgets/chat/*',
    icon: Icons.chat_bubble_outline_rounded,
    width: 416,
    estimatedHeight: 680,
    order: 10,
    sourcePath: 'lib/ui/developer/stories/studio/studio_chat_story.dart',
    builder: story_26.buildStudioChatStory,
  ),
  DevStoryEntry(
    id: 'studio.agent_process_timeline',
    category: DevStoryCategory.studio,
    title: 'Agent Process Timeline',
    subtitle: 'studio/widgets/chat/agent_process_timeline.dart',
    icon: Icons.timeline_rounded,
    width: 440,
    estimatedHeight: 540,
    order: 15,
    sourcePath:
        'lib/ui/developer/stories/studio/agent_process_timeline_story.dart',
    builder: story_24.buildAgentProcessTimelineStory,
  ),
  DevStoryEntry(
    id: 'studio.inpaint',
    category: DevStoryCategory.studio,
    title: 'Inpaint ToolDock, Cost & Geometry',
    subtitle: 'studio/widgets/inpaint/*',
    icon: Icons.brush_outlined,
    width: 448,
    estimatedHeight: 540,
    order: 20,
    sourcePath: 'lib/ui/developer/stories/studio/studio_inpaint_story.dart',
    builder: story_28.buildStudioInpaintStory,
  ),
  DevStoryEntry(
    id: 'studio.rewind_graph',
    category: DevStoryCategory.studio,
    title: 'Rewind Git Graph & ActionBar',
    subtitle: 'studio/widgets/rewind/*',
    icon: Icons.account_tree_outlined,
    width: 448,
    estimatedHeight: 540,
    order: 30,
    sourcePath: 'lib/ui/developer/stories/studio/studio_rewind_story.dart',
    builder: story_29.buildStudioRewindStory,
  ),
  DevStoryEntry(
    id: 'studio.controls_library',
    category: DevStoryCategory.studio,
    title: 'ResolutionPadPicker & PromptComboCard',
    subtitle: 'studio/widgets/{resolution_pad_picker,prompt_combo_card}',
    icon: Icons.aspect_ratio_rounded,
    width: 448,
    estimatedHeight: 820,
    order: 40,
    sourcePath:
        'lib/ui/developer/stories/studio/studio_controls_library_story.dart',
    builder: story_27.buildStudioControlsLibraryStory,
  ),
  DevStoryEntry(
    id: 'studio.session_board',
    category: DevStoryCategory.studio,
    title: 'SessionTileCard & BoardToolbar',
    subtitle: 'studio/widgets/{session_list,board_annotation_toolbar}',
    icon: Icons.dashboard_customize_outlined,
    width: 448,
    estimatedHeight: 460,
    order: 50,
    sourcePath:
        'lib/ui/developer/stories/studio/studio_session_board_story.dart',
    builder: story_30.buildStudioSessionBoardStory,
  ),
  DevStoryEntry(
    id: 'studio.prompt_inbox_card',
    category: DevStoryCategory.studio,
    title: 'Prompt Inbox Card',
    subtitle: 'studio/widgets/prompt_inbox_card.dart',
    icon: Icons.inbox_outlined,
    width: 400,
    estimatedHeight: 460,
    order: 55,
    sourcePath: 'lib/ui/developer/stories/studio/prompt_inbox_card_story.dart',
    builder: story_25.buildPromptInboxCardStory,
  ),
  DevStoryEntry(
    id: 'studio.tour_coach_card',
    category: DevStoryCategory.studio,
    title: 'Studio Tour Coach Card',
    subtitle: 'studio/widgets/tour/studio_tour_overlay.dart',
    icon: Icons.explore_outlined,
    width: 400,
    estimatedHeight: 360,
    order: 55,
    sourcePath: 'lib/ui/developer/stories/studio/studio_tour_story.dart',
    builder: story_31.buildStudioTourCoachCardStory,
  ),
  DevStoryEntry(
    id: 'studio.tag_autocomplete_card',
    category: DevStoryCategory.studio,
    title: 'Tag Autocomplete Card',
    subtitle: 'studio/widgets/tag_autocomplete_card.dart',
    icon: Icons.auto_awesome_outlined,
    width: 400,
    estimatedHeight: 420,
    order: 58,
    sourcePath:
        'lib/ui/developer/stories/studio/tag_autocomplete_card_story.dart',
    builder: story_32.buildTagAutocompleteCardStory,
  ),
];
