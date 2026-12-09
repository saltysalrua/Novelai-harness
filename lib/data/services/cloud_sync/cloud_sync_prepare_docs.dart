part of '../cloud_sync_service.dart';

/// 阶段一预览作用域准备：会话历史 / 向量缓存与通用文档作用域求解器
extension _CloudSyncPrepareDocsExt on CloudSyncService {
  Future<_PreparedDocScope> _prepareSessionsScope({
    required CloudSyncConfig config,
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required SessionLogService sessionLog,
    required CloudSyncState state,
    required List<String> warnings,
  }) async {
    final scopeId = CloudSyncScope.sessions.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final sessions = await sessionLog.listSessions();
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final localSessionBlobs = <String, CloudPendingBlob>{};
    final sessionTitles = <String, String>{};

    for (final info in sessions) {
      sessionTitles['session:${info.id}'] = info.title;
      final exported = await sessionLog.exportSessionFiles(info.id);
      if (exported == null) continue;
      final processed = CloudSyncCodecs.processSessionImages(
        exported.jsonl,
        includeImages: config.includeSessionImages,
      );
      final blobHashes = <String>[];
      for (final b in processed.blobs) {
        if (b.bytes.length <= CloudSyncService._maxBlobBytes) {
          localSessionBlobs[b.hash] = b;
          blobHashes.add(b.hash);
        }
      }
      final archiveContent = <String, dynamic>{
        'fileName': exported.fileName,
        'jsonl': processed.jsonl,
        if (exported.contextJson != null) 'contextJson': exported.contextJson,
      };
      final rawJsonLen = utf8.encode(jsonEncode(archiveContent)).length;
      Map<String, dynamic> payload;
      if (rawJsonLen <= CloudSyncService._inlineSessionLimitBytes) {
        payload = {
          'sessionId': info.id,
          'fileName': exported.fileName,
          'inline': true,
          'jsonl': processed.jsonl,
          if (exported.contextJson != null) 'contextJson': exported.contextJson,
        };
      } else {
        final gzBytes = CloudSyncCodecs.gzipJson(archiveContent);
        if (gzBytes.length > CloudSyncService._maxBlobBytes) {
          warnings.add('会话 ${info.title} 体积超过 8 MiB，已跳过云同步');
          continue;
        }
        final gzHash = CloudSyncCodecs.sha256Bytes(gzBytes);
        localSessionBlobs[gzHash] = CloudPendingBlob(
          hash: gzHash,
          bytes: gzBytes,
          ext: 'gz',
          mimeType: 'application/gzip',
        );
        blobHashes.add(gzHash);
        payload = {
          'sessionId': info.id,
          'fileName': exported.fileName,
          'inline': false,
          'archiveBlobHash': gzHash,
        };
      }
      final key = 'session:${info.id}';
      final digest = CloudSyncCodecs.stableJsonDigest({
        'payload': payload,
        'blobs': blobHashes,
      });
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        blobHashes: blobHashes.toSet().toList(growable: false),
        updatedAt: exported.modifiedAt,
      );
      currentDigests[key] = digest;
    }

