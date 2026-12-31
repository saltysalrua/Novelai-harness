import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_health_models.dart';

/// Cloudflare Worker 部署/升级的阶段标识（供 UI 本地化展示）
enum CloudflareWorkerDeployStage {
  loadingAccounts,
  inspectingWorker,
  checkingRemoteVersion,
  ensuringSubdomain,
  preparingDatabase,
  uploadingScript,
  enablingSubdomain,
  verifyingHealth,
}

/// Cloudflare 账号摘要
@immutable
class CloudflareAccountInfo {
  final String id;
  final String name;

  const CloudflareAccountInfo({required this.id, required this.name});

  factory CloudflareAccountInfo.fromJson(Map<String, dynamic> json) {
    return CloudflareAccountInfo(
      id: (json['id'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
    );
  }
}

/// Cloudflare Worker 脚本摘要
@immutable
class CloudflareWorkerScriptInfo {
  final String id;
  final DateTime? modifiedOn;

  const CloudflareWorkerScriptInfo({required this.id, this.modifiedOn});

  factory CloudflareWorkerScriptInfo.fromJson(Map<String, dynamic> json) {
    final modifiedRaw = json['modified_on'] as String?;
    return CloudflareWorkerScriptInfo(
      id: (json['id'] as String?)?.trim() ?? '',
      modifiedOn: modifiedRaw != null
          ? DateTime.tryParse(modifiedRaw)?.toUtc()
          : null,
    );
  }
}

/// Cloudflare D1 数据库摘要
@immutable
class CloudflareD1DatabaseInfo {
  final String uuid;
  final String name;
  final DateTime? createdAt;

  const CloudflareD1DatabaseInfo({
    required this.uuid,
    required this.name,
    this.createdAt,
  });

  factory CloudflareD1DatabaseInfo.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created_at'] as String?;
    return CloudflareD1DatabaseInfo(
      uuid: (json['uuid'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
      createdAt: createdRaw != null
          ? DateTime.tryParse(createdRaw)?.toUtc()
          : null,
    );
  }
}

/// 单个 Worker 绑定项摘要
@immutable
class CloudflareWorkerBindingInfo {
  final String name;
  final String type;
  final String? databaseId;

  const CloudflareWorkerBindingInfo({
    required this.name,
    required this.type,
    this.databaseId,
  });

  bool get isD1 => type == 'd1' || type == 'd1_database';
  bool get isSecret => type == 'secret_text';

  factory CloudflareWorkerBindingInfo.fromJson(Map<String, dynamic> json) {
    final dbId =
        (json['database_id'] as String?)?.trim() ??
        (json['id'] as String?)?.trim();
    return CloudflareWorkerBindingInfo(
      name: (json['name'] as String?)?.trim() ?? '',
      type: (json['type'] as String?)?.trim() ?? '',
      databaseId: (dbId != null && dbId.isNotEmpty) ? dbId : null,
    );
  }
}

/// 线上既有 Worker 的配置摘要
@immutable
class CloudflareWorkerSettingsInfo {
  final String scriptName;
  final String? compatibilityDate;
  final List<CloudflareWorkerBindingInfo> bindings;

  const CloudflareWorkerSettingsInfo({
    required this.scriptName,
    this.compatibilityDate,
    this.bindings = const <CloudflareWorkerBindingInfo>[],
  });

  CloudflareWorkerBindingInfo? get syncDbBinding {
    for (final b in bindings) {
      if (b.name == 'DB' && b.isD1) return b;
    }
    return null;
  }

  bool get hasSyncDbBinding => syncDbBinding != null;

  bool get hasSyncTokenSecret =>
      bindings.any((b) => b.name == 'SYNC_TOKEN' && b.isSecret);

  factory CloudflareWorkerSettingsInfo.fromJson(
    String scriptName,
    Map<String, dynamic> json,
  ) {
    final rawBindings = json['bindings'];
    final bindings = <CloudflareWorkerBindingInfo>[];
    if (rawBindings is List) {
      for (final item in rawBindings) {
        if (item is Map<String, dynamic>) {
          bindings.add(CloudflareWorkerBindingInfo.fromJson(item));
        } else if (item is Map<Object?, Object?>) {
          bindings.add(
            CloudflareWorkerBindingInfo.fromJson(
              Map<String, dynamic>.from(item),
            ),
          );
        }
      }
    }
    final compat = (json['compatibility_date'] as String?)?.trim();
    return CloudflareWorkerSettingsInfo(
      scriptName: scriptName,
      compatibilityDate: (compat != null && compat.isNotEmpty) ? compat : null,
      bindings: List<CloudflareWorkerBindingInfo>.unmodifiable(bindings),
    );
  }
}

/// 指定 Cloudflare 账号下的 Workers / D1 / Subdomain 概览
@immutable
class CloudflareAccountOverview {
  final String accountId;
  final String? workersSubdomain;
  final List<CloudflareWorkerScriptInfo> scripts;
  final List<CloudflareD1DatabaseInfo> databases;
  final bool canListDatabases;

  const CloudflareAccountOverview({
    required this.accountId,
    this.workersSubdomain,
    this.scripts = const <CloudflareWorkerScriptInfo>[],
    this.databases = const <CloudflareD1DatabaseInfo>[],
    this.canListDatabases = true,
  });
}

/// 仅本机保存的 Cloudflare 部署辅助配置（绝不进入云同步作用域）
@immutable
class CloudflareDeployProfile {
  final String apiToken;
  final String accountId;
  final String scriptName;
  final String databaseName;
  final bool saveTokenLocally;

  const CloudflareDeployProfile({
    this.apiToken = '',
    this.accountId = '',
    this.scriptName = '',
    this.databaseName = 'prompt_library_sync',
    this.saveTokenLocally = false,
  });
}

/// Worker 升级或首次部署的结果摘要
@immutable
class CloudflareWorkerDeployResult {
  final String accountId;
  final String scriptName;
  final String? endpoint;
  final String? syncToken;
  final String? databaseId;
  final String? databaseName;
  final bool createdNewDatabase;
  final CloudSyncHealth? health;
  final List<String> warnings;

  const CloudflareWorkerDeployResult({
    required this.accountId,
    required this.scriptName,
    this.endpoint,
    this.syncToken,
    this.databaseId,
    this.databaseName,
    this.createdNewDatabase = false,
    this.health,
    this.warnings = const <String>[],
  });
}

/// Cloudflare Worker REST API 调用与安全校验异常
class CloudflareWorkerDeployException implements Exception {
  final String message;
  final int? statusCode;
  final int? apiErrorCode;

  const CloudflareWorkerDeployException(
    this.message, {
    this.statusCode,
    this.apiErrorCode,
  });

  @override
  String toString() => message;
}
