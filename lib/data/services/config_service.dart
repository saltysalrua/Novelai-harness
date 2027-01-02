import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/config/config_secret_coordinator.dart';
import 'package:novelai_harness/data/services/config/config_section_codecs.dart';
import 'package:novelai_harness/data/services/config/config_storage_keys.dart';
import 'package:novelai_harness/data/services/image_storage_directory_service.dart';
import 'package:novelai_harness/data/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:novelai_harness/data/models/app_config.dart';
export 'package:novelai_harness/data/models/cloud_sync_models.dart';
export 'package:novelai_harness/data/models/semantic_search_models.dart';

part 'config_service_studio_prefs.dart';

/// 配置服务核心状态、密钥协调器与串行写队列底座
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
           imageStorageDirectoryService ?? ImageStorageDirectoryService() {
    _secrets = ConfigSecretCoordinator(
      secretStore: secretStore ?? FlutterSecureStorageSecretStore(),
      unconfirmedPreferenceKeys: _unconfirmedPreferenceKeys,
      enqueueWrite: _enqueueWrite,
    );
  }

  final ImageStorageDirectoryService _imageStorageDirectories;
  late final ConfigSecretCoordinator _secrets;

  // 同一实例内所有 SharedPreferences 写入共用串行队列；生产代码共享 ConfigService.instance，
  // 从而跨窗口/配置/工作台参数串行落盘，同时保持测试实例隔离。
  Future<void> _writeQueue = Future<void>.value();
  final Set<String> _unconfirmedPreferenceKeys = <String>{};

  /// 最近一次加载或保存配置时遇到的系统安全存储告警（若为 null 则表示正常）。
  SecretStoreException? get secretStoreWarning => _secrets.warning;

  /// 启动与设置变更共用：安卓需真实读写探测，失败回退应用文档目录。
  Future<String> resolveImageSaveDirectory(String configuredDirectory) =>
      _imageStorageDirectories.resolve(configuredDirectory);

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
    _secrets.clearWarning();
    final prefs = await SharedPreferences.getInstance();

    final (
      :nai,
      :providers,
      :mcpServers,
      :localMcpServer,
      :cloud,
      :semanticSearch,
    ) = await _secrets.runWithLoadSnapshot(() async {
      final nai = await _loadNovelAiAndDefaults(
        prefs,
        tolerateStorageDirectoryFailure: tolerateStorageDirectoryFailure,
      );
      final providers = await _secrets.loadLlmProviders(
        prefs,
        autoImportCredentials: _autoImportCredentials,
      );
      final mcpServers = await _secrets.loadMcpServers(prefs);
      final localMcpServer = await ConfigSectionCodecs.loadLocalMcpServerConfig(
        prefs,
        _secrets,
      );
      final cloud = await _loadCloudSyncSection(prefs);
      final semanticSearch = await ConfigSectionCodecs.loadSemanticSearchConfig(
        prefs,
        _secrets,
      );
      return (
        nai: nai,
        providers: providers,
        mcpServers: mcpServers,
        localMcpServer: localMcpServer,
        cloud: cloud,
        semanticSearch: semanticSearch,
      );
    });

    final imageEditProviderId =
        prefs.getString(ConfigStorageKeys.imageEditProviderId) ?? '';
    final compactionProviderId =
        prefs.getString(ConfigStorageKeys.compactionProviderId) ?? '';

    return AppConfig(
      novelAiKey: nai.novelAiKey,
      novelAiKeys: nai.novelAiKeys,
      activeNovelAiKeyId: nai.activeNovelAiKeyId,
      anySearchApiKey: nai.anySearchKey,
      imageSaveTemplate:
          prefs.getString(ConfigStorageKeys.imageSaveTemplate) ?? '',
      defaultModel: nai.modelId.isNotEmpty
          ? NaiModel.fromId(nai.modelId)
          : NaiModel.v5Full,
      defaultSampler: nai.samplerId.isNotEmpty
          ? NaiSampler.fromId(nai.samplerId)
          : NaiSampler.kEuler,
      defaultNoiseSchedule: nai.scheduleId.isNotEmpty
          ? NoiseSchedule.fromId(nai.scheduleId)
          : NoiseSchedule.karras,
      defaultResolution: nai.resKey.isNotEmpty
          ? ResolutionPreset.fromKey(nai.resKey)
          : ResolutionPreset.portrait,
      customWidth: prefs.getInt(ConfigStorageKeys.customWidth) ?? 832,
      customHeight: prefs.getInt(ConfigStorageKeys.customHeight) ?? 1216,
      favoriteResolutions: ConfigSectionCodecs.parseResolutionEntriesJson(
        prefs.getString(ConfigStorageKeys.favoriteResolutions),
        maxCount: ResolutionEntry.maxFavorites,
        forceFavorite: true,
      ),
      recentResolutions: ConfigSectionCodecs.parseResolutionEntriesJson(
        prefs.getString(ConfigStorageKeys.recentResolutions),
        maxCount: ResolutionEntry.maxRecents,
      ),
      defaultSteps: prefs.getInt(ConfigStorageKeys.steps) ?? 28,
      defaultScale: nai.scale,
      defaultCfgRescale: nai.rescale,
      opusFreeMode: nai.opusFree,
      themeMode: parseThemeModePreference(
        prefs.getString(ConfigStorageKeys.themeMode),
      ),
      accentMode: parseAccentMode(
        prefs.getString(ConfigStorageKeys.accentMode),
      ),
      accentVariant: parseAccentVariant(
        prefs.getString(ConfigStorageKeys.accentVariant),
      ),
      accentSeedColor: prefs.getString(ConfigStorageKeys.accentSeedColor),
      backgroundMode: parseBackgroundMode(
        prefs.getString(ConfigStorageKeys.backgroundMode),
      ),
      customLightBackgroundColor: prefs.getString(
        ConfigStorageKeys.customLightBackground,
      ),
      customDarkBackgroundColor: prefs.getString(
        ConfigStorageKeys.customDarkBackground,
      ),
      shadowIntensity: parseShadowIntensity(
        prefs.getString(ConfigStorageKeys.shadowIntensity),
      ),
      showSurfaceBorders:
          prefs.getBool(ConfigStorageKeys.showSurfaceBorders) ?? false,
      enableGlassEffect:
          prefs.getBool(ConfigStorageKeys.enableGlassEffect) ?? true,
      localePreference: parseLocalePreference(
        prefs.getString(ConfigStorageKeys.localePreference),
      ),
      onboardingCompleted:
          prefs.getBool(ConfigStorageKeys.onboardingCompleted) ?? false,
      studioTourCompleted:
          prefs.getBool(ConfigStorageKeys.studioTourCompleted) ?? false,
      uiZoom: ConfigService.clampUiZoom(
        prefs.getDouble(ConfigStorageKeys.uiZoom) ?? 1.0,
      ),
      mobileDockConfig: ConfigSectionCodecs.loadMobileDockConfig(prefs),
      maxFrameRate: ConfigService.clampMaxFrameRate(
        prefs.getInt(ConfigStorageKeys.maxFrameRate) ?? 0,
      ),
      reduceMotion: prefs.getBool(ConfigStorageKeys.reduceMotion) ?? false,
      disableHaptics: prefs.getBool(ConfigStorageKeys.disableHaptics) ?? false,
      proxyMode: parseProxyMode(prefs.getString(ConfigStorageKeys.proxyMode)),
      customProxyUrl:
          prefs.getString(ConfigStorageKeys.customProxyUrl)?.trim() ?? '',
      enableStreamPreview:
          prefs.getBool(ConfigStorageKeys.enableStreamPreview) ?? true,
      enableTagAutocomplete:
          prefs.getBool(ConfigStorageKeys.enableTagAutocomplete) ?? true,
      showTagTranslations:
          prefs.getBool(ConfigStorageKeys.showTagTranslations) ?? true,
      showTagCategoryColors:
          prefs.getBool(ConfigStorageKeys.showTagCategoryColors) ?? true,
      enableTagDictionaryAutoUpdate:
          prefs.getBool(ConfigStorageKeys.enableTagDictAutoUpdate) ?? true,
      enableImagePersistence:
          prefs.getBool(ConfigStorageKeys.enableImagePersistence) ?? true,
      maxPersistentImages:
          prefs.getInt(ConfigStorageKeys.maxPersistentImages) ?? 50,
      autoSaveImages: prefs.getBool(ConfigStorageKeys.autoSaveImages) ?? false,
      androidGalleryExport:
          prefs.getBool(ConfigStorageKeys.androidGalleryExport) ?? true,
      androidExportTreeUri:
          prefs.getString(ConfigStorageKeys.androidExportTreeUri) ?? '',
      prefixPrompt: nai.prefix,
      suffixPrompt: nai.suffix,
      negativePrompt: nai.negative,
      saveDirectory: nai.saveDir,
      stripMetadata: prefs.getBool(ConfigStorageKeys.stripMetadata) ?? false,
      enableWatermark:
          prefs.getBool(ConfigStorageKeys.enableWatermark) ?? false,
      keepOriginalImage:
          prefs.getBool(ConfigStorageKeys.keepOriginalImage) ?? false,
      watermarkConfig: nai.watermarkConfig,
      rtxUpscaleScale: switch (prefs.get(ConfigStorageKeys.rtxUpscaleScale)) {
        4 => 4,
        _ => 2,
      },
      comfyUiEnabled: prefs.getBool(ConfigStorageKeys.comfyUiEnabled) ?? false,
      comfyUiBaseUrl:
          prefs.getString(ConfigStorageKeys.comfyUiBaseUrl) ??
          'http://127.0.0.1:8188',
      comfyUiPromptNodeId:
          prefs.getString(ConfigStorageKeys.comfyUiPromptNodeId) ?? '',
      comfyUiResolutionNodeId:
          prefs.getString(ConfigStorageKeys.comfyUiResolutionNodeId) ?? '',
      comfyUiParamsNodeId:
          prefs.getString(ConfigStorageKeys.comfyUiParamsNodeId) ?? '',
      comfyUiSampler: prefs.getString(ConfigStorageKeys.comfyUiSampler) ?? '',
      comfyUiScheduler:
          prefs.getString(ConfigStorageKeys.comfyUiScheduler) ?? '',
      promptSyncEndpoint: cloud.endpoint,
      promptSyncToken: cloud.token,
      promptSyncNamespace: cloud.namespace,
      promptSyncAutoEnabled: cloud.autoEnabled,
      promptSyncAutoIntervalMinutes: cloud.autoIntervalMinutes,
      cloudSyncEnabledScopes: cloud.enabledScopes,
      cloudSyncSecretsE2ee: cloud.secretsE2ee,
      cloudSyncE2eePassphrase: cloud.e2eePassphrase,
      cloudSyncIncludeSessionImages: cloud.includeSessionImages,
      cloudSyncDailyRequestBudget: cloud.dailyRequestBudget,
      semanticSearch: semanticSearch,
      llmProviders: providers,
      activeLlmProviderId:
          prefs.getString(ConfigStorageKeys.activeLlmProviderId) ??
          providers.first.id,
      imageEditProviderId: imageEditProviderId,
      imageEditModelId: _canonicalizeSelectedModelId(
        providers,
        imageEditProviderId,
        prefs.getString(ConfigStorageKeys.imageEditModelId) ?? '',
      ),
      agentMaxRetries: (prefs.getInt(ConfigStorageKeys.agentMaxRetries) ?? 5)
          .clamp(0, 20),
      agentCompactionEnabled:
          prefs.getBool(ConfigStorageKeys.agentCompactionEnabled) ?? true,
      agentBackgroundCompaction:
          prefs.getBool(ConfigStorageKeys.agentBackgroundCompaction) ?? true,
      agentPersistentImages:
          prefs.getBool(ConfigStorageKeys.agentPersistentImages) ?? false,
      agentRetainedHistoryImages:
          (prefs.getInt(ConfigStorageKeys.agentRetainedHistoryImages) ?? 3)
              .clamp(0, 10),
      compactionProviderId: compactionProviderId,
      compactionModelId: _canonicalizeSelectedModelId(
        providers,
        compactionProviderId,
        prefs.getString(ConfigStorageKeys.compactionModelId) ?? '',
      ),
      inboxOrganizerProviderId:
          prefs.getString(ConfigStorageKeys.inboxOrganizerProviderId) ?? '',
      inboxOrganizerModelId:
          prefs.getString(ConfigStorageKeys.inboxOrganizerModelId) ?? '',
      inboxOrganizerThinkingEffort:
          prefs.getString(ConfigStorageKeys.inboxOrganizerThinkingEffort) ?? '',
      inboxAutoRerunPreview:
          prefs.getBool(ConfigStorageKeys.inboxAutoRerunPreview) ?? false,
      inboxOrganizerExcludedCategories: ConfigSectionCodecs.parseStringListJson(
        prefs.getString(ConfigStorageKeys.inboxOrganizerExcludedCategories),
      ),
      inboxOrganizerPresetId:
          prefs.getString(ConfigStorageKeys.inboxOrganizerPresetId) ?? '',
      inboxOrganizerCustomInstructions:
          prefs.getString(ConfigStorageKeys.inboxOrganizerCustomInstructions) ??
          '',
      workspaceDirectory:
          prefs.getString(ConfigStorageKeys.workspaceDirectory) ?? '',
      workspaceActiveProject:
          prefs.getString(ConfigStorageKeys.workspaceActiveProject) ??
          'default',
      workspaceApprovalMode: WorkspaceApprovalMode.fromId(
        prefs.getString(ConfigStorageKeys.workspaceApprovalMode),
      ),
      workspaceApprovedCommands: ConfigSectionCodecs.parseStringListJson(
        prefs.getString(ConfigStorageKeys.workspaceApprovedCommands),
      ),
      androidLinuxDistro: AndroidLinuxDistro.fromId(
        prefs.getString(ConfigStorageKeys.androidLinuxDistro),
      ),
      presets: ConfigSectionCodecs.loadAgentPresets(prefs),
      activePresetId:
          prefs.getString(ConfigStorageKeys.activePresetId) ??
          BuiltinPresets.v5Architect.id,
      customSkills: ConfigSectionCodecs.loadCustomSkills(prefs),
      customTools: ConfigSectionCodecs.loadCustomTools(prefs),
      mcpServers: mcpServers,
      localMcpServer: localMcpServer,
    );
  }

  Future<
    ({
      String novelAiKey,
      List<NovelAiApiKeyProfile> novelAiKeys,
      String activeNovelAiKeyId,
      String anySearchKey,
      String prefix,
      String suffix,
      String negative,
      String modelId,
      String samplerId,
      String scheduleId,
      String resKey,
      double scale,
      double rescale,
      bool opusFree,
      String saveDir,
      WatermarkConfig watermarkConfig,
    })
  >
  _loadNovelAiAndDefaults(
    SharedPreferences prefs, {
    required bool tolerateStorageDirectoryFailure,
  }) async {
    final loadedNaiKeys = await _secrets.loadNovelAiKeys(prefs);
    var naiKey = loadedNaiKeys.activeKey;
    final novelAiKeys = loadedNaiKeys.profiles;
    final activeNovelAiKeyId = loadedNaiKeys.activeId;
    final anySearchKey = await _secrets.readOrMigrateSecret(
      prefs,
      ConfigStorageKeys.anySearchApiKey,
    );
    var prefix = prefs.getString(ConfigStorageKeys.prefix) ?? '';
    var suffix = prefs.getString(ConfigStorageKeys.suffix) ?? '';
    var negative = prefs.getString(ConfigStorageKeys.negative) ?? '';
    var modelId = prefs.getString(ConfigStorageKeys.model) ?? '';
    var samplerId = prefs.getString(ConfigStorageKeys.sampler) ?? '';
    var scheduleId = prefs.getString(ConfigStorageKeys.noiseSchedule) ?? '';
    final resKey = prefs.getString(ConfigStorageKeys.resolution) ?? '';
    var scale = prefs.getDouble(ConfigStorageKeys.scale) ?? 5.0;
    var rescale = prefs.getDouble(ConfigStorageKeys.cfgRescale) ?? 0.0;
    var opusFree = prefs.getBool(ConfigStorageKeys.opusFreeMode) ?? true;
    var saveDir = prefs.getString(ConfigStorageKeys.saveDir) ?? '';
    final watermarkConfig = await ConfigSectionCodecs.loadWatermarkConfig(
      prefs,
    );

    if (naiKey.isEmpty && _autoImportCredentials) {
      final piConfig = ConfigSectionCodecs.tryLoadLocalPiNovelAiJson();
      if (piConfig != null) {
        if (piConfig['apiKey'] case final String v) naiKey = v;
        if (piConfig['prefixPrompt'] case final String v) prefix = v;
        if (piConfig['suffixPrompt'] case final String v) suffix = v;
        if (piConfig['negativePrompt'] case final String v) negative = v;
        if (piConfig['defaultModel'] case final String v) modelId = v;
        if (piConfig['defaultSampler'] case final String v) samplerId = v;
        if (piConfig['defaultNoiseSchedule'] case final String v) {
          scheduleId = v;
        }
        if (readJsonNullableDouble(piConfig, 'defaultScale')
            case final double v) {
          scale = v;
        }
        if (readJsonNullableDouble(piConfig, 'defaultCfgRescale')
            case final double v) {
          rescale = v;
        }
        if (piConfig['opusFreeMode'] case final bool v) opusFree = v;
      }
    }

    if (naiKey.isEmpty && _autoImportCredentials) {
      naiKey =
          Platform.environment['NOVELAI_API_KEY'] ??
          Platform.environment['NAI_API_KEY'] ??
          '';
    }

    try {
      final resolvedSaveDir = await resolveImageSaveDirectory(saveDir);
      if (resolvedSaveDir != saveDir) {
        saveDir = resolvedSaveDir;
        await _enqueueWrite(
          () => prefs.setString(ConfigStorageKeys.saveDir, saveDir),
        );
      }
    } catch (_) {
      if (!tolerateStorageDirectoryFailure) rethrow;
      saveDir = '';
    }

    return (
      novelAiKey: naiKey,
      novelAiKeys: novelAiKeys,
      activeNovelAiKeyId: activeNovelAiKeyId,
      anySearchKey: anySearchKey,
      prefix: prefix,
      suffix: suffix,
      negative: negative,
      modelId: modelId,
      samplerId: samplerId,
      scheduleId: scheduleId,
      resKey: resKey,
      scale: scale,
      rescale: rescale,
      opusFree: opusFree,
      saveDir: saveDir,
      watermarkConfig: watermarkConfig,
    );
  }

  Future<
    ({
      String endpoint,
      String token,
      String namespace,
      bool autoEnabled,
      int autoIntervalMinutes,
      List<String> enabledScopes,
      bool secretsE2ee,
      String e2eePassphrase,
      bool includeSessionImages,
      int dailyRequestBudget,
    })
  >
  _loadCloudSyncSection(SharedPreferences prefs) async {
    final token = await _secrets.readOrMigrateSecret(
      prefs,
      ConfigStorageKeys.promptSyncToken,
    );
    final e2eePassphrase = await _secrets.readOrMigrateSecret(
      prefs,
      ConfigStorageKeys.cloudSyncE2eePassphrase,
    );
    final rawCloudScopes = prefs.getString(
      ConfigStorageKeys.cloudSyncEnabledScopes,
    );
    final enabledScopes = rawCloudScopes != null
        ? CloudSyncScope.toIdList(
            CloudSyncScope.parseIdList(
              ConfigSectionCodecs.parseStringListJson(rawCloudScopes),
              fallbackToDefault: false,
            ),
          )
        : CloudSyncScope.toIdList(CloudSyncScope.defaultEnabled);
    return (
      endpoint: prefs.getString(ConfigStorageKeys.promptSyncEndpoint) ?? '',
      token: token,
      namespace:
          prefs.getString(ConfigStorageKeys.promptSyncNamespace) ?? 'default',
      autoEnabled:
          prefs.getBool(ConfigStorageKeys.promptSyncAutoEnabled) ?? false,
      autoIntervalMinutes:
          prefs.getInt(ConfigStorageKeys.promptSyncAutoIntervalMinutes) ?? 0,
      enabledScopes: enabledScopes,
      secretsE2ee:
          prefs.getBool(ConfigStorageKeys.cloudSyncSecretsE2ee) ?? false,
      e2eePassphrase: e2eePassphrase,
      includeSessionImages:
          prefs.getBool(ConfigStorageKeys.cloudSyncIncludeSessionImages) ??
          false,
      dailyRequestBudget:
          (prefs.getInt(ConfigStorageKeys.cloudSyncDailyRequestBudget) ??
                  CloudSyncConfig.defaultDailyRequestBudget)
              .clamp(
                CloudSyncConfig.minDailyRequestBudget,
                CloudSyncConfig.maxDailyRequestBudget,
              ),
    );
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    final task = _writeQueue
        .catchError((Object error, StackTrace stackTrace) {
          DiagnosticLogger.logError(
            scope: 'ConfigService',
            operation: 'enqueueWrite.previousTask',
            error: error,
            stackTrace: stackTrace,
          );
        })
        .then((_) => action());
    _writeQueue = task;
    return task;
  }

  /// 等待当前写队列中已提交的持久化任务完成（无待写任务时零延迟返回）。
  Future<void> flushPendingWrites() =>
      _writeQueue.catchError((Object error, StackTrace stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'flushPendingWrites',
          error: error,
          stackTrace: stackTrace,
        );
      });

  Future<void> saveConfig(AppConfig config) =>
      _enqueueWrite(() => _saveConfig(config));

  Future<void> _saveConfig(AppConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final secretResult = await _secrets.saveAllConfigSecrets(prefs, config);
    final values = ConfigSectionCodecs.encodePreferences(config);
    for (final entry in values.entries) {
      await _saveChangedPreference(prefs, entry.key, entry.value);
    }
    if (secretResult.error != null && secretResult.hasAnyNonEmptySecret) {
      throw secretResult.error!;
    }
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
}

