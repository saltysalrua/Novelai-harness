part of '../cloud_sync_codecs.dart';

/// 供应商/MCP/语义搜索档案脱敏、合并与 E2EE 密钥槽位编解码
abstract final class _CloudSyncProviderCodecs {
  // ------------------------- 3. LLM / HTTP MCP / 语义检索档案与密钥 -------------------------

  static bool isSensitiveHeaderKey(String key) =>
      CloudSyncCodecs._sensitiveHeaderKeyPattern.hasMatch(key.trim());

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
      if (config.novelAiKeys.isNotEmpty) ...{
        'novelAiKeys': [for (final k in config.novelAiKeys) k.toJson()],
        'activeNovelAiKeyId': config.effectiveActiveNovelAiKeyId,
      },
      'httpMcpServers': redactedHttpMcp,
      'semanticSearch': config.semanticSearch.toPublicJson(),
    };
  }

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
      if (config.novelAiKeys.isNotEmpty) ...{
        'novelAiKeys': [for (final k in config.novelAiKeys) k.toJson()],
        'activeNovelAiKeyId': config.effectiveActiveNovelAiKeyId,
      },
    };
  }

  /// 判断供应商是否与出厂默认模板完全一致（忽略 apiKey），避免新设备首次同步误报无意义冲突
  static bool isFactoryDefaultLlmProvider(LlmProviderConfig provider) {
    for (final def in LlmProviderConfig.defaultProviders) {
      if (def.id != provider.id) continue;
      return CloudSyncCodecs.stableJsonDigest(
            extractRedactedLlmProvider(def),
          ) ==
          CloudSyncCodecs.stableJsonDigest(
            extractRedactedLlmProvider(provider),
          );
    }
    return false;
  }

  static final String _factoryDefaultPreferencesDigest =
      CloudSyncCodecs.stableJsonDigest(
        CloudSyncCodecs.extractSyncablePreferences(const AppConfig()),
      );

  /// 判断通用偏好是否与出厂默认值完全一致
  static bool isFactoryDefaultPreferences(Map<String, dynamic> payload) =>
      CloudSyncCodecs.stableJsonDigest(payload) ==
      _factoryDefaultPreferencesDigest;

  /// 判断是否为新版细粒度 provider_profiles 文档键
  static bool isGranularProviderDocKey(String docKey) =>
      docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix) ||
      docKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix) ||
      docKey == CloudSyncCodecs.semanticSearchDocKey ||
      docKey == CloudSyncCodecs.providerSelectionDocKey;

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
        out['${CloudSyncCodecs.llmProviderDocPrefix}$id'] =
            CloudSyncDocumentRecord(
              docKey: '${CloudSyncCodecs.llmProviderDocPrefix}$id',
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
        out['${CloudSyncCodecs.mcpHttpDocPrefix}$id'] = CloudSyncDocumentRecord(
          docKey: '${CloudSyncCodecs.mcpHttpDocPrefix}$id',
          payload: map,
          updatedAt: legacyDoc.updatedAt,
          revision: legacyDoc.revision,
        );
      }
    }
    final rawSemantic = payload['semanticSearch'];
    if (rawSemantic is Map) {
      out[CloudSyncCodecs.semanticSearchDocKey] = CloudSyncDocumentRecord(
        docKey: CloudSyncCodecs.semanticSearchDocKey,
        payload: Map<String, dynamic>.from(rawSemantic),
        updatedAt: legacyDoc.updatedAt,
        revision: legacyDoc.revision,
      );
    }
    if (payload.containsKey('activeLlmProviderId') ||
        payload.containsKey('imageEditProviderId') ||
        payload.containsKey('imageEditModelId') ||
        payload.containsKey('novelAiKeys') ||
        payload.containsKey('activeNovelAiKeyId')) {
      out[CloudSyncCodecs.providerSelectionDocKey] = CloudSyncDocumentRecord(
        docKey: CloudSyncCodecs.providerSelectionDocKey,
        payload: {
          'activeLlmProviderId':
              (payload['activeLlmProviderId'] as String?) ?? '',
          'imageEditProviderId':
              (payload['imageEditProviderId'] as String?) ?? '',
          'imageEditModelId': (payload['imageEditModelId'] as String?) ?? '',
          if (payload['novelAiKeys'] is List)
            'novelAiKeys': payload['novelAiKeys'],
          if (payload['activeNovelAiKeyId'] is String)
            'activeNovelAiKeyId': payload['activeNovelAiKeyId'],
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
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'CloudSyncProviderCodecs',
            operation: 'decodePulledLlmProvider',
            error: error,
            stackTrace: stackTrace,
          );
        }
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
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'CloudSyncProviderCodecs',
            operation: 'decodePulledHttpMcpServer',
            error: error,
            stackTrace: stackTrace,
          );
        }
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

    final naiMerge = _mergeRedactedNovelAiKeys(
      base,
      payload,
      replaceAll: !keepUnmatchedLocalProviders,
    );

    return base.copyWith(
      novelAiKeys: naiMerge.profiles,
      activeNovelAiKeyId: naiMerge.activeId,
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

  /// 合并云端脱敏 NovelAI 多 Key 元数据，始终保留本机已填写的对应密钥。
  static ({List<NovelAiApiKeyProfile>? profiles, String? activeId})
  _mergeRedactedNovelAiKeys(
    AppConfig base,
    Map<String, dynamic>? selectionPayload, {
    required bool replaceAll,
  }) {
    final rawList = selectionPayload?['novelAiKeys'];
    if (rawList is! List || rawList.isEmpty) {
      return (profiles: null, activeId: null);
    }
    final localKeysById = <String, String>{
      for (final k in base.effectiveNovelAiKeys)
        if (k.apiKey.trim().isNotEmpty) k.id: k.apiKey.trim(),
    };
    final merged = <NovelAiApiKeyProfile>[];
    final seenIds = <String>{};
    for (final item in rawList) {
      if (item is! Map) continue;
      final parsed = NovelAiApiKeyProfile.fromJson(
        Map<String, dynamic>.from(item),
      );
      if (!seenIds.add(parsed.id)) continue;
      merged.add(parsed.copyWith(apiKey: localKeysById[parsed.id] ?? ''));
    }
    if (!replaceAll) {
      for (final local in base.novelAiKeys) {
        if (seenIds.add(local.id)) {
          merged.add(local);
        }
      }
    }
    if (merged.isEmpty) {
      return (profiles: null, activeId: null);
    }
    final requestedActive =
        (selectionPayload?['activeNovelAiKeyId'] as String?)?.trim() ?? '';
    final resolvedActive =
        requestedActive.isNotEmpty && merged.any((k) => k.id == requestedActive)
        ? requestedActive
        : (merged.any((k) => k.id == base.effectiveActiveNovelAiKeyId)
              ? base.effectiveActiveNovelAiKeyId
              : merged.first.id);
    return (profiles: merged, activeId: resolvedActive);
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
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'CloudSyncProviderCodecs',
              operation: 'mergeExistingLlmProvider',
              error: error,
              stackTrace: stackTrace,
            );
          }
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
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncProviderCodecs',
          operation: 'mergeNewLlmProvider',
          error: error,
          stackTrace: stackTrace,
        );
      }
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

    final naiMerge = _mergeRedactedNovelAiKeys(
      base,
      pulledSelection,
      replaceAll: replaceAll,
    );

    return base.copyWith(
      novelAiKeys: naiMerge.profiles,
      activeNovelAiKeyId: naiMerge.activeId,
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
    if (config.novelAiKeys.isEmpty) {
      if (config.novelAiKey.trim().isNotEmpty) {
        slots['novelAiKey'] = config.novelAiKey.trim();
      }
    } else {
      for (final k in config.novelAiKeys) {
        final key = k.apiKey.trim();
        if (key.isEmpty) continue;
        if (k.id == NovelAiApiKeyProfile.defaultId) {
          slots['novelAiKey'] = key;
        } else {
          slots['nai:${k.id}'] = key;
        }
      }
    }
    if (config.anySearchApiKey.trim().isNotEmpty) {
      slots['anySearchApiKey'] = config.anySearchApiKey.trim();
    }
    if (config.semanticSearch.embeddingApiKey.trim().isNotEmpty) {
      slots['semanticEmbeddingApiKey'] = config.semanticSearch.embeddingApiKey
          .trim();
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
    final rawNaiKeys = bundle['novelAiApiKeys'];
    if (rawNaiKeys is Map) {
      for (final e in rawNaiKeys.entries) {
        final id = e.key.toString().trim();
        final val = e.value?.toString().trim() ?? '';
        if (id.isEmpty || val.isEmpty) continue;
        if (id == NovelAiApiKeyProfile.defaultId) {
          slots.putIfAbsent('novelAiKey', () => val);
        } else {
          slots['nai:$id'] = val;
        }
      }
    }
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
    final extraNaiKeys = <String, String>{};
    final providerKeys = <String, String>{};
    final mcpHeaders = <String, Map<String, String>>{};
    for (final e in slots.entries) {
      final val = e.value.trim();
      if (val.isEmpty) continue;
      if (e.key.startsWith('nai:')) {
        extraNaiKeys[e.key.substring(4)] = val;
      } else if (e.key.startsWith('llm:')) {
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
      if (extraNaiKeys.isNotEmpty) 'novelAiApiKeys': extraNaiKeys,
      'anySearchApiKey': (slots['anySearchApiKey'] ?? '').trim(),
      'semanticEmbeddingApiKey': (slots['semanticEmbeddingApiKey'] ?? '')
          .trim(),
      'semanticRerankApiKey': (slots['semanticRerankApiKey'] ?? '').trim(),
      'llmProviderApiKeys': providerKeys,
      'mcpHttpHeaders': mcpHeaders,
    };
  }

  /// 提取待端到端加密的敏感密钥包（仅在开启 E2EE 时经加密后上传，绝不明文落库）
  static Map<String, dynamic> extractSecretsBundle(AppConfig config) =>
      buildSecretsBundleFromSlots(extractSecretSlots(config));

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

    final rawExtraNaiKeys = secrets['novelAiApiKeys'];
    final extraNaiKeyMap = rawExtraNaiKeys is Map
        ? {
            for (final e in rawExtraNaiKeys.entries)
              if (e.key.toString().trim().isNotEmpty &&
                  (e.value?.toString().trim().isNotEmpty ?? false))
                e.key.toString().trim(): e.value.toString().trim(),
          }
        : const <String, String>{};
    final incomingDefaultNaiKey = (secrets['novelAiKey'] as String?)?.trim();

    if (base.novelAiKeys.isNotEmpty || extraNaiKeyMap.isNotEmpty) {
      final sourceProfiles = base.novelAiKeys.isNotEmpty
          ? base.novelAiKeys
          : base.effectiveNovelAiKeys;
      final updatedProfiles = <NovelAiApiKeyProfile>[];
      final seenIds = <String>{};
      for (final p in sourceProfiles) {
        seenIds.add(p.id);
        final incoming = p.id == NovelAiApiKeyProfile.defaultId
            ? incomingDefaultNaiKey
            : extraNaiKeyMap[p.id];
        updatedProfiles.add(
          p.copyWith(apiKey: pickNonEmpty(incoming, p.apiKey)),
        );
      }
      if ((incomingDefaultNaiKey?.isNotEmpty ?? false) &&
          seenIds.add(NovelAiApiKeyProfile.defaultId)) {
        updatedProfiles.insert(
          0,
          NovelAiApiKeyProfile(
            id: NovelAiApiKeyProfile.defaultId,
            apiKey: incomingDefaultNaiKey!,
          ),
        );
      }
      for (final e in extraNaiKeyMap.entries) {
        if (seenIds.add(e.key)) {
          updatedProfiles.add(NovelAiApiKeyProfile(id: e.key, apiKey: e.value));
        }
      }
      return base.copyWith(
        novelAiKeys: updatedProfiles,
        activeNovelAiKeyId: base.effectiveActiveNovelAiKeyId.isNotEmpty
            ? base.effectiveActiveNovelAiKeyId
            : (updatedProfiles.isNotEmpty ? updatedProfiles.first.id : ''),
        anySearchApiKey: pickNonEmpty(
          secrets['anySearchApiKey'] as String?,
          base.anySearchApiKey,
        ),
        llmProviders: nextProviders,
        mcpServers: nextMcp,
        semanticSearch: nextSemantic,
      );
    }

    return base.copyWith(
      novelAiKey: pickNonEmpty(incomingDefaultNaiKey, base.novelAiKey),
      anySearchApiKey: pickNonEmpty(
        secrets['anySearchApiKey'] as String?,
        base.anySearchApiKey,
      ),
      llmProviders: nextProviders,
      mcpServers: nextMcp,
      semanticSearch: nextSemantic,
    );
  }
}
