import 'package:flutter/foundation.dart' show immutable;
import 'package:novelai_harness/data/models/cloud_sync/cloud_sync_config_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';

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
@immutable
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
@immutable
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
  final bool isLocalDeleted;
  final bool isRemoteDeleted;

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
    this.isLocalDeleted = false,
    this.isRemoteDeleted = false,
  });

  bool get isConflict => action == CloudSyncDiffAction.conflict;

  CloudSyncDiffItem copyWith({
    CloudSyncDiffAction? action,
    String? localSummary,
    String? remoteSummary,
    List<CloudSyncFieldDiff>? fieldDiffs,
    CloudSyncResolution? defaultResolution,
    CloudSyncResolution? appliedResolution,
    bool? isLocalDeleted,
    bool? isRemoteDeleted,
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
      isLocalDeleted: isLocalDeleted ?? this.isLocalDeleted,
      isRemoteDeleted: isRemoteDeleted ?? this.isRemoteDeleted,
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
    if (isLocalDeleted) 'isLocalDeleted': true,
    if (isRemoteDeleted) 'isRemoteDeleted': true,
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
    final localSummary = json['localSummary'] as String?;
    final remoteSummary = json['remoteSummary'] as String?;
    return CloudSyncDiffItem(
      id: (json['id'] as String?) ?? '',
      scope:
          CloudSyncScope.fromId(json['scope'] as String?) ??
          CloudSyncScope.preferences,
      itemKey: (json['itemKey'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
      action: CloudSyncDiffAction.fromId(json['action'] as String?),
      localSummary: localSummary,
      remoteSummary: remoteSummary,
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
      isLocalDeleted: json['isLocalDeleted'] is bool
          ? json['isLocalDeleted'] as bool
          : localSummary == '本地已删除',
      isRemoteDeleted: json['isRemoteDeleted'] is bool
          ? json['isRemoteDeleted'] as bool
          : remoteSummary == '云端已删除',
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
