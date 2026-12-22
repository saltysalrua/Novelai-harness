import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/image_storage_directory_service.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

export 'package:novelai_harness/data/models/app_config.dart';
export 'package:novelai_harness/data/models/cloud_sync_models.dart';
export 'package:novelai_harness/data/models/semantic_search_models.dart';

part 'config_service_studio_prefs.dart';

/// 配置服务核心状态、存储键常量与串行写队列底座
abstract class _ConfigServiceCore {
  /// Offline verification builds can disable discovery without changing stored
  /// app preferences or borrowing credentials from the environment / Pi config.
  static const _autoImportCredentials = bool.fromEnvironment(
    'HARNESS_AUTO_IMPORT_CREDENTIALS',
    defaultValue: true,
  );

  _ConfigServiceCore({
    ImageStorageDirectoryService? imageStorageDirectoryService,
    SecretStore? secretStore,
  }) : _imageStorageDirectories =
           imageStorageDirectoryService ?? ImageStorageDirectoryService(),
       _secretStore = secretStore ?? FlutterSecureStorageSecretStore();

  final ImageStorageDirectoryService _imageStorageDirectories;
  final SecretStore _secretStore;
  SecretStoreException? _secretStoreWarning;

  /// 最近一次加载或保存配置时遇到的系统安全存储告警（若为 null 则表示正常）。
  SecretStoreException? get secretStoreWarning => _secretStoreWarning;

  // ignore: deprecated_member_use_from_same_package
  bool get _usesSeparateSecretStore =>
      _secretStore is! SharedPreferencesSecretStore;

  /// 启动与设置变更共用：安卓需真实读写探测，失败回退应用文档目录。
  Future<String> resolveImageSaveDirectory(String configuredDirectory) =>
      _imageStorageDirectories.resolve(configuredDirectory);

  static const String _keyNovelAiKey = 'novelai_key';
  static const String _keyAnySearchApiKey = 'anysearch_api_key';
  static const String _keyModel = 'novelai_model';
  static const String _keySampler = 'novelai_sampler';
  static const String _keyNoiseSchedule = 'novelai_noise_schedule';
  static const String _keyResolution = 'novelai_resolution';
  static const String _keyCustomWidth = 'novelai_custom_width';
  static const String _keyCustomHeight = 'novelai_custom_height';
  static const String _keySteps = 'novelai_steps';
  static const String _keyScale = 'novelai_scale';
  static const String _keyCfgRescale = 'novelai_cfg_rescale';
  static const String _keyOpusFreeMode = 'novelai_opus_free_mode';
  static const String _keyThemeMode = 'novelai_theme_mode';
  static const String _keyAccentMode = 'novelai_accent_mode';
  static const String _keyAccentVariant = 'novelai_accent_variant';
  static const String _keyAccentSeedColor = 'novelai_accent_seed_color';
  static const String _keyBackgroundMode = 'novelai_background_mode';
  static const String _keyCustomLightBackground =
      'novelai_custom_light_background';
  static const String _keyCustomDarkBackground =
      'novelai_custom_dark_background';
  static const String _keyLocalePreference = 'novelai_locale_preference';
  static const String _keyUiZoom = 'novelai_ui_zoom';
  static const String _keyMobileDockConfig = 'novelai_mobile_dock_config_json';
  static const String _keyMaxFrameRate = 'novelai_max_frame_rate';
  static const String _keyEnableStreamPreview = 'novelai_enable_stream_preview';
  static const String _keyEnableTagAutocomplete =
      'novelai_enable_tag_autocomplete';
  static const String _keyShowTagTranslations = 'novelai_show_tag_translations';
  static const String _keyShowTagCategoryColors =
      'novelai_show_tag_category_colors';
  static const String _keyEnableTagDictAutoUpdate =
      'novelai_enable_tag_dictionary_auto_update';
  static const String _keyEnableImagePersistence =
      'novelai_enable_image_persistence';
  static const String _keyMaxPersistentImages = 'novelai_max_persistent_images';
  static const String _keyAutoSaveImages = 'novelai_auto_save_images';
  static const String _keyAndroidGalleryExport =
      'novelai_android_gallery_export';
  static const String _keyAndroidExportTreeUri =
      'novelai_android_export_tree_uri';
  static const String _keyPrefix = 'novelai_prefix';
  static const String _keySuffix = 'novelai_suffix';
  static const String _keyNegative = 'novelai_negative';
  static const String _keySaveDir = 'novelai_save_dir';
  static const String _keyImageSaveTemplate = 'novelai_image_save_template';
  static const String _keyStripMetadata = 'novelai_strip_metadata';
  static const String _keyEnableWatermark = 'novelai_enable_watermark';
  static const String _keyKeepOriginalImage = 'novelai_keep_original_image';
  static const String _keyWatermarkConfig = 'novelai_watermark_config';
  // 完整工作台快照独立于设置页默认值；旧散项仅用于首次迁移。
  static const String _keyStudioParameters = 'novelai_studio_parameters';
  static const String _keyLastPrompt = 'novelai_last_prompt';
  static const String _keyApplyFixedPrompts = 'novelai_apply_fixed_prompts';
  static const String _keyCharacterPrompts = 'novelai_character_prompts';
  static const String _keyCharacterAiPosition = 'novelai_character_ai_position';
  static const String _keySeedMode = 'novelai_seed_mode';
  static const String _keySeedTiming = 'novelai_seed_timing';

  static const String _keyRtxUpscaleScale = 'novelai_rtx_upscale_scale';

  // ComfyUI 模式持久化 Keys
  static const String _keyComfyUiEnabled = 'novelai_comfyui_enabled';
  static const String _keyComfyUiBaseUrl = 'novelai_comfyui_base_url';
  static const String _keyComfyUiPromptNodeId =
      'novelai_comfyui_prompt_node_id';
  static const String _keyComfyUiResolutionNodeId =
      'novelai_comfyui_resolution_node_id';
  static const String _keyComfyUiParamsNodeId =
      'novelai_comfyui_params_node_id';
  static const String _keyComfyUiSampler = 'novelai_comfyui_sampler';
  static const String _keyComfyUiScheduler = 'novelai_comfyui_scheduler';

  // 全域云同步持久化 Keys
  static const String _keyPromptSyncEndpoint = 'novelai_prompt_sync_endpoint';
  static const String _keyPromptSyncToken = 'novelai_prompt_sync_token';
  static const String _keyPromptSyncNamespace = 'novelai_prompt_sync_namespace';
  static const String _keyPromptSyncAutoEnabled =
      'novelai_prompt_sync_auto_enabled';
  static const String _keyPromptSyncAutoIntervalMinutes =
      'novelai_prompt_sync_auto_interval_minutes';
  static const String _keyCloudSyncEnabledScopes =
      'novelai_cloud_sync_enabled_scopes_json';
  static const String _keyCloudSyncSecretsE2ee =
      'novelai_cloud_sync_secrets_e2ee';
  static const String _keyCloudSyncE2eePassphrase =
      'novelai_cloud_sync_e2ee_passphrase';
  static const String _keyCloudSyncIncludeSessionImages =
      'novelai_cloud_sync_include_session_images';
  static const String _keyCloudSyncDailyRequestBudget =
      'novelai_cloud_sync_daily_request_budget';