    return _buildPreparedDocScope(
      scope: CloudSyncScope.sessions,
      mode: mode,
      usedCursor: usedCursor,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: Map<String, DateTime>.from(
        state.scopeTombstones[scopeId] ?? const {},
      ),
      remoteDocs: remoteDocs,
      localBlobs: localSessionBlobs,
      localSessions: sessions,
      remoteDigestOf: (d) => CloudSyncCodecs.stableJsonDigest({
        'payload': d.payload,
        'blobs': d.blobHashes,
      }),
      describeItem: (key, local, remote) {
        final title =
            sessionTitles[key] ??
            (local?.payload['fileName'] as String?) ??
            (remote?.payload['fileName'] as String?) ??
            key.replaceFirst('session:', '');
        return (
          title: title,
          subtitle: 'Agent 对话会话',
          localSummary: local != null ? '本地会话' : null,
          remoteSummary: remote != null && !remote.isDeleted ? '云端会话' : null,
          fieldDiffs: const [],
        );
      },
    );
  }

  Future<_PreparedDocScope> _prepareVectorsScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required PromptLibraryVectorService vectorSvc,
    required CloudSyncState state,
    required DateTime nowUtc,
    required List<String> warnings,
  }) async {
    final scopeId = CloudSyncScope.libraryVectors.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final localModelVectors = await vectorSvc.exportAllModelVectors();
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final localVecBlobs = <String, CloudPendingBlob>{};

    for (final entry in localModelVectors.entries) {
      final modelKey = entry.key;
      final records = entry.value;
      if (records.isEmpty) continue;
      final docKey = CloudSyncCodecs.modelKeyDocKey(modelKey);
      final contentDigest = CloudSyncCodecs.stableJsonDigest(records);
      final gzBytes = CloudSyncCodecs.gzipJson({
        'modelKey': modelKey,
        'records': records,
      });
      if (gzBytes.length > CloudSyncService._maxBlobBytes) {
        warnings.add('向量索引 $modelKey 压缩后超过 8 MiB，已跳过云同步');
        continue;
      }
      final blobHash = CloudSyncCodecs.sha256Bytes(gzBytes);
      localVecBlobs[blobHash] = CloudPendingBlob(
        hash: blobHash,
        bytes: gzBytes,
        ext: 'gz',
        mimeType: 'application/gzip',
      );
      final latestTsMs = records.fold<int>(
        0,
        (maxTs, r) => ((r['updatedAt'] as num?)?.toInt() ?? 0) > maxTs
            ? ((r['updatedAt'] as num?)?.toInt() ?? 0)
            : maxTs,
      );
      final updatedAt = latestTsMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(latestTsMs, isUtc: true)
          : nowUtc;
      localDocs[docKey] = CloudSyncDocumentRecord(
        docKey: docKey,
        payload: {
          'modelKey': modelKey,
          'count': records.length,
          'blobHash': blobHash,
          'contentDigest': contentDigest,
        },
        blobHashes: [blobHash],
        updatedAt: updatedAt,
      );
      currentDigests[docKey] = contentDigest;
    }

    return _buildPreparedDocScope(
      scope: CloudSyncScope.libraryVectors,
      mode: mode,
      usedCursor: usedCursor,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: Map<String, DateTime>.from(
        state.scopeTombstones[scopeId] ?? const {},
      ),
      remoteDocs: remoteDocs,
      localBlobs: localVecBlobs,
      remoteDigestOf: (d) =>
          (d.payload['contentDigest'] as String?) ??
          CloudSyncCodecs.stableJsonDigest(d.payload),
      describeItem: (key, local, remote) {
        final mk =
            (local?.payload['modelKey'] as String?) ??
            (remote?.payload['modelKey'] as String?) ??
            key;
        return (
          title: mk,
          subtitle: '语义向量索引',
          localSummary: local != null ? '${local.payload['count'] ?? 0} 条向量' : null,
          remoteSummary: remote != null && !remote.isDeleted
              ? '${remote.payload['count'] ?? 0} 条向量'
              : null,
          fieldDiffs: const [],
        );
      },
    );
  }

  _PreparedDocScope _buildPreparedDocScope({
    required CloudSyncScope scope,
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int remoteRev,
    required int? prevCursor,
    required Map<String, CloudSyncDocumentRecord> localDocs,
    required Map<String, String> currentDigests,
    required Map<String, String> prevDigests,
    required Map<String, DateTime> baseTombstones,
    required List<CloudSyncDocumentRecord> remoteDocs,
    Map<String, CloudPendingBlob> localBlobs = const {},
    Map<String, LocalPreviewHashInfo> localPathHashes = const {},
    Map<String, String> hashToLocalPath = const {},
    List<PromptInboxItem> localInbox = const [],
    List<SessionInfo> localSessions = const [],
    String Function(CloudSyncDocumentRecord)? remoteDigestOf,
    required ({
      String title,
      String subtitle,
      String? localSummary,
      String? remoteSummary,
      List<CloudSyncFieldDiff> fieldDiffs,
    }) Function(
      String key,
      CloudSyncDocumentRecord? local,
      CloudSyncDocumentRecord? remote,
    )
    describeItem,
  }) {
    final remoteMap = {for (final d in remoteDocs) d.docKey: d};
    final allKeys = <String>{
      ...localDocs.keys,
      ...baseTombstones.keys,
      ...remoteMap.keys,
    };
    final items = <_PreparedDocItem>[];
    final passiveRemoteTombstones = <String, DateTime>{};

    for (final key in allKeys) {
      final local = localDocs[key];
      final localTomb = local == null ? baseTombstones[key] : null;
      final remote = remoteMap[key];

      if (local == null &&
          localTomb == null &&
          remote != null &&
          remote.isDeleted) {
        passiveRemoteTombstones[key] = remote.deletedAt!;
        continue;
      }

      final remoteDigest = remote != null && !remote.isDeleted
          ? (remoteDigestOf != null
                ? remoteDigestOf(remote)
                : CloudSyncCodecs.stableJsonDigest(remote.payload))
          : null;
      final outcome = _classifyThreeWay(
        mode: mode,
        usedCursor: usedCursor,
        hasLocal: local != null,
        localDigest: currentDigests[key],
        localTombstone: localTomb,
        hasRemote: remote != null,
        remoteDigest: remoteDigest,
        remoteDeleted: remote?.isDeleted ?? false,
        prevDigest: prevDigests[key],
      );
      if (outcome == _ThreeWayOutcome.noop) continue;

      final desc = describeItem(key, local, remote);
      final action = _outcomeToDiffAction(outcome);
      final defRes = _defaultResolutionForOutcome(
        outcome: outcome,
        localUpdatedAt: local?.updatedAt ?? localTomb,
        remoteUpdatedAt: remote?.effectiveTimestamp,
        hasLocal: local != null,
        remoteDeleted: remote?.isDeleted ?? false,
      );

      items.add(
        _PreparedDocItem(
          docKey: key,
          localDoc: local,
          localDigest: currentDigests[key],
          localTombstone: localTomb,
          remoteDoc: remote,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(scope, key),
            scope: scope,
            itemKey: key,
            title: desc.title,
            subtitle: desc.subtitle,
            action: action,
            localSummary: desc.localSummary ?? (localTomb != null ? '本地已删除' : null),
            remoteSummary:
                desc.remoteSummary ?? (remote?.isDeleted == true ? '云端已删除' : null),
            fieldDiffs: desc.fieldDiffs,
            localUpdatedAt: local?.updatedAt ?? localTomb,
            remoteUpdatedAt: remote?.effectiveTimestamp,
            defaultResolution: defRes,
          ),
        ),
      );
    }

    return _PreparedDocScope(
      scope: scope,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: baseTombstones,
      passiveRemoteTombstones: passiveRemoteTombstones,
      items: items,
      localBlobs: localBlobs,
      localPathHashes: localPathHashes,
      hashToLocalPath: hashToLocalPath,
      localInbox: localInbox,
      localSessions: localSessions,
    );
  }

  _ResolvedDocScope _resolveDocScope({
    required _PreparedDocScope scope,
    required PromptLibrarySyncMode mode,
    required DateTime nowUtc,
    required CloudSyncResolution Function(CloudSyncDiffItem) resolveFor,
    required List<CloudSyncDiffItem> recordedItems,
    required VoidCallback onSkippedConflict,
  }) {
    final toPush = <CloudSyncDocumentRecord>[];
    final pulledActive = <CloudSyncDocumentRecord>[];
    final deletedLocalKeys = <String>{};
    var deletedRemoteCount = 0;
    var hadSkippedRemote = false;

    final nextTombs = Map<String, DateTime>.from(scope.baseTombstones)
      ..addAll(scope.passiveRemoteTombstones);
    final nextDigests = Map<String, String>.from(
      mode == PromptLibrarySyncMode.forcePull
          ? const <String, String>{}
          : scope.prevDigests,
    );
    if (mode != PromptLibrarySyncMode.forcePull) {
      for (final entry in scope.currentDigests.entries) {
        final hasItem = scope.items.any((i) => i.docKey == entry.key);
        if (!hasItem) nextDigests[entry.key] = entry.value;
      }
    }

    for (final item in scope.items) {
      final res = resolveFor(item.diffItem);
      recordedItems.add(item.diffItem.copyWith(appliedResolution: res));
      if (res == CloudSyncResolution.skip) {
        if (item.diffItem.isConflict) onSkippedConflict();
        if (item.remoteDoc != null) hadSkippedRemote = true;
        continue;
      }
      if (res == CloudSyncResolution.keepLocal) {
        if (item.localDoc != null) {
          final pushTs = item.diffItem.isConflict
              ? _ensurePushTimestampBeatsRemote(
                  nowUtc,
                  item.remoteDoc?.effectiveTimestamp,
                )
              : item.localDoc!.updatedAt;
          toPush.add(
            CloudSyncDocumentRecord(
              docKey: item.docKey,
              payload: item.localDoc!.payload,
              blobHashes: item.localDoc!.blobHashes,
              updatedAt: pushTs,
            ),
          );
          nextTombs.remove(item.docKey);
          if (item.localDigest != null) {
            nextDigests[item.docKey] = item.localDigest!;
          }
        } else {
          final delTs = _ensurePushTimestampBeatsRemote(
            item.localTombstone ?? nowUtc,
            item.remoteDoc?.effectiveTimestamp,
          );
          toPush.add(
            CloudSyncDocumentRecord.tombstone(
              docKey: item.docKey,
              deletedAt: delTs,
            ),
          );
          deletedRemoteCount++;
          nextTombs[item.docKey] = delTs;
          nextDigests.remove(item.docKey);
        }
      } else {
        // keepRemote
        final remote = item.remoteDoc;
        if (remote != null && !remote.isDeleted) {
          pulledActive.add(remote);
          nextTombs.remove(item.docKey);
          nextDigests[item.docKey] = scope.scope == CloudSyncScope.libraryVectors
              ? ((remote.payload['contentDigest'] as String?) ??
                    CloudSyncCodecs.stableJsonDigest(remote.payload))
              : scope.scope == CloudSyncScope.sessions
              ? CloudSyncCodecs.stableJsonDigest({
                  'payload': remote.payload,
                  'blobs': remote.blobHashes,
                })
              : CloudSyncCodecs.stableJsonDigest(remote.payload);
        } else {
          if (item.localDoc != null) deletedLocalKeys.add(item.docKey);
          if (remote?.deletedAt != null) {
            nextTombs[item.docKey] = remote!.deletedAt!;
          }
          nextDigests.remove(item.docKey);
        }
      }
    }

    if (mode == PromptLibrarySyncMode.forcePush) {
      final pushedKeys = {for (final d in toPush) d.docKey};
      for (final entry in scope.localDocs.entries) {
        if (pushedKeys.contains(entry.key)) continue;
        toPush.add(entry.value);
        nextDigests[entry.key] = scope.currentDigests[entry.key]!;
      }
      nextTombs.clear();
    }

    return _ResolvedDocScope(
      toPush: toPush,
      pulledActive: pulledActive,
      deletedLocalKeys: deletedLocalKeys,
      deletedRemoteCount: deletedRemoteCount,
      nextTombstones: nextTombs,
      nextDigests: nextDigests,
      hadSkippedRemote: hadSkippedRemote,
    );
  }

  /// 旧版 v1 Worker 优雅降级同步
}
