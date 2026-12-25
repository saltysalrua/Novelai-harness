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
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/repositories/novelai_repository_upscale.dart': 2,
  'lib/data/services/atomic_file_writer.dart': 4,
  'lib/data/services/cloud_sync/cloud_sync_apply_scopes.dart': 1,
  'lib/data/services/cloud_sync_crypto.dart': 1,
  'lib/data/services/cloud_sync_service.dart': 2,
  'lib/data/services/comfyui_service.dart': 2,
  'lib/data/services/danbooru_search_service.dart': 1,
  'lib/data/services/danbooru_vector_index_service.dart': 3,
  'lib/data/services/novelai_service.dart': 1,
  'lib/data/services/prompt_library/prompt_library_preview_asset_store.dart': 7,
  'lib/data/services/rtx_upscale_service.dart': 1,
  'lib/data/services/skill_package_service.dart': 1,
  'lib/data/services/tag_dictionary_service.dart': 6,
  'lib/data/services/tag_dictionary_update_service.dart': 5,
  'lib/ui/features/studio/widgets/mobile_composer_dock_switcher.dart': 1,
};

/// 已审计的空类型 `on <Type> {}` 子句存量基线（精确棘轮）。
const Map<String, int> kEmptyOnClauseBaseline = {
  'lib/core/utils/http_protocol_helpers.dart': 1,
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/services/danbooru_vector_index_service.dart': 1,
  'lib/data/services/image_file_store.dart': 1,
  'lib/data/services/image_storage_directory_service.dart': 1,
  'lib/data/services/image_thumbnail_service.dart': 5,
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

/// 已审计的 `lib/core/harness/tools/` 依赖 `data/` 存量基线（精确棘轮）。
const Map<String, int> kHarnessToolsToDataBaseline = {
  'lib/core/harness/tools/ai_edit_image_tool.dart': 3,
  'lib/core/harness/tools/annotation_tools.dart': 4,
  'lib/core/harness/tools/anysearch_tools.dart': 2,
  'lib/core/harness/tools/canvas_view_tool.dart': 4,
  'lib/core/harness/tools/character_prompt_tools.dart': 1,
  'lib/core/harness/tools/danbooru_search_tools.dart': 3,
  'lib/core/harness/tools/local_image_path_guard.dart': 4,
  'lib/core/harness/tools/novelai_inpaint_tool.dart': 5,
  'lib/core/harness/tools/novelai_tools.dart': 4,
  'lib/core/harness/tools/prompt_library_tools.dart': 5,
  'lib/core/harness/tools/reference_guide_tools.dart': 3,
  'lib/core/harness/tools/studio_params_tool.dart': 2,
  'lib/core/harness/tools/tool_image_helpers.dart': 1,
  'lib/core/harness/tools/vision_image_codec.dart': 1,
};

/// 已审计的 `lib/core/harness/tools/` 依赖 `dart:ui` 存量基线（精确棘轮）。
const Map<String, int> kHarnessToolsToDartUiBaseline = {
  'lib/core/harness/tools/annotation_tools.dart': 1,
  'lib/core/harness/tools/novelai_inpaint_tool.dart': 1,
  'lib/core/harness/tools/prompt_library_tools.dart': 1,
};

/// 已审计的 `lib/data/` 依赖 Flutter UI / `dart:ui` 存量基线（精确棘轮）。
const Map<String, int> kDataToFlutterUiBaseline = {
  'lib/data/models/canvas_board_models.dart': 1,
  'lib/data/models/image_annotation.dart': 1,
  'lib/data/models/image_palette.dart': 1,
  'lib/data/models/inpaint_models.dart': 1,
  'lib/data/repositories/novelai_repository.dart': 1,
  'lib/data/services/anlas_calculator.dart': 1,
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
  'lib/ui/features/settings/widgets/defaults_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/extensions_settings_tab.dart': 2,
  'lib/ui/features/settings/widgets/mcp_server_editor_dialog.dart': 1,
  'lib/ui/features/settings/widgets/presets_settings_tab.dart': 3,
  'lib/ui/features/settings/widgets/skill_card.dart': 1,
  'lib/ui/features/settings/widgets/skill_editor_dialog.dart': 1,
  'lib/ui/features/settings/widgets/skill_settings_actions.dart': 1,
  'lib/ui/features/settings/widgets/tool_card.dart': 1,
  'lib/ui/features/settings/widgets/tool_editor_dialog.dart': 1,
  'lib/ui/features/studio/views/studio_pending_prompt_coordinator.dart': 1,
  'lib/ui/features/studio/widgets/agent_chat_blocks.dart': 2,
  'lib/ui/features/studio/widgets/agent_chat_card.dart': 3,
  'lib/ui/features/studio/widgets/agent_chat_input_bar.dart': 2,
  'lib/ui/features/studio/widgets/agent_chat_messages.dart': 2,
  'lib/ui/features/studio/widgets/agent_rewind_view.dart': 1,
  'lib/ui/features/studio/widgets/chat/agent_chat_queued_messages_strip.dart':
      1,
  'lib/ui/features/studio/widgets/chat/assistant_message_item.dart': 2,
  'lib/ui/features/studio/widgets/chat/tool_call_blocks.dart': 1,
  'lib/ui/features/studio/widgets/chat/user_message_row.dart': 1,
  'lib/ui/features/studio/widgets/chat_context_status.dart': 1,
  'lib/ui/features/studio/widgets/chat_image_attachment.dart': 2,
  'lib/ui/features/studio/widgets/inline_agent_question_card.dart': 1,
  'lib/ui/features/studio/widgets/prompt_inbox_organizer_settings_dialog.dart':
      1,
  'lib/ui/features/studio/widgets/slash_command_overlay.dart': 2,
};

/// 已审计的 `settings` <-> `studio` 跨特性依赖存量基线（精确棘轮）。
const Map<String, int> kSettingsStudioCrossFeatureBaseline = {
  'lib/ui/features/settings/views/settings_dialog.dart': 1,
  'lib/ui/features/settings/widgets/bill_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/cloud_sync_settings_tab.dart': 1,
  'lib/ui/features/settings/widgets/defaults_settings_tab.dart': 1,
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

/// 已审计的非控制器 `lib/ui/features/` 依赖 `dart:io` 存量基线（精确棘轮）。
/// 新增文件选择或磁盘 I/O 请走 `LocalFilePickerService` / `LocalFileImage` 或控制器注入。
const Map<String, int> kUiFeaturesDartIoBaseline = {
  'lib/ui/features/settings/widgets/extensions_settings_tab.dart': 1,
  'lib/ui/features/studio/widgets/board_image_card.dart': 1,
  'lib/ui/features/studio/widgets/character_mention_overlay.dart': 1,
  'lib/ui/features/studio/widgets/chat/tool_call_blocks.dart': 1,
  'lib/ui/features/studio/widgets/chat_image_attachment.dart': 1,
  'lib/ui/features/studio/widgets/chat_mention_text_controller.dart': 1,
  'lib/ui/features/studio/widgets/image_stream_view.dart': 1,
  'lib/ui/features/studio/widgets/prompt_combo_apply_dialog.dart': 1,
  'lib/ui/features/studio/widgets/prompt_extension_deck.dart': 1,
  'lib/ui/features/studio/widgets/prompt_inbox_detail_dialog.dart': 1,
  'lib/ui/features/studio/widgets/prompt_library/prompt_card_primitives.dart':
      1,
  'lib/ui/features/studio/widgets/prompt_series_widgets.dart': 1,
};
