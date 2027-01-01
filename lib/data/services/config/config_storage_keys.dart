/// `ConfigService` 持久化键常量单一事实源（125 个 SharedPreferences 键与 SecretStore 前缀）。
abstract final class ConfigStorageKeys {
  static const String novelAiKey = 'novelai_key';
  static const String novelAiKeys = 'novelai_api_keys_json';
  static const String activeNovelAiKeyId = 'novelai_active_api_key_id';
  static const String anySearchApiKey = 'anysearch_api_key';
  static const String model = 'novelai_model';
  static const String sampler = 'novelai_sampler';
  static const String noiseSchedule = 'novelai_noise_schedule';
  static const String resolution = 'novelai_resolution';
  static const String customWidth = 'novelai_custom_width';
  static const String customHeight = 'novelai_custom_height';
  static const String favoriteResolutions = 'novelai_favorite_resolutions_json';
  static const String recentResolutions = 'novelai_recent_resolutions_json';
  static const String steps = 'novelai_steps';
  static const String scale = 'novelai_scale';
  static const String cfgRescale = 'novelai_cfg_rescale';
  static const String opusFreeMode = 'novelai_opus_free_mode';
  static const String themeMode = 'novelai_theme_mode';
  static const String accentMode = 'novelai_accent_mode';
  static const String accentVariant = 'novelai_accent_variant';
  static const String accentSeedColor = 'novelai_accent_seed_color';
  static const String backgroundMode = 'novelai_background_mode';
  static const String customLightBackground = 'novelai_custom_light_background';
  static const String customDarkBackground = 'novelai_custom_dark_background';
  static const String shadowIntensity = 'novelai_shadow_intensity';
  static const String showSurfaceBorders = 'novelai_show_surface_borders';
  static const String enableGlassEffect = 'novelai_enable_glass_effect';
  static const String localePreference = 'novelai_locale_preference';
  static const String uiZoom = 'novelai_ui_zoom';
  static const String mobileDockConfig = 'novelai_mobile_dock_config_json';
  static const String maxFrameRate = 'novelai_max_frame_rate';
  static const String reduceMotion = 'novelai_reduce_motion';
  static const String disableHaptics = 'novelai_disable_haptics';
  static const String proxyMode = 'novelai_proxy_mode';
  static const String customProxyUrl = 'novelai_custom_proxy_url';
  static const String enableStreamPreview = 'novelai_enable_stream_preview';
  static const String enableTagAutocomplete = 'novelai_enable_tag_autocomplete';
  static const String showTagTranslations = 'novelai_show_tag_translations';
  static const String showTagCategoryColors =
      'novelai_show_tag_category_colors';
  static const String enableTagDictAutoUpdate =
      'novelai_enable_tag_dictionary_auto_update';
  static const String enableImagePersistence =
      'novelai_enable_image_persistence';
  static const String maxPersistentImages = 'novelai_max_persistent_images';
  static const String autoSaveImages = 'novelai_auto_save_images';
  static const String androidGalleryExport = 'novelai_android_gallery_export';
  static const String androidExportTreeUri = 'novelai_android_export_tree_uri';
  static const String prefix = 'novelai_prefix';
  static const String suffix = 'novelai_suffix';
  static const String negative = 'novelai_negative';
  static const String saveDir = 'novelai_save_dir';
  static const String imageSaveTemplate = 'novelai_image_save_template';
  static const String stripMetadata = 'novelai_strip_metadata';
  static const String enableWatermark = 'novelai_enable_watermark';
  static const String keepOriginalImage = 'novelai_keep_original_image';
  static const String watermarkConfig = 'novelai_watermark_config';

  // 完整工作台快照独立于设置页默认值；旧散项仅用于首次迁移。
  static const String studioParameters = 'novelai_studio_parameters';
  static const String lastPrompt = 'novelai_last_prompt';
  static const String applyFixedPrompts = 'novelai_apply_fixed_prompts';
  static const String characterPrompts = 'novelai_character_prompts';
  static const String characterAiPosition = 'novelai_character_ai_position';
  static const String seedMode = 'novelai_seed_mode';
  static const String seedTiming = 'novelai_seed_timing';

