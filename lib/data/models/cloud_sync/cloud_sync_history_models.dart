import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_config_models.dart';
import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_diff_models.dart';
import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_health_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';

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
