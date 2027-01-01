import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/local_mcp_server_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/config/config_secret_coordinator.dart';
import 'package:novelai_harness/data/services/config/config_storage_keys.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 配置领域分区编解码器：按业务域拆分加载与编码，避免 `ConfigService` 单函数膨胀。
abstract final class ConfigSectionCodecs {
  static Future<WatermarkConfig> loadWatermarkConfig(
    SharedPreferences prefs,
  ) async {
    var wmConfig = const WatermarkConfig();
    final wmConfigJson = prefs.getString(ConfigStorageKeys.watermarkConfig);
    if (wmConfigJson == null || wmConfigJson.isEmpty) return wmConfig;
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
    return wmConfig;
  }

  static Map<String, dynamic>? tryLoadLocalPiNovelAiJson() {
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

  static List<AgentPreset> loadAgentPresets(SharedPreferences prefs) {
    var presets = <AgentPreset>[];
    final presetsJson = prefs.getString(ConfigStorageKeys.presets);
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
      return List.of(BuiltinPresets.all);
    }
    final builtinIds = {for (final b in BuiltinPresets.all) b.id};
    final customOnly = presets
        .where((preset) => !preset.isBuiltin && !builtinIds.contains(preset.id))
        .toList();
    return [...BuiltinPresets.all, ...customOnly];
  }