/// 配置持久化与自适应加载服务
class ConfigService extends _ConfigServiceCore
    with _ConfigServiceStudioPrefsMixin {
  ConfigService._();

  @visibleForTesting
  ConfigService.forTesting({
    super.imageStorageDirectoryService,
    super.secretStore,
  });

  /// 应用内默认共享实例，确保窗口服务与 ViewModel 复用统一配置与写入队列。
  static final ConfigService instance = ConfigService._();

  /// UI 缩放安全档位：钳到合法范围并防御 NaN/无穷 (损坏的持久化值回退 1.0)
  static double clampUiZoom(double value) => clampUiZoomValue(value);

  /// UI 缩放合法范围 (80% ~ 175%)，与 AppUiZoomController 共用的单一事实源
  static const double minUiZoom = kMinUiZoom;
  static const double maxUiZoom = kMaxUiZoom;

  /// 帧率上限合法档位（0 = 不限制，正整数 = 目标 FPS）
  static const int minFrameRate = kMinFrameRate;
  static const int maxFrameRateLimit = kMaxFrameRateLimit;

  /// 帧率上限安全档位：0 或负数归一化为 0（不限制），其余钳到 24~240 FPS
  static int clampMaxFrameRate(int value) => clampMaxFrameRateValue(value);

  /// 窗口最小可用尺寸单一事实源：`main.dart` 的 minimumSize 与窗口状态钳制共用，
  /// 两者必须一致，否则用户缩到小窗口后重启会被旧下限弹回大尺寸。
  static const double minWindowWidth = 360.0;
  static const double minWindowHeight = 500.0;

  static String llmProviderApiKeySecretKey(String providerId) =>
      ConfigStorageKeys.llmProviderApiKeySecretKey(providerId);

  static String mcpServerHeadersSecretKey(String serverId) =>
      ConfigStorageKeys.mcpServerHeadersSecretKey(serverId);

  static String mcpServerEnvSecretKey(String serverId) =>
      ConfigStorageKeys.mcpServerEnvSecretKey(serverId);
}
