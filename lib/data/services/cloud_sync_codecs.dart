import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';
import 'package:novelai_harness/data/services/session_transfer_helper.dart';

part 'cloud_sync/cloud_sync_provider_codecs.dart';
part 'cloud_sync/cloud_sync_session_codecs.dart';
part 'cloud_sync/cloud_sync_diff_codecs.dart';

/// 待上传的二进制块载荷（供各模块统一走 SHA-256 去重上传）
class CloudPendingBlob {
  final String hash;
  final Uint8List bytes;
  final String ext;
  final String mimeType;

  const CloudPendingBlob({
    required this.hash,
    required this.bytes,
    required this.ext,
    this.mimeType = 'application/octet-stream',
  });
}

/// 会话图片轻量化元信息（阶段一免持有 Uint8List 字节缓冲）
typedef SessionBlobMeta = ({String hash, int sizeBytes});

/// 剥离会话内嵌图片后的结果
class SessionImageExtractResult {
  final String jsonl;
  final List<CloudPendingBlob> blobs;
  final List<SessionBlobMeta> blobMetas;

  const SessionImageExtractResult({
    required this.jsonl,
    required this.blobs,
    this.blobMetas = const [],
  });
}

/// 全域云同步各模块纯数据编解码、脱敏与合并助手（无网络依赖，便于纯 Dart 单元测试）
class CloudSyncCodecs {
  static const String sessionBlobPrefix = 'cloud_blob://';
  static const String sessionRawBlobPrefix = 'cloud_blob_raw://';
  static const String sessionOmittedImagePrefix = 'cloud_omitted_image://';
  static const String llmProviderDocPrefix = 'llm_provider:';
  static const String mcpHttpDocPrefix = 'mcp_http:';
  static const String semanticSearchDocKey = 'semantic_search';
  static const String providerSelectionDocKey = 'provider_selection';
  static const String legacyProfilesDocKey = 'profiles';
  static const String secretsE2eeDocKey = 'secrets_e2ee';

  static final RegExp _sensitiveHeaderKeyPattern = RegExp(
    r'(auth|token|key|secret|cookie|password|credential|session)',
    caseSensitive: false,
  );

  static final RegExp _dataImageUriPattern = RegExp(
    r'data:(image/[a-zA-Z0-9.+-]+);base64,([A-Za-z0-9+/=]+)',
  );

  static final RegExp _cloudBlobRefPattern = RegExp(
    r'cloud_blob(_raw)?://([a-f0-9]{64})/([a-zA-Z0-9._+-]+/[a-zA-Z0-9._+-]+)',
  );

  /// 计算稳定内容 SHA-256 摘要（对 Map 键递归排序，避免键序抖动导致误判本地变更）
  static String stableJsonDigest(Object? value) {
    final canonical = jsonEncode(_canonicalize(value));
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// 按估算 JSON 字节阈值决定同步或在后台 Isolate 计算单个稳定内容 SHA-256 摘要
  static Future<String> stableJsonDigestAsync(
    Object? value, {
    int thresholdBytes = kIsolateJsonThresholdBytes,
  }) {
    if (thresholdBytes > 0 &&
        estimateJsonEncodedSize(value, limit: thresholdBytes) <
            thresholdBytes) {
      return Future<String>.value(stableJsonDigest(value));
    }
    return runIsolated(stableJsonDigest, value);
  }

  /// 批量在后台 Isolate 计算稳定内容 SHA-256 摘要，当条目数或累计估算字节达到阈值时卸载到后台线程
  static Future<Map<String, String>> stableJsonDigestBatchAsync(
    Map<String, Object?> valuesByKey, {
    int isolateThresholdCount = 32,
    int isolateThresholdBytes = kIsolateJsonThresholdBytes,
  }) async {
    if (valuesByKey.isEmpty) return const <String, String>{};
    var shouldIsolate = valuesByKey.length >= isolateThresholdCount;
    if (!shouldIsolate && isolateThresholdBytes > 0) {
      var estimatedTotal = 0;
      for (final value in valuesByKey.values) {
        final remaining = isolateThresholdBytes - estimatedTotal;
        if (remaining <= 0) {
          shouldIsolate = true;
          break;
        }
        estimatedTotal += estimateJsonEncodedSize(value, limit: remaining);
        if (estimatedTotal >= isolateThresholdBytes) {
          shouldIsolate = true;
          break;
        }
      }
    }
    if (!shouldIsolate) {
      return <String, String>{
        for (final entry in valuesByKey.entries)
          entry.key: stableJsonDigest(entry.value),
      };
    }
    return Isolate.run<Map<String, String>>(
      () => <String, String>{
        for (final entry in valuesByKey.entries)
          entry.key: stableJsonDigest(entry.value),
      },
    );
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return <String, Object?>{
        for (final k in keys) k: _canonicalize(value[k]),
      };
    }
    if (value is List) {
      return [for (final item in value) _canonicalize(item)];
    }
    return value;
  }

