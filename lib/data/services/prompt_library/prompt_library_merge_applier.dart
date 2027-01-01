import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';

/// 双向合并计划 (纯数据结构，供单元测试直接断言)
class PromptLibraryMergePlan {
  final List<RemotePromptEntryRecord> toPush;
  final List<RemotePromptEntryRecord> pulledActive;
  final List<RemotePromptEntryRecord> repairPreview;
  final Set<String> deletedLocalIds;
  final int deletedRemoteCount;
  final Map<String, DateTime> nextTombstones;

  const PromptLibraryMergePlan({
    required this.toPush,
    required this.pulledActive,
    required this.repairPreview,
    required this.deletedLocalIds,
    required this.deletedRemoteCount,
    required this.nextTombstones,
  });
}

/// 纯函数：计算本地与远端的双向增量合并计划
PromptLibraryMergePlan planPromptLibraryMerge({
  required List<PromptComboEntry> localEntries,
  required Map<String, LocalPreviewHashInfo> localImageHashes,
  Map<String, LocalPreviewHashInfo> localPathHashes = const {},
  required Map<String, DateTime> localTombstones,
  required List<RemotePromptEntryRecord> remoteRecords,
}) {
  final localMap = <String, PromptComboEntry>{
    for (final e in localEntries)
      if (e.id.trim().isNotEmpty) e.id: e,
  };
  final remoteMap = <String, RemotePromptEntryRecord>{
    for (final r in remoteRecords)
      if (r.id.trim().isNotEmpty) r.id: r,
  };

  final allIds = <String>{
    ...localMap.keys,
    ...localTombstones.keys,
    ...remoteMap.keys,
  };

  final toPush = <RemotePromptEntryRecord>[];
  final pulledActive = <RemotePromptEntryRecord>[];
  final repairPreview = <RemotePromptEntryRecord>[];
  final deletedLocalIds = <String>{};
  var deletedRemoteCount = 0;
  final nextTombstones = <String, DateTime>{};

  for (final id in allIds) {
    final local = localMap[id];
    final localTomb = local == null ? localTombstones[id] : null;
    final remote = remoteMap[id];
    final hasMissingManagedImage =
        local != null &&
        local.managedImagePaths.any(
          (path) =>
              !localPathHashes.containsKey(path) &&
              PromptLibraryPreviewAssetStore.looksLikeManagedPreviewPath(path),
        );

    if (hasMissingManagedImage) {
      // 本地托管图片缺失不代表用户删图：绝不推送 previewHash=null 覆盖远端，优先从远端修复。
      if (remote != null &&
          !remote.isDeleted &&
          remote.allReferencedImageHashes.isNotEmpty) {
        repairPreview.add(remote);
      }
      continue;
    }

    // 1. 仅本地存在
    if (remote == null) {
      if (local != null) {
        final img = localImageHashes[id];
        toPush.add(
          RemotePromptEntryRecord.fromLocalEntry(
            local,
            previewHash: img?.hash,
            previewExt: img?.ext,
            pathHashes: localPathHashes,
          ),
        );
      } else if (localTomb != null) {
        nextTombstones[id] = localTomb;
      }
      continue;
    }

    // 2. 仅远端存在
    if (local == null && localTomb == null) {
      if (remote.isDeleted) {
        nextTombstones[id] = remote.deletedAt!;
      } else {
        pulledActive.add(remote);
      }
      continue;
    }

    // 3. 两端均存在，按 UTC 时间戳比较
    final localMs = (local?.updatedAt ?? localTomb!)
        .toUtc()
        .millisecondsSinceEpoch;
    final remoteMs = remote.effectiveTimestamp.millisecondsSinceEpoch;

    if (localMs > remoteMs) {
      if (local != null) {
        final img = localImageHashes[id];
        toPush.add(
          RemotePromptEntryRecord.fromLocalEntry(
            local,
            previewHash: img?.hash,
            previewExt: img?.ext,
            pathHashes: localPathHashes,
          ),
        );
      } else if (localTomb != null) {
        if (!remote.isDeleted) {
          toPush.add(
            RemotePromptEntryRecord.tombstone(id: id, deletedAt: localTomb),
          );
          deletedRemoteCount++;
        }
        nextTombstones[id] = localTomb;
      }
    } else if (remoteMs > localMs) {
      if (remote.isDeleted) {
        if (local != null) {
          deletedLocalIds.add(id);
        }
        nextTombstones[id] = remote.deletedAt!;
      } else {
        pulledActive.add(remote);
      }
    } else {
      // 同毫秒平局处理
      if (local != null && remote.isDeleted) {
        deletedLocalIds.add(id);
        nextTombstones[id] = remote.deletedAt!;
      } else if (local == null && localTomb != null) {
        if (!remote.isDeleted) {
          toPush.add(
            RemotePromptEntryRecord.tombstone(id: id, deletedAt: localTomb),
          );
          deletedRemoteCount++;
        }
        nextTombstones[id] = localTomb;
      } else if (local != null && !remote.isDeleted) {
        if (_needsTieBreakRepair(
          local,
          remote,
          localImageHashes[id],
          localPathHashes,
        )) {
          repairPreview.add(remote);
        }
      }
    }
  }

  return PromptLibraryMergePlan(
    toPush: toPush,
    pulledActive: pulledActive,
    repairPreview: repairPreview,
    deletedLocalIds: deletedLocalIds,
    deletedRemoteCount: deletedRemoteCount,
    nextTombstones: nextTombstones,
  );
}

