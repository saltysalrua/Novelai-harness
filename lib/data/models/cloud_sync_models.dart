import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';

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

  bool get isConfigured =>
      endpoint.trim().isNotEmpty && token.trim().isNotEmpty;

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

/// 单条差异项的同步动作方向
enum CloudSyncDiffAction {
  /// 本地新增或较新 -> 上传至云端
  upload('upload'),

  /// 云端新增或较新 -> 下载至本地
  download('download'),

  /// 云端已删除 -> 删除本地条目
  deleteLocal('delete_local'),

  /// 本地已删除 -> 删除云端条目
  deleteRemote('delete_remote'),

  /// 本地与云端均独立修改（或首次同步两端存在同项不同内容）-> 需用户选择保留哪边
  conflict('conflict');

  final String id;
  const CloudSyncDiffAction(this.id);

  static CloudSyncDiffAction fromId(String? raw) {
    final norm = raw?.trim().toLowerCase() ?? '';
    for (final v in CloudSyncDiffAction.values) {
      if (v.id == norm) return v;
    }
    return CloudSyncDiffAction.upload;
  }
}

/// 冲突或单条差异项的处理决策
enum CloudSyncResolution {
  /// 保留本地（将本地状态同步到云端）
  keepLocal('keep_local'),

  /// 保留云端（将云端状态应用到本地）
  keepRemote('keep_remote'),

  /// 跳过此项（本次不同步，两端保持原状）
  skip('skip');

  final String id;
  const CloudSyncResolution(this.id);

  static CloudSyncResolution fromId(String? raw) {
    final norm = raw?.trim().toLowerCase() ?? '';
    for (final v in CloudSyncResolution.values) {
      if (v.id == norm) return v;
    }
    return CloudSyncResolution.skip;
  }
}

/// 非交互式同步（如自动同步或直调 sync）遇到冲突时的策略
enum CloudSyncConflictPolicy {
  /// 按时间戳/安全合并自动决策（兼容直调 API）
  autoMerge,

  /// 跳过冲突项并提醒用户打开 Diff 界面手动选择（后台自动同步默认策略，绝不误覆盖）
  skipConflicts,

  /// 冲突全部保留本地
  preferLocal,

  /// 冲突全部保留云端
  preferRemote,
}

/// 单个字段的前后/两端差异条目（用于 Diff 详情展开展示）
class CloudSyncFieldDiff {
  final String field;
  final String? localValue;
  final String? remoteValue;

  const CloudSyncFieldDiff({
    required this.field,
    this.localValue,
    this.remoteValue,
  });

  Map<String, dynamic> toJson() => {
    'field': field,
    if (localValue != null) 'localValue': localValue,
    if (remoteValue != null) 'remoteValue': remoteValue,
  };

  factory CloudSyncFieldDiff.fromJson(Map<String, dynamic> json) {
    return CloudSyncFieldDiff(
      field: (json['field'] as String?) ?? '',
      localValue: json['localValue'] as String?,
      remoteValue: json['remoteValue'] as String?,
    );
  }
}

/// 单条同步差异与冲突描述
class CloudSyncDiffItem {
  final String id;
  final CloudSyncScope scope;
  final String itemKey;
  final String title;
  final String subtitle;
  final CloudSyncDiffAction action;
  final String? localSummary;
  final String? remoteSummary;
  final List<CloudSyncFieldDiff> fieldDiffs;
  final DateTime? localUpdatedAt;
  final DateTime? remoteUpdatedAt;
  final CloudSyncResolution defaultResolution;
  final CloudSyncResolution? appliedResolution;
  final bool isSecret;

  const CloudSyncDiffItem({
    required this.id,
    required this.scope,
    required this.itemKey,
    required this.title,
    required this.subtitle,
    required this.action,
    this.localSummary,
    this.remoteSummary,
    this.fieldDiffs = const [],
    this.localUpdatedAt,
    this.remoteUpdatedAt,
    required this.defaultResolution,
    this.appliedResolution,
    this.isSecret = false,
  });

  bool get isConflict => action == CloudSyncDiffAction.conflict;