  static String sha256Bytes(Uint8List bytes) =>
      sha256.convert(bytes).toString();

  static Future<String> sha256BytesAsync(
    Uint8List bytes, {
    int thresholdBytes = kIsolateSha256ThresholdBytes,
  }) => sha256BytesIsolated(bytes, thresholdBytes: thresholdBytes);

  static String modelKeyDocKey(String modelKey) {
    final digest = sha256.convert(utf8.encode(modelKey)).toString();
    return 'vec_${digest.substring(0, 24)}';
  }

  // ------------------------- 1. 待整理区 (Prompt Inbox) -------------------------

  static Map<String, dynamic> encodeInboxItem(
    PromptInboxItem item, {
    String? imageHash,
    String? imageExt,
  }) {
    return {
      'id': item.id,
      'prompt': item.prompt,
      'negativePrompt': item.negativePrompt,
      'characterPrompts': [for (final c in item.characterPrompts) c.toJson()],
      'imageHash': ?imageHash,
      if (imageHash != null && imageExt != null) 'imageExt': imageExt,
      if (item.note != null && item.note!.trim().isNotEmpty) 'note': item.note,
      'createdAt': item.createdAt.toUtc().toIso8601String(),
      'updatedAt': item.updatedAt.toUtc().toIso8601String(),
    };
  }

  static PromptInboxItem decodeInboxItem(
    Map<String, dynamic> payload, {
    String? resolvedImagePath,
  }) {
    final chars = <PromptInboxCharacter>[];
    final rawChars = payload['characterPrompts'];
    if (rawChars is List) {
      for (final c in rawChars) {
        if (c is Map) {
          final parsed = PromptInboxCharacter.fromJson(
            Map<String, dynamic>.from(c),
          );
          if (parsed.prompt.isNotEmpty) chars.add(parsed);
        }
      }
    }
    final now = DateTime.now();
    return PromptInboxItem(
      id: (payload['id'] as String?)?.trim() ?? '',
      prompt: payload['prompt'] as String? ?? '',
      negativePrompt: payload['negativePrompt'] as String? ?? '',
      characterPrompts: chars,
      imagePath: resolvedImagePath,
      note: (payload['note'] as String?)?.trim(),
      createdAt: payload['createdAt'] is String
          ? (DateTime.tryParse(payload['createdAt'] as String)?.toLocal() ??
                now)
          : now,
      updatedAt: payload['updatedAt'] is String
          ? (DateTime.tryParse(payload['updatedAt'] as String)?.toLocal() ??
                now)
          : now,
    );
  }

  // ------------------------- 2. 通用偏好 & 默认生图参数 (脱敏) -------------------------