bool _needsTieBreakRepair(
  PromptComboEntry local,
  RemotePromptEntryRecord remote,
  LocalPreviewHashInfo? img,
  Map<String, LocalPreviewHashInfo> localPathHashes,
) {
  final missingPreview = img == null && remote.previewHash != null;
  final missingRefs =
      remote.preciseReferences.isNotEmpty &&
      local.preciseReferences.length != remote.preciseReferences.length;
  final missingVibes =
      remote.vibeReferences.isNotEmpty &&
      local.vibeReferences.length != remote.vibeReferences.length;
  final missingRefFiles = local.preciseReferences.any(
    (r) => !localPathHashes.containsKey(r.imagePath.trim()),
  );
  final seriesDiff =
      remote.series.trim().isNotEmpty &&
      local.series.trim() != remote.series.trim();
  final linkedDiff =
      remote.linkedEntryIds.isNotEmpty &&
      local.linkedEntryIds.length != remote.linkedEntryIds.length;
  final charDiff =
      remote.characterPrompts.isNotEmpty &&
      local.characterPrompts.length != remote.characterPrompts.length;
  final styleParamsDiff =
      remote.styleParams != null && local.styleParams != remote.styleParams;
  return missingPreview ||
      missingRefs ||
      missingVibes ||
      missingRefFiles ||
      seriesDiff ||
      linkedDiff ||
      charDiff ||
      styleParamsDiff;
}

/// 词库合并结果组装器：纯内存地将合并计划与已解析的本地图片路径映射应用到词条列表。
///
/// 保持原有条目顺序不变，将远端新增条目按 `updatedAt` 倒序前置插入，并支持预览/参考图修复回填。
class PromptLibraryMergeApplier {
  const PromptLibraryMergeApplier();

  /// 将双向合并计划应用到本地词条列表。
  List<PromptComboEntry> applyMergePlan({
    required List<PromptComboEntry> localEntries,
    required PromptLibraryMergePlan plan,
    required Map<String, String> hashToLocalPath,
    bool preserveLocalStyleParamsWhenRemoteEmpty = false,
  }) {
    final pulledById = <String, RemotePromptEntryRecord>{
      for (final record in plan.pulledActive) record.id: record,
    };
    final repairById = <String, RemotePromptEntryRecord>{
      for (final record in plan.repairPreview) record.id: record,
    };

    final mergedEntries = <PromptComboEntry>[];
    final existingIds = <String>{};

    for (final local in localEntries) {
      if (plan.deletedLocalIds.contains(local.id)) continue;
      existingIds.add(local.id);

      final pulled = pulledById[local.id];
      if (pulled != null) {
        final effectivePulled =
            preserveLocalStyleParamsWhenRemoteEmpty &&
                local.hasStyleParams &&
                pulled.isStyle &&
                pulled.styleParams == null
            ? pulled.withStyleParams(local.styleParams)
            : pulled;
        mergedEntries.add(_materializeRemote(effectivePulled, hashToLocalPath));
        continue;
      }

      final repaired = repairById[local.id];
      if (repaired != null) {
        mergedEntries.add(
          CloudSyncTransport.hydrateRepairedPromptComboEntry(
            local: local,
            repaired: repaired,
            hashToLocalPath: hashToLocalPath,
          ),
        );
        continue;
      }

      mergedEntries.add(local);
    }

    final prepended = CloudSyncTransport.buildPrependedRemotePromptComboEntries(
      pulledActive: plan.pulledActive,
      existingIds: existingIds,
      hashToLocalPath: hashToLocalPath,
    );

    return [...prepended, ...mergedEntries];
  }

  /// 将强制拉取得到的远端活跃词条转换为本地词条列表。
  List<PromptComboEntry> applyForcePull({
    required List<RemotePromptEntryRecord> activeRemote,
    required Map<String, String> hashToLocalPath,
    List<PromptComboEntry> previousLocalEntries = const [],
    bool preserveLocalStyleParamsWhenRemoteEmpty = false,
  }) {
    final localStyleParamsById = preserveLocalStyleParamsWhenRemoteEmpty
        ? <String, PromptLibraryStyleParams>{
            for (final entry in previousLocalEntries)
              if (entry.hasStyleParams) entry.id: entry.styleParams!,
          }
        : const <String, PromptLibraryStyleParams>{};
    return activeRemote
        .map((record) {
          final fallbackStyleParams =
              preserveLocalStyleParamsWhenRemoteEmpty &&
                  record.isStyle &&
                  record.styleParams == null
              ? localStyleParamsById[record.id]
              : null;
          final effectiveRecord = fallbackStyleParams != null
              ? record.withStyleParams(fallbackStyleParams)
              : record;
          return _materializeRemote(effectiveRecord, hashToLocalPath);
        })
        .toList(growable: false);
  }

  PromptComboEntry _materializeRemote(
    RemotePromptEntryRecord remote,
    Map<String, String> hashToLocalPath,
  ) {
    final previewPath = remote.previewHash != null
        ? hashToLocalPath[remote.previewHash!]
        : null;
    return remote.toLocalEntry(
      previewImagePath: previewPath,
      resolveImagePath: (hash) => hashToLocalPath[hash],
    );
  }
}