  static List<Skill> loadCustomSkills(SharedPreferences prefs) {
    final customSkillsJson = prefs.getString(ConfigStorageKeys.customSkills);
    if (customSkillsJson == null || customSkillsJson.isEmpty) return [];
    try {
      final decoded = jsonDecode(customSkillsJson) as List<dynamic>;
      return decoded
          .map((e) => Skill.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'loadCustomSkills',
        error: error,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  static List<CustomAgentTool> loadCustomTools(SharedPreferences prefs) {
    final customToolsJson = prefs.getString(ConfigStorageKeys.customTools);
    if (customToolsJson == null || customToolsJson.isEmpty) return [];
    try {
      final decoded = jsonDecode(customToolsJson) as List<dynamic>;
      return decoded
          .map((e) => CustomAgentTool.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'loadCustomTools',
        error: error,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  static MobileDockConfig loadMobileDockConfig(SharedPreferences prefs) {
    Map<String, dynamic>? mobileDockJson;
    final rawMobileDockJson = prefs.getString(
      ConfigStorageKeys.mobileDockConfig,
    );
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
    return MobileDockConfig.fromJson(mobileDockJson);
  }

  static Future<SemanticSearchConfig> loadSemanticSearchConfig(
    SharedPreferences prefs,
    ConfigSecretCoordinator secrets,
  ) async {
    final semanticEmbeddingKey = await secrets.readOrMigrateSecret(
      prefs,
      ConfigStorageKeys.semanticEmbeddingApiKey,
    );
    final semanticRerankKey = await secrets.readOrMigrateSecret(
      prefs,
      ConfigStorageKeys.semanticRerankApiKey,
    );
    Map<String, dynamic>? semanticJson;
    final rawSemanticJson = prefs.getString(
      ConfigStorageKeys.semanticSearchConfig,
    );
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
    return SemanticSearchConfig.fromPublicJson(
      semanticJson,
      embeddingApiKey: semanticEmbeddingKey,
      rerankApiKey: semanticRerankKey,
    );
  }

  static Future<LocalMcpServerConfig> loadLocalMcpServerConfig(
    SharedPreferences prefs,
    ConfigSecretCoordinator secrets,
  ) async {
    final authToken = await secrets.readOrMigrateSecret(
      prefs,
      ConfigStorageKeys.localMcpServerAuthToken,
    );
    Map<String, dynamic>? publicJson;
    final rawJson = prefs.getString(ConfigStorageKeys.localMcpServerConfig);
    if (rawJson != null && rawJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map<String, dynamic>) publicJson = decoded;
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'ConfigService',
          operation: 'loadLocalMcpServerConfig',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return LocalMcpServerConfig.fromPublicJson(
      publicJson,
      authToken: authToken,
    );
  }

  static List<ResolutionEntry> parseResolutionEntriesJson(
    String? raw, {
    required int maxCount,
    bool forceFavorite = false,
  }) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final seen = <String>{};
        final result = <ResolutionEntry>[];
        for (final item in decoded) {
          if (item is! Map) continue;
          final parsed = ResolutionEntry.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (parsed == null) continue;
          if (!seen.add(parsed.key)) continue;
          result.add(
            forceFavorite ? parsed.copyWith(isFavorite: true) : parsed,
          );
          if (result.length >= maxCount) break;
        }
        return List<ResolutionEntry>.unmodifiable(result);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'ConfigService',
        operation: 'parseResolutionEntriesJson',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return const [];
  }

  static List<String> parseStringListJson(String? raw) {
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

  /// 将 [AppConfig] 编码为差分写入用的扁平 SharedPreferences 键值表。
  static Map<String, Object?> encodePreferences(AppConfig config) {
    final active = config.activeLlmProvider;
    return <String, Object?>{
      ..._encodeAppearanceAndGeneration(config),
      ..._encodeComfySyncAndAgent(config, active),
    };
  }

  static Map<String, Object?> _encodeAppearanceAndGeneration(AppConfig config) {
    return <String, Object?>{
      ConfigStorageKeys.novelAiKeys: config.novelAiKeys.isEmpty
          ? null
          : jsonEncode(config.novelAiKeys.map((k) => k.toJson()).toList()),
      ConfigStorageKeys.activeNovelAiKeyId: config.novelAiKeys.isEmpty
          ? null
          : config.effectiveActiveNovelAiKeyId,
      ConfigStorageKeys.model: config.defaultModel.id,
      ConfigStorageKeys.sampler: config.defaultSampler.id,
      ConfigStorageKeys.noiseSchedule: config.defaultNoiseSchedule.id,
      ConfigStorageKeys.resolution: config.defaultResolution.key,
      ConfigStorageKeys.customWidth: config.customWidth,
      ConfigStorageKeys.customHeight: config.customHeight,
      ConfigStorageKeys.favoriteResolutions: config.favoriteResolutions.isEmpty
          ? null
          : jsonEncode(
              config.favoriteResolutions.map((e) => e.toJson()).toList(),
            ),
      ConfigStorageKeys.recentResolutions: config.recentResolutions.isEmpty
          ? null
          : jsonEncode(
              config.recentResolutions.map((e) => e.toJson()).toList(),
            ),
      ConfigStorageKeys.steps: config.defaultSteps,
      ConfigStorageKeys.scale: config.defaultScale,
      ConfigStorageKeys.cfgRescale: config.defaultCfgRescale,
      ConfigStorageKeys.opusFreeMode: config.opusFreeMode,
      ConfigStorageKeys.themeMode: themeModePreferenceStorage(config.themeMode),
      ConfigStorageKeys.accentMode: accentModeStorage(config.accentMode),
      ConfigStorageKeys.accentVariant: accentVariantStorage(
        config.accentVariant,
      ),
      ConfigStorageKeys.accentSeedColor: config.accentSeedColor,
      ConfigStorageKeys.backgroundMode: backgroundModeStorage(
        config.backgroundMode,
      ),
      ConfigStorageKeys.customLightBackground:
          config.customLightBackgroundColor,
      ConfigStorageKeys.customDarkBackground: config.customDarkBackgroundColor,
      ConfigStorageKeys.shadowIntensity: shadowIntensityStorage(
        config.shadowIntensity,
      ),
      ConfigStorageKeys.showSurfaceBorders: config.showSurfaceBorders,
      ConfigStorageKeys.enableGlassEffect: config.enableGlassEffect,
      ConfigStorageKeys.localePreference: localePreferenceStorage(
        config.localePreference,
      ),
      ConfigStorageKeys.onboardingCompleted: config.onboardingCompleted,
      ConfigStorageKeys.studioTourCompleted: config.studioTourCompleted,
      ConfigStorageKeys.uiZoom: clampUiZoomValue(config.uiZoom),
      ConfigStorageKeys.mobileDockConfig: jsonEncode(
        config.mobileDockConfig.toJson(),
      ),
      ConfigStorageKeys.maxFrameRate: clampMaxFrameRateValue(
        config.maxFrameRate,
      ),
      ConfigStorageKeys.reduceMotion: config.reduceMotion,
      ConfigStorageKeys.disableHaptics: config.disableHaptics,
      ConfigStorageKeys.proxyMode: proxyModeStorage(config.proxyMode),
      ConfigStorageKeys.customProxyUrl: config.customProxyUrl.trim(),
      ConfigStorageKeys.enableStreamPreview: config.enableStreamPreview,
      ConfigStorageKeys.enableTagAutocomplete: config.enableTagAutocomplete,
      ConfigStorageKeys.showTagTranslations: config.showTagTranslations,
      ConfigStorageKeys.showTagCategoryColors: config.showTagCategoryColors,
      ConfigStorageKeys.enableTagDictAutoUpdate:
          config.enableTagDictionaryAutoUpdate,
      ConfigStorageKeys.enableImagePersistence: config.enableImagePersistence,
      ConfigStorageKeys.maxPersistentImages: config.maxPersistentImages,
      ConfigStorageKeys.autoSaveImages: config.autoSaveImages,
      ConfigStorageKeys.androidGalleryExport: config.androidGalleryExport,
      ConfigStorageKeys.androidExportTreeUri: config.androidExportTreeUri,
      ConfigStorageKeys.prefix: config.prefixPrompt,
      ConfigStorageKeys.suffix: config.suffixPrompt,
      ConfigStorageKeys.negative: config.negativePrompt,
      ConfigStorageKeys.saveDir: config.saveDirectory,
      ConfigStorageKeys.imageSaveTemplate: config.imageSaveTemplate,
      ConfigStorageKeys.stripMetadata: config.stripMetadata,
      ConfigStorageKeys.enableWatermark: config.enableWatermark,
      ConfigStorageKeys.keepOriginalImage: config.keepOriginalImage,
      ConfigStorageKeys.watermarkConfig: jsonEncode(
        config.watermarkConfig.toJson(),
      ),
      ConfigStorageKeys.rtxUpscaleScale: config.rtxUpscaleScale == 4 ? 4 : 2,
    };
  }

  static Map<String, Object?> _encodeComfySyncAndAgent(
    AppConfig config,
    LlmProviderConfig active,
  ) {
    return <String, Object?>{
      ConfigStorageKeys.comfyUiEnabled: config.comfyUiEnabled,
      ConfigStorageKeys.comfyUiBaseUrl: config.comfyUiBaseUrl,
      ConfigStorageKeys.comfyUiPromptNodeId: config.comfyUiPromptNodeId,
      ConfigStorageKeys.comfyUiResolutionNodeId: config.comfyUiResolutionNodeId,
      ConfigStorageKeys.comfyUiParamsNodeId: config.comfyUiParamsNodeId,
      ConfigStorageKeys.comfyUiSampler: config.comfyUiSampler,
      ConfigStorageKeys.comfyUiScheduler: config.comfyUiScheduler,
      ConfigStorageKeys.promptSyncEndpoint: config.promptSyncEndpoint,
      ConfigStorageKeys.promptSyncNamespace: config.promptSyncNamespace,
      ConfigStorageKeys.promptSyncAutoEnabled: config.promptSyncAutoEnabled,
      ConfigStorageKeys.promptSyncAutoIntervalMinutes:
          config.promptSyncAutoIntervalMinutes,
      ConfigStorageKeys.cloudSyncEnabledScopes: jsonEncode(
        config.cloudSyncEnabledScopes,
      ),
      ConfigStorageKeys.cloudSyncSecretsE2ee: config.cloudSyncSecretsE2ee,
      ConfigStorageKeys.cloudSyncIncludeSessionImages:
          config.cloudSyncIncludeSessionImages,
      ConfigStorageKeys.cloudSyncDailyRequestBudget: config
          .cloudSyncDailyRequestBudget
          .clamp(
            CloudSyncConfig.minDailyRequestBudget,
            CloudSyncConfig.maxDailyRequestBudget,
          ),
      ConfigStorageKeys.semanticSearchConfig: jsonEncode(
        config.semanticSearch.toPublicJson(),
      ),
      ConfigStorageKeys.llmProviders: jsonEncode(
        config.llmProviders.map((p) => p.toJson()).toList(),
      ),
      ConfigStorageKeys.activeLlmProviderId: config.activeLlmProviderId,
      ConfigStorageKeys.imageEditProviderId: config.imageEditProviderId,
      ConfigStorageKeys.imageEditModelId: config.imageEditModelId,
      ConfigStorageKeys.agentMaxTurns: config.agentMaxTurns.clamp(1, 100),
      ConfigStorageKeys.agentMaxRetries: config.agentMaxRetries.clamp(0, 20),
      ConfigStorageKeys.agentCompactionEnabled: config.agentCompactionEnabled,
      ConfigStorageKeys.agentBackgroundCompaction:
          config.agentBackgroundCompaction,
      ConfigStorageKeys.agentPersistentImages: config.agentPersistentImages,
      ConfigStorageKeys.agentRetainedHistoryImages: config
          .agentRetainedHistoryImages
          .clamp(0, 10),
      ConfigStorageKeys.compactionProviderId: config.compactionProviderId,
      ConfigStorageKeys.compactionModelId: config.compactionModelId,
      ConfigStorageKeys.workspaceDirectory: config.workspaceDirectory,
      ConfigStorageKeys.workspaceActiveProject: config.workspaceActiveProject,
      ConfigStorageKeys.workspaceApprovalMode: config.workspaceApprovalMode.id,
      ConfigStorageKeys.workspaceApprovedCommands: jsonEncode(
        config.workspaceApprovedCommands,
      ),
      ConfigStorageKeys.androidLinuxDistro: config.androidLinuxDistro.id,
      ConfigStorageKeys.inboxOrganizerProviderId:
          config.inboxOrganizerProviderId,
      ConfigStorageKeys.inboxOrganizerModelId: config.inboxOrganizerModelId,
      ConfigStorageKeys.inboxOrganizerThinkingEffort:
          config.inboxOrganizerThinkingEffort,
      ConfigStorageKeys.inboxAutoRerunPreview: config.inboxAutoRerunPreview,
      ConfigStorageKeys.inboxOrganizerExcludedCategories: jsonEncode(
        config.inboxOrganizerExcludedCategories,
      ),
      ConfigStorageKeys.inboxOrganizerPresetId: config.inboxOrganizerPresetId,
      ConfigStorageKeys.inboxOrganizerCustomInstructions:
          config.inboxOrganizerCustomInstructions,
      ConfigStorageKeys.presets: jsonEncode(
        config.presets
            .where((p) => !p.isBuiltin)
            .map((p) => p.toJson())
            .toList(),
      ),
      ConfigStorageKeys.activePresetId: config.activePresetId,
      ConfigStorageKeys.customSkills: jsonEncode(
        config.customSkills.map((s) => s.toJson()).toList(),
      ),
      ConfigStorageKeys.customTools: jsonEncode(
        config.customTools.map((t) => t.toJson()).toList(),
      ),
      ConfigStorageKeys.mcpServers: jsonEncode(
        config.mcpServers.map((s) => s.toJson()).toList(),
      ),
      ConfigStorageKeys.localMcpServerConfig: jsonEncode(
        config.localMcpServer.toPublicJson(),
      ),
      ConfigStorageKeys.llmBaseUrl: active.baseUrl,
      ConfigStorageKeys.llmModel: active.activeModel.id,
      ConfigStorageKeys.llmTemperature: active.activeModel.temperature,
    };
  }
}
