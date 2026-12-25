import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync_codecs.dart';

/// 结构化文档字段级 3-Way 自动合并结果。
class CloudSyncStructuredMergeResult {
  const CloudSyncStructuredMergeResult({
    required this.mergedPayload,
    required this.resolvedAutomatically,
    required this.needsPush,
    required this.needsLocalApply,
    this.unresolvedFields = const [],
  });

  /// 合并后的完整文档载荷。
  final Map<String, dynamic> mergedPayload;

  /// 是否已完全无冲突消解（无需弹窗或跳过）。
  final bool resolvedAutomatically;

  /// 合并结果是否与远端不同（需要推送回云端）。
  final bool needsPush;

  /// 合并结果是否与本地不同（需要写回本地配置）。
  final bool needsLocalApply;

  /// 仍无法自动消解的冲突字段键名列表。
  final List<String> unresolvedFields;
}

/// 跨端同步的结构化 3-Way 合并与前后顺序裁决引擎（纯函数、无 IO 副作用）。
///
/// 职责：
/// 1. 结合本地真实修改时间与服务端时钟偏移，安全判断双端修改是否存在明确先后顺序；
/// 2. 对配置类文档（通用偏好、供应商档案、HTTP MCP、语义检索、Agent 预设/工具）执行字段级 3-Way 合并；
/// 3. 对 LLM 供应商的 `models` 列表按 `model.id` 键控合并，杜绝“拉取一次模型列表有新模型就整卡冲突”。
abstract final class CloudSyncMergeEngine {
  /// 只有当双端真实修改时间差达到该阈值时，才允许仅凭先后顺序自动裁决同字段冲突，
  /// 避免极短时间并发编辑或轻微时钟抖动造成误覆盖。
  static const Duration sequentialOrderThreshold = Duration(seconds: 5);

  /// 服务端时钟偏移超过该阈值才修正本地时间，过滤普通网络往返抖动。
  static const int minClockOffsetCalibrationMs = 2000;

  /// 计算客户端到服务端的时钟偏移（ms）：`adjustedLocalMs = localMs + offsetMs`。
  static int computeClockOffsetMs({
    required DateTime? serverTimeUtc,
    required DateTime clientNowUtc,
  }) {
    if (serverTimeUtc == null) return 0;
    final delta =
        serverTimeUtc.toUtc().millisecondsSinceEpoch -
        clientNowUtc.toUtc().millisecondsSinceEpoch;
    return delta.abs() >= minClockOffsetCalibrationMs ? delta : 0;
  }

  /// 将本地时间戳按服务端时钟偏移换算到服务端时间基准。
  static DateTime? calibrateLocalTimestamp(
    DateTime? localUtc,
    int clockOffsetMs,
  ) {
    if (localUtc == null) return null;
    if (clockOffsetMs == 0) return localUtc.toUtc();
    return DateTime.fromMillisecondsSinceEpoch(
      localUtc.toUtc().millisecondsSinceEpoch + clockOffsetMs,
      isUtc: true,
    );
  }

  /// 判断“编辑 vs 编辑”冲突能否安全地按前后顺序自动裁决为上传或下载。
  ///
  /// - 编辑 vs 删除冲突永远返回 null（保守留给用户确认，防止误删数据）；
  /// - 缺少可靠本地修改时间戳或时间差小于 [sequentialOrderThreshold] 返回 null。
  static CloudSyncDiffAction? resolveEditConflictByOrder({
    required DateTime? localUpdatedAt,
    required DateTime? remoteUpdatedAt,
    required bool hasLocal,
    required bool remoteDeleted,
    required bool hasReliableLocalTimestamp,
    int clockOffsetMs = 0,
  }) {
    if (!hasLocal || remoteDeleted) return null;
    if (!hasReliableLocalTimestamp) return null;
    final calibratedLocal = calibrateLocalTimestamp(
      localUpdatedAt,
      clockOffsetMs,
    );
    if (calibratedLocal == null || remoteUpdatedAt == null) return null;
    final lMs = calibratedLocal.millisecondsSinceEpoch;
    final rMs = remoteUpdatedAt.toUtc().millisecondsSinceEpoch;
    if ((lMs - rMs).abs() < sequentialOrderThreshold.inMilliseconds) {
      return null;
    }
    return lMs > rMs
        ? CloudSyncDiffAction.upload
        : CloudSyncDiffAction.download;
  }

