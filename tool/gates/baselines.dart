// 静态门禁的存量棘轮基线（单一事实源）。
//
// 所有基线均为对称精确棘轮（symmetric exact ratchet）：
// - 实际命中 > 基线：阻断（禁止新增跨层依赖 / 空 catch）；
// - 实际命中 < 基线（含基线条目归零）：阻断（要求同步收紧或删除陈旧基线条目）。

/// 已审计的低风险清理/释放/格式探测与中风险降级空 catch 基线 (file -> exact count)。
/// 禁止新增任何超出基线的空 `catch (...) {}`；新错误处理应通过
/// `DiagnosticLogger.logError(...)` 记录诊断信息。
const Map<String, int> kEmptyCatchBaseline = {
  'lib/core/harness/mcp/mcp_client.dart': 2,
  'lib/core/harness/mcp/mcp_manager.dart': 2,
  'lib/core/harness/providers/provider_http_transport.dart': 1,
  'lib/core/harness/tools/pipeline_tool.dart': 1,
  'lib/data/repositories/board_layout_store.dart': 2,
  'lib/data/repositories/novelai/novelai_history_store.dart': 3,
  'lib/data/services/atomic_file_writer.dart': 4,
  'lib/data/services/cloud_sync_crypto.dart': 1,
  'lib/data/services/cloud_sync_service.dart': 2,
  'lib/data/services/danbooru_vector/danbooru_vector_bundle_downloader.dart': 3,
  'lib/data/services/novelai/novelai_msgpack_stream.dart': 1,
  'lib/data/services/prompt_library/prompt_library_preview_asset_store.dart': 7,
  'lib/data/services/rtx_upscale_service.dart': 1,
  'lib/data/services/skill_package_service.dart': 1,
  'lib/data/services/tag_dictionary/tag_dictionary_sqlite_importer.dart': 4,
  'lib/data/services/tag_dictionary_service.dart': 2,
  'lib/data/services/tag_dictionary_update_service.dart': 4,
  'lib/ui/features/studio/widgets/mobile_composer_dock_switcher.dart': 1,
};

/// 已审计的空类型 `on <Type> {}` 子句存量基线（精确棘轮）。
const Map<String, int> kEmptyOnClauseBaseline = {
  'lib/core/utils/http_protocol_helpers.dart': 1,
  'lib/data/repositories/novelai/novelai_history_store.dart': 1,
  'lib/data/services/danbooru_vector_index_service.dart': 1,
  'lib/data/services/image_file_store.dart': 1,
  'lib/data/services/image_storage_directory_service.dart': 1,
  'lib/data/services/image_thumbnail_service.dart': 4,
  'lib/ui/features/settings/views/settings_dialog.dart': 2,
  'lib/ui/features/studio/view_models/comfyui/comfyui_controller.dart': 1,
  'lib/ui/features/studio/view_models/studio_view_model.dart': 1,
};

/// 已审计的空 `.catchError((...) {})` 回调存量基线（精确棘轮）。
const Map<String, int> kEmptyCatchErrorBaseline = {
  'lib/core/harness/agent_harness_context_helpers.dart': 1,
  'lib/data/services/config_service.dart': 2,
  'lib/data/services/session_log_service.dart': 1,
  'lib/data/services/tag_dictionary_service.dart': 1,
  'lib/data/services/tag_dictionary_update_service.dart': 1,
  'lib/ui/features/studio/widgets/watermark_position_overlay.dart': 1,
};

/// 已审计的 `lib/data/` 依赖 Flutter UI / `dart:ui` 存量基线（精确棘轮）。
const Map<String, int> kDataToFlutterUiBaseline = {
  'lib/data/models/canvas_board_models.dart': 1,
  'lib/data/models/image_annotation.dart': 1,
  'lib/data/models/inpaint_models.dart': 1,
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/services/annotation_overlay_renderer.dart': 2,
  'lib/data/services/engine_image_codec.dart': 1,
  'lib/data/services/image_thumbnail_service.dart': 1,
  'lib/data/services/inpaint_service.dart': 1,
  'lib/data/services/window_state_service.dart': 1,
};