  // 语义检索与重排持久化 Keys (密钥独立走 SecretStore)
  static const String _keySemanticSearchConfig =
      'novelai_semantic_search_config_json';
  static const String _keySemanticEmbeddingApiKey =
      'novelai_semantic_embedding_api_key';
  static const String _keySemanticRerankApiKey =
      'novelai_semantic_rerank_api_key';
  static const String _keyInboxOrganizerProviderId =
      'novelai_inbox_organizer_provider_id';
  static const String _keyInboxOrganizerModelId =
      'novelai_inbox_organizer_model_id';
  static const String _keyInboxOrganizerThinkingEffort =
      'novelai_inbox_organizer_thinking_effort';
  static const String _keyInboxAutoRerunPreview =
      'novelai_inbox_auto_rerun_preview';
  static const String _keyInboxOrganizerExcludedCategories =
      'novelai_inbox_organizer_excluded_categories_json';
  static const String _keyInboxOrganizerPresetId =
      'novelai_inbox_organizer_preset_id';
  static const String _keyInboxOrganizerCustomInstructions =
      'novelai_inbox_organizer_custom_instructions';

  // 页面布局持久化 Keys
  static const String _keySplitLeftWidth = 'novelai_layout_split_left_width';
  static const String _keySplitRightWidth = 'novelai_layout_split_right_width';
  static const String _keySidebarActiveTab =
      'novelai_layout_sidebar_active_tab';
  static const String _keyPromptTabbedMode =
      'novelai_layout_prompt_tabbed_mode';
  static const String _keyPromptActiveTab = 'novelai_layout_prompt_active_tab';
  static const String _keyDeckActiveTab = 'novelai_layout_deck_active_tab';
  static const String _keyCanvasHistoryOpen =
      'novelai_layout_canvas_history_open';
  static const String _keyLeftSidebarCollapsed =
      'novelai_layout_left_sidebar_collapsed';
  static const String _keyPromptLibrarySortMode =
      'novelai_prompt_library_sort_mode';
  static const String _keyAndroidStoragePermissionPrompted =
      'novelai_android_storage_permission_prompted';

  // 提示词输入框高度持久化 Keys
  static const String _keyPromptHeightStacked =
      'novelai_layout_prompt_height_stacked';
  static const String _keyNegativeHeightStacked =
      'novelai_layout_negative_height_stacked';
  static const String _keyPromptHeightTabbed =
      'novelai_layout_prompt_height_tabbed';
  static const String _keyNegativeHeightTabbed =
      'novelai_layout_negative_height_tabbed';
  static const String _keyPrefixHeight = 'novelai_layout_prefix_height';
  static const String _keySuffixHeight = 'novelai_layout_suffix_height';
  static const String _keyCharacterPromptHeight =
      'novelai_layout_char_prompt_height';
  static const String _keyCharacterNegativeHeight =
      'novelai_layout_char_negative_height';

  // Agent 对话草稿与活跃会话持久化 Keys
  static const String _keyChatDraft = 'novelai_chat_draft';
  static const String _keyActiveSessionId = 'novelai_active_session_id';

  // 窗口状态持久化 Keys
  static const String _keyWindowWidth = 'novelai_window_width';
  static const String _keyWindowHeight = 'novelai_window_height';
  static const String _keyWindowPosX = 'novelai_window_pos_x';
  static const String _keyWindowPosY = 'novelai_window_pos_y';
  static const String _keyWindowMaximized = 'novelai_window_maximized';

  static const String _keyLlmBaseUrl = 'llm_base_url';
  static const String _keyLlmApiKey = 'llm_api_key';
  static const String _keyLlmModel = 'llm_model';
  static const String _keyLlmTemperature = 'llm_temperature';
  static const String _keyLlmProviders = 'llm_providers_json';
  static const String _keyActiveLlmProviderId = 'active_llm_provider_id';
  static const String _keyImageEditProviderId = 'image_edit_provider_id';
  static const String _keyImageEditModelId = 'image_edit_model_id';
  static const String _keyAgentMaxTurns = 'novelai_agent_max_turns';
  static const String _keyAgentCompactionEnabled =
      'novelai_agent_compaction_enabled';
  static const String _keyAgentBackgroundCompaction =
      'novelai_agent_background_compaction';
  static const String _keyAgentPersistentImages =
      'novelai_agent_persistent_images';
  static const String _keyAgentRetainedHistoryImages =
      'novelai_agent_retained_history_images';
  static const String _keyCompactionProviderId =
      'novelai_compaction_provider_id';
  static const String _keyCompactionModelId = 'novelai_compaction_model_id';
  static const String _keyPresets = 'agent_presets_json';
  static const String _keyActivePresetId = 'active_preset_id';
  static const String _keyCustomSkills = 'agent_custom_skills_json';
  static const String _keyCustomTools = 'agent_custom_tools_json';
  static const String _keyMcpServers = 'agent_mcp_servers_json';

  static const String _keyLlmProviderApiKeyPrefix =
      'novelai_llm_provider_api_key_';
  static const String _keyMcpServerHeadersPrefix =
      'novelai_mcp_server_headers_';
  static const String _keyMcpServerEnvPrefix = 'novelai_mcp_server_env_';

  static String llmProviderApiKeySecretKey(String providerId) =>
      '$_keyLlmProviderApiKeyPrefix$providerId';

  static String mcpServerHeadersSecretKey(String serverId) =>
      '$_keyMcpServerHeadersPrefix$serverId';

  static String mcpServerEnvSecretKey(String serverId) =>
      '$_keyMcpServerEnvPrefix$serverId';

  String _canonicalizeSelectedModelId(
    List<LlmProviderConfig> providers,
    String providerId,
    String modelId,
  ) {
    for (final provider in providers) {
      if (provider.id == providerId) {
        return provider.canonicalizeModelId(modelId);
      }
    }
    return modelId;
  }

  /// 加载配置 (优先 SharedPreferences，首次启动尝试自动读取 ~/.pi/agent/novelai.json 与环境变量)
  Future<AppConfig> loadConfig() =>
      _loadConfig(tolerateStorageDirectoryFailure: false);

  /// 容错加载配置：存储目录不可用时回退为空串（临时内存模式）而不抛错，
  /// 供启动降级恢复路径使用。
  Future<AppConfig> loadConfigTolerant() =>
      _loadConfig(tolerateStorageDirectoryFailure: true);