  /// 通用 Map 字段级 3-Way 合并（支持有/无共同祖先 base，以及时间先后顺序消解）。
  static CloudSyncStructuredMergeResult mergeMapThreeWay({
    required Map<String, dynamic>? base,
    required Map<String, dynamic> local,
    required Map<String, dynamic> remote,
    DateTime? localUpdatedAt,
    DateTime? remoteUpdatedAt,
    bool hasReliableLocalTimestamp = false,
    int clockOffsetMs = 0,
  }) {
    final calibratedLocal = calibrateLocalTimestamp(
      localUpdatedAt,
      clockOffsetMs,
    );
    final lMs = calibratedLocal?.millisecondsSinceEpoch;
    final rMs = remoteUpdatedAt?.toUtc().millisecondsSinceEpoch;
    final canOrderByTime =
        hasReliableLocalTimestamp &&
        lMs != null &&
        rMs != null &&
        (lMs - rMs).abs() >= sequentialOrderThreshold.inMilliseconds;
    final localIsNewer = canOrderByTime && lMs > rMs;

    final allKeys = <String>{
      if (base != null) ...base.keys,
      ...local.keys,
      ...remote.keys,
    };
    final merged = <String, dynamic>{};
    final unresolved = <String>[];

    for (final key in allKeys) {
      final hasLocal = local.containsKey(key);
      final hasRemote = remote.containsKey(key);
      final localVal = local[key];
      final remoteVal = remote[key];

      if (hasLocal == hasRemote &&
          (!hasLocal || _jsonEquals(localVal, remoteVal))) {
        if (hasLocal) merged[key] = _deepClone(localVal);
        continue;
      }

      if (base != null) {
        final hasBase = base.containsKey(key);
        final baseVal = base[key];
        final localChanged =
            hasLocal != hasBase ||
            (hasLocal && !_jsonEquals(localVal, baseVal));
        final remoteChanged =
            hasRemote != hasBase ||
            (hasRemote && !_jsonEquals(remoteVal, baseVal));

        if (!localChanged && remoteChanged) {
          if (hasRemote) merged[key] = _deepClone(remoteVal);
          continue;
        }
        if (localChanged && !remoteChanged) {
          if (hasLocal) merged[key] = _deepClone(localVal);
          continue;
        }
      }

      // 两端均修改了同一字段（或缺少共同祖先 base）
      if (canOrderByTime) {
        if (localIsNewer) {
          if (hasLocal) merged[key] = _deepClone(localVal);
        } else {
          if (hasRemote) merged[key] = _deepClone(remoteVal);
        }
      } else {
        unresolved.add(key);
        final fallbackLocal = lMs == null || rMs == null || lMs >= rMs;
        if (fallbackLocal) {
          if (hasLocal) merged[key] = _deepClone(localVal);
        } else {
          if (hasRemote) merged[key] = _deepClone(remoteVal);
        }
      }
    }

    final mergedDigest = CloudSyncCodecs.stableJsonDigest(merged);
    final localDigest = CloudSyncCodecs.stableJsonDigest(local);
    final remoteDigest = CloudSyncCodecs.stableJsonDigest(remote);

    return CloudSyncStructuredMergeResult(
      mergedPayload: merged,
      resolvedAutomatically: unresolved.isEmpty,
      needsPush: mergedDigest != remoteDigest,
      needsLocalApply: mergedDigest != localDigest,
      unresolvedFields: List.unmodifiable(unresolved),
    );
  }

  /// LLM 供应商档案专享 3-Way 合并：
  /// - 标量字段走字段级 3-Way 合并（拉取模型列表与切换当前模型互不冲突）；
  /// - `models` 列表按 `model.id` 键控合并，双方拉取/新增的新模型自动保留、单侧删除按祖先精确判定、
  ///   同模型参数走嵌套字段级 3-Way 合并。
  static CloudSyncStructuredMergeResult mergeLlmProvider({
    required Map<String, dynamic>? base,
    required Map<String, dynamic> local,
    required Map<String, dynamic> remote,
    DateTime? localUpdatedAt,
    DateTime? remoteUpdatedAt,
    bool hasReliableLocalTimestamp = false,
    int clockOffsetMs = 0,
  }) {
    Map<String, dynamic> withoutModels(Map<String, dynamic> src) => {
      for (final e in src.entries)
        if (e.key != 'models') e.key: e.value,
    };

    final scalarResult = mergeMapThreeWay(
      base: base != null ? withoutModels(base) : null,
      local: withoutModels(local),
      remote: withoutModels(remote),
      localUpdatedAt: localUpdatedAt,
      remoteUpdatedAt: remoteUpdatedAt,
      hasReliableLocalTimestamp: hasReliableLocalTimestamp,
      clockOffsetMs: clockOffsetMs,
    );

    final modelsResult = _mergeModelLists(
      baseRaw: base?['models'],
      localRaw: local['models'],
      remoteRaw: remote['models'],
      localUpdatedAt: localUpdatedAt,
      remoteUpdatedAt: remoteUpdatedAt,
      hasReliableLocalTimestamp: hasReliableLocalTimestamp,
      clockOffsetMs: clockOffsetMs,
    );

    final merged = Map<String, dynamic>.from(scalarResult.mergedPayload)
      ..['models'] = modelsResult.models;

    // 保证 activeModelId 指向合并后模型列表中的有效项
    final activeId = (merged['activeModelId'] as String?)?.trim() ?? '';
    if (modelsResult.models.isNotEmpty) {
      final hasActive = modelsResult.models.any((m) => m['id'] == activeId);
      if (!hasActive) {
        merged['activeModelId'] = modelsResult.models.first['id'] ?? '';
      }
    }

    final unresolved = [
      ...scalarResult.unresolvedFields,
      ...modelsResult.unresolvedFields,
    ];
    final mergedDigest = CloudSyncCodecs.stableJsonDigest(merged);
    final localDigest = CloudSyncCodecs.stableJsonDigest(local);
    final remoteDigest = CloudSyncCodecs.stableJsonDigest(remote);

    return CloudSyncStructuredMergeResult(
      mergedPayload: merged,
      resolvedAutomatically: unresolved.isEmpty,
      needsPush: mergedDigest != remoteDigest,
      needsLocalApply: mergedDigest != localDigest,
      unresolvedFields: List.unmodifiable(unresolved),
    );
  }

