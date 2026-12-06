import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/harness/mcp/mcp_models.dart';
import '../../core/harness/presets/agent_preset.dart';
import '../../core/harness/skills/skills.dart';
import '../../core/harness/tools/agent_tool.dart';
import '../models/app_config.dart';
import '../models/cloud_sync_models.dart';
import '../models/prompt_library_models.dart';
import '../models/prompt_library_sync_models.dart';
import '../models/skill_package.dart';
import 'cloud_sync_codecs.dart';
import 'cloud_sync_crypto.dart';
import 'prompt_library_service.dart';
import 'prompt_library_sync_service.dart';
import 'prompt_library_vector_service.dart';
import 'session_log_service.dart';
import 'skill_package_service.dart';
import 'usage_ledger_service.dart';

part 'cloud_sync_plan_helpers.dart';

/// 全域云同步本地数据宿主适配器（解耦 ViewModel 与底层服务，便于纯 Dart 单测注入）
abstract interface class CloudSyncLocalAdapter {
  AppConfig readConfig();
  Future<void> applyConfig(AppConfig nextConfig);
  UsageLedgerService? get usageLedger;
  SessionLogService? get sessionLog;
  SkillPackageService? get skillPackageService;
  PromptLibraryVectorService? get vectorService;
  Future<void> onPromptLibraryApplied();
  Future<void> onSessionsApplied();
  Future<void> onUsageLedgerApplied();
  Future<void> onVectorsApplied();
}

/// 精确记录每次 HTTP 请求数的包装客户端
class _CountingHttpClient {
  _CountingHttpClient(this._inner);

  final http.Client _inner;
  int requestCount = 0;

  Future<http.Response> get(
    Uri url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) {
    requestCount++;
    return _inner.get(url, headers: headers).timeout(timeout);
  }

  Future<http.Response> post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 45),
  }) {
    requestCount++;
    return _inner.post(url, headers: headers, body: body).timeout(timeout);
  }

  Future<http.Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 60),
  }) {
    requestCount++;
    return _inner.put(url, headers: headers, body: body).timeout(timeout);
  }
}

/// 全域云同步核心服务 (Cloudflare Workers + D1, Protocol v2)
///
/// 两阶段安全同步架构：
/// 1. [previewSync]：仅发起 1 次批量 pull，执行 3-way 变更与冲突分析，零写入零副作用，
///    输出可供 Diff 界面展示与逐项裁决的 [CloudSyncPlan]。
/// 2. [applySyncPlan]：复用预览结果直接执行 Blob 去重传输、单次批量 push 与本地落盘，
///    不重复 pull，不浪费免费请求额度，并持久化本次同步明细到历史记录。
///
/// 安全保障：
/// - `provider_profiles` 按单供应商 / 单 HTTP MCP / 语义检索 / 激活选择细粒度同步，
///   彻底杜绝整表覆盖导致的本地供应商丢失与 API Key 清空。
/// - E2EE 密钥按单槽位（NovelAI / AnySearch / 各 LLM / 各 MCP）双向合并与冲突检测，
///   空远端值绝不擦除本地已有密钥。
/// - 用户显式选择“保留本地”覆盖冲突时自动递增推送时间戳，保证 Worker v2 无条件接受。
class CloudSyncService {
  CloudSyncService({
    PromptLibraryService? libraryService,
    PromptLibrarySyncService? legacyPromptSync,
    http.Client? httpClient,
    this.blobCacheRootProvider,
  }) : _library = libraryService ?? PromptLibraryService.instance,
       _legacyPromptSync = legacyPromptSync ?? PromptLibrarySyncService.instance,
       _injectedClient = httpClient;

  static final CloudSyncService instance = CloudSyncService();

  static const int _maxBlobBytes = 8 * 1024 * 1024;
  static const int _inlineSessionLimitBytes = 48 * 1024;
  static const int _inlineLedgerLimitBytes = 128 * 1024;
  static const int _pushPromptBatchSize = 100;

  final PromptLibraryService _library;
  final PromptLibrarySyncService _legacyPromptSync;
  final http.Client? _injectedClient;
  final Future<String> Function()? blobCacheRootProvider;

  Future<CloudSyncResult>? _inFlightSync;

  /// 测试连接并读取 Worker 协议版本、能力声明、各模块统计与存储占用 (1 次 HTTP 请求)
  Future<CloudSyncHealth> testConnection(CloudSyncConfig config) async {
    _validateConfig(config);
    final uri = config.resolveApiUri('/api/health', {
      'namespace': config.normalizedNamespace,
    });
    if (uri == null) {
      throw const PromptLibrarySyncException('同步服务地址格式无效');
    }
    return _withClient((client) async {
      final resp = await client.get(uri, headers: _authHeaders(config));
      final data = _decodeJsonResponse(resp);
      final health = CloudSyncHealth.fromJson(data);
      final state = await _library.loadCloudSyncState();
      await _recordDailyRequests(
        state,
        client.requestCount,
        protocolVersion: health.protocolVersion,
      );
      return health;
    });
  }

  /// 清理云端未被任何有效词条或文档引用的孤儿分块 (1 次 HTTP 请求)
  Future<int> runGarbageCollection(CloudSyncConfig config) async {
    _validateConfig(config);
    final uri = config.resolveApiUri('/api/blobs/gc');
    if (uri == null) {
      throw const PromptLibrarySyncException('同步服务地址格式无效');
    }
    return _withClient((client) async {
      var resp = await client.post(uri, headers: _authHeaders(config));
      if (resp.statusCode == 404) {
        final legacyUri = config.resolveApiUri('/api/images/gc')!;
        resp = await client.post(legacyUri, headers: _authHeaders(config));
      }
      final data = _decodeJsonResponse(resp);
      final state = await _library.loadCloudSyncState();
      await _recordDailyRequests(state, client.requestCount);
      return (data['deletedBlobs'] as num?)?.toInt() ??
          (data['deletedImages'] as num?)?.toInt() ??
          0;
    });
  }

  /// 阶段一：拉取云端增量并构建差异与冲突预览计划（零本地写入、零远端写入）
  Future<CloudSyncPlan> previewSync(
    CloudSyncConfig config, {
    required CloudSyncLocalAdapter adapter,
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    bool isAuto = false,
    void Function(String stage)? onStatus,
  }) async {
    _validateConfig(config);
    if (!config.hasAnyEnabledScope) {
      throw const PromptLibrarySyncException('请至少勾选一个需要同步的数据模块');
    }

    void status(String msg) => onStatus?.call(msg);

    final state = await _library.loadCloudSyncState();
    final budget = config.normalizedDailyRequestBudget;
    final usedToday = state.requestsUsedToday();
    final nowUtc = DateTime.now().toUtc();

    if (isAuto && usedToday >= budget) {
      return CloudSyncPlan(
        mode: mode,
        items: const [],
        warnings: ['今日自动同步请求已达上限 ($usedToday/$budget)，已暂停自动同步以保护免费额度'],
        workerProtocolVersion: state.lastWorkerProtocolVersion,
        httpRequests: 0,
        dailyRequestsUsed: usedToday,
        dailyRequestBudget: budget,
        skippedByBudget: true,
        generatedAt: nowUtc,
      );
    }

    return _withClient((client) async {
      final enabledList = CloudSyncScope.orderedAll
          .where(config.isScopeEnabled)
          .toList(growable: false);

      status('正在批量检查云端变更...');
      final pullUri = config.resolveApiUri('/api/v2/sync/pull')!;
      final cursors = <String, int>{};
      final fullScopes = <String>[];
      final localConfigForCursor = adapter.readConfig();
      for (final scope in enabledList) {
        final rev = state.scopeRevisions[scope.id];
        final needsProviderGranularMigration =
            scope == CloudSyncScope.providerProfiles &&
            (state.pushedDocDigests[scope.id]?.containsKey(
                  CloudSyncCodecs.legacyProfilesDocKey,
                ) ??
                false) &&
            !(state.pushedDocDigests[scope.id]?.keys.any(
                  CloudSyncCodecs.isGranularProviderDocKey,
                ) ??
                false);
        // 若开启了 E2EE 且本机密钥相对上次同步发生变动，拉取完整 provider_profiles 以便与远端 secrets_e2ee 逐槽位无损合并
        final localSecretsChangedForE2ee =
            scope == CloudSyncScope.providerProfiles &&
            config.canSyncSecretsE2ee &&
            _hasLocalSecretSlotChanges(
              localConfigForCursor,
              state.pushedDocDigests[scope.id] ?? const {},
            );
        if (mode == PromptLibrarySyncMode.forcePull ||
            mode == PromptLibrarySyncMode.forcePush ||
            rev == null ||
            rev <= 0 ||
            needsProviderGranularMigration ||
            localSecretsChangedForE2ee) {
          fullScopes.add(scope.id);
        } else {
          cursors[scope.id] = rev;
        }
      }

      final pullResp = await client.post(
        pullUri,
        headers: _authHeaders(
          config,
          extra: const {'Content-Type': 'application/json'},
        ),
        body: jsonEncode({
          'namespace': config.normalizedNamespace,
          'scopes': [for (final s in enabledList) s.id],
          'cursors': cursors,
          'fullScopes': fullScopes,
        }),
      );

      if (pullResp.statusCode == 404) {
        await _recordDailyRequests(state, client.requestCount, protocolVersion: 1);
        final usedAfter = (await _library.loadCloudSyncState()).requestsUsedToday();
        return CloudSyncPlan(
          mode: mode,
          items: [
            CloudSyncDiffItem(
              id: 'legacy_v1::prompt_library',
              scope: CloudSyncScope.promptLibrary,
              itemKey: 'legacy_v1',
              title: '词组合预设库 (Worker v1 兼容模式)',
              subtitle: '检测到旧版 Worker，仅同步词库条目',
              action: mode == PromptLibrarySyncMode.forcePush
                  ? CloudSyncDiffAction.upload
                  : CloudSyncDiffAction.download,
              defaultResolution: mode == PromptLibrarySyncMode.forcePush
                  ? CloudSyncResolution.keepLocal
                  : CloudSyncResolution.keepRemote,
            ),
          ],
          warnings: const [
            '当前云端 Worker 仍为旧版 v1，本次仅同步词库条目；请重新执行 npm run deploy 升级到 v2',
          ],
          workerProtocolVersion: 1,
          httpRequests: client.requestCount,
          dailyRequestsUsed: usedAfter,
          dailyRequestBudget: budget,
          generatedAt: nowUtc,
          executionContext: _PreparedSyncContext(
            config: config,
            mode: mode,
            isAuto: isAuto,
            initialState: state,
            workerProtocolVersion: 1,
            preparedAtUtc: nowUtc,
            isLegacyV1Fallback: true,
          ),
        );
      }

      final pullJson = _decodeJsonResponse(pullResp);
      final workerProto = (pullJson['protocolVersion'] as num?)?.toInt() ?? 2;
      final remoteScopesRaw = pullJson['scopes'] is Map
          ? Map<String, dynamic>.from(pullJson['scopes'] as Map)
          : <String, dynamic>{};

      await _recordDailyRequests(
        state,
        client.requestCount,
        protocolVersion: workerProto,
      );
      final updatedStateAfterPull = await _library.loadCloudSyncState();

      final warnings = <String>[];
      final allDiffItems = <CloudSyncDiffItem>[];
      final localConfig = adapter.readConfig();

      // A. 词库 (prompt_library)
      _PreparedPromptLibraryScope? preparedPromptLib;
      if (config.isScopeEnabled(CloudSyncScope.promptLibrary)) {
        preparedPromptLib = await _preparePromptLibraryScope(
          mode: mode,
          usedCursor: cursors.containsKey(CloudSyncScope.promptLibrary.id),
          prevCursor: state.scopeRevisions[CloudSyncScope.promptLibrary.id],
          remoteScope: _mapOf(remoteScopesRaw[CloudSyncScope.promptLibrary.id]),
          state: state,
        );
        for (final item in preparedPromptLib.items) {
          allDiffItems.add(item.diffItem);
        }
      }

      // B. 待整理区 (prompt_inbox)
      _PreparedDocScope? preparedInbox;
      if (config.isScopeEnabled(CloudSyncScope.promptInbox)) {
        preparedInbox = await _prepareInboxScope(
          mode: mode,
          usedCursor: cursors.containsKey(CloudSyncScope.promptInbox.id),
          prevCursor: state.scopeRevisions[CloudSyncScope.promptInbox.id],
          remoteScope: _mapOf(remoteScopesRaw[CloudSyncScope.promptInbox.id]),
          state: state,
        );
        for (final item in preparedInbox.items) {
          allDiffItems.add(item.diffItem);
        }
      }

      // C. 通用偏好 & 默认参数 (preferences)
      _PreparedPreferencesScope? preparedPrefs;
      if (config.isScopeEnabled(CloudSyncScope.preferences)) {
        preparedPrefs = await _preparePreferencesScope(
          mode: mode,
          prevCursor: state.scopeRevisions[CloudSyncScope.preferences.id],
          remoteScope: _mapOf(remoteScopesRaw[CloudSyncScope.preferences.id]),
          localConfig: localConfig,
          state: state,
          nowUtc: nowUtc,
        );
        if (preparedPrefs.item != null) {
          allDiffItems.add(preparedPrefs.item!.diffItem);
        }
      }

      // D. Agent 预设 / 自定义工具 / 自定义技能包 (agent_bundle)
      _PreparedDocScope? preparedAgentBundle;
      if (config.isScopeEnabled(CloudSyncScope.agentBundle)) {
        preparedAgentBundle = await _prepareAgentBundleScope(
          mode: mode,
          usedCursor: cursors.containsKey(CloudSyncScope.agentBundle.id),
          prevCursor: state.scopeRevisions[CloudSyncScope.agentBundle.id],
          remoteScope: _mapOf(remoteScopesRaw[CloudSyncScope.agentBundle.id]),
          localConfig: localConfig,
          skillPkgSvc: adapter.skillPackageService,
          state: state,
          nowUtc: nowUtc,
        );
        for (final item in preparedAgentBundle.items) {
          allDiffItems.add(item.diffItem);
        }
      }

      // E. Token 账单账本 (usage_ledger)
      _PreparedUsageLedgerScope? preparedLedger;
      if (config.isScopeEnabled(CloudSyncScope.usageLedger) &&
          adapter.usageLedger != null) {
        preparedLedger = _prepareUsageLedgerScope(
          mode: mode,
          prevCursor: state.scopeRevisions[CloudSyncScope.usageLedger.id],
          remoteScope: _mapOf(remoteScopesRaw[CloudSyncScope.usageLedger.id]),
          ledger: adapter.usageLedger!,
          state: state,
        );
        for (final item in preparedLedger.items) {
          allDiffItems.add(item.diffItem);
        }
      }

      // F. 供应商/MCP/语义搜索档案 + 可选 E2EE 逐槽位密钥 (provider_profiles)
      _PreparedProviderProfilesScope? preparedProviders;
      if (config.isScopeEnabled(CloudSyncScope.providerProfiles)) {
        preparedProviders = _prepareProviderProfilesScope(
          config: config,
          mode: mode,
          usedCursor: cursors.containsKey(CloudSyncScope.providerProfiles.id),
          prevCursor: state.scopeRevisions[CloudSyncScope.providerProfiles.id],
          remoteScope: _mapOf(
            remoteScopesRaw[CloudSyncScope.providerProfiles.id],
          ),
          localConfig: localConfig,
          state: state,
          nowUtc: nowUtc,
          warnings: warnings,
        );
        for (final item in preparedProviders.profileItems) {
          allDiffItems.add(item.diffItem);
        }
        for (final item in preparedProviders.secretItems) {
          allDiffItems.add(item.diffItem);
        }
      }

      // G. Agent 对话会话历史 (sessions)
      _PreparedDocScope? preparedSessions;
      if (config.isScopeEnabled(CloudSyncScope.sessions) &&
          adapter.sessionLog != null &&
          adapter.sessionLog!.isInitialized) {
        preparedSessions = await _prepareSessionsScope(
          config: config,
          mode: mode,
          usedCursor: cursors.containsKey(CloudSyncScope.sessions.id),
          prevCursor: state.scopeRevisions[CloudSyncScope.sessions.id],
          remoteScope: _mapOf(remoteScopesRaw[CloudSyncScope.sessions.id]),
          sessionLog: adapter.sessionLog!,
          state: state,
          warnings: warnings,
        );
        for (final item in preparedSessions.items) {
          allDiffItems.add(item.diffItem);
        }
      }

      // H. 个人词库语义向量缓存 (library_vectors)
      _PreparedDocScope? preparedVectors;
      if (config.isScopeEnabled(CloudSyncScope.libraryVectors) &&
          adapter.vectorService != null) {
        preparedVectors = await _prepareVectorsScope(
          mode: mode,
          usedCursor: cursors.containsKey(CloudSyncScope.libraryVectors.id),
          prevCursor: state.scopeRevisions[CloudSyncScope.libraryVectors.id],
          remoteScope: _mapOf(
            remoteScopesRaw[CloudSyncScope.libraryVectors.id],
          ),
          vectorSvc: adapter.vectorService!,
          state: state,
          nowUtc: nowUtc,
          warnings: warnings,
        );
        for (final item in preparedVectors.items) {
          allDiffItems.add(item.diffItem);
        }
      }

      return CloudSyncPlan(
        mode: mode,
        items: List.unmodifiable(allDiffItems),
        warnings: List.unmodifiable(warnings),
        workerProtocolVersion: workerProto,
        httpRequests: client.requestCount,
        dailyRequestsUsed: updatedStateAfterPull.requestsUsedToday(nowUtc),
        dailyRequestBudget: budget,
        generatedAt: nowUtc,
        executionContext: _PreparedSyncContext(
          config: config,
          mode: mode,
          isAuto: isAuto,
          initialState: updatedStateAfterPull,
          workerProtocolVersion: workerProto,
          preparedAtUtc: nowUtc,
          warnings: warnings,
          promptLibrary: preparedPromptLib,
          promptInbox: preparedInbox,
          preferences: preparedPrefs,
          agentBundle: preparedAgentBundle,
          usageLedger: preparedLedger,
          providerProfiles: preparedProviders,
          sessions: preparedSessions,
          libraryVectors: preparedVectors,
        ),
      );
    });
  }