  /// 仅提取跨设备通用、非敏感偏好（严禁包含本地路径、窗口坐标、ComfyUI、API Key）
  static Map<String, dynamic> extractSyncablePreferences(
    AppConfig config, {
    String? watermarkImageHash,
    String? watermarkImageExt,
  }) {
    final wmJson = Map<String, dynamic>.from(config.watermarkConfig.toJson());
    // 剥离本机绝对路径，改由 SHA-256 blob 跨端重建
    wmJson.remove('imagePath');
    if (watermarkImageHash != null) {
      wmJson['imageHash'] = watermarkImageHash;
      wmJson['imageExt'] = watermarkImageExt ?? 'png';
    }
    return {
      'defaultModel': config.defaultModel.id,
      'defaultSampler': config.defaultSampler.id,
      'defaultNoiseSchedule': config.defaultNoiseSchedule.id,
      'defaultResolution': config.defaultResolution.key,
      'customWidth': config.customWidth,
      'customHeight': config.customHeight,
      'favoriteResolutions': config.favoriteResolutions
          .map((e) => e.toJson())
          .toList(),
      'recentResolutions': config.recentResolutions
          .map((e) => e.toJson())
          .toList(),
      'defaultSteps': config.defaultSteps,
      'defaultScale': config.defaultScale,
      'defaultCfgRescale': config.defaultCfgRescale,
      'opusFreeMode': config.opusFreeMode,
      'themeMode': themeModePreferenceStorage(config.themeMode),
      'accentMode': accentModeStorage(config.accentMode),
      'accentVariant': accentVariantStorage(config.accentVariant),
      'accentSeedColor': config.accentSeedColor,
      'backgroundMode': backgroundModeStorage(config.backgroundMode),
      'customLightBackgroundColor': config.customLightBackgroundColor,
      'customDarkBackgroundColor': config.customDarkBackgroundColor,
      'shadowIntensity': shadowIntensityStorage(config.shadowIntensity),
      'showSurfaceBorders': config.showSurfaceBorders,
      'enableGlassEffect': config.enableGlassEffect,
      'enableGlassTint': config.enableGlassTint,
      'glassBlurIntensity': glassBlurIntensityStorage(
        config.glassBlurIntensity,
      ),
      'glassRefractionIntensity': glassRefractionIntensityStorage(
        config.glassRefractionIntensity,
      ),
      'reduceMotion': config.reduceMotion,
      'disableHaptics': config.disableHaptics,
      'localePreference': localePreferenceStorage(config.localePreference),
      'mobileDockConfig': config.mobileDockConfig.toJson(),
      'enableStreamPreview': config.enableStreamPreview,
      'enableTagAutocomplete': config.enableTagAutocomplete,
      'showTagTranslations': config.showTagTranslations,
      'showTagCategoryColors': config.showTagCategoryColors,
      'enableTagDictionaryAutoUpdate': config.enableTagDictionaryAutoUpdate,
      'prefixPrompt': config.prefixPrompt,
      'suffixPrompt': config.suffixPrompt,
      'negativePrompt': config.negativePrompt,
      'imageSaveTemplate': config.imageSaveTemplate,
      'stripMetadata': config.stripMetadata,
      'enableWatermark': config.enableWatermark,
      'keepOriginalImage': config.keepOriginalImage,
      'watermarkConfig': wmJson,
      'agentMaxTurns': config.agentMaxTurns,
      'agentMaxRetries': config.agentMaxRetries,
      'agentCompactionEnabled': config.agentCompactionEnabled,
      'agentBackgroundCompaction': config.agentBackgroundCompaction,
      'agentPersistentImages': config.agentPersistentImages,
      'agentRetainedHistoryImages': config.agentRetainedHistoryImages,
      'compactionProviderId': config.compactionProviderId,
      'compactionModelId': config.compactionModelId,
      'inboxOrganizerProviderId': config.inboxOrganizerProviderId,
      'inboxOrganizerModelId': config.inboxOrganizerModelId,
      'inboxOrganizerThinkingEffort': config.inboxOrganizerThinkingEffort,
      'inboxAutoRerunPreview': config.inboxAutoRerunPreview,
      'inboxOrganizerExcludedCategories':
          config.inboxOrganizerExcludedCategories,
      'inboxOrganizerPresetId': config.inboxOrganizerPresetId,
      'inboxOrganizerCustomInstructions':
          config.inboxOrganizerCustomInstructions,
      'activePresetId': config.activePresetId,
    };
  }