  static ({List<Map<String, dynamic>> models, List<String> unresolvedFields})
  _mergeModelLists({
    required Object? baseRaw,
    required Object? localRaw,
    required Object? remoteRaw,
    DateTime? localUpdatedAt,
    DateTime? remoteUpdatedAt,
    required bool hasReliableLocalTimestamp,
    required int clockOffsetMs,
  }) {
    final baseList = _extractModelList(baseRaw);
    final localList = _extractModelList(localRaw);
    final remoteList = _extractModelList(remoteRaw);

    final baseById = {for (final m in baseList) m['id'] as String: m};
    final localById = {for (final m in localList) m['id'] as String: m};
    final remoteById = {for (final m in remoteList) m['id'] as String: m};

    final calibratedLocal = calibrateLocalTimestamp(
      localUpdatedAt,
      clockOffsetMs,
    );
    final lMs = calibratedLocal?.millisecondsSinceEpoch;
    final rMs = remoteUpdatedAt?.toUtc().millisecondsSinceEpoch;
    final remoteIsNewer =
        hasReliableLocalTimestamp &&
        lMs != null &&
        rMs != null &&
        rMs > lMs + sequentialOrderThreshold.inMilliseconds;

    // 顺序骨架以较新侧（默认本地）为准，并追加另一侧新增的模型
    final orderedIds = <String>[];
    final seenIds = <String>{};
    final primaryList = remoteIsNewer ? remoteList : localList;
    final secondaryList = remoteIsNewer ? localList : remoteList;
    for (final m in primaryList) {
      final id = m['id'] as String;
      if (seenIds.add(id)) orderedIds.add(id);
    }
    for (final m in secondaryList) {
      final id = m['id'] as String;
      if (seenIds.add(id)) orderedIds.add(id);
    }

    final mergedModels = <Map<String, dynamic>>[];
    final unresolved = <String>[];

    for (final id in orderedIds) {
      final baseM = baseById[id];
      final localM = localById[id];
      final remoteM = remoteById[id];

      if (localM != null && remoteM != null) {
        if (_jsonEquals(localM, remoteM)) {
          mergedModels.add(_deepCloneMap(localM));
          continue;
        }
        final mMerge = mergeMapThreeWay(
          base: baseM,
          local: localM,
          remote: remoteM,
          localUpdatedAt: localUpdatedAt,
          remoteUpdatedAt: remoteUpdatedAt,
          hasReliableLocalTimestamp: hasReliableLocalTimestamp,
          clockOffsetMs: clockOffsetMs,
        );
        mergedModels.add(mMerge.mergedPayload);
        if (!mMerge.resolvedAutomatically) {
          for (final f in mMerge.unresolvedFields) {
            unresolved.add('models.$id.$f');
          }
        }
      } else if (localM != null && remoteM == null) {
        if (baseM == null) {
          // 本地新增（或在线拉取出的新模型）-> 保留
          mergedModels.add(_deepCloneMap(localM));
        } else if (!_jsonEquals(localM, baseM)) {
          // 远端删除但本地修改过 -> 保守保留本地
          mergedModels.add(_deepCloneMap(localM));
        }
        // 否则本地未改动、远端已删除 -> 尊重远端删除
      } else if (localM == null && remoteM != null) {
        if (baseM == null) {
          // 云端新增（另一台设备拉取出的新模型）-> 保留
          mergedModels.add(_deepCloneMap(remoteM));
        } else if (!_jsonEquals(remoteM, baseM)) {
          // 本地删除但远端修改过 -> 保守保留云端
          mergedModels.add(_deepCloneMap(remoteM));
        }
        // 否则远端未改动、本地已删除 -> 尊重本地删除
      }
    }

    return (models: mergedModels, unresolvedFields: unresolved);
  }

  static List<Map<String, dynamic>> _extractModelList(Object? raw) {
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = (map['id'] as String?)?.trim() ?? '';
      if (id.isEmpty || !seen.add(id)) continue;
      map['id'] = id;
      out.add(map);
    }
    return out;
  }

  static bool _jsonEquals(Object? a, Object? b) =>
      CloudSyncCodecs.stableJsonDigest(a) ==
      CloudSyncCodecs.stableJsonDigest(b);

  static Map<String, dynamic> _deepCloneMap(Map<String, dynamic> src) => {
    for (final e in src.entries) e.key: _deepClone(e.value),
  };

  static Object? _deepClone(Object? value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final e in value.entries) e.key.toString(): _deepClone(e.value),
      };
    }
    if (value is List) {
      return [for (final item in value) _deepClone(item)];
    }
    return value;
  }
}
