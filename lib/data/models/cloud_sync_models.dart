import 'prompt_library_sync_models.dart';

/// 全域云同步支持的数据作用域（用户可在设置 → 云同步中逐项勾选）
enum CloudSyncScope {
  /// 词组合预设库（含预览图、精准参考、Vibe、多角色、关联与系列）
  promptLibrary('prompt_library'),

  /// 词库待整理区（Inbox 条目与预览图）
  promptInbox('prompt_inbox'),

  /// Agent 预设（自定义）、自定义工具与自定义技能包（含技能目录附件）
  agentBundle('agent_bundle'),

  /// 非敏感通用偏好、默认生图参数、主题配色与水印配置
  preferences('preferences'),

  /// Token 用量账单账本（按月分桶幂等合并）
  usageLedger('usage_ledger'),

  /// LLM 供应商档案、HTTP MCP 配置与语义检索档案（支持脱敏或 E2EE 加密同步密钥）
  providerProfiles('provider_profiles'),

  /// Agent 对话会话历史（Pi v3 JSONL + 上下文笔记/压缩状态）
  sessions('sessions'),

  /// 个人词库语义向量缓存（Int8 量化向量按模型打包同步）
  libraryVectors('library_vectors');

  final String id;
  const CloudSyncScope(this.id);

  /// 出厂默认勾选的轻量高频同步作用域（重度可选的会话与向量默认关闭，避免意外占用免费额度）
  static const Set<CloudSyncScope> defaultEnabled = {
    CloudSyncScope.promptLibrary,
    CloudSyncScope.promptInbox,
    CloudSyncScope.agentBundle,
    CloudSyncScope.preferences,
    CloudSyncScope.usageLedger,
    CloudSyncScope.providerProfiles,
  };

  static const List<CloudSyncScope> orderedAll = CloudSyncScope.values;

  static CloudSyncScope? fromId(String? raw) {
    final norm = raw?.trim().toLowerCase() ?? '';
    for (final scope in CloudSyncScope.values) {
      if (scope.id == norm) return scope;
    }
    return null;
  }

  static Set<CloudSyncScope> parseIdList(
    Iterable<String>? ids, {
    bool fallbackToDefault = true,
  }) {
    if (ids == null) {
      return fallbackToDefault ? Set.of(defaultEnabled) : <CloudSyncScope>{};
    }
    final out = <CloudSyncScope>{};
    for (final raw in ids) {
      final parsed = fromId(raw);
      if (parsed != null) out.add(parsed);
    }
    return out;
  }

  static List<String> toIdList(Set<CloudSyncScope> scopes) {
    return [
      for (final s in orderedAll)
        if (scopes.contains(s)) s.id,
    ];
  }
}

/// 全域云同步配置（基于 Cloudflare Workers + D1）
class CloudSyncConfig {
  /// 允许的自动同步定时间隔（分钟；0 = 仅在变更防抖与启动时同步）
  static const List<int> allowedAutoSyncIntervals = [0, 15, 30, 60];

  /// 默认每日请求预算软上限（自动同步触达上限立即熔断，保护 Cloudflare 10 万/日免费额度）
  static const int defaultDailyRequestBudget = 500;
  static const int minDailyRequestBudget = 50;
  static const int maxDailyRequestBudget = 5000;

  final String endpoint;
  final String token;
  final String namespace;
  final bool autoSyncEnabled;
  final int autoSyncIntervalMinutes;
  final Set<CloudSyncScope> enabledScopes;

  /// 是否使用客户端端到端加密 (E2EE) 同步 API Key 与敏感 Header
  final bool syncSecretsE2ee;

  /// 客户端端到端加密口令（仅存于本机 SecretStore，绝不发送给服务器）
  final String e2eePassphrase;

  /// 同步对话会话时是否一并上传会话内附带的图片 Blob（关闭时用占位符节省空间）
  final bool includeSessionImages;

  /// 自动同步每日请求预算软上限
  final int dailyRequestBudget;

  const CloudSyncConfig({
    this.endpoint = '',
    this.token = '',
    this.namespace = 'default',
    this.autoSyncEnabled = false,
    this.autoSyncIntervalMinutes = 0,
    this.enabledScopes = CloudSyncScope.defaultEnabled,
    this.syncSecretsE2ee = false,
    this.e2eePassphrase = '',
    this.includeSessionImages = false,
    this.dailyRequestBudget = defaultDailyRequestBudget,
  });

