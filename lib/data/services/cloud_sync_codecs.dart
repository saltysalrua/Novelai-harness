import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../../core/harness/mcp/mcp_models.dart';
import '../../core/harness/presets/agent_preset.dart';
import '../../core/harness/skills/skills.dart';
import '../../core/harness/tools/agent_tool.dart';
import '../models/app_config.dart';
import '../models/novelai_models.dart';
import '../models/prompt_library_models.dart';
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

  /// 应用云端脱敏档案：自动保留本机已填写的 API Key、敏感 Header 与桌面端 stdio MCP
  static AppConfig applyRedactedProviderProfiles(
    AppConfig base,
    Map<String, dynamic> payload,
  ) {
    final localKeysByProviderId = <String, String>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty) p.id: p.apiKey,
    };

    var nextProviders = base.llmProviders;
    final rawProviders = payload['llmProviders'];
    if (rawProviders is List && rawProviders.isNotEmpty) {
      final parsed = <LlmProviderConfig>[];
      for (final item in rawProviders) {
        if (item is! Map) continue;
        try {
          final map = Map<String, dynamic>.from(item);
          final id = (map['id'] as String?)?.trim() ?? '';
          map['apiKey'] = localKeysByProviderId[id] ?? '';
          parsed.add(LlmProviderConfig.fromJson(map));
        } catch (_) {}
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
          parsedHttp.add(server.copyWith(headers: mergedHeaders));
        } catch (_) {}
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

    return base.copyWith(
      llmProviders: nextProviders,
      activeLlmProviderId:
          payload['activeLlmProviderId'] as String? ?? base.activeLlmProviderId,
      imageEditProviderId:
          payload['imageEditProviderId'] as String? ?? base.imageEditProviderId,
      imageEditModelId:
          payload['imageEditModelId'] as String? ?? base.imageEditModelId,
      mcpServers: nextMcp,
      semanticSearch: nextSemantic,
    );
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
}
