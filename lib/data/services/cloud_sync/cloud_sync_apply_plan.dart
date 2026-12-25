part of '../cloud_sync_service.dart';

/// 阶段二同步执行器：持有各作用域共享的变更缓冲状态，替代巨型单函数
class _ApplyPlanRunner {
  _ApplyPlanRunner({
    required this.service,
    required this.plan,
    required this.ctx,
    required this.client,
    required this.adapter,
    required this.resolutions,
    required this.conflictPolicy,
    required this.status,
  }) : config = ctx.config,
       mode = ctx.mode,
       state = ctx.initialState,
       nowUtc = DateTime.now().toUtc(),
       warnings = List<String>.from(ctx.warnings),
       nextRevisions = Map<String, int>.from(ctx.initialState.scopeRevisions),
       nextTombstones = {
         for (final e in ctx.initialState.scopeTombstones.entries)
           e.key: Map<String, DateTime>.from(e.value),
       },
       nextDigests = {
         for (final e in ctx.initialState.pushedDocDigests.entries)
           e.key: Map<String, String>.from(e.value),
       },
       nextUpdatedAt = Map<String, String>.from(
         ctx.initialState.pushedDocUpdatedAt,
       ),
       nextBaseDocPayloads = {
         for (final e in ctx.initialState.baseDocPayloads.entries)
           e.key: {
             for (final d in e.value.entries)
               d.key: Map<String, dynamic>.from(d.value),
           },
       },
       nextLocalDocDigests = Map<String, String>.from(
         ctx.initialState.localDocDigests,
       ),
       nextLocalDocModifiedAt = Map<String, String>.from(
         ctx.initialState.localDocModifiedAt,
       ),
       nextSessionFingerprints = Map<String, SessionSyncFingerprint>.from(
         ctx.initialState.sessionFingerprints,
       ),
       nextVectorFingerprints = Map<String, VectorSyncFingerprint>.from(
         ctx.initialState.vectorFingerprints,
       ),
       nextSkillResourceFingerprints =
           Map<String, SkillResourceFingerprint>.from(
             ctx.initialState.skillResourceFingerprints,
           ),
       workingConfig = adapter.readConfig();

  final CloudSyncService service;
  final CloudSyncPlan plan;
  final _PreparedSyncContext ctx;
  final _CountingHttpClient client;
  final CloudSyncLocalAdapter adapter;
  final Map<String, CloudSyncResolution> resolutions;
  final CloudSyncConflictPolicy conflictPolicy;
  final void Function(String msg) status;

  final CloudSyncConfig config;
  final PromptLibrarySyncMode mode;
  final CloudSyncState state;
  final DateTime nowUtc;
  final List<String> warnings;
  final Map<CloudSyncScope, CloudSyncScopeSummary> scopeSummaries = {};
  final List<CloudSyncDiffItem> recordedItems = [];
  int skippedConflicts = 0;

  final Map<String, int> nextRevisions;
  final Map<String, Map<String, DateTime>> nextTombstones;
  final Map<String, Map<String, String>> nextDigests;
  final Map<String, String> nextUpdatedAt;
  final Map<String, Map<String, Map<String, dynamic>>> nextBaseDocPayloads;
  final Map<String, String> nextLocalDocDigests;
  final Map<String, String> nextLocalDocModifiedAt;
  Map<String, SessionSyncFingerprint> nextSessionFingerprints;

  void recordBaseDocPayload(
    String scopeId,
    String docKey,
    Map<String, dynamic> payload,
  ) {
    final scopeMap = nextBaseDocPayloads.putIfAbsent(
      scopeId,
      () => <String, Map<String, dynamic>>{},
    );
    scopeMap[docKey] = Map<String, dynamic>.from(payload);
  }

  void removeBaseDocPayload(String scopeId, String docKey) {
    nextBaseDocPayloads[scopeId]?.remove(docKey);
  }

  Map<String, VectorSyncFingerprint> nextVectorFingerprints;
  Map<String, SkillResourceFingerprint> nextSkillResourceFingerprints;

  final Map<String, CloudPendingBlob> pendingUploadBlobs = {};
  final Map<String, List<CloudSyncDocumentRecord>> pendingPushDocs = {};
  List<RemotePromptEntryRecord>? pendingPromptPushEntries;
  bool promptPushRequested = false;