  CloudSyncDiffItem copyWith({
    CloudSyncDiffAction? action,
    String? localSummary,
    String? remoteSummary,
    List<CloudSyncFieldDiff>? fieldDiffs,
    CloudSyncResolution? defaultResolution,
    CloudSyncResolution? appliedResolution,
  }) {
    return CloudSyncDiffItem(
      id: id,
      scope: scope,
      itemKey: itemKey,
      title: title,
      subtitle: subtitle,
      action: action ?? this.action,
      localSummary: localSummary ?? this.localSummary,
      remoteSummary: remoteSummary ?? this.remoteSummary,
      fieldDiffs: fieldDiffs ?? this.fieldDiffs,
      localUpdatedAt: localUpdatedAt,
      remoteUpdatedAt: remoteUpdatedAt,
      defaultResolution: defaultResolution ?? this.defaultResolution,
      appliedResolution: appliedResolution ?? this.appliedResolution,
      isSecret: isSecret,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'scope': scope.id,
    'itemKey': itemKey,
    'title': title,
    'subtitle': subtitle,
    'action': action.id,
    if (localSummary != null) 'localSummary': localSummary,
    if (remoteSummary != null) 'remoteSummary': remoteSummary,
    if (fieldDiffs.isNotEmpty)
      'fieldDiffs': [for (final f in fieldDiffs) f.toJson()],
    if (localUpdatedAt != null)
      'localUpdatedAt': localUpdatedAt!.toUtc().toIso8601String(),
    if (remoteUpdatedAt != null)
      'remoteUpdatedAt': remoteUpdatedAt!.toUtc().toIso8601String(),
    'defaultResolution': defaultResolution.id,
    if (appliedResolution != null) 'appliedResolution': appliedResolution!.id,
    if (isSecret) 'isSecret': true,
  };

  factory CloudSyncDiffItem.fromJson(Map<String, dynamic> json) {
    final rawDiffs = json['fieldDiffs'];
    final diffs = rawDiffs is List
        ? [
            for (final d in rawDiffs)
              if (d is Map)
                CloudSyncFieldDiff.fromJson(Map<String, dynamic>.from(d)),
          ]
        : const <CloudSyncFieldDiff>[];
    return CloudSyncDiffItem(
      id: (json['id'] as String?) ?? '',
      scope:
          CloudSyncScope.fromId(json['scope'] as String?) ??
          CloudSyncScope.preferences,
      itemKey: (json['itemKey'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
      action: CloudSyncDiffAction.fromId(json['action'] as String?),
      localSummary: json['localSummary'] as String?,
      remoteSummary: json['remoteSummary'] as String?,
      fieldDiffs: diffs,
      localUpdatedAt: json['localUpdatedAt'] is String
          ? DateTime.tryParse(json['localUpdatedAt'] as String)?.toUtc()
          : null,
      remoteUpdatedAt: json['remoteUpdatedAt'] is String
          ? DateTime.tryParse(json['remoteUpdatedAt'] as String)?.toUtc()
          : null,
      defaultResolution: CloudSyncResolution.fromId(
        json['defaultResolution'] as String?,
      ),
      appliedResolution: json['appliedResolution'] is String
          ? CloudSyncResolution.fromId(json['appliedResolution'] as String?)
          : null,
      isSecret: json['isSecret'] == true,
    );
  }
}

/// 阶段一预览拉取生成的完整同步计划（零写入、零额外请求，供 Diff 界面确认与冲突裁决）
class CloudSyncPlan {
  final PromptLibrarySyncMode mode;
  final List<CloudSyncDiffItem> items;
  final List<String> warnings;
  final int workerProtocolVersion;
  final int httpRequests;
  final int dailyRequestsUsed;
  final int dailyRequestBudget;
  final bool skippedByBudget;
  final DateTime generatedAt;

  /// 内部执行上下文（仅由 CloudSyncService 消费，避免确认阶段重复 pull）
  final Object? executionContext;

  const CloudSyncPlan({
    required this.mode,
    required this.items,
    this.warnings = const [],
    required this.workerProtocolVersion,
    required this.httpRequests,
    required this.dailyRequestsUsed,
    required this.dailyRequestBudget,
    this.skippedByBudget = false,
    required this.generatedAt,
    this.executionContext,
  });

  bool get hasChanges => items.isNotEmpty;
  bool get hasConflicts => items.any((i) => i.isConflict);
  int get conflictCount => items.where((i) => i.isConflict).length;
  int get uploadCount =>
      items.where((i) => i.action == CloudSyncDiffAction.upload).length;
  int get downloadCount =>
      items.where((i) => i.action == CloudSyncDiffAction.download).length;
  int get deleteLocalCount =>
      items.where((i) => i.action == CloudSyncDiffAction.deleteLocal).length;
  int get deleteRemoteCount =>
      items.where((i) => i.action == CloudSyncDiffAction.deleteRemote).length;
}

/// 一次已执行云同步的持久化历史记录（供“同步记录 / Diff 历史”界面随时回看）
class CloudSyncHistoryRecord {
  final String id;
  final DateTime syncedAt;
  final PromptLibrarySyncMode mode;
  final bool isAuto;
  final int httpRequests;
  final int uploadedBlobs;
  final int downloadedBlobs;
  final int pushedCount;
  final int pulledCount;
  final int deletedLocalCount;
  final int deletedRemoteCount;
  final int conflictResolvedCount;
  final int skippedCount;
  final List<String> warnings;
  final List<CloudSyncDiffItem> items;

  const CloudSyncHistoryRecord({
    required this.id,
    required this.syncedAt,
    required this.mode,
    required this.isAuto,
    required this.httpRequests,
    required this.uploadedBlobs,
    required this.downloadedBlobs,
    required this.pushedCount,
    required this.pulledCount,
    required this.deletedLocalCount,
    required this.deletedRemoteCount,
    required this.conflictResolvedCount,
    required this.skippedCount,
    this.warnings = const [],
    this.items = const [],
  });

  bool get hasChanges =>
      pushedCount > 0 ||
      pulledCount > 0 ||
      deletedLocalCount > 0 ||
      deletedRemoteCount > 0 ||
      uploadedBlobs > 0 ||
      downloadedBlobs > 0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'syncedAt': syncedAt.toUtc().toIso8601String(),
    'mode': mode.name,
    'isAuto': isAuto,
    'httpRequests': httpRequests,
    'uploadedBlobs': uploadedBlobs,
    'downloadedBlobs': downloadedBlobs,
    'pushedCount': pushedCount,
    'pulledCount': pulledCount,
    'deletedLocalCount': deletedLocalCount,
    'deletedRemoteCount': deletedRemoteCount,
    'conflictResolvedCount': conflictResolvedCount,
    'skippedCount': skippedCount,
    if (warnings.isNotEmpty) 'warnings': warnings,
    if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
  };

  factory CloudSyncHistoryRecord.fromJson(Map<String, dynamic> json) {
    final modeName = (json['mode'] as String?) ?? 'merge';
    final mode = PromptLibrarySyncMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => PromptLibrarySyncMode.merge,
    );
    final rawItems = json['items'];
    final items = rawItems is List
        ? [
            for (final item in rawItems)
              if (item is Map)
                CloudSyncDiffItem.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const <CloudSyncDiffItem>[];
    final rawWarnings = json['warnings'];
    final warnings = rawWarnings is List
        ? rawWarnings.map((e) => e.toString()).toList(growable: false)
        : const <String>[];
    return CloudSyncHistoryRecord(
      id: (json['id'] as String?) ?? '',
      syncedAt: json['syncedAt'] is String
          ? (DateTime.tryParse(json['syncedAt'] as String)?.toUtc() ??
                DateTime.now().toUtc())
          : DateTime.now().toUtc(),
      mode: mode,
      isAuto: json['isAuto'] == true,
      httpRequests: (json['httpRequests'] as num?)?.toInt() ?? 0,
      uploadedBlobs: (json['uploadedBlobs'] as num?)?.toInt() ?? 0,
      downloadedBlobs: (json['downloadedBlobs'] as num?)?.toInt() ?? 0,
      pushedCount: (json['pushedCount'] as num?)?.toInt() ?? 0,
      pulledCount: (json['pulledCount'] as num?)?.toInt() ?? 0,
      deletedLocalCount: (json['deletedLocalCount'] as num?)?.toInt() ?? 0,
      deletedRemoteCount: (json['deletedRemoteCount'] as num?)?.toInt() ?? 0,
      conflictResolvedCount:
          (json['conflictResolvedCount'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skippedCount'] as num?)?.toInt() ?? 0,
      warnings: warnings,
      items: items,
    );
  }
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
  final List<CloudSyncDiffItem> items;
  final int skippedConflicts;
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
    this.items = const [],
    this.skippedConflicts = 0,
    required this.syncedAt,
  });

  int get totalPushed => scopes.values.fold(0, (acc, s) => acc + s.pushed);
  int get totalPulled => scopes.values.fold(0, (acc, s) => acc + s.pulled);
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

/// 会话本地文件指纹缓存（避免未变更会话重复读取 JSONL / 附件与 GZIP 压缩）
class SessionSyncFingerprint {
  final int jsonlSize;
  final int jsonlModifiedMs;
  final int? contextSize;
  final int? contextModifiedMs;
  final bool includeSessionImages;
  final String digest;
  final String fileName;
  final String? contentDigest;

  const SessionSyncFingerprint({
    required this.jsonlSize,
    required this.jsonlModifiedMs,
    this.contextSize,
    this.contextModifiedMs,
    required this.includeSessionImages,
    required this.digest,
    required this.fileName,
    this.contentDigest,
  });

  bool matches({
    required int jsonlSize,
    required int jsonlModifiedMs,
    int? contextSize,
    int? contextModifiedMs,
    required bool includeSessionImages,
  }) =>
      this.jsonlSize == jsonlSize &&
      this.jsonlModifiedMs == jsonlModifiedMs &&
      this.contextSize == contextSize &&
      this.contextModifiedMs == contextModifiedMs &&
      this.includeSessionImages == includeSessionImages;

  Map<String, dynamic> toJson() => {
    'jsonlSize': jsonlSize,
    'jsonlModifiedMs': jsonlModifiedMs,
    if (contextSize != null) 'contextSize': contextSize,
    if (contextModifiedMs != null) 'contextModifiedMs': contextModifiedMs,
    'includeSessionImages': includeSessionImages,
    'digest': digest,
    'fileName': fileName,
    if (contentDigest != null) 'contentDigest': contentDigest,
  };

  static SessionSyncFingerprint? fromJson(Map<String, dynamic> json) {
    final jsonlSize = (json['jsonlSize'] as num?)?.toInt();
    final jsonlModifiedMs = (json['jsonlModifiedMs'] as num?)?.toInt();
    final includeSessionImages = json['includeSessionImages'];
    final digest = json['digest'] as String?;
    final fileName = json['fileName'] as String?;
    if (jsonlSize == null ||
        jsonlModifiedMs == null ||
        includeSessionImages is! bool ||
        digest == null ||
        digest.isEmpty ||
        fileName == null ||
        fileName.isEmpty) {
      return null;
    }
    return SessionSyncFingerprint(
      jsonlSize: jsonlSize,
      jsonlModifiedMs: jsonlModifiedMs,
      contextSize: (json['contextSize'] as num?)?.toInt(),
      contextModifiedMs: (json['contextModifiedMs'] as num?)?.toInt(),
      includeSessionImages: includeSessionImages,
      digest: digest,
      fileName: fileName,
      contentDigest: json['contentDigest'] as String?,
    );
  }
}

/// 向量模型轻量摘要指纹缓存（避免未变更模型重复导出全量 Int8 向量与 GZIP 压缩）
class VectorSyncFingerprint {
  final String modelKey;
  final int count;
  final int latestUpdatedAtMs;
  final String summaryDigest;
  final String contentDigest;

  const VectorSyncFingerprint({
    required this.modelKey,
    required this.count,
    required this.latestUpdatedAtMs,
    required this.summaryDigest,
    required this.contentDigest,
  });

  bool matches({
    required int count,
    required int latestUpdatedAtMs,
    required String summaryDigest,
  }) =>
      this.count == count &&
      this.latestUpdatedAtMs == latestUpdatedAtMs &&
      this.summaryDigest == summaryDigest;

  Map<String, dynamic> toJson() => {
    'modelKey': modelKey,
    'count': count,
    'latestUpdatedAtMs': latestUpdatedAtMs,
    'summaryDigest': summaryDigest,
    'contentDigest': contentDigest,
  };

  static VectorSyncFingerprint? fromJson(Map<String, dynamic> json) {
    final modelKey = json['modelKey'] as String?;
    final count = (json['count'] as num?)?.toInt();
    final latestUpdatedAtMs = (json['latestUpdatedAtMs'] as num?)?.toInt();
    final summaryDigest = json['summaryDigest'] as String?;
    final contentDigest = json['contentDigest'] as String?;
    if (modelKey == null ||
        modelKey.isEmpty ||
        count == null ||
        latestUpdatedAtMs == null ||
        summaryDigest == null ||
        summaryDigest.isEmpty ||
        contentDigest == null ||
        contentDigest.isEmpty) {
      return null;
    }
    return VectorSyncFingerprint(
      modelKey: modelKey,
      count: count,
      latestUpdatedAtMs: latestUpdatedAtMs,
      summaryDigest: summaryDigest,
      contentDigest: contentDigest,
    );
  }
}

/// 自定义技能资源文件指纹缓存（避免未变更资源重复读盘哈希）
class SkillResourceFingerprint {
  final int sizeBytes;
  final int modifiedMs;
  final String sha256;

  const SkillResourceFingerprint({
    required this.sizeBytes,
    required this.modifiedMs,
    required this.sha256,
  });

  bool matches({required int sizeBytes, required int modifiedMs}) =>
      this.sizeBytes == sizeBytes && this.modifiedMs == modifiedMs;

  Map<String, dynamic> toJson() => {
    'sizeBytes': sizeBytes,
    'modifiedMs': modifiedMs,
    'sha256': sha256,
  };

  static SkillResourceFingerprint? fromJson(Map<String, dynamic> json) {
    final sizeBytes = (json['sizeBytes'] as num?)?.toInt();
    final modifiedMs = (json['modifiedMs'] as num?)?.toInt();
    final sha256 = json['sha256'] as String?;
    if (sizeBytes == null ||
        modifiedMs == null ||
        sha256 == null ||
        sha256.isEmpty) {
      return null;
    }
    return SkillResourceFingerprint(
      sizeBytes: sizeBytes,
      modifiedMs: modifiedMs,
      sha256: sha256,
    );
  }
}

/// 本地持久化的全域同步状态（各作用域游标、墓碑、已推指纹、3-Way 基线与每日请求预算计数）
class CloudSyncState {
  final DateTime? lastSyncAt;
  final int lastWorkerProtocolVersion;
  final Map<String, int> scopeRevisions;
  final Map<String, Map<String, DateTime>> scopeTombstones;
  final Map<String, Map<String, String>> pushedDocDigests;
  final Map<String, String> pushedDocUpdatedAt;

  /// 上次成功同步时保留的结构化文档基线（仅存 provider_profiles / preferences / agent_bundle），
  /// 用于双端独立编辑时的字段级 3-Way 无损合并。
  final Map<String, Map<String, Map<String, dynamic>>> baseDocPayloads;

  /// 本地最近一次观察到的配置文档摘要（键为 `scopeId:docKey`），用于精准识别哪项发生改动。
  final Map<String, String> localDocDigests;

  /// 本地配置文档真实发生修改的 UTC 时间戳（键为 `scopeId:docKey`），避免同步瞬间拿 nowUtc 冒充。
  final Map<String, String> localDocModifiedAt;

  final Map<String, SessionSyncFingerprint> sessionFingerprints;
  final Map<String, VectorSyncFingerprint> vectorFingerprints;
  final Map<String, SkillResourceFingerprint> skillResourceFingerprints;
  final String dailyRequestDate;
  final int dailyRequestCount;

  const CloudSyncState({
    this.lastSyncAt,
    this.lastWorkerProtocolVersion = 0,
    this.scopeRevisions = const {},
    this.scopeTombstones = const {},
    this.pushedDocDigests = const {},
    this.pushedDocUpdatedAt = const {},
    this.baseDocPayloads = const {},
    this.localDocDigests = const {},
    this.localDocModifiedAt = const {},
    this.sessionFingerprints = const {},
    this.vectorFingerprints = const {},
    this.skillResourceFingerprints = const {},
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
    Map<String, Map<String, Map<String, dynamic>>>? baseDocPayloads,
    Map<String, String>? localDocDigests,
    Map<String, String>? localDocModifiedAt,
    Map<String, SessionSyncFingerprint>? sessionFingerprints,
    Map<String, VectorSyncFingerprint>? vectorFingerprints,
    Map<String, SkillResourceFingerprint>? skillResourceFingerprints,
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
      baseDocPayloads: baseDocPayloads ?? this.baseDocPayloads,
      localDocDigests: localDocDigests ?? this.localDocDigests,
      localDocModifiedAt: localDocModifiedAt ?? this.localDocModifiedAt,
      sessionFingerprints: sessionFingerprints ?? this.sessionFingerprints,
      vectorFingerprints: vectorFingerprints ?? this.vectorFingerprints,
      skillResourceFingerprints:
          skillResourceFingerprints ?? this.skillResourceFingerprints,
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
    if (baseDocPayloads.isNotEmpty) 'baseDocPayloads': baseDocPayloads,
    if (localDocDigests.isNotEmpty) 'localDocDigests': localDocDigests,
    if (localDocModifiedAt.isNotEmpty) 'localDocModifiedAt': localDocModifiedAt,
    if (sessionFingerprints.isNotEmpty)
      'sessionFingerprints': {
        for (final e in sessionFingerprints.entries) e.key: e.value.toJson(),
      },
    if (vectorFingerprints.isNotEmpty)
      'vectorFingerprints': {
        for (final e in vectorFingerprints.entries) e.key: e.value.toJson(),
      },
    if (skillResourceFingerprints.isNotEmpty)
      'skillResourceFingerprints': {
        for (final e in skillResourceFingerprints.entries)
          e.key: e.value.toJson(),
      },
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
    final baseDocPayloads = <String, Map<String, Map<String, dynamic>>>{};
    final rawBasePayloads = json['baseDocPayloads'];
    if (rawBasePayloads is Map) {
      for (final scopeEntry in rawBasePayloads.entries) {
        if (scopeEntry.value is! Map) continue;
        final docs = <String, Map<String, dynamic>>{};
        for (final docEntry in (scopeEntry.value as Map).entries) {
          if (docEntry.value is Map) {
            docs[docEntry.key.toString()] = Map<String, dynamic>.from(
              docEntry.value as Map,
            );
          }
        }
        if (docs.isNotEmpty) {
          baseDocPayloads[scopeEntry.key.toString()] = docs;
        }
      }
    }
    final localDocDigests = <String, String>{};
    final rawLocalDigests = json['localDocDigests'];
    if (rawLocalDigests is Map) {
      for (final e in rawLocalDigests.entries) {
        localDocDigests[e.key.toString()] = e.value.toString();
      }
    }
    final localDocModifiedAt = <String, String>{};
    final rawLocalModified = json['localDocModifiedAt'];
    if (rawLocalModified is Map) {
      for (final e in rawLocalModified.entries) {
        localDocModifiedAt[e.key.toString()] = e.value.toString();
      }
    }
    final sessionFingerprints = <String, SessionSyncFingerprint>{};
    final rawSessionFp = json['sessionFingerprints'];
    if (rawSessionFp is Map) {
      for (final e in rawSessionFp.entries) {
        if (e.value is! Map) continue;
        final parsed = SessionSyncFingerprint.fromJson(
          Map<String, dynamic>.from(e.value as Map),
        );
        if (parsed != null) sessionFingerprints[e.key.toString()] = parsed;
      }
    }
    final vectorFingerprints = <String, VectorSyncFingerprint>{};
    final rawVectorFp = json['vectorFingerprints'];
    if (rawVectorFp is Map) {
      for (final e in rawVectorFp.entries) {
        if (e.value is! Map) continue;
        final parsed = VectorSyncFingerprint.fromJson(
          Map<String, dynamic>.from(e.value as Map),
        );
        if (parsed != null) vectorFingerprints[e.key.toString()] = parsed;
      }
    }
    final skillResourceFingerprints = <String, SkillResourceFingerprint>{};
    final rawSkillFp = json['skillResourceFingerprints'];
    if (rawSkillFp is Map) {
      for (final e in rawSkillFp.entries) {
        if (e.value is! Map) continue;
        final parsed = SkillResourceFingerprint.fromJson(
          Map<String, dynamic>.from(e.value as Map),
        );
        if (parsed != null) {
          skillResourceFingerprints[e.key.toString()] = parsed;
        }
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
      baseDocPayloads: baseDocPayloads,
      localDocDigests: localDocDigests,
      localDocModifiedAt: localDocModifiedAt,
      sessionFingerprints: sessionFingerprints,
      vectorFingerprints: vectorFingerprints,
      skillResourceFingerprints: skillResourceFingerprints,
      dailyRequestDate: (json['dailyRequestDate'] as String?) ?? '',
      dailyRequestCount: (json['dailyRequestCount'] as num?)?.toInt() ?? 0,
    );
  }
}
