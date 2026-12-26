part of '../cloud_sync_service.dart';

/// 阶段一预览作用域准备：词库 / 待整理区 / 偏好 / Agent 套件 / 用量账本
extension _CloudSyncPrepareContentExt on CloudSyncService {
  Future<_PreparedPromptLibraryScope> _preparePromptLibraryScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required CloudSyncState state,
    required int clockOffsetMs,
  }) async {
    final scopeId = CloudSyncScope.promptLibrary.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final rawEntries = remoteScope['entries'] is List
        ? (remoteScope['entries'] as List)
        : const <Object?>[];
    final remoteRecords = <RemotePromptEntryRecord>[
      for (final item in rawEntries)
        if (item is Map)
          RemotePromptEntryRecord.fromJson(Map<String, dynamic>.from(item)),
    ];

    final localEntries = await _library.loadEntries();
    final legacyState = await _library.loadSyncState();
    final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
      legacyState.previewHashCache,
    );
    final localPathHashes = await _collectLocalPathHashes(
      localEntries.expand((e) => e.managedImagePaths).toSet(),
      hashCache,
    );
    final localPreviewById = <String, LocalPreviewHashInfo>{
      for (final e in localEntries)
        if (e.previewImagePath != null &&
            localPathHashes.containsKey(e.previewImagePath!.trim()))
          e.id: localPathHashes[e.previewImagePath!.trim()]!,
    };
    final hashToLocalPath = _buildHashToLocalPath(localPathHashes, hashCache);

    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localEntryById = <String, PromptComboEntry>{};
    final localRecById = <String, RemotePromptEntryRecord>{};
    final currentDigests = <String, String>{};
    for (final entry in localEntries) {
      localEntryById[entry.id] = entry;
      final rec = RemotePromptEntryRecord.fromLocalEntry(
        entry,
        previewHash: localPreviewById[entry.id]?.hash,
        previewExt: localPreviewById[entry.id]?.ext,
        pathHashes: localPathHashes,
      );
      localRecById[entry.id] = rec;
      currentDigests[entry.id] = CloudSyncCodecs.stableJsonDigest(rec.toJson());
    }

    final remoteById = {for (final r in remoteRecords) r.id: r};
    final allIds = <String>{
      ...localRecById.keys,
      ...legacyState.tombstones.keys,
      ...remoteById.keys,
    };

    final items = <_PreparedPromptItem>[];
    final repairPreviews = <RemotePromptEntryRecord>[];
    final passiveRemoteTombstones = <String, DateTime>{};

    for (final id in allIds) {
      final localEntry = localEntryById[id];
      final localRec = localRecById[id];
      final localTomb = localRec == null ? legacyState.tombstones[id] : null;
      final remote = remoteById[id];

      if (localRec == null &&
          localTomb == null &&
          remote != null &&
          remote.isDeleted) {
        passiveRemoteTombstones[id] = remote.deletedAt!;
        continue;
      }

      // 兼容同时间戳但远端补全预览图/精准参考/Vibe/多角色的无冲突修复
      if (mode == PromptLibrarySyncMode.merge &&
          localRec != null &&
          remote != null &&
          !remote.isDeleted &&
          localRec.updatedAt.toUtc().millisecondsSinceEpoch ==
              remote.updatedAt.toUtc().millisecondsSinceEpoch) {
        final needsRepair =
            (remote.previewHash != null && localRec.previewHash == null) ||
            (remote.series.isNotEmpty && localRec.series.isEmpty) ||
            (remote.characterPrompts.isNotEmpty &&
                localRec.characterPrompts.isEmpty) ||
            (remote.linkedEntryIds.isNotEmpty &&
                localRec.linkedEntryIds.isEmpty) ||
            (remote.preciseReferences.isNotEmpty &&
                localRec.preciseReferences.isEmpty) ||
            (remote.vibeReferences.isNotEmpty &&
                localRec.vibeReferences.isEmpty);
        if (needsRepair) {
          repairPreviews.add(remote);
          continue;
        }
      }

      final remoteDigest = remote != null && !remote.isDeleted
          ? CloudSyncCodecs.stableJsonDigest(remote.toJson())
          : null;
      var outcome = _classifyThreeWay(
        mode: mode,
        usedCursor: usedCursor,
        hasLocal: localRec != null,
        localDigest: currentDigests[id],
        localTombstone: localTomb,
        hasRemote: remote != null,
        remoteDigest: remoteDigest,
        remoteDeleted: remote?.isDeleted ?? false,
        prevDigest: prevDigests[id],
      );
      if (outcome == _ThreeWayOutcome.noop) continue;

      if (outcome == _ThreeWayOutcome.conflict &&
          localRec != null &&
          remote != null &&
          !remote.isDeleted) {
        final ordered = CloudSyncMergeEngine.resolveEditConflictByOrder(
          localUpdatedAt: localRec.updatedAt,
          remoteUpdatedAt: remote.effectiveTimestamp,
          hasLocal: true,
          remoteDeleted: false,
          hasReliableLocalTimestamp: true,
          clockOffsetMs: clockOffsetMs,
        );
        if (ordered == CloudSyncDiffAction.upload) {
          outcome = _ThreeWayOutcome.upload;
        } else if (ordered == CloudSyncDiffAction.download) {
          outcome = _ThreeWayOutcome.download;
        }
      }

      final title = (localRec?.title.trim().isNotEmpty == true)
          ? localRec!.title.trim()
          : ((remote?.title.trim().isNotEmpty == true)
                ? remote!.title.trim()
                : id);
      final cat = (localRec?.category.trim().isNotEmpty == true)
          ? localRec!.category
          : (remote?.category ?? '词条');
      final action = _outcomeToDiffAction(outcome);
      final defRes = _defaultResolutionForOutcome(
        outcome: outcome,
        localUpdatedAt: localRec?.updatedAt ?? localTomb,
        remoteUpdatedAt: remote?.effectiveTimestamp,
        hasLocal: localRec != null,
        remoteDeleted: remote?.isDeleted ?? false,
      );

      items.add(
        _PreparedPromptItem(
          entryId: id,
          localEntry: localEntry,
          localRecord: localRec,
          localDigest: currentDigests[id],
          localTombstone: localTomb,
          remoteRecord: remote,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(CloudSyncScope.promptLibrary, id),
            scope: CloudSyncScope.promptLibrary,
            itemKey: id,
            title: title,
            subtitle: '词库 · $cat',
            action: action,
            localSummary: localRec != null
                ? '${localRec.category} · ${localRec.prompt.length} 字'
                : (localTomb != null ? '本地已删除' : null),
            remoteSummary: remote == null
                ? null
                : (remote.isDeleted
                      ? '云端已删除'
                      : '${remote.category} · ${remote.prompt.length} 字'),
            fieldDiffs: CloudSyncCodecs.diffPromptEntry(
              localRec,
              (remote != null && !remote.isDeleted) ? remote : null,
            ),
            localUpdatedAt: localRec?.updatedAt.toUtc() ?? localTomb,
            remoteUpdatedAt: remote?.effectiveTimestamp,
            defaultResolution: defRes,
            isLocalDeleted: localRec == null && localTomb != null,
            isRemoteDeleted: remote?.isDeleted == true,
          ),
        ),
      );
    }

    return _PreparedPromptLibraryScope(
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localEntries: localEntries,
      legacyState: legacyState,
      hashCache: hashCache,
      localPathHashes: localPathHashes,
      hashToLocalPath: hashToLocalPath,
      prevDigests: prevDigests,
      currentDigests: currentDigests,
      items: items,
      repairPreviews: repairPreviews,
      passiveRemoteTombstones: passiveRemoteTombstones,
    );
  }

  Future<_PreparedDocScope> _prepareInboxScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required CloudSyncState state,
    required int clockOffsetMs,
  }) async {
    final scopeId = CloudSyncScope.promptInbox.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final localInbox = await _library.loadInboxItems();
    final legacyState = await _library.loadSyncState();
    final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
      legacyState.previewHashCache,
    );
    final localPathHashes = await _collectLocalPathHashes(
      localInbox.expand((i) => i.managedImagePaths).toSet(),
      hashCache,
    );
    final hashToLocalPath = _buildHashToLocalPath(localPathHashes, hashCache);

    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    for (final item in localInbox) {
      final imgPath = item.imagePath?.trim();
      final imgInfo = imgPath != null ? localPathHashes[imgPath] : null;
      final payload = CloudSyncCodecs.encodeInboxItem(
        item,
        imageHash: imgInfo?.hash,
        imageExt: imgInfo?.ext,
      );
      localDocs[item.id] = CloudSyncDocumentRecord(
        docKey: item.id,
        payload: payload,
        blobHashes: imgInfo != null ? [imgInfo.hash] : const [],
        updatedAt: item.updatedAt.toUtc(),
      );
      currentDigests[item.id] = CloudSyncCodecs.stableJsonDigest(payload);
    }

    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final baseTombs = Map<String, DateTime>.from(
      state.scopeTombstones[scopeId] ?? const {},
    );
    return _buildPreparedDocScope(
      scope: CloudSyncScope.promptInbox,
      mode: mode,
      usedCursor: usedCursor,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: baseTombs,
      remoteDocs: remoteDocs,
      localPathHashes: localPathHashes,
      hashToLocalPath: hashToLocalPath,
      localInbox: localInbox,
      hasReliableEntityTimestamps: true,
      clockOffsetMs: clockOffsetMs,
      describeItem: (key, local, remote) {
        final rawPrompt =
            (local?.payload['prompt'] as String?) ??
            (remote?.payload['prompt'] as String?) ??
            '';
        final snippet = rawPrompt.trim().isEmpty
            ? key
            : (rawPrompt.trim().length > 36
                  ? '${rawPrompt.trim().substring(0, 36)}…'
                  : rawPrompt.trim());
        return (
          title: snippet,
          subtitle: '待整理区条目',
          localSummary: local != null
              ? '${(local.payload['prompt'] as String? ?? '').length} 字'
              : null,
          remoteSummary: remote != null && !remote.isDeleted
              ? '${(remote.payload['prompt'] as String? ?? '').length} 字'
              : null,
          fieldDiffs: CloudSyncCodecs.diffInboxItem(
            local?.payload,
            (remote != null && !remote.isDeleted) ? remote.payload : null,
          ),
        );
      },
    );
  }

  Future<_PreparedPreferencesScope> _preparePreferencesScope({
    required PromptLibrarySyncMode mode,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required CloudSyncState state,
    required DateTime nowUtc,
    required int clockOffsetMs,
  }) async {
    final scopeId = CloudSyncScope.preferences.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final remoteDoc = remoteDocs.where((d) => d.docKey == 'main').firstOrNull;

    String? wmHash;
    String? wmExt;
    CloudPendingBlob? wmBlob;
    final wmPath = localConfig.watermarkConfig.imagePath?.trim();
    if (wmPath != null && wmPath.isNotEmpty && File(wmPath).existsSync()) {
      try {
        final bytes = await File(wmPath).readAsBytes();
        if (bytes.isNotEmpty &&
            bytes.length <= CloudSyncService._maxBlobBytes) {
          wmHash = CloudSyncCodecs.sha256Bytes(bytes);
          wmExt = CloudSyncService._detectExt(bytes, p.extension(wmPath));
          wmBlob = CloudPendingBlob(
            hash: wmHash,
            bytes: bytes,
            ext: wmExt,
            mimeType: CloudSyncService._mimeFromExt(wmExt),
          );
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncPrepareContent',
          operation: 'readWatermarkImageForSync',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    final localPayload = CloudSyncCodecs.extractSyncablePreferences(
      localConfig,
      watermarkImageHash: wmHash,
      watermarkImageExt: wmExt,
    );
    final localDigest = CloudSyncCodecs.stableJsonDigest(localPayload);
    final prevDigest = (state.pushedDocDigests[scopeId] ?? const {})['main'];
    final localChanged = prevDigest != localDigest;
    final tsInfo = _resolveTrackedLocalDocTimestamp(
      state: state,
      scopeId: scopeId,
      docKey: 'main',
      currentTrackDigest: localTrackDigests['$scopeId:main'] ?? localDigest,
      changedAgainstPushed: localChanged,
      fallbackNowUtc: nowUtc,
    );
    final localUpdatedAt = tsInfo.updatedAt;
    final remoteDigest = remoteDoc != null && !remoteDoc.isDeleted
        ? CloudSyncCodecs.stableJsonDigest(remoteDoc.payload)
        : null;

    var outcome = _classifyThreeWay(
      mode: mode,
      usedCursor: prevCursor != null && prevCursor > 0,
      hasLocal: true,
      localDigest: localDigest,
      isLocalFactoryDefault: CloudSyncCodecs.isFactoryDefaultPreferences(
        localPayload,
      ),
      hasRemote: remoteDoc != null,
      remoteDigest: remoteDigest,
      remoteDeleted: remoteDoc?.isDeleted ?? false,
      prevDigest: prevDigest,
    );

    Map<String, dynamic>? autoMergedPayload;
    var autoMergedNeedsLocalApply = false;
    var autoMergedNeedsPush = false;

    if (outcome == _ThreeWayOutcome.conflict &&
        remoteDoc != null &&
        !remoteDoc.isDeleted) {
      final basePayload = state.baseDocPayloads[scopeId]?['main'];
      final mergeRes = CloudSyncMergeEngine.mergeMapThreeWay(
        base: basePayload,
        local: localPayload,
        remote: remoteDoc.payload,
        localUpdatedAt: localUpdatedAt,
        remoteUpdatedAt: remoteDoc.updatedAt,
        hasReliableLocalTimestamp: tsInfo.isReliable,
        clockOffsetMs: clockOffsetMs,
      );
      if (mergeRes.resolvedAutomatically) {
        if (!mergeRes.needsPush && !mergeRes.needsLocalApply) {
          outcome = _ThreeWayOutcome.noop;
        } else if (mergeRes.needsPush && !mergeRes.needsLocalApply) {
          outcome = _ThreeWayOutcome.upload;
        } else if (!mergeRes.needsPush && mergeRes.needsLocalApply) {
          outcome = _ThreeWayOutcome.download;
        } else {
          outcome = _ThreeWayOutcome.upload;
          autoMergedPayload = mergeRes.mergedPayload;
          autoMergedNeedsLocalApply = true;
          autoMergedNeedsPush = true;
        }
      }
    }

    _PreparedDocItem? preparedItem;
    if (outcome != _ThreeWayOutcome.noop) {
      final diffs = CloudSyncCodecs.diffPreferences(
        localPayload,
        (remoteDoc != null && !remoteDoc.isDeleted) ? remoteDoc.payload : null,
      );
      final action = _outcomeToDiffAction(outcome);
      final defRes = _defaultResolutionForOutcome(
        outcome: outcome,
        localUpdatedAt: localUpdatedAt,
        remoteUpdatedAt: remoteDoc?.updatedAt,
        preferRemoteOnTie: prevDigest == null,
      );
      preparedItem = _PreparedDocItem(
        docKey: 'main',
        localDoc: CloudSyncDocumentRecord(
          docKey: 'main',
          payload: localPayload,
          blobHashes: wmHash != null ? [wmHash] : const [],
          updatedAt: localUpdatedAt,
        ),
        localDigest: localDigest,
        remoteDoc: remoteDoc,
        autoMergedPayload: autoMergedPayload,
        autoMergedNeedsLocalApply: autoMergedNeedsLocalApply,
        autoMergedNeedsPush: autoMergedNeedsPush,
        diffItem: CloudSyncDiffItem(
          id: _diffItemId(CloudSyncScope.preferences, 'main'),
          scope: CloudSyncScope.preferences,
          itemKey: 'main',
          title: '通用偏好、默认参数与主题水印',
          subtitle: autoMergedPayload != null
              ? '${diffs.length} 项配置差异 · 自动合并'
              : '${diffs.length} 项配置差异',
          action: action,
          localSummary:
              '模型 ${localConfig.defaultModel.id} · 步数 ${localConfig.defaultSteps}',
          remoteSummary: remoteDoc != null && !remoteDoc.isDeleted
              ? '模型 ${remoteDoc.payload['defaultModel'] ?? '-'} · 步数 ${remoteDoc.payload['defaultSteps'] ?? '-'}'
              : null,
          fieldDiffs: diffs,
          localUpdatedAt: localUpdatedAt,
          remoteUpdatedAt: remoteDoc?.updatedAt,
          defaultResolution: defRes,
        ),
      );
    }

    return _PreparedPreferencesScope(
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localPayload: localPayload,
      localDigest: localDigest,
      wmHash: wmHash,
      wmExt: wmExt,
      wmPath: wmPath,
      wmBlob: wmBlob,
      remoteDoc: remoteDoc,
      item: preparedItem,
    );
  }

  Future<_PreparedDocScope> _prepareAgentBundleScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required SkillPackageService? skillPkgSvc,
    required CloudSyncState state,
    required DateTime nowUtc,
    required int clockOffsetMs,
  }) async {
    final scopeId = CloudSyncScope.agentBundle.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final localReliableTsByKey = <String, bool>{};

    for (final preset in localConfig.presets) {
      if (preset.isBuiltin) continue;
      final key = 'preset:${preset.id}';
      final payload = preset.toJson();
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    for (final tool in localConfig.customTools) {
      final key = 'tool:${tool.name}';
      final payload = tool.toJson();
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    final preparedSkillFingerprints = <String, SkillResourceFingerprint>{};
    final skillResourceSourcesByHash =
        <String, ({Skill skill, String relPath, String ext})>{};

    for (final skill in localConfig.customSkills) {
      if (skill.isBuiltin) continue;
      final key = 'skill:${skill.id}';
      final resourceHashes = <String, String>{};
      if (skillPkgSvc != null &&
          skill.packageId != null &&
          skill.resourcePaths.isNotEmpty) {
        for (final relPath in skill.resourcePaths) {
          try {
            final fpKey = '${skill.packageId}::$relPath';
            final stat = await skillPkgSvc.statResource(skill, relPath);
            String? hash;
            if (stat != null &&
                stat.size > 0 &&
                stat.size <= CloudSyncService._maxBlobBytes) {
              final modMs = stat.modified.toUtc().millisecondsSinceEpoch;
              final cached = state.skillResourceFingerprints[fpKey];
              if (cached != null &&
                  cached.matches(sizeBytes: stat.size, modifiedMs: modMs)) {
                hash = cached.sha256;
                preparedSkillFingerprints[fpKey] = cached;
              } else {
                final bytes = await skillPkgSvc.readResource(skill, relPath);
                if (bytes.isNotEmpty &&
                    bytes.length <= CloudSyncService._maxBlobBytes) {
                  hash = CloudSyncCodecs.sha256Bytes(bytes);
                  preparedSkillFingerprints[fpKey] = SkillResourceFingerprint(
                    sizeBytes: stat.size,
                    modifiedMs: modMs,
                    sha256: hash,
                  );
                }
              }
            } else if (stat == null) {
              final bytes = await skillPkgSvc.readResource(skill, relPath);
              if (bytes.isNotEmpty &&
                  bytes.length <= CloudSyncService._maxBlobBytes) {
                hash = CloudSyncCodecs.sha256Bytes(bytes);
              }
            }
            if (hash != null) {
              resourceHashes[relPath] = hash;
              final ext = p
                  .extension(relPath)
                  .replaceAll('.', '')
                  .toLowerCase();
              skillResourceSourcesByHash.putIfAbsent(
                hash,
                () => (
                  skill: skill,
                  relPath: relPath,
                  ext: ext.isNotEmpty ? ext : 'bin',
                ),
              );
            }
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'CloudSyncPrepareContent',
              operation: 'prepareSkillResourceForSync',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      }
      final payload = CloudSyncCodecs.encodeCustomSkillDoc(
        skill,
        resourceBlobHashes: resourceHashes,
      );
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        blobHashes: resourceHashes.values.toSet().toList(growable: false),
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    final effectiveTombs = Map<String, DateTime>.from(
      state.scopeTombstones[scopeId] ?? const {},
    );
    for (final prevKey in prevDigests.keys) {
      if (!localDocs.containsKey(prevKey) &&
          !effectiveTombs.containsKey(prevKey)) {
        effectiveTombs[prevKey] = nowUtc;
      }
    }
    for (final activeKey in localDocs.keys) {
      effectiveTombs.remove(activeKey);
    }

    return _buildPreparedDocScope(
      scope: CloudSyncScope.agentBundle,
      mode: mode,
      usedCursor: usedCursor,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: effectiveTombs,
      remoteDocs: remoteDocs,
      skillResourceFingerprints: preparedSkillFingerprints,
      skillResourceSourcesByHash: skillResourceSourcesByHash,
      baseDocPayloads: state.baseDocPayloads[scopeId] ?? const {},
      localReliableTsByKey: localReliableTsByKey,
      clockOffsetMs: clockOffsetMs,
      allowStructuredMerge: true,
      describeItem: (key, local, remote) {
        final activeRemote = (remote != null && !remote.isDeleted)
            ? remote
            : null;
        if (key.startsWith('preset:')) {
          final name =
              (local?.payload['name'] as String?) ??
              (activeRemote?.payload['name'] as String?) ??
              key.substring(7);
          return (
            title: name,
            subtitle: 'Agent 自定义预设',
            localSummary: local != null
                ? '提示词 ${(local.payload['systemPrompt'] as String? ?? '').length} 字'
                : null,
            remoteSummary: activeRemote != null
                ? '提示词 ${(activeRemote.payload['systemPrompt'] as String? ?? '').length} 字'
                : null,
            fieldDiffs: CloudSyncCodecs.diffAgentPreset(
              local?.payload,
              activeRemote?.payload,
            ),
          );
        }
        if (key.startsWith('tool:')) {
          final name =
              (local?.payload['label'] as String?) ??
              (activeRemote?.payload['label'] as String?) ??
              key.substring(5);
          return (
            title: name,
            subtitle: '自定义工具',
            localSummary: local != null
                ? (local.payload['name'] as String?)
                : null,
            remoteSummary: activeRemote != null
                ? (activeRemote.payload['name'] as String?)
                : null,
            fieldDiffs: CloudSyncCodecs.diffCustomTool(
              local?.payload,
              activeRemote?.payload,
            ),
          );
        }
        final name =
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            key.replaceFirst('skill:', '');
        return (
          title: name,
          subtitle: '自定义技能包',
          localSummary: local != null
              ? '${local.blobHashes.length} 个资源文件'
              : null,
          remoteSummary: activeRemote != null
              ? '${activeRemote.blobHashes.length} 个资源文件'
              : null,
          fieldDiffs: CloudSyncCodecs.diffCustomSkill(
            local?.payload,
            activeRemote?.payload,
          ),
        );
      },
    );
  }

  _PreparedUsageLedgerScope _prepareUsageLedgerScope({
    required PromptLibrarySyncMode mode,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required UsageLedgerService ledger,
    required CloudSyncState state,
  }) {
    final scopeId = CloudSyncScope.usageLedger.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final localBuckets = ledger.exportMonthlyBuckets();
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );

    final inlineRemote = <String, Map<String, dynamic>>{};
    final blobRemote = <String, CloudSyncDocumentRecord>{};
    final remoteDigests = <String, String>{};
    for (final doc in remoteDocs) {
      if (doc.isDeleted || !doc.docKey.startsWith('month:')) continue;
      final month = doc.docKey.substring('month:'.length);
      if (doc.payload['inline'] == false) {
        final contentDigest = doc.payload['contentDigest'] as String?;
        if (contentDigest != null && contentDigest.isNotEmpty) {
          remoteDigests[doc.docKey] = contentDigest;
        }
        blobRemote[month] = doc;
      } else {
        inlineRemote[month] = doc.payload;
        remoteDigests[doc.docKey] = CloudSyncCodecs.stableJsonDigest(
          doc.payload,
        );
      }
    }

    final allMonths = <String>{
      ...localBuckets.keys,
      ...inlineRemote.keys,
      ...blobRemote.keys,
    }.toList()..sort();

    final items = <_PreparedLedgerMonthItem>[];
    for (final month in allMonths) {
      final key = 'month:$month';
      final local = localBuckets[month];
      final localDigest = local != null
          ? CloudSyncCodecs.stableJsonDigest(local)
          : null;
      final rInline = inlineRemote[month];
      final rBlob = blobRemote[month];
      final hasRemote = rInline != null || rBlob != null;
      final rDigest = remoteDigests[key];

      final localChanged =
          localDigest != null && prevDigests[key] != localDigest;
      final remoteDiffers = hasRemote && rDigest != localDigest;
      final needsPush =
          mode == PromptLibrarySyncMode.forcePush ||
          (mode == PromptLibrarySyncMode.merge &&
              local != null &&
              (localChanged || remoteDiffers));
      final needsPull =
          (mode == PromptLibrarySyncMode.forcePull && hasRemote) ||
          (mode == PromptLibrarySyncMode.merge && remoteDiffers);

      if (!needsPush && !needsPull) continue;

      final localSummary = local != null
          ? _formatLedgerBucketSummary(local)
          : null;
      final remoteSummary = hasRemote
          ? (rInline != null ? _formatLedgerBucketSummary(rInline) : '云端压缩归档')
          : null;
      final action = needsPull && !needsPush
          ? CloudSyncDiffAction.download
          : CloudSyncDiffAction.upload;
      final defRes = action == CloudSyncDiffAction.download
          ? CloudSyncResolution.keepRemote
          : CloudSyncResolution.keepLocal;

      items.add(
        _PreparedLedgerMonthItem(
          month: month,
          localBucket: local,
          remoteInlineBucket: rInline,
          remoteBlobDoc: rBlob,
          remoteDigest: rDigest,
          needsPushAfterMerge: needsPush,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(CloudSyncScope.usageLedger, key),
            scope: CloudSyncScope.usageLedger,
            itemKey: key,
            title: '用量账单 · $month',
            subtitle: needsPull && needsPush ? '按月幂等双向合并' : '月度账单分桶',
            action: action,
            localSummary: localSummary,
            remoteSummary: remoteSummary,
            defaultResolution: defRes,
          ),
        ),
      );
    }

    return _PreparedUsageLedgerScope(
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localBuckets: localBuckets,
      prevDigests: prevDigests,
      items: items,
    );
  }

  String _formatLedgerBucketSummary(Map<String, dynamic> bucket) {
    final counts = _ledgerBucketCounts(bucket);
    if (counts.requests > 0 && counts.images > 0) {
      return '${counts.requests} 条请求 · ${counts.images} 张生图';
    }
    if (counts.images > 0) {
      return '${counts.images} 张生图';
    }
    return '${counts.requests} 条请求记录';
  }

  ({int requests, int images}) _ledgerBucketCounts(
    Map<String, dynamic> bucket,
  ) {
    var requests = 0;
    final keys = bucket['keys'];
    if (keys is Map) {
      requests += keys.length;
    } else if (bucket['records'] is Map) {
      requests += (bucket['records'] as Map).length;
    } else if (bucket['records'] is List) {
      requests += (bucket['records'] as List).length;
    }

    final archivedDays = bucket['archivedDays'];
    if (archivedDays is Map) {
      for (final providers in archivedDays.values) {
        if (providers is! Map) continue;
        for (final models in providers.values) {
          if (models is! Map) continue;
          for (final leaf in models.values) {
            if (leaf is Map) {
              requests += (leaf['requests'] as num?)?.toInt() ?? 0;
            }
          }
        }
      }
    }

    var images = 0;
    final imageKeys = bucket['imageKeys'];
    if (imageKeys is Map) {
      for (final rec in imageKeys.values) {
        if (rec is Map) {
          final count = (rec['count'] as num?)?.toInt() ?? 1;
          if (count > 0) images += count;
        }
      }
    }

    final archivedImageDays = bucket['archivedImageDays'];
    if (archivedImageDays is Map) {
      for (final sources in archivedImageDays.values) {
        if (sources is! Map) continue;
        for (final models in sources.values) {
          if (models is! Map) continue;
          for (final leaf in models.values) {
            if (leaf is Map) {
              final count = (leaf['count'] as num?)?.toInt() ?? 0;
              if (count > 0) images += count;
            }
          }
        }
      }
    }

    return (requests: requests, images: images);
  }
}