  static AppConfig applySyncedPreferences(
    AppConfig base,
    Map<String, dynamic> payload, {
    String? resolvedWatermarkImagePath,
    Uint8List? resolvedWatermarkImageBytes,
  }) {
    WatermarkConfig nextWatermark = base.watermarkConfig;
    final rawWm = payload['watermarkConfig'];
    if (rawWm is Map) {
      final wmMap = Map<String, dynamic>.from(rawWm);
      if (resolvedWatermarkImagePath != null) {
        wmMap['imagePath'] = resolvedWatermarkImagePath;
      } else if (wmMap['imageHash'] == null) {
        wmMap['imagePath'] = null;
      } else {
        wmMap['imagePath'] = base.watermarkConfig.imagePath;
      }
      try {
        nextWatermark = WatermarkConfig.fromJson(wmMap);
        if (resolvedWatermarkImageBytes != null) {
          nextWatermark = nextWatermark.copyWith(
            imageBytes: resolvedWatermarkImageBytes,
          );
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncCodecs',
          operation: 'decodeWatermarkConfig',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    final excludedRaw = payload['inboxOrganizerExcludedCategories'];
    final excludedCats = excludedRaw is List
        ? excludedRaw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList(growable: false)
        : base.inboxOrganizerExcludedCategories;

    final rawFavorites = payload['favoriteResolutions'];
    final nextFavorites = rawFavorites is List
        ? _parseSyncedResolutionList(
            rawFavorites,
            maxCount: ResolutionEntry.maxFavorites,
            forceFavorite: true,
          )
        : base.favoriteResolutions;

    final rawRecents = payload['recentResolutions'];
    final nextRecents = rawRecents is List
        ? _parseSyncedResolutionList(
            rawRecents,
            maxCount: ResolutionEntry.maxRecents,
          )
        : base.recentResolutions;

    final hasLightBg = payload.containsKey('customLightBackgroundColor');
    final nextLightBg = payload['customLightBackgroundColor'] as String?;
    final hasDarkBg = payload.containsKey('customDarkBackgroundColor');
    final nextDarkBg = payload['customDarkBackgroundColor'] as String?;

    return base.copyWith(
      defaultModel: payload['defaultModel'] is String
          ? NaiModel.fromId(payload['defaultModel'] as String)
          : base.defaultModel,
      defaultSampler: payload['defaultSampler'] is String
          ? NaiSampler.fromId(payload['defaultSampler'] as String)
          : base.defaultSampler,
      defaultNoiseSchedule: payload['defaultNoiseSchedule'] is String
          ? NoiseSchedule.fromId(payload['defaultNoiseSchedule'] as String)
          : base.defaultNoiseSchedule,
      defaultResolution: payload['defaultResolution'] is String
          ? ResolutionPreset.fromKey(payload['defaultResolution'] as String)
          : base.defaultResolution,
      customWidth: readJsonInt(payload, 'customWidth', base.customWidth),
      customHeight: readJsonInt(payload, 'customHeight', base.customHeight),
      favoriteResolutions: nextFavorites,
      recentResolutions: nextRecents,
      defaultSteps: readJsonInt(payload, 'defaultSteps', base.defaultSteps),
      defaultScale: readJsonDouble(payload, 'defaultScale', base.defaultScale),
      defaultCfgRescale: readJsonDouble(
        payload,
        'defaultCfgRescale',
        base.defaultCfgRescale,
      ),
      opusFreeMode: payload['opusFreeMode'] is bool
          ? payload['opusFreeMode'] as bool
          : base.opusFreeMode,
      themeMode: payload['themeMode'] is String
          ? parseThemeModePreference(payload['themeMode'] as String)
          : base.themeMode,
      accentMode: payload['accentMode'] is String
          ? parseAccentMode(payload['accentMode'] as String)
          : base.accentMode,
      accentVariant: payload['accentVariant'] is String
          ? parseAccentVariant(payload['accentVariant'] as String)
          : base.accentVariant,
      accentSeedColor: payload.containsKey('accentSeedColor')
          ? payload['accentSeedColor'] as String?
          : base.accentSeedColor,
      backgroundMode: payload['backgroundMode'] is String
          ? parseBackgroundMode(payload['backgroundMode'] as String)
          : base.backgroundMode,
      customLightBackgroundColor: hasLightBg
          ? nextLightBg
          : base.customLightBackgroundColor,
      clearCustomLightBackgroundColor: hasLightBg && nextLightBg == null,
      customDarkBackgroundColor: hasDarkBg
          ? nextDarkBg
          : base.customDarkBackgroundColor,
      clearCustomDarkBackgroundColor: hasDarkBg && nextDarkBg == null,
      shadowIntensity: payload['shadowIntensity'] is String
          ? parseShadowIntensity(payload['shadowIntensity'] as String)
          : base.shadowIntensity,
      showSurfaceBorders: payload['showSurfaceBorders'] is bool
          ? payload['showSurfaceBorders'] as bool
          : base.showSurfaceBorders,
      enableGlassEffect: payload['enableGlassEffect'] is bool
          ? payload['enableGlassEffect'] as bool
          : base.enableGlassEffect,
      enableGlassTint: payload['enableGlassTint'] is bool
          ? payload['enableGlassTint'] as bool
          : base.enableGlassTint,
      glassBlurIntensity: payload['glassBlurIntensity'] is String
          ? parseGlassBlurIntensity(payload['glassBlurIntensity'] as String)
          : base.glassBlurIntensity,
      glassRefractionIntensity: payload['glassRefractionIntensity'] is String
          ? parseGlassRefractionIntensity(
              payload['glassRefractionIntensity'] as String,
            )
          : base.glassRefractionIntensity,
      reduceMotion: payload['reduceMotion'] is bool
          ? payload['reduceMotion'] as bool
          : base.reduceMotion,
      disableHaptics: payload['disableHaptics'] is bool
          ? payload['disableHaptics'] as bool
          : base.disableHaptics,
      localePreference: payload['localePreference'] is String
          ? parseLocalePreference(payload['localePreference'] as String)
          : base.localePreference,
      mobileDockConfig: payload['mobileDockConfig'] is Map<String, dynamic>
          ? MobileDockConfig.fromJson(
              payload['mobileDockConfig'] as Map<String, dynamic>,
            )
          : base.mobileDockConfig,
      enableStreamPreview: payload['enableStreamPreview'] is bool
          ? payload['enableStreamPreview'] as bool
          : base.enableStreamPreview,
      enableTagAutocomplete: payload['enableTagAutocomplete'] is bool
          ? payload['enableTagAutocomplete'] as bool
          : base.enableTagAutocomplete,
      showTagTranslations: payload['showTagTranslations'] is bool
          ? payload['showTagTranslations'] as bool
          : base.showTagTranslations,
      showTagCategoryColors: payload['showTagCategoryColors'] is bool
          ? payload['showTagCategoryColors'] as bool
          : base.showTagCategoryColors,
      enableTagDictionaryAutoUpdate:
          payload['enableTagDictionaryAutoUpdate'] is bool
          ? payload['enableTagDictionaryAutoUpdate'] as bool
          : base.enableTagDictionaryAutoUpdate,
      prefixPrompt: payload['prefixPrompt'] as String? ?? base.prefixPrompt,
      suffixPrompt: payload['suffixPrompt'] as String? ?? base.suffixPrompt,
      negativePrompt:
          payload['negativePrompt'] as String? ?? base.negativePrompt,
      imageSaveTemplate:
          payload['imageSaveTemplate'] as String? ?? base.imageSaveTemplate,
      stripMetadata: payload['stripMetadata'] is bool
          ? payload['stripMetadata'] as bool
          : base.stripMetadata,
      enableWatermark: payload['enableWatermark'] is bool
          ? payload['enableWatermark'] as bool
          : base.enableWatermark,
      keepOriginalImage: payload['keepOriginalImage'] is bool
          ? payload['keepOriginalImage'] as bool
          : base.keepOriginalImage,
      watermarkConfig: nextWatermark,
      agentMaxTurns: readJsonInt(
        payload,
        'agentMaxTurns',
        base.agentMaxTurns,
      ).clamp(1, 100),
      agentMaxRetries: readJsonInt(
        payload,
        'agentMaxRetries',
        base.agentMaxRetries,
      ).clamp(0, 20),
      agentCompactionEnabled: payload['agentCompactionEnabled'] is bool
          ? payload['agentCompactionEnabled'] as bool
          : base.agentCompactionEnabled,
      agentBackgroundCompaction: payload['agentBackgroundCompaction'] is bool
          ? payload['agentBackgroundCompaction'] as bool
          : base.agentBackgroundCompaction,
      agentPersistentImages: payload['agentPersistentImages'] is bool
          ? payload['agentPersistentImages'] as bool
          : base.agentPersistentImages,
      agentRetainedHistoryImages: readJsonInt(
        payload,
        'agentRetainedHistoryImages',
        base.agentRetainedHistoryImages,
      ).clamp(0, 10),
      compactionProviderId:
          payload['compactionProviderId'] as String? ??
          base.compactionProviderId,
      compactionModelId:
          payload['compactionModelId'] as String? ?? base.compactionModelId,
      inboxOrganizerProviderId:
          payload['inboxOrganizerProviderId'] as String? ??
          base.inboxOrganizerProviderId,
      inboxOrganizerModelId:
          payload['inboxOrganizerModelId'] as String? ??
          base.inboxOrganizerModelId,
      inboxOrganizerThinkingEffort:
          payload['inboxOrganizerThinkingEffort'] as String? ??
          base.inboxOrganizerThinkingEffort,
      inboxAutoRerunPreview: payload['inboxAutoRerunPreview'] is bool
          ? payload['inboxAutoRerunPreview'] as bool
          : base.inboxAutoRerunPreview,
      inboxOrganizerExcludedCategories: excludedCats,
      inboxOrganizerPresetId:
          payload['inboxOrganizerPresetId'] as String? ??
          base.inboxOrganizerPresetId,
      inboxOrganizerCustomInstructions:
          payload['inboxOrganizerCustomInstructions'] as String? ??
          base.inboxOrganizerCustomInstructions,
      activePresetId:
          payload['activePresetId'] as String? ?? base.activePresetId,
    );
  }

  // ------------------------- 3. 供应商档案与 E2EE 密钥 (委托分部) -------------------------

  static bool isSensitiveHeaderKey(String key) =>
      _CloudSyncProviderCodecs.isSensitiveHeaderKey(key);

  static Map<String, dynamic> extractRedactedProviderProfiles(
    AppConfig config,
  ) => _CloudSyncProviderCodecs.extractRedactedProviderProfiles(config);

  static String normalizeBaseUrl(String raw) =>
      _CloudSyncProviderCodecs.normalizeBaseUrl(raw);

  static String? normalizeEndpointOrigin(String? raw) =>
      _CloudSyncProviderCodecs.normalizeEndpointOrigin(raw);

  static bool hasSameEndpointOrigin(String? a, String? b) =>
      _CloudSyncProviderCodecs.hasSameEndpointOrigin(a, b);

  static String providerEndpointSignature(String baseUrl, String protocolId) =>
      _CloudSyncProviderCodecs.providerEndpointSignature(baseUrl, protocolId);

  static String maskSecret(String? raw) =>
      _CloudSyncProviderCodecs.maskSecret(raw);

  static Map<String, dynamic> extractRedactedLlmProvider(
    LlmProviderConfig provider,
  ) => _CloudSyncProviderCodecs.extractRedactedLlmProvider(provider);

  static Map<String, dynamic> extractRedactedHttpMcp(McpServerConfig server) =>
      _CloudSyncProviderCodecs.extractRedactedHttpMcp(server);

  static Map<String, dynamic> extractProviderSelection(AppConfig config) =>
      _CloudSyncProviderCodecs.extractProviderSelection(config);

  static bool isFactoryDefaultLlmProvider(LlmProviderConfig provider) =>
      _CloudSyncProviderCodecs.isFactoryDefaultLlmProvider(provider);

  static bool isFactoryDefaultPreferences(Map<String, dynamic> payload) =>
      _CloudSyncProviderCodecs.isFactoryDefaultPreferences(payload);

  static bool isGranularProviderDocKey(String docKey) =>
      _CloudSyncProviderCodecs.isGranularProviderDocKey(docKey);

  static Map<String, CloudSyncDocumentRecord> unpackLegacyProviderProfiles(
    CloudSyncDocumentRecord legacyDoc,
  ) => _CloudSyncProviderCodecs.unpackLegacyProviderProfiles(legacyDoc);

  static AppConfig applyRedactedProviderProfiles(
    AppConfig base,
    Map<String, dynamic> payload, {
    bool keepUnmatchedLocalProviders = false,
    List<String>? originMismatchWarnings,
  }) => _CloudSyncProviderCodecs.applyRedactedProviderProfiles(
    base,
    payload,
    keepUnmatchedLocalProviders: keepUnmatchedLocalProviders,
    originMismatchWarnings: originMismatchWarnings,
  );

  static AppConfig applyGranularProviderProfiles(
    AppConfig base, {
    required Map<String, Map<String, dynamic>> pulledProviders,
    required Set<String> deletedProviderIds,
    required Map<String, Map<String, dynamic>> pulledHttpMcp,
    required Set<String> deletedMcpIds,
    Map<String, dynamic>? pulledSemanticSearch,
    Map<String, dynamic>? pulledSelection,
    bool replaceAll = false,
    List<String>? originMismatchWarnings,
  }) => _CloudSyncProviderCodecs.applyGranularProviderProfiles(
    base,
    pulledProviders: pulledProviders,
    deletedProviderIds: deletedProviderIds,
    pulledHttpMcp: pulledHttpMcp,
    deletedMcpIds: deletedMcpIds,
    pulledSemanticSearch: pulledSemanticSearch,
    pulledSelection: pulledSelection,
    replaceAll: replaceAll,
    originMismatchWarnings: originMismatchWarnings,
  );

  static Map<String, String> extractSecretSlotOrigins(AppConfig config) =>
      _CloudSyncProviderCodecs.extractSecretSlotOrigins(config);

  static Map<String, String> extractSecretSlotOriginsFromBundle(
    Map<String, dynamic> bundle,
  ) => _CloudSyncProviderCodecs.extractSecretSlotOriginsFromBundle(bundle);

  static Map<String, String> extractSecretSlots(AppConfig config) =>
      _CloudSyncProviderCodecs.extractSecretSlots(config);

  static Map<String, String> extractSecretSlotsFromBundle(
    Map<String, dynamic> bundle,
  ) => _CloudSyncProviderCodecs.extractSecretSlotsFromBundle(bundle);

  static Map<String, dynamic> buildSecretsBundleFromSlots(
    Map<String, String> slots, {
    Map<String, String> slotOrigins = const {},
  }) => _CloudSyncProviderCodecs.buildSecretsBundleFromSlots(
    slots,
    slotOrigins: slotOrigins,
  );

  static Map<String, dynamic> extractSecretsBundle(AppConfig config) =>
      _CloudSyncProviderCodecs.extractSecretsBundle(config);

  static AppConfig applySecretsBundle(
    AppConfig base,
    Map<String, dynamic> bundle, {
    Set<String> clearedSlots = const {},
    List<String>? originMismatchWarnings,
  }) => _CloudSyncProviderCodecs.applySecretsBundle(
    base,
    bundle,
    clearedSlots: clearedSlots,
    originMismatchWarnings: originMismatchWarnings,
  );

  // ------------------------- 4/5. Agent 预设/技能与会话图片 (委托分部) -------------------------

  static List<AgentPreset> mergeCustomPresets({
    required List<AgentPreset> currentPresets,
    required List<AgentPreset> incomingCustomPresets,
  }) => _CloudSyncSessionCodecs.mergeCustomPresets(
    currentPresets: currentPresets,
    incomingCustomPresets: incomingCustomPresets,
  );

  static Map<String, dynamic> encodeCustomSkillDoc(
    Skill skill, {
    required Map<String, String> resourceBlobHashes,
  }) => _CloudSyncSessionCodecs.encodeCustomSkillDoc(
    skill,
    resourceBlobHashes: resourceBlobHashes,
  );

  static ({Skill skill, Map<String, String> resourceBlobHashes})
  decodeCustomSkillDoc(Map<String, dynamic> payload) =>
      _CloudSyncSessionCodecs.decodeCustomSkillDoc(payload);

  static CustomAgentTool decodeCustomToolDoc(Map<String, dynamic> payload) =>
      _CloudSyncSessionCodecs.decodeCustomToolDoc(payload);

  /// 单测可观测计数：记录 gzipJson 调用次数（仅在启用 assert 的调试/测试环境下递增）
  @visibleForTesting
  static int debugGzipJsonCallCount = 0;

  static SessionImageExtractResult processSessionImages(
    String jsonl, {
    required bool includeImages,
    bool collectBlobs = true,
  }) => _CloudSyncSessionCodecs.processSessionImages(
    jsonl,
    includeImages: includeImages,
    collectBlobs: collectBlobs,
  );

  static Future<SessionImageExtractResult> processSessionImagesAsync(
    String jsonl, {
    required bool includeImages,
    bool collectBlobs = true,
    int isolateThresholdChars = 32 * 1024,
  }) => _CloudSyncSessionCodecs.processSessionImagesAsync(
    jsonl,
    includeImages: includeImages,
    collectBlobs: collectBlobs,
    isolateThresholdChars: isolateThresholdChars,
  );

  static List<String> extractSessionBlobHashes(String jsonl) =>
      _CloudSyncSessionCodecs.extractSessionBlobHashes(jsonl);

  static String restoreSessionImages(
    String jsonl,
    Map<String, Uint8List> blobsByHash,
  ) => _CloudSyncSessionCodecs.restoreSessionImages(jsonl, blobsByHash);

  static Future<String> restoreSessionImagesAsync(
    String jsonl,
    Map<String, Uint8List> blobsByHash, {
    int isolateThresholdBytes = 32 * 1024,
  }) => _CloudSyncSessionCodecs.restoreSessionImagesAsync(
    jsonl,
    blobsByHash,
    isolateThresholdBytes: isolateThresholdBytes,
  );

  static Uint8List gzipJson(Map<String, dynamic> json) =>
      _CloudSyncSessionCodecs.gzipJson(json);

  static Future<Uint8List> gzipJsonAsync(Map<String, dynamic> json) =>
      _CloudSyncSessionCodecs.gzipJsonAsync(json);

  static Map<String, dynamic>? gunzipJson(Uint8List bytes) =>
      _CloudSyncSessionCodecs.gunzipJson(bytes);

  static Future<Map<String, dynamic>?> gunzipJsonAsync(
    Uint8List bytes, {
    int maxBytes = _CloudSyncSessionCodecs.maxGunzipJsonBytes,
    int isolateThresholdBytes = 16 * 1024,
  }) => _CloudSyncSessionCodecs.gunzipJsonAsync(
    bytes,
    maxBytes: maxBytes,
    isolateThresholdBytes: isolateThresholdBytes,
  );

  // ------------------------- 6. 人类可读字段级 Diff (委托分部) -------------------------

  static List<CloudSyncFieldDiff> diffLlmProvider(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffLlmProvider(local, remote);

  static List<CloudSyncFieldDiff> diffHttpMcp(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffHttpMcp(local, remote);

  static List<CloudSyncFieldDiff> diffAgentPreset(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffAgentPreset(local, remote);

  static List<CloudSyncFieldDiff> diffCustomTool(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffCustomTool(local, remote);

  static List<CloudSyncFieldDiff> diffCustomSkill(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffCustomSkill(local, remote);

  static List<CloudSyncFieldDiff> diffGenericMap(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote, {
    Map<String, String> labels = const {},
  }) => _CloudSyncDiffCodecs.diffGenericMap(local, remote, labels: labels);

  static List<CloudSyncFieldDiff> diffPreferences(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffPreferences(local, remote);

  static List<CloudSyncFieldDiff> diffProviderSelection(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffProviderSelection(local, remote);

  static List<CloudSyncFieldDiff> diffPromptEntry(
    RemotePromptEntryRecord? local,
    RemotePromptEntryRecord? remote,
  ) => _CloudSyncDiffCodecs.diffPromptEntry(local, remote);

  static List<CloudSyncFieldDiff> diffInboxItem(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => _CloudSyncDiffCodecs.diffInboxItem(local, remote);

  static List<ResolutionEntry> _parseSyncedResolutionList(
    List<dynamic> rawList, {
    required int maxCount,
    bool forceFavorite = false,
  }) {
    final seen = <String>{};
    final result = <ResolutionEntry>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final parsed = ResolutionEntry.fromJson(Map<String, dynamic>.from(item));
      if (parsed == null) continue;
      if (!seen.add(parsed.key)) continue;
      result.add(forceFavorite ? parsed.copyWith(isFavorite: true) : parsed);
      if (result.length >= maxCount) break;
    }
    return List<ResolutionEntry>.unmodifiable(result);
  }
}
