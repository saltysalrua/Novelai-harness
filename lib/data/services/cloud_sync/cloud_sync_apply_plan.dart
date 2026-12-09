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

  final Map<String, CloudPendingBlob> pendingUploadBlobs = {};
  final Map<String, List<CloudSyncDocumentRecord>> pendingPushDocs = {};
  List<RemotePromptEntryRecord>? pendingPromptPushEntries;
  bool promptPushRequested = false;

  final Map<String, String> neededDownloadBlobs = {};
  final List<Future<void> Function(Map<String, Uint8List>)>
  postDownloadApplies = [];
  AppConfig workingConfig;
  bool configChanged = false;
  bool promptLibraryChanged = false;
  bool inboxChanged = false;
  bool sessionsChanged = false;
  bool ledgerChanged = false;
  bool vectorsChanged = false;

  CloudSyncResolution resolveFor(CloudSyncDiffItem item) {
    final explicit = resolutions[item.id];
    if (explicit != null) return explicit;
    if (item.isConflict) {
      return switch (conflictPolicy) {
        CloudSyncConflictPolicy.skipConflicts => CloudSyncResolution.skip,
        CloudSyncConflictPolicy.preferLocal => CloudSyncResolution.keepLocal,
        CloudSyncConflictPolicy.preferRemote =>
          CloudSyncResolution.keepRemote,
        CloudSyncConflictPolicy.autoMerge => item.defaultResolution,
      };
    }
    return item.defaultResolution;
  }

  Future<CloudSyncResult> execute() async {
    await _applyPromptLibraryScope();
    await _applyInboxScope();
    _applyPreferencesScope();
    await _applyAgentBundleScope();
    await _applyUsageLedgerScope();
    await _applyProviderProfilesScope();
    await _applySessionsScope();
    await _applyVectorsScope();
    return _commitAndFinish();
  }

  Future<CloudSyncResult> _commitAndFinish() async {
    // -------------------- 2. 全模块统一 Blob 查重 & 增量上传 --------------------
    var uploadedBlobs = 0;
    if (pendingUploadBlobs.isNotEmpty) {
      status('正在校验 ${pendingUploadBlobs.length} 个文件哈希...');
      final missingHashes = await service._checkMissingBlobs(
        client,
        config,
        pendingUploadBlobs.keys.toList(growable: false),
      );
      for (var i = 0; i < missingHashes.length; i++) {
        final h = missingHashes[i];
        final blob = pendingUploadBlobs[h];
        if (blob == null) continue;
        status('正在上传文件 (${i + 1}/${missingHashes.length})...');
        await service._uploadBlob(client, config, blob);
        uploadedBlobs++;
      }
    }

    // -------------------- 3. 全模块合并单次批量 Push --------------------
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
        for (var i = 0; i < promptList.length; i += CloudSyncService._pushPromptBatchSize) {
          final end = (i + CloudSyncService._pushPromptBatchSize < promptList.length)
              ? i + CloudSyncService._pushPromptBatchSize
              : promptList.length;
          final isLast = end == promptList.length;
          final pushedRevs = await service._pushV2Batch(
            client,
            config,
            mode: modeStr,
            promptEntries: promptList.sublist(i, end),
            documentsByScope: isLast ? pendingPushDocs : const {},
          );
          // 仅对未跳过远端冲突的作用域推进游标
          for (final e in pushedRevs.entries) {
            if (!service._scopeHadSkippedConflict(e.key, recordedItems)) {
              nextRevisions[e.key] = e.value;
            }
          }
        }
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

    // -------------------- 4. 全模块去重下载缺失远端 Blob --------------------
    var downloadedBlobs = 0;
    final downloadedBytesMap = <String, Uint8List>{};
    if (neededDownloadBlobs.isNotEmpty) {
      final hashList = neededDownloadBlobs.keys.toList(growable: false);
      for (var i = 0; i < hashList.length; i++) {
        final h = hashList[i];
        status('正在下载文件 (${i + 1}/${hashList.length})...');
        final bytes = await service._downloadBlob(client, config, h);
        if (bytes != null) {
          downloadedBytesMap[h] = bytes;
          downloadedBlobs++;
        }
      }
    }

    // -------------------- 5. 统一落盘并回调刷新宿主状态 --------------------
    if (postDownloadApplies.isNotEmpty) {
      status('正在应用云端同步数据...');
      for (final apply in postDownloadApplies) {
        await apply(downloadedBytesMap);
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