  static const String rtxUpscaleScale = 'novelai_rtx_upscale_scale';

  // ComfyUI 模式持久化 Keys
  static const String comfyUiEnabled = 'novelai_comfyui_enabled';
  static const String comfyUiBaseUrl = 'novelai_comfyui_base_url';
  static const String comfyUiPromptNodeId = 'novelai_comfyui_prompt_node_id';
  static const String comfyUiResolutionNodeId =
      'novelai_comfyui_resolution_node_id';
  static const String comfyUiParamsNodeId = 'novelai_comfyui_params_node_id';
  static const String comfyUiSampler = 'novelai_comfyui_sampler';
  static const String comfyUiScheduler = 'novelai_comfyui_scheduler';

  // 全域云同步持久化 Keys
  static const String promptSyncEndpoint = 'novelai_prompt_sync_endpoint';
  static const String promptSyncToken = 'novelai_prompt_sync_token';
  static const String promptSyncNamespace = 'novelai_prompt_sync_namespace';
  static const String promptSyncAutoEnabled =
      'novelai_prompt_sync_auto_enabled';
  static const String promptSyncAutoIntervalMinutes =
      'novelai_prompt_sync_auto_interval_minutes';
  static const String cloudSyncEnabledScopes =
      'novelai_cloud_sync_enabled_scopes_json';
  static const String cloudSyncSecretsE2ee = 'novelai_cloud_sync_secrets_e2ee';
  static const String cloudSyncE2eePassphrase =
      'novelai_cloud_sync_e2ee_passphrase';
  static const String cloudSyncIncludeSessionImages =
      'novelai_cloud_sync_include_session_images';
  static const String cloudSyncDailyRequestBudget =
      'novelai_cloud_sync_daily_request_budget';

  // 语义检索与重排持久化 Keys (密钥独立走 SecretStore)
  static const String semanticSearchConfig =
      'novelai_semantic_search_config_json';
  static const String semanticEmbeddingApiKey =
      'novelai_semantic_embedding_api_key';
  static const String semanticRerankApiKey = 'novelai_semantic_rerank_api_key';
  static const String inboxOrganizerProviderId =
      'novelai_inbox_organizer_provider_id';
  static const String inboxOrganizerModelId =
      'novelai_inbox_organizer_model_id';
  static const String inboxOrganizerThinkingEffort =
      'novelai_inbox_organizer_thinking_effort';
  static const String inboxAutoRerunPreview =
      'novelai_inbox_auto_rerun_preview';
  static const String inboxOrganizerExcludedCategories =
      'novelai_inbox_organizer_excluded_categories_json';
  static const String inboxOrganizerPresetId =
      'novelai_inbox_organizer_preset_id';
  static const String inboxOrganizerCustomInstructions =
      'novelai_inbox_organizer_custom_instructions';

  // 页面布局持久化 Keys
  static const String splitLeftWidth = 'novelai_layout_split_left_width';
  static const String splitRightWidth = 'novelai_layout_split_right_width';
  static const String sidebarActiveTab = 'novelai_layout_sidebar_active_tab';
  static const String promptTabbedMode = 'novelai_layout_prompt_tabbed_mode';
  static const String promptActiveTab = 'novelai_layout_prompt_active_tab';
  static const String deckActiveTab = 'novelai_layout_deck_active_tab';
  static const String canvasHistoryOpen = 'novelai_layout_canvas_history_open';
  static const String leftSidebarCollapsed =
      'novelai_layout_left_sidebar_collapsed';
  static const String resolutionRatioMpMode =
      'novelai_layout_resolution_ratio_mp_mode';
  static const String resolutionOpusFreeLocked =
      'novelai_layout_resolution_opus_free_locked';
  static const String promptLibrarySortMode =
      'novelai_prompt_library_sort_mode';
  static const String androidStoragePermissionPrompted =
      'novelai_android_storage_permission_prompted';

