import 'package:flutter/foundation.dart' show immutable, setEquals;
import 'package:novelai_harness/data/models/json_read_helpers.dart';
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
@immutable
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

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CloudSyncConfig &&
          endpoint == other.endpoint &&
          token == other.token &&
          namespace == other.namespace &&
          autoSyncEnabled == other.autoSyncEnabled &&
          autoSyncIntervalMinutes == other.autoSyncIntervalMinutes &&
          setEquals(enabledScopes, other.enabledScopes) &&
          syncSecretsE2ee == other.syncSecretsE2ee &&
          e2eePassphrase == other.e2eePassphrase &&
          includeSessionImages == other.includeSessionImages &&
          dailyRequestBudget == other.dailyRequestBudget;

  @override
  int get hashCode => Object.hash(
    endpoint,
    token,
    namespace,
    autoSyncEnabled,
    autoSyncIntervalMinutes,
    Object.hashAllUnordered(enabledScopes),
    syncSecretsE2ee,
    e2eePassphrase,
    includeSessionImages,
    dailyRequestBudget,
  );
}

/// Worker v2 通用文档行记录
@immutable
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
      revision: readJsonInt(json, 'revision'),
    );
  }
}