  Future<AppConfig> _loadConfig({
    required bool tolerateStorageDirectoryFailure,
  }) async {
    _secretStoreWarning = null;
    final prefs = await SharedPreferences.getInstance();

    Map<String, String>? storedSecrets;
    try {
      final snapshot = await _secretStore.readAll();
      storedSecrets = Map<String, String>.of(snapshot);
      _confirmedSecrets = storedSecrets;
    } on SecretStoreException catch (error) {
      _secretStoreWarning ??= error;
      _confirmedSecrets = null;
    }

    String naiKey = await _readOrMigrateSecret(
      prefs,
      _keyNovelAiKey,
      storedSecrets: storedSecrets,
    );
    final String anySearchKey = await _readOrMigrateSecret(
      prefs,
      _keyAnySearchApiKey,
      storedSecrets: storedSecrets,
    );
    String prefix = prefs.getString(_keyPrefix) ?? '';
    String suffix = prefs.getString(_keySuffix) ?? '';
    String negative = prefs.getString(_keyNegative) ?? '';
    String modelId = prefs.getString(_keyModel) ?? '';
    String samplerId = prefs.getString(_keySampler) ?? '';
    String scheduleId = prefs.getString(_keyNoiseSchedule) ?? '';
    String resKey = prefs.getString(_keyResolution) ?? '';
    int? customW = prefs.getInt(_keyCustomWidth);
    int? customH = prefs.getInt(_keyCustomHeight);
    int steps = prefs.getInt(_keySteps) ?? 28;
    double scale = prefs.getDouble(_keyScale) ?? 5.0;
    double rescale = prefs.getDouble(_keyCfgRescale) ?? 0.0;
    bool opusFree = prefs.getBool(_keyOpusFreeMode) ?? true;
    final themeMode = parseThemeModePreference(prefs.getString(_keyThemeMode));
    final accentMode = parseAccentMode(prefs.getString(_keyAccentMode));
    final accentVariant = parseAccentVariant(
      prefs.getString(_keyAccentVariant),
    );
    final accentSeedColor = prefs.getString(_keyAccentSeedColor);
    final backgroundMode = parseBackgroundMode(
      prefs.getString(_keyBackgroundMode),
    );
    final customLightBackgroundColor = prefs.getString(
      _keyCustomLightBackground,
    );
    final customDarkBackgroundColor = prefs.getString(_keyCustomDarkBackground);
    final localePref = parseLocalePreference(
      prefs.getString(_keyLocalePreference),
    );
    final uiZoom = ConfigService.clampUiZoom(
      prefs.getDouble(_keyUiZoom) ?? 1.0,
    );
    final maxFrameRate = ConfigService.clampMaxFrameRate(
      prefs.getInt(_keyMaxFrameRate) ?? 0,
    );
    bool enableStream = prefs.getBool(_keyEnableStreamPreview) ?? true;
    bool enableTagAc = prefs.getBool(_keyEnableTagAutocomplete) ?? true;
    bool showTagTrans = prefs.getBool(_keyShowTagTranslations) ?? true;
    bool showTagCatColors = prefs.getBool(_keyShowTagCategoryColors) ?? true;
    bool enableTagDictAutoUpdate =
        prefs.getBool(_keyEnableTagDictAutoUpdate) ?? true;
    bool enableImgPersist = prefs.getBool(_keyEnableImagePersistence) ?? true;
    int maxPersistImgs = prefs.getInt(_keyMaxPersistentImages) ?? 50;
    bool autoSaveImgs = prefs.getBool(_keyAutoSaveImages) ?? false;
    bool androidGalleryExport = prefs.getBool(_keyAndroidGalleryExport) ?? true;
    String androidExportTreeUri =
        prefs.getString(_keyAndroidExportTreeUri) ?? '';
    String saveDir = prefs.getString(_keySaveDir) ?? '';
    bool stripMeta = prefs.getBool(_keyStripMetadata) ?? false;
    bool enableWm = prefs.getBool(_keyEnableWatermark) ?? false;
    bool keepOrig = prefs.getBool(_keyKeepOriginalImage) ?? false;

    WatermarkConfig wmConfig = const WatermarkConfig();
    final wmConfigJson = prefs.getString(_keyWatermarkConfig);
    if (wmConfigJson != null && wmConfigJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(wmConfigJson);
        if (decoded is Map<String, dynamic>) {
          wmConfig = WatermarkConfig.fromJson(decoded);
        }
        if (wmConfig.imagePath != null && wmConfig.imagePath!.isNotEmpty) {
          final f = File(wmConfig.imagePath!);
          if (await f.exists()) {
            wmConfig = wmConfig.copyWith(imageBytes: await f.readAsBytes());
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadWatermarkConfig',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // 首次启动且无配置时，尝试自动读取本地 ~/.pi/agent/novelai.json
    if (naiKey.isEmpty && _autoImportCredentials) {
      final piConfig = _tryLoadLocalPiNovelAiJson();
      if (piConfig != null) {
        if (piConfig['apiKey'] case final String v) {
          naiKey = v;
        }
        if (piConfig['prefixPrompt'] case final String v) {
          prefix = v;
        }
        if (piConfig['suffixPrompt'] case final String v) {
          suffix = v;
        }
        if (piConfig['negativePrompt'] case final String v) {
          negative = v;
        }
        if (piConfig['defaultModel'] case final String v) {
          modelId = v;
        }
        if (piConfig['defaultSampler'] case final String v) {
          samplerId = v;
        }
        if (piConfig['defaultNoiseSchedule'] case final String v) {
          scheduleId = v;
        }
        if (piConfig['defaultScale'] is num) {
          scale = (piConfig['defaultScale'] as num).toDouble();
        }
        if (piConfig['defaultCfgRescale'] is num) {
          rescale = (piConfig['defaultCfgRescale'] as num).toDouble();
        }
        if (piConfig['opusFreeMode'] case final bool v) {
          opusFree = v;
        }
      }
    }

    // 环境变量后备
    if (naiKey.isEmpty && _autoImportCredentials) {
      naiKey =
          Platform.environment['NOVELAI_API_KEY'] ??
          Platform.environment['NAI_API_KEY'] ??
          '';
    }

    // 修复安卓旧版本选中的不可写公共目录；将修正路径落盘，重启保持一致。
    try {
      final resolvedSaveDir = await resolveImageSaveDirectory(saveDir);
      if (resolvedSaveDir != saveDir) {
        saveDir = resolvedSaveDir;
        await _enqueueWrite(() => prefs.setString(_keySaveDir, saveDir));
      }
    } catch (_) {
      if (!tolerateStorageDirectoryFailure) rethrow;
      saveDir = '';
    }

    // LLM 多供应商配置加载与平滑迁移（API Key 独立走 SecretStore）
    List<LlmProviderConfig> providers = [];
    final providersJson = prefs.getString(_keyLlmProviders);
    if (providersJson != null && providersJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(providersJson) as List<dynamic>;
        var needsProvidersJsonRewrite = false;
        for (final item in decoded) {
          if (item is! Map) continue;
          final rawMap = Map<String, dynamic>.from(item);
          if (rawMap.containsKey('apiKey')) {
            needsProvidersJsonRewrite = true;
          }
          final parsed = LlmProviderConfig.fromJson(rawMap);
          final secretKey = llmProviderApiKeySecretKey(parsed.id);
          final secretRead = await _readSecretValue(
            secretKey,
            storedSecrets: storedSecrets,
          );
          final String? storedKey = secretRead.value;
          final String resolvedKey;
          if (storedKey != null && storedKey.isNotEmpty) {
            resolvedKey = storedKey;
          } else if (parsed.apiKey.isNotEmpty) {
            if (secretRead.readable) {
              try {
                await _secretStore.write(secretKey, parsed.apiKey);
                storedSecrets?[secretKey] = parsed.apiKey;
              } on SecretStoreException catch (error) {
                _secretStoreWarning ??= error;
                needsProvidersJsonRewrite = false;
              }
            } else {
              needsProvidersJsonRewrite = false;
            }
            resolvedKey = parsed.apiKey;
          } else {
            resolvedKey = '';
          }
          providers.add(parsed.copyWith(apiKey: resolvedKey));
        }
        if (needsProvidersJsonRewrite &&
            _usesSeparateSecretStore &&
            _secretStoreWarning == null) {
          await _enqueueWrite(
            () => prefs.setString(
              _keyLlmProviders,
              jsonEncode(providers.map((p) => p.toJson()).toList()),
            ),
          );
        }
        if (_usesSeparateSecretStore &&
            _secretStoreWarning == null &&
            prefs.containsKey(_keyLlmApiKey)) {
          await _enqueueWrite(() => prefs.remove(_keyLlmApiKey));
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadLlmProviders',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // 若无多供应商配置，读取旧单配置并构建初始供应商列表
    if (providers.isEmpty) {
      final legacyBase =
          prefs.getString(_keyLlmBaseUrl) ??
          LlmProviderConfig.defaultDeepSeekProvider.baseUrl;
      final deepSeekSecretKey = llmProviderApiKeySecretKey('deepseek');
      final deepSeekRead = await _readSecretValue(
        deepSeekSecretKey,
        storedSecrets: storedSecrets,
      );
      final String? storedDeepSeekKey = deepSeekRead.value;
      final legacyPrefsKey = prefs.getString(_keyLlmApiKey);
      final String legacyKey;
      if (storedDeepSeekKey != null && storedDeepSeekKey.isNotEmpty) {
        legacyKey = storedDeepSeekKey;
        if (_usesSeparateSecretStore && legacyPrefsKey != null) {
          await _enqueueWrite(() => prefs.remove(_keyLlmApiKey));
        }
      } else if (legacyPrefsKey != null && legacyPrefsKey.isNotEmpty) {
        var migrated = false;
        if (deepSeekRead.readable) {
          try {
            await _secretStore.write(deepSeekSecretKey, legacyPrefsKey);
            storedSecrets?[deepSeekSecretKey] = legacyPrefsKey;
            migrated = true;
          } on SecretStoreException catch (error) {
            _secretStoreWarning ??= error;
          }
        }
        if (migrated && _usesSeparateSecretStore) {
          await _enqueueWrite(() => prefs.remove(_keyLlmApiKey));
        }
        legacyKey = legacyPrefsKey;
      } else {
        if (_usesSeparateSecretStore &&
            _secretStoreWarning == null &&
            legacyPrefsKey != null) {
          await _enqueueWrite(() => prefs.remove(_keyLlmApiKey));
        }
        legacyKey =
            (_autoImportCredentials
                ? Platform.environment['DEEPSEEK_API_KEY'] ??
                      Platform.environment['OPENAI_API_KEY']
                : null) ??
            '';
      }
      final legacyModel = prefs.getString(_keyLlmModel);
      final legacyTemp = prefs.getDouble(_keyLlmTemperature) ?? 1.0;
      final legacyProviderJson = <String, dynamic>{
        'id': 'deepseek',
        'name': 'DeepSeek',
        'baseUrl': legacyBase,
        'protocol': LlmProtocol.openAiChat.id,
        'apiKey': legacyKey,
        'temperature': legacyTemp,
        'model': ?legacyModel,
      };

      providers = [
        LlmProviderConfig.fromJson(legacyProviderJson),
        ...LlmProviderConfig.defaultProviders.where((p) => p.id != 'deepseek'),
      ];
    }

    final activeProviderId =
        prefs.getString(_keyActiveLlmProviderId) ?? providers.first.id;

    // AI 整图编辑独立供应商与模型 (空 = 未配置)
    final imageEditProviderId = prefs.getString(_keyImageEditProviderId) ?? '';
    final imageEditModelId = _canonicalizeSelectedModelId(
      providers,
      imageEditProviderId,
      prefs.getString(_keyImageEditModelId) ?? '',
    );
    final compactionProviderId =
        prefs.getString(_keyCompactionProviderId) ?? '';
    final compactionModelId = _canonicalizeSelectedModelId(
      providers,
      compactionProviderId,
      prefs.getString(_keyCompactionModelId) ?? '',
    );

    // Agent 单次对话最大工具轮数 (钳制在 1..100 防止脏数据)
    final storedMaxTurns = prefs.getInt(_keyAgentMaxTurns) ?? 30;
    final agentMaxTurns = storedMaxTurns.clamp(1, 100);

    // Agent 预设配置加载
    List<AgentPreset> presets = [];
    final presetsJson = prefs.getString(_keyPresets);
    if (presetsJson != null && presetsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(presetsJson) as List<dynamic>;
        presets = decoded
            .map((e) => AgentPreset.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadAgentPresets',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    if (presets.isEmpty) {
      presets = List.of(BuiltinPresets.all);
    } else {
      // 内置预设以代码定义为唯一事实来源，始终置前并保留自定义预设
      final builtinIds = {for (final b in BuiltinPresets.all) b.id};
      final customOnly = presets
          .where((p) => !p.isBuiltin && !builtinIds.contains(p.id))
          .toList();
      presets = [...BuiltinPresets.all, ...customOnly];
    }

    final activePresetId =
        prefs.getString(_keyActivePresetId) ?? BuiltinPresets.v5Architect.id;

    // 自定义 Skills 加载
    List<Skill> customSkills = [];
    final customSkillsJson = prefs.getString(_keyCustomSkills);
    if (customSkillsJson != null && customSkillsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(customSkillsJson) as List<dynamic>;
        customSkills = decoded
            .map((e) => Skill.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadCustomSkills',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // 自定义 Tools 加载
    List<CustomAgentTool> customTools = [];
    final customToolsJson = prefs.getString(_keyCustomTools);
    if (customToolsJson != null && customToolsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(customToolsJson) as List<dynamic>;
        customTools = decoded
            .map((e) => CustomAgentTool.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadCustomTools',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // MCP 服务列表加载（headers 与 env 独立走 SecretStore，旧明文项懒迁移并清洗）
    List<McpServerConfig> mcpServers = [];
    final mcpServersJson = prefs.getString(_keyMcpServers);
    if (mcpServersJson != null && mcpServersJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(mcpServersJson) as List<dynamic>;
        var needsMcpJsonRewrite = false;
        for (final item in decoded) {
          if (item is! Map) continue;
          final rawMap = Map<String, dynamic>.from(item);
          if (rawMap.containsKey('headers') || rawMap.containsKey('env')) {
            needsMcpJsonRewrite = true;
          }
          final parsed = McpServerConfig.fromJson(rawMap);
          final resolvedHeaders = await _readOrMigrateSecretMap(
            mcpServerHeadersSecretKey(parsed.id),
            parsed.headers,
            storedSecrets: storedSecrets,
          );
          final resolvedEnv = await _readOrMigrateSecretMap(
            mcpServerEnvSecretKey(parsed.id),
            parsed.env,
            storedSecrets: storedSecrets,
          );
          mcpServers.add(
            parsed.copyWith(headers: resolvedHeaders, env: resolvedEnv),
          );
        }
        if (needsMcpJsonRewrite &&
            _usesSeparateSecretStore &&
            _secretStoreWarning == null) {
          await _enqueueWrite(
            () => prefs.setString(
              _keyMcpServers,
              jsonEncode(mcpServers.map((s) => s.toJson()).toList()),
            ),
          );
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadMcpServers',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // ComfyUI 模式配置加载
    final bool comfyEnabled = prefs.getBool(_keyComfyUiEnabled) ?? false;
    final String comfyBaseUrl =
        prefs.getString(_keyComfyUiBaseUrl) ?? 'http://127.0.0.1:8188';
    final String comfyPromptNodeId =
        prefs.getString(_keyComfyUiPromptNodeId) ?? '';
    final String comfyResolutionNodeId =
        prefs.getString(_keyComfyUiResolutionNodeId) ?? '';
    final String comfyParamsNodeId =
        prefs.getString(_keyComfyUiParamsNodeId) ?? '';
    final String comfySampler = prefs.getString(_keyComfyUiSampler) ?? '';
    final String comfyScheduler = prefs.getString(_keyComfyUiScheduler) ?? '';
    final String promptSyncEndpoint =
        prefs.getString(_keyPromptSyncEndpoint) ?? '';
    final String promptSyncToken = await _readOrMigrateSecret(
      prefs,
      _keyPromptSyncToken,
      storedSecrets: storedSecrets,
    );
    final String promptSyncNamespace =
        prefs.getString(_keyPromptSyncNamespace) ?? 'default';
    final bool promptSyncAutoEnabled =
        prefs.getBool(_keyPromptSyncAutoEnabled) ?? false;
    final int promptSyncAutoIntervalMinutes =
        prefs.getInt(_keyPromptSyncAutoIntervalMinutes) ?? 0;
    final String? rawCloudScopes = prefs.getString(_keyCloudSyncEnabledScopes);
    final List<String> cloudSyncEnabledScopes = rawCloudScopes != null
        ? CloudSyncScope.toIdList(
            CloudSyncScope.parseIdList(
              _parseStringListJson(rawCloudScopes),
              fallbackToDefault: false,
            ),
          )
        : CloudSyncScope.toIdList(CloudSyncScope.defaultEnabled);
    final bool cloudSyncSecretsE2ee =
        prefs.getBool(_keyCloudSyncSecretsE2ee) ?? false;
    final String cloudSyncE2eePassphrase = await _readOrMigrateSecret(
      prefs,
      _keyCloudSyncE2eePassphrase,
      storedSecrets: storedSecrets,
    );
    final bool cloudSyncIncludeSessionImages =
        prefs.getBool(_keyCloudSyncIncludeSessionImages) ?? false;
    final int cloudSyncDailyRequestBudget =
        (prefs.getInt(_keyCloudSyncDailyRequestBudget) ??
                CloudSyncConfig.defaultDailyRequestBudget)
            .clamp(
              CloudSyncConfig.minDailyRequestBudget,
              CloudSyncConfig.maxDailyRequestBudget,
            );
    final String semanticEmbeddingKey = await _readOrMigrateSecret(
      prefs,
      _keySemanticEmbeddingApiKey,
      storedSecrets: storedSecrets,
    );
    final String semanticRerankKey = await _readOrMigrateSecret(
      prefs,
      _keySemanticRerankApiKey,
      storedSecrets: storedSecrets,
    );
    Map<String, dynamic>? mobileDockJson;
    final rawMobileDockJson = prefs.getString(_keyMobileDockConfig);
    if (rawMobileDockJson != null && rawMobileDockJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMobileDockJson);
        if (decoded is Map<String, dynamic>) {
          mobileDockJson = decoded;
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadMobileDockConfig',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    final mobileDockConfig = MobileDockConfig.fromJson(mobileDockJson);

    Map<String, dynamic>? semanticJson;
    final rawSemanticJson = prefs.getString(_keySemanticSearchConfig);
    if (rawSemanticJson != null && rawSemanticJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSemanticJson);
        if (decoded is Map<String, dynamic>) semanticJson = decoded;
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadSemanticSearchConfig',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    final semanticSearch = SemanticSearchConfig.fromPublicJson(
      semanticJson,
      embeddingApiKey: semanticEmbeddingKey,
      rerankApiKey: semanticRerankKey,
    );

    return AppConfig(
      novelAiKey: naiKey,
      anySearchApiKey: anySearchKey,
      imageSaveTemplate: prefs.getString(_keyImageSaveTemplate) ?? '',
      defaultModel: modelId.isNotEmpty
          ? NaiModel.fromId(modelId)
          : NaiModel.v5Full,
      defaultSampler: samplerId.isNotEmpty
          ? NaiSampler.fromId(samplerId)
          : NaiSampler.kEuler,
      defaultNoiseSchedule: scheduleId.isNotEmpty
          ? NoiseSchedule.fromId(scheduleId)
          : NoiseSchedule.karras,
      defaultResolution: resKey.isNotEmpty
          ? ResolutionPreset.fromKey(resKey)
          : ResolutionPreset.portrait,
      customWidth: customW ?? 832,
      customHeight: customH ?? 1216,
      defaultSteps: steps,
      defaultScale: scale,
      defaultCfgRescale: rescale,
      opusFreeMode: opusFree,
      themeMode: themeMode,
      accentMode: accentMode,
      accentVariant: accentVariant,
      accentSeedColor: accentSeedColor,
      backgroundMode: backgroundMode,
      customLightBackgroundColor: customLightBackgroundColor,
      customDarkBackgroundColor: customDarkBackgroundColor,
      localePreference: localePref,
      uiZoom: uiZoom,
      mobileDockConfig: mobileDockConfig,
      maxFrameRate: maxFrameRate,
      enableStreamPreview: enableStream,
      enableTagAutocomplete: enableTagAc,
      showTagTranslations: showTagTrans,
      showTagCategoryColors: showTagCatColors,
      enableTagDictionaryAutoUpdate: enableTagDictAutoUpdate,
      enableImagePersistence: enableImgPersist,
      maxPersistentImages: maxPersistImgs,
      autoSaveImages: autoSaveImgs,
      androidGalleryExport: androidGalleryExport,
      androidExportTreeUri: androidExportTreeUri,
      prefixPrompt: prefix,
      suffixPrompt: suffix,
      negativePrompt: negative,
      saveDirectory: saveDir,
      stripMetadata: stripMeta,
      enableWatermark: enableWm,
      keepOriginalImage: keepOrig,
      watermarkConfig: wmConfig,
      rtxUpscaleScale: switch (prefs.get(_keyRtxUpscaleScale)) {
        4 => 4,
        _ => 2,
      },
      comfyUiEnabled: comfyEnabled,
      comfyUiBaseUrl: comfyBaseUrl,
      comfyUiPromptNodeId: comfyPromptNodeId,
      comfyUiResolutionNodeId: comfyResolutionNodeId,
      comfyUiParamsNodeId: comfyParamsNodeId,
      comfyUiSampler: comfySampler,
      comfyUiScheduler: comfyScheduler,
      promptSyncEndpoint: promptSyncEndpoint,
      promptSyncToken: promptSyncToken,
      promptSyncNamespace: promptSyncNamespace,
      promptSyncAutoEnabled: promptSyncAutoEnabled,
      promptSyncAutoIntervalMinutes: promptSyncAutoIntervalMinutes,
      cloudSyncEnabledScopes: cloudSyncEnabledScopes,
      cloudSyncSecretsE2ee: cloudSyncSecretsE2ee,
      cloudSyncE2eePassphrase: cloudSyncE2eePassphrase,
      cloudSyncIncludeSessionImages: cloudSyncIncludeSessionImages,
      cloudSyncDailyRequestBudget: cloudSyncDailyRequestBudget,
      semanticSearch: semanticSearch,
      llmProviders: providers,
      activeLlmProviderId: activeProviderId,
      imageEditProviderId: imageEditProviderId,
      imageEditModelId: imageEditModelId,
      agentMaxTurns: agentMaxTurns,
      agentCompactionEnabled: prefs.getBool(_keyAgentCompactionEnabled) ?? true,
      agentBackgroundCompaction:
          prefs.getBool(_keyAgentBackgroundCompaction) ?? true,
      agentPersistentImages: prefs.getBool(_keyAgentPersistentImages) ?? false,
      agentRetainedHistoryImages:
          (prefs.getInt(_keyAgentRetainedHistoryImages) ?? 3).clamp(0, 10),
      compactionProviderId: compactionProviderId,
      compactionModelId: compactionModelId,
      inboxOrganizerProviderId:
          prefs.getString(_keyInboxOrganizerProviderId) ?? '',
      inboxOrganizerModelId: prefs.getString(_keyInboxOrganizerModelId) ?? '',
      inboxOrganizerThinkingEffort:
          prefs.getString(_keyInboxOrganizerThinkingEffort) ?? '',
      inboxAutoRerunPreview: prefs.getBool(_keyInboxAutoRerunPreview) ?? false,
      inboxOrganizerExcludedCategories: _parseStringListJson(
        prefs.getString(_keyInboxOrganizerExcludedCategories),
      ),
      inboxOrganizerPresetId: prefs.getString(_keyInboxOrganizerPresetId) ?? '',
      inboxOrganizerCustomInstructions:
          prefs.getString(_keyInboxOrganizerCustomInstructions) ?? '',

      presets: presets,
      activePresetId: activePresetId,
      customSkills: customSkills,
      customTools: customTools,
      mcpServers: mcpServers,
    );
  }

  // 同一实例内所有 SharedPreferences 写入共用串行队列；生产代码共享 ConfigService.shared，
  // 从而跨窗口/配置/工作台参数串行落盘，同时保持测试实例隔离。
  Future<void> _writeQueue = Future<void>.value();
  final Set<String> _unconfirmedPreferenceKeys = <String>{};
  Map<String, String>? _confirmedSecrets;

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    final task = _writeQueue.catchError((Object _) {}).then((_) => action());
    _writeQueue = task;
    return task;
  }

  /// 等待当前写队列中已提交的持久化任务完成（无待写任务时零延迟返回）。
  Future<void> flushPendingWrites() => _writeQueue.catchError((Object _) {});

  /// 仅保存变化的字段；Windows 每个 setter 都会重写整个偏好文件。
  /// 保持现有 keys，避免关闭窗口时重复写入几十次大型 Skills/预设 JSON。
  static List<String> _parseStringListJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList(growable: false);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'parseStringListJson',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return const [];
  }

  Future<void> saveConfig(AppConfig config) =>
      _enqueueWrite(() => _saveConfig(config));

  Future<void> _saveConfig(AppConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final active = config.activeLlmProvider;
    final providersJson = jsonEncode(
      config.llmProviders.map((p) => p.toJson()).toList(),
    );
    // 仅持久化用户自定义预设，内置预设由代码定义单一事实源提供，大幅缩小偏好文件体积
    final presetsJson = jsonEncode(
      config.presets.where((p) => !p.isBuiltin).map((p) => p.toJson()).toList(),
    );
    final customSkillsJson = jsonEncode(
      config.customSkills.map((s) => s.toJson()).toList(),
    );
    final customToolsJson = jsonEncode(
      config.customTools.map((t) => t.toJson()).toList(),
    );
    final mcpServersJson = jsonEncode(
      config.mcpServers.map((s) => s.toJson()).toList(),
    );
    final previousProviderIds = _extractIdsFromJsonList(
      prefs.getString(_keyLlmProviders),
    );
    final previousMcpServerIds = _extractIdsFromJsonList(
      prefs.getString(_keyMcpServers),
    );
    final currentProviderIds = {for (final p in config.llmProviders) p.id};
    final currentMcpServerIds = {for (final s in config.mcpServers) s.id};

    final topLevelSecrets = <String, String>{
      _keyNovelAiKey: config.novelAiKey,
      _keyAnySearchApiKey: config.anySearchApiKey,
      _keyPromptSyncToken: config.promptSyncToken,
      _keyCloudSyncE2eePassphrase: config.cloudSyncE2eePassphrase,
      _keySemanticEmbeddingApiKey: config.semanticSearch.embeddingApiKey,
      _keySemanticRerankApiKey: config.semanticSearch.rerankApiKey,
    };
    final secrets = <String, String>{
      ...topLevelSecrets,
      for (final provider in config.llmProviders)
        llmProviderApiKeySecretKey(provider.id): provider.apiKey,
      for (final removedId in previousProviderIds.difference(
        currentProviderIds,
      ))
        llmProviderApiKeySecretKey(removedId): '',
      for (final server in config.mcpServers) ...{
        mcpServerHeadersSecretKey(server.id): server.headers.isEmpty
            ? ''
            : jsonEncode(server.headers),
        mcpServerEnvSecretKey(server.id): server.env.isEmpty
            ? ''
            : jsonEncode(server.env),
      },
      for (final removedId in previousMcpServerIds.difference(
        currentMcpServerIds,
      )) ...{
        mcpServerHeadersSecretKey(removedId): '',
        mcpServerEnvSecretKey(removedId): '',
      },
    };
    SecretStoreException? secretSaveError;
    final hasAnyNonEmptySecret = secrets.values.any((v) => v.isNotEmpty);
    var readAllFailed = false;
    try {
      if (_confirmedSecrets == null) {
        try {
          final snapshot = await _secretStore.readAll();
          _confirmedSecrets = Map<String, String>.of(snapshot);
        } on SecretStoreException catch (error) {
          _secretStoreWarning ??= error;
          readAllFailed = true;
        }
      }
      for (final entry in secrets.entries) {
        await _saveChangedSecret(entry.key, entry.value);
      }
      if (!readAllFailed) {
        _secretStoreWarning = null;
      }
      if (_usesSeparateSecretStore) {
        for (final legacyKey in topLevelSecrets.keys) {
          if (prefs.containsKey(legacyKey)) {
            await prefs.remove(legacyKey);
          }
        }
        if (prefs.containsKey(_keyLlmApiKey)) {
          await prefs.remove(_keyLlmApiKey);
        }
      }
    } on SecretStoreException catch (error) {
      _secretStoreWarning = error;
      secretSaveError = error;
    }
    final values = <String, Object?>{
      _keyModel: config.defaultModel.id,
      _keySampler: config.defaultSampler.id,
      _keyNoiseSchedule: config.defaultNoiseSchedule.id,
      _keyResolution: config.defaultResolution.key,
      _keyCustomWidth: config.customWidth,
      _keyCustomHeight: config.customHeight,
      _keySteps: config.defaultSteps,
      _keyScale: config.defaultScale,
      _keyCfgRescale: config.defaultCfgRescale,
      _keyOpusFreeMode: config.opusFreeMode,
      _keyThemeMode: themeModePreferenceStorage(config.themeMode),
      _keyAccentMode: accentModeStorage(config.accentMode),
      _keyAccentVariant: accentVariantStorage(config.accentVariant),
      _keyAccentSeedColor: config.accentSeedColor,
      _keyBackgroundMode: backgroundModeStorage(config.backgroundMode),
      _keyCustomLightBackground: config.customLightBackgroundColor,
      _keyCustomDarkBackground: config.customDarkBackgroundColor,
      _keyLocalePreference: localePreferenceStorage(config.localePreference),
      _keyUiZoom: ConfigService.clampUiZoom(config.uiZoom),
      _keyMobileDockConfig: jsonEncode(config.mobileDockConfig.toJson()),
      _keyMaxFrameRate: ConfigService.clampMaxFrameRate(config.maxFrameRate),
      _keyEnableStreamPreview: config.enableStreamPreview,
      _keyEnableTagAutocomplete: config.enableTagAutocomplete,
      _keyShowTagTranslations: config.showTagTranslations,
      _keyShowTagCategoryColors: config.showTagCategoryColors,
      _keyEnableTagDictAutoUpdate: config.enableTagDictionaryAutoUpdate,
      _keyEnableImagePersistence: config.enableImagePersistence,
      _keyMaxPersistentImages: config.maxPersistentImages,
      _keyAutoSaveImages: config.autoSaveImages,
      _keyAndroidGalleryExport: config.androidGalleryExport,
      _keyAndroidExportTreeUri: config.androidExportTreeUri,
      _keyPrefix: config.prefixPrompt,
      _keySuffix: config.suffixPrompt,
      _keyNegative: config.negativePrompt,
      _keySaveDir: config.saveDirectory,
      _keyImageSaveTemplate: config.imageSaveTemplate,
      _keyStripMetadata: config.stripMetadata,
      _keyEnableWatermark: config.enableWatermark,
      _keyKeepOriginalImage: config.keepOriginalImage,
      _keyWatermarkConfig: jsonEncode(config.watermarkConfig.toJson()),
      _keyRtxUpscaleScale: config.rtxUpscaleScale == 4 ? 4 : 2,
      _keyComfyUiEnabled: config.comfyUiEnabled,
      _keyComfyUiBaseUrl: config.comfyUiBaseUrl,
      _keyComfyUiPromptNodeId: config.comfyUiPromptNodeId,
      _keyComfyUiResolutionNodeId: config.comfyUiResolutionNodeId,
      _keyComfyUiParamsNodeId: config.comfyUiParamsNodeId,
      _keyComfyUiSampler: config.comfyUiSampler,
      _keyComfyUiScheduler: config.comfyUiScheduler,
      _keyPromptSyncEndpoint: config.promptSyncEndpoint,
      _keyPromptSyncNamespace: config.promptSyncNamespace,
      _keyPromptSyncAutoEnabled: config.promptSyncAutoEnabled,
      _keyPromptSyncAutoIntervalMinutes: config.promptSyncAutoIntervalMinutes,
      _keyCloudSyncEnabledScopes: jsonEncode(config.cloudSyncEnabledScopes),
      _keyCloudSyncSecretsE2ee: config.cloudSyncSecretsE2ee,
      _keyCloudSyncIncludeSessionImages: config.cloudSyncIncludeSessionImages,
      _keyCloudSyncDailyRequestBudget: config.cloudSyncDailyRequestBudget.clamp(
        CloudSyncConfig.minDailyRequestBudget,
        CloudSyncConfig.maxDailyRequestBudget,
      ),
      _keySemanticSearchConfig: jsonEncode(
        config.semanticSearch.toPublicJson(),
      ),
      _keyLlmProviders: providersJson,
      _keyActiveLlmProviderId: config.activeLlmProviderId,
      _keyImageEditProviderId: config.imageEditProviderId,
      _keyImageEditModelId: config.imageEditModelId,
      _keyAgentMaxTurns: config.agentMaxTurns.clamp(1, 100),
      _keyAgentCompactionEnabled: config.agentCompactionEnabled,
      _keyAgentBackgroundCompaction: config.agentBackgroundCompaction,
      _keyAgentPersistentImages: config.agentPersistentImages,
      _keyAgentRetainedHistoryImages: config.agentRetainedHistoryImages.clamp(
        0,
        10,
      ),
      _keyCompactionProviderId: config.compactionProviderId,
      _keyCompactionModelId: config.compactionModelId,
      _keyInboxOrganizerProviderId: config.inboxOrganizerProviderId,
      _keyInboxOrganizerModelId: config.inboxOrganizerModelId,
      _keyInboxOrganizerThinkingEffort: config.inboxOrganizerThinkingEffort,
      _keyInboxAutoRerunPreview: config.inboxAutoRerunPreview,
      _keyInboxOrganizerExcludedCategories: jsonEncode(
        config.inboxOrganizerExcludedCategories,
      ),
      _keyInboxOrganizerPresetId: config.inboxOrganizerPresetId,
      _keyInboxOrganizerCustomInstructions:
          config.inboxOrganizerCustomInstructions,
      _keyPresets: presetsJson,
      _keyActivePresetId: config.activePresetId,
      _keyCustomSkills: customSkillsJson,
      _keyCustomTools: customToolsJson,
      _keyMcpServers: mcpServersJson,
      _keyLlmBaseUrl: active.baseUrl,
      _keyLlmModel: active.activeModel.id,
      _keyLlmTemperature: active.activeModel.temperature,
    };
    for (final entry in values.entries) {
      await _saveChangedPreference(prefs, entry.key, entry.value);
    }
    if (secretSaveError != null && hasAnyNonEmptySecret) {
      throw secretSaveError;
    }
  }

  static Set<String> _extractIdsFromJsonList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return {
          for (final item in decoded)
            if (item is Map && item['id'] is String)
              (item['id'] as String).trim(),
        }..removeWhere((id) => id.isEmpty);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'extractIdsFromJsonList',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return const {};
  }

  static Map<String, String> _parseSecretStringMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.key.toString().trim().isNotEmpty)
              entry.key.toString().trim(): entry.value?.toString() ?? '',
        };
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'parseSecretStringMap',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return const {};
  }

  Future<({String? value, bool readable})> _readSecretValue(
    String key, {
    required Map<String, String>? storedSecrets,
  }) async {
    if (storedSecrets != null) {
      return (value: storedSecrets[key], readable: true);
    }
    try {
      final value = await _secretStore.read(key);
      return (value: value, readable: true);
    } on SecretStoreException catch (error) {
      _secretStoreWarning ??= error;
      return (value: null, readable: false);
    }
  }

  Future<String> _readOrMigrateSecret(
    SharedPreferences prefs,
    String key, {
    required Map<String, String>? storedSecrets,
  }) async {
    final legacy = prefs.getString(key);
    final secretRead = await _readSecretValue(
      key,
      storedSecrets: storedSecrets,
    );
    if (!secretRead.readable) {
      return legacy ?? '';
    }
    final stored = secretRead.value;
    if (!_usesSeparateSecretStore) {
      return stored ?? '';
    }
    if (stored != null && stored.isNotEmpty) {
      if (legacy != null) {
        await _enqueueWrite(() => prefs.remove(key));
      }
      return stored;
    }
    if (legacy != null && legacy.isNotEmpty) {
      try {
        await _secretStore.write(key, legacy);
        storedSecrets?[key] = legacy;
        await _enqueueWrite(() => prefs.remove(key));
      } on SecretStoreException catch (error) {
        _secretStoreWarning ??= error;
      }
      return legacy;
    }
    if (legacy != null) {
      await _enqueueWrite(() => prefs.remove(key));
    }
    return stored ?? '';
  }

  Future<Map<String, String>> _readOrMigrateSecretMap(
    String key,
    Map<String, String> legacyMap, {
    required Map<String, String>? storedSecrets,
  }) async {
    final secretRead = await _readSecretValue(
      key,
      storedSecrets: storedSecrets,
    );
    if (!secretRead.readable) {
      return legacyMap.isEmpty ? const {} : Map<String, String>.from(legacyMap);
    }
    final storedRaw = secretRead.value;
    final storedMap = _parseSecretStringMap(storedRaw);
    if (storedMap.isNotEmpty) {
      return storedMap;
    }
    if (legacyMap.isNotEmpty) {
      final encoded = jsonEncode(legacyMap);
      try {
        await _secretStore.write(key, encoded);
        storedSecrets?[key] = encoded;
      } on SecretStoreException catch (error) {
        _secretStoreWarning ??= error;
      }
      return Map<String, String>.from(legacyMap);
    }
    return const {};
  }

  Future<void> _saveChangedSecret(String key, String value) async {
    final String current;
    if (_confirmedSecrets != null) {
      current = _confirmedSecrets![key] ?? '';
    } else {
      current = (await _secretStore.read(key)) ?? '';
    }
    if (current == value && !_unconfirmedPreferenceKeys.contains(key)) {
      return;
    }
    _unconfirmedPreferenceKeys.add(key);
    if (value.isEmpty) {
      await _secretStore.delete(key);
      _confirmedSecrets?.remove(key);
    } else {
      await _secretStore.write(key, value);
      _confirmedSecrets?[key] = value;
    }
    _unconfirmedPreferenceKeys.remove(key);
  }

  Future<void> _saveChangedPreference(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    if (prefs.get(key) == value && !_unconfirmedPreferenceKeys.contains(key)) {
      return;
    }
    // SharedPreferences 在 IO 成功前就更新缓存，失败项不得被下一次差分跳过。
    _unconfirmedPreferenceKeys.add(key);
    final saved = switch (value) {
      null => await prefs.remove(key),
      String() => await prefs.setString(key, value),
      bool() => await prefs.setBool(key, value),
      int() => await prefs.setInt(key, value),
      double() => await prefs.setDouble(key, value),
      _ => throw ArgumentError.value(value, key, '不支持的配置值类型'),
    };
    if (!saved) throw StateError('配置保存失败: $key');
    _unconfirmedPreferenceKeys.remove(key);
  }

  Map<String, dynamic>? _tryLoadLocalPiNovelAiJson() {
    try {
      final home =
          Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      if (home == null) return null;
      final configPath = p.join(home, '.pi', 'agent', 'novelai.json');
      final file = File(configPath);
      if (file.existsSync()) {
        final content = file.readAsStringSync();
        return jsonDecode(content) as Map<String, dynamic>;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'loadLocalPiNovelAiJson',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }
}

/// 配置持久化与自适应加载服务
class ConfigService extends _ConfigServiceCore
    with _ConfigServiceStudioPrefsMixin {
  ConfigService({super.imageStorageDirectoryService, super.secretStore});

  /// 应用内默认共享实例，确保窗口服务与 ViewModel 复用统一配置与写入队列。
  static final ConfigService shared = ConfigService();

  /// UI 缩放安全档位：钳到合法范围并防御 NaN/无穷 (损坏的持久化值回退 1.0)
  static double clampUiZoom(double value) => clampUiZoomValue(value);

  /// UI 缩放合法范围 (80% ~ 175%)，与 AppUiZoomController 共用的单一事实源
  static const double minUiZoom = kMinUiZoom;
  static const double maxUiZoom = kMaxUiZoom;

  /// 帧率上限合法档位（0 = 不限制，正整数 = 目标 FPS）
  static const List<int> supportedMaxFrameRates = kSupportedMaxFrameRates;
  static const int minFrameRate = kMinFrameRate;
  static const int maxFrameRateLimit = kMaxFrameRateLimit;

  /// 帧率上限安全档位：0 或负数归一化为 0（不限制），其余钳到 24~240 FPS
  static int clampMaxFrameRate(int value) => clampMaxFrameRateValue(value);

  /// 窗口最小可用尺寸单一事实源：`main.dart` 的 minimumSize 与窗口状态钳制共用，
  /// 两者必须一致，否则用户缩到小窗口后重启会被旧下限弹回大尺寸。
  static const double minWindowWidth = 360.0;
  static const double minWindowHeight = 500.0;
}