/// 已审计的非控制器 `lib/ui/` 依赖 `core/harness/` 存量基线（精确棘轮）。
const Map<String, int> kUiToCoreHarnessBaseline = {
  'lib/ui/core/l10n/skill_error_l10n.dart': 1,
  'lib/ui/features/settings/views/settings_dialog.dart': 1,
  'lib/ui/features/settings/widgets/extensions_settings_tab.dart': 2,
  'lib/ui/features/settings/widgets/mcp_server_editor_dialog.dart': 1,
  'lib/ui/features/settings/widgets/presets_settings_tab.dart': 3,
  'lib/ui/features/settings/widgets/skill_card.dart': 1,
  'lib/ui/features/settings/widgets/skill_editor_dialog.dart': 1,
  'lib/ui/features/settings/widgets/skill_settings_actions.dart': 1,
  'lib/ui/features/settings/widgets/tool_card.dart': 1,
  'lib/ui/features/settings/widgets/tool_editor_dialog.dart': 1,
  'lib/ui/features/studio/widgets/agent_chat_blocks.dart': 2,
  'lib/ui/features/studio/widgets/agent_chat_card.dart': 2,
  'lib/ui/features/studio/widgets/agent_chat_input_bar.dart': 1,
  'lib/ui/features/studio/widgets/agent_chat_messages.dart': 2,
  'lib/ui/features/studio/widgets/chat/assistant_message_item.dart': 2,
  'lib/ui/features/studio/widgets/chat/tool_call_blocks.dart': 1,
  'lib/ui/features/studio/widgets/chat/user_message_row.dart': 1,
  'lib/ui/features/studio/widgets/prompt_inbox_organizer_settings_dialog.dart':
      1,
  'lib/ui/features/studio/widgets/slash_suggestion_panel.dart': 2,
};

/// 已审计的 `settings` <-> `studio` 跨特性依赖存量基线（精确棘轮）。
const Map<String, int> kSettingsStudioCrossFeatureBaseline = {
  'lib/ui/features/settings/views/settings_dialog.dart': 1,
  'lib/ui/features/settings/widgets/bill_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/cloud_sync_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/extensions_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/models_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/presets_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/skill_settings_actions.dart': 1,
  'lib/ui/features/studio/views/studio_view.dart': 1,
  'lib/ui/features/studio/widgets/canvas/canvas_quick_docks.dart': 1,
  'lib/ui/features/studio/widgets/cloud_sync_popover.dart': 1,
  'lib/ui/features/studio/widgets/prompt_library_sync_dialog.dart': 1,
  'lib/ui/features/studio/widgets/studio_sidebar.dart': 1,
};

