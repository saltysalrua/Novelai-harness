import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/skill_package.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/cloud_sync_codecs.dart';
import 'package:novelai_harness/data/services/cloud_sync_crypto.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';

part 'cloud_sync_plan_helpers.dart';
part 'cloud_sync/cloud_sync_apply_plan.dart';
part 'cloud_sync/cloud_sync_apply_scopes.dart';
part 'cloud_sync/cloud_sync_apply_providers_sessions.dart';
part 'cloud_sync/cloud_sync_prepare_content.dart';
part 'cloud_sync/cloud_sync_prepare_docs.dart';
part 'cloud_sync/cloud_sync_prepare_providers.dart';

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
       _legacyPromptSync =
           legacyPromptSync ?? PromptLibrarySyncService.instance,
       _injectedClient = httpClient;

  static final CloudSyncService instance = CloudSyncService();

  static const int _maxBlobBytes = 8 * 1024 * 1024;
  static const int _inlineSessionLimitBytes = 48 * 1024;
  static const int _inlineLedgerLimitBytes = 128 * 1024;
  static const int _pushPromptBatchSize = 100;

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
        await _recordDailyRequests(
          state,
          client.requestCount,
          protocolVersion: 1,
        );
        final usedAfter = (await _library.loadCloudSyncState())
            .requestsUsedToday();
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
        preparedProviders = await _prepareProviderProfilesScope(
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
      final curDigest = val != null
          ? CloudSyncCodecs.stableJsonDigest(val)
          : null;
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

  void _validateConfig(CloudSyncConfig config) =>
      CloudSyncTransport.validateConfig(
        endpoint: config.endpoint,
        healthUri: config.resolveApiUri('/api/health'),
        token: config.token,
        normalizedNamespace: config.normalizedNamespace,
      );

  Map<String, String> _authHeaders(
    CloudSyncConfig config, {
    Map<String, String>? extra,
  }) => CloudSyncTransport.authHeaders(config.token, extra: extra);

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

  Map<String, dynamic> _decodeJsonResponse(http.Response resp) =>
      CloudSyncTransport.decodeJsonResponse(resp);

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
    await AtomicFileWriter.writeBytes(file, bytes);
    if (category == 'watermark') {
      final keepPath = p.normalize(file.path);
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          if (p.normalize(entity.path) == keepPath) continue;
          try {
            await entity.delete();
          } catch (_) {}
        }
      } catch (_) {}
    }
    return file.path;
  }

  Future<Map<String, LocalPreviewHashInfo>> _collectLocalPathHashes(
    Set<String> uniquePaths,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) async {
    final previewDir = await _library.getPreviewDirectory();
    return CloudSyncTransport.collectLocalPathHashes(
      uniquePaths,
      hashCache,
      allowedRoots: [previewDir.path],
    );
  }

  Future<void> _collectFileBlobsForHashes(
    Iterable<String> hashes,
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, CloudPendingBlob> pendingMap,
  ) async {
    final previewDir = await _library.getPreviewDirectory();
    final canonicalRoots = PathConfinement.canonicalizeExistingDirs([
      previewDir.path,
    ]);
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
      final f = PathConfinement.resolveConfinedFile(src.path, canonicalRoots);
      if (f == null) continue;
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
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncService',
          operation: 'readPendingBlobBytes',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  Map<String, String> _buildHashToLocalPath(
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) => CloudSyncTransport.buildHashToLocalPath(localPathHashes, hashCache);

  Map<String, PromptPreviewHashCacheEntry> _pruneHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    List<PromptComboEntry> entries,
  ) => CloudSyncTransport.prunePreviewHashCache(hashCache, entries);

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
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncService',
        operation: 'recordHashCache',
        error: error,
        stackTrace: stackTrace,
      );
    }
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
