import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_merge_engine.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_preview_planner.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/cloud_sync_codecs.dart';
import 'package:novelai_harness/data/services/cloud_sync_crypto.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'cloud_sync/cloud_sync_apply_plan.dart';
part 'cloud_sync/cloud_sync_apply_providers_sessions.dart';
part 'cloud_sync/cloud_sync_apply_scopes.dart';
part 'cloud_sync/cloud_sync_blob_cache.dart';
part 'cloud_sync/cloud_sync_http_client.dart';
part 'cloud_sync/cloud_sync_local_tracking.dart';
part 'cloud_sync/cloud_sync_prepare_content.dart';
part 'cloud_sync/cloud_sync_prepare_docs.dart';
part 'cloud_sync/cloud_sync_prepare_providers.dart';
part 'cloud_sync/cloud_sync_preview_scopes.dart';
part 'cloud_sync/cloud_sync_pull_pagination.dart';
part 'cloud_sync_plan_helpers.dart';

/// 全域云同步本地数据宿主接口（解耦 ViewModel 与底层服务，便于纯 Dart 单测注入）
abstract interface class CloudSyncHost {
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
  /// 保留公开构造作为单例规约的显式 DI 例外：`StudioViewModel` 在生产初始化时会
  /// 注入作用域化的 [PromptLibraryService] 与 [PromptLibrarySyncService] 实例。
  CloudSyncService({
    PromptLibraryService? libraryService,
    PromptLibrarySyncService? legacyPromptSync,
    http.Client? httpClient,
    this.blobCacheRootProvider,
  }) : _library = libraryService ?? PromptLibraryService.instance,
       _legacyPromptSync =
           legacyPromptSync ?? PromptLibrarySyncService.instance,
       _injectedClient = httpClient;

  static final CloudSyncService instance = CloudSyncService();

  static const int _maxBlobBytes = 8 * 1024 * 1024;
  static const int _inlineSessionLimitBytes = 48 * 1024;
  static const int _inlineLedgerLimitBytes = 128 * 1024;
  static const int _pushPromptBatchSize = 100;
  static const CloudSyncPreviewPlanner _previewPlanner =
      CloudSyncPreviewPlanner();

  /// 单测辅助：统计预览计划上下文中暂存的本地二进制 Blob 数量（用于验证零提前缓冲）
  static int debugPreparedBlobCount(CloudSyncPlan plan) {
    final ctx = plan.executionContext;
    if (ctx is! _PreparedSyncContext) return 0;
    return (ctx.sessions?.localBlobs.length ?? 0) +
        (ctx.libraryVectors?.localBlobs.length ?? 0) +
        (ctx.agentBundle?.localBlobs.length ?? 0);
  }

  final PromptLibraryService _library;
  final PromptLibrarySyncService _legacyPromptSync;
  final http.Client? _injectedClient;
  final Future<String> Function()? blobCacheRootProvider;

  Future<CloudSyncResult>? _inFlightSync;
  Future<void> _localTrackWriteQueue = Future<void>.value();

  /// 计算本地配置类文档的轻量追踪摘要（纯内存计算、零磁盘 IO），
  /// 用于在每次配置落盘时准确记录每个文档真实发生变更的 UTC 时间戳。
  static Map<String, String> computeLocalConfigTrackDigests(
    AppConfig localConfig,
  ) => _CloudSyncLocalTracking.computeTrackDigests(localConfig);