  /// 阶段二：按用户（或策略）裁决后的 [resolutions] 执行同步计划，不重复 pull
  Future<CloudSyncResult> applySyncPlan(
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

    return _withClient((client) async {
      final config = ctx.config;
      final mode = ctx.mode;
      final state = ctx.initialState;
      final nowUtc = DateTime.now().toUtc();
      final warnings = List<String>.from(ctx.warnings);
      final scopeSummaries = <CloudSyncScope, CloudSyncScopeSummary>{};
      final recordedItems = <CloudSyncDiffItem>[];
      var skippedConflicts = 0;

      final nextRevisions = Map<String, int>.from(state.scopeRevisions);
      final nextTombstones = <String, Map<String, DateTime>>{
        for (final e in state.scopeTombstones.entries)
          e.key: Map<String, DateTime>.from(e.value),
      };
      final nextDigests = <String, Map<String, String>>{
        for (final e in state.pushedDocDigests.entries)
          e.key: Map<String, String>.from(e.value),
      };
      final nextUpdatedAt = Map<String, String>.from(state.pushedDocUpdatedAt);

      final pendingUploadBlobs = <String, CloudPendingBlob>{};
      final pendingPushDocs = <String, List<CloudSyncDocumentRecord>>{};
      List<RemotePromptEntryRecord>? pendingPromptPushEntries;
      var promptPushRequested = false;

      final neededDownloadBlobs = <String, String>{};
      final postDownloadApplies =
          <Future<void> Function(Map<String, Uint8List>)>[];
      var workingConfig = adapter.readConfig();
      var configChanged = false;
      var promptLibraryChanged = false;
      var inboxChanged = false;
      var sessionsChanged = false;
      var ledgerChanged = false;
      var vectorsChanged = false;

      // -------------------- A. 应用词库 (prompt_library) --------------------
      if (ctx.promptLibrary != null) {
        final pl = ctx.promptLibrary!;
        final scopeId = CloudSyncScope.promptLibrary.id;
        final toPush = <RemotePromptEntryRecord>[];
        final pulledActive = <RemotePromptEntryRecord>[];
        final deletedLocalIds = <String>{};
        var deletedRemoteCount = 0;
        var hadSkippedRemote = false;

        final nextPromptTombs = Map<String, DateTime>.from(
          pl.legacyState.tombstones,
        )..addAll(pl.passiveRemoteTombstones);
        final updatedDigests = Map<String, String>.from(
          mode == PromptLibrarySyncMode.forcePull
              ? const <String, String>{}
              : pl.prevDigests,
        );
        // 保留未变动的本地条目摘要
        if (mode != PromptLibrarySyncMode.forcePull) {
          updatedDigests.addAll(pl.currentDigests);
        }

        for (final pItem in pl.items) {
          final res = resolveFor(pItem.diffItem);
          recordedItems.add(pItem.diffItem.copyWith(appliedResolution: res));
          if (res == CloudSyncResolution.skip) {
            if (pItem.diffItem.isConflict) skippedConflicts++;
            if (pItem.remoteRecord != null) hadSkippedRemote = true;
            continue;
          }
          if (res == CloudSyncResolution.keepLocal) {
            if (pItem.localRecord != null) {
              final pushRec = pItem.diffItem.isConflict
                  ? RemotePromptEntryRecord.fromLocalEntry(
                      pItem.localEntry!.copyWith(
                        updatedAt: _ensurePushTimestampBeatsRemote(
                          nowUtc,
                          pItem.remoteRecord?.effectiveTimestamp,
                        ),
                      ),
                      previewHash: pItem.localRecord!.previewHash,
                      previewExt: pItem.localRecord!.previewExt,
                      pathHashes: pl.localPathHashes,
                    )
                  : pItem.localRecord!;
              toPush.add(pushRec);
              nextPromptTombs.remove(pItem.entryId);
              if (pItem.localDigest != null) {
                updatedDigests[pItem.entryId] = pItem.localDigest!;
              }
            } else {
              final delTs = _ensurePushTimestampBeatsRemote(
                pItem.localTombstone ?? nowUtc,
                pItem.remoteRecord?.effectiveTimestamp,
              );
              toPush.add(
                RemotePromptEntryRecord.tombstone(
                  id: pItem.entryId,
                  deletedAt: delTs,
                ),
              );
              deletedRemoteCount++;
              nextPromptTombs[pItem.entryId] = delTs;
              updatedDigests.remove(pItem.entryId);
            }
          } else {
            // keepRemote
            final remote = pItem.remoteRecord;
            if (remote != null && !remote.isDeleted) {
              pulledActive.add(remote);
              nextPromptTombs.remove(pItem.entryId);
            } else {
              if (pItem.localEntry != null) {
                deletedLocalIds.add(pItem.entryId);
              }
              if (remote?.deletedAt != null) {
                nextPromptTombs[pItem.entryId] = remote!.deletedAt!;
              }
              updatedDigests.remove(pItem.entryId);
            }
          }
        }

        if (toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPromptPushEntries = toPush;
          promptPushRequested = true;
          await _collectFileBlobsForHashes(
            toPush
                .where((e) => !e.isDeleted)
                .expand((e) => e.allReferencedImageHashes),
            pl.localPathHashes,
            pendingUploadBlobs,
          );
        }

        final needImgs = [...pulledActive, ...pl.repairPreviews];
        for (final r in needImgs) {
          for (final h in r.allReferencedImageHashes) {
            if (!pl.hashToLocalPath.containsKey(h)) {
              neededDownloadBlobs.putIfAbsent(
                h,
                () => r.extHintForHash(h) ?? 'png',
              );
            }
          }
        }

        if (!hadSkippedRemote) {
          nextRevisions[scopeId] = pl.remoteRev;
        }
        final pushedActive = toPush.where((e) => !e.isDeleted).length;
        scopeSummaries[CloudSyncScope.promptLibrary] = CloudSyncScopeSummary(
          scope: CloudSyncScope.promptLibrary,
          pushed: pushedActive,
          pulled: pulledActive.length,
          deletedLocal: deletedLocalIds.length,
          deletedRemote: deletedRemoteCount,
          revision: hadSkippedRemote
              ? (pl.prevCursor ?? 0)
              : pl.remoteRev,
          unchanged:
              pushedActive == 0 &&
              pulledActive.isEmpty &&
              deletedLocalIds.isEmpty &&
              deletedRemoteCount == 0 &&
              pl.repairPreviews.isEmpty,
        );

        final needsLocalApply =
            pulledActive.isNotEmpty ||
            pl.repairPreviews.isNotEmpty ||
            deletedLocalIds.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull ||
            mode == PromptLibrarySyncMode.forcePush;
        if (needsLocalApply) {
          promptLibraryChanged =
              pulledActive.isNotEmpty ||
              pl.repairPreviews.isNotEmpty ||
              deletedLocalIds.isNotEmpty ||
              mode == PromptLibrarySyncMode.forcePull;
          postDownloadApplies.add((downloadedMap) async {
            final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
              pl.hashCache,
            );
            final pathMap = Map<String, String>.from(pl.hashToLocalPath);
            for (final h
                in needImgs.expand((r) => r.allReferencedImageHashes).toSet()) {
              if (pathMap.containsKey(h)) continue;
              final bytes = downloadedMap[h];
              if (bytes == null || bytes.isEmpty) continue;
              final ext = _detectExt(bytes, neededDownloadBlobs[h]);
              final saved = await _library.savePreviewImageBytes(
                bytes,
                extension: ext,
              );
              if (saved != null) {
                pathMap[h] = saved;
                _recordHashCache(hashCache, saved, h, ext);
              }
            }

            if (mode == PromptLibrarySyncMode.forcePush) {
              nextDigests[scopeId] = pl.currentDigests;
              await _library.saveSyncState(
                PromptLibrarySyncState(
                  lastSyncAt: nowUtc,
                  lastRevision: nextRevisions[scopeId] ?? pl.remoteRev,
                  tombstones: const {},
                  previewHashCache: _pruneHashCache(hashCache, pl.localEntries),
                ),
              );
              return;
            }

            final pulledById = {for (final r in pulledActive) r.id: r};
            final repairById = {for (final r in pl.repairPreviews) r.id: r};
            final merged = <PromptComboEntry>[];
            final existingIds = <String>{};

            for (final local in pl.localEntries) {
              if (deletedLocalIds.contains(local.id)) continue;
              existingIds.add(local.id);
              final pulled = pulledById[local.id];
              if (pulled != null) {
                merged.add(
                  pulled.toLocalEntry(
                    previewImagePath: pulled.previewHash != null
                        ? pathMap[pulled.previewHash!]
                        : null,
                    resolveImagePath: (h) => pathMap[h],
                  ),
                );
                continue;
              }
              final repaired = repairById[local.id];
              if (repaired != null) {
                final previewPath = repaired.previewHash != null
                    ? (pathMap[repaired.previewHash!] ?? local.previewImagePath)
                    : local.previewImagePath;
                final hydrated = repaired.toLocalEntry(
                  previewImagePath: previewPath,
                  resolveImagePath: (h) => pathMap[h],
                );
                merged.add(
                  local.copyWith(
                    series: hydrated.series.isNotEmpty
                        ? hydrated.series
                        : local.series,
                    previewImagePath: previewPath,
                    characterPrompts: hydrated.characterPrompts.isNotEmpty
                        ? hydrated.characterPrompts
                        : local.characterPrompts,
                    linkedEntryIds: hydrated.linkedEntryIds.isNotEmpty
                        ? hydrated.linkedEntryIds
                        : local.linkedEntryIds,
                    preciseReferences: hydrated.preciseReferences.isNotEmpty
                        ? hydrated.preciseReferences
                        : local.preciseReferences,
                    vibeReferences: hydrated.vibeReferences.isNotEmpty
                        ? hydrated.vibeReferences
                        : local.vibeReferences,
                  ),
                );
                continue;
              }
              merged.add(local);
            }

            final newFromRemote = pulledActive
                .where((r) => !existingIds.contains(r.id))
                .toList()
              ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
            final prepended = [
              for (final r in newFromRemote)
                r.toLocalEntry(
                  previewImagePath: r.previewHash != null
                      ? pathMap[r.previewHash!]
                      : null,
                  resolveImagePath: (h) => pathMap[h],
                ),
            ];
            final finalEntries = [...prepended, ...merged];
            final finalPathHashes = await _collectLocalPathHashes(
              finalEntries.expand((e) => e.managedImagePaths).toSet(),
              hashCache,
            );
            final recomputed = <String, String>{};
            for (final e in finalEntries) {
              final wasSkipped = pl.items.any(
                (i) =>
                    i.entryId == e.id &&
                    resolveFor(i.diffItem) == CloudSyncResolution.skip,
              );
              if (wasSkipped && pl.prevDigests.containsKey(e.id)) {
                recomputed[e.id] = pl.prevDigests[e.id]!;
                continue;
              }
              recomputed[e.id] = CloudSyncCodecs.stableJsonDigest(
                RemotePromptEntryRecord.fromLocalEntry(
                  e,
                  previewHash: e.previewImagePath != null
                      ? finalPathHashes[e.previewImagePath!.trim()]?.hash
                      : null,
                  previewExt: e.previewImagePath != null
                      ? finalPathHashes[e.previewImagePath!.trim()]?.ext
                      : null,
                  pathHashes: finalPathHashes,
                ).toJson(),
              );
            }
            nextDigests[scopeId] = recomputed;
            await _library.applySyncOutcome(
              entries: finalEntries,
              syncState: PromptLibrarySyncState(
                lastSyncAt: nowUtc,
                lastRevision: nextRevisions[scopeId] ?? pl.remoteRev,
                tombstones: nextPromptTombs,
                previewHashCache: _pruneHashCache(hashCache, finalEntries),
              ),
            );
          });
        } else if (toPush.isNotEmpty) {
          nextDigests[scopeId] = updatedDigests;
        }
      }

      // -------------------- B. 应用待整理区 (prompt_inbox) --------------------
      if (ctx.promptInbox != null) {
        final ib = ctx.promptInbox!;
        final scopeId = CloudSyncScope.promptInbox.id;
        final resolved = _resolveDocScope(
          scope: ib,
          mode: mode,
          nowUtc: nowUtc,
          resolveFor: resolveFor,
          recordedItems: recordedItems,
          onSkippedConflict: () => skippedConflicts++,
        );
        if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = resolved.toPush;
          await _collectFileBlobsForHashes(
            resolved.toPush.expand((d) => d.blobHashes),
            ib.localPathHashes,
            pendingUploadBlobs,
          );
        }
        for (final doc in resolved.pulledActive) {
          final h = doc.payload['imageHash'] as String?;
          if (h != null &&
              h.length == 64 &&
              !ib.hashToLocalPath.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(
              h,
              () => (doc.payload['imageExt'] as String?) ?? 'png',
            );
          }
        }
        if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ib.remoteRev;
        nextTombstones[scopeId] = resolved.nextTombstones;
        scopeSummaries[CloudSyncScope.promptInbox] = CloudSyncScopeSummary(
          scope: CloudSyncScope.promptInbox,
          pushed: resolved.pushedActiveCount,
          pulled: resolved.pulledActive.length,
          deletedLocal: resolved.deletedLocalKeys.length,
          deletedRemote: resolved.deletedRemoteCount,
          revision: resolved.hadSkippedRemote ? (ib.prevCursor ?? 0) : ib.remoteRev,
          unchanged: resolved.isNoop,
        );
        if (resolved.pulledActive.isNotEmpty ||
            resolved.deletedLocalKeys.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          inboxChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final pathMap = Map<String, String>.from(ib.hashToLocalPath);
            for (final doc in resolved.pulledActive) {
              final h = doc.payload['imageHash'] as String?;
              if (h == null || h.length != 64 || pathMap.containsKey(h)) {
                continue;
              }
              final bytes = downloadedMap[h];
              if (bytes == null || bytes.isEmpty) continue;
              final ext = _detectExt(bytes, neededDownloadBlobs[h]);
              final saved = await _library.savePreviewImageBytes(
                bytes,
                extension: ext,
                prefix: 'inbox',
              );
              if (saved != null) pathMap[h] = saved;
            }
            final pulledMap = {
              for (final d in resolved.pulledActive) d.docKey: d,
            };
            final finalItems = <PromptInboxItem>[];
            final seenIds = <String>{};
            for (final local in ib.localInbox) {
              if (resolved.deletedLocalKeys.contains(local.id)) continue;
              seenIds.add(local.id);
              final pulled = pulledMap[local.id];
              if (pulled != null) {
                final h = pulled.payload['imageHash'] as String?;
                finalItems.add(
                  CloudSyncCodecs.decodeInboxItem(
                    pulled.payload,
                    resolvedImagePath: h != null ? pathMap[h] : null,
                  ),
                );
              } else {
                finalItems.add(local);
              }
            }
            for (final d in resolved.pulledActive) {
              if (!seenIds.add(d.docKey)) continue;
              final h = d.payload['imageHash'] as String?;
              finalItems.insert(
                0,
                CloudSyncCodecs.decodeInboxItem(
                  d.payload,
                  resolvedImagePath: h != null ? pathMap[h] : null,
                ),
              );
            }
            await _library.applyInboxSyncOutcome(finalItems);
            nextDigests[scopeId] = resolved.nextDigests;
          });
        } else if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = resolved.nextDigests;
        }
      }

      // -------------------- C. 应用通用偏好 (preferences) --------------------
      if (ctx.preferences != null) {
        final pref = ctx.preferences!;
        final scopeId = CloudSyncScope.preferences.id;
        var pushed = 0;
        var pulled = 0;
        var hadSkippedRemote = false;

        if (pref.item != null) {
          final res = resolveFor(pref.item!.diffItem);
          recordedItems.add(pref.item!.diffItem.copyWith(appliedResolution: res));
          if (res == CloudSyncResolution.skip) {
            if (pref.item!.diffItem.isConflict) skippedConflicts++;
            if (pref.remoteDoc != null) hadSkippedRemote = true;
          } else if (res == CloudSyncResolution.keepLocal) {
            final pushTs = _ensurePushTimestampBeatsRemote(
              nowUtc,
              pref.remoteDoc?.updatedAt,
            );
            pendingPushDocs[scopeId] = [
              CloudSyncDocumentRecord(
                docKey: 'main',
                payload: pref.localPayload,
                blobHashes: pref.wmHash != null ? [pref.wmHash!] : const [],
                updatedAt: pushTs,
              ),
            ];
            if (pref.wmBlob != null) {
              pendingUploadBlobs[pref.wmBlob!.hash] = pref.wmBlob!;
            }
            nextDigests[scopeId] = {'main': pref.localDigest};
            nextUpdatedAt['$scopeId:main'] = pushTs.toIso8601String();
            pushed = 1;
          } else if (res == CloudSyncResolution.keepRemote &&
              pref.remoteDoc != null &&
              !pref.remoteDoc!.isDeleted) {
            final remoteDoc = pref.remoteDoc!;
            final remoteWmHash = remoteDoc.payload['watermarkConfig'] is Map
                ? (remoteDoc.payload['watermarkConfig']['imageHash'] as String?)
                : null;
            final remoteWmExt = remoteDoc.payload['watermarkConfig'] is Map
                ? (remoteDoc.payload['watermarkConfig']['imageExt'] as String?)
                : null;
            if (remoteWmHash != null &&
                remoteWmHash.length == 64 &&
                remoteWmHash != pref.wmHash) {
              neededDownloadBlobs.putIfAbsent(
                remoteWmHash,
                () => remoteWmExt ?? 'png',
              );
            }
            configChanged = true;
            pulled = 1;
            postDownloadApplies.add((downloadedMap) async {
              String? savedWmPath;
              Uint8List? savedWmBytes;
              if (remoteWmHash != null && remoteWmHash.length == 64) {
                if (remoteWmHash == pref.wmHash && pref.wmPath != null) {
                  savedWmPath = pref.wmPath;
                  savedWmBytes = pref.wmBlob?.bytes;
                } else {
                  final bytes = downloadedMap[remoteWmHash];
                  if (bytes != null && bytes.isNotEmpty) {
                    final ext = _detectExt(bytes, remoteWmExt);
                    savedWmPath = await _saveSyncedBlobFile(
                      'watermark',
                      remoteWmHash,
                      ext,
                      bytes,
                    );
                    savedWmBytes = bytes;
                  }
                }
              }
              workingConfig = CloudSyncCodecs.applySyncedPreferences(
                workingConfig,
                remoteDoc.payload,
                resolvedWatermarkImagePath: savedWmPath,
                resolvedWatermarkImageBytes: savedWmBytes,
              );
              nextDigests[scopeId] = {
                'main': CloudSyncCodecs.stableJsonDigest(remoteDoc.payload),
              };
              nextUpdatedAt['$scopeId:main'] = remoteDoc.updatedAt
                  .toIso8601String();
            });
          }
        }
        if (!hadSkippedRemote) nextRevisions[scopeId] = pref.remoteRev;
        scopeSummaries[CloudSyncScope.preferences] = CloudSyncScopeSummary(
          scope: CloudSyncScope.preferences,
          pushed: pushed,
          pulled: pulled,
          revision: hadSkippedRemote ? (pref.prevCursor ?? 0) : pref.remoteRev,
          unchanged: pushed == 0 && pulled == 0,
        );
      }

      // -------------------- D. 应用 Agent 预设 / 工具 / 技能包 (agent_bundle) --------------------
      if (ctx.agentBundle != null) {
        final ab = ctx.agentBundle!;
        final scopeId = CloudSyncScope.agentBundle.id;
        final skillPkgSvc = adapter.skillPackageService;
        final resolved = _resolveDocScope(
          scope: ab,
          mode: mode,
          nowUtc: nowUtc,
          resolveFor: resolveFor,
          recordedItems: recordedItems,
          onSkippedConflict: () => skippedConflicts++,
        );

        if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = resolved.toPush;
          for (final d in resolved.toPush) {
            nextUpdatedAt['$scopeId:${d.docKey}'] = d.updatedAt
                .toIso8601String();
            for (final h in d.blobHashes) {
              final blob = ab.localBlobs[h];
              if (blob != null) pendingUploadBlobs[h] = blob;
            }
          }
        }
        for (final doc in resolved.pulledActive) {
          if (!doc.docKey.startsWith('skill:')) continue;
          for (final h in doc.blobHashes) {
            if (!ab.localBlobs.containsKey(h)) {
              neededDownloadBlobs.putIfAbsent(h, () => 'bin');
            }
          }
        }

        if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ab.remoteRev;
        nextTombstones[scopeId] = resolved.nextTombstones;
        scopeSummaries[CloudSyncScope.agentBundle] = CloudSyncScopeSummary(
          scope: CloudSyncScope.agentBundle,
          pushed: resolved.pushedActiveCount,
          pulled: resolved.pulledActive.length,
          deletedLocal: resolved.deletedLocalKeys.length,
          deletedRemote: resolved.deletedRemoteCount,
          revision: resolved.hadSkippedRemote ? (ab.prevCursor ?? 0) : ab.remoteRev,
          unchanged: resolved.isNoop,
        );

        if (resolved.pulledActive.isNotEmpty ||
            resolved.deletedLocalKeys.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          configChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final customPresetsMap = <String, AgentPreset>{
              for (final pItem in workingConfig.presets)
                if (!pItem.isBuiltin &&
                    !resolved.deletedLocalKeys.contains('preset:${pItem.id}'))
                  pItem.id: pItem,
            };
            final customToolsMap = <String, CustomAgentTool>{
              for (final tItem in workingConfig.customTools)
                if (!resolved.deletedLocalKeys.contains('tool:${tItem.name}'))
                  tItem.name: tItem,
            };
            final customSkillsMap = <String, Skill>{
              for (final sItem in workingConfig.customSkills)
                if (!sItem.isBuiltin &&
                    !resolved.deletedLocalKeys.contains('skill:${sItem.id}'))
                  sItem.id: sItem,
            };

            for (final doc in resolved.pulledActive) {
              nextUpdatedAt['$scopeId:${doc.docKey}'] = doc.updatedAt
                  .toIso8601String();
              if (doc.docKey.startsWith('preset:')) {
                try {
                  final parsed = AgentPreset.fromJson(
                    doc.payload,
                  ).copyWith(isBuiltin: false);
                  customPresetsMap[parsed.id] = parsed;
                } catch (_) {}
              } else if (doc.docKey.startsWith('tool:')) {
                try {
                  final parsed = CloudSyncCodecs.decodeCustomToolDoc(
                    doc.payload,
                  );
                  customToolsMap[parsed.name] = parsed;
                } catch (_) {}
              } else if (doc.docKey.startsWith('skill:')) {
                try {
                  final decoded = CloudSyncCodecs.decodeCustomSkillDoc(
                    doc.payload,
                  );
                  var skill = decoded.skill;
                  if (skillPkgSvc != null &&
                      decoded.resourceBlobHashes.isNotEmpty) {
                    final files = <String, Uint8List>{
                      'SKILL.md': Uint8List.fromList(
                        utf8.encode(skill.toSkillMd()),
                      ),
                    };
                    for (final e in decoded.resourceBlobHashes.entries) {
                      final bytes =
                          downloadedMap[e.value] ?? ab.localBlobs[e.value]?.bytes;
                      if (bytes != null) {
                        files[e.key] = bytes;
                      }
                    }
                    final prevSkill = customSkillsMap[skill.id];
                    final installed = await skillPkgSvc.install(
                      SkillPackage(skill: skill, files: files),
                      skill,
                    );
                    if (prevSkill?.packageId != null &&
                        prevSkill!.packageId != installed.packageId) {
                      try {
                        await skillPkgSvc.deletePackage(prevSkill);
                      } catch (_) {}
                    }
                    skill = installed;
                  }
                  customSkillsMap[skill.id] = skill;
                } catch (_) {}
              }
            }

            final mergedPresets = CloudSyncCodecs.mergeCustomPresets(
              currentPresets: workingConfig.presets,
              incomingCustomPresets: customPresetsMap.values.toList(
                growable: false,
              ),
            );
            final activePresetValid = mergedPresets.any(
              (p) => p.id == workingConfig.activePresetId,
            );
            workingConfig = workingConfig.copyWith(
              presets: mergedPresets,
              activePresetId: activePresetValid
                  ? workingConfig.activePresetId
                  : mergedPresets.first.id,
              customTools: customToolsMap.values.toList(growable: false),
              customSkills: customSkillsMap.values.toList(growable: false),
            );
            nextDigests[scopeId] = resolved.nextDigests;
          });
        } else if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = resolved.nextDigests;
        }
      }

      // -------------------- E. 应用账单账本 (usage_ledger) --------------------
      if (ctx.usageLedger != null && adapter.usageLedger != null) {
        final ul = ctx.usageLedger!;
        final scopeId = CloudSyncScope.usageLedger.id;
        final ledger = adapter.usageLedger!;
        final inlineToMerge = <String, Map<String, dynamic>>{};
        final remoteBlobDocs = <String, CloudSyncDocumentRecord>{};
        final monthsToPush = <String>{};
        var hadSkippedRemote = false;

        for (final mItem in ul.items) {
          final res = resolveFor(mItem.diffItem);
          recordedItems.add(mItem.diffItem.copyWith(appliedResolution: res));
          if (res == CloudSyncResolution.skip) {
            if (mItem.remoteInlineBucket != null || mItem.remoteBlobDoc != null) {
              hadSkippedRemote = true;
            }
            continue;
          }
          if (res == CloudSyncResolution.keepRemote ||
              mode == PromptLibrarySyncMode.merge) {
            if (mItem.remoteInlineBucket != null) {
              inlineToMerge[mItem.month] = mItem.remoteInlineBucket!;
            }
            if (mItem.remoteBlobDoc != null) {
              remoteBlobDocs[mItem.month] = mItem.remoteBlobDoc!;
              final h =
                  mItem.remoteBlobDoc!.payload['archiveBlobHash'] as String?;
              if (h != null && h.length == 64) {
                neededDownloadBlobs.putIfAbsent(h, () => 'gz');
              }
            }
          }
          if (res == CloudSyncResolution.keepLocal ||
              (mode == PromptLibrarySyncMode.merge &&
                  mItem.needsPushAfterMerge)) {
            monthsToPush.add(mItem.month);
          }
        }

        var pulledRecords = 0;
        if (inlineToMerge.isNotEmpty ||
            (mode == PromptLibrarySyncMode.forcePull &&
                remoteBlobDocs.isEmpty)) {
          pulledRecords = await ledger.mergeMonthlyBuckets(
            inlineToMerge,
            replaceAll: mode == PromptLibrarySyncMode.forcePull,
          );
          if (pulledRecords > 0 || mode == PromptLibrarySyncMode.forcePull) {
            ledgerChanged = true;
          }
        }

        final mergedBuckets = mode == PromptLibrarySyncMode.forcePush
            ? ul.localBuckets
            : ledger.exportMonthlyBuckets();
        final toPushMonths = <CloudSyncDocumentRecord>[];
        final nextMonthDigests = Map<String, String>.from(ul.prevDigests);

        for (final entry in mergedBuckets.entries) {
          final key = 'month:${entry.key}';
          final digest = CloudSyncCodecs.stableJsonDigest(entry.value);
          final wasSkipped = ul.items.any(
            (i) =>
                i.month == entry.key &&
                resolveFor(i.diffItem) == CloudSyncResolution.skip,
          );
          if (!wasSkipped) nextMonthDigests[key] = digest;
          if (mode == PromptLibrarySyncMode.forcePull) continue;
          if (mode == PromptLibrarySyncMode.forcePush ||
              monthsToPush.contains(entry.key)) {
            final rawLen = utf8.encode(jsonEncode(entry.value)).length;
            if (rawLen <= _inlineLedgerLimitBytes) {
              toPushMonths.add(
                CloudSyncDocumentRecord(
                  docKey: key,
                  payload: entry.value,
                  updatedAt: nowUtc,
                ),
              );
            } else {
              final gzBytes = CloudSyncCodecs.gzipJson(entry.value);
              if (gzBytes.length > _maxBlobBytes) {
                warnings.add('账单月份 ${entry.key} 压缩后超过 8 MiB，已跳过云同步');
                continue;
              }
              final gzHash = CloudSyncCodecs.sha256Bytes(gzBytes);
              pendingUploadBlobs[gzHash] = CloudPendingBlob(
                hash: gzHash,
                bytes: gzBytes,
                ext: 'gz',
                mimeType: 'application/gzip',
              );
              toPushMonths.add(
                CloudSyncDocumentRecord(
                  docKey: key,
                  payload: {
                    'month': entry.key,
                    'inline': false,
                    'archiveBlobHash': gzHash,
                    'contentDigest': digest,
                  },
                  blobHashes: [gzHash],
                  updatedAt: nowUtc,
                ),
              );
            }
          }
        }
        if (toPushMonths.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = toPushMonths;
        }

        if (remoteBlobDocs.isNotEmpty) {
          ledgerChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final unpackedBuckets = <String, Map<String, dynamic>>{};
            for (final entry in remoteBlobDocs.entries) {
              final archHash =
                  entry.value.payload['archiveBlobHash'] as String?;
              final gzBytes = archHash != null ? downloadedMap[archHash] : null;
              if (gzBytes == null) continue;
              final unpacked = CloudSyncCodecs.gunzipJson(gzBytes);
              if (unpacked != null) {
                unpackedBuckets[entry.key] = unpacked;
              }
            }
            if (unpackedBuckets.isNotEmpty ||
                mode == PromptLibrarySyncMode.forcePull) {
              await ledger.mergeMonthlyBuckets(
                {...inlineToMerge, ...unpackedBuckets},
                replaceAll: mode == PromptLibrarySyncMode.forcePull,
              );
              final finalBuckets = ledger.exportMonthlyBuckets();
              nextDigests[scopeId] = {
                for (final e in finalBuckets.entries)
                  'month:${e.key}': CloudSyncCodecs.stableJsonDigest(e.value),
              };
            }
          });
        }

        if (!hadSkippedRemote) nextRevisions[scopeId] = ul.remoteRev;
        nextDigests[scopeId] = nextMonthDigests;
        final pulledMonthsCount =
            (pulledRecords > 0 ? inlineToMerge.length : 0) +
            remoteBlobDocs.length;
        scopeSummaries[CloudSyncScope.usageLedger] = CloudSyncScopeSummary(
          scope: CloudSyncScope.usageLedger,
          pushed: toPushMonths.length,
          pulled: pulledMonthsCount,
          revision: hadSkippedRemote ? (ul.prevCursor ?? 0) : ul.remoteRev,
          unchanged: toPushMonths.isEmpty && pulledMonthsCount == 0,
        );
      }

      // -------------------- F. 应用供应商/MCP/语义搜索 + E2EE 逐槽位密钥 (provider_profiles) --------------------
      if (ctx.providerProfiles != null) {
        final pp = ctx.providerProfiles!;
        final scopeId = CloudSyncScope.providerProfiles.id;
        final docsToPush = <CloudSyncDocumentRecord>[];
        final pulledProviders = <String, Map<String, dynamic>>{};
        final deletedProviderIds = <String>{};
        final pulledHttpMcp = <String, Map<String, dynamic>>{};
        final deletedMcpIds = <String>{};
        Map<String, dynamic>? pulledSemantic;
        Map<String, dynamic>? pulledSelection;

        var pushedCount = 0;
        var pulledCount = 0;
        var deletedLocalCount = 0;
        var deletedRemoteCount = 0;
        var hadSkippedRemote = false;

        final nextScopeDigests = Map<String, String>.from(pp.prevDigests)
          ..remove(CloudSyncCodecs.legacyProfilesDocKey);
        final nextScopeTombs = Map<String, DateTime>.from(pp.baseTombstones)
          ..addAll(pp.passiveRemoteTombstones);

        // 对未变更项保持最新摘要基线（避免新迁移设备重复推送）
        if (mode != PromptLibrarySyncMode.forcePull) {
          for (final entry in pp.currentDigests.entries) {
            final hasPendingDiff = pp.profileItems.any(
              (i) => i.docKey == entry.key,
            );
            if (!hasPendingDiff) {
              nextScopeDigests[entry.key] = entry.value;
            }
          }
        }

        // 1) 逐项应用供应商/MCP/语义搜索/激活选择
        for (final item in pp.profileItems) {
          final res = resolveFor(item.diffItem);
          recordedItems.add(item.diffItem.copyWith(appliedResolution: res));
          if (res == CloudSyncResolution.skip) {
            if (item.diffItem.isConflict) skippedConflicts++;
            if (item.remoteDoc != null) hadSkippedRemote = true;
            continue;
          }
          if (res == CloudSyncResolution.keepLocal) {
            if (item.localDoc != null) {
              final pushTs = _ensurePushTimestampBeatsRemote(
                nowUtc,
                item.remoteDoc?.effectiveTimestamp,
              );
              docsToPush.add(
                CloudSyncDocumentRecord(
                  docKey: item.docKey,
                  payload: item.localDoc!.payload,
                  updatedAt: pushTs,
                ),
              );
              pushedCount++;
              nextScopeTombs.remove(item.docKey);
              if (item.localDigest != null) {
                nextScopeDigests[item.docKey] = item.localDigest!;
              }
              nextUpdatedAt['$scopeId:${item.docKey}'] = pushTs
                  .toIso8601String();
            } else {
              final delTs = _ensurePushTimestampBeatsRemote(
                item.localTombstone ?? nowUtc,
                item.remoteDoc?.effectiveTimestamp,
              );
              docsToPush.add(
                CloudSyncDocumentRecord.tombstone(
                  docKey: item.docKey,
                  deletedAt: delTs,
                ),
              );
              deletedRemoteCount++;
              nextScopeTombs[item.docKey] = delTs;
              nextScopeDigests.remove(item.docKey);
            }
          } else {
            // keepRemote
            final remote = item.remoteDoc;
            if (remote != null && !remote.isDeleted) {
              pulledCount++;
              nextScopeTombs.remove(item.docKey);
              nextScopeDigests[item.docKey] = CloudSyncCodecs.stableJsonDigest(
                remote.payload,
              );
              nextUpdatedAt['$scopeId:${item.docKey}'] = remote.updatedAt
                  .toIso8601String();
              if (item.docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
                pulledProviders[item.docKey.substring(
                  CloudSyncCodecs.llmProviderDocPrefix.length,
                )] = remote.payload;
              } else if (item.docKey.startsWith(
                CloudSyncCodecs.mcpHttpDocPrefix,
              )) {
                pulledHttpMcp[item.docKey.substring(
                  CloudSyncCodecs.mcpHttpDocPrefix.length,
                )] = remote.payload;
              } else if (item.docKey == CloudSyncCodecs.semanticSearchDocKey) {
                pulledSemantic = remote.payload;
              } else if (item.docKey ==
                  CloudSyncCodecs.providerSelectionDocKey) {
                pulledSelection = remote.payload;
              }
            } else {
              deletedLocalCount++;
              if (remote?.deletedAt != null) {
                nextScopeTombs[item.docKey] = remote!.deletedAt!;
              }
              nextScopeDigests.remove(item.docKey);
              if (item.docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
                deletedProviderIds.add(
                  item.docKey.substring(
                    CloudSyncCodecs.llmProviderDocPrefix.length,
                  ),
                );
              } else if (item.docKey.startsWith(
                CloudSyncCodecs.mcpHttpDocPrefix,
              )) {
                deletedMcpIds.add(
                  item.docKey.substring(
                    CloudSyncCodecs.mcpHttpDocPrefix.length,
                  ),
                );
              }
            }
          }
        }

        // 若是 forcePush 且存在未改动的本地细粒度文档，同样全部纳入推送
        if (mode == PromptLibrarySyncMode.forcePush) {
          final pushedKeys = {for (final d in docsToPush) d.docKey};
          for (final entry in pp.localDocs.entries) {
            if (pushedKeys.contains(entry.key)) continue;
            docsToPush.add(
              CloudSyncDocumentRecord(
                docKey: entry.key,
                payload: entry.value.payload,
                updatedAt: nowUtc,
              ),
            );
            nextScopeDigests[entry.key] = pp.currentDigests[entry.key]!;
            pushedCount++;
          }
        }

        // 2) E2EE 逐槽位密钥双向合并与冲突裁决（绝不因空远端值擦除本地密钥）
        final finalLocalSlots = Map<String, String>.from(pp.localSecretSlots);
        final mergedRemoteSlots = Map<String, String>.from(pp.remoteSecretSlots);
        var localSecretsChanged = false;
        var remoteSecretsChanged = false;

        if (pp.e2eeEnabled) {
          for (final sItem in pp.secretItems) {
            final res = resolveFor(sItem.diffItem);
            recordedItems.add(sItem.diffItem.copyWith(appliedResolution: res));
            if (res == CloudSyncResolution.skip) {
              if (sItem.diffItem.isConflict) skippedConflicts++;
              if (sItem.remoteValue != null) hadSkippedRemote = true;
              continue;
            }
            if (res == CloudSyncResolution.keepLocal) {
              if (sItem.localValue != null && sItem.localValue!.isNotEmpty) {
                mergedRemoteSlots[sItem.slotKey] = sItem.localValue!;
                nextScopeDigests['secret_slot:${sItem.slotKey}'] =
                    CloudSyncCodecs.stableJsonDigest(sItem.localValue);
              } else {
                mergedRemoteSlots.remove(sItem.slotKey);
                nextScopeDigests.remove('secret_slot:${sItem.slotKey}');
              }
              remoteSecretsChanged = true;
              pushedCount++;
            } else {
              // keepRemote
              if (sItem.remoteValue != null && sItem.remoteValue!.isNotEmpty) {
                finalLocalSlots[sItem.slotKey] = sItem.remoteValue!;
                nextScopeDigests['secret_slot:${sItem.slotKey}'] =
                    CloudSyncCodecs.stableJsonDigest(sItem.remoteValue);
                localSecretsChanged = true;
                pulledCount++;
              } else {
                finalLocalSlots.remove(sItem.slotKey);
                nextScopeDigests.remove('secret_slot:${sItem.slotKey}');
                localSecretsChanged = true;
                deletedLocalCount++;
              }
            }
          }

          // 将未发生变化的共同密钥也写入摘要基线
          for (final entry in finalLocalSlots.entries) {
            final hasItem = pp.secretItems.any((i) => i.slotKey == entry.key);
            if (!hasItem && pp.remoteSecretSlots[entry.key] == entry.value) {
              nextScopeDigests['secret_slot:${entry.key}'] =
                  CloudSyncCodecs.stableJsonDigest(entry.value);
            }
          }

          if (remoteSecretsChanged ||
              (mode == PromptLibrarySyncMode.forcePush &&
                  finalLocalSlots.isNotEmpty)) {
            final bundleToPush = CloudSyncCodecs.buildSecretsBundleFromSlots(
              mode == PromptLibrarySyncMode.forcePush
                  ? finalLocalSlots
                  : mergedRemoteSlots,
            );
            final encrypted = CloudSyncCrypto.encryptJson(
              bundleToPush,
              passphrase: config.e2eePassphrase,
            );
            final pushTs = _ensurePushTimestampBeatsRemote(
              nowUtc,
              pp.remoteSecretsDoc?.updatedAt,
            );
            docsToPush.add(
              CloudSyncDocumentRecord(
                docKey: CloudSyncCodecs.secretsE2eeDocKey,
                payload: encrypted,
                updatedAt: pushTs,
              ),
            );
            nextScopeDigests[CloudSyncCodecs.secretsE2eeDocKey] =
                CloudSyncCodecs.stableJsonDigest(bundleToPush);
            nextUpdatedAt['$scopeId:${CloudSyncCodecs.secretsE2eeDocKey}'] =
                pushTs.toIso8601String();
          }
        }

        final needsProfileLocalApply =
            pulledProviders.isNotEmpty ||
            deletedProviderIds.isNotEmpty ||
            pulledHttpMcp.isNotEmpty ||
            deletedMcpIds.isNotEmpty ||
            pulledSemantic != null ||
            pulledSelection != null ||
            localSecretsChanged;

        if (needsProfileLocalApply) {
          configChanged = true;
          postDownloadApplies.add((_) async {
            if (pulledProviders.isNotEmpty ||
                deletedProviderIds.isNotEmpty ||
                pulledHttpMcp.isNotEmpty ||
                deletedMcpIds.isNotEmpty ||
                pulledSemantic != null ||
                pulledSelection != null) {
              workingConfig = CloudSyncCodecs.applyGranularProviderProfiles(
                workingConfig,
                pulledProviders: pulledProviders,
                deletedProviderIds: deletedProviderIds,
                pulledHttpMcp: pulledHttpMcp,
                deletedMcpIds: deletedMcpIds,
                pulledSemanticSearch: pulledSemantic,
                pulledSelection: pulledSelection,
                replaceAll: mode == PromptLibrarySyncMode.forcePull,
              );
            }
            if (localSecretsChanged) {
              workingConfig = CloudSyncCodecs.applySecretsBundle(
                workingConfig,
                CloudSyncCodecs.buildSecretsBundleFromSlots(finalLocalSlots),
              );
            }
          });
        }

        if (docsToPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = docsToPush;
        }
        if (!hadSkippedRemote) nextRevisions[scopeId] = pp.remoteRev;
        nextTombstones[scopeId] = nextScopeTombs;
        nextDigests[scopeId] = nextScopeDigests;
        scopeSummaries[CloudSyncScope.providerProfiles] = CloudSyncScopeSummary(
          scope: CloudSyncScope.providerProfiles,
          pushed: pushedCount,
          pulled: pulledCount,
          deletedLocal: deletedLocalCount,
          deletedRemote: deletedRemoteCount,
          revision: hadSkippedRemote ? (pp.prevCursor ?? 0) : pp.remoteRev,
          unchanged:
              pushedCount == 0 &&
              pulledCount == 0 &&
              deletedLocalCount == 0 &&
              deletedRemoteCount == 0,
        );
      }

      // -------------------- G. 应用会话历史 (sessions) --------------------
      if (ctx.sessions != null && adapter.sessionLog != null) {
        final ss = ctx.sessions!;
        final scopeId = CloudSyncScope.sessions.id;
        final sessionLog = adapter.sessionLog!;
        final resolved = _resolveDocScope(
          scope: ss,
          mode: mode,
          nowUtc: nowUtc,
          resolveFor: resolveFor,
          recordedItems: recordedItems,
          onSkippedConflict: () => skippedConflicts++,
        );

        if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = resolved.toPush;
          for (final d in resolved.toPush) {
            for (final h in d.blobHashes) {
              final blob = ss.localBlobs[h];
              if (blob != null) pendingUploadBlobs[h] = blob;
            }
          }
        }
        for (final doc in resolved.pulledActive) {
          for (final h in doc.blobHashes) {
            if (!ss.localBlobs.containsKey(h)) {
              neededDownloadBlobs.putIfAbsent(h, () => 'bin');
            }
          }
        }

        if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ss.remoteRev;
        nextTombstones[scopeId] = resolved.nextTombstones;
        scopeSummaries[CloudSyncScope.sessions] = CloudSyncScopeSummary(
          scope: CloudSyncScope.sessions,
          pushed: resolved.pushedActiveCount,
          pulled: resolved.pulledActive.length,
          deletedLocal: resolved.deletedLocalKeys.length,
          deletedRemote: resolved.deletedRemoteCount,
          revision: resolved.hadSkippedRemote ? (ss.prevCursor ?? 0) : ss.remoteRev,
          unchanged: resolved.isNoop,
        );

        if (resolved.pulledActive.isNotEmpty ||
            resolved.deletedLocalKeys.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          sessionsChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            for (final delKey in resolved.deletedLocalKeys) {
              await sessionLog.deleteSession(
                delKey.replaceFirst('session:', ''),
              );
            }
            final allBlobs = <String, Uint8List>{
              for (final e in ss.localBlobs.entries) e.key: e.value.bytes,
              ...downloadedMap,
            };
            for (final doc in resolved.pulledActive) {
              final sessionId =
                  (doc.payload['sessionId'] as String?)?.trim() ??
                  doc.docKey.replaceFirst('session:', '');
              if (sessionId.isEmpty) continue;
              String? fileName = doc.payload['fileName'] as String?;
              String? jsonl;
              String? ctxJson;
              if (doc.payload['inline'] == true) {
                jsonl = doc.payload['jsonl'] as String?;
                ctxJson = doc.payload['contextJson'] as String?;
              } else {
                final archHash = doc.payload['archiveBlobHash'] as String?;
                final gzBytes = archHash != null ? allBlobs[archHash] : null;
                if (gzBytes != null) {
                  final unpacked = CloudSyncCodecs.gunzipJson(gzBytes);
                  if (unpacked != null) {
                    fileName ??= unpacked['fileName'] as String?;
                    jsonl = unpacked['jsonl'] as String?;
                    ctxJson = unpacked['contextJson'] as String?;
                  }
                }
              }
              if (jsonl == null) continue;
              final restored = CloudSyncCodecs.restoreSessionImages(
                jsonl,
                allBlobs,
              );
              await sessionLog.importSessionFiles(
                sessionId: sessionId,
                fileName: fileName ?? '$sessionId.jsonl',
                jsonlContent: restored,
                contextJsonContent: ctxJson,
              );
            }
            nextDigests[scopeId] = resolved.nextDigests;
          });
        } else if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = resolved.nextDigests;
        }
      }

      // -------------------- H. 应用向量缓存 (library_vectors) --------------------
      if (ctx.libraryVectors != null && adapter.vectorService != null) {
        final lv = ctx.libraryVectors!;
        final scopeId = CloudSyncScope.libraryVectors.id;
        final vectorSvc = adapter.vectorService!;
        final resolved = _resolveDocScope(
          scope: lv,
          mode: mode,
          nowUtc: nowUtc,
          resolveFor: resolveFor,
          recordedItems: recordedItems,
          onSkippedConflict: () => skippedConflicts++,
        );

        if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = resolved.toPush;
          for (final d in resolved.toPush) {
            for (final h in d.blobHashes) {
              final blob = lv.localBlobs[h];
              if (blob != null) pendingUploadBlobs[h] = blob;
            }
          }
        }
        for (final doc in resolved.pulledActive) {
          final h = doc.payload['blobHash'] as String?;
          if (h != null && h.length == 64 && !lv.localBlobs.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(h, () => 'gz');
          }
        }

        if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = lv.remoteRev;
        nextTombstones[scopeId] = resolved.nextTombstones;
        scopeSummaries[CloudSyncScope.libraryVectors] = CloudSyncScopeSummary(
          scope: CloudSyncScope.libraryVectors,
          pushed: resolved.pushedActiveCount,
          pulled: resolved.pulledActive.length,
          revision: resolved.hadSkippedRemote ? (lv.prevCursor ?? 0) : lv.remoteRev,
          unchanged: resolved.isNoop,
        );

        if (resolved.pulledActive.isNotEmpty) {
          vectorsChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            for (final doc in resolved.pulledActive) {
              final modelKey = doc.payload['modelKey'] as String? ?? '';
              final h = doc.payload['blobHash'] as String?;
              if (modelKey.isEmpty || h == null) continue;
              final gzBytes = downloadedMap[h] ?? lv.localBlobs[h]?.bytes;
              if (gzBytes == null) continue;
              final unpacked = CloudSyncCodecs.gunzipJson(gzBytes);
              final rawRecs = unpacked?['records'];
              if (rawRecs is! List) continue;
              final recs = [
                for (final r in rawRecs)
                  if (r is Map) Map<String, dynamic>.from(r),
              ];
              await vectorSvc.importModelVectors(
                modelKey,
                recs,
                replaceModel: mode == PromptLibrarySyncMode.forcePull,
              );
            }
            nextDigests[scopeId] = resolved.nextDigests;
          });
        } else if (resolved.toPush.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = resolved.nextDigests;
        }
      }

      // -------------------- 2. 全模块统一 Blob 查重 & 增量上传 --------------------
      var uploadedBlobs = 0;
      if (pendingUploadBlobs.isNotEmpty) {
        status('正在校验 ${pendingUploadBlobs.length} 个文件哈希...');
        final missingHashes = await _checkMissingBlobs(
          client,
          config,
          pendingUploadBlobs.keys.toList(growable: false),
        );
        for (var i = 0; i < missingHashes.length; i++) {
          final h = missingHashes[i];
          final blob = pendingUploadBlobs[h];
          if (blob == null) continue;
          status('正在上传文件 (${i + 1}/${missingHashes.length})...');
          await _uploadBlob(client, config, blob);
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
            promptList.length > _pushPromptBatchSize) {
          for (var i = 0; i < promptList.length; i += _pushPromptBatchSize) {
            final end = (i + _pushPromptBatchSize < promptList.length)
                ? i + _pushPromptBatchSize
                : promptList.length;
            final isLast = end == promptList.length;
            final pushedRevs = await _pushV2Batch(
              client,
              config,
              mode: modeStr,
              promptEntries: promptList.sublist(i, end),
              documentsByScope: isLast ? pendingPushDocs : const {},
            );
            // 仅对未跳过远端冲突的作用域推进游标
            for (final e in pushedRevs.entries) {
              if (!_scopeHadSkippedConflict(e.key, recordedItems)) {
                nextRevisions[e.key] = e.value;
              }
            }
          }
        } else {
          final pushedRevs = await _pushV2Batch(
            client,
            config,
            mode: modeStr,
            promptEntries: promptPushRequested ? (promptList ?? const []) : null,
            documentsByScope: pendingPushDocs,
          );
          for (final e in pushedRevs.entries) {
            if (!_scopeHadSkippedConflict(e.key, recordedItems)) {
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
          final bytes = await _downloadBlob(client, config, h);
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
      await _library.saveCloudSyncState(nextState);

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
        await _library.appendCloudSyncHistory(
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
    });
  }

  /// 一步式全域云同步（单飞锁防并发重入，内部组合 previewSync + applySyncPlan）
  Future<CloudSyncResult> sync(
    CloudSyncConfig config, {
    required CloudSyncLocalAdapter adapter,
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    bool isAuto = false,
    CloudSyncConflictPolicy? conflictPolicy,
    void Function(String stage)? onStatus,
  }) {
    final active = _inFlightSync;
    if (active != null) return active;
    final effectivePolicy =
        conflictPolicy ??
        (isAuto
            ? CloudSyncConflictPolicy.skipConflicts
            : CloudSyncConflictPolicy.autoMerge);
    return _inFlightSync = () async {
      final plan = await previewSync(
        config,
        adapter: adapter,
        mode: mode,
        isAuto: isAuto,
        onStatus: onStatus,
      );
      return applySyncPlan(
        plan,
        adapter: adapter,
        conflictPolicy: effectivePolicy,
        onStatus: onStatus,
      );
    }().whenComplete(() => _inFlightSync = null);
  }

  bool _hasLocalSecretSlotChanges(
    AppConfig localConfig,
    Map<String, String> prevDigests,
  ) {
    final currentSlots = CloudSyncCodecs.extractSecretSlots(localConfig);
    final prevSlotKeys = prevDigests.keys
        .where((k) => k.startsWith('secret_slot:'))
        .map((k) => k.substring('secret_slot:'.length))
        .toSet();
    final allKeys = {...currentSlots.keys, ...prevSlotKeys};
    for (final slot in allKeys) {
      final val = currentSlots[slot];
      final curDigest = val != null ? CloudSyncCodecs.stableJsonDigest(val) : null;
      if (prevDigests['secret_slot:$slot'] != curDigest) {
        return true;
      }
    }
    return false;
  }

  bool _scopeHadSkippedConflict(
    String scopeId,
    List<CloudSyncDiffItem> recordedItems,
  ) {
    for (final item in recordedItems) {
      if (item.scope.id == scopeId &&
          item.appliedResolution == CloudSyncResolution.skip &&
          item.remoteSummary != null) {
        return true;
      }
    }
    return false;
  }

  // ------------------------- 各作用域预览构建器 -------------------------

  Future<_PreparedPromptLibraryScope> _preparePromptLibraryScope({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required CloudSyncState state,
  }) async {
    final scopeId = CloudSyncScope.promptLibrary.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final rawEntries = remoteScope['entries'] is List
        ? (remoteScope['entries'] as List)
        : const [];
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

      if (localRec == null && localTomb == null && remote != null && remote.isDeleted) {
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
      final outcome = _classifyThreeWay(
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
  }) async {
    final scopeId = CloudSyncScope.promptInbox.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = _parseDocs(remoteScope['documents']);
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
    required CloudSyncState state,
    required DateTime nowUtc,
  }) async {
    final scopeId = CloudSyncScope.preferences.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = _parseDocs(remoteScope['documents']);
    final remoteDoc = remoteDocs.where((d) => d.docKey == 'main').firstOrNull;

    String? wmHash;
    String? wmExt;
    CloudPendingBlob? wmBlob;
    final wmPath = localConfig.watermarkConfig.imagePath?.trim();
    if (wmPath != null && wmPath.isNotEmpty && File(wmPath).existsSync()) {
      try {
        final bytes = await File(wmPath).readAsBytes();
        if (bytes.isNotEmpty && bytes.length <= _maxBlobBytes) {
          wmHash = CloudSyncCodecs.sha256Bytes(bytes);
          wmExt = _detectExt(bytes, p.extension(wmPath));
          wmBlob = CloudPendingBlob(
            hash: wmHash,
            bytes: bytes,
            ext: wmExt,
            mimeType: _mimeFromExt(wmExt),
          );
        }
      } catch (_) {}
    }

    final localPayload = CloudSyncCodecs.extractSyncablePreferences(
      localConfig,
      watermarkImageHash: wmHash,
      watermarkImageExt: wmExt,
    );
    final localDigest = CloudSyncCodecs.stableJsonDigest(localPayload);
    final prevDigest = (state.pushedDocDigests[scopeId] ?? const {})['main'];
    final localChanged = prevDigest != localDigest;
    final localUpdatedAt = localChanged
        ? nowUtc
        : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:main'] ?? '')
                  ?.toUtc() ??
              state.lastSyncAt ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));
    final remoteDigest = remoteDoc != null && !remoteDoc.isDeleted
        ? CloudSyncCodecs.stableJsonDigest(remoteDoc.payload)
        : null;

    final outcome = _classifyThreeWay(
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
        diffItem: CloudSyncDiffItem(
          id: _diffItemId(CloudSyncScope.preferences, 'main'),
          scope: CloudSyncScope.preferences,
          itemKey: 'main',
          title: '通用偏好、默认参数与主题水印',
          subtitle: '${diffs.length} 项配置差异',
          action: action,
          localSummary: '模型 ${localConfig.defaultModel.id} · 步数 ${localConfig.defaultSteps}',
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
    required SkillPackageService? skillPkgSvc,
    required CloudSyncState state,
    required DateTime nowUtc,
  }) async {
    final scopeId = CloudSyncScope.agentBundle.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = _parseDocs(remoteScope['documents']);
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final localSkillBlobs = <String, CloudPendingBlob>{};

    for (final preset in localConfig.presets) {
      if (preset.isBuiltin) continue;
      final key = 'preset:${preset.id}';
      final payload = preset.toJson();
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: ts,
      );
      currentDigests[key] = digest;
    }

    for (final tool in localConfig.customTools) {
      final key = 'tool:${tool.name}';
      final payload = tool.toJson();
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: ts,
      );
      currentDigests[key] = digest;
    }

    for (final skill in localConfig.customSkills) {
      if (skill.isBuiltin) continue;
      final key = 'skill:${skill.id}';
      final resourceHashes = <String, String>{};
      if (skillPkgSvc != null &&
          skill.packageId != null &&
          skill.resourcePaths.isNotEmpty) {
        for (final relPath in skill.resourcePaths) {
          try {
            final bytes = await skillPkgSvc.readResource(skill, relPath);
            if (bytes.isNotEmpty && bytes.length <= _maxBlobBytes) {
              final h = CloudSyncCodecs.sha256Bytes(bytes);
              resourceHashes[relPath] = h;
              final ext = p
                  .extension(relPath)
                  .replaceAll('.', '')
                  .toLowerCase();
              localSkillBlobs[h] = CloudPendingBlob(
                hash: h,
                bytes: bytes,
                ext: ext.isNotEmpty ? ext : 'bin',
                mimeType: _mimeFromExt(ext),
              );
            }
          } catch (_) {}
        }
      }
      final payload = CloudSyncCodecs.encodeCustomSkillDoc(
        skill,
        resourceBlobHashes: resourceHashes,
      );
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        blobHashes: resourceHashes.values.toSet().toList(growable: false),
        updatedAt: ts,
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
      localBlobs: localSkillBlobs,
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
    final remoteDocs = _parseDocs(remoteScope['documents']);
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

      final localChanged = localDigest != null && prevDigests[key] != localDigest;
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

      final localCount = _ledgerRecordCount(local);
      final remoteCount = rInline != null ? _ledgerRecordCount(rInline) : null;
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
            localSummary: local != null ? '$localCount 条请求记录' : null,
            remoteSummary: hasRemote
                ? (remoteCount != null ? '$remoteCount 条请求记录' : '云端压缩归档')
                : null,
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

  int _ledgerRecordCount(Map<String, dynamic>? bucket) {
    if (bucket == null) return 0;
    final recs = bucket['records'];
    if (recs is Map) return recs.length;
    if (recs is List) return recs.length;
    return bucket.length;
  }

  _PreparedProviderProfilesScope _prepareProviderProfilesScope({
    required CloudSyncConfig config,
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required AppConfig localConfig,
    required CloudSyncState state,
    required DateTime nowUtc,
    required List<String> warnings,
  }) {
    final scopeId = CloudSyncScope.providerProfiles.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = _parseDocs(remoteScope['documents']);
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );

    // 1. 构造本地细粒度文档（供应商 / HTTP MCP / 语义检索 / 选中项）
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final factoryDefaultKeys = <String>{};
    final providerNamesById = <String, String>{};
    final mcpNamesById = <String, String>{};

    for (final provider in localConfig.llmProviders) {
      providerNamesById[provider.id] = provider.name;
      final key = '${CloudSyncCodecs.llmProviderDocPrefix}${provider.id}';
      final payload = CloudSyncCodecs.extractRedactedLlmProvider(provider);
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      if (CloudSyncCodecs.isFactoryDefaultLlmProvider(provider)) {
        factoryDefaultKeys.add(key);
      }
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: ts,
      );
      currentDigests[key] = digest;
    }

    for (final server in localConfig.mcpServers) {
      if (server.transport != McpTransportType.http) continue;
      mcpNamesById[server.id] = server.name;
      final key = '${CloudSyncCodecs.mcpHttpDocPrefix}${server.id}';
      final payload = CloudSyncCodecs.extractRedactedHttpMcp(server);
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: ts,
      );
      currentDigests[key] = digest;
    }

    {
      const key = CloudSyncCodecs.semanticSearchDocKey;
      final payload = localConfig.semanticSearch.toPublicJson();
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      if (digest ==
          CloudSyncCodecs.stableJsonDigest(
            const AppConfig().semanticSearch.toPublicJson(),
          )) {
        factoryDefaultKeys.add(key);
      }
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: ts,
      );
      currentDigests[key] = digest;
    }

    {
      const key = CloudSyncCodecs.providerSelectionDocKey;
      final payload = CloudSyncCodecs.extractProviderSelection(localConfig);
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      if (digest ==
          CloudSyncCodecs.stableJsonDigest(
            CloudSyncCodecs.extractProviderSelection(const AppConfig()),
          )) {
        factoryDefaultKeys.add(key);
      }
      final changed = prevDigests[key] != digest;
      final ts = changed
          ? nowUtc
          : (DateTime.tryParse(state.pushedDocUpdatedAt['$scopeId:$key'] ?? '')
                    ?.toUtc() ??
                state.lastSyncAt ??
                nowUtc);
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: ts,
      );
      currentDigests[key] = digest;
    }

    // 2. 兼容解析远端细粒度文档或旧版单体 profiles 文档
    final remoteSecretsDoc = remoteDocs
        .where((d) => d.docKey == CloudSyncCodecs.secretsE2eeDocKey)
        .firstOrNull;
    final hasGranularRemote = remoteDocs.any(
      (d) => CloudSyncCodecs.isGranularProviderDocKey(d.docKey),
    );
    final remoteProfileDocsMap = <String, CloudSyncDocumentRecord>{};
    var migratedFromLegacy = false;
    if (hasGranularRemote) {
      for (final d in remoteDocs) {
        if (CloudSyncCodecs.isGranularProviderDocKey(d.docKey)) {
          remoteProfileDocsMap[d.docKey] = d;
        }
      }
    } else {
      final legacyDoc = remoteDocs
          .where((d) => d.docKey == CloudSyncCodecs.legacyProfilesDocKey)
          .firstOrNull;
      if (legacyDoc != null && !legacyDoc.isDeleted) {
        remoteProfileDocsMap.addAll(
          CloudSyncCodecs.unpackLegacyProviderProfiles(legacyDoc),
        );
        migratedFromLegacy = true;
      }
    }

    for (final d in remoteProfileDocsMap.values) {
      if (d.isDeleted) continue;
      if (d.docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
        final id = d.docKey.substring(
          CloudSyncCodecs.llmProviderDocPrefix.length,
        );
        final name = (d.payload['name'] as String?)?.trim() ?? '';
        if (name.isNotEmpty) providerNamesById.putIfAbsent(id, () => name);
      } else if (d.docKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
        final id = d.docKey.substring(CloudSyncCodecs.mcpHttpDocPrefix.length);
        final name = (d.payload['name'] as String?)?.trim() ?? '';
        if (name.isNotEmpty) mcpNamesById.putIfAbsent(id, () => name);
      }
    }

    // 仅对细粒度供应商/MCP 键自动检测本地已删除项
    final baseTombs = Map<String, DateTime>.from(
      state.scopeTombstones[scopeId] ?? const {},
    );
    for (final prevKey in prevDigests.keys) {
      if (!prevKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix) &&
          !prevKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
        continue;
      }
      if (!localDocs.containsKey(prevKey) && !baseTombs.containsKey(prevKey)) {
        baseTombs[prevKey] = nowUtc;
      }
    }
    for (final activeKey in localDocs.keys) {
      baseTombs.remove(activeKey);
    }

    final passiveRemoteTombstones = <String, DateTime>{};
    final profileItems = <_PreparedDocItem>[];
    final allKeys = <String>{
      ...localDocs.keys,
      ...baseTombs.keys,
      ...remoteProfileDocsMap.keys,
    };

    for (final key in allKeys) {
      final local = localDocs[key];
      final localTomb = local == null ? baseTombs[key] : null;
      final remote = remoteProfileDocsMap[key];

      if (local == null &&
          localTomb == null &&
          remote != null &&
          remote.isDeleted) {
        passiveRemoteTombstones[key] = remote.deletedAt!;
        continue;
      }

      final remoteDigest = remote != null && !remote.isDeleted
          ? CloudSyncCodecs.stableJsonDigest(remote.payload)
          : null;
      final outcome = _classifyThreeWay(
        mode: mode,
        usedCursor: usedCursor && !migratedFromLegacy,
        hasLocal: local != null,
        localDigest: currentDigests[key],
        localTombstone: localTomb,
        isLocalFactoryDefault: factoryDefaultKeys.contains(key),
        hasRemote: remote != null,
        remoteDigest: remoteDigest,
        remoteDeleted: remote?.isDeleted ?? false,
        prevDigest: prevDigests[key],
      );
      if (outcome == _ThreeWayOutcome.noop) continue;

      final activeRemote = (remote != null && !remote.isDeleted) ? remote : null;
      final action = _outcomeToDiffAction(outcome);
      final defRes = _defaultResolutionForOutcome(
        outcome: outcome,
        localUpdatedAt: local?.updatedAt ?? localTomb,
        remoteUpdatedAt: remote?.effectiveTimestamp,
        hasLocal: local != null,
        remoteDeleted: remote?.isDeleted ?? false,
        preferRemoteOnTie:
            prevDigests[key] == null && factoryDefaultKeys.contains(key),
      );

      late final String title;
      late final String subtitle;
      String? localSummary;
      String? remoteSummary;
      List<CloudSyncFieldDiff> fieldDiffs = const [];

      if (key.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
        final id = key.substring(CloudSyncCodecs.llmProviderDocPrefix.length);
        title =
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            id;
        subtitle = 'LLM 供应商档案 (密钥本地保留)';
        if (local != null) {
          final models = local.payload['models'] is List
              ? (local.payload['models'] as List).length
              : 0;
          localSummary =
              '${local.payload['baseUrl'] ?? ''} · $models 个模型';
        } else if (localTomb != null) {
          localSummary = '本地已删除';
        }
        if (activeRemote != null) {
          final models = activeRemote.payload['models'] is List
              ? (activeRemote.payload['models'] as List).length
              : 0;
          remoteSummary =
              '${activeRemote.payload['baseUrl'] ?? ''} · $models 个模型';
        } else if (remote?.isDeleted == true) {
          remoteSummary = '云端已删除';
        }
        fieldDiffs = CloudSyncCodecs.diffLlmProvider(
          local?.payload,
          activeRemote?.payload,
        );
      } else if (key.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
        final id = key.substring(CloudSyncCodecs.mcpHttpDocPrefix.length);
        title =
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            id;
        subtitle = 'HTTP MCP 服务';
        localSummary = local != null
            ? (local.payload['url'] as String? ?? '')
            : (localTomb != null ? '本地已删除' : null);
        remoteSummary = activeRemote != null
            ? (activeRemote.payload['url'] as String? ?? '')
            : (remote?.isDeleted == true ? '云端已删除' : null);
        fieldDiffs = CloudSyncCodecs.diffHttpMcp(
          local?.payload,
          activeRemote?.payload,
        );
      } else if (key == CloudSyncCodecs.semanticSearchDocKey) {
        title = '语义检索与重排配置';
        subtitle = '语义搜索档案';
        localSummary = local != null
            ? '${local.payload['embeddingModel'] ?? '未配置'}'
            : null;
        remoteSummary = activeRemote != null
            ? '${activeRemote.payload['embeddingModel'] ?? '未配置'}'
            : null;
        fieldDiffs = CloudSyncCodecs.diffGenericMap(
          local?.payload,
          activeRemote?.payload,
        );
      } else {
        title = '当前生效供应商与编辑模型';
        subtitle = '激活选择';
        localSummary = local != null
            ? '当前: ${providerNamesById[local.payload['activeLlmProviderId']] ?? local.payload['activeLlmProviderId']}'
            : null;
        remoteSummary = activeRemote != null
            ? '当前: ${providerNamesById[activeRemote.payload['activeLlmProviderId']] ?? activeRemote.payload['activeLlmProviderId']}'
            : null;
        fieldDiffs = CloudSyncCodecs.diffProviderSelection(
          local?.payload,
          activeRemote?.payload,
        );
      }

      profileItems.add(
        _PreparedDocItem(
          docKey: key,
          localDoc: local,
          localDigest: currentDigests[key],
          localTombstone: localTomb,
          remoteDoc: remote,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(CloudSyncScope.providerProfiles, key),
            scope: CloudSyncScope.providerProfiles,
            itemKey: key,
            title: title,
            subtitle: subtitle,
            action: action,
            localSummary: localSummary,
            remoteSummary: remoteSummary,
            fieldDiffs: fieldDiffs,
            localUpdatedAt: local?.updatedAt ?? localTomb,
            remoteUpdatedAt: remote?.effectiveTimestamp,
            defaultResolution: defRes,
          ),
        ),
      );
    }

    // 3. E2EE 逐槽位密钥差异分析（绝不清空本地已有密钥）
    final localSecretSlots = config.canSyncSecretsE2ee
        ? CloudSyncCodecs.extractSecretSlots(localConfig)
        : const <String, String>{};
    var remoteSecretSlots = const <String, String>{};
    final secretItems = <_PreparedSecretSlotItem>[];

    if (config.canSyncSecretsE2ee) {
      var decryptFailed = false;
      if (remoteSecretsDoc != null && !remoteSecretsDoc.isDeleted) {
        try {
          final decrypted = CloudSyncCrypto.decryptJson(
            remoteSecretsDoc.payload,
            passphrase: config.e2eePassphrase,
          );
          remoteSecretSlots = CloudSyncCodecs.extractSecretSlotsFromBundle(
            decrypted,
          );
        } on CloudSyncCryptoException catch (e) {
          decryptFailed = true;
          warnings.add('密钥解密失败：${e.message}');
        }
      }

      if (!decryptFailed) {
        // 当使用增量游标且远端未返回 secrets_e2ee（即云端密钥自上次同步以来未变动），
        // 且本机密钥槽位也无变化时，零变更短路，绝不误报冲突或重复推送。
        final remoteSecretsOmittedByCursor =
            usedCursor &&
            remoteSecretsDoc == null &&
            mode == PromptLibrarySyncMode.merge;
        final allSlots = <String>{
          ...localSecretSlots.keys,
          ...remoteSecretSlots.keys,
        }.toList()..sort();

        for (final slot in allSlots) {
          final lv = localSecretSlots[slot];
          final rv = remoteSecretSlots[slot];
          if (lv == rv) continue;

          final lDigest = lv != null
              ? CloudSyncCodecs.stableJsonDigest(lv)
              : null;
          final rDigest = rv != null
              ? CloudSyncCodecs.stableJsonDigest(rv)
              : null;
          final prevSlotDigest = prevDigests['secret_slot:$slot'];

          if (remoteSecretsOmittedByCursor &&
              lv != null &&
              prevSlotDigest == lDigest) {
            continue;
          }

          late final _ThreeWayOutcome outcome;
          late final CloudSyncResolution defRes;

          if (mode == PromptLibrarySyncMode.forcePush) {
            outcome = lv != null
                ? _ThreeWayOutcome.upload
                : _ThreeWayOutcome.deleteRemote;
            defRes = CloudSyncResolution.keepLocal;
          } else if (mode == PromptLibrarySyncMode.forcePull) {
            outcome = rv != null
                ? _ThreeWayOutcome.download
                : _ThreeWayOutcome.deleteLocal;
            defRes = CloudSyncResolution.keepRemote;
          } else if (lv != null && rv == null) {
            // 本地有密钥而云端为空：绝不静默清空本地！
            if (prevSlotDigest != null && prevSlotDigest == lDigest) {
              outcome = _ThreeWayOutcome.conflict;
              defRes = CloudSyncResolution.keepLocal;
            } else {
              outcome = _ThreeWayOutcome.upload;
              defRes = CloudSyncResolution.keepLocal;
            }
          } else if (lv == null && rv != null) {
            if (prevSlotDigest != null && prevSlotDigest == rDigest) {
              // 本地曾同步过该密钥，如今本地被清空 -> 作为冲突让用户确认
              outcome = _ThreeWayOutcome.conflict;
              defRes = CloudSyncResolution.keepRemote;
            } else {
              outcome = _ThreeWayOutcome.download;
              defRes = CloudSyncResolution.keepRemote;
            }
          } else {
            // 两端均有非空密钥且不同
            if (prevSlotDigest != null && prevSlotDigest == rDigest) {
              outcome = _ThreeWayOutcome.upload;
              defRes = CloudSyncResolution.keepLocal;
            } else if (prevSlotDigest != null && prevSlotDigest == lDigest) {
              outcome = _ThreeWayOutcome.download;
              defRes = CloudSyncResolution.keepRemote;
            } else {
              outcome = _ThreeWayOutcome.conflict;
              defRes = CloudSyncResolution.keepLocal;
            }
          }

          final maskedLocal = lv != null ? CloudSyncCodecs.maskSecret(lv) : null;
          final maskedRemote = rv != null
              ? CloudSyncCodecs.maskSecret(rv)
              : null;
          final title = _secretSlotTitle(
            slot,
            providerNamesById,
            mcpNamesById,
          );
          secretItems.add(
            _PreparedSecretSlotItem(
              slotKey: slot,
              localValue: lv,
              remoteValue: rv,
              diffItem: CloudSyncDiffItem(
                id: _diffItemId(
                  CloudSyncScope.providerProfiles,
                  'secret:$slot',
                ),
                scope: CloudSyncScope.providerProfiles,
                itemKey: 'secret:$slot',
                title: title,
                subtitle: 'API 密钥 (E2EE 加密)',
                action: _outcomeToDiffAction(outcome),
                localSummary: maskedLocal ?? '(本地未配置)',
                remoteSummary: maskedRemote ?? '(云端未配置)',
                fieldDiffs: [
                  CloudSyncFieldDiff(
                    field: '密钥指纹 (已脱敏)',
                    localValue: maskedLocal ?? '(未配置)',
                    remoteValue: maskedRemote ?? '(未配置)',
                  ),
                ],
                remoteUpdatedAt: remoteSecretsDoc?.updatedAt,
                defaultResolution: defRes,
                isSecret: true,
              ),
            ),
          );
        }
      }
    }

    return _PreparedProviderProfilesScope(
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      migratedFromLegacySingleton: migratedFromLegacy,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: baseTombs,
      passiveRemoteTombstones: passiveRemoteTombstones,
      profileItems: profileItems,
      e2eeEnabled: config.canSyncSecretsE2ee,
      remoteSecretsDoc: remoteSecretsDoc,
      localSecretSlots: localSecretSlots,
      remoteSecretSlots: remoteSecretSlots,
      secretItems: secretItems,
    );
  }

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
    final remoteDocs = _parseDocs(remoteScope['documents']);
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
        if (b.bytes.length <= _maxBlobBytes) {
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
      if (rawJsonLen <= _inlineSessionLimitBytes) {
        payload = {
          'sessionId': info.id,
          'fileName': exported.fileName,
          'inline': true,
          'jsonl': processed.jsonl,
          if (exported.contextJson != null) 'contextJson': exported.contextJson,
        };
      } else {
        final gzBytes = CloudSyncCodecs.gzipJson(archiveContent);
        if (gzBytes.length > _maxBlobBytes) {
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
    final remoteDocs = _parseDocs(remoteScope['documents']);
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
      if (gzBytes.length > _maxBlobBytes) {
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
  Future<CloudSyncResult> _fallbackLegacyV1Sync({
    required CloudSyncConfig config,
    required CloudSyncLocalAdapter adapter,
    required PromptLibrarySyncMode mode,
    required CloudSyncState state,
    required int initialRequests,
    required void Function(String) status,
  }) async {
    if (!config.isScopeEnabled(CloudSyncScope.promptLibrary)) {
      throw const PromptLibrarySyncException(
        '云端 Worker 版本为 v1，不支持多模块同步；请在 cloudflare/prompt-library-sync 目录重新执行 npm run deploy 升级到 v2',
        statusCode: 404,
      );
    }
    status('检测到旧版 Worker v1，正在降级同步词库...');
    final legacyRes = await _legacyPromptSync.sync(
      config.toLegacyPromptSyncConfig(),
      mode: mode,
      onStatus: status,
    );
    await adapter.onPromptLibraryApplied();
    final nowUtc = DateTime.now().toUtc();
    final totalReqs = initialRequests + 2;
    final today = CloudSyncState.todayUtcDateKey(nowUtc);
    final nextDailyCount =
        (state.dailyRequestDate == today ? state.dailyRequestCount : 0) + 2;
    await _library.saveCloudSyncState(
      state.copyWith(
        lastSyncAt: nowUtc,
        lastWorkerProtocolVersion: 1,
        dailyRequestDate: today,
        dailyRequestCount: nextDailyCount,
      ),
    );
    return CloudSyncResult(
      mode: mode,
      scopes: {
        CloudSyncScope.promptLibrary: CloudSyncScopeSummary(
          scope: CloudSyncScope.promptLibrary,
          pushed: legacyRes.pushedEntries,
          pulled: legacyRes.pulledEntries,
          deletedLocal: legacyRes.deletedLocal,
          deletedRemote: legacyRes.deletedRemote,
          revision: legacyRes.revision,
          unchanged: !legacyRes.hasChanges,
        ),
      },
      uploadedBlobs: legacyRes.uploadedImages,
      downloadedBlobs: legacyRes.downloadedImages,
      httpRequests: totalReqs,
      dailyRequestsUsed: nextDailyCount,
      dailyRequestBudget: config.normalizedDailyRequestBudget,
      workerProtocolVersion: 1,
      warnings: const [
        '当前云端 Worker 仍为旧版 v1，本次仅同步了词库条目；请重新执行 npm run deploy 升级到 v2 以启用全模块同步',
      ],
      syncedAt: nowUtc,
    );
  }

  // ------------------------- HTTP & Blob 工具 -------------------------

  void _validateConfig(CloudSyncConfig config) {
    if (config.endpoint.trim().isEmpty) {
      throw const PromptLibrarySyncException('请先填写 Cloudflare Worker 同步服务地址');
    }
    if (config.resolveApiUri('/api/health') == null) {
      throw const PromptLibrarySyncException('同步服务地址格式无效 (需为 http/https URL)');
    }
    if (config.token.trim().isEmpty) {
      throw const PromptLibrarySyncException('请先填写同步访问密钥 (Token)');
    }
    final ns = config.normalizedNamespace;
    if (ns.length > 64 || !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(ns)) {
      throw const PromptLibrarySyncException(
        '命名空间仅支持字母、数字、点、下划线和短横线 (最多 64 字符)',
      );
    }
  }

  Map<String, String> _authHeaders(
    CloudSyncConfig config, {
    Map<String, String>? extra,
  }) {
    return {'Authorization': 'Bearer ${config.token.trim()}', ...?extra};
  }

  Future<T> _withClient<T>(
    Future<T> Function(_CountingHttpClient client) action,
  ) async {
    final injected = _injectedClient;
    if (injected != null) {
      return action(_CountingHttpClient(injected));
    }
    final client = http.Client();
    try {
      return await action(_CountingHttpClient(client));
    } finally {
      client.close();
    }
  }

  Map<String, dynamic> _decodeJsonResponse(http.Response resp) {
    Map<String, dynamic>? decoded;
    if (resp.body.isNotEmpty) {
      try {
        final raw = jsonDecode(resp.body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (_) {}
    }
    if (resp.statusCode >= 400 || decoded?['ok'] == false) {
      final msg =
          decoded?['error'] as String? ??
          (resp.statusCode == 401
              ? '同步密钥验证失败 (401)'
              : '云同步请求失败 (HTTP ${resp.statusCode})');
      throw PromptLibrarySyncException(msg, statusCode: resp.statusCode);
    }
    if (decoded == null) {
      throw PromptLibrarySyncException(
        '云端返回了无法解析的响应',
        statusCode: resp.statusCode,
      );
    }
    return decoded;
  }

  Future<List<String>> _checkMissingBlobs(
    _CountingHttpClient client,
    CloudSyncConfig config,
    List<String> hashes,
  ) async {
    final uri = config.resolveApiUri('/api/blobs/check')!;
    final resp = await client.post(
      uri,
      headers: _authHeaders(
        config,
        extra: const {'Content-Type': 'application/json'},
      ),
      body: jsonEncode({'hashes': hashes}),
    );
    final data = _decodeJsonResponse(resp);
    final rawMissing = data['missing'];
    if (rawMissing is! List) return const [];
    return rawMissing.map((e) => e.toString()).toList(growable: false);
  }

  Future<void> _uploadBlob(
    _CountingHttpClient client,
    CloudSyncConfig config,
    CloudPendingBlob blob,
  ) async {
    if (blob.bytes.length > _maxBlobBytes) {
      throw PromptLibrarySyncException(
        '文件超过 8 MiB 上传限制 (${blob.hash.substring(0, 8)})',
      );
    }
    final uri = config.resolveApiUri('/api/blobs/${blob.hash}')!;
    final resp = await client.put(
      uri,
      headers: _authHeaders(
        config,
        extra: {
          'Content-Type': blob.mimeType,
          'X-Blob-Ext': blob.ext,
          'X-Image-Ext': blob.ext,
        },
      ),
      body: blob.bytes,
    );
    _decodeJsonResponse(resp);
  }

  Future<Uint8List?> _downloadBlob(
    _CountingHttpClient client,
    CloudSyncConfig config,
    String hash,
  ) async {
    final uri = config.resolveApiUri('/api/blobs/$hash')!;
    final resp = await client.get(
      uri,
      headers: _authHeaders(config),
      timeout: const Duration(seconds: 60),
    );
    if (resp.statusCode == 404) {
      debugPrint('[CloudSync] 云端缺失 Blob: $hash');
      return null;
    }
    if (resp.statusCode >= 400) {
      throw PromptLibrarySyncException(
        '下载文件失败 (HTTP ${resp.statusCode})',
        statusCode: resp.statusCode,
      );
    }
    final bytes = resp.bodyBytes;
    if (bytes.isEmpty) return null;
    final actualHash = sha256.convert(bytes).toString();
    if (actualHash != hash) {
      throw const PromptLibrarySyncException('下载的文件 SHA-256 校验失败');
    }
    return bytes;
  }

  Future<Map<String, int>> _pushV2Batch(
    _CountingHttpClient client,
    CloudSyncConfig config, {
    required String mode,
    List<RemotePromptEntryRecord>? promptEntries,
    required Map<String, List<CloudSyncDocumentRecord>> documentsByScope,
  }) async {
    final uri = config.resolveApiUri('/api/v2/sync/push')!;
    final payload = <String, dynamic>{
      'namespace': config.normalizedNamespace,
      'mode': mode,
      if (promptEntries != null)
        'prompt_library': {
          'entries': [for (final e in promptEntries) e.toJson()],
        },
      if (documentsByScope.isNotEmpty)
        'documents': {
          for (final entry in documentsByScope.entries)
            entry.key: [for (final d in entry.value) d.toJson()],
        },
    };
    final resp = await client.post(
      uri,
      headers: _authHeaders(
        config,
        extra: const {'Content-Type': 'application/json'},
      ),
      body: jsonEncode(payload),
      timeout: const Duration(seconds: 60),
    );
    final data = _decodeJsonResponse(resp);
    final out = <String, int>{};
    final scopes = data['scopes'];
    if (scopes is Map) {
      for (final e in scopes.entries) {
        if (e.value is Map && (e.value as Map)['revision'] is num) {
          out[e.key.toString()] = ((e.value as Map)['revision'] as num).toInt();
        }
      }
    }
    return out;
  }

  Future<void> _recordDailyRequests(
    CloudSyncState state,
    int delta, {
    int? protocolVersion,
  }) async {
    if (delta <= 0 && protocolVersion == null) return;
    final today = CloudSyncState.todayUtcDateKey();
    final nextCount =
        (state.dailyRequestDate == today ? state.dailyRequestCount : 0) + delta;
    await _library.saveCloudSyncState(
      state.copyWith(
        dailyRequestDate: today,
        dailyRequestCount: nextCount,
        lastWorkerProtocolVersion:
            protocolVersion ?? state.lastWorkerProtocolVersion,
      ),
    );
  }

  Future<String> _saveSyncedBlobFile(
    String category,
    String hash,
    String ext,
    Uint8List bytes,
  ) async {
    final root = blobCacheRootProvider != null
        ? await blobCacheRootProvider!()
        : p.join((await getApplicationSupportDirectory()).path, 'cloud_sync');
    final dir = Directory(p.join(root, category));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final safeExt = ext.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final file = File(
      p.join(
        dir.path,
        '${hash.substring(0, 16)}.${safeExt.isEmpty ? 'bin' : safeExt}',
      ),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<Map<String, LocalPreviewHashInfo>> _collectLocalPathHashes(
    Set<String> uniquePaths,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) async {
    final result = <String, LocalPreviewHashInfo>{};
    for (final rawPath in uniquePaths) {
      final file = File(rawPath);
      if (!file.existsSync()) continue;
      try {
        final stat = await file.stat();
        final modMs = stat.modified.millisecondsSinceEpoch;
        final cached = hashCache[rawPath];
        if (cached != null &&
            cached.sizeBytes == stat.size &&
            cached.modifiedMs == modMs) {
          result[rawPath] = (hash: cached.sha256, ext: cached.ext);
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        final digest = sha256.convert(bytes).toString();
        final ext = _detectExt(bytes, rawPath);
        hashCache[rawPath] = PromptPreviewHashCacheEntry(
          sha256: digest,
          ext: ext,
          sizeBytes: stat.size,
          modifiedMs: modMs,
        );
        result[rawPath] = (hash: digest, ext: ext);
      } catch (_) {}
    }
    return result;
  }

  Future<void> _collectFileBlobsForHashes(
    Iterable<String> hashes,
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, CloudPendingBlob> pendingMap,
  ) async {
    final hashToSource = <String, ({String path, String ext})>{};
    for (final e in localPathHashes.entries) {
      hashToSource.putIfAbsent(
        e.value.hash,
        () => (path: e.key, ext: e.value.ext),
      );
    }
    for (final h in hashes) {
      if (pendingMap.containsKey(h)) continue;
      final src = hashToSource[h];
      if (src == null) continue;
      final f = File(src.path);
      if (!f.existsSync()) continue;
      try {
        final bytes = await f.readAsBytes();
        if (bytes.isNotEmpty && bytes.length <= _maxBlobBytes) {
          pendingMap[h] = CloudPendingBlob(
            hash: h,
            bytes: bytes,
            ext: src.ext,
            mimeType: _mimeFromExt(src.ext),
          );
        }
      } catch (_) {}
    }
  }

  Map<String, String> _buildHashToLocalPath(
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) {
    final map = <String, String>{};
    for (final e in localPathHashes.entries) {
      map.putIfAbsent(e.value.hash, () => e.key);
    }
    for (final cached in hashCache.entries) {
      if (map.containsKey(cached.value.sha256)) continue;
      if (File(cached.key).existsSync()) {
        map[cached.value.sha256] = cached.key;
      }
    }
    return map;
  }

  Map<String, PromptPreviewHashCacheEntry> _pruneHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    List<PromptComboEntry> entries,
  ) {
    final active = entries.expand((e) => e.managedImagePaths).toSet();
    return {
      for (final e in hashCache.entries)
        if (active.contains(e.key)) e.key: e.value,
    };
  }

  void _recordHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    String savedPath,
    String hash,
    String ext,
  ) {
    try {
      final stat = File(savedPath).statSync();
      hashCache[savedPath] = PromptPreviewHashCacheEntry(
        sha256: hash,
        ext: ext,
        sizeBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  static Map<String, dynamic> _mapOf(Object? raw) =>
      raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};

  static List<CloudSyncDocumentRecord> _parseDocs(Object? raw) {
    if (raw is! List) return const [];
    final out = <CloudSyncDocumentRecord>[];
    for (final item in raw) {
      if (item is Map) {
        final parsed = CloudSyncDocumentRecord.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (parsed.docKey.isNotEmpty) out.add(parsed);
      }
    }
    return out;
  }

  static String _detectExt(Uint8List bytes, String? hint) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    if (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B) {
      return 'gz';
    }
    if (hint != null && hint.trim().isNotEmpty) {
      final ext = p
          .extension(hint.contains('.') ? hint : 'x.$hint')
          .replaceAll('.', '')
          .toLowerCase();
      if (ext == 'jpeg') return 'jpg';
      if (ext.isNotEmpty) return ext;
    }
    return 'png';
  }

  static String _mimeFromExt(String ext) => switch (ext.toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'gz' => 'application/gzip',
    'json' => 'application/json',
    'md' || 'txt' || 'yaml' || 'yml' => 'text/plain; charset=utf-8',
    _ => 'application/octet-stream',
  };
}

class _ResolvedDocScope {
  final List<CloudSyncDocumentRecord> toPush;
  final List<CloudSyncDocumentRecord> pulledActive;
  final Set<String> deletedLocalKeys;
  final int deletedRemoteCount;
  final Map<String, DateTime> nextTombstones;
  final Map<String, String> nextDigests;
  final bool hadSkippedRemote;

  const _ResolvedDocScope({
    required this.toPush,
    required this.pulledActive,
    required this.deletedLocalKeys,
    required this.deletedRemoteCount,
    required this.nextTombstones,
    required this.nextDigests,
    required this.hadSkippedRemote,
  });

  int get pushedActiveCount => toPush.where((d) => !d.isDeleted).length;

  bool get isNoop =>
      pushedActiveCount == 0 &&
      pulledActive.isEmpty &&
      deletedLocalKeys.isEmpty &&
      deletedRemoteCount == 0;
}
