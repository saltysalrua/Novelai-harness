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
  'lib/ui/features/studio/view_models/studio_view_model.dart': 1,
  'lib/ui/features/studio/widgets/watermark_position_overlay.dart': 1,
};

/// 已审计的 `lib/data/` 依赖 Flutter UI / `dart:ui` 存量基线（精确棘轮）。
const Map<String, int> kDataToFlutterUiBaseline = {
  'lib/data/models/canvas_board_models.dart': 1,
  'lib/data/models/image_annotation.dart': 1,
  'lib/data/models/inpaint_models.dart': 1,
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/services/annotation_overlay_renderer.dart': 2,
  'lib/data/services/image_thumbnail_service.dart': 1,
  'lib/data/services/inpaint_service.dart': 1,
  'lib/data/services/skia_image_codec.dart': 1,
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
  'lib/ui/core/widgets/app_badge.dart': 2,
  'lib/ui/core/widgets/app_bottom_sheet.dart': 1,
  'lib/ui/core/widgets/app_color_picker_dialog.dart': 3,
  'lib/ui/core/widgets/app_confirm_dialog.dart': 1,
  'lib/ui/core/widgets/app_copyable_box.dart': 1,
  'lib/ui/core/widgets/app_dialog_scaffold.dart': 2,
  'lib/ui/core/widgets/app_drop_target_overlay.dart': 1,
  'lib/ui/core/widgets/app_dropdown.dart': 2,
  'lib/ui/core/widgets/app_empty_state.dart': 1,
  'lib/ui/core/widgets/app_form_chrome.dart': 3,
  'lib/ui/core/widgets/app_nav_tile.dart': 1,
  'lib/ui/core/widgets/app_prompt_dialog.dart': 1,
  'lib/ui/core/widgets/app_resize_divider.dart': 1,
  'lib/ui/core/widgets/app_search_field.dart': 2,
  'lib/ui/core/widgets/app_segmented_cards.dart': 5,
  'lib/ui/core/widgets/app_segmented_controls.dart': 3,
  'lib/ui/core/widgets/app_text_fields.dart': 3,
  'lib/ui/core/widgets/app_thumbnail_card.dart': 2,
  'lib/ui/features/settings/views/settings_dialog_layout.dart': 6,
  'lib/ui/features/settings/widgets/bill/bill_image_card_list.dart': 1,
  'lib/ui/features/settings/widgets/bill/bill_image_table.dart': 1,
  'lib/ui/features/settings/widgets/danbooru_vector_pack_dialog.dart': 1,
  'lib/ui/features/settings/widgets/drawing/drawing_settings_sections.dart': 1,
  'lib/ui/features/settings/widgets/extensions/extensions_cards_and_dialogs.dart':
      4,
  'lib/ui/features/settings/widgets/mcp_server_editor_dialog.dart': 3,
  'lib/ui/features/settings/widgets/mobile_dock_settings_section.dart': 6,
  'lib/ui/features/settings/widgets/model_card.dart': 1,
  'lib/ui/features/settings/widgets/model_profile_dialog.dart': 4,
  'lib/ui/features/settings/widgets/models/models_settings_sections.dart': 1,
  'lib/ui/features/settings/widgets/presets/presets_profile_section.dart': 1,
  'lib/ui/features/settings/widgets/presets/presets_settings_actions.dart': 1,
  'lib/ui/features/settings/widgets/skill_card.dart': 2,
  'lib/ui/features/settings/widgets/skill_editor_dialog.dart': 2,
  'lib/ui/features/settings/widgets/tool_editor_dialog.dart': 2,
  'lib/ui/features/studio/views/studio_view_mobile_chrome.dart': 4,
  'lib/ui/features/studio/widgets/agent_chat_blocks.dart': 3,
  'lib/ui/features/studio/widgets/agent_chat_card.dart': 1,
  'lib/ui/features/studio/widgets/annotation_history_strip.dart': 1,
  'lib/ui/features/studio/widgets/board/board_floating_overlays.dart': 3,
  'lib/ui/features/studio/widgets/board_annotation_toolbar.dart': 1,
  'lib/ui/features/studio/widgets/board_image_card.dart': 1,
  'lib/ui/features/studio/widgets/canvas/canvas_quick_docks.dart': 3,
  'lib/ui/features/studio/widgets/canvas/canvas_status_overlays.dart': 5,
  'lib/ui/features/studio/widgets/canvas/image_stream_cards.dart': 2,
  'lib/ui/features/studio/widgets/canvas/mobile_studio_floating_dock.dart': 2,
  'lib/ui/features/studio/widgets/canvas_history_sidebar.dart': 1,
  'lib/ui/features/studio/widgets/canvas_position_floating_controls.dart': 2,
  'lib/ui/features/studio/widgets/character_card_item.dart': 1,
  'lib/ui/features/studio/widgets/character_mention_panel.dart': 1,
  'lib/ui/features/studio/widgets/character_position_overlay.dart': 3,
  'lib/ui/features/studio/widgets/chat/agent_chat_card_views.dart': 1,
  'lib/ui/features/studio/widgets/chat/agent_chat_composer_shells.dart': 4,
  'lib/ui/features/studio/widgets/chat/agent_chat_model_picker_lists.dart': 2,
  'lib/ui/features/studio/widgets/chat/agent_chat_model_picker_sheet.dart': 3,
  'lib/ui/features/studio/widgets/chat/agent_chat_streaming_markdown.dart': 1,
  'lib/ui/features/studio/widgets/chat/user_message_row.dart': 1,
  'lib/ui/features/studio/widgets/chat_mention_text_controller.dart': 9,
  'lib/ui/features/studio/widgets/cloud_sync_popover.dart': 2,
  'lib/ui/features/studio/widgets/compact_prompt_popover.dart': 2,
  'lib/ui/features/studio/widgets/fixed_affixes_card_content.dart': 1,
  'lib/ui/features/studio/widgets/image_canvas_actions.dart': 2,
  'lib/ui/features/studio/widgets/inpaint/inpaint_bottom_controls_bar.dart': 4,
  'lib/ui/features/studio/widgets/inpaint/inpaint_canvas_layout.dart': 1,
  'lib/ui/features/studio/widgets/inpaint/inpaint_canvas_painters.dart': 1,
  'lib/ui/features/studio/widgets/inpaint/inpaint_compact_controls.dart': 11,
  'lib/ui/features/studio/widgets/inpaint/inpaint_result_review_pill.dart': 4,
  'lib/ui/features/studio/widgets/inpaint/inpaint_tool_dock.dart': 4,
  'lib/ui/features/studio/widgets/metadata_reader_dialog.dart': 6,
  'lib/ui/features/studio/widgets/mobile_composer_dock_switcher.dart': 1,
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
  'lib/ui/features/studio/widgets/prompt_library/prompt_card_primitives.dart':
      1,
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
  'lib/ui/features/studio/widgets/resolution_pad_ratio_section.dart': 5,
  'lib/ui/features/studio/widgets/studio_shared.dart': 1,
  'lib/ui/features/studio/widgets/studio_sidebar.dart': 1,
  'lib/ui/features/studio/widgets/studio_status_strip.dart': 6,
  'lib/ui/features/studio/widgets/tag_autocomplete_card.dart': 5,
  'lib/ui/features/studio/widgets/tag_browser_dialog.dart': 1,
  'lib/ui/features/studio/widgets/tag_suggestion_tile.dart': 1,
  'lib/ui/features/studio/widgets/watermark_pad_picker.dart': 1,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_diff_cards.dart': 6,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_diff_dialog.dart': 1,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_history_dialog.dart': 5,
  'lib/ui/shared/widgets/cloud_sync/cloud_sync_shared.dart': 2,
  'lib/ui/shared/widgets/prompt_organizer_category_selector.dart': 1,
};
