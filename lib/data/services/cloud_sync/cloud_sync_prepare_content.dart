part of '../cloud_sync_service.dart';

// 空文件有确定的内容，不需要在只接收非空数据的 Blob 接口上传输。
final _emptySkillResourceHash = CloudSyncCodecs.sha256Bytes(Uint8List(0));

List<String> _skillBlobHashes(Map<String, String> hashes) => hashes.values
    .where((hash) => hash != _emptySkillResourceHash)
    .toSet()
    .toList(growable: false);

/// 阶段一预览作用域准备：词库 / 待整理区 / 偏好 / Agent 套件 / 用量账本
extension _CloudSyncPrepareContentExt on CloudSyncService {
  Future<_PreparedPromptLibraryScope> _preparePromptLibraryScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required Set<String> workerCapabilities,
    required CloudSyncState state,
    required int clockOffsetMs,
    required List<String> warnings,
  }) async {
    final scopeId = CloudSyncScope.promptLibrary.id;
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final rawEntries = switch (remoteScope['entries']) {
      final List<Object?> entries => entries,
      _ => const <Object?>[],
    };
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
    final localJsonById = <String, Object?>{};
    final incompleteImageEntryIds = <String>{};
    for (final entry in localEntries) {
      localEntryById[entry.id] = entry;
      if (mode != PromptLibrarySyncMode.forcePull) {
        final hasMissingManagedImage = entry.managedImagePaths.any(
          (path) =>
              !localPathHashes.containsKey(path) &&
              PromptLibraryPreviewAssetStore.looksLikeManagedPreviewPath(path),
        );
        if (hasMissingManagedImage) {
          if (mode == PromptLibrarySyncMode.forcePush) {
            throw PromptLibrarySyncException(
              '词条「${entry.title}」的本地预览图或参考图文件缺失，已中止强制上传以防覆盖云端图片',
            );
          }
          incompleteImageEntryIds.add(entry.id);
        }
      }
      final rec = RemotePromptEntryRecord.fromLocalEntry(
        entry,
        previewHash: localPreviewById[entry.id]?.hash,
        previewExt: localPreviewById[entry.id]?.ext,
        pathHashes: localPathHashes,
      );
      localRecById[entry.id] = rec;
      localJsonById[entry.id] = rec.toJson();
    }
    final currentDigests = await CloudSyncCodecs.stableJsonDigestBatchAsync(
      localJsonById,
    );

    final workerSupportsStyleParams =
        workerCapabilities.contains('prompt_style_params') ||
        remoteRecords.any((r) => !r.isDeleted && r.styleParams != null);
    final preserveLocalStyleParamsWhenRemoteEmpty = !workerSupportsStyleParams;
    if (preserveLocalStyleParamsWhenRemoteEmpty &&
        localEntries.any((e) => e.hasStyleParams)) {
      warnings.add(
        '当前云端 Worker 版本尚未支持画风参数同步，已自动保留本地画风参数设置；请在 cloudflare/prompt-library-sync 目录重新执行 npm run deploy 升级 Worker',
      );
    }

    final remoteById = <String, RemotePromptEntryRecord>{};
    for (final r in remoteRecords) {
      final localRec = localRecById[r.id];
      final effectiveRemote =
          preserveLocalStyleParamsWhenRemoteEmpty &&
              !r.isDeleted &&
              r.isStyle &&
              r.styleParams == null &&
              localRec?.styleParams != null
          ? r.withStyleParams(localRec!.styleParams)
          : r;
      remoteById[effectiveRemote.id] = effectiveRemote;
    }
    final remoteJsonById = <String, Object?>{
      for (final r in remoteById.values)
        if (!r.isDeleted) r.id: r.toJson(),
    };
    final remoteDigests = await CloudSyncCodecs.stableJsonDigestBatchAsync(
      remoteJsonById,
    );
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

      // 托管预览图/参考图文件缺失不代表用户主动删图：禁止推送 previewHash=null 覆盖云端，
      // 优先利用远端记录或本地历史 previewHashCache 从云端按 SHA-256 自愈拉回。
      if (mode == PromptLibrarySyncMode.merge &&
          localEntry != null &&
          incompleteImageEntryIds.contains(id)) {
        if (remote != null &&
            !remote.isDeleted &&
            remote.allReferencedImageHashes.isNotEmpty) {
          repairPreviews.add(remote);
          continue;
        }
        final cachedRepair = _buildCachedImageRepairRecord(
          entry: localEntry,
          localPathHashes: localPathHashes,
          hashCache: hashCache,
        );
        if (cachedRepair != null) {
          repairPreviews.add(cachedRepair);
          continue;
        }
        warnings.add('词条「${localEntry.title}」的本地预览图或参考图文件缺失，已跳过上传以保护云端图片');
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
            (remote.styleParams != null && localRec.styleParams == null) ||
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
          ? remoteDigests[id]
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
      preserveLocalStyleParamsWhenRemoteEmpty:
          preserveLocalStyleParamsWhenRemoteEmpty,
    );
  }

  RemotePromptEntryRecord? _buildCachedImageRepairRecord({
    required PromptComboEntry entry,
    required Map<String, LocalPreviewHashInfo> localPathHashes,
    required Map<String, PromptPreviewHashCacheEntry> hashCache,
  }) {
    final restoredPathHashes = Map<String, LocalPreviewHashInfo>.from(
      localPathHashes,
    );
    var recoveredAny = false;
    for (final path in entry.managedImagePaths) {
      if (restoredPathHashes.containsKey(path)) continue;
      final cached = hashCache[path];
      if (cached == null) continue;
      restoredPathHashes[path] = (hash: cached.sha256, ext: cached.ext);
      recoveredAny = true;
    }
    if (!recoveredAny) return null;
    final previewPath = entry.previewImagePath?.trim();
    final previewInfo = previewPath != null
        ? restoredPathHashes[previewPath]
        : null;
    final record = RemotePromptEntryRecord.fromLocalEntry(
      entry,
      previewHash: previewInfo?.hash,
      previewExt: previewInfo?.ext,
      pathHashes: restoredPathHashes,
    );
    return record.allReferencedImageHashes.isNotEmpty ? record : null;
  }

  Future<_PreparedDocScope> _prepareInboxScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required CloudSyncState state,
    required int clockOffsetMs,
    required List<String> warnings,
  }) async {
    final scopeId = CloudSyncScope.promptInbox.id;
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final remoteMap = {for (final doc in remoteDocs) doc.docKey: doc};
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
    final incompleteInboxIds = <String>{};
    for (final item in localInbox) {
      final imgPath = item.imagePath?.trim();
      final imgInfo = imgPath != null ? localPathHashes[imgPath] : null;
      final missingManagedImage =
          mode != PromptLibrarySyncMode.forcePull &&
          imgPath != null &&
          imgPath.isNotEmpty &&
          imgInfo == null &&
          PromptLibraryPreviewAssetStore.looksLikeManagedPreviewPath(imgPath);
      if (missingManagedImage) {
        if (mode == PromptLibrarySyncMode.forcePush) {
          throw const PromptLibrarySyncException(
            '待整理区条目的本地图片文件缺失，已中止强制上传以防覆盖云端图片',
          );
        }
        incompleteInboxIds.add(item.id);
        final remote = remoteMap[item.id];
        final remoteHasImage =
            remote != null &&
            !remote.isDeleted &&
            (remote.payload['imageHash'] as String?)?.length == 64;
        if (!remoteHasImage) {
          final cached = hashCache[imgPath];
          if (cached != null) {
            final restoredPayload = CloudSyncCodecs.encodeInboxItem(
              item,
              imageHash: cached.sha256,
              imageExt: cached.ext,
            );
            remoteMap[item.id] = CloudSyncDocumentRecord(
              docKey: item.id,
              payload: restoredPayload,
              blobHashes: [cached.sha256],
              updatedAt: item.updatedAt.toUtc(),
            );
          } else {
            remoteMap.remove(item.id);
            warnings.add('待整理区条目的本地图片文件缺失，已跳过上传以保护云端图片');
          }
        }
        continue;
      }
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
    )..removeWhere((key, _) => incompleteInboxIds.contains(key));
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
      remoteDocsMapOverride: remoteMap,
      localPathHashes: localPathHashes,
      hashToLocalPath: hashToLocalPath,
      hashCache: hashCache,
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

  static final Map<String, dynamic> _defaultPreferencesSchema =
      CloudSyncCodecs.extractSyncablePreferences(const AppConfig());

  Future<_PreparedPreferencesScope> _preparePreferencesScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required CloudSyncState state,
    required DateTime nowUtc,
    required int clockOffsetMs,
  }) async {
    final scopeId = CloudSyncScope.preferences.id;
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final remoteDoc = remoteDocs.where((d) => d.docKey == 'main').firstOrNull;

    String? wmHash;
    String? wmExt;
    final wmPath = localConfig.watermarkConfig.imagePath?.trim();
    if (wmPath != null && wmPath.isNotEmpty && File(wmPath).existsSync()) {
      try {
        final bytes = await File(wmPath).readAsBytes();
        if (bytes.isNotEmpty &&
            bytes.length <= CloudSyncService._maxBlobBytes) {
          wmHash = await CloudSyncCodecs.sha256BytesAsync(bytes);
          wmExt = CloudSyncService._detectExt(bytes, p.extension(wmPath));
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
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final snapshotBuilder = _LocalDocSnapshotBuilder(
      scopeId: scopeId,
      prevDigests: prevDigests,
      state: state,
      nowUtc: nowUtc,
      localTrackDigests: localTrackDigests,
    );
    final localSnap = snapshotBuilder.addDoc(
      docKey: 'main',
      payload: localPayload,
      blobHashes: wmHash != null ? [wmHash] : const [],
      isFactoryDefault: CloudSyncCodecs.isFactoryDefaultPreferences(
        localPayload,
      ),
      fallbackWhenUnchanged: DateTime.fromMillisecondsSinceEpoch(
        0,
        isUtc: true,
      ),
    );
    final localDigest = localSnap.digest;
    final localUpdatedAt = localSnap.record.updatedAt;
    final prevDigest = prevDigests['main'];
    final remoteDigest = remoteDoc != null && !remoteDoc.isDeleted
        ? CloudSyncCodecs.stableJsonDigest(remoteDoc.payload)
        : null;

    var outcome = _classifyThreeWay(
      mode: mode,
      usedCursor: usedCursor,
      hasLocal: true,
      localDigest: localDigest,
      isLocalFactoryDefault: snapshotBuilder.factoryDefaultKeys.contains(
        'main',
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
      final mergeRes = CloudSyncMergeEngine.mergePreferences(
        base: basePayload,
        local: localPayload,
        remote: remoteDoc.payload,
        schemaDefaults: _defaultPreferencesSchema,
        localUpdatedAt: localUpdatedAt,
        remoteUpdatedAt: remoteDoc.updatedAt,
        hasReliableLocalTimestamp: localSnap.isReliable,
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
        localDoc: localSnap.record,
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
    required List<String> warnings,
    required Set<String> deferredSkillKeys,
    required DateTime nowUtc,
    required int clockOffsetMs,
  }) async {
    final scopeId = CloudSyncScope.agentBundle.id;
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final remoteMap = {for (final doc in remoteDocs) doc.docKey: doc};
    final baseDocs = state.baseDocPayloads[scopeId] ?? const {};
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final builder = _LocalDocSnapshotBuilder(
      scopeId: scopeId,
      prevDigests: prevDigests,
      state: state,
      nowUtc: nowUtc,
      localTrackDigests: localTrackDigests,
    );

    for (final preset in localConfig.presets) {
      if (preset.isBuiltin) continue;
      builder.addDoc(docKey: 'preset:${preset.id}', payload: preset.toJson());
    }
    for (final tool in localConfig.customTools) {
      builder.addDoc(docKey: 'tool:${tool.name}', payload: tool.toJson());
    }

    final preparedSkillFingerprints = <String, SkillResourceFingerprint>{};
    final incompleteSkills = <String>{};
    final skillResourceSourcesByHash =
        <String, ({Skill skill, String relPath, String ext})>{};
    for (final skill in localConfig.customSkills) {
      if (skill.isBuiltin) continue;
      final key = 'skill:${skill.id}';
      final resourceHashes = await _prepareSkillResources(
        skill: skill,
        skillPkgSvc: skillPkgSvc,
        state: state,
        preparedFingerprints: preparedSkillFingerprints,
        sourcesByHash: skillResourceSourcesByHash,
      );
      if (resourceHashes.length != skill.resourcePaths.length &&
          mode != PromptLibrarySyncMode.forcePull) {
        // 托管文件丢失不代表用户删除了技能。禁止上传残缺清单或生成删除墓碑。
        final warning =
            '${skill.name} · ${SkillPackageService.missingPackageError.message}';
        if (mode == PromptLibrarySyncMode.forcePush) {
          // replace 会删除未提交的文档，不能只从推送列表中移除这个技能。
          throw PromptLibrarySyncException(warning);
        }
        incompleteSkills.add(key);
        final remote = remoteMap[key];
        final source = skillPkgSvc == null
            ? null
            : _skillRestoreSource(
                skill: skill,
                localHashes: resourceHashes,
                remote: remote,
                base: usedCursor ? baseDocs[key] : null,
                prevDigest: prevDigests[key],
                updatedAt:
                    DateTime.tryParse(
                      state.pushedDocUpdatedAt['$scopeId:$key'] ?? '',
                    ) ??
                    state.lastSyncAt ??
                    nowUtc,
              );
        if (source == null) {
          if (remoteMap.remove(key) != null) deferredSkillKeys.add(key);
          warnings.add(warning);
        } else {
          remoteMap[key] = source;
        }
        continue;
      }
      builder.addDoc(
        docKey: key,
        payload: CloudSyncCodecs.encodeCustomSkillDoc(
          skill,
          resourceBlobHashes: resourceHashes,
        ),
        blobHashes: _skillBlobHashes(resourceHashes),
      );
    }

    final effectiveTombs = Map<String, DateTime>.from(
      state.scopeTombstones[scopeId] ?? const {},
    );
    for (final prevKey in prevDigests.keys) {
      if (!builder.localDocs.containsKey(prevKey) &&
          !effectiveTombs.containsKey(prevKey)) {
        effectiveTombs[prevKey] = nowUtc;
      }
    }
    for (final activeKey in builder.localDocs.keys.followedBy(
      incompleteSkills,
    )) {
      effectiveTombs.remove(activeKey);
    }

    return _buildPreparedDocScope(
      scope: CloudSyncScope.agentBundle,
      mode: mode,
      usedCursor: usedCursor,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: builder.localDocs,
      currentDigests: builder.currentDigests,
      prevDigests: prevDigests,
      baseTombstones: effectiveTombs,
      remoteDocs: remoteDocs,
      remoteDocsMapOverride: remoteMap,
      skillResourceFingerprints: preparedSkillFingerprints,
      skillResourceSourcesByHash: skillResourceSourcesByHash,
      baseDocPayloads: baseDocs,
      localReliableTsByKey: builder.localReliableTsByKey,
      clockOffsetMs: clockOffsetMs,
      allowStructuredMerge: true,
      describeItem: _describeAgentBundleItem,
    );
  }

  // 增量拉取不返回未变动的文档，可用上次已确认的清单规划下载。
  // 只补回缺失文件，不覆盖本地编辑或其他版本的资源。
  CloudSyncDocumentRecord? _skillRestoreSource({
    required Skill skill,
    required Map<String, String> localHashes,
    required CloudSyncDocumentRecord? remote,
    required Map<String, dynamic>? base,
    required String? prevDigest,
    required DateTime updatedAt,
  }) {
    final payload = remote?.payload ?? base;
    if (payload == null || remote?.isDeleted == true) return null;
    final digest = CloudSyncCodecs.stableJsonDigest(payload);
    if (remote == null && digest != prevDigest) return null;
    final hashes = CloudSyncCodecs.decodeCustomSkillDoc(
      payload,
    ).resourceBlobHashes;
    if (hashes.length != skill.resourcePaths.length ||
        !skill.resourcePaths.every(hashes.containsKey) ||
        localHashes.entries.any((e) => hashes[e.key] != e.value)) {
      return null;
    }
    final local = CloudSyncCodecs.encodeCustomSkillDoc(
      skill,
      resourceBlobHashes: hashes,
    );
    if (CloudSyncCodecs.stableJsonDigest(local) != digest) return null;
    return remote ??
        CloudSyncDocumentRecord(
          docKey: 'skill:${skill.id}',
          payload: payload,
          blobHashes: _skillBlobHashes(hashes),
          updatedAt: updatedAt,
        );
  }

  Future<Map<String, String>> _prepareSkillResources({
    required Skill skill,
    required SkillPackageService? skillPkgSvc,
    required CloudSyncState state,
    required Map<String, SkillResourceFingerprint> preparedFingerprints,
    required Map<String, ({Skill skill, String relPath, String ext})>
    sourcesByHash,
  }) async {
    final resourceHashes = <String, String>{};
    if (skillPkgSvc == null || skill.packageId == null) return resourceHashes;
    for (final relPath in skill.resourcePaths) {
      try {
        final fpKey = '${skill.packageId}::$relPath';
        final stat = await skillPkgSvc.statResource(skill, relPath);
        if (stat == null || stat.size > CloudSyncService._maxBlobBytes) {
          continue;
        }
        if (stat.size == 0) {
          resourceHashes[relPath] = _emptySkillResourceHash;
          continue;
        }
        final modMs = stat.modified.toUtc().millisecondsSinceEpoch;
        final cached = state.skillResourceFingerprints[fpKey];
        final String hash;
        if (cached != null &&
            cached.matches(sizeBytes: stat.size, modifiedMs: modMs)) {
          hash = cached.sha256;
          preparedFingerprints[fpKey] = cached;
        } else {
          final bytes = await skillPkgSvc.readResource(skill, relPath);
          if (bytes.isEmpty || bytes.length > CloudSyncService._maxBlobBytes) {
            continue;
          }
          hash = await CloudSyncCodecs.sha256BytesAsync(bytes);
          preparedFingerprints[fpKey] = SkillResourceFingerprint(
            sizeBytes: stat.size,
            modifiedMs: modMs,
            sha256: hash,
          );
        }
        resourceHashes[relPath] = hash;
        final ext = p.extension(relPath).replaceAll('.', '').toLowerCase();
        sourcesByHash.putIfAbsent(
          hash,
          () => (
            skill: skill,
            relPath: relPath,
            ext: ext.isNotEmpty ? ext : 'bin',
          ),
        );
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncPrepareContent',
          operation: 'prepareSkillResourceForSync',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return resourceHashes;
  }

  ({
    String title,
    String subtitle,
    String? localSummary,
    String? remoteSummary,
    List<CloudSyncFieldDiff> fieldDiffs,
  })
  _describeAgentBundleItem(
    String key,
    CloudSyncDocumentRecord? local,
    CloudSyncDocumentRecord? remote,
  ) {
    final activeRemote = (remote != null && !remote.isDeleted) ? remote : null;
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
        localSummary: local != null ? (local.payload['name'] as String?) : null,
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
      localSummary: local != null ? '${local.blobHashes.length} 个资源文件' : null,
      remoteSummary: activeRemote != null
          ? '${activeRemote.blobHashes.length} 个资源文件'
          : null,
      fieldDiffs: CloudSyncCodecs.diffCustomSkill(
        local?.payload,
        activeRemote?.payload,
      ),
    );
  }

  Future<_PreparedUsageLedgerScope> _prepareUsageLedgerScope({
    required PromptLibrarySyncMode mode,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required UsageLedgerService ledger,
    required CloudSyncState state,
  }) async {
    final scopeId = CloudSyncScope.usageLedger.id;
    final remoteRev = readJsonInt(remoteScope, 'revision');
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final localBuckets = ledger.exportMonthlyBuckets();
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );

    final inlineRemote = <String, Map<String, dynamic>>{};
    final blobRemote = <String, CloudSyncDocumentRecord>{};
    final remoteDigests = <String, String>{};
    final remoteInlineDigestInputs = <String, Object?>{};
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
        remoteInlineDigestInputs[doc.docKey] = doc.payload;
      }
    }
    if (remoteInlineDigestInputs.isNotEmpty) {
      remoteDigests.addAll(
        await CloudSyncCodecs.stableJsonDigestBatchAsync(
          remoteInlineDigestInputs,
        ),
      );
    }

    final localDigests = await CloudSyncCodecs.stableJsonDigestBatchAsync({
      for (final entry in localBuckets.entries) entry.key: entry.value,
    });

    final allMonths = <String>{
      ...localBuckets.keys,
      ...inlineRemote.keys,
      ...blobRemote.keys,
    }.toList()..sort();

    final items = <_PreparedLedgerMonthItem>[];
    for (final month in allMonths) {
      final key = 'month:$month';
      final local = localBuckets[month];
      final localDigest = localDigests[month];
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
    if (keys is Map<Object?, Object?>) {
      requests += keys.length;
    } else if (bucket['records'] case final Map<Object?, Object?> records) {
      requests += records.length;
    } else if (bucket['records'] case final List<Object?> records) {
      requests += records.length;
    }

    final archivedDays = bucket['archivedDays'];
    if (archivedDays is Map) {
      for (final providers in archivedDays.values) {
        if (providers is! Map) continue;
        for (final models in providers.values) {
          if (models is! Map) continue;
          for (final leaf in models.values) {
            if (leaf is Map) {
              requests += readJsonInt(leaf, 'requests');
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
          final count = readJsonInt(rec, 'count', 1);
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
              final count = readJsonInt(leaf, 'count');
              if (count > 0) images += count;
            }
          }
        }
      }
    }

    return (requests: requests, images: images);
  }
}
