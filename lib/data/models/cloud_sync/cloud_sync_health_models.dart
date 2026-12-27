import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_config_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';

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
        if (entry.value case final Map<Object?, Object?> rawScope
            when scope != null) {
          scopes[scope] = CloudSyncScopeHealth.fromJson(
            Map<String, dynamic>.from(rawScope),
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