  final Map<CloudSyncScope, List<CloudSyncDiffItem>> scopeRecordedItems = {};
  final Map<CloudSyncScope, List<String>> scopeWarnings = {};

  final Map<String, String> neededDownloadBlobs = {};
  final Map<CloudSyncScope, Future<void> Function(Map<String, Uint8List>)>
  nonConfigPostDownloadApplies = {};
  final Map<CloudSyncScope, Future<void> Function(Map<String, Uint8List>)>
  configPostDownloadApplies = {};
  AppConfig workingConfig;
  bool configChanged = false;
  bool promptLibraryChanged = false;
  bool inboxChanged = false;
  bool sessionsChanged = false;
  bool ledgerChanged = false;
  bool vectorsChanged = false;

  List<CloudSyncDiffItem> _recordedItemsFor(CloudSyncScope scope) =>
      scopeRecordedItems.putIfAbsent(scope, () => <CloudSyncDiffItem>[]);

  List<String> _warningsFor(CloudSyncScope scope) =>
      scopeWarnings.putIfAbsent(scope, () => <String>[]);

  CloudSyncResolution resolveFor(CloudSyncDiffItem item) {
    final explicit = resolutions[item.id];
    if (explicit != null) return explicit;
    if (item.isConflict) {
      return switch (conflictPolicy) {
        CloudSyncConflictPolicy.skipConflicts => CloudSyncResolution.skip,
        CloudSyncConflictPolicy.preferLocal => CloudSyncResolution.keepLocal,
        CloudSyncConflictPolicy.preferRemote => CloudSyncResolution.keepRemote,
        CloudSyncConflictPolicy.autoMerge => item.defaultResolution,
      };
    }
    return item.defaultResolution;
  }

  Future<CloudSyncResult> execute() async {
    await CloudSyncTransport.runBounded<CloudSyncScope, void>(
      CloudSyncScope.orderedAll,
      (scope, _) async {
        switch (scope) {
          case CloudSyncScope.promptLibrary:
            await _applyPromptLibraryScope();
          case CloudSyncScope.promptInbox:
            await _applyInboxScope();
          case CloudSyncScope.agentBundle:
            await _applyAgentBundleScope();
          case CloudSyncScope.preferences:
            _applyPreferencesScope();
          case CloudSyncScope.usageLedger:
            await _applyUsageLedgerScope();
          case CloudSyncScope.providerProfiles:
            await _applyProviderProfilesScope();
          case CloudSyncScope.sessions:
            await _applySessionsScope();
          case CloudSyncScope.libraryVectors:
            await _applyVectorsScope();
        }
      },
      concurrency: CloudSyncTransport.defaultFileIoConcurrency,
    );
    for (final scope in CloudSyncScope.orderedAll) {
      final items = scopeRecordedItems[scope];
      if (items != null) recordedItems.addAll(items);
      final w = scopeWarnings[scope];
      if (w != null) warnings.addAll(w);
    }
    // 各作用域并发收集结束后统一剔除本轮即将上传的哈希，避免竞态重复下载
    neededDownloadBlobs.removeWhere(
      (h, _) => pendingUploadBlobs.containsKey(h),
    );
    return _commitAndFinish();
  }