/// 已审计的非标尺裸数字间距调用存量基线 (`EdgeInsets.*` 与无子组件单轴 `SizedBox`，精确棘轮)。
/// 命中 `AppSpacing` 标尺 (`2/4/6/8/10/12/14/16/20/24`) 的裸间距零容忍阻断；非标尺存量仅允许收紧、禁止新增。
const Map<String, int> kRawSpacingBaseline = {
  'lib/ui/core/widgets/app_badge.dart': 1,
  'lib/ui/core/widgets/app_bottom_sheet.dart': 1,
  'lib/ui/core/widgets/app_color_picker_dialog.dart': 3,
  'lib/ui/core/widgets/app_confirm_dialog.dart': 1,
  'lib/ui/core/widgets/app_copyable_box.dart': 1,
  'lib/ui/core/widgets/app_dialog_scaffold.dart': 2,
  'lib/ui/core/widgets/app_dropdown.dart': 1,
  'lib/ui/core/widgets/app_empty_state.dart': 1,
  'lib/ui/core/widgets/app_form_chrome.dart': 2,
  'lib/ui/core/widgets/app_nav_tile.dart': 1,
  'lib/ui/core/widgets/app_prompt_dialog.dart': 1,
  'lib/ui/core/widgets/app_resize_divider.dart': 1,
  'lib/ui/core/widgets/app_search_field.dart': 2,
  'lib/ui/core/widgets/app_segmented_cards.dart': 4,
  'lib/ui/core/widgets/app_segmented_controls.dart': 2,
  'lib/ui/core/widgets/app_text_fields.dart': 3,
  'lib/ui/core/widgets/app_thumbnail_card.dart': 2,
  'lib/ui/features/settings/views/settings_dialog_layout.dart': 6,
  'lib/ui/features/settings/widgets/bill/bill_image_card_list.dart': 1,
  'lib/ui/features/settings/widgets/bill/bill_image_table.dart': 1,
  'lib/ui/features/settings/widgets/danbooru_vector_pack_dialog.dart': 1,
  'lib/ui/features/settings/widgets/drawing/drawing_settings_sections.dart': 1,
  'lib/ui/features/settings/widgets/extensions/extensions_cards_and_dialogs.dart':
      3,
  'lib/ui/features/settings/widgets/mcp_server_editor_dialog.dart': 3,
  'lib/ui/features/settings/widgets/mobile_dock_settings_section.dart': 5,
  'lib/ui/features/settings/widgets/model_profile_dialog.dart': 4,
  'lib/ui/features/settings/widgets/models/models_settings_sections.dart': 1,
  'lib/ui/features/settings/widgets/skill_editor_dialog.dart': 2,
  'lib/ui/features/settings/widgets/tool_editor_dialog.dart': 2,
  'lib/ui/features/studio/views/studio_view_mobile_chrome.dart': 4,
  'lib/ui/features/studio/widgets/agent_chat_blocks.dart': 1,
  'lib/ui/features/studio/widgets/agent_chat_card.dart': 1,
  'lib/ui/features/studio/widgets/annotation_history_strip.dart': 1,
  'lib/ui/features/studio/widgets/board/board_floating_overlays.dart': 2,
  'lib/ui/features/studio/widgets/board_annotation_toolbar.dart': 1,
  'lib/ui/features/studio/widgets/board_image_card.dart': 1,
  'lib/ui/features/studio/widgets/canvas/canvas_quick_docks.dart': 3,
  'lib/ui/features/studio/widgets/canvas/image_stream_cards.dart': 2,
  'lib/ui/features/studio/widgets/canvas/mobile_studio_floating_dock.dart': 2,
  'lib/ui/features/studio/widgets/canvas_history_sidebar.dart': 1,
  'lib/ui/features/studio/widgets/canvas_position_floating_controls.dart': 2,
  'lib/ui/features/studio/widgets/character_mention_panel.dart': 1,
  'lib/ui/features/studio/widgets/character_position_overlay.dart': 3,
  'lib/ui/features/studio/widgets/chat/agent_chat_card_views.dart': 1,
  'lib/ui/features/studio/widgets/chat/agent_chat_composer_shells.dart': 4,
  'lib/ui/features/studio/widgets/chat/agent_chat_model_picker_sheet.dart': 3,
  'lib/ui/features/studio/widgets/chat/user_message_row.dart': 1,
  'lib/ui/features/studio/widgets/chat_mention_text_controller.dart': 9,
  'lib/ui/features/studio/widgets/cloud_sync_popover.dart': 2,
  'lib/ui/features/studio/widgets/compact_prompt_popover.dart': 2,
  'lib/ui/features/studio/widgets/fixed_affixes_card_content.dart': 1,
  'lib/ui/features/studio/widgets/image_canvas_actions.dart': 2,
  'lib/ui/features/studio/widgets/inpaint/inpaint_bottom_controls_bar.dart': 4,
  'lib/ui/features/studio/widgets/inpaint/inpaint_canvas_layout.dart': 1,
  'lib/ui/features/studio/widgets/inpaint/inpaint_compact_controls.dart': 10,
  'lib/ui/features/studio/widgets/inpaint/inpaint_result_review_pill.dart': 3,
  'lib/ui/features/studio/widgets/inpaint/inpaint_tool_dock.dart': 4,
  'lib/ui/features/studio/widgets/metadata_reader_dialog.dart': 6,
  'lib/ui/features/studio/widgets/notification_center_popover.dart': 4,
  'lib/ui/features/studio/widgets/novelai_key_switcher.dart': 2,
  'lib/ui/features/studio/widgets/palette_inspector_dialog.dart': 2,
  'lib/ui/features/studio/widgets/parameters/parameters_model_section.dart': 1,
  'lib/ui/features/studio/widgets/parameters/parameters_seed_settings_overlay.dart':
      2,
  'lib/ui/features/studio/widgets/parameters_page.dart': 2,
  'lib/ui/features/studio/widgets/precise_reference_page.dart': 1,
  'lib/ui/features/studio/widgets/prompt_combo_apply_dialog.dart': 4,
  'lib/ui/features/studio/widgets/prompt_combo_card.dart': 1,
  'lib/ui/features/studio/widgets/prompt_combo_edit_dialog.dart': 2,
  'lib/ui/features/studio/widgets/prompt_combo_editor/prompt_combo_editor_sections.dart':
      3,
  'lib/ui/features/studio/widgets/prompt_combo_editor/prompt_combo_picker_sheets.dart':
      1,
  'lib/ui/features/studio/widgets/prompt_editor_card.dart': 3,
  'lib/ui/features/studio/widgets/prompt_extension_deck.dart': 1,
  'lib/ui/features/studio/widgets/prompt_inbox_card.dart': 4,
  'lib/ui/features/studio/widgets/prompt_inbox_detail_dialog.dart': 1,
  'lib/ui/features/studio/widgets/prompt_inbox_organizer_log_panel.dart': 4,
  'lib/ui/features/studio/widgets/prompt_inbox_organizer_settings_dialog.dart':
      3,
  'lib/ui/features/studio/widgets/prompt_library/prompt_library_toolbar.dart':
      7,
  'lib/ui/features/studio/widgets/prompt_library/prompt_library_toolbar_controls.dart':
      3,
  'lib/ui/features/studio/widgets/prompt_library_sync_dialog.dart': 6,
  'lib/ui/features/studio/widgets/prompt_library_view.dart': 1,
  'lib/ui/features/studio/widgets/prompt_organizer_log_item.dart': 3,
  'lib/ui/features/studio/widgets/prompt_series_widgets.dart': 5,
  'lib/ui/features/studio/widgets/prompts_page.dart': 1,
  'lib/ui/features/studio/widgets/resolution_pad_picker.dart': 1,
  'lib/ui/features/studio/widgets/resolution_pad_ratio_section.dart': 4,
  'lib/ui/features/studio/widgets/studio_shared.dart': 1,
  'lib/ui/features/studio/widgets/studio_sidebar.dart': 1,
  'lib/ui/features/studio/widgets/studio_status_strip.dart': 5,
  'lib/ui/features/studio/widgets/tag_autocomplete_card.dart': 4,
  'lib/ui/features/studio/widgets/tag_browser_dialog.dart': 1,
  'lib/ui/features/studio/widgets/tag_suggestion_tile.dart': 1,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_diff_cards.dart': 6,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_diff_dialog.dart': 1,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_history_dialog.dart': 5,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_shared.dart': 1,
  'lib/ui/shared/widgets/prompt_organizer_category_selector.dart': 1,
};

