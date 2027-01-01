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
    int concurrency = CloudSyncTransport.defaultFileIoConcurrency,
  }) async {
    final scopeId = CloudSyncScope.sessions.id;
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final sessions = await sessionLog.listSessions();
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final sessionTitles = <String, String>{};
    final sessionInfoByDocKey = <String, SessionInfo>{};
    final preparedFingerprints = <String, SessionSyncFingerprint>{};
    final remoteMap = {for (final d in remoteDocs) d.docKey: d};

    final preparedSessions = await CloudSyncTransport.runBounded(
      sessions,
      (info, _) => _prepareSingleSession(
        info: info,
        config: config,
        sessionLog: sessionLog,
        state: state,
        prevDigests: prevDigests,
        remoteMap: remoteMap,
      ),
      concurrency: concurrency,
    );

    for (final prepared in preparedSessions) {
      sessionTitles[prepared.key] = prepared.info.title;
      sessionInfoByDocKey[prepared.key] = prepared.info;
      if (prepared.warning != null) warnings.add(prepared.warning!);
      if (prepared.localDoc != null) {
        localDocs[prepared.key] = prepared.localDoc!;
      }
      if (prepared.digest != null) {
        currentDigests[prepared.key] = prepared.digest!;
      }
      if (prepared.fingerprint != null) {
        preparedFingerprints[prepared.key] = prepared.fingerprint!;
      }
    }

    final remoteDigestInputs = <String, Object?>{
      for (final d in remoteDocs)
        if (!d.isDeleted)
          d.docKey: {'payload': d.payload, 'blobs': d.blobHashes},
    };
    final precomputedRemoteDigests =
        await CloudSyncCodecs.stableJsonDigestBatchAsync(remoteDigestInputs);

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
      localSessions: sessions,
      sessionInfoByDocKey: sessionInfoByDocKey,
      sessionFingerprints: preparedFingerprints,
      remoteDigestOf: (d) =>
          precomputedRemoteDigests[d.docKey] ??
          CloudSyncCodecs.stableJsonDigest({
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

  Future<
    ({
      String key,
      SessionInfo info,
      CloudSyncDocumentRecord? localDoc,
      String? digest,
      SessionSyncFingerprint? fingerprint,
      String? warning,
    })
  >
  _prepareSingleSession({
    required SessionInfo info,
    required CloudSyncConfig config,
    required SessionLogService sessionLog,
    required CloudSyncState state,
    required Map<String, String> prevDigests,
    required Map<String, CloudSyncDocumentRecord> remoteMap,
  }) async {
    final key = 'session:${info.id}';
    final jsonlStat = await File(info.filePath).stat();
    if (jsonlStat.type != FileSystemEntityType.file) {
      return (
        key: key,
        info: info,
        localDoc: null,
        digest: null,
        fingerprint: null,
        warning: null,
      );
    }
    final jsonlSize = jsonlStat.size;
    final jsonlModifiedMs = jsonlStat.modified.toUtc().millisecondsSinceEpoch;

    int? ctxSize;
    int? ctxModifiedMs;
    final ctxStat = await File('${info.filePath}.context.json').stat();
    if (ctxStat.type == FileSystemEntityType.file) {
      ctxSize = ctxStat.size;
      ctxModifiedMs = ctxStat.modified.toUtc().millisecondsSinceEpoch;
    }

    final cached = state.sessionFingerprints[key];
    if (cached != null &&
        cached.matches(
          jsonlSize: jsonlSize,
          jsonlModifiedMs: jsonlModifiedMs,
          contextSize: ctxSize,
          contextModifiedMs: ctxModifiedMs,
          includeSessionImages: config.includeSessionImages,
        ) &&
        prevDigests[key] == cached.digest) {
      return (
        key: key,
        info: info,
        localDoc: CloudSyncDocumentRecord(
          docKey: key,
          payload: {
            'sessionId': info.id,
            'fileName': cached.fileName,
            '_deferred': true,
          },
          updatedAt: jsonlStat.modified.toUtc(),
        ),
        digest: cached.digest,
        fingerprint: cached,
        warning: null,
      );
    }

    final extAtts = <SessionExternalAttachmentMeta>[];
    final exported = await sessionLog.exportSessionFiles(
      info.id,
      filePath: info.filePath,
      includeImages: config.includeSessionImages,
      externalAttachmentsOut: config.includeSessionImages ? extAtts : null,
    );
    if (exported == null) {
      return (
        key: key,
        info: info,
        localDoc: null,
        digest: null,
        fingerprint: null,
        warning: null,
      );
    }
    final processed = await CloudSyncCodecs.processSessionImagesAsync(
      exported.jsonl,
      includeImages: config.includeSessionImages,
      collectBlobs: false,
    );
    final blobHashes = <String>[
      for (final meta in extAtts)
        if (meta.sizeBytes <= CloudSyncService._maxBlobBytes) meta.hash,
      for (final meta in processed.blobMetas)
        if (meta.sizeBytes <= CloudSyncService._maxBlobBytes) meta.hash,
    ];
    final archiveContent = <String, dynamic>{
      'fileName': exported.fileName,
      'jsonl': processed.jsonl,
      if (exported.contextJson != null) 'contextJson': exported.contextJson,
    };
    final encodedArchive = await jsonEncodeIsolated(archiveContent);
    final rawJsonLen = utf8.encode(encodedArchive).length;
    if (rawJsonLen <= CloudSyncService._inlineSessionLimitBytes) {
      final payload = <String, dynamic>{
        'sessionId': info.id,
        'fileName': exported.fileName,
        'inline': true,
        'jsonl': processed.jsonl,
        if (exported.contextJson != null) 'contextJson': exported.contextJson,
      };
      final digest = await CloudSyncCodecs.stableJsonDigestAsync({
        'payload': payload,
        'blobs': blobHashes,
      });
      return (
        key: key,
        info: info,
        localDoc: CloudSyncDocumentRecord(
          docKey: key,
          payload: payload,
          blobHashes: blobHashes.toSet().toList(growable: false),
          updatedAt: exported.modifiedAt,
        ),
        digest: digest,
        fingerprint: SessionSyncFingerprint(
          jsonlSize: jsonlSize,
          jsonlModifiedMs: jsonlModifiedMs,
          contextSize: ctxSize,
          contextModifiedMs: ctxModifiedMs,
          includeSessionImages: config.includeSessionImages,
          digest: digest,
          fileName: exported.fileName,
        ),
        warning: null,
      );
    }

    final contentDigest = await CloudSyncCodecs.stableJsonDigestAsync({
      'archive': archiveContent,
      'blobs': blobHashes,
    });
    if (cached != null &&
        cached.includeSessionImages == config.includeSessionImages &&
        cached.contentDigest == contentDigest &&
        prevDigests[key] == cached.digest) {
      return (
        key: key,
        info: info,
        localDoc: CloudSyncDocumentRecord(
          docKey: key,
          payload: {
            'sessionId': info.id,
            'fileName': exported.fileName,
            'inline': false,
            '_deferred': true,
          },
          updatedAt: exported.modifiedAt,
        ),
        digest: cached.digest,
        fingerprint: SessionSyncFingerprint(
          jsonlSize: jsonlSize,
          jsonlModifiedMs: jsonlModifiedMs,
          contextSize: ctxSize,
          contextModifiedMs: ctxModifiedMs,
          includeSessionImages: config.includeSessionImages,
          digest: cached.digest,
          fileName: exported.fileName,
          contentDigest: contentDigest,
        ),
        warning: null,
      );
    }

    final remoteDoc = remoteMap[key];
    if (remoteDoc != null &&
        !remoteDoc.isDeleted &&
        remoteDoc.payload['inline'] == false) {
      final gzBytes = await CloudSyncCodecs.gzipJsonAsync(archiveContent);
      if (gzBytes.length > CloudSyncService._maxBlobBytes) {
        return (
          key: key,
          info: info,
          localDoc: null,
          digest: null,
          fingerprint: null,
          warning: '会话 ${info.title} 体积超过 8 MiB，已跳过云同步',
        );
      }
      final gzHash = await CloudSyncCodecs.sha256BytesAsync(gzBytes);
      final allBlobHashes = [...blobHashes, gzHash];
      final payload = <String, dynamic>{
        'sessionId': info.id,
        'fileName': exported.fileName,
        'inline': false,
        'archiveBlobHash': gzHash,
      };
      final digest = await CloudSyncCodecs.stableJsonDigestAsync({
        'payload': payload,
        'blobs': allBlobHashes,
      });
      return (
        key: key,
        info: info,
        localDoc: CloudSyncDocumentRecord(
          docKey: key,
          payload: {...payload, '_deferred': true},
          blobHashes: allBlobHashes.toSet().toList(growable: false),
          updatedAt: exported.modifiedAt,
        ),
        digest: digest,
        fingerprint: SessionSyncFingerprint(
          jsonlSize: jsonlSize,
          jsonlModifiedMs: jsonlModifiedMs,
          contextSize: ctxSize,
          contextModifiedMs: ctxModifiedMs,
          includeSessionImages: config.includeSessionImages,
          digest: digest,
          fileName: exported.fileName,
          contentDigest: contentDigest,
        ),
        warning: null,
      );
    }

    return (
      key: key,
      info: info,
      localDoc: CloudSyncDocumentRecord(
        docKey: key,
        payload: {
          'sessionId': info.id,
          'fileName': exported.fileName,
          'inline': false,
          '_deferred': true,
        },
        updatedAt: exported.modifiedAt,
      ),
      digest: 'deferred:$contentDigest',
      fingerprint: null,
      warning: null,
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
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final summaries = await vectorSvc.listModelVectorSummaries();
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final vectorSummariesByDocKey = <String, VectorModelSummary>{};
    final preparedFingerprints = <String, VectorSyncFingerprint>{};

    for (final entry in summaries.entries) {
      final modelKey = entry.key;
      final summary = entry.value;
      if (summary.count <= 0) continue;
      final docKey = CloudSyncCodecs.modelKeyDocKey(modelKey);
      vectorSummariesByDocKey[docKey] = summary;

      final cached = state.vectorFingerprints[docKey];
      late final String contentDigest;
      if (cached != null &&
          cached.matches(
            count: summary.count,
            latestUpdatedAtMs: summary.latestUpdatedAtMs,
            summaryDigest: summary.summaryDigest,
          ) &&
          prevDigests[docKey] == cached.contentDigest) {
        contentDigest = cached.contentDigest;
        preparedFingerprints[docKey] = cached;
      } else {
        final records = await vectorSvc.exportModelVectors(modelKey);
        if (records.isEmpty) continue;
        contentDigest = await CloudSyncCodecs.stableJsonDigestAsync(records);
        preparedFingerprints[docKey] = VectorSyncFingerprint(
          modelKey: modelKey,
          count: summary.count,
          latestUpdatedAtMs: summary.latestUpdatedAtMs,
          summaryDigest: summary.summaryDigest,
          contentDigest: contentDigest,
        );
      }

      final updatedAt = summary.latestUpdatedAtMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(
              summary.latestUpdatedAtMs,
              isUtc: true,
            )
          : nowUtc;
      localDocs[docKey] = CloudSyncDocumentRecord(
        docKey: docKey,
        payload: {
          'modelKey': modelKey,
          'count': summary.count,
          'contentDigest': contentDigest,
        },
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
      vectorSummariesByDocKey: vectorSummariesByDocKey,
      vectorFingerprints: preparedFingerprints,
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
          localSummary: local != null
              ? '${local.payload['count'] ?? 0} 条向量'
              : null,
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
    Map<String, CloudSyncDocumentRecord>? remoteDocsMapOverride,
    Set<String> factoryDefaultKeys = const {},
    bool preferRemoteOnFirstFactoryDefaultTie = false,
    Map<String, CloudPendingBlob> localBlobs = const {},
    Map<String, LocalPreviewHashInfo> localPathHashes = const {},
    Map<String, String> hashToLocalPath = const {},
    Map<String, PromptPreviewHashCacheEntry> hashCache = const {},
    List<PromptInboxItem> localInbox = const [],
    List<SessionInfo> localSessions = const [],
    Map<String, SessionInfo> sessionInfoByDocKey = const {},
    Map<String, SessionSyncFingerprint> sessionFingerprints = const {},
    Map<String, VectorModelSummary> vectorSummariesByDocKey = const {},
    Map<String, VectorSyncFingerprint> vectorFingerprints = const {},
    Map<String, SkillResourceFingerprint> skillResourceFingerprints = const {},
    Map<String, ({Skill skill, String relPath, String ext})>
        skillResourceSourcesByHash =
        const {},
    Map<String, Map<String, dynamic>> baseDocPayloads = const {},
    Map<String, bool> localReliableTsByKey = const {},
    bool hasReliableEntityTimestamps = false,
    int clockOffsetMs = 0,
    bool allowStructuredMerge = false,
    String Function(CloudSyncDocumentRecord)? remoteDigestOf,
    required ({
      String title,
      String subtitle,
      String? localSummary,
      String? remoteSummary,
      List<CloudSyncFieldDiff> fieldDiffs,
    })
    Function(
      String key,
      CloudSyncDocumentRecord? local,
      CloudSyncDocumentRecord? remote,
    )
    describeItem,
  }) {
    final remoteMap =
        remoteDocsMapOverride ?? {for (final d in remoteDocs) d.docKey: d};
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
      final isFactoryDefault = factoryDefaultKeys.contains(key);
      var outcome = _classifyThreeWay(
        mode: mode,
        usedCursor: usedCursor,
        hasLocal: local != null,
        localDigest: currentDigests[key],
        localTombstone: localTomb,
        isLocalFactoryDefault: isFactoryDefault,
        hasRemote: remote != null,
        remoteDigest: remoteDigest,
        remoteDeleted: remote?.isDeleted ?? false,
        prevDigest: prevDigests[key],
      );
      if (outcome == _ThreeWayOutcome.noop) continue;

      Map<String, dynamic>? autoMergedPayload;
      var autoMergedNeedsLocalApply = false;
      var autoMergedNeedsPush = false;

      if (outcome == _ThreeWayOutcome.conflict &&
          local != null &&
          remote != null &&
          !remote.isDeleted) {
        final isReliable =
            hasReliableEntityTimestamps || (localReliableTsByKey[key] ?? false);
        if (allowStructuredMerge) {
          final isLlmProvider =
              scope == CloudSyncScope.providerProfiles &&
              key.startsWith(CloudSyncCodecs.llmProviderDocPrefix);
          final isProviderSelection =
              scope == CloudSyncScope.providerProfiles &&
              key == CloudSyncCodecs.providerSelectionDocKey;
          final mergeRes = isLlmProvider
              ? CloudSyncMergeEngine.mergeLlmProvider(
                  base: baseDocPayloads[key],
                  local: local.payload,
                  remote: remote.payload,
                  localUpdatedAt: local.updatedAt,
                  remoteUpdatedAt: remote.effectiveTimestamp,
                  hasReliableLocalTimestamp: isReliable,
                  clockOffsetMs: clockOffsetMs,
                )
              : isProviderSelection
              ? CloudSyncMergeEngine.mergeProviderSelection(
                  base: baseDocPayloads[key],
                  local: local.payload,
                  remote: remote.payload,
                  localUpdatedAt: local.updatedAt,
                  remoteUpdatedAt: remote.effectiveTimestamp,
                  hasReliableLocalTimestamp: isReliable,
                  clockOffsetMs: clockOffsetMs,
                )
              : CloudSyncMergeEngine.mergeMapThreeWay(
                  base: baseDocPayloads[key],
                  local: local.payload,
                  remote: remote.payload,
                  localUpdatedAt: local.updatedAt,
                  remoteUpdatedAt: remote.effectiveTimestamp,
                  hasReliableLocalTimestamp: isReliable,
                  clockOffsetMs: clockOffsetMs,
                );
          final isSkillWithBlobs = key.startsWith('skill:');
          if (mergeRes.resolvedAutomatically) {
            if (!mergeRes.needsPush && !mergeRes.needsLocalApply) {
              continue;
            } else if (mergeRes.needsPush && !mergeRes.needsLocalApply) {
              outcome = _ThreeWayOutcome.upload;
            } else if (!mergeRes.needsPush && mergeRes.needsLocalApply) {
              outcome = _ThreeWayOutcome.download;
            } else if (!isSkillWithBlobs) {
              outcome = _ThreeWayOutcome.upload;
              autoMergedPayload = mergeRes.mergedPayload;
              autoMergedNeedsLocalApply = true;
              autoMergedNeedsPush = true;
            }
          }
        } else {
          final ordered = CloudSyncMergeEngine.resolveEditConflictByOrder(
            localUpdatedAt: local.updatedAt,
            remoteUpdatedAt: remote.effectiveTimestamp,
            hasLocal: true,
            remoteDeleted: false,
            hasReliableLocalTimestamp: isReliable,
            clockOffsetMs: clockOffsetMs,
          );
          if (ordered == CloudSyncDiffAction.upload) {
            outcome = _ThreeWayOutcome.upload;
          } else if (ordered == CloudSyncDiffAction.download) {
            outcome = _ThreeWayOutcome.download;
          }
        }
      }

      final desc = describeItem(key, local, remote);
      final action = _outcomeToDiffAction(outcome);
      final defRes = _defaultResolutionForOutcome(
        outcome: outcome,
        localUpdatedAt: local?.updatedAt ?? localTomb,
        remoteUpdatedAt: remote?.effectiveTimestamp,
        hasLocal: local != null,
        remoteDeleted: remote?.isDeleted ?? false,
        preferRemoteOnTie:
            preferRemoteOnFirstFactoryDefaultTie &&
            prevDigests[key] == null &&
            isFactoryDefault,
      );

      items.add(
        _PreparedDocItem(
          docKey: key,
          localDoc: local,
          localDigest: currentDigests[key],
          localTombstone: localTomb,
          remoteDoc: remote,
          autoMergedPayload: autoMergedPayload,
          autoMergedNeedsLocalApply: autoMergedNeedsLocalApply,
          autoMergedNeedsPush: autoMergedNeedsPush,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(scope, key),
            scope: scope,
            itemKey: key,
            title: desc.title,
            subtitle: autoMergedPayload != null
                ? '${desc.subtitle} · 自动合并'
                : desc.subtitle,
            action: action,
            localSummary:
                desc.localSummary ?? (localTomb != null ? '本地已删除' : null),
            remoteSummary:
                desc.remoteSummary ??
                (remote?.isDeleted == true ? '云端已删除' : null),
            fieldDiffs: desc.fieldDiffs,
            localUpdatedAt: local?.updatedAt ?? localTomb,
            remoteUpdatedAt: remote?.effectiveTimestamp,
            defaultResolution: defRes,
            isLocalDeleted: desc.localSummary == null && localTomb != null,
            isRemoteDeleted:
                desc.remoteSummary == null && remote?.isDeleted == true,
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
      hashCache: hashCache,
      localInbox: localInbox,
      localSessions: localSessions,
      sessionInfoByDocKey: sessionInfoByDocKey,
      sessionFingerprints: sessionFingerprints,
      vectorSummariesByDocKey: vectorSummariesByDocKey,
      vectorFingerprints: vectorFingerprints,
      skillResourceFingerprints: skillResourceFingerprints,
      skillResourceSourcesByHash: skillResourceSourcesByHash,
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
      final itemDocKeys = <String>{for (final i in scope.items) i.docKey};
      for (final entry in scope.currentDigests.entries) {
        if (!itemDocKeys.contains(entry.key)) {
          nextDigests[entry.key] = entry.value;
        }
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
        if (item.autoMergedPayload != null && item.autoMergedNeedsLocalApply) {
          final mergedPayload = item.autoMergedPayload!;
          final pushTs = _ensurePushTimestampBeatsRemote(
            nowUtc,
            item.remoteDoc?.effectiveTimestamp,
          );
          final mergedRecord = CloudSyncDocumentRecord(
            docKey: item.docKey,
            payload: mergedPayload,
            blobHashes: item.localDoc?.blobHashes ?? const [],
            updatedAt: pushTs,
          );
          toPush.add(mergedRecord);
          pulledActive.add(mergedRecord);
          nextTombs.remove(item.docKey);
          nextDigests[item.docKey] = CloudSyncCodecs.stableJsonDigest(
            mergedPayload,
          );
        } else if (item.localDoc != null) {
          final pushTs = item.diffItem.isConflict || item.remoteDoc != null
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
          nextDigests[item.docKey] =
              scope.scope == CloudSyncScope.libraryVectors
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