  Future<CloudSyncResult> _commitAndFinish() async {
    // -------------------- 2. 全模块统一 Blob 查重 & 有界并发增量上传 --------------------
    var uploadedBlobs = 0;
    if (pendingUploadBlobs.isNotEmpty) {
      status('正在校验 ${pendingUploadBlobs.length} 个文件哈希...');
      final missingHashes = await service._checkMissingBlobs(
        client,
        config,
        pendingUploadBlobs.keys.toList(growable: false),
      );
      final toUpload = <CloudPendingBlob>[
        for (final h in missingHashes)
          if (pendingUploadBlobs[h] != null) pendingUploadBlobs[h]!,
      ];
      if (toUpload.isNotEmpty) {
        var completed = 0;
        status('正在上传文件 (0/${toUpload.length})...');
        await CloudSyncTransport.runBounded<CloudPendingBlob, void>(toUpload, (
          blob,
          _,
        ) async {
          await service._uploadBlob(client, config, blob);
          uploadedBlobs++;
          completed++;
          status('正在上传文件 ($completed/${toUpload.length})...');
        }, concurrency: CloudSyncTransport.defaultBlobConcurrency);
      }
    }

    // -------------------- 3. 全模块合并批量 Push（多批次有界并发） --------------------
    final hasAnyPush = promptPushRequested || pendingPushDocs.isNotEmpty;
    if (hasAnyPush) {
      status('正在批量推送本地变更...');
      final modeStr = mode == PromptLibrarySyncMode.forcePush
          ? 'replace'
          : 'merge';
      final promptList = pendingPromptPushEntries;
      if (promptList != null &&
          modeStr != 'replace' &&
          promptList.length > CloudSyncService._pushPromptBatchSize) {
        final chunks = <List<RemotePromptEntryRecord>>[
          for (
            var i = 0;
            i < promptList.length;
            i += CloudSyncService._pushPromptBatchSize
          )
            promptList.sublist(
              i,
              (i + CloudSyncService._pushPromptBatchSize < promptList.length)
                  ? i + CloudSyncService._pushPromptBatchSize
                  : promptList.length,
            ),
        ];
        await CloudSyncTransport.runBounded<
          List<RemotePromptEntryRecord>,
          void
        >(chunks, (chunk, index) async {
          final isLast = index == chunks.length - 1;
          final pushedRevs = await service._pushV2Batch(
            client,
            config,
            mode: modeStr,
            promptEntries: chunk,
            documentsByScope: isLast ? pendingPushDocs : const {},
          );
          // 仅对未跳过远端冲突的作用域推进游标，并发乱序响应时保留最大 revision
          for (final e in pushedRevs.entries) {
            if (!service._scopeHadSkippedConflict(e.key, recordedItems)) {
              final prev = nextRevisions[e.key] ?? 0;
              if (e.value > prev) {
                nextRevisions[e.key] = e.value;
              }
            }
          }
        }, concurrency: CloudSyncTransport.defaultPushBatchConcurrency);
      } else {
        final pushedRevs = await service._pushV2Batch(
          client,
          config,
          mode: modeStr,
          promptEntries: promptPushRequested ? (promptList ?? const []) : null,
          documentsByScope: pendingPushDocs,
        );
        for (final e in pushedRevs.entries) {
          if (!service._scopeHadSkippedConflict(e.key, recordedItems)) {
            nextRevisions[e.key] = e.value;
          }
        }
      }
    }

    // -------------------- 4. 全模块有界并发去重下载缺失远端 Blob --------------------
    var downloadedBlobs = 0;
    final downloadedBytesMap = <String, Uint8List>{};
    if (neededDownloadBlobs.isNotEmpty) {
      final hashList = neededDownloadBlobs.keys.toList(growable: false);
      var completed = 0;
      status('正在下载文件 (0/${hashList.length})...');
      await CloudSyncTransport.runBounded<String, void>(hashList, (h, _) async {
        final bytes = await service._downloadBlob(client, config, h);
        if (bytes != null) {
          downloadedBytesMap[h] = bytes;
          downloadedBlobs++;
        }
        completed++;
        status('正在下载文件 ($completed/${hashList.length})...');
      }, concurrency: CloudSyncTransport.defaultBlobConcurrency);
    }

    // -------------------- 5. 统一落盘并回调刷新宿主状态 --------------------
    if (nonConfigPostDownloadApplies.isNotEmpty ||
        configPostDownloadApplies.isNotEmpty) {
      status('正在应用云端同步数据...');
      final availableBlobBytes = <String, Uint8List>{
        for (final e in pendingUploadBlobs.entries) e.key: e.value.bytes,
        ...downloadedBytesMap,
      };
      final nonConfigTasks = <Future<void> Function(Map<String, Uint8List>)>[];
      final promptLibApply =
          nonConfigPostDownloadApplies[CloudSyncScope.promptLibrary];
      final promptInboxApply =
          nonConfigPostDownloadApplies[CloudSyncScope.promptInbox];
      if (promptLibApply != null || promptInboxApply != null) {
        // promptLibrary 与 promptInbox 共用 prompt_previews/ 目录且各自落盘后均会清理孤儿图，
        // 必须合并为同一串行任务，避免并发互相误删刚写入磁盘的托管图片
        nonConfigTasks.add((blobBytes) async {
          if (promptLibApply != null) await promptLibApply(blobBytes);
          if (promptInboxApply != null) await promptInboxApply(blobBytes);
        });
      }
      for (final scope in CloudSyncScope.orderedAll) {
        if (scope == CloudSyncScope.promptLibrary ||
            scope == CloudSyncScope.promptInbox) {
          continue;
        }
        final apply = nonConfigPostDownloadApplies[scope];
        if (apply != null) {
          nonConfigTasks.add(apply);
        }
      }
      if (nonConfigTasks.isNotEmpty) {
        await CloudSyncTransport.runBounded<
          Future<void> Function(Map<String, Uint8List>),
          void
        >(
          nonConfigTasks,
          (apply, _) => apply(availableBlobBytes),
          concurrency: CloudSyncTransport.defaultFileIoConcurrency,
        );
      }
      // 串行按固定依赖顺序应用会修改 workingConfig 的配置回调：
      // preferences 必须在 agentBundle 之前执行，确保 agentBundle 合并/删预设后校验并修正悬空的 activePresetId
      const configApplyOrder = <CloudSyncScope>[
        CloudSyncScope.preferences,
        CloudSyncScope.agentBundle,
        CloudSyncScope.providerProfiles,
      ];
      for (final scope in configApplyOrder) {
        final apply = configPostDownloadApplies[scope];
        if (apply != null) {
          await apply(availableBlobBytes);
        }
      }
    }
    if (configChanged) {
      await adapter.applyConfig(workingConfig);
    }
    if (promptLibraryChanged || inboxChanged) {
      await adapter.onPromptLibraryApplied();
    }
    if (sessionsChanged) {
      await adapter.onSessionsApplied();
    }
    if (ledgerChanged) {
      await adapter.onUsageLedgerApplied();
    }
    if (vectorsChanged) {
      await adapter.onVectorsApplied();
    }

    // 同步完成后对齐已落盘配置作用域的本地追踪基线，避免已同步项残留旧脏时间戳
    final skippedCompositeKeys = <String>{
      for (final item in recordedItems)
        if (item.appliedResolution == CloudSyncResolution.skip)
          '${item.scope.id}:${item.itemKey}',
    };
    final syncedConfigScopes = <String>{
      if (ctx.providerProfiles != null) CloudSyncScope.providerProfiles.id,
      if (ctx.preferences != null) CloudSyncScope.preferences.id,
      if (ctx.agentBundle != null) CloudSyncScope.agentBundle.id,
    };
    if (syncedConfigScopes.isNotEmpty) {
      final finalTrackDigests = CloudSyncService.computeLocalConfigTrackDigests(
        workingConfig,
      );
      for (final entry in finalTrackDigests.entries) {
        final compositeKey = entry.key;
        final sep = compositeKey.indexOf(':');
        final scopeId = sep > 0 ? compositeKey.substring(0, sep) : '';
        if (!syncedConfigScopes.contains(scopeId)) continue;
        if (skippedCompositeKeys.contains(compositeKey)) continue;
        nextLocalDocDigests[compositeKey] = entry.value;
        nextLocalDocModifiedAt.remove(compositeKey);
      }
      final staleKeys = nextLocalDocDigests.keys
          .where((k) {
            final sep = k.indexOf(':');
            final scopeId = sep > 0 ? k.substring(0, sep) : '';
            return syncedConfigScopes.contains(scopeId) &&
                !finalTrackDigests.containsKey(k) &&
                !skippedCompositeKeys.contains(k);
          })
          .toList(growable: false);
      for (final k in staleKeys) {
        nextLocalDocDigests.remove(k);
        nextLocalDocModifiedAt.remove(k);
      }
    }

    // 6. 更新本地持久化状态与当日请求计数（preview 阶段的请求已计入 state）
    final today = CloudSyncState.todayUtcDateKey(nowUtc);
    final nextDailyCount =
        (state.dailyRequestDate == today ? state.dailyRequestCount : 0) +
        client.requestCount;
    final nextState = CloudSyncState(
      lastSyncAt: nowUtc,
      lastWorkerProtocolVersion: ctx.workerProtocolVersion,
      scopeRevisions: nextRevisions,
      scopeTombstones: nextTombstones,
      pushedDocDigests: nextDigests,
      pushedDocUpdatedAt: nextUpdatedAt,
      baseDocPayloads: nextBaseDocPayloads,
      localDocDigests: nextLocalDocDigests,
      localDocModifiedAt: nextLocalDocModifiedAt,
      sessionFingerprints: nextSessionFingerprints,
      vectorFingerprints: nextVectorFingerprints,
      skillResourceFingerprints: nextSkillResourceFingerprints,
      dailyRequestDate: today,
      dailyRequestCount: nextDailyCount,
    );
    await service._library.saveCloudSyncState(nextState);

    final result = CloudSyncResult(
      mode: mode,
      scopes: scopeSummaries,
      uploadedBlobs: uploadedBlobs,
      downloadedBlobs: downloadedBlobs,
      httpRequests: plan.httpRequests + client.requestCount,
      dailyRequestsUsed: nextDailyCount,
      dailyRequestBudget: config.normalizedDailyRequestBudget,
      workerProtocolVersion: ctx.workerProtocolVersion,
      warnings: warnings,
      items: List.unmodifiable(recordedItems),
      skippedConflicts: skippedConflicts,
      syncedAt: nowUtc,
    );

    // 7. 持久化本次同步明细记录（仅记录有变动、有警告或手动触发的同步，避免无变动自动轮询刷屏）
    if (!ctx.isAuto ||
        result.hasChanges ||
        recordedItems.isNotEmpty ||
        warnings.isNotEmpty) {
      final conflictResolved = recordedItems
          .where(
            (i) =>
                i.isConflict &&
                i.appliedResolution != null &&
                i.appliedResolution != CloudSyncResolution.skip,
          )
          .length;
      final skippedCount = recordedItems
          .where((i) => i.appliedResolution == CloudSyncResolution.skip)
          .length;
      await service._library.appendCloudSyncHistory(
        CloudSyncHistoryRecord(
          id: 'sync_${nowUtc.millisecondsSinceEpoch}',
          syncedAt: nowUtc,
          mode: mode,
          isAuto: ctx.isAuto,
          httpRequests: result.httpRequests,
          uploadedBlobs: uploadedBlobs,
          downloadedBlobs: downloadedBlobs,
          pushedCount: result.totalPushed,
          pulledCount: result.totalPulled,
          deletedLocalCount: result.totalDeletedLocal,
          deletedRemoteCount: result.totalDeletedRemote,
          conflictResolvedCount: conflictResolved,
          skippedCount: skippedCount,
          warnings: warnings,
          items: List.unmodifiable(recordedItems),
        ),
      );
    }

    return result;
  }
}