  String get normalizedNamespace {
    final trimmed = namespace.trim();
    return trimmed.isEmpty ? 'default' : trimmed;
  }

  int get normalizedAutoSyncIntervalMinutes =>
      allowedAutoSyncIntervals.contains(autoSyncIntervalMinutes)
      ? autoSyncIntervalMinutes
      : 0;

  int get normalizedDailyRequestBudget =>
      dailyRequestBudget.clamp(minDailyRequestBudget, maxDailyRequestBudget);

  bool get isConfigured => endpoint.trim().isNotEmpty && token.trim().isNotEmpty;

  bool get hasAnyEnabledScope => enabledScopes.isNotEmpty;

  bool get canSyncSecretsE2ee =>
      syncSecretsE2ee && e2eePassphrase.trim().isNotEmpty;

  bool isScopeEnabled(CloudSyncScope scope) => enabledScopes.contains(scope);

  Uri? resolveApiUri(String path, [Map<String, String>? queryParameters]) {
    return PromptLibrarySyncConfig(
      endpoint: endpoint,
      token: token,
      namespace: namespace,
    ).resolveApiUri(path, queryParameters);
  }

  PromptLibrarySyncConfig toLegacyPromptSyncConfig() {
    return PromptLibrarySyncConfig(
      endpoint: endpoint,
      token: token,
      namespace: normalizedNamespace,
      autoSyncEnabled: autoSyncEnabled,
      autoSyncIntervalMinutes: normalizedAutoSyncIntervalMinutes,
    );
  }

  CloudSyncConfig copyWith({
    String? endpoint,
    String? token,
    String? namespace,
    bool? autoSyncEnabled,
    int? autoSyncIntervalMinutes,
    Set<CloudSyncScope>? enabledScopes,
    bool? syncSecretsE2ee,
    String? e2eePassphrase,
    bool? includeSessionImages,
    int? dailyRequestBudget,
  }) {
    return CloudSyncConfig(
      endpoint: endpoint ?? this.endpoint,
      token: token ?? this.token,
      namespace: namespace ?? this.namespace,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      autoSyncIntervalMinutes:
          autoSyncIntervalMinutes ?? this.autoSyncIntervalMinutes,
      enabledScopes: enabledScopes ?? this.enabledScopes,
      syncSecretsE2ee: syncSecretsE2ee ?? this.syncSecretsE2ee,
      e2eePassphrase: e2eePassphrase ?? this.e2eePassphrase,
      includeSessionImages: includeSessionImages ?? this.includeSessionImages,
      dailyRequestBudget: dailyRequestBudget ?? this.dailyRequestBudget,
    );
  }
}

/// Worker v2 通用文档行记录
class CloudSyncDocumentRecord {
  final String docKey;
  final Map<String, dynamic> payload;
  final List<String> blobHashes;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int revision;

  const CloudSyncDocumentRecord({
    required this.docKey,
    required this.payload,
    this.blobHashes = const [],
    required this.updatedAt,
    this.deletedAt,
    this.revision = 0,
  });

  bool get isDeleted => deletedAt != null;

  DateTime get effectiveTimestamp => (deletedAt ?? updatedAt).toUtc();

  factory CloudSyncDocumentRecord.tombstone({
    required String docKey,
    required DateTime deletedAt,
  }) {
    final utc = deletedAt.toUtc();
    return CloudSyncDocumentRecord(
      docKey: docKey,
      payload: const {},
      blobHashes: const [],
      updatedAt: utc,
      deletedAt: utc,
    );
  }

  Map<String, dynamic> toJson() => {
    'docKey': docKey,
    'payload': payload,
    'blobHashes': blobHashes,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'deletedAt': deletedAt?.toUtc().toIso8601String(),
  };

