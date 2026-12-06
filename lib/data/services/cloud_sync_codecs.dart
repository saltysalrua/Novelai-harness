import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../../core/harness/mcp/mcp_models.dart';
import '../../core/harness/presets/agent_preset.dart';
import '../../core/harness/skills/skills.dart';
import '../../core/harness/tools/agent_tool.dart';
import '../models/app_config.dart';
import '../models/cloud_sync_models.dart';
import '../models/novelai_models.dart';
import '../models/prompt_library_models.dart';
import '../models/prompt_library_sync_models.dart';
import '../models/semantic_search_models.dart';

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

/// 剥离会话内嵌图片后的结果
class SessionImageExtractResult {
  final String jsonl;
  final List<CloudPendingBlob> blobs;

  const SessionImageExtractResult({
    required this.jsonl,
    required this.blobs,
  });
}

/// 全域云同步各模块纯数据编解码、脱敏与合并助手（无网络依赖，便于纯 Dart 单元测试）
class CloudSyncCodecs {
  static const String sessionBlobPrefix = 'cloud_blob://';
  static const String sessionRawBlobPrefix = 'cloud_blob_raw://';
  static const String sessionOmittedImagePrefix = 'cloud_omitted_image://';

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

  static String sha256Bytes(Uint8List bytes) => sha256.convert(bytes).toString();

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
      'localePreference': localePreferenceStorage(config.localePreference),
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
      } catch (_) {}
    }

    final excludedRaw = payload['inboxOrganizerExcludedCategories'];
    final excludedCats = excludedRaw is List
        ? excludedRaw
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList(growable: false)
        : base.inboxOrganizerExcludedCategories;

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
      customWidth: (payload['customWidth'] as num?)?.toInt() ?? base.customWidth,
      customHeight:
          (payload['customHeight'] as num?)?.toInt() ?? base.customHeight,
      defaultSteps:
          (payload['defaultSteps'] as num?)?.toInt() ?? base.defaultSteps,
      defaultScale:
          (payload['defaultScale'] as num?)?.toDouble() ?? base.defaultScale,
      defaultCfgRescale:
          (payload['defaultCfgRescale'] as num?)?.toDouble() ??
          base.defaultCfgRescale,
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
      localePreference: payload['localePreference'] is String
          ? parseLocalePreference(payload['localePreference'] as String)
          : base.localePreference,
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
      agentMaxTurns:
          ((payload['agentMaxTurns'] as num?)?.toInt() ?? base.agentMaxTurns)
              .clamp(1, 100),
      agentCompactionEnabled: payload['agentCompactionEnabled'] is bool
          ? payload['agentCompactionEnabled'] as bool
          : base.agentCompactionEnabled,
      agentBackgroundCompaction: payload['agentBackgroundCompaction'] is bool
          ? payload['agentBackgroundCompaction'] as bool
          : base.agentBackgroundCompaction,
      agentPersistentImages: payload['agentPersistentImages'] is bool
          ? payload['agentPersistentImages'] as bool
          : base.agentPersistentImages,
      agentRetainedHistoryImages:
          ((payload['agentRetainedHistoryImages'] as num?)?.toInt() ??
                  base.agentRetainedHistoryImages)
              .clamp(0, 10),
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

  // ------------------------- 3. LLM / HTTP MCP / 语义检索档案与密钥 -------------------------

  static bool isSensitiveHeaderKey(String key) =>
      _sensitiveHeaderKeyPattern.hasMatch(key.trim());

  /// 提取脱敏后的供应商档案（绝不携带任何 API Key 或敏感 HTTP Header）
  static Map<String, dynamic> extractRedactedProviderProfiles(
    AppConfig config,
  ) {
    final redactedProviders = <Map<String, dynamic>>[];
    for (final provider in config.llmProviders) {
      final json = Map<String, dynamic>.from(provider.toJson());
      json['apiKey'] = '';
      redactedProviders.add(json);
    }

    final redactedHttpMcp = <Map<String, dynamic>>[];
    for (final server in config.mcpServers) {
      if (server.transport != McpTransportType.http) continue;
      final json = Map<String, dynamic>.from(server.toJson());
      final safeHeaders = <String, String>{};
      for (final e in server.headers.entries) {
        if (!isSensitiveHeaderKey(e.key)) {
          safeHeaders[e.key] = e.value;
        }
      }
      json['headers'] = safeHeaders;
      redactedHttpMcp.add(json);
    }

    return {
      'llmProviders': redactedProviders,
      'activeLlmProviderId': config.activeLlmProviderId,
      'imageEditProviderId': config.imageEditProviderId,
      'imageEditModelId': config.imageEditModelId,
      'httpMcpServers': redactedHttpMcp,
      'semanticSearch': config.semanticSearch.toPublicJson(),
    };
  }

  static const String llmProviderDocPrefix = 'llm_provider:';
  static const String mcpHttpDocPrefix = 'mcp_http:';
  static const String semanticSearchDocKey = 'semantic_search';
  static const String providerSelectionDocKey = 'provider_selection';
  static const String legacyProfilesDocKey = 'profiles';
  static const String secretsE2eeDocKey = 'secrets_e2ee';

  static String normalizeBaseUrl(String raw) {
    var s = raw.trim().toLowerCase();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  static String providerEndpointSignature(String baseUrl, String protocolId) =>
      '${protocolId.trim().toLowerCase()}|${normalizeBaseUrl(baseUrl)}';

  /// 安全脱敏密钥展示（用于 Diff 界面与同步日志，绝不暴露明文密钥）
  static String maskSecret(String? raw) {
    final clean = raw?.trim() ?? '';
    if (clean.isEmpty) return '(未配置)';
    if (clean.length <= 6) return '••••••';
    if (clean.length <= 10) {
      return '${clean.substring(0, 2)}••••${clean.substring(clean.length - 2)}';
    }
    return '${clean.substring(0, 4)}••••${clean.substring(clean.length - 4)}';
  }

  /// 提取单个脱敏 LLM 供应商文档（绝不含 apiKey）
  static Map<String, dynamic> extractRedactedLlmProvider(
    LlmProviderConfig provider,
  ) {
    final json = Map<String, dynamic>.from(provider.toJson());
    json['apiKey'] = '';
    return json;
  }

  /// 提取单个脱敏 HTTP MCP 文档（过滤敏感 Header）
  static Map<String, dynamic> extractRedactedHttpMcp(McpServerConfig server) {
    final json = Map<String, dynamic>.from(server.toJson());
    final safeHeaders = <String, String>{};
    for (final e in server.headers.entries) {
      if (!isSensitiveHeaderKey(e.key)) {
        safeHeaders[e.key] = e.value;
      }
    }
    json['headers'] = safeHeaders;
    return json;
  }

  /// 提取供应商/生图编辑激活选择文档
  static Map<String, dynamic> extractProviderSelection(AppConfig config) {
    return {
      'activeLlmProviderId': config.activeLlmProviderId,
      'imageEditProviderId': config.imageEditProviderId,
      'imageEditModelId': config.imageEditModelId,
    };
  }

  /// 判断供应商是否与出厂默认模板完全一致（忽略 apiKey），避免新设备首次同步误报无意义冲突
  static bool isFactoryDefaultLlmProvider(LlmProviderConfig provider) {
    for (final def in LlmProviderConfig.defaultProviders) {
      if (def.id != provider.id) continue;
      return stableJsonDigest(extractRedactedLlmProvider(def)) ==
          stableJsonDigest(extractRedactedLlmProvider(provider));
    }
    return false;
  }

  static final String _factoryDefaultPreferencesDigest = stableJsonDigest(
    extractSyncablePreferences(const AppConfig()),
  );

  /// 判断通用偏好是否与出厂默认值完全一致
  static bool isFactoryDefaultPreferences(Map<String, dynamic> payload) =>
      stableJsonDigest(payload) == _factoryDefaultPreferencesDigest;

  /// 判断是否为新版细粒度 provider_profiles 文档键
  static bool isGranularProviderDocKey(String docKey) =>
      docKey.startsWith(llmProviderDocPrefix) ||
      docKey.startsWith(mcpHttpDocPrefix) ||
      docKey == semanticSearchDocKey ||
      docKey == providerSelectionDocKey;

  /// 将旧版单体 `profiles` 文档无损拆分为细粒度虚拟文档，保障旧数据平滑升级且不丢失本地项
  static Map<String, CloudSyncDocumentRecord> unpackLegacyProviderProfiles(
    CloudSyncDocumentRecord legacyDoc,
  ) {
    final out = <String, CloudSyncDocumentRecord>{};
    if (legacyDoc.isDeleted) return out;
    final payload = legacyDoc.payload;
    final rawProviders = payload['llmProviders'];
    if (rawProviders is List) {
      for (final item in rawProviders) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final id = (map['id'] as String?)?.trim() ?? '';
        if (id.isEmpty) continue;
        map['apiKey'] = '';
        out['$llmProviderDocPrefix$id'] = CloudSyncDocumentRecord(
          docKey: '$llmProviderDocPrefix$id',
          payload: map,
          updatedAt: legacyDoc.updatedAt,
          revision: legacyDoc.revision,
        );
      }
    }
    final rawHttpMcp = payload['httpMcpServers'];
    if (rawHttpMcp is List) {
      for (final item in rawHttpMcp) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final id = (map['id'] as String?)?.trim() ?? '';
        if (id.isEmpty) continue;
        out['$mcpHttpDocPrefix$id'] = CloudSyncDocumentRecord(
          docKey: '$mcpHttpDocPrefix$id',
          payload: map,
          updatedAt: legacyDoc.updatedAt,
          revision: legacyDoc.revision,
        );
      }
    }
    final rawSemantic = payload['semanticSearch'];
    if (rawSemantic is Map) {
      out[semanticSearchDocKey] = CloudSyncDocumentRecord(
        docKey: semanticSearchDocKey,
        payload: Map<String, dynamic>.from(rawSemantic),
        updatedAt: legacyDoc.updatedAt,
        revision: legacyDoc.revision,
      );
    }
    if (payload.containsKey('activeLlmProviderId') ||
        payload.containsKey('imageEditProviderId') ||
        payload.containsKey('imageEditModelId')) {
      out[providerSelectionDocKey] = CloudSyncDocumentRecord(
        docKey: providerSelectionDocKey,
        payload: {
          'activeLlmProviderId': (payload['activeLlmProviderId'] as String?) ?? '',
          'imageEditProviderId': (payload['imageEditProviderId'] as String?) ?? '',
          'imageEditModelId': (payload['imageEditModelId'] as String?) ?? '',
        },
        updatedAt: legacyDoc.updatedAt,
        revision: legacyDoc.revision,
      );
    }
    return out;
  }

  /// 应用云端脱敏档案：自动保留本机已填写的 API Key（支持按 ID 与同端点回退匹配）、敏感 Header 与桌面端 stdio MCP
  static AppConfig applyRedactedProviderProfiles(
    AppConfig base,
    Map<String, dynamic> payload, {
    bool keepUnmatchedLocalProviders = false,
  }) {
    final localKeysByProviderId = <String, String>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty) p.id: p.apiKey,
    };
    final localKeysBySignature = <String, String>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty)
          providerEndpointSignature(p.baseUrl, p.protocol.id): p.apiKey,
    };

    var nextProviders = base.llmProviders;
    final rawProviders = payload['llmProviders'];
    if (rawProviders is List && rawProviders.isNotEmpty) {
      final parsed = <LlmProviderConfig>[];
      final seenIds = <String>{};
      for (final item in rawProviders) {
        if (item is! Map) continue;
        try {
          final map = Map<String, dynamic>.from(item);
          final id = (map['id'] as String?)?.trim() ?? '';
          final sig = providerEndpointSignature(
            (map['baseUrl'] as String?) ?? '',
            (map['protocol'] as String?) ?? 'openai',
          );
          final preservedKey =
              localKeysByProviderId[id] ?? localKeysBySignature[sig] ?? '';
          map['apiKey'] = preservedKey;
          final provider = LlmProviderConfig.fromJson(map);
          if (seenIds.add(provider.id)) {
            parsed.add(provider);
          }
        } catch (_) {}
      }
      if (keepUnmatchedLocalProviders) {
        for (final local in base.llmProviders) {
          if (seenIds.add(local.id)) {
            parsed.add(local);
          }
        }
      }
      if (parsed.isNotEmpty) {
        nextProviders = parsed;
      }
    }

    final localHeadersByMcpId = <String, Map<String, String>>{
      for (final s in base.mcpServers)
        if (s.transport == McpTransportType.http) s.id: s.headers,
    };
    final localStdioServers = base.mcpServers
        .where((s) => s.transport == McpTransportType.stdio)
        .toList(growable: false);

    var nextMcp = base.mcpServers;
    final rawHttpMcp = payload['httpMcpServers'];
    if (rawHttpMcp is List) {
      final parsedHttp = <McpServerConfig>[];
      final seenMcpIds = <String>{};
      for (final item in rawHttpMcp) {
        if (item is! Map) continue;
        try {
          final map = Map<String, dynamic>.from(item);
          final server = McpServerConfig.fromJson(map);
          if (server.transport != McpTransportType.http) continue;
          final mergedHeaders = Map<String, String>.from(server.headers);
          final localHeaders = localHeadersByMcpId[server.id];
          if (localHeaders != null) {
            for (final h in localHeaders.entries) {
              if (isSensitiveHeaderKey(h.key) && h.value.trim().isNotEmpty) {
                mergedHeaders[h.key] = h.value;
              }
            }
          }
          if (seenMcpIds.add(server.id)) {
            parsedHttp.add(server.copyWith(headers: mergedHeaders));
          }
        } catch (_) {}
      }
      if (keepUnmatchedLocalProviders) {
        for (final local in base.mcpServers) {
          if (local.transport == McpTransportType.http &&
              seenMcpIds.add(local.id)) {
            parsedHttp.add(local);
          }
        }
      }
      nextMcp = [...localStdioServers, ...parsedHttp];
    }

    var nextSemantic = base.semanticSearch;
    final rawSemantic = payload['semanticSearch'];
    if (rawSemantic is Map) {
      nextSemantic = SemanticSearchConfig.fromPublicJson(
        Map<String, dynamic>.from(rawSemantic),
        embeddingApiKey: base.semanticSearch.embeddingApiKey,
        rerankApiKey: base.semanticSearch.rerankApiKey,
      );
    }

    final requestedActiveId = payload['activeLlmProviderId'] as String?;
    final resolvedActiveId =
        requestedActiveId != null &&
            nextProviders.any((p) => p.id == requestedActiveId)
        ? requestedActiveId
        : (nextProviders.any((p) => p.id == base.activeLlmProviderId)
              ? base.activeLlmProviderId
              : nextProviders.first.id);

    return base.copyWith(
      llmProviders: nextProviders,
      activeLlmProviderId: resolvedActiveId,
      imageEditProviderId:
          payload['imageEditProviderId'] as String? ?? base.imageEditProviderId,
      imageEditModelId:
          payload['imageEditModelId'] as String? ?? base.imageEditModelId,
      mcpServers: nextMcp,
      semanticSearch: nextSemantic,
    );
  }

  /// 按单文档细粒度合并供应商/MCP/语义搜索/选中项（绝不误删本地独有供应商，绝不清空本地已填 API Key）
  static AppConfig applyGranularProviderProfiles(
    AppConfig base, {
    required Map<String, Map<String, dynamic>> pulledProviders,
    required Set<String> deletedProviderIds,
    required Map<String, Map<String, dynamic>> pulledHttpMcp,
    required Set<String> deletedMcpIds,
    Map<String, dynamic>? pulledSemanticSearch,
    Map<String, dynamic>? pulledSelection,
    bool replaceAll = false,
  }) {
    final localKeysById = <String, String>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty) p.id: p.apiKey,
    };
    final localKeysBySig = <String, String>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty)
          providerEndpointSignature(p.baseUrl, p.protocol.id): p.apiKey,
    };

    final nextProviders = <LlmProviderConfig>[];
    final seenProviderIds = <String>{};

    if (!replaceAll) {
      for (final local in base.llmProviders) {
        if (deletedProviderIds.contains(local.id)) continue;
        final incoming = pulledProviders[local.id];
        if (incoming != null) {
          try {
            final map = Map<String, dynamic>.from(incoming);
            map['id'] = local.id;
            final sig = providerEndpointSignature(
              (map['baseUrl'] as String?) ?? '',
              (map['protocol'] as String?) ?? 'openai',
            );
            map['apiKey'] =
                localKeysById[local.id] ?? localKeysBySig[sig] ?? local.apiKey;
            nextProviders.add(LlmProviderConfig.fromJson(map));
            seenProviderIds.add(local.id);
            continue;
          } catch (_) {}
        }
        nextProviders.add(local);
        seenProviderIds.add(local.id);
      }
    }

    for (final entry in pulledProviders.entries) {
      if (seenProviderIds.contains(entry.key)) continue;
      try {
        final map = Map<String, dynamic>.from(entry.value);
        map['id'] = entry.key;
        final sig = providerEndpointSignature(
          (map['baseUrl'] as String?) ?? '',
          (map['protocol'] as String?) ?? 'openai',
        );
        map['apiKey'] = localKeysById[entry.key] ?? localKeysBySig[sig] ?? '';
        nextProviders.add(LlmProviderConfig.fromJson(map));
        seenProviderIds.add(entry.key);
      } catch (_) {}
    }

    final safeProviders = nextProviders.isNotEmpty
        ? nextProviders
        : base.llmProviders;

    final localHeadersByMcpId = <String, Map<String, String>>{
      for (final s in base.mcpServers)
        if (s.transport == McpTransportType.http) s.id: s.headers,
    };
    final localStdioServers = base.mcpServers
        .where((s) => s.transport == McpTransportType.stdio)
        .toList(growable: false);

    final nextHttpMcp = <McpServerConfig>[];
    final seenMcpIds = <String>{};

    McpServerConfig? parseHttpWithLocalSecrets(
      String id,
      Map<String, dynamic> raw,
    ) {
      try {
        final map = Map<String, dynamic>.from(raw);
        map['id'] = id;
        final server = McpServerConfig.fromJson(map);
        if (server.transport != McpTransportType.http) return null;
        final mergedHeaders = Map<String, String>.from(server.headers);
        final localHeaders = localHeadersByMcpId[id];
        if (localHeaders != null) {
          for (final h in localHeaders.entries) {
            if (isSensitiveHeaderKey(h.key) && h.value.trim().isNotEmpty) {
              mergedHeaders[h.key] = h.value;
            }
          }
        }
        return server.copyWith(headers: mergedHeaders);
      } catch (_) {
        return null;
      }
    }

    if (!replaceAll) {
      for (final local in base.mcpServers) {
        if (local.transport != McpTransportType.http) continue;
        if (deletedMcpIds.contains(local.id)) continue;
        final incoming = pulledHttpMcp[local.id];
        if (incoming != null) {
          final parsed = parseHttpWithLocalSecrets(local.id, incoming);
          if (parsed != null) {
            nextHttpMcp.add(parsed);
            seenMcpIds.add(local.id);
            continue;
          }
        }
        nextHttpMcp.add(local);
        seenMcpIds.add(local.id);
      }
    }

    for (final entry in pulledHttpMcp.entries) {
      if (seenMcpIds.contains(entry.key)) continue;
      final parsed = parseHttpWithLocalSecrets(entry.key, entry.value);
      if (parsed != null) {
        nextHttpMcp.add(parsed);
        seenMcpIds.add(entry.key);
      }
    }

    var nextSemantic = base.semanticSearch;
    if (pulledSemanticSearch != null) {
      nextSemantic = SemanticSearchConfig.fromPublicJson(
        pulledSemanticSearch,
        embeddingApiKey: base.semanticSearch.embeddingApiKey,
        rerankApiKey: base.semanticSearch.rerankApiKey,
      );
    }

    var activeProviderId = base.activeLlmProviderId;
    var imageEditProviderId = base.imageEditProviderId;
    var imageEditModelId = base.imageEditModelId;
    if (pulledSelection != null) {
      final candidateActive = pulledSelection['activeLlmProviderId'] as String?;
      if (candidateActive != null &&
          candidateActive.isNotEmpty &&
          safeProviders.any((p) => p.id == candidateActive)) {
        activeProviderId = candidateActive;
      }
      if (pulledSelection['imageEditProviderId'] is String) {
        imageEditProviderId = pulledSelection['imageEditProviderId'] as String;
      }
      if (pulledSelection['imageEditModelId'] is String) {
        imageEditModelId = pulledSelection['imageEditModelId'] as String;
      }
    }
    if (safeProviders.isNotEmpty &&
        !safeProviders.any((p) => p.id == activeProviderId)) {
      activeProviderId = safeProviders.first.id;
    }

    return base.copyWith(
      llmProviders: safeProviders,
      activeLlmProviderId: activeProviderId,
      imageEditProviderId: imageEditProviderId,
      imageEditModelId: imageEditModelId,
      mcpServers: [...localStdioServers, ...nextHttpMcp],
      semanticSearch: nextSemantic,
    );
  }

  /// 将本地密钥扁平化为逐槽位 Map（供 E2EE 逐键双向合并与冲突检测使用）
  static Map<String, String> extractSecretSlots(AppConfig config) {
    final slots = <String, String>{};
    if (config.novelAiKey.trim().isNotEmpty) {
      slots['novelAiKey'] = config.novelAiKey.trim();
    }
    if (config.anySearchApiKey.trim().isNotEmpty) {
      slots['anySearchApiKey'] = config.anySearchApiKey.trim();
    }
    if (config.semanticSearch.embeddingApiKey.trim().isNotEmpty) {
      slots['semanticEmbeddingApiKey'] =
          config.semanticSearch.embeddingApiKey.trim();
    }
    if (config.semanticSearch.rerankApiKey.trim().isNotEmpty) {
      slots['semanticRerankApiKey'] = config.semanticSearch.rerankApiKey.trim();
    }
    for (final p in config.llmProviders) {
      final key = p.apiKey.trim();
      if (key.isNotEmpty) {
        slots['llm:${p.id}'] = key;
      }
    }
    for (final s in config.mcpServers) {
      if (s.transport != McpTransportType.http) continue;
      for (final h in s.headers.entries) {
        if (isSensitiveHeaderKey(h.key) && h.value.trim().isNotEmpty) {
          slots['mcp:${s.id}:${h.key}'] = h.value;
        }
      }
    }
    return slots;
  }

  /// 将解密后的 E2EE 密钥包扁平化为逐槽位 Map
  static Map<String, String> extractSecretSlotsFromBundle(
    Map<String, dynamic> bundle,
  ) {
    final slots = <String, String>{};
    void putNonEmpty(String slot, Object? raw) {
      final clean = raw?.toString().trim() ?? '';
      if (clean.isNotEmpty) slots[slot] = clean;
    }

    putNonEmpty('novelAiKey', bundle['novelAiKey']);
    putNonEmpty('anySearchApiKey', bundle['anySearchApiKey']);
    putNonEmpty('semanticEmbeddingApiKey', bundle['semanticEmbeddingApiKey']);
    putNonEmpty('semanticRerankApiKey', bundle['semanticRerankApiKey']);

    final rawProviderKeys = bundle['llmProviderApiKeys'];
    if (rawProviderKeys is Map) {
      for (final e in rawProviderKeys.entries) {
        final id = e.key.toString().trim();
        final val = e.value?.toString().trim() ?? '';
        if (id.isNotEmpty && val.isNotEmpty) {
          slots['llm:$id'] = val;
        }
      }
    }
    final rawMcpHeaders = bundle['mcpHttpHeaders'];
    if (rawMcpHeaders is Map) {
      for (final e in rawMcpHeaders.entries) {
        final sid = e.key.toString().trim();
        if (sid.isEmpty || e.value is! Map) continue;
        for (final h in (e.value as Map).entries) {
          final hk = h.key.toString().trim();
          final hv = h.value?.toString().trim() ?? '';
          if (hk.isNotEmpty && hv.isNotEmpty) {
            slots['mcp:$sid:$hk'] = hv;
          }
        }
      }
    }
    return slots;
  }

  /// 将逐槽位密钥 Map 还原为标准 E2EE 密钥包格式（与旧版 100% 兼容）
  static Map<String, dynamic> buildSecretsBundleFromSlots(
    Map<String, String> slots,
  ) {
    final providerKeys = <String, String>{};
    final mcpHeaders = <String, Map<String, String>>{};
    for (final e in slots.entries) {
      final val = e.value.trim();
      if (val.isEmpty) continue;
      if (e.key.startsWith('llm:')) {
        providerKeys[e.key.substring(4)] = val;
      } else if (e.key.startsWith('mcp:')) {
        final rest = e.key.substring(4);
        final sep = rest.indexOf(':');
        if (sep > 0 && sep < rest.length - 1) {
          final sid = rest.substring(0, sep);
          final hk = rest.substring(sep + 1);
          mcpHeaders.putIfAbsent(sid, () => <String, String>{})[hk] = val;
        }
      }
    }
    return {
      'novelAiKey': (slots['novelAiKey'] ?? '').trim(),
      'anySearchApiKey': (slots['anySearchApiKey'] ?? '').trim(),
      'semanticEmbeddingApiKey':
          (slots['semanticEmbeddingApiKey'] ?? '').trim(),
      'semanticRerankApiKey': (slots['semanticRerankApiKey'] ?? '').trim(),
      'llmProviderApiKeys': providerKeys,
      'mcpHttpHeaders': mcpHeaders,
    };
  }

  /// 提取待端到端加密的敏感密钥包（仅在开启 E2EE 时经加密后上传，绝不明文落库）
  static Map<String, dynamic> extractSecretsBundle(AppConfig config) {
    final providerKeys = <String, String>{};
    for (final p in config.llmProviders) {
      if (p.apiKey.trim().isNotEmpty) {
        providerKeys[p.id] = p.apiKey.trim();
      }
    }
    final mcpHeaders = <String, Map<String, String>>{};
    for (final s in config.mcpServers) {
      if (s.transport != McpTransportType.http) continue;
      final sens = <String, String>{};
      for (final h in s.headers.entries) {
        if (isSensitiveHeaderKey(h.key) && h.value.trim().isNotEmpty) {
          sens[h.key] = h.value;
        }
      }
      if (sens.isNotEmpty) mcpHeaders[s.id] = sens;
    }
    return {
      'novelAiKey': config.novelAiKey.trim(),
      'anySearchApiKey': config.anySearchApiKey.trim(),
      'semanticEmbeddingApiKey': config.semanticSearch.embeddingApiKey.trim(),
      'semanticRerankApiKey': config.semanticSearch.rerankApiKey.trim(),
      'llmProviderApiKeys': providerKeys,
      'mcpHttpHeaders': mcpHeaders,
    };
  }

  /// 将解密后的密钥包安全合并进本地配置（非空密钥覆盖，空字符串不擦除本机已有密钥）
  static AppConfig applySecretsBundle(
    AppConfig base,
    Map<String, dynamic> secrets,
  ) {
    String pickNonEmpty(String? incoming, String fallback) {
      final clean = incoming?.trim() ?? '';
      return clean.isNotEmpty ? clean : fallback;
    }

    final rawProviderKeys = secrets['llmProviderApiKeys'];
    final keyMap = rawProviderKeys is Map
        ? {
            for (final e in rawProviderKeys.entries)
              e.key.toString(): e.value?.toString().trim() ?? '',
          }
        : const <String, String>{};

    final nextProviders = [
      for (final p in base.llmProviders)
        p.copyWith(apiKey: pickNonEmpty(keyMap[p.id], p.apiKey)),
    ];

    final rawMcpHeaders = secrets['mcpHttpHeaders'];
    final mcpHeaderMap = <String, Map<String, String>>{};
    if (rawMcpHeaders is Map) {
      for (final e in rawMcpHeaders.entries) {
        if (e.value is Map) {
          mcpHeaderMap[e.key.toString()] = {
            for (final h in (e.value as Map).entries)
              h.key.toString(): h.value?.toString() ?? '',
          };
        }
      }
    }

    final nextMcp = [
      for (final s in base.mcpServers)
        if (s.transport == McpTransportType.http &&
            mcpHeaderMap.containsKey(s.id))
          s.copyWith(headers: {...s.headers, ...mcpHeaderMap[s.id]!})
        else
          s,
    ];

    final nextSemantic = base.semanticSearch.copyWith(
      embeddingApiKey: pickNonEmpty(
        secrets['semanticEmbeddingApiKey'] as String?,
        base.semanticSearch.embeddingApiKey,
      ),
      rerankApiKey: pickNonEmpty(
        secrets['semanticRerankApiKey'] as String?,
        base.semanticSearch.rerankApiKey,
      ),
    );

    return base.copyWith(
      novelAiKey: pickNonEmpty(secrets['novelAiKey'] as String?, base.novelAiKey),
      anySearchApiKey: pickNonEmpty(
        secrets['anySearchApiKey'] as String?,
        base.anySearchApiKey,
      ),
      llmProviders: nextProviders,
      mcpServers: nextMcp,
      semanticSearch: nextSemantic,
    );
  }

  // ------------------------- 4. Agent 预设 / 工具 / 技能包 -------------------------

  static List<AgentPreset> mergeCustomPresets({
    required List<AgentPreset> currentPresets,
    required List<AgentPreset> incomingCustomPresets,
  }) {
    final builtins = currentPresets.where((p) => p.isBuiltin).toList();
    final effectiveBuiltins = builtins.isNotEmpty
        ? builtins
        : List<AgentPreset>.of(BuiltinPresets.all);
    final builtinIds = {for (final b in effectiveBuiltins) b.id};
    final filteredCustom = incomingCustomPresets
        .where((p) => !p.isBuiltin && !builtinIds.contains(p.id))
        .toList();
    return [...effectiveBuiltins, ...filteredCustom];
  }

  static Map<String, dynamic> encodeCustomSkillDoc(
    Skill skill, {
    required Map<String, String> resourceBlobHashes,
  }) {
    final json = Map<String, dynamic>.from(skill.toJson());
    // 托管包 ID 为本机临时目录名，不跨端复用
    json.remove('packageId');
    json['resourceBlobHashes'] = resourceBlobHashes;
    return json;
  }

  static ({Skill skill, Map<String, String> resourceBlobHashes})
  decodeCustomSkillDoc(Map<String, dynamic> payload) {
    final map = Map<String, dynamic>.from(payload);
    final rawHashes = map.remove('resourceBlobHashes');
    final hashes = <String, String>{};
    if (rawHashes is Map) {
      for (final e in rawHashes.entries) {
        final rel = e.key.toString().trim();
        final h = e.value?.toString().trim().toLowerCase() ?? '';
        if (rel.isNotEmpty && h.length == 64) {
          hashes[rel] = h;
        }
      }
    }
    final skill = Skill.fromJson(map).copyWith(isBuiltin: false);
    return (skill: skill, resourceBlobHashes: hashes);
  }

  static CustomAgentTool decodeCustomToolDoc(Map<String, dynamic> payload) =>
      CustomAgentTool.fromJson(payload);

  // ------------------------- 5. 会话历史图片剥离与 gzip 打包 -------------------------

  static String _extractOrOmitBase64Image({
    required String mime,
    required String b64,
    required bool includeImages,
    required String blobPrefix,
    required Map<String, CloudPendingBlob> blobsByHash,
  }) {
    if (!includeImages || b64.isEmpty) {
      return '$sessionOmittedImagePrefix$mime';
    }
    try {
      final bytes = Uint8List.fromList(base64Decode(b64));
      if (bytes.isEmpty) return '$sessionOmittedImagePrefix$mime';
      final hash = sha256Bytes(bytes);
      final ext = switch (mime.toLowerCase()) {
        'image/jpeg' => 'jpg',
        'image/webp' => 'webp',
        'image/gif' => 'gif',
        _ => 'png',
      };
      blobsByHash.putIfAbsent(
        hash,
        () => CloudPendingBlob(
          hash: hash,
          bytes: bytes,
          ext: ext,
          mimeType: mime,
        ),
      );
      return '$blobPrefix$hash/$mime';
    } catch (_) {
      return '$sessionOmittedImagePrefix$mime';
    }
  }

  /// 剥离或提取 JSONL 中的内嵌图片（兼容 Pi JSONL 裸 Base64 `type == "image"` 块与 `data:image/...;base64,...` URI）
  static SessionImageExtractResult processSessionImages(
    String jsonl, {
    required bool includeImages,
  }) {
    final blobsByHash = <String, CloudPendingBlob>{};
    String stage1 = jsonl;

    // 1) 处理 Pi JSONL 中的结构化裸 Base64 图片块: {"type":"image","mimeType":"image/png","data":"<raw b64>"}
    if (jsonl.contains('"image"')) {
      final lines = jsonl.split('\n');
      var changedAnyLine = false;
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!line.contains('"image"')) continue;
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('{')) continue;
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is! Map<String, dynamic>) continue;
          final msg = decoded['message'];
          if (msg is! Map<String, dynamic>) continue;
          final content = msg['content'];
          if (content is! List) continue;
          var lineModified = false;
          for (final part in content) {
            if (part is! Map<String, dynamic>) continue;
            if (part['type'] != 'image') continue;
            final data = part['data'];
            if (data is! String || data.isEmpty) continue;
            if (data.startsWith(sessionBlobPrefix) ||
                data.startsWith(sessionRawBlobPrefix) ||
                data.startsWith(sessionOmittedImagePrefix) ||
                data.startsWith('data:')) {
              continue;
            }
            final mime = (part['mimeType'] as String?)?.trim();
            final effectiveMime = (mime != null && mime.isNotEmpty)
                ? mime
                : 'image/png';
            part['data'] = _extractOrOmitBase64Image(
              mime: effectiveMime,
              b64: data,
              includeImages: includeImages,
              blobPrefix: sessionRawBlobPrefix,
              blobsByHash: blobsByHash,
            );
            lineModified = true;
          }
          if (lineModified) {
            lines[i] = jsonEncode(decoded);
            changedAnyLine = true;
          }
        } catch (_) {
          // 非法 JSON 行保持原样，继续后续处理
        }
      }
      if (changedAnyLine) {
        stage1 = lines.join('\n');
      }
    }

    // 2) 兼容处理文本/JSON 中可能出现的 data:image/...;base64,... URI
    final processed = stage1.replaceAllMapped(_dataImageUriPattern, (match) {
      final mime = match.group(1) ?? 'image/png';
      final b64 = match.group(2) ?? '';
      return _extractOrOmitBase64Image(
        mime: mime,
        b64: b64,
        includeImages: includeImages,
        blobPrefix: sessionBlobPrefix,
        blobsByHash: blobsByHash,
      );
    });
    return SessionImageExtractResult(
      jsonl: processed,
      blobs: blobsByHash.values.toList(growable: false),
    );
  }

  /// 提取处理后会话 JSONL 中引用的所有去重图片 Blob 哈希
  static List<String> extractSessionBlobHashes(String jsonl) {
    final hashes = <String>{};
    for (final m in _cloudBlobRefPattern.allMatches(jsonl)) {
      final h = m.group(2);
      if (h != null && h.length == 64) hashes.add(h);
    }
    return hashes.toList(growable: false);
  }

  /// 将会话 JSONL 中的 `cloud_blob://` / `cloud_blob_raw://` 还原为对应 data URI 或裸 Base64
  static String restoreSessionImages(
    String jsonl,
    Map<String, Uint8List> blobMap,
  ) {
    return jsonl.replaceAllMapped(_cloudBlobRefPattern, (match) {
      final isRaw = match.group(1) == '_raw';
      final hash = match.group(2) ?? '';
      final mime = match.group(3) ?? 'image/png';
      final bytes = blobMap[hash];
      if (bytes == null || bytes.isEmpty) {
        return '$sessionOmittedImagePrefix$mime';
      }
      final b64 = base64Encode(bytes);
      return isRaw ? b64 : 'data:$mime;base64,$b64';
    });
  }

  static Uint8List gzipJson(Map<String, dynamic> json) {
    final raw = utf8.encode(jsonEncode(json));
    return Uint8List.fromList(gzip.encode(raw));
  }

  static Map<String, dynamic>? gunzipJson(Uint8List bytes) {
    try {
      final raw = gzip.decode(bytes);
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  // ------------------------- 6. 人类可读字段级 Diff 构造器 -------------------------

  static String _clipText(String? raw, {int maxChars = 140}) {
    if (raw == null) return '(无)';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '(空)';
    final singleLine = trimmed.replaceAll(RegExp(r'\s+'), ' ');
    if (singleLine.length <= maxChars) return singleLine;
    return '${singleLine.substring(0, maxChars)}… (${trimmed.length} 字)';
  }

  static String _formatListSummary(Object? raw) {
    if (raw is! List || raw.isEmpty) return '(空)';
    final items = raw.map((e) => e.toString()).toList(growable: false);
    if (items.length <= 5) return items.join(', ');
    return '${items.take(5).join(', ')} … 共 ${items.length} 项';
  }

  static String _formatModelsSummary(Object? raw) {
    if (raw is! List || raw.isEmpty) return '(0 个模型)';
    final names = <String>[];
    for (final item in raw) {
      if (item is Map) {
        final id = (item['id'] as String?)?.trim() ?? '';
        if (id.isNotEmpty) names.add(id);
      }
    }
    if (names.isEmpty) return '${raw.length} 个模型';
    if (names.length <= 4) return '${names.length} 个 (${names.join(', ')})';
    return '${names.length} 个 (${names.take(4).join(', ')} …)';
  }

  static List<CloudSyncFieldDiff> diffLlmProvider(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, String key, [String Function(Object?)? fmt]) {
      final lv = local?[key];
      final rv = remote?[key];
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) return;
      diffs.add(
        CloudSyncFieldDiff(
          field: label,
          localValue: local == null
              ? null
              : (fmt != null ? fmt(lv) : _clipText(lv?.toString())),
          remoteValue: remote == null
              ? null
              : (fmt != null ? fmt(rv) : _clipText(rv?.toString())),
        ),
      );
    }

    cmp('名称', 'name');
    cmp('接口地址', 'baseUrl');
    cmp('协议', 'protocol');
    cmp('当前模型', 'activeModelId');
    cmp('模型列表', 'models', _formatModelsSummary);
    cmp('思考格式', 'thinkingParamFormat');
    cmp('提示词工具调用', 'promptToolUse');
    cmp('流式输出', 'streaming');
    cmp('默认缓存策略', 'defaultCacheConfig', (v) => _clipText(jsonEncode(v)));
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffHttpMcp(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, String key, [String Function(Object?)? fmt]) {
      final lv = local?[key];
      final rv = remote?[key];
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) return;
      diffs.add(
        CloudSyncFieldDiff(
          field: label,
          localValue: local == null
              ? null
              : (fmt != null ? fmt(lv) : _clipText(lv?.toString())),
          remoteValue: remote == null
              ? null
              : (fmt != null ? fmt(rv) : _clipText(rv?.toString())),
        ),
      );
    }

    cmp('名称', 'name');
    cmp('地址', 'url');
    cmp('启用状态', 'enabled');
    cmp('请求头', 'headers', (v) => _clipText(jsonEncode(v)));
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffAgentPreset(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, String key, [String Function(Object?)? fmt]) {
      final lv = local?[key];
      final rv = remote?[key];
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) return;
      diffs.add(
        CloudSyncFieldDiff(
          field: label,
          localValue: local == null
              ? null
              : (fmt != null ? fmt(lv) : _clipText(lv?.toString())),
          remoteValue: remote == null
              ? null
              : (fmt != null ? fmt(rv) : _clipText(rv?.toString())),
        ),
      );
    }

    cmp('预设名称', 'name');
    cmp('简介', 'description');
    cmp('系统提示词', 'systemPrompt', (v) => _clipText(v?.toString(), maxChars: 180));
    cmp('可用技能', 'enabledSkillIds', _formatListSummary);
    cmp('常驻技能', 'pinnedSkillIds', _formatListSummary);
    cmp('开放工具', 'enabledToolNames', _formatListSummary);
    cmp('可改参数', 'allowedModifiableParams', _formatListSummary);
    cmp('允许 MCP 工具', 'allowMcpTools');
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffCustomTool(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    for (final pair in const [
      ('显示名', 'label'),
      ('描述', 'description'),
      ('输出模板', 'outputTemplate'),
      ('参数定义', 'parameters'),
    ]) {
      final lv = local?[pair.$2];
      final rv = remote?[pair.$2];
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) continue;
      diffs.add(
        CloudSyncFieldDiff(
          field: pair.$1,
          localValue: local == null ? null : _clipText(lv is String ? lv : jsonEncode(lv)),
          remoteValue: remote == null ? null : _clipText(rv is String ? rv : jsonEncode(rv)),
        ),
      );
    }
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffCustomSkill(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    for (final pair in const [
      ('技能名称', 'name'),
      ('描述', 'description'),
      ('指令正文', 'systemPrompt'),
      ('包内资源', 'resourceBlobHashes'),
    ]) {
      final lv = local?[pair.$2];
      final rv = remote?[pair.$2];
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) continue;
      diffs.add(
        CloudSyncFieldDiff(
          field: pair.$1,
          localValue: local == null
              ? null
              : (lv is Map
                    ? '${lv.length} 个资源文件'
                    : _clipText(lv?.toString(), maxChars: 160)),
          remoteValue: remote == null
              ? null
              : (rv is Map
                    ? '${rv.length} 个资源文件'
                    : _clipText(rv?.toString(), maxChars: 160)),
        ),
      );
    }
    return diffs;
  }

  static const Map<String, String> _prefLabels = {
    'defaultModel': '默认模型',
    'defaultSampler': '默认采样器',
    'defaultNoiseSchedule': '默认噪声调度',
    'defaultResolution': '默认分辨率',
    'customWidth': '自定义宽度',
    'customHeight': '自定义高度',
    'defaultSteps': '默认步数',
    'defaultScale': '默认 CFG',
    'defaultCfgRescale': '默认 CFG Rescale',
    'opusFreeMode': 'Opus 免点保护',
    'themeMode': '主题模式',
    'accentMode': '强调色模式',
    'accentVariant': '强调色方案',
    'accentSeedColor': '手动强调色',
    'backgroundMode': '背景色模式',
    'localePreference': '界面语言',
    'prefixPrompt': '固定前缀提示词',
    'suffixPrompt': '固定后缀提示词',
    'negativePrompt': '默认负向提示词',
    'imageSaveTemplate': '保存路径模板',
    'stripMetadata': '导出剥离元数据',
    'enableWatermark': '启用水印',
    'keepOriginalImage': '保留原图副本',
    'watermarkConfig': '水印配置',
    'agentMaxTurns': 'Agent 最大轮次',
    'agentCompactionEnabled': '自动上下文压缩',
    'agentBackgroundCompaction': '后台上下文压缩',
    'agentPersistentImages': '图片持久发送',
    'activePresetId': '当前激活预设',
  };

  static List<CloudSyncFieldDiff> diffGenericMap(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote, {
    Map<String, String> labels = const {},
  }) {
    final keys = <String>{
      if (local != null) ...local.keys,
      if (remote != null) ...remote.keys,
    }.toList()..sort();
    final diffs = <CloudSyncFieldDiff>[];
    for (final k in keys) {
      final lv = local?[k];
      final rv = remote?[k];
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) continue;
      String fmt(Object? v) {
        if (v == null) return '(空)';
        if (v is String) return _clipText(v);
        if (v is List) return _formatListSummary(v);
        if (v is Map) return _clipText(jsonEncode(v));
        return v.toString();
      }

      diffs.add(
        CloudSyncFieldDiff(
          field: labels[k] ?? k,
          localValue: local == null ? null : fmt(lv),
          remoteValue: remote == null ? null : fmt(rv),
        ),
      );
    }
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffPreferences(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => diffGenericMap(local, remote, labels: _prefLabels);

  static List<CloudSyncFieldDiff> diffProviderSelection(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => diffGenericMap(
    local,
    remote,
    labels: const {
      'activeLlmProviderId': '当前 LLM 供应商',
      'imageEditProviderId': 'AI 整图编辑供应商',
      'imageEditModelId': 'AI 整图编辑模型',
    },
  );

  static List<CloudSyncFieldDiff> diffPromptEntry(
    RemotePromptEntryRecord? local,
    RemotePromptEntryRecord? remote,
  ) {
    final diffs = <CloudSyncFieldDiff>[];
    void cmp(String label, Object? lv, Object? rv, [String Function(Object?)? fmt]) {
      if (stableJsonDigest(lv) == stableJsonDigest(rv)) return;
      diffs.add(
        CloudSyncFieldDiff(
          field: label,
          localValue: local == null
              ? null
              : (fmt != null ? fmt(lv) : _clipText(lv?.toString())),
          remoteValue: remote == null
              ? null
              : (fmt != null ? fmt(rv) : _clipText(rv?.toString())),
        ),
      );
    }

    cmp('标题', local?.title, remote?.title);
    cmp('分类', local?.category, remote?.category);
    cmp('系列', local?.series, remote?.series);
    cmp('正向词', local?.prompt, remote?.prompt, (v) => _clipText(v?.toString(), maxChars: 160));
    cmp('负向词', local?.negativePrompt, remote?.negativePrompt);
    cmp('前缀词', local?.prefixPrompt, remote?.prefixPrompt);
    cmp('后缀词', local?.suffixPrompt, remote?.suffixPrompt);
    cmp('标签', local?.tags, remote?.tags, _formatListSummary);
    cmp('收藏', local?.isFavorite, remote?.isFavorite);
    cmp(
      '预览图',
      local?.previewHash,
      remote?.previewHash,
      (v) => v == null ? '(无)' : '已设置 (${v.toString().substring(0, 8)})',
    );
    cmp(
      '角色数',
      local?.characterPrompts.length,
      remote?.characterPrompts.length,
    );
    cmp(
      '精准参考数',
      local?.preciseReferences.length,
      remote?.preciseReferences.length,
    );
    cmp(
      'Vibe 参考数',
      local?.vibeReferences.length,
      remote?.vibeReferences.length,
    );
    return diffs;
  }

  static List<CloudSyncFieldDiff> diffInboxItem(
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) => diffGenericMap(
    local,
    remote,
    labels: const {
      'prompt': '提示词',
      'negativePrompt': '负向词',
      'note': '备注',
      'imageHash': '预览图哈希',
      'characterPrompts': '角色列表',
    },
  );
}