extension _CloudSyncApplyPlanExt on CloudSyncService {
  /// 阶段二：按用户（或策略）裁决后的 [resolutions] 执行同步计划，不重复 pull
  Future<CloudSyncResult> _executeSyncPlan(
    CloudSyncPlan plan, {
    required CloudSyncLocalAdapter adapter,
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
    void Function(String stage)? onStatus,
  }) async {
    if (plan.skippedByBudget) {
      return CloudSyncResult(
        mode: plan.mode,
        scopes: const {},
        uploadedBlobs: 0,
        downloadedBlobs: 0,
        httpRequests: 0,
        dailyRequestsUsed: plan.dailyRequestsUsed,
        dailyRequestBudget: plan.dailyRequestBudget,
        workerProtocolVersion: plan.workerProtocolVersion,
        skippedByBudget: true,
        warnings: plan.warnings,
        syncedAt: plan.generatedAt,
      );
    }

    final ctx = plan.executionContext;
    if (ctx is! _PreparedSyncContext) {
      throw const PromptLibrarySyncException('同步计划已失效，请重新检查变更');
    }

    void status(String msg) => onStatus?.call(msg);

    if (ctx.isLegacyV1Fallback) {
      return _fallbackLegacyV1Sync(
        config: ctx.config,
        adapter: adapter,
        mode: ctx.mode,
        state: ctx.initialState,
        initialRequests: plan.httpRequests,
        status: status,
      );
    }

    return _withClient((client) {
      final runner = _ApplyPlanRunner(
        service: this,
        plan: plan,
        ctx: ctx,
        client: client,
        adapter: adapter,
        resolutions: resolutions,
        conflictPolicy: conflictPolicy,
        status: status,
      );
      return runner.execute();
    });
  }
}