/// 已审计的非标尺裸数字透明度调用存量基线 (`.withValues(alpha: <literal>)`，精确棘轮)。
/// 命中 `AppOpacity` 18 个语义令牌的裸小数零容忍阻断；`0`/`0.0`/`1`/`1.0` 允许直写；
/// 非标尺存量仅允许收紧、禁止新增。
const Map<String, int> kRawOpacityBaseline = {
  'lib/ui/core/widgets/app_action_button.dart': 1,
  'lib/ui/core/widgets/app_async_icon_button.dart': 1,
  'lib/ui/core/widgets/app_copyable_box.dart': 1,
  'lib/ui/core/widgets/app_nav_tile.dart': 1,
  'lib/ui/core/widgets/app_number_slider.dart': 1,
  'lib/ui/core/widgets/app_progress_bar.dart': 1,
  'lib/ui/core/widgets/app_segmented_cards.dart': 3,
  'lib/ui/core/widgets/app_segmented_controls.dart': 1,
  'lib/ui/core/widgets/app_thumbnail_card.dart': 1,
  'lib/ui/core/widgets/app_toast.dart': 2,
  'lib/ui/features/studio/views/studio_view_mobile_chrome.dart': 2,
  'lib/ui/features/studio/widgets/agent_chat_blocks.dart': 2,
  'lib/ui/features/studio/widgets/board_image_card.dart': 1,
  'lib/ui/features/studio/widgets/board_note_card.dart': 1,
  'lib/ui/features/studio/widgets/board_wire_painter.dart': 1,
  'lib/ui/features/studio/widgets/canvas/canvas_status_overlays.dart': 1,
  'lib/ui/features/studio/widgets/canvas/image_stream_cards.dart': 1,
  'lib/ui/features/studio/widgets/canvas_position_floating_controls.dart': 1,
  'lib/ui/features/studio/widgets/character_position_overlay.dart': 5,
  'lib/ui/features/studio/widgets/chat/agent_chat_composer_shells.dart': 2,
  'lib/ui/features/studio/widgets/chat/agent_chat_streaming_markdown.dart': 2,
  'lib/ui/features/studio/widgets/chat/agent_process_timeline.dart': 1,
  'lib/ui/features/studio/widgets/chat/chat_model_error_card.dart': 1,
  'lib/ui/features/studio/widgets/chat/tool_call_blocks.dart': 4,
  'lib/ui/features/studio/widgets/chat/user_message_row.dart': 1,
  'lib/ui/features/studio/widgets/chat_mention_text_controller.dart': 1,
  'lib/ui/features/studio/widgets/generate_dock.dart': 1,
  'lib/ui/features/studio/widgets/inline_agent_question_card.dart': 1,
  'lib/ui/features/studio/widgets/inpaint/inpaint_canvas_gestures.dart': 1,
  'lib/ui/features/studio/widgets/inpaint/inpaint_canvas_painters.dart': 5,
  'lib/ui/features/studio/widgets/inpaint/inpaint_compact_controls.dart': 1,
  'lib/ui/features/studio/widgets/parameters/parameters_seed_and_sampler_row.dart':
      1,
  'lib/ui/features/studio/widgets/precise_reference_page.dart': 3,
  'lib/ui/features/studio/widgets/prompt_combo_card.dart': 1,
  'lib/ui/features/studio/widgets/prompt_combo_editor/prompt_combo_editor_sections.dart':
      2,
  'lib/ui/features/studio/widgets/prompt_extension_deck.dart': 1,
  'lib/ui/features/studio/widgets/prompt_inbox_card.dart': 1,
  'lib/ui/features/studio/widgets/prompt_organizer_log_item.dart': 9,
  'lib/ui/features/studio/widgets/resolution_pad_picker.dart': 5,
  'lib/ui/features/studio/widgets/resolution_pad_ratio_section.dart': 2,
  'lib/ui/features/studio/widgets/rewind/rewind_timeline_rail_painter.dart': 1,
  'lib/ui/features/studio/widgets/rewind/rewind_timeline_row.dart': 5,
  'lib/ui/features/studio/widgets/rich_prompt_text_controller.dart': 1,
  'lib/ui/features/studio/widgets/session_list/session_list_controls.dart': 2,
  'lib/ui/features/studio/widgets/session_list/session_tile_surface.dart': 1,
  'lib/ui/features/studio/widgets/studio_shared.dart': 1,
  'lib/ui/features/studio/widgets/tag_autocomplete_card.dart': 2,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_diff_cards.dart': 2,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_history_dialog.dart': 3,
};

/// 已审计的非特性层裸数字毫秒时长存量基线 (`Duration(milliseconds: <literal>)`，精确棘轮)。
/// 业务特性层 (`lib/ui/features/` 视图与组件) 与全仓运行期 `.flipped` 零容忍阻断；
/// 非特性层基础定时器/演示计时存量仅允许收紧、禁止新增。
const Map<String, int> kRawMotionDurationBaseline = {
  'lib/ui/core/models/app_banner_models.dart': 1,
  'lib/ui/core/widgets/app_copy_feedback_mixin.dart': 1,
  'lib/ui/core/widgets/app_floating_dock.dart': 1,
  'lib/ui/core/widgets/app_search_field.dart': 1,
  'lib/ui/core/widgets/app_toast.dart': 2,
  'lib/ui/core/widgets/app_tooltip.dart': 3,
  'lib/ui/core/widgets/stable_scrollbar.dart': 1,
  'lib/ui/developer/stories/core/buttons_story.dart': 3,
  'lib/ui/developer/stories/shared/cloud_sync_and_organizer_story.dart': 5,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_diff_cards.dart': 1,
};