  // 提示词输入框高度持久化 Keys
  static const String promptHeightStacked =
      'novelai_layout_prompt_height_stacked';
  static const String negativeHeightStacked =
      'novelai_layout_negative_height_stacked';
  static const String promptHeightTabbed =
      'novelai_layout_prompt_height_tabbed';
  static const String negativeHeightTabbed =
      'novelai_layout_negative_height_tabbed';
  static const String prefixHeight = 'novelai_layout_prefix_height';
  static const String suffixHeight = 'novelai_layout_suffix_height';
  static const String characterPromptHeight =
      'novelai_layout_char_prompt_height';
  static const String characterNegativeHeight =
      'novelai_layout_char_negative_height';

  // Agent 对话草稿与活跃会话持久化 Keys
  static const String chatDraft = 'novelai_chat_draft';
  static const String activeSessionId = 'novelai_active_session_id';

  // 窗口状态持久化 Keys
  static const String windowWidth = 'novelai_window_width';
  static const String windowHeight = 'novelai_window_height';
  static const String windowPosX = 'novelai_window_pos_x';
  static const String windowPosY = 'novelai_window_pos_y';
  static const String windowMaximized = 'novelai_window_maximized';

  static const String llmBaseUrl = 'llm_base_url';
  static const String llmApiKey = 'llm_api_key';
  static const String llmModel = 'llm_model';
  static const String llmTemperature = 'llm_temperature';
  static const String llmProviders = 'llm_providers_json';
  static const String activeLlmProviderId = 'active_llm_provider_id';
  static const String imageEditProviderId = 'image_edit_provider_id';
  static const String imageEditModelId = 'image_edit_model_id';
  static const String agentMaxTurns = 'novelai_agent_max_turns';
  static const String agentMaxRetries = 'novelai_agent_max_retries';
  static const String agentCompactionEnabled =
      'novelai_agent_compaction_enabled';
  static const String agentBackgroundCompaction =
      'novelai_agent_background_compaction';
  static const String agentPersistentImages = 'novelai_agent_persistent_images';
  static const String agentRetainedHistoryImages =
      'novelai_agent_retained_history_images';
  static const String compactionProviderId = 'novelai_compaction_provider_id';
  static const String compactionModelId = 'novelai_compaction_model_id';
  static const String workspaceDirectory = 'novelai_workspace_directory';
  static const String workspaceActiveProject =
      'novelai_workspace_active_project';
  static const String workspaceApprovalMode = 'novelai_workspace_approval_mode';
  static const String workspaceApprovedCommands =
      'novelai_workspace_approved_commands_json';
  static const String androidLinuxDistro = 'novelai_android_linux_distro';
  static const String presets = 'agent_presets_json';
  static const String activePresetId = 'active_preset_id';
  static const String customSkills = 'agent_custom_skills_json';
  static const String customTools = 'agent_custom_tools_json';
  static const String mcpServers = 'agent_mcp_servers_json';
  static const String localMcpServerConfig = 'local_mcp_server_config_json';
  static const String localMcpServerAuthToken = 'local_mcp_server_auth_token';

  /// 本机首次使用引导完成状态（设备维度偏好，不纳入云同步）
  static const String onboardingCompleted = 'novelai_onboarding_completed';

  /// 本机工作台功能导览完成状态（设备维度偏好，不纳入云同步）
  static const String studioTourCompleted = 'novelai_studio_tour_completed';

  static const String novelAiKeyItemPrefix = 'novelai_api_key_item_';
  static const String llmProviderApiKeyPrefix = 'novelai_llm_provider_api_key_';
  static const String mcpServerHeadersPrefix = 'novelai_mcp_server_headers_';
  static const String mcpServerEnvPrefix = 'novelai_mcp_server_env_';

  /// 默认槽位复用 `novelai_key` 保持单 Key 零冗余写入，其余多账号槽位按 ID 隔离存储。
  static String novelAiKeySecretKey(String keyId) =>
      keyId == 'default' ? novelAiKey : '$novelAiKeyItemPrefix$keyId';

  static String llmProviderApiKeySecretKey(String providerId) =>
      '$llmProviderApiKeyPrefix$providerId';

  static String mcpServerHeadersSecretKey(String serverId) =>
      '$mcpServerHeadersPrefix$serverId';

  static String mcpServerEnvSecretKey(String serverId) =>
      '$mcpServerEnvPrefix$serverId';
}
