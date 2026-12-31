import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/core/utils/json_read_helpers.dart';

/// 会话本地文件指纹缓存（避免未变更会话重复读取 JSONL / 附件与 GZIP 压缩）
@immutable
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
    final jsonlSize = readJsonNullableInt(json, 'jsonlSize');
    final jsonlModifiedMs = readJsonNullableInt(json, 'jsonlModifiedMs');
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
      contextSize: readJsonNullableInt(json, 'contextSize'),
      contextModifiedMs: readJsonNullableInt(json, 'contextModifiedMs'),
      includeSessionImages: includeSessionImages,
      digest: digest,
      fileName: fileName,
      contentDigest: json['contentDigest'] as String?,
    );
  }
}

/// 向量模型轻量摘要指纹缓存（避免未变更模型重复导出全量 Int8 向量与 GZIP 压缩）
@immutable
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
    final count = readJsonNullableInt(json, 'count');
    final latestUpdatedAtMs = readJsonNullableInt(json, 'latestUpdatedAtMs');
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
@immutable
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
    final sizeBytes = readJsonNullableInt(json, 'sizeBytes');
    final modifiedMs = readJsonNullableInt(json, 'modifiedMs');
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
@immutable
class CloudSyncState {
  final DateTime? lastSyncAt;
  final int lastWorkerProtocolVersion;
  final String lastWorkerVersion;
  final String lastWorkerBuildHash;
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
    this.lastWorkerVersion = '',
    this.lastWorkerBuildHash = '',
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
    String? lastWorkerVersion,
    String? lastWorkerBuildHash,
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
      lastWorkerVersion: lastWorkerVersion ?? this.lastWorkerVersion,
      lastWorkerBuildHash: lastWorkerBuildHash ?? this.lastWorkerBuildHash,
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
    if (lastWorkerVersion.isNotEmpty) 'lastWorkerVersion': lastWorkerVersion,
    if (lastWorkerBuildHash.isNotEmpty)
      'lastWorkerBuildHash': lastWorkerBuildHash,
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
        if (e.value case final num rev) {
          scopeRevisions[e.key.toString()] = rev.toInt();
        }
      }
    }
    final scopeTombstones = <String, Map<String, DateTime>>{};
    final rawTombs = json['scopeTombstones'];
    if (rawTombs is Map<Object?, Object?>) {
      for (final scopeEntry in rawTombs.entries) {
        if (scopeEntry.value case final Map<Object?, Object?> scopeMap) {
          final map = <String, DateTime>{};
          for (final item in scopeMap.entries) {
            if (item.value case final String iso) {
              final dt = DateTime.tryParse(iso)?.toUtc();
              if (dt != null) map[item.key.toString()] = dt;
            }
          }
          scopeTombstones[scopeEntry.key.toString()] = map;
        }
      }
    }
    final pushedDocDigests = <String, Map<String, String>>{};
    final rawDigests = json['pushedDocDigests'];
    if (rawDigests is Map<Object?, Object?>) {
      for (final scopeEntry in rawDigests.entries) {
        if (scopeEntry.value case final Map<Object?, Object?> scopeMap) {
          pushedDocDigests[scopeEntry.key.toString()] = {
            for (final item in scopeMap.entries)
              item.key.toString(): item.value.toString(),
          };
        }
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
    if (rawBasePayloads is Map<Object?, Object?>) {
      for (final scopeEntry in rawBasePayloads.entries) {
        if (scopeEntry.value case final Map<Object?, Object?> scopeMap) {
          final docs = <String, Map<String, dynamic>>{};
          for (final docEntry in scopeMap.entries) {
            if (docEntry.value case final Map<Object?, Object?> docMap) {
              docs[docEntry.key.toString()] = Map<String, dynamic>.from(docMap);
            }
          }
          if (docs.isNotEmpty) {
            baseDocPayloads[scopeEntry.key.toString()] = docs;
          }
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
    if (rawSessionFp is Map<Object?, Object?>) {
      for (final e in rawSessionFp.entries) {
        if (e.value case final Map<Object?, Object?> rawMap) {
          final parsed = SessionSyncFingerprint.fromJson(
            Map<String, dynamic>.from(rawMap),
          );
          if (parsed != null) sessionFingerprints[e.key.toString()] = parsed;
        }
      }
    }
    final vectorFingerprints = <String, VectorSyncFingerprint>{};
    final rawVectorFp = json['vectorFingerprints'];
    if (rawVectorFp is Map<Object?, Object?>) {
      for (final e in rawVectorFp.entries) {
        if (e.value case final Map<Object?, Object?> rawMap) {
          final parsed = VectorSyncFingerprint.fromJson(
            Map<String, dynamic>.from(rawMap),
          );
          if (parsed != null) vectorFingerprints[e.key.toString()] = parsed;
        }
      }
    }
    final skillResourceFingerprints = <String, SkillResourceFingerprint>{};
    final rawSkillFp = json['skillResourceFingerprints'];
    if (rawSkillFp is Map<Object?, Object?>) {
      for (final e in rawSkillFp.entries) {
        if (e.value case final Map<Object?, Object?> rawMap) {
          final parsed = SkillResourceFingerprint.fromJson(
            Map<String, dynamic>.from(rawMap),
          );
          if (parsed != null) {
            skillResourceFingerprints[e.key.toString()] = parsed;
          }
        }
      }
    }
    return CloudSyncState(
      lastSyncAt: lastSyncAt,
      lastWorkerProtocolVersion: readJsonInt(json, 'lastWorkerProtocolVersion'),
      lastWorkerVersion: (json['lastWorkerVersion'] as String?)?.trim() ?? '',
      lastWorkerBuildHash:
          (json['lastWorkerBuildHash'] as String?)?.trim() ?? '',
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
      dailyRequestCount: readJsonInt(json, 'dailyRequestCount'),
    );
  }
}
