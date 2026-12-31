import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_config_models.dart';
import 'package:novelai_harness/data/models/cloud_sync/cloudflare_worker_bundle.dart';

/// 线上 Cloudflare Worker 与客户端内置配套版本的比对状态
enum CloudSyncWorkerVersionStatus {
  /// 尚未检查或无法解析线上版本
  unknown,

  /// 线上版本、协议与源码指纹均与客户端内置版本一致
  upToDate,

  /// 线上版本过旧或存在代码/指纹差异，可一键升级
  updateAvailable,

  /// 线上版本高于当前客户端内置版本（应升级客户端，避免降级覆写）
  remoteNewer,
}

/// 线上 Worker 与当前客户端内置配套版本的详细比对结果
@immutable
class CloudSyncWorkerVersionCheck {
  final CloudSyncWorkerVersionStatus status;
  final int remoteProtocolVersion;
  final String remoteVersion;
  final String remoteBuildHash;
  final int bundledProtocolVersion;
  final String bundledVersion;
  final String bundledBuildHash;

  const CloudSyncWorkerVersionCheck({
    required this.status,
    required this.remoteProtocolVersion,
    required this.remoteVersion,
    required this.remoteBuildHash,
    this.bundledProtocolVersion = CloudflareWorkerBundle.protocolVersion,
    this.bundledVersion = CloudflareWorkerBundle.workerVersion,
    this.bundledBuildHash = CloudflareWorkerBundle.workerBuildHash,
  });

  bool get needsUpgrade =>
      status == CloudSyncWorkerVersionStatus.updateAvailable;
  bool get isUpToDate => status == CloudSyncWorkerVersionStatus.upToDate;
  bool get isRemoteNewer => status == CloudSyncWorkerVersionStatus.remoteNewer;

  /// 解析并比较语义化版本号（如 `2.1.0` vs `2.0.0`），无法解析时返回 `null`。
  static int? compareSemver(String a, String b) {
    final pa = _parseSemver(a);
    final pb = _parseSemver(b);
    if (pa == null || pb == null) return null;
    for (var i = 0; i < 3; i++) {
      final diff = pa[i].compareTo(pb[i]);
      if (diff != 0) return diff;
    }
    return 0;
  }

  static List<int>? _parseSemver(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final match = RegExp(r'^(\d+)\.(\d+)(?:\.(\d+))?').firstMatch(cleaned);
    if (match == null) return null;
    return <int>[
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3) ?? '0'),
    ];
  }

  /// 按协议版本 -> SemVer 版本号 -> 源码构建指纹三层优先级评估更新状态。
  factory CloudSyncWorkerVersionCheck.evaluate({
    required int remoteProtocolVersion,
    required String remoteVersion,
    required String remoteBuildHash,
    int bundledProtocolVersion = CloudflareWorkerBundle.protocolVersion,
    String bundledVersion = CloudflareWorkerBundle.workerVersion,
    String bundledBuildHash = CloudflareWorkerBundle.workerBuildHash,
  }) {
    final normalizedVersion = remoteVersion.trim();
    final normalizedHash = remoteBuildHash.trim().toLowerCase();
    final targetHash = bundledBuildHash.trim().toLowerCase();

    final CloudSyncWorkerVersionStatus status;
    if (remoteProtocolVersion <= 0 && normalizedVersion.isEmpty) {
      status = CloudSyncWorkerVersionStatus.unknown;
    } else if (remoteProtocolVersion < bundledProtocolVersion) {
      status = CloudSyncWorkerVersionStatus.updateAvailable;
    } else if (remoteProtocolVersion > bundledProtocolVersion) {
      status = CloudSyncWorkerVersionStatus.remoteNewer;
    } else if (normalizedVersion.isEmpty && normalizedHash.isEmpty) {
      // 仅记录了历史协议版本（如旧版同步状态），尚未通过 /api/health 探测过 Worker 版本与指纹。
      status = CloudSyncWorkerVersionStatus.unknown;
    } else {
      final cmp = compareSemver(normalizedVersion, bundledVersion);
      if (cmp == null) {
        status = CloudSyncWorkerVersionStatus.updateAvailable;
      } else if (cmp < 0) {
        status = CloudSyncWorkerVersionStatus.updateAvailable;
      } else if (cmp > 0) {
        status = CloudSyncWorkerVersionStatus.remoteNewer;
      } else if (normalizedHash.isEmpty || normalizedHash != targetHash) {
        status = CloudSyncWorkerVersionStatus.updateAvailable;
      } else {
        status = CloudSyncWorkerVersionStatus.upToDate;
      }
    }

    return CloudSyncWorkerVersionCheck(
      status: status,
      remoteProtocolVersion: remoteProtocolVersion,
      remoteVersion: normalizedVersion,
      remoteBuildHash: normalizedHash,
      bundledProtocolVersion: bundledProtocolVersion,
      bundledVersion: bundledVersion,
      bundledBuildHash: targetHash,
    );
  }
}

/// 单个作用域的健康统计
@immutable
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
      revision: readJsonInt(json, 'revision'),
      activeCount: readJsonInt(json, 'activeCount'),
      tombstoneCount: readJsonInt(json, 'tombstoneCount'),
    );
  }
}

/// 云端健康检查响应（兼容 v1 与 v2 Worker）
@immutable
class CloudSyncHealth {
  final int protocolVersion;
  final String workerVersion;
  final String workerBuildHash;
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
    this.workerBuildHash = '',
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

  bool get supportsPromptStyleParams =>
      capabilities.contains('prompt_style_params');

  CloudSyncWorkerVersionCheck get versionCheck =>
      CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: protocolVersion,
        remoteVersion: workerVersion,
        remoteBuildHash: workerBuildHash,
      );

  factory CloudSyncHealth.fromJson(Map<String, dynamic> json) {
    final protocolVersion = readJsonInt(json, 'protocolVersion', 1);
    final workerVersion = (json['workerVersion'] as String?)?.trim() ?? '1.x';
    final workerBuildHash = (json['workerBuildHash'] as String?)?.trim() ?? '';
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
      workerBuildHash: workerBuildHash,
      capabilities: capabilities,
      namespace: json['namespace'] as String? ?? 'default',
      revision: readJsonInt(json, 'revision'),
      activeEntries: readJsonInt(json, 'activeEntries'),
      tombstoneEntries: readJsonInt(json, 'tombstoneEntries'),
      blobCount:
          readJsonNullableInt(json, 'blobCount') ??
          readJsonInt(json, 'imageCount'),
      blobBytes:
          readJsonNullableInt(json, 'blobBytes') ??
          readJsonInt(json, 'imageBytes'),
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