  factory CloudSyncDocumentRecord.fromJson(Map<String, dynamic> json) {
    final fallbackNow = DateTime.now().toUtc();
    final updatedAt = json['updatedAt'] is String
        ? (DateTime.tryParse(json['updatedAt'] as String)?.toUtc() ??
              fallbackNow)
        : fallbackNow;
    final deletedRaw = json['deletedAt'];
    final deletedAt = deletedRaw is String && deletedRaw.trim().isNotEmpty
        ? DateTime.tryParse(deletedRaw)?.toUtc()
        : null;
    final rawPayload = json['payload'];
    final payload = rawPayload is Map<String, dynamic>
        ? rawPayload
        : (rawPayload is Map
              ? Map<String, dynamic>.from(rawPayload)
              : <String, dynamic>{});
    final rawHashes = json['blobHashes'];
    final hashes = rawHashes is List
        ? rawHashes
              .map((e) => e.toString().trim().toLowerCase())
              .where((e) => e.length == 64)
              .toSet()
              .toList(growable: false)
        : const <String>[];
    return CloudSyncDocumentRecord(
      docKey: (json['docKey'] as String?)?.trim() ?? '',
      payload: payload,
      blobHashes: hashes,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
      revision: (json['revision'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 单个作用域的健康统计
class CloudSyncScopeHealth {
  final int revision;
  final int activeCount;
  final int tombstoneCount;

  const CloudSyncScopeHealth({
    required this.revision,
    required this.activeCount,
    required this.tombstoneCount,
  });

  factory CloudSyncScopeHealth.fromJson(Map<String, dynamic> json) {
    return CloudSyncScopeHealth(
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      activeCount: (json['activeCount'] as num?)?.toInt() ?? 0,
      tombstoneCount: (json['tombstoneCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 云端健康检查响应（兼容 v1 与 v2 Worker）
class CloudSyncHealth {
  final int protocolVersion;
  final String workerVersion;
  final List<String> capabilities;
  final String namespace;
  final int revision;
  final int activeEntries;
  final int tombstoneEntries;
  final int blobCount;
  final int blobBytes;
  final Map<CloudSyncScope, CloudSyncScopeHealth> scopes;
  final DateTime serverTime;

  const CloudSyncHealth({
    required this.protocolVersion,
    required this.workerVersion,
    required this.capabilities,
    required this.namespace,
    required this.revision,
    required this.activeEntries,
    required this.tombstoneEntries,
    required this.blobCount,
    required this.blobBytes,
    required this.scopes,
    required this.serverTime,
  });

  bool get supportsV2Batch =>
      protocolVersion >= 2 && capabilities.contains('batch_v2');

  PromptLibrarySyncHealth toLegacyHealth() => PromptLibrarySyncHealth(
    namespace: namespace,
    revision: revision,
    activeEntries: activeEntries,
    tombstoneEntries: tombstoneEntries,
    imageCount: blobCount,
    imageBytes: blobBytes,
    serverTime: serverTime,
  );

  factory CloudSyncHealth.fromJson(Map<String, dynamic> json) {
    final protocolVersion = (json['protocolVersion'] as num?)?.toInt() ?? 1;
    final workerVersion = (json['workerVersion'] as String?)?.trim() ?? '1.x';
    final rawCaps = json['capabilities'];
    final capabilities = rawCaps is List
        ? rawCaps.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    final scopes = <CloudSyncScope, CloudSyncScopeHealth>{};
    final rawScopes = json['scopes'];
    if (rawScopes is Map) {
      for (final entry in rawScopes.entries) {
        final scope = CloudSyncScope.fromId(entry.key.toString());
        if (scope != null && entry.value is Map) {
          scopes[scope] = CloudSyncScopeHealth.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    return CloudSyncHealth(
      protocolVersion: protocolVersion,
      workerVersion: workerVersion,
      capabilities: capabilities,
      namespace: json['namespace'] as String? ?? 'default',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      activeEntries: (json['activeEntries'] as num?)?.toInt() ?? 0,
      tombstoneEntries: (json['tombstoneEntries'] as num?)?.toInt() ?? 0,
      blobCount:
          (json['blobCount'] as num?)?.toInt() ??
          (json['imageCount'] as num?)?.toInt() ??
          0,
      blobBytes:
          (json['blobBytes'] as num?)?.toInt() ??
          (json['imageBytes'] as num?)?.toInt() ??
          0,
      scopes: scopes,
      serverTime: json['serverTime'] is String
          ? (DateTime.tryParse(json['serverTime'] as String)?.toUtc() ??
                DateTime.now().toUtc())
          : DateTime.now().toUtc(),
    );
  }
}

/// 单个作用域在一次同步中的变更统计
class CloudSyncScopeSummary {
  final CloudSyncScope scope;
  final int pushed;
  final int pulled;
  final int deletedLocal;
  final int deletedRemote;
  final int revision;
  final bool unchanged;
  final String? warning;

  const CloudSyncScopeSummary({
    required this.scope,
    this.pushed = 0,
    this.pulled = 0,
    this.deletedLocal = 0,
    this.deletedRemote = 0,
    this.revision = 0,
    this.unchanged = false,
    this.warning,
  });

  bool get hasChanges =>
      pushed > 0 || pulled > 0 || deletedLocal > 0 || deletedRemote > 0;
}

/// 一次全域云同步的完整汇总结果（含真实 HTTP 请求数与每日额度消耗）
class CloudSyncResult {
  final PromptLibrarySyncMode mode;
  final Map<CloudSyncScope, CloudSyncScopeSummary> scopes;
  final int uploadedBlobs;
  final int downloadedBlobs;
  final int httpRequests;
  final int dailyRequestsUsed;
  final int dailyRequestBudget;
  final int workerProtocolVersion;
  final bool skippedByBudget;
  final List<String> warnings;
  final DateTime syncedAt;

  const CloudSyncResult({
    required this.mode,
    required this.scopes,
    required this.uploadedBlobs,
    required this.downloadedBlobs,
    required this.httpRequests,
    required this.dailyRequestsUsed,
    required this.dailyRequestBudget,
    required this.workerProtocolVersion,
    this.skippedByBudget = false,
    this.warnings = const [],
    required this.syncedAt,
  });

  int get totalPushed =>
      scopes.values.fold(0, (acc, s) => acc + s.pushed);
  int get totalPulled =>
      scopes.values.fold(0, (acc, s) => acc + s.pulled);
  int get totalDeletedLocal =>
      scopes.values.fold(0, (acc, s) => acc + s.deletedLocal);
  int get totalDeletedRemote =>
      scopes.values.fold(0, (acc, s) => acc + s.deletedRemote);

  bool get hasChanges =>
      totalPushed > 0 ||
      totalPulled > 0 ||
      totalDeletedLocal > 0 ||
      totalDeletedRemote > 0 ||
      uploadedBlobs > 0 ||
      downloadedBlobs > 0;

  PromptLibrarySyncResult toLegacyPromptResult() {
    final lib = scopes[CloudSyncScope.promptLibrary];
    return PromptLibrarySyncResult(
      mode: mode,
      pushedEntries: lib?.pushed ?? 0,
      pulledEntries: lib?.pulled ?? 0,
      deletedLocal: lib?.deletedLocal ?? 0,
      deletedRemote: lib?.deletedRemote ?? 0,
      uploadedImages: uploadedBlobs,
      downloadedImages: downloadedBlobs,
      revision: lib?.revision ?? 0,
      syncedAt: syncedAt,
    );
  }
}

/// 本地持久化的全域同步状态（各作用域游标、墓碑、已推指纹与每日请求预算计数）
class CloudSyncState {
  final DateTime? lastSyncAt;
  final int lastWorkerProtocolVersion;
  final Map<String, int> scopeRevisions;
  final Map<String, Map<String, DateTime>> scopeTombstones;
  final Map<String, Map<String, String>> pushedDocDigests;
  final Map<String, String> pushedDocUpdatedAt;
  final String dailyRequestDate;
  final int dailyRequestCount;

  const CloudSyncState({
    this.lastSyncAt,
    this.lastWorkerProtocolVersion = 0,
    this.scopeRevisions = const {},
    this.scopeTombstones = const {},
    this.pushedDocDigests = const {},
    this.pushedDocUpdatedAt = const {},
    this.dailyRequestDate = '',
    this.dailyRequestCount = 0,
  });

  static String todayUtcDateKey([DateTime? now]) {
    final dt = (now ?? DateTime.now()).toUtc();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  int requestsUsedToday([DateTime? now]) {
    final today = todayUtcDateKey(now);
    return dailyRequestDate == today ? dailyRequestCount : 0;
  }

  CloudSyncState copyWith({
    DateTime? lastSyncAt,
    bool clearLastSyncAt = false,
    int? lastWorkerProtocolVersion,
    Map<String, int>? scopeRevisions,
    Map<String, Map<String, DateTime>>? scopeTombstones,
    Map<String, Map<String, String>>? pushedDocDigests,
    Map<String, String>? pushedDocUpdatedAt,
    String? dailyRequestDate,
    int? dailyRequestCount,
  }) {
    return CloudSyncState(
      lastSyncAt: clearLastSyncAt ? null : (lastSyncAt ?? this.lastSyncAt),
      lastWorkerProtocolVersion:
          lastWorkerProtocolVersion ?? this.lastWorkerProtocolVersion,
      scopeRevisions: scopeRevisions ?? this.scopeRevisions,
      scopeTombstones: scopeTombstones ?? this.scopeTombstones,
      pushedDocDigests: pushedDocDigests ?? this.pushedDocDigests,
      pushedDocUpdatedAt: pushedDocUpdatedAt ?? this.pushedDocUpdatedAt,
      dailyRequestDate: dailyRequestDate ?? this.dailyRequestDate,
      dailyRequestCount: dailyRequestCount ?? this.dailyRequestCount,
    );
  }

  Map<String, dynamic> toJson() => {
    'lastSyncAt': lastSyncAt?.toUtc().toIso8601String(),
    'lastWorkerProtocolVersion': lastWorkerProtocolVersion,
    'scopeRevisions': scopeRevisions,
    'scopeTombstones': {
      for (final e in scopeTombstones.entries)
        e.key: {
          for (final item in e.value.entries)
            item.key: item.value.toUtc().toIso8601String(),
        },
    },
    'pushedDocDigests': pushedDocDigests,
    'pushedDocUpdatedAt': pushedDocUpdatedAt,
    'dailyRequestDate': dailyRequestDate,
    'dailyRequestCount': dailyRequestCount,
  };

  factory CloudSyncState.fromJson(Map<String, dynamic> json) {
    final lastSyncRaw = json['lastSyncAt'];
    final lastSyncAt = lastSyncRaw is String
        ? DateTime.tryParse(lastSyncRaw)?.toUtc()
        : null;
    final scopeRevisions = <String, int>{};
    final rawRevs = json['scopeRevisions'];
    if (rawRevs is Map) {
      for (final e in rawRevs.entries) {
        if (e.value is num) {
          scopeRevisions[e.key.toString()] = (e.value as num).toInt();
        }
      }
    }
    final scopeTombstones = <String, Map<String, DateTime>>{};
    final rawTombs = json['scopeTombstones'];
    if (rawTombs is Map) {
      for (final scopeEntry in rawTombs.entries) {
        if (scopeEntry.value is! Map) continue;
        final map = <String, DateTime>{};
        for (final item in (scopeEntry.value as Map).entries) {
          if (item.value is String) {
            final dt = DateTime.tryParse(item.value as String)?.toUtc();
            if (dt != null) map[item.key.toString()] = dt;
          }
        }
        scopeTombstones[scopeEntry.key.toString()] = map;
      }
    }
    final pushedDocDigests = <String, Map<String, String>>{};
    final rawDigests = json['pushedDocDigests'];
    if (rawDigests is Map) {
      for (final scopeEntry in rawDigests.entries) {
        if (scopeEntry.value is! Map) continue;
        pushedDocDigests[scopeEntry.key.toString()] = {
          for (final item in (scopeEntry.value as Map).entries)
            item.key.toString(): item.value.toString(),
        };
      }
    }
    final pushedDocUpdatedAt = <String, String>{};
    final rawUpdated = json['pushedDocUpdatedAt'];
    if (rawUpdated is Map) {
      for (final e in rawUpdated.entries) {
        pushedDocUpdatedAt[e.key.toString()] = e.value.toString();
      }
    }
    return CloudSyncState(
      lastSyncAt: lastSyncAt,
      lastWorkerProtocolVersion:
          (json['lastWorkerProtocolVersion'] as num?)?.toInt() ?? 0,
      scopeRevisions: scopeRevisions,
      scopeTombstones: scopeTombstones,
      pushedDocDigests: pushedDocDigests,
      pushedDocUpdatedAt: pushedDocUpdatedAt,
      dailyRequestDate: (json['dailyRequestDate'] as String?) ?? '',
      dailyRequestCount: (json['dailyRequestCount'] as num?)?.toInt() ?? 0,
    );
  }
}
