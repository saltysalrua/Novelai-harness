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
part 'cloud_sync/cloud_sync_prepare_content.dart';
part 'cloud_sync/cloud_sync_prepare_docs.dart';
part 'cloud_sync/cloud_sync_prepare_providers.dart';
part 'cloud_sync/cloud_sync_preview_scopes.dart';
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
  ) {
    final digests = <String, String>{};
    final ppScope = CloudSyncScope.providerProfiles.id;
    for (final provider in localConfig.llmProviders) {
      final key = '${CloudSyncCodecs.llmProviderDocPrefix}${provider.id}';
      digests['$ppScope:$key'] = CloudSyncCodecs.stableJsonDigest(
        CloudSyncCodecs.extractRedactedLlmProvider(provider),
      );
    }
    for (final server in localConfig.mcpServers) {
      if (server.transport != McpTransportType.http) continue;
      final key = '${CloudSyncCodecs.mcpHttpDocPrefix}${server.id}';
      digests['$ppScope:$key'] = CloudSyncCodecs.stableJsonDigest(
        CloudSyncCodecs.extractRedactedHttpMcp(server),
      );
    }
    digests['$ppScope:${CloudSyncCodecs.semanticSearchDocKey}'] =
        CloudSyncCodecs.stableJsonDigest(
          localConfig.semanticSearch.toPublicJson(),
        );
    digests['$ppScope:${CloudSyncCodecs.providerSelectionDocKey}'] =
        CloudSyncCodecs.stableJsonDigest(
          CloudSyncCodecs.extractProviderSelection(localConfig),
        );

    final prefScope = CloudSyncScope.preferences.id;
    final prefPayload = CloudSyncCodecs.extractSyncablePreferences(localConfig);
    digests['$prefScope:main'] = CloudSyncCodecs.stableJsonDigest({
      'preferences': prefPayload,
      'watermarkImagePath': localConfig.watermarkConfig.imagePath?.trim() ?? '',
    });

    final abScope = CloudSyncScope.agentBundle.id;
    for (final preset in localConfig.presets) {
      if (preset.isBuiltin) continue;
      digests['$abScope:preset:${preset.id}'] =
          CloudSyncCodecs.stableJsonDigest(preset.toJson());
    }
    for (final tool in localConfig.customTools) {
      digests['$abScope:tool:${tool.name}'] = CloudSyncCodecs.stableJsonDigest(
        tool.toJson(),
      );
    }
    for (final skill in localConfig.customSkills) {
      if (skill.isBuiltin) continue;
      digests['$abScope:skill:${skill.id}'] = CloudSyncCodecs.stableJsonDigest({
        'skill': CloudSyncCodecs.encodeCustomSkillDoc(
          skill,
          resourceBlobHashes: const {},
        ),
        'packageId': skill.packageId ?? '',
        'resourcePaths': skill.resourcePaths,
      });
    }
    return digests;
  }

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

  Future<void> _recordLocalConfigChangeImpl(
    AppConfig localConfig, {
    DateTime? nowUtc,
  }) async {
    if (_inFlightSync != null) return;
    final state = await _library.loadCloudSyncState();
    final currentTrack = computeLocalConfigTrackDigests(localConfig);
    final nextDigests = Map<String, String>.from(state.localDocDigests);
    final nextModified = Map<String, String>.from(state.localDocModifiedAt);
    final tsIso = (nowUtc ?? DateTime.now()).toUtc().toIso8601String();
    var mutated = false;

    for (final entry in currentTrack.entries) {
      final compositeKey = entry.key;
      final newDigest = entry.value;
      final prevTracked = nextDigests[compositeKey];
      if (prevTracked == newDigest) continue;

      // 首次初始化本地追踪摘要时，若与上次同步摘要一致，只需补齐追踪基线而不记为新修改。
      final sep = compositeKey.indexOf(':');
      final scopeId = sep > 0 ? compositeKey.substring(0, sep) : '';
      final docKey = sep > 0 ? compositeKey.substring(sep + 1) : '';
      final pushedDigest = state.pushedDocDigests[scopeId]?[docKey];
      nextDigests[compositeKey] = newDigest;
      if (prevTracked != null ||
          (pushedDigest != null && pushedDigest != newDigest) ||
          pushedDigest == null) {
        nextModified[compositeKey] = tsIso;
      }
      mutated = true;
    }

    // 清理已被删除的配置键追踪缓存，避免状态文件无限累积
    final staleKeys = nextDigests.keys
        .where((k) => !currentTrack.containsKey(k))
        .toList(growable: false);
    for (final k in staleKeys) {
      nextDigests.remove(k);
      nextModified.remove(k);
      mutated = true;
    }

    if (!mutated) return;
    await _library.saveCloudSyncState(
      state.copyWith(
        localDocDigests: nextDigests,
        localDocModifiedAt: nextModified,
      ),
    );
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

  static const CloudSyncPreviewPlanner _previewPlanner =
      CloudSyncPreviewPlanner();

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

      final pullJson = await _decodeJsonResponseAsync(pullResp);
      final workerProto = readJsonInt(pullJson, 'protocolVersion', 2);
      final rawCapabilities = pullJson['capabilities'];
      final workerCapabilities = rawCapabilities is List
          ? rawCapabilities.map((e) => e.toString()).toSet()
          : const <String>{};
      final serverTimeUtc = pullJson['serverTime'] is String
          ? DateTime.tryParse(pullJson['serverTime'] as String)?.toUtc()
          : null;
      final clockOffsetMs = CloudSyncMergeEngine.computeClockOffsetMs(
        serverTimeUtc: serverTimeUtc,
        clientNowUtc: DateTime.now().toUtc(),
      );
      final remoteScopesRaw = _normalizeRawScopesMap(pullJson['scopes']);
      final previousPageCursors = <String, ({int revision, String key})>{};
      var nextPageState = _extractNextPageState(
        remoteScopesRaw,
        pullRequest.enabledScopes,
        previousPageCursors,
      );
      var pageCount = 1;

      while (nextPageState.pendingScopes.isNotEmpty) {
        if (pageCount >= CloudSyncPullRequest.maxPullPages) {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          throw const PromptLibrarySyncException(
            '云端拉取分页超过安全上限 (${CloudSyncPullRequest.maxPullPages} 页)，已中止以防止无限循环',
          );
        }
        if (isAuto && usedToday + client.requestCount >= budget) {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          final usedAfter = (await _library.loadCloudSyncState())
              .requestsUsedToday(nowUtc);
          return _previewPlanner.buildBudgetSkippedPlan(
            mode: mode,
            state: state,
            usedToday: usedAfter,
            budget: budget,
            nowUtc: nowUtc,
          );
        }

        pageCount++;
        status('正在分页拉取云端数据 (第 $pageCount 页)...');
        final pendingScopes = nextPageState.pendingScopes;
        previousPageCursors.addAll(nextPageState.pageCursors);

        final pageCursorPayload = nextPageState.pageCursors.isEmpty
            ? null
            : <String, Map<String, Object>>{
                for (final entry in nextPageState.pageCursors.entries)
                  entry.key: {
                    'revision': entry.value.revision,
                    'key': entry.value.key,
                  },
              };
        final nextPullResp = await client.post(
          pullUri,
          headers: _authHeaders(
            config,
            extra: const {'Content-Type': 'application/json'},
          ),
          body: jsonEncode(
            pullRequest.toPayload(
              config.normalizedNamespace,
              pageCursors: pageCursorPayload,
              scopesOverride: pendingScopes,
            ),
          ),
        );
        final nextPullJson = await _decodeJsonResponseAsync(nextPullResp);
        final rawNextScopes = nextPullJson['scopes'];
        if (rawNextScopes is! Map<Object?, Object?>) {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          throw const PromptLibrarySyncException(
            '云端分页拉取响应缺少有效的 scopes 对象，已中止同步预览以避免提交不完整数据',
          );
        }
        final nextScopesRaw = Map<String, dynamic>.from(rawNextScopes);
        final validatedNextScopes = <String, dynamic>{};
        for (final scope in pendingScopes) {
          final rawIncoming = nextScopesRaw[scope.id];
          if (rawIncoming is! Map<Object?, Object?>) {
            await _recordDailyRequests(
              state,
              client.requestCount,
              protocolVersion: workerProto,
            );
            throw PromptLibrarySyncException(
              '云端分页拉取缺少作用域 ${scope.id} 的续页数据，已中止同步预览以避免提交不完整数据',
            );
          }
          final incoming = Map<String, dynamic>.from(rawIncoming);
          final isPromptLibrary = scope == CloudSyncScope.promptLibrary;
          final itemsField = isPromptLibrary ? 'entries' : 'documents';
          final rawItems = incoming[itemsField];
          if (rawItems is! List ||
              rawItems.any((item) => item is! Map<Object?, Object?>)) {
            await _recordDailyRequests(
              state,
              client.requestCount,
              protocolVersion: workerProto,
            );
            throw PromptLibrarySyncException(
              '云端分页拉取作用域 ${scope.id} 缺少有效的 $itemsField 列表，已中止同步预览以避免提交不完整数据',
            );
          }
          if (incoming.containsKey('hasMore') && incoming['hasMore'] is! bool) {
            await _recordDailyRequests(
              state,
              client.requestCount,
              protocolVersion: workerProto,
            );
            throw PromptLibrarySyncException(
              '云端分页拉取作用域 ${scope.id} 的 hasMore 字段格式无效，已中止同步预览',
            );
          }
          validatedNextScopes[scope.id] = incoming;
          final rawExisting = remoteScopesRaw[scope.id];
          if (rawExisting is! Map<Object?, Object?>) {
            remoteScopesRaw[scope.id] = incoming;
          } else {
            remoteScopesRaw[scope.id] = _mergePaginatedScope(
              Map<String, dynamic>.from(rawExisting),
              incoming,
              isPromptLibrary: isPromptLibrary,
            );
          }
        }
        try {
          nextPageState = _extractNextPageState(
            validatedNextScopes,
            pendingScopes,
            previousPageCursors,
          );
        } on PromptLibrarySyncException {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          rethrow;
        }
      }

      await _recordDailyRequests(
        state,
        client.requestCount,
        protocolVersion: workerProto,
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
        workerProtocolVersion: workerProto,
        workerCapabilities: workerCapabilities,
        cursors: pullRequest.cursors,
        remoteScopesRaw: remoteScopesRaw,
        nowUtc: nowUtc,
        clockOffsetMs: clockOffsetMs,
        warnings: warnings,
      );

      return CloudSyncPlan(
        mode: mode,
        items: List.unmodifiable(prepared.items),
        warnings: List.unmodifiable(warnings),
        workerProtocolVersion: workerProto,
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
  ) => CloudSyncTransport.withHttpClient(
    _injectedClient,
    (client) => action(_CountingHttpClient(client)),
  );

  Future<Map<String, dynamic>> _decodeJsonResponseAsync(http.Response resp) =>
      CloudSyncTransport.decodeJsonResponseAsync(resp);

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
    final data = await _decodeJsonResponseAsync(resp);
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
    await _decodeJsonResponseAsync(resp);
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
      DiagnosticLogger.logInfo(
        scope: 'CloudSync',
        operation: 'downloadBlob',
        message: 'missing remote blob: $hash',
      );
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
    if (bytes.length > _maxBlobBytes) {
      throw PromptLibrarySyncException(
        '下载的文件超过 8 MiB 限制 (${hash.substring(0, 8)})',
      );
    }
    final actualHash = await CloudSyncCodecs.sha256BytesAsync(bytes);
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
          'entries': [
            for (final e in promptEntries)
              e.toJson(includeEmptyStyleParams: true),
          ],
        },
      if (documentsByScope.isNotEmpty)
        'documents': {
          for (final entry in documentsByScope.entries)
            entry.key: [for (final d in entry.value) d.toJson()],
        },
    };
    final encodedBody = await jsonEncodeIsolated(payload);
    final resp = await client.post(
      uri,
      headers: _authHeaders(
        config,
        extra: const {'Content-Type': 'application/json'},
      ),
      body: encodedBody,
      timeout: const Duration(seconds: 60),
    );
    final Map<String, dynamic> data;
    try {
      data = await _decodeJsonResponseAsync(resp);
    } on PromptLibrarySyncException catch (e) {
      final hasStyleParamsOnly =
          promptEntries != null &&
          promptEntries.any(
            (r) =>
                !r.isDeleted &&
                r.isStyle &&
                r.prompt.trim().isEmpty &&
                r.prefixPrompt.trim().isEmpty &&
                r.suffixPrompt.trim().isEmpty &&
                r.negativePrompt.trim().isEmpty &&
                r.styleParams != null,
          );
      if (e.statusCode == 400 &&
          hasStyleParamsOnly &&
          e.message.contains('缺少 title 或 prompt')) {
        throw PromptLibrarySyncException(
          '云端 Worker 版本过旧，不支持仅含画风参数的词条同步，请在 cloudflare/prompt-library-sync 目录重新执行 npm run deploy 升级后重试 (${e.message})',
          statusCode: e.statusCode,
        );
      }
      rethrow;
    }
    final out = <String, int>{};
    final scopes = data['scopes'];
    if (scopes is Map<Object?, Object?>) {
      for (final e in scopes.entries) {
        if (e.value case final Map<Object?, Object?> scopeMap) {
          if (scopeMap['revision'] case final num rev) {
            out[e.key.toString()] = rev.toInt();
          }
        }
      }
    }
    return out;
  }

  Future<void> _recordDailyRequests(
    CloudSyncState state,
    int delta, {
    int? protocolVersion,
    String? workerVersion,
    String? workerBuildHash,
  }) async {
    if (delta <= 0 &&
        protocolVersion == null &&
        workerVersion == null &&
        workerBuildHash == null) {
      return;
    }
    final today = CloudSyncState.todayUtcDateKey();
    final nextCount =
        (state.dailyRequestDate == today ? state.dailyRequestCount : 0) + delta;
    await _library.saveCloudSyncState(
      state.copyWith(
        dailyRequestDate: today,
        dailyRequestCount: nextCount,
        lastWorkerProtocolVersion:
            protocolVersion ?? state.lastWorkerProtocolVersion,
        lastWorkerVersion: workerVersion ?? state.lastWorkerVersion,
        lastWorkerBuildHash: workerBuildHash ?? state.lastWorkerBuildHash,
      ),
    );
  }

  Future<String> _resolveSyncCacheRoot() async {
    if (blobCacheRootProvider != null) {
      return blobCacheRootProvider!();
    }
    try {
      return p.join(
        (await getApplicationSupportDirectory()).path,
        'cloud_sync',
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncService',
        operation: 'resolveSyncCacheRoot',
        error: error,
        stackTrace: stackTrace,
      );
      return p.join(Directory.systemTemp.path, 'novelai_harness_cloud_sync');
    }
  }

  Future<String> _saveSyncedBlobFile(
    String category,
    String hash,
    String ext,
    Uint8List bytes,
  ) async {
    final root = await _resolveSyncCacheRoot();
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
    Map<String, _PendingUploadBlobDescriptor> pendingMap, {
    int concurrency = CloudSyncTransport.defaultFileIoConcurrency,
  }) async {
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

    final targets = <({String hash, String path, String ext})>[];
    final seenHashes = <String>{};
    for (final h in hashes) {
      if (pendingMap.containsKey(h) || !seenHashes.add(h)) continue;
      final src = hashToSource[h];
      if (src == null) continue;
      targets.add((hash: h, path: src.path, ext: src.ext));
    }
    if (targets.isEmpty) return;

    final descriptors =
        await CloudSyncTransport.runBounded<
          ({String hash, String path, String ext}),
          _PendingUploadBlobDescriptor?
        >(targets, (target, _) async {
          final f = PathConfinement.resolveConfinedFile(
            target.path,
            canonicalRoots,
          );
          if (f == null) return null;
          try {
            final stat = await f.stat();
            if (stat.type != FileSystemEntityType.file ||
                stat.size <= 0 ||
                stat.size > _maxBlobBytes) {
              return null;
            }
            return _PendingUploadBlobDescriptor(
              hash: target.hash,
              ext: target.ext,
              mimeType: _mimeFromExt(target.ext),
              loadBytes: () async {
                final confined = PathConfinement.resolveConfinedFile(
                  target.path,
                  canonicalRoots,
                );
                if (confined == null) return null;
                try {
                  final bytes = await confined.readAsBytes();
                  if (bytes.isEmpty || bytes.length > _maxBlobBytes) {
                    return null;
                  }
                  return bytes;
                } catch (error, stackTrace) {
                  DiagnosticLogger.logError(
                    scope: 'CloudSyncService',
                    operation: 'readPendingBlobBytes',
                    error: error,
                    stackTrace: stackTrace,
                  );
                  return null;
                }
              },
            );
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'CloudSyncService',
              operation: 'statPendingBlobFile',
              error: error,
              stackTrace: stackTrace,
            );
            return null;
          }
        }, concurrency: concurrency);

    for (final descriptor in descriptors) {
      if (descriptor != null) {
        pendingMap.putIfAbsent(descriptor.hash, () => descriptor);
      }
    }
  }

  Map<String, String> _buildHashToLocalPath(
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) => CloudSyncTransport.buildHashToLocalPath(localPathHashes, hashCache);

  Map<String, PromptPreviewHashCacheEntry> _pruneHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    List<PromptComboEntry> entries, {
    Iterable<PromptInboxItem> inboxItems = const [],
  }) => CloudSyncTransport.prunePreviewHashCache(
    hashCache,
    entries,
    activeInboxItems: inboxItems,
  );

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

  static Map<String, dynamic> _normalizeRawScopesMap(Object? raw) =>
      switch (raw) {
        final Map<Object?, Object?> rawScopes => Map<String, dynamic>.from(
          rawScopes,
        ),
        _ => <String, dynamic>{},
      };

  static ({
    List<CloudSyncScope> pendingScopes,
    Map<String, ({int revision, String key})> pageCursors,
  })
  _extractNextPageState(
    Map<String, dynamic> pageScopesRaw,
    List<CloudSyncScope> requestedScopes,
    Map<String, ({int revision, String key})> previousCursors,
  ) {
    final pendingScopes = <CloudSyncScope>[];
    final nextCursors = <String, ({int revision, String key})>{};
    var pageMadeProgress = false;
    var hasDeferredScope = false;

    for (final scope in requestedScopes) {
      final scopeData = _mapOf(pageScopesRaw[scope.id]);
      final itemsField = scope == CloudSyncScope.promptLibrary
          ? 'entries'
          : 'documents';
      final rawItems = scopeData[itemsField];
      final itemCount = rawItems is List ? rawItems.length : 0;

      if (scopeData['hasMore'] != true) {
        if (scopeData.isNotEmpty) {
          pageMadeProgress = true;
        }
        continue;
      }

      final prev = previousCursors[scope.id];
      final hasRawCursor =
          scopeData.containsKey('nextPageCursor') &&
          scopeData['nextPageCursor'] != null;

      if (!hasRawCursor) {
        // A scope deferred on its first page by the Worker byte budget emits
        // `hasMore: true`, empty items, and omits `nextPageCursor`.
        if (itemCount == 0 && prev == null) {
          hasDeferredScope = true;
          pendingScopes.add(scope);
          continue;
        }
        throw PromptLibrarySyncException('云端同步分页游标格式无效 (${scope.id})');
      }

      final cursorRaw = _mapOf(scopeData['nextPageCursor']);
      final revRaw = cursorRaw['revision'];
      final keyRaw = cursorRaw['key'];
      if (revRaw is! num ||
          revRaw.toInt() != revRaw ||
          revRaw < 0 ||
          keyRaw is! String ||
          keyRaw.isEmpty) {
        throw PromptLibrarySyncException('云端同步分页游标格式无效 (${scope.id})');
      }
      final cursor = (revision: revRaw.toInt(), key: keyRaw);
      final cursorUnchanged =
          prev != null &&
          prev.revision == cursor.revision &&
          prev.key == cursor.key;
      if (cursorUnchanged) {
        // Deferred scope on a subsequent page keeps its previous cursor with 0 items;
        // allowed only if another scope made forward progress on this page.
        if (itemCount > 0) {
          throw PromptLibrarySyncException(
            '云端同步分页游标未推进 (${scope.id})，已中止以防止无限循环',
          );
        }
        hasDeferredScope = true;
      } else {
        pageMadeProgress = true;
      }
      pendingScopes.add(scope);
      nextCursors[scope.id] = cursor;
    }

    if (pendingScopes.isNotEmpty && hasDeferredScope && !pageMadeProgress) {
      throw const PromptLibrarySyncException('云端同步分页游标未推进，已中止以防止无限循环');
    }

    return (pendingScopes: pendingScopes, pageCursors: nextCursors);
  }

  static Map<String, dynamic> _mergePaginatedScope(
    Map<String, dynamic> existing,
    Map<String, dynamic> incoming, {
    required bool isPromptLibrary,
  }) {
    final itemsField = isPromptLibrary ? 'entries' : 'documents';
    final keyField = isPromptLibrary ? 'id' : 'docKey';
    final mergedByKey = <String, Map<String, dynamic>>{};
    final passthrough = <Object?>[];

    void appendItems(Object? rawList) {
      if (rawList is! List) return;
      for (final item in rawList) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final key = map[keyField];
          if (key is String && key.isNotEmpty) {
            mergedByKey[key] = map;
          } else {
            passthrough.add(map);
          }
        }
      }
    }

    appendItems(existing[itemsField]);
    appendItems(incoming[itemsField]);

    final existingRev = readJsonInt(existing, 'revision');
    final incomingRev = readJsonInt(incoming, 'revision');
    final merged = Map<String, dynamic>.from(existing)
      ..['revision'] = incomingRev > existingRev ? incomingRev : existingRev
      ..['unchanged'] = false
      ..['hasMore'] = incoming['hasMore'] == true
      ..[itemsField] = <Object?>[...mergedByKey.values, ...passthrough];
    if (incoming.containsKey('nextPageCursor')) {
      merged['nextPageCursor'] = incoming['nextPageCursor'];
    } else {
      merged.remove('nextPageCursor');
    }
    return merged;
  }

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