  /// 记录本地配置的真实修改时间戳（仅对内容摘要实际变动的文档更新，无改动零写盘）。
  Future<void> recordLocalConfigChange(
    AppConfig localConfig, {
    DateTime? nowUtc,
  }) {
    final task = _localTrackWriteQueue
        .catchError((Object error, StackTrace stackTrace) {
          DiagnosticLogger.logError(
            scope: 'CloudSyncService',
            operation: 'recordLocalConfigChangeQueue',
            error: error,
            stackTrace: stackTrace,
          );
        })
        .then((_) => _recordLocalConfigChangeImpl(localConfig, nowUtc: nowUtc));
    _localTrackWriteQueue = task;
    return task;
  }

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
      final data = await _decodeJsonResponseAsync(resp);
      final health = CloudSyncHealth.fromJson(data);
      final state = await _library.loadCloudSyncState();
      await _recordDailyRequests(
        state,
        client.requestCount,
        protocolVersion: health.protocolVersion,
        workerVersion: health.workerVersion,
        workerBuildHash: health.workerBuildHash,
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
      final data = await _decodeJsonResponseAsync(resp);
      final state = await _library.loadCloudSyncState();
      await _recordDailyRequests(state, client.requestCount);
      return readJsonNullableInt(data, 'deletedBlobs') ??
          readJsonInt(data, 'deletedImages');
    });
  }

  /// 阶段一：拉取云端增量并构建差异与冲突预览计划（零本地写入、零远端写入）
  Future<CloudSyncPlan> previewSync(
    CloudSyncConfig config, {
    required CloudSyncHost adapter,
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
      return _previewPlanner.buildBudgetSkippedPlan(
        mode: mode,
        state: state,
        usedToday: usedToday,
        budget: budget,
        nowUtc: nowUtc,
      );
    }

    return _withClient((client) async {
      status('正在批量检查云端变更...');
      final pullUri = config.resolveApiUri('/api/v2/sync/pull')!;
      final pullRequest = _previewPlanner.buildPullRequest(
        config: config,
        state: state,
        localConfig: adapter.readConfig(),
        mode: mode,
      );

      final pullResp = await client.post(
        pullUri,
        headers: _authHeaders(
          config,
          extra: const {'Content-Type': 'application/json'},
        ),
        body: jsonEncode(pullRequest.toPayload(config.normalizedNamespace)),
      );

      if (pullResp.statusCode == 404) {
        await _recordDailyRequests(
          state,
          client.requestCount,
          protocolVersion: 1,
        );
        final usedAfter = (await _library.loadCloudSyncState())
            .requestsUsedToday();
        return _previewPlanner.buildLegacyV1FallbackPlan(
          mode: mode,
          httpRequests: client.requestCount,
          dailyRequestsUsed: usedAfter,
          dailyRequestBudget: budget,
          nowUtc: nowUtc,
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

      final pullOutcome = await _resolvePaginatedPull(
        client: client,
        config: config,
        pullUri: pullUri,
        pullRequest: pullRequest,
        firstPullResp: pullResp,
        mode: mode,
        state: state,
        isAuto: isAuto,
        usedToday: usedToday,
        budget: budget,
        nowUtc: nowUtc,
        status: status,
      );
      final _PullRemotePagesLoaded loaded;
      switch (pullOutcome) {
        case _PullRemotePagesBudgetSkipped(:final plan):
          return plan;
        case _PullRemotePagesLoaded():
          loaded = pullOutcome;
      }

      await _recordDailyRequests(
        state,
        client.requestCount,
        protocolVersion: loaded.workerProtocolVersion,
      );
      final updatedStateAfterPull = await _library.loadCloudSyncState();

      final warnings = <String>[];
      final prepared = await _prepareAllEnabledScopes(
        config: config,
        adapter: adapter,
        mode: mode,
        isAuto: isAuto,
        initialState: state,
        updatedStateAfterPull: updatedStateAfterPull,
        workerProtocolVersion: loaded.workerProtocolVersion,
        workerCapabilities: loaded.workerCapabilities,
        cursors: pullRequest.cursors,
        remoteScopesRaw: loaded.remoteScopesRaw,
        nowUtc: nowUtc,
        clockOffsetMs: loaded.clockOffsetMs,
        warnings: warnings,
      );

      return CloudSyncPlan(
        mode: mode,
        items: List.unmodifiable(prepared.items),
        warnings: List.unmodifiable(warnings),
        workerProtocolVersion: loaded.workerProtocolVersion,
        httpRequests: client.requestCount,
        dailyRequestsUsed: updatedStateAfterPull.requestsUsedToday(nowUtc),
        dailyRequestBudget: budget,
        generatedAt: nowUtc,
        executionContext: prepared.context,
      );
    });
  }

  /// 阶段二：按用户（或策略）裁决后的 [resolutions] 执行同步计划，不重复 pull
  Future<CloudSyncResult> applySyncPlan(
    CloudSyncPlan plan, {
    required CloudSyncHost adapter,
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
    void Function(String stage)? onStatus,
  }) => _executeSyncPlan(
    plan,
    adapter: adapter,
    resolutions: resolutions,
    conflictPolicy: conflictPolicy,
    onStatus: onStatus,
  );

  /// 一步式全域云同步（单飞锁防并发重入，内部组合 previewSync + applySyncPlan）
  Future<CloudSyncResult> sync(
    CloudSyncConfig config, {
    required CloudSyncHost adapter,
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

  Future<CloudSyncResult> _fallbackLegacyV1Sync({
    required CloudSyncConfig config,
    required CloudSyncHost adapter,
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

  static String _detectExt(Uint8List bytes, String? hint) =>
      CloudSyncTransport.detectExt(bytes, hint);

  static String _mimeFromExt(String ext) => CloudSyncTransport.mimeFromExt(ext);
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
