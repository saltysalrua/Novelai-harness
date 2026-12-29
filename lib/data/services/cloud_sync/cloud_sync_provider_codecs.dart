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

  /// 提取规范化 HTTP(S) 端点源 `(scheme, host, effectivePort)`；无效或非 HTTP(S) URL 返回 null。
  static String? normalizeEndpointOrigin(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    var host = uri.host.trim().toLowerCase();
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        host.contains('..')) {
      return null;
    }
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    if (port <= 0 || port > 65535) return null;
    final formattedHost = host.contains(':') ? '[$host]' : host;
    return '$scheme://$formattedHost:$port';
  }

  /// 判断两个端点 URL 是否属于同一个规范化 HTTP(S) 源（scheme、host、有效端口均一致）。
  static bool hasSameEndpointOrigin(String? a, String? b) {
    final originA = normalizeEndpointOrigin(a);
    final originB = normalizeEndpointOrigin(b);
    return originA != null && originA == originB;
  }

  /// 判断同 ID 更新时是否允许保留本机凭据：双方均为空 URL（未配置端点）或属于同一规范化 HTTP(S) 源。
  static bool _canPreserveSecretForEndpoint(
    String? localUrl,
    String? pulledUrl,
  ) {
    if ((localUrl?.trim() ?? '').isEmpty && (pulledUrl?.trim() ?? '').isEmpty) {
      return true;
    }
    return hasSameEndpointOrigin(localUrl, pulledUrl);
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

  static String _resolveOriginBoundLlmApiKey({
    required String id,
    required String name,
    required String pulledBaseUrl,
    required String pulledProtocolId,
    required Map<String, LlmProviderConfig> localById,
    required Map<String, LlmProviderConfig> localBySig,
    List<String>? originMismatchWarnings,
  }) {
    final byId = localById[id];
    if (byId != null) {
      if (byId.apiKey.trim().isEmpty) return '';
      if (_canPreserveSecretForEndpoint(byId.baseUrl, pulledBaseUrl)) {
        return byId.apiKey;
      }
      originMismatchWarnings?.add(
        'LLM 供应商「${name.isNotEmpty ? name : id}」端点源已变更，出于安全保护已清除本机 API Key，请核对地址后重新填写',
      );
      return '';
    }
    final sig = providerEndpointSignature(pulledBaseUrl, pulledProtocolId);
    final bySig = localBySig[sig];
    if (bySig != null &&
        bySig.apiKey.trim().isNotEmpty &&
        hasSameEndpointOrigin(bySig.baseUrl, pulledBaseUrl)) {
      return bySig.apiKey;
    }
    return '';
  }

  static McpServerConfig _mergeHttpMcpWithOriginBoundSecrets({
    required McpServerConfig pulledServer,
    required McpServerConfig? localServer,
    List<String>? originMismatchWarnings,
  }) {
    final safePulledHeaders = <String, String>{
      for (final h in pulledServer.headers.entries)
        if (!isSensitiveHeaderKey(h.key)) h.key: h.value,
    };
    if (localServer == null) {
      return pulledServer.copyWith(headers: safePulledHeaders);
    }
    final localSensitive = <String, String>{
      for (final h in localServer.headers.entries)
        if (isSensitiveHeaderKey(h.key) && h.value.trim().isNotEmpty)
          h.key: h.value,
    };
    if (localSensitive.isEmpty) {
      return pulledServer.copyWith(headers: safePulledHeaders);
    }
    if (_canPreserveSecretForEndpoint(localServer.url, pulledServer.url)) {
      return pulledServer.copyWith(
        headers: {...safePulledHeaders, ...localSensitive},
      );
    }
    final label = pulledServer.name.trim().isNotEmpty
        ? pulledServer.name.trim()
        : pulledServer.id;
    originMismatchWarnings?.add(
      'HTTP MCP 服务「$label」端点源已变更，出于安全保护已清除敏感认证头并暂停自动连接，请核对地址后重新配置',
    );
    return pulledServer.copyWith(headers: safePulledHeaders, enabled: false);
  }

  static SemanticSearchConfig _mergeSemanticSearchWithOriginBoundSecrets({
    required SemanticSearchConfig local,
    required Map<String, dynamic> pulledPublicJson,
    List<String>? originMismatchWarnings,
  }) {
    final parsed = SemanticSearchConfig.fromPublicJson(pulledPublicJson);
    var embeddingKey = '';
    if (local.embeddingApiKey.trim().isNotEmpty) {
      if (_canPreserveSecretForEndpoint(
        local.embeddingBaseUrl,
        parsed.embeddingBaseUrl,
      )) {
        embeddingKey = local.embeddingApiKey;
      } else {
        originMismatchWarnings?.add(
          '语义检索 Embedding 端点源已变更，出于安全保护已清除本机 Embedding API Key，请核对地址后重新填写',
        );
      }
    }
    var rerankKey = '';
    if (local.rerankApiKey.trim().isNotEmpty) {
      if (_canPreserveSecretForEndpoint(
        local.rerankBaseUrl,
        parsed.rerankBaseUrl,
      )) {
        rerankKey = local.rerankApiKey;
      } else {
        originMismatchWarnings?.add(
          '语义重排 Rerank 端点源已变更，出于安全保护已清除本机 Rerank API Key，请核对地址后重新填写',
        );
      }
    }
    return parsed.copyWith(
      embeddingApiKey: embeddingKey,
      rerankApiKey: rerankKey,
    );
  }

  /// 应用云端脱敏档案：仅在端点源一致时保留本机已填写的 API Key、敏感 Header 与桌面端 stdio MCP
  static AppConfig applyRedactedProviderProfiles(
    AppConfig base,
    Map<String, dynamic> payload, {
    bool keepUnmatchedLocalProviders = false,
    List<String>? originMismatchWarnings,
  }) {
    final localProviderById = <String, LlmProviderConfig>{
      for (final p in base.llmProviders) p.id: p,
    };
    final localProviderBySig = <String, LlmProviderConfig>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty)
          providerEndpointSignature(p.baseUrl, p.protocol.id): p,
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
          final name = (map['name'] as String?)?.trim() ?? '';
          final pulledBaseUrl =
              (map['baseUrl'] as String?) ??
              LlmProviderConfig.defaultDeepSeekProvider.baseUrl;
          final pulledProtocol = (map['protocol'] as String?) ?? 'openai';
          map['apiKey'] = _resolveOriginBoundLlmApiKey(
            id: id,
            name: name,
            pulledBaseUrl: pulledBaseUrl,
            pulledProtocolId: pulledProtocol,
            localById: localProviderById,
            localBySig: localProviderBySig,
            originMismatchWarnings: originMismatchWarnings,
          );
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

    final localHttpMcpById = <String, McpServerConfig>{
      for (final s in base.mcpServers)
        if (s.transport == McpTransportType.http) s.id: s,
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
          if (seenMcpIds.add(server.id)) {
            parsedHttp.add(
              _mergeHttpMcpWithOriginBoundSecrets(
                pulledServer: server,
                localServer: localHttpMcpById[server.id],
                originMismatchWarnings: originMismatchWarnings,
              ),
            );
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
      nextSemantic = _mergeSemanticSearchWithOriginBoundSecrets(
        local: base.semanticSearch,
        pulledPublicJson: Map<String, dynamic>.from(rawSemantic),
        originMismatchWarnings: originMismatchWarnings,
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

  /// 按单文档细粒度合并供应商/MCP/语义搜索/选中项（同源保留本机凭据，跨源变更自动清除凭据并告警）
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
  }) {
    final localProviderById = <String, LlmProviderConfig>{
      for (final p in base.llmProviders) p.id: p,
    };
    final localProviderBySig = <String, LlmProviderConfig>{
      for (final p in base.llmProviders)
        if (p.apiKey.trim().isNotEmpty)
          providerEndpointSignature(p.baseUrl, p.protocol.id): p,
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
            map['apiKey'] = _resolveOriginBoundLlmApiKey(
              id: local.id,
              name: (map['name'] as String?)?.trim() ?? local.name,
              pulledBaseUrl:
                  (map['baseUrl'] as String?) ??
                  LlmProviderConfig.defaultDeepSeekProvider.baseUrl,
              pulledProtocolId: (map['protocol'] as String?) ?? 'openai',
              localById: localProviderById,
              localBySig: localProviderBySig,
              originMismatchWarnings: originMismatchWarnings,
            );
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
        map['apiKey'] = _resolveOriginBoundLlmApiKey(
          id: entry.key,
          name: (map['name'] as String?)?.trim() ?? '',
          pulledBaseUrl:
              (map['baseUrl'] as String?) ??
              LlmProviderConfig.defaultDeepSeekProvider.baseUrl,
          pulledProtocolId: (map['protocol'] as String?) ?? 'openai',
          localById: localProviderById,
          localBySig: localProviderBySig,
          originMismatchWarnings: originMismatchWarnings,
        );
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

    final localHttpMcpById = <String, McpServerConfig>{
      for (final s in base.mcpServers)
        if (s.transport == McpTransportType.http) s.id: s,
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
        return _mergeHttpMcpWithOriginBoundSecrets(
          pulledServer: server,
          localServer: localHttpMcpById[id],
          originMismatchWarnings: originMismatchWarnings,
        );
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncProviderCodecs',
          operation: 'parseHttpWithLocalSecrets',
          error: error,
          stackTrace: stackTrace,
        );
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
      nextSemantic = _mergeSemanticSearchWithOriginBoundSecrets(
        local: base.semanticSearch,
        pulledPublicJson: pulledSemanticSearch,
        originMismatchWarnings: originMismatchWarnings,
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

  /// 提取各本地密钥槽位绑定的规范化端点源（供 E2EE 密钥包防重绑定校验）
  static Map<String, String> extractSecretSlotOrigins(AppConfig config) {
    final origins = <String, String>{};
    final embedOrigin = normalizeEndpointOrigin(
      config.semanticSearch.embeddingBaseUrl,
    );
    if (config.semanticSearch.embeddingApiKey.trim().isNotEmpty &&
        embedOrigin != null) {
      origins['semanticEmbeddingApiKey'] = embedOrigin;
    }
    final rerankOrigin = normalizeEndpointOrigin(
      config.semanticSearch.rerankBaseUrl,
    );
    if (config.semanticSearch.rerankApiKey.trim().isNotEmpty &&
        rerankOrigin != null) {
      origins['semanticRerankApiKey'] = rerankOrigin;
    }
    for (final p in config.llmProviders) {
      if (p.apiKey.trim().isEmpty) continue;
      final origin = normalizeEndpointOrigin(p.baseUrl);
      if (origin != null) {
        origins['llm:${p.id}'] = origin;
      }
    }
    for (final s in config.mcpServers) {
      if (s.transport != McpTransportType.http) continue;
      final origin = normalizeEndpointOrigin(s.url);
      if (origin == null) continue;
      for (final h in s.headers.entries) {
        if (isSensitiveHeaderKey(h.key) && h.value.trim().isNotEmpty) {
          origins['mcp:${s.id}:${h.key}'] = origin;
        }
      }
    }
    return origins;
  }

  /// 从解密后的 E2EE 密钥包读取各槽位绑定的规范化端点源（兼容无 `secretOrigins` 的旧版密钥包）
  static Map<String, String> extractSecretSlotOriginsFromBundle(
    Map<String, dynamic> bundle,
  ) {
    final raw = bundle['secretOrigins'];
    if (raw is! Map) return const <String, String>{};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final slot = entry.key.toString().trim();
      final origin = normalizeEndpointOrigin(entry.value?.toString());
      if (slot.isNotEmpty && origin != null) {
        out[slot] = origin;
      }
    }
    return out;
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
    if (rawMcpHeaders is Map<Object?, Object?>) {
      for (final e in rawMcpHeaders.entries) {
        final sid = e.key.toString().trim();
        if (sid.isEmpty) continue;
        if (e.value case final Map<Object?, Object?> headersMap) {
          for (final h in headersMap.entries) {
            final hk = h.key.toString().trim();
            final hv = h.value?.toString().trim() ?? '';
            if (hk.isNotEmpty && hv.isNotEmpty) {
              slots['mcp:$sid:$hk'] = hv;
            }
          }
        }
      }
    }
    return slots;
  }

  /// 将逐槽位密钥 Map 还原为标准 E2EE 密钥包格式（与旧版 100% 兼容，附加端点源绑定）
  static Map<String, dynamic> buildSecretsBundleFromSlots(
    Map<String, String> slots, {
    Map<String, String> slotOrigins = const {},
  }) {
    final extraNaiKeys = <String, String>{};
    final providerKeys = <String, String>{};
    final mcpHeaders = <String, Map<String, String>>{};
    final filteredOrigins = <String, String>{};
    for (final e in slots.entries) {
      final val = e.value.trim();
      if (val.isEmpty) continue;
      final boundOrigin = normalizeEndpointOrigin(slotOrigins[e.key]);
      if (boundOrigin != null) {
        filteredOrigins[e.key] = boundOrigin;
      }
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
      if (filteredOrigins.isNotEmpty) 'secretOrigins': filteredOrigins,
    };
  }

  /// 提取待端到端加密的敏感密钥包（仅在开启 E2EE 时经加密后上传，绝不明文落库）
  static Map<String, dynamic> extractSecretsBundle(AppConfig config) {
    final slots = extractSecretSlots(config);
    final origins = extractSecretSlotOrigins(config);
    return buildSecretsBundleFromSlots(slots, slotOrigins: origins);
  }

  /// 将解密后的密钥包安全合并进本地配置（校验端点源绑定；非空同源密钥覆盖，空字符串不擦除本机已有密钥，
  /// 仅当槽位显式列于 [clearedSlots] 时才清空对应本地密钥）
  static AppConfig applySecretsBundle(
    AppConfig base,
    Map<String, dynamic> secrets, {
    Set<String> clearedSlots = const {},
    List<String>? originMismatchWarnings,
  }) {
    String pickNonEmpty(String? incoming, String fallback, {String? slotKey}) {
      final clean = incoming?.trim() ?? '';
      if (clean.isNotEmpty) return clean;
      if (slotKey != null && clearedSlots.contains(slotKey)) return '';
      return fallback;
    }

    final rawSecretOrigins = secrets['secretOrigins'];
    final declaredOriginSlots = rawSecretOrigins is Map
        ? <String>{
            for (final key in rawSecretOrigins.keys) key.toString().trim(),
          }
        : const <String>{};
    final secretOrigins = extractSecretSlotOriginsFromBundle(secrets);

    bool allowsSecretForOrigin(
      String slotKey,
      String targetUrl,
      String warningLabel, {
      String? fallbackSlotKey,
    }) {
      final hasDeclaredOrigin =
          declaredOriginSlots.contains(slotKey) ||
          (fallbackSlotKey != null &&
              declaredOriginSlots.contains(fallbackSlotKey));
      if (!hasDeclaredOrigin) return true;
      final boundOrigin =
          secretOrigins[slotKey] ??
          (fallbackSlotKey != null ? secretOrigins[fallbackSlotKey] : null);
      final targetOrigin = normalizeEndpointOrigin(targetUrl);
      if (boundOrigin != null &&
          targetOrigin != null &&
          targetOrigin == boundOrigin) {
        return true;
      }
      originMismatchWarnings?.add(
        '$warningLabel 的 E2EE 密钥绑定端点源与当前配置不一致，出于安全保护已跳过写入',
      );
      return false;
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
        () {
          final slotKey = 'llm:${p.id}';
          final incoming = keyMap[p.id] ?? '';
          if (incoming.isEmpty) {
            return clearedSlots.contains(slotKey) ? p.copyWith(apiKey: '') : p;
          }
          final label = 'LLM 供应商「${p.name.isNotEmpty ? p.name : p.id}」';
          if (!allowsSecretForOrigin(slotKey, p.baseUrl, label)) {
            return p;
          }
          return p.copyWith(apiKey: incoming);
        }(),
    ];

    final rawMcpHeaders = secrets['mcpHttpHeaders'];
    final mcpHeaderMap = <String, Map<String, String>>{};
    if (rawMcpHeaders is Map<Object?, Object?>) {
      for (final e in rawMcpHeaders.entries) {
        if (e.value case final Map<Object?, Object?> headersMap) {
          mcpHeaderMap[e.key.toString()] = {
            for (final h in headersMap.entries)
              h.key.toString(): h.value?.toString() ?? '',
          };
        }
      }
    }

    final nextMcp = [
      for (final s in base.mcpServers)
        if (s.transport == McpTransportType.http &&
            (mcpHeaderMap.containsKey(s.id) ||
                clearedSlots.any((slot) => slot.startsWith('mcp:${s.id}:'))))
          () {
            final merged = Map<String, String>.from(s.headers);
            final prefix = 'mcp:${s.id}:';
            for (final slot in clearedSlots) {
              if (slot.startsWith(prefix)) {
                merged.remove(slot.substring(prefix.length));
              }
            }
            final label = 'HTTP MCP 服务「${s.name.isNotEmpty ? s.name : s.id}」';
            var warnedForServer = false;
            final incomingHeaders = mcpHeaderMap[s.id];
            if (incomingHeaders != null) {
              for (final h in incomingHeaders.entries) {
                if (h.value.trim().isEmpty) continue;
                final allowed = allowsSecretForOrigin(
                  'mcp:${s.id}:${h.key}',
                  s.url,
                  label,
                  fallbackSlotKey: 'mcp:${s.id}',
                );
                if (allowed) {
                  merged[h.key] = h.value;
                } else if (warnedForServer && originMismatchWarnings != null) {
                  originMismatchWarnings.removeLast();
                } else {
                  warnedForServer = true;
                }
              }
            }
            return s.copyWith(headers: merged);
          }()
        else
          s,
    ];

    final incomingEmbedKey =
        (secrets['semanticEmbeddingApiKey'] as String?)?.trim() ?? '';
    final nextEmbedKey =
        incomingEmbedKey.isNotEmpty &&
            allowsSecretForOrigin(
              'semanticEmbeddingApiKey',
              base.semanticSearch.embeddingBaseUrl,
              '语义检索 Embedding',
            )
        ? incomingEmbedKey
        : (clearedSlots.contains('semanticEmbeddingApiKey')
              ? ''
              : base.semanticSearch.embeddingApiKey);

    final incomingRerankKey =
        (secrets['semanticRerankApiKey'] as String?)?.trim() ?? '';
    final nextRerankKey =
        incomingRerankKey.isNotEmpty &&
            allowsSecretForOrigin(
              'semanticRerankApiKey',
              base.semanticSearch.rerankBaseUrl,
              '语义重排 Rerank',
            )
        ? incomingRerankKey
        : (clearedSlots.contains('semanticRerankApiKey')
              ? ''
              : base.semanticSearch.rerankApiKey);

    final nextSemantic = base.semanticSearch.copyWith(
      embeddingApiKey: nextEmbedKey,
      rerankApiKey: nextRerankKey,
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
        final isDefault = p.id == NovelAiApiKeyProfile.defaultId;
        final incoming = isDefault
            ? incomingDefaultNaiKey
            : extraNaiKeyMap[p.id];
        final slotKey = isDefault ? 'novelAiKey' : 'nai:${p.id}';
        updatedProfiles.add(
          p.copyWith(
            apiKey: pickNonEmpty(incoming, p.apiKey, slotKey: slotKey),
          ),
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
      final preferredActiveId = base.effectiveActiveNovelAiKeyId;
      final resolvedActiveId =
          preferredActiveId.isNotEmpty &&
              updatedProfiles.any((k) => k.id == preferredActiveId)
          ? preferredActiveId
          : (updatedProfiles.isNotEmpty ? updatedProfiles.first.id : '');
      return base.copyWith(
        novelAiKeys: updatedProfiles,
        activeNovelAiKeyId: resolvedActiveId,
        anySearchApiKey: pickNonEmpty(
          secrets['anySearchApiKey'] as String?,
          base.anySearchApiKey,
          slotKey: 'anySearchApiKey',
        ),
        llmProviders: nextProviders,
        mcpServers: nextMcp,
        semanticSearch: nextSemantic,
      );
    }

    return base.copyWith(
      novelAiKey: pickNonEmpty(
        incomingDefaultNaiKey,
        base.novelAiKey,
        slotKey: 'novelAiKey',
      ),
      anySearchApiKey: pickNonEmpty(
        secrets['anySearchApiKey'] as String?,
        base.anySearchApiKey,
        slotKey: 'anySearchApiKey',
      ),
      llmProviders: nextProviders,
      mcpServers: nextMcp,
      semanticSearch: nextSemantic,
    );
  }
}
