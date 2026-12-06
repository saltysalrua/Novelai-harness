import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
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
/// 免费额度防爆保障：
/// - 单次同步通过 POST /api/v2/sync/pull + POST /api/v2/sync/push 合并所有已勾选模块
/// - 无本地及远端变动时仅消耗 1 次 Worker 请求与极少 D1 行读
/// - 全模块二进制共享 1 次 POST /api/blobs/check，按 SHA-256 全局去重
/// - 自动同步内置每日请求预算软上限，达标立即熔断零请求返回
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
      await _recordDailyRequests(state, client.requestCount, protocolVersion: health.protocolVersion);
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

  /// 执行全域云同步（单飞锁防并发重入）
  Future<CloudSyncResult> sync(
    CloudSyncConfig config, {
    required CloudSyncLocalAdapter adapter,
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    bool isAuto = false,
    void Function(String stage)? onStatus,
  }) {
    final active = _inFlightSync;
    if (active != null) return active;
    return _inFlightSync = _performSync(
      config,
      adapter: adapter,
      mode: mode,
      isAuto: isAuto,
      onStatus: onStatus,
    ).whenComplete(() => _inFlightSync = null);
  }

  Future<CloudSyncResult> _performSync(
    CloudSyncConfig config, {
    required CloudSyncLocalAdapter adapter,
    required PromptLibrarySyncMode mode,
    required bool isAuto,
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

    // 自动同步触达每日预算软上限时立即熔断，零网络请求返回
    if (isAuto && usedToday >= budget) {
      return CloudSyncResult(
        mode: mode,
        scopes: const {},
        uploadedBlobs: 0,
        downloadedBlobs: 0,
        httpRequests: 0,
        dailyRequestsUsed: usedToday,
        dailyRequestBudget: budget,
        workerProtocolVersion: state.lastWorkerProtocolVersion,
        skippedByBudget: true,
        warnings: ['今日自动同步请求已达上限 ($usedToday/$budget)，已暂停自动同步以保护免费额度'],
        syncedAt: DateTime.now().toUtc(),
      );
    }

    return _withClient((client) async {
      final enabledList = CloudSyncScope.orderedAll
          .where(config.isScopeEnabled)
          .toList(growable: false);

      // 1. 尝试调用 v2 批量拉取接口 (单次 HTTP 请求检查全部已选模块)
      status('正在批量检查云端变更...');
      final pullUri = config.resolveApiUri('/api/v2/sync/pull')!;
      final cursors = <String, int>{};
      final fullScopes = <String>[];
      for (final scope in enabledList) {
        final rev = state.scopeRevisions[scope.id];
        if (mode == PromptLibrarySyncMode.forcePull ||
            rev == null ||
            rev <= 0) {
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

      // 兼容旧版 v1 Worker：优雅回退并提醒升级
      if (pullResp.statusCode == 404) {
        return _fallbackLegacyV1Sync(
          config: config,
          adapter: adapter,
          mode: mode,
          state: state,
          initialRequests: client.requestCount,
          status: status,
        );
      }

      final pullJson = _decodeJsonResponse(pullResp);
      final workerProto = (pullJson['protocolVersion'] as num?)?.toInt() ?? 2;
      final remoteScopesRaw = pullJson['scopes'] is Map
          ? Map<String, dynamic>.from(pullJson['scopes'] as Map)
          : <String, dynamic>{};

      final nowUtc = DateTime.now().toUtc();
      final warnings = <String>[];
      final scopeSummaries = <CloudSyncScope, CloudSyncScopeSummary>{};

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

      // 各模块延迟应用回调（等所有必要 Blob 下载完成后统一落盘）
      final neededDownloadBlobs = <String, String>{}; // hash -> extHint
      final postDownloadApplies = <Future<void> Function(Map<String, Uint8List>)>[];
      var workingConfig = adapter.readConfig();
      var configChanged = false;
      var promptLibraryChanged = false;
      var inboxChanged = false;
      var sessionsChanged = false;
      var ledgerChanged = false;
      var vectorsChanged = false;

      // -------------------- A. 词库 (prompt_library) --------------------
      if (config.isScopeEnabled(CloudSyncScope.promptLibrary)) {
        final remoteScope = _mapOf(remoteScopesRaw[CloudSyncScope.promptLibrary.id]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final unchanged = remoteScope['unchanged'] == true;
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

        final prevPromptDigests = Map<String, String>.from(
          nextDigests[CloudSyncScope.promptLibrary.id] ?? const {},
        );
        final currentPromptDigests = <String, String>{};
        for (final entry in localEntries) {
          final rec = RemotePromptEntryRecord.fromLocalEntry(
            entry,
            previewHash: localPreviewById[entry.id]?.hash,
            previewExt: localPreviewById[entry.id]?.ext,
            pathHashes: localPathHashes,
          );
          currentPromptDigests[entry.id] = CloudSyncCodecs.stableJsonDigest(
            rec.toJson(),
          );
        }

        if (mode == PromptLibrarySyncMode.forcePush) {
          final allRecords = [
            for (final e in localEntries)
              RemotePromptEntryRecord.fromLocalEntry(
                e,
                previewHash: localPreviewById[e.id]?.hash,
                previewExt: localPreviewById[e.id]?.ext,
                pathHashes: localPathHashes,
              ),
          ];
          pendingPromptPushEntries = allRecords;
          promptPushRequested = true;
          await _collectFileBlobsForHashes(
            allRecords.expand((r) => r.allReferencedImageHashes),
            localPathHashes,
            pendingUploadBlobs,
          );
          nextRevisions[CloudSyncScope.promptLibrary.id] = remoteRev;
          nextDigests[CloudSyncScope.promptLibrary.id] = currentPromptDigests;
          scopeSummaries[CloudSyncScope.promptLibrary] = CloudSyncScopeSummary(
            scope: CloudSyncScope.promptLibrary,
            pushed: allRecords.length,
            revision: remoteRev,
          );
          postDownloadApplies.add((_) async {
            await _library.saveSyncState(
              PromptLibrarySyncState(
                lastSyncAt: nowUtc,
                lastRevision: nextRevisions[CloudSyncScope.promptLibrary.id] ?? remoteRev,
                tombstones: const {},
                previewHashCache: _pruneHashCache(hashCache, localEntries),
              ),
            );
          });
        } else if (mode == PromptLibrarySyncMode.forcePull) {
          final activeRemote = remoteRecords
              .where((r) => !r.isDeleted)
              .toList(growable: false);
          final remoteTombs = <String, DateTime>{
            for (final r in remoteRecords)
              if (r.isDeleted) r.id: r.deletedAt!,
          };
          for (final r in activeRemote) {
            for (final h in r.allReferencedImageHashes) {
              if (!hashToLocalPath.containsKey(h)) {
                neededDownloadBlobs.putIfAbsent(
                  h,
                  () => r.extHintForHash(h) ?? 'png',
                );
              }
            }
          }
          nextRevisions[CloudSyncScope.promptLibrary.id] = remoteRev;
          scopeSummaries[CloudSyncScope.promptLibrary] = CloudSyncScopeSummary(
            scope: CloudSyncScope.promptLibrary,
            pulled: activeRemote.length,
            deletedLocal: localEntries.length,
            revision: remoteRev,
          );
          promptLibraryChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final pathMap = Map<String, String>.from(hashToLocalPath);
            for (final h in activeRemote.expand((r) => r.allReferencedImageHashes).toSet()) {
              if (pathMap.containsKey(h)) continue;
              final bytes = downloadedMap[h];
              if (bytes == null || bytes.isEmpty) continue;
              final ext = _detectExt(bytes, neededDownloadBlobs[h]);
              final saved = await _library.savePreviewImageBytes(bytes, extension: ext);
              if (saved != null) {
                pathMap[h] = saved;
                _recordHashCache(hashCache, saved, h, ext);
              }
            }
            final finalEntries = [
              for (final r in activeRemote)
                r.toLocalEntry(
                  previewImagePath: r.previewHash != null ? pathMap[r.previewHash!] : null,
                  resolveImagePath: (h) => pathMap[h],
                ),
            ];
            nextDigests[CloudSyncScope.promptLibrary.id] = {
              for (final r in activeRemote)
                r.id: CloudSyncCodecs.stableJsonDigest(r.toJson()),
            };
            await _library.applySyncOutcome(
              entries: finalEntries,
              syncState: PromptLibrarySyncState(
                lastSyncAt: nowUtc,
                lastRevision: remoteRev,
                tombstones: remoteTombs,
                previewHashCache: _pruneHashCache(hashCache, finalEntries),
              ),
            );
          });
        } else {
          // merge 模式
          if (unchanged && remoteRecords.isEmpty) {
            // 远端无变化：仅比较本地摘要与本地墓碑，零增量拉取
            final localToPush = <RemotePromptEntryRecord>[];
            var deletedRemote = 0;
            for (final entry in localEntries) {
              if (prevPromptDigests[entry.id] != currentPromptDigests[entry.id]) {
                localToPush.add(
                  RemotePromptEntryRecord.fromLocalEntry(
                    entry,
                    previewHash: localPreviewById[entry.id]?.hash,
                    previewExt: localPreviewById[entry.id]?.ext,
                    pathHashes: localPathHashes,
                  ),
                );
              }
            }
            for (final tEntry in legacyState.tombstones.entries) {
              if (prevPromptDigests.containsKey(tEntry.key)) {
                localToPush.add(
                  RemotePromptEntryRecord.tombstone(
                    id: tEntry.key,
                    deletedAt: tEntry.value,
                  ),
                );
                deletedRemote++;
              }
            }
            if (localToPush.isNotEmpty) {
              pendingPromptPushEntries = localToPush;
              promptPushRequested = true;
              await _collectFileBlobsForHashes(
                localToPush
                    .where((e) => !e.isDeleted)
                    .expand((e) => e.allReferencedImageHashes),
                localPathHashes,
                pendingUploadBlobs,
              );
              nextDigests[CloudSyncScope.promptLibrary.id] = currentPromptDigests;
            }
            nextRevisions[CloudSyncScope.promptLibrary.id] = remoteRev;
            scopeSummaries[CloudSyncScope.promptLibrary] = CloudSyncScopeSummary(
              scope: CloudSyncScope.promptLibrary,
              pushed: localToPush.where((e) => !e.isDeleted).length,
              deletedRemote: deletedRemote,
              revision: remoteRev,
              unchanged: localToPush.isEmpty,
            );
          } else {
            // 远端有变化：计算增量或全量双向合并计划
            final plan = planPromptLibraryMerge(
              localEntries: localEntries,
              localImageHashes: localPreviewById,
              localPathHashes: localPathHashes,
              localTombstones: legacyState.tombstones,
              remoteRecords: remoteRecords,
            );
            // 若本次是增量拉取（remoteRev > cursor 且使用了 cursor），仅对本地确实相对上次有修改的条目推送，
            // 防止增量 pull 未包含的未变动本地条目被 plan 当成“仅本地存在”全量重推！
            final usedIncrementalCursor = cursors.containsKey(
              CloudSyncScope.promptLibrary.id,
            );
            final remoteIds = {for (final r in remoteRecords) r.id};
            final filteredPush = usedIncrementalCursor
                ? plan.toPush
                      .where(
                        (r) =>
                            remoteIds.contains(r.id) ||
                            r.isDeleted ||
                            prevPromptDigests[r.id] != currentPromptDigests[r.id],
                      )
                      .toList(growable: false)
                : plan.toPush;

            if (filteredPush.isNotEmpty) {
              pendingPromptPushEntries = filteredPush;
              promptPushRequested = true;
              await _collectFileBlobsForHashes(
                filteredPush
                    .where((e) => !e.isDeleted)
                    .expand((e) => e.allReferencedImageHashes),
                localPathHashes,
                pendingUploadBlobs,
              );
            }

            final needImgs = [...plan.pulledActive, ...plan.repairPreview];
            for (final r in needImgs) {
              for (final h in r.allReferencedImageHashes) {
                if (!hashToLocalPath.containsKey(h)) {
                  neededDownloadBlobs.putIfAbsent(
                    h,
                    () => r.extHintForHash(h) ?? 'png',
                  );
                }
              }
            }

            nextRevisions[CloudSyncScope.promptLibrary.id] = remoteRev;
            final pushedActive = filteredPush.where((e) => !e.isDeleted).length;
            scopeSummaries[CloudSyncScope.promptLibrary] = CloudSyncScopeSummary(
              scope: CloudSyncScope.promptLibrary,
              pushed: pushedActive,
              pulled: plan.pulledActive.length,
              deletedLocal: plan.deletedLocalIds.length,
              deletedRemote: plan.deletedRemoteCount,
              revision: remoteRev,
              unchanged:
                  pushedActive == 0 &&
                  plan.pulledActive.isEmpty &&
                  plan.deletedLocalIds.isEmpty &&
                  plan.deletedRemoteCount == 0 &&
                  plan.repairPreview.isEmpty,
            );

            if (plan.pulledActive.isNotEmpty ||
                plan.repairPreview.isNotEmpty ||
                plan.deletedLocalIds.isNotEmpty ||
                filteredPush.isNotEmpty) {
              promptLibraryChanged =
                  plan.pulledActive.isNotEmpty ||
                  plan.repairPreview.isNotEmpty ||
                  plan.deletedLocalIds.isNotEmpty;
              postDownloadApplies.add((downloadedMap) async {
                final pathMap = Map<String, String>.from(hashToLocalPath);
                for (final h in needImgs.expand((r) => r.allReferencedImageHashes).toSet()) {
                  if (pathMap.containsKey(h)) continue;
                  final bytes = downloadedMap[h];
                  if (bytes == null || bytes.isEmpty) continue;
                  final ext = _detectExt(bytes, neededDownloadBlobs[h]);
                  final saved = await _library.savePreviewImageBytes(bytes, extension: ext);
                  if (saved != null) {
                    pathMap[h] = saved;
                    _recordHashCache(hashCache, saved, h, ext);
                  }
                }
                final pulledById = {for (final r in plan.pulledActive) r.id: r};
                final repairById = {for (final r in plan.repairPreview) r.id: r};
                final merged = <PromptComboEntry>[];
                final existingIds = <String>{};
                for (final local in localEntries) {
                  if (plan.deletedLocalIds.contains(local.id)) continue;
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
                        series: hydrated.series.isNotEmpty ? hydrated.series : local.series,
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
                final newFromRemote = plan.pulledActive
                    .where((r) => !existingIds.contains(r.id))
                    .toList()
                  ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                final prepended = [
                  for (final r in newFromRemote)
                    r.toLocalEntry(
                      previewImagePath: r.previewHash != null ? pathMap[r.previewHash!] : null,
                      resolveImagePath: (h) => pathMap[h],
                    ),
                ];
                final finalEntries = [...prepended, ...merged];
                final finalPathHashes = await _collectLocalPathHashes(
                  finalEntries.expand((e) => e.managedImagePaths).toSet(),
                  hashCache,
                );
                nextDigests[CloudSyncScope.promptLibrary.id] = {
                  for (final e in finalEntries)
                    e.id: CloudSyncCodecs.stableJsonDigest(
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
                    ),
                };
                await _library.applySyncOutcome(
                  entries: finalEntries,
                  syncState: PromptLibrarySyncState(
                    lastSyncAt: nowUtc,
                    lastRevision: nextRevisions[CloudSyncScope.promptLibrary.id] ?? remoteRev,
                    tombstones: plan.nextTombstones,
                    previewHashCache: _pruneHashCache(hashCache, finalEntries),
                  ),
                );
              });
            }
          }
        }
      }

      // -------------------- B. 词库待整理区 (prompt_inbox) --------------------
      if (config.isScopeEnabled(CloudSyncScope.promptInbox)) {
        final scopeId = CloudSyncScope.promptInbox.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final usedCursor = cursors.containsKey(scopeId);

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
          final doc = CloudSyncDocumentRecord(
            docKey: item.id,
            payload: payload,
            blobHashes: imgInfo != null ? [imgInfo.hash] : const [],
            updatedAt: item.updatedAt.toUtc(),
          );
          localDocs[item.id] = doc;
          currentDigests[item.id] = CloudSyncCodecs.stableJsonDigest(payload);
        }

        final mergePlan = _planDocumentScopeMerge(
          mode: mode,
          usedCursor: usedCursor,
          localDocs: localDocs,
          localDigests: currentDigests,
          prevDigests: nextDigests[scopeId] ?? const {},
          localTombstones: nextTombstones[scopeId] ?? const {},
          remoteDocs: remoteDocs,
        );

        if (mergePlan.toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = mergePlan.toPush;
          await _collectFileBlobsForHashes(
            mergePlan.toPush.expand((d) => d.blobHashes),
            localPathHashes,
            pendingUploadBlobs,
          );
        }
        for (final doc in mergePlan.pulledActive) {
          final h = doc.payload['imageHash'] as String?;
          if (h != null && h.length == 64 && !hashToLocalPath.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(
              h,
              () => (doc.payload['imageExt'] as String?) ?? 'png',
            );
          }
        }

        nextRevisions[scopeId] = remoteRev;
        nextTombstones[scopeId] = mergePlan.nextTombstones;
        scopeSummaries[CloudSyncScope.promptInbox] = CloudSyncScopeSummary(
          scope: CloudSyncScope.promptInbox,
          pushed: mergePlan.toPush.where((d) => !d.isDeleted).length,
          pulled: mergePlan.pulledActive.length,
          deletedLocal: mergePlan.deletedLocalKeys.length,
          deletedRemote: mergePlan.deletedRemoteCount,
          revision: remoteRev,
          unchanged: mergePlan.isNoop,
        );

        if (mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = currentDigests;
        } else if (mergePlan.pulledActive.isNotEmpty ||
            mergePlan.deletedLocalKeys.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          inboxChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final pathMap = Map<String, String>.from(hashToLocalPath);
            for (final doc in mergePlan.pulledActive) {
              final h = doc.payload['imageHash'] as String?;
              if (h == null || h.length != 64 || pathMap.containsKey(h)) continue;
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

            final pulledMap = {for (final d in mergePlan.pulledActive) d.docKey: d};
            final finalItems = <PromptInboxItem>[];
            final seenIds = <String>{};
            if (mode != PromptLibrarySyncMode.forcePull) {
              for (final local in localInbox) {
                if (mergePlan.deletedLocalKeys.contains(local.id)) continue;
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
            }
            for (final d in mergePlan.pulledActive) {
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
            nextDigests[scopeId] = {
              for (final item in finalItems)
                item.id: CloudSyncCodecs.stableJsonDigest(
                  CloudSyncCodecs.encodeInboxItem(
                    item,
                    imageHash: item.imagePath != null
                        ? localPathHashes[item.imagePath!.trim()]?.hash ??
                              pulledMap[item.id]?.payload['imageHash'] as String?
                        : null,
                    imageExt: item.imagePath != null
                        ? localPathHashes[item.imagePath!.trim()]?.ext ??
                              pulledMap[item.id]?.payload['imageExt'] as String?
                        : null,
                  ),
                ),
            };
          });
        } else if (mergePlan.toPush.isNotEmpty) {
          nextDigests[scopeId] = currentDigests;
        }
      }

      // -------------------- C. 通用偏好 & 默认参数 (preferences) --------------------
      if (config.isScopeEnabled(CloudSyncScope.preferences)) {
        final scopeId = CloudSyncScope.preferences.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final remoteDoc = remoteDocs.where((d) => d.docKey == 'main').firstOrNull;

        String? wmHash;
        String? wmExt;
        CloudPendingBlob? wmBlob;
        final wmPath = workingConfig.watermarkConfig.imagePath?.trim();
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
          workingConfig,
          watermarkImageHash: wmHash,
          watermarkImageExt: wmExt,
        );
        final localDigest = CloudSyncCodecs.stableJsonDigest(localPayload);
        final prevDigest = (nextDigests[scopeId] ?? const {})['main'];
        final localChanged = prevDigest != localDigest;
        final localUpdatedAt = localChanged
            ? nowUtc
            : (DateTime.tryParse(nextUpdatedAt['$scopeId:main'] ?? '')?.toUtc() ??
                  state.lastSyncAt ??
                  DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));

        final decision = _decideSingletonDoc(
          mode: mode,
          localDigest: localDigest,
          prevDigest: prevDigest,
          localUpdatedAt: localUpdatedAt,
          remoteDoc: remoteDoc,
        );

        nextRevisions[scopeId] = remoteRev;
        if (decision == _SingletonDecision.push) {
          pendingPushDocs[scopeId] = [
            CloudSyncDocumentRecord(
              docKey: 'main',
              payload: localPayload,
              blobHashes: wmHash != null ? [wmHash] : const [],
              updatedAt: nowUtc,
            ),
          ];
          if (wmBlob != null) {
            pendingUploadBlobs[wmBlob.hash] = wmBlob;
          }
          nextDigests[scopeId] = {'main': localDigest};
          nextUpdatedAt['$scopeId:main'] = nowUtc.toIso8601String();
          scopeSummaries[CloudSyncScope.preferences] = CloudSyncScopeSummary(
            scope: CloudSyncScope.preferences,
            pushed: 1,
            revision: remoteRev,
          );
        } else if (decision == _SingletonDecision.pull &&
            remoteDoc != null &&
            !remoteDoc.isDeleted) {
          final remoteWmHash =
              (remoteDoc.payload['watermarkConfig'] is Map)
              ? (remoteDoc.payload['watermarkConfig']['imageHash'] as String?)
              : null;
          final remoteWmExt =
              (remoteDoc.payload['watermarkConfig'] is Map)
              ? (remoteDoc.payload['watermarkConfig']['imageExt'] as String?)
              : null;
          if (remoteWmHash != null &&
              remoteWmHash.length == 64 &&
              remoteWmHash != wmHash) {
            neededDownloadBlobs.putIfAbsent(
              remoteWmHash,
              () => remoteWmExt ?? 'png',
            );
          }
          configChanged = true;
          scopeSummaries[CloudSyncScope.preferences] = CloudSyncScopeSummary(
            scope: CloudSyncScope.preferences,
            pulled: 1,
            revision: remoteRev,
          );
          postDownloadApplies.add((downloadedMap) async {
            String? savedWmPath;
            Uint8List? savedWmBytes;
            if (remoteWmHash != null && remoteWmHash.length == 64) {
              if (remoteWmHash == wmHash && wmPath != null) {
                savedWmPath = wmPath;
                savedWmBytes = wmBlob?.bytes;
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
            nextUpdatedAt['$scopeId:main'] = remoteDoc.updatedAt.toIso8601String();
          });
        } else {
          scopeSummaries[CloudSyncScope.preferences] = CloudSyncScopeSummary(
            scope: CloudSyncScope.preferences,
            revision: remoteRev,
            unchanged: true,
          );
        }
      }

      // -------------------- D. Agent 预设 / 工具 / 技能包 (agent_bundle) --------------------
      if (config.isScopeEnabled(CloudSyncScope.agentBundle)) {
        final scopeId = CloudSyncScope.agentBundle.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final usedCursor = cursors.containsKey(scopeId);
        final skillPkgSvc = adapter.skillPackageService;

        final localDocs = <String, CloudSyncDocumentRecord>{};
        final currentDigests = <String, String>{};
        final localSkillBlobs = <String, CloudPendingBlob>{};
        final prevDigests = nextDigests[scopeId] ?? const <String, String>{};

        for (final preset in workingConfig.presets) {
          if (preset.isBuiltin) continue;
          final key = 'preset:${preset.id}';
          final payload = preset.toJson();
          final digest = CloudSyncCodecs.stableJsonDigest(payload);
          final changed = prevDigests[key] != digest;
          final ts = changed
              ? nowUtc
              : (DateTime.tryParse(nextUpdatedAt['$scopeId:$key'] ?? '')?.toUtc() ??
                    state.lastSyncAt ??
                    nowUtc);
          localDocs[key] = CloudSyncDocumentRecord(
            docKey: key,
            payload: payload,
            updatedAt: ts,
          );
          currentDigests[key] = digest;
        }

        for (final tool in workingConfig.customTools) {
          final key = 'tool:${tool.name}';
          final payload = tool.toJson();
          final digest = CloudSyncCodecs.stableJsonDigest(payload);
          final changed = prevDigests[key] != digest;
          final ts = changed
              ? nowUtc
              : (DateTime.tryParse(nextUpdatedAt['$scopeId:$key'] ?? '')?.toUtc() ??
                    state.lastSyncAt ??
                    nowUtc);
          localDocs[key] = CloudSyncDocumentRecord(
            docKey: key,
            payload: payload,
            updatedAt: ts,
          );
          currentDigests[key] = digest;
        }

        for (final skill in workingConfig.customSkills) {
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
                  final ext = p.extension(relPath).replaceAll('.', '').toLowerCase();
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
              : (DateTime.tryParse(nextUpdatedAt['$scopeId:$key'] ?? '')?.toUtc() ??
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

        // 自动检测本地已删除项并记录墓碑（对比 prevDigests）
        final effectiveTombs = Map<String, DateTime>.from(
          nextTombstones[scopeId] ?? const {},
        );
        for (final prevKey in prevDigests.keys) {
          if (!localDocs.containsKey(prevKey) && !effectiveTombs.containsKey(prevKey)) {
            effectiveTombs[prevKey] = nowUtc;
          }
        }
        for (final activeKey in localDocs.keys) {
          effectiveTombs.remove(activeKey);
        }

        final mergePlan = _planDocumentScopeMerge(
          mode: mode,
          usedCursor: usedCursor,
          localDocs: localDocs,
          localDigests: currentDigests,
          prevDigests: prevDigests,
          localTombstones: effectiveTombs,
          remoteDocs: remoteDocs,
        );

        if (mergePlan.toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = mergePlan.toPush;
          for (final d in mergePlan.toPush) {
            nextUpdatedAt['$scopeId:${d.docKey}'] = d.updatedAt.toIso8601String();
            for (final h in d.blobHashes) {
              final blob = localSkillBlobs[h];
              if (blob != null) pendingUploadBlobs[h] = blob;
            }
          }
        }

        for (final doc in mergePlan.pulledActive) {
          if (!doc.docKey.startsWith('skill:')) continue;
          for (final h in doc.blobHashes) {
            if (!localSkillBlobs.containsKey(h)) {
              neededDownloadBlobs.putIfAbsent(h, () => 'bin');
            }
          }
        }

        nextRevisions[scopeId] = remoteRev;
        nextTombstones[scopeId] = mergePlan.nextTombstones;
        scopeSummaries[CloudSyncScope.agentBundle] = CloudSyncScopeSummary(
          scope: CloudSyncScope.agentBundle,
          pushed: mergePlan.toPush.where((d) => !d.isDeleted).length,
          pulled: mergePlan.pulledActive.length,
          deletedLocal: mergePlan.deletedLocalKeys.length,
          deletedRemote: mergePlan.deletedRemoteCount,
          revision: remoteRev,
          unchanged: mergePlan.isNoop,
        );

        if (mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = currentDigests;
        } else if (mergePlan.pulledActive.isNotEmpty ||
            mergePlan.deletedLocalKeys.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          configChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final customPresetsMap = <String, AgentPreset>{
              if (mode != PromptLibrarySyncMode.forcePull)
                for (final pItem in workingConfig.presets)
                  if (!pItem.isBuiltin &&
                      !mergePlan.deletedLocalKeys.contains('preset:${pItem.id}'))
                    pItem.id: pItem,
            };
            final customToolsMap = <String, CustomAgentTool>{
              if (mode != PromptLibrarySyncMode.forcePull)
                for (final tItem in workingConfig.customTools)
                  if (!mergePlan.deletedLocalKeys.contains('tool:${tItem.name}'))
                    tItem.name: tItem,
            };
            final customSkillsMap = <String, Skill>{
              if (mode != PromptLibrarySyncMode.forcePull)
                for (final sItem in workingConfig.customSkills)
                  if (!sItem.isBuiltin &&
                      !mergePlan.deletedLocalKeys.contains('skill:${sItem.id}'))
                    sItem.id: sItem,
            };

            final updatedDigests = Map<String, String>.from(
              mode == PromptLibrarySyncMode.forcePull ? const {} : currentDigests,
            );
            for (final k in mergePlan.deletedLocalKeys) {
              updatedDigests.remove(k);
            }

            for (final doc in mergePlan.pulledActive) {
              updatedDigests[doc.docKey] = CloudSyncCodecs.stableJsonDigest(doc.payload);
              nextUpdatedAt['$scopeId:${doc.docKey}'] = doc.updatedAt.toIso8601String();
              if (doc.docKey.startsWith('preset:')) {
                try {
                  final parsed = AgentPreset.fromJson(doc.payload).copyWith(isBuiltin: false);
                  customPresetsMap[parsed.id] = parsed;
                } catch (_) {}
              } else if (doc.docKey.startsWith('tool:')) {
                try {
                  final parsed = CloudSyncCodecs.decodeCustomToolDoc(doc.payload);
                  customToolsMap[parsed.name] = parsed;
                } catch (_) {}
              } else if (doc.docKey.startsWith('skill:')) {
                try {
                  final decoded = CloudSyncCodecs.decodeCustomSkillDoc(doc.payload);
                  var skill = decoded.skill;
                  if (skillPkgSvc != null && decoded.resourceBlobHashes.isNotEmpty) {
                    final files = <String, Uint8List>{
                      'SKILL.md': Uint8List.fromList(utf8.encode(skill.toSkillMd())),
                    };
                    for (final e in decoded.resourceBlobHashes.entries) {
                      final bytes = downloadedMap[e.value] ?? localSkillBlobs[e.value]?.bytes;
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

            workingConfig = workingConfig.copyWith(
              presets: CloudSyncCodecs.mergeCustomPresets(
                currentPresets: workingConfig.presets,
                incomingCustomPresets: customPresetsMap.values.toList(growable: false),
              ),
              customTools: customToolsMap.values.toList(growable: false),
              customSkills: customSkillsMap.values.toList(growable: false),
            );
            nextDigests[scopeId] = updatedDigests;
          });
        } else if (mergePlan.toPush.isNotEmpty) {
          nextDigests[scopeId] = currentDigests;
        }
      }

      // -------------------- E. Token 账单账本 (usage_ledger) --------------------
      if (config.isScopeEnabled(CloudSyncScope.usageLedger) &&
          adapter.usageLedger != null) {
        final scopeId = CloudSyncScope.usageLedger.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final ledger = adapter.usageLedger!;
        final localBuckets = ledger.exportMonthlyBuckets();
        final prevDigests = nextDigests[scopeId] ?? const <String, String>{};

        // 1. 分离内联月度桶与 Blob 压缩月度桶（大月份自动走 gzip Blob 规避 512 KiB 行限制）
        final inlineRemoteBuckets = <String, Map<String, dynamic>>{};
        final remoteBlobDocs = <String, CloudSyncDocumentRecord>{};
        final remoteDigests = <String, String>{};
        for (final doc in remoteDocs) {
          if (doc.isDeleted || !doc.docKey.startsWith('month:')) continue;
          final month = doc.docKey.substring('month:'.length);
          if (doc.payload['inline'] == false) {
            final archHash = doc.payload['archiveBlobHash'] as String?;
            final contentDigest = doc.payload['contentDigest'] as String?;
            if (contentDigest != null && contentDigest.isNotEmpty) {
              remoteDigests[doc.docKey] = contentDigest;
            }
            if (archHash != null && archHash.length == 64) {
              remoteBlobDocs[month] = doc;
              neededDownloadBlobs.putIfAbsent(archHash, () => 'gz');
            }
          } else {
            inlineRemoteBuckets[month] = doc.payload;
            remoteDigests[doc.docKey] = CloudSyncCodecs.stableJsonDigest(
              doc.payload,
            );
          }
        }

        var pulledRecords = 0;
        if (inlineRemoteBuckets.isNotEmpty ||
            (mode == PromptLibrarySyncMode.forcePull &&
                remoteBlobDocs.isEmpty)) {
          pulledRecords = await ledger.mergeMonthlyBuckets(
            inlineRemoteBuckets,
            replaceAll: mode == PromptLibrarySyncMode.forcePull,
          );
          if (pulledRecords > 0 || mode == PromptLibrarySyncMode.forcePull) {
            ledgerChanged = true;
          }
        }

        // 2. 合并后重新导出本地月度桶，仅推送与远端/上次指纹不同的月份（超 128 KiB 自动 gzip 走 Blob）
        final mergedBuckets = mode == PromptLibrarySyncMode.forcePush
            ? localBuckets
            : ledger.exportMonthlyBuckets();
        final toPushMonths = <CloudSyncDocumentRecord>[];
        final nextMonthDigests = <String, String>{};
        for (final entry in mergedBuckets.entries) {
          final key = 'month:${entry.key}';
          final digest = CloudSyncCodecs.stableJsonDigest(entry.value);
          nextMonthDigests[key] = digest;
          if (mode == PromptLibrarySyncMode.forcePull) continue;
          final changedFromPrev = prevDigests[key] != digest;
          final differsFromRemote =
              remoteDigests.containsKey(key) && remoteDigests[key] != digest;
          if (mode == PromptLibrarySyncMode.forcePush ||
              changedFromPrev ||
              differsFromRemote) {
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
        if (toPushMonths.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = toPushMonths;
        }

        // 3. 若远端有 gzip Blob 压缩的大月份，待统一下载完成后解压合入本地账本
        if (remoteBlobDocs.isNotEmpty) {
          ledgerChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final unpackedBuckets = <String, Map<String, dynamic>>{};
            for (final entry in remoteBlobDocs.entries) {
              final archHash = entry.value.payload['archiveBlobHash'] as String?;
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
                {...inlineRemoteBuckets, ...unpackedBuckets},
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

        nextRevisions[scopeId] = remoteRev;
        nextDigests[scopeId] = nextMonthDigests;
        final pulledMonthsCount =
            (pulledRecords > 0 ? inlineRemoteBuckets.length : 0) +
            remoteBlobDocs.length;
        scopeSummaries[CloudSyncScope.usageLedger] = CloudSyncScopeSummary(
          scope: CloudSyncScope.usageLedger,
          pushed: toPushMonths.length,
          pulled: pulledMonthsCount,
          revision: remoteRev,
          unchanged: toPushMonths.isEmpty && pulledMonthsCount == 0,
        );
      }

      // -------------------- F. 供应商/MCP/语义搜索档案 + 可选 E2EE 密钥 (provider_profiles) --------------------
      if (config.isScopeEnabled(CloudSyncScope.providerProfiles)) {
        final scopeId = CloudSyncScope.providerProfiles.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final remoteProfilesDoc = remoteDocs
            .where((d) => d.docKey == 'profiles')
            .firstOrNull;
        final remoteSecretsDoc = remoteDocs
            .where((d) => d.docKey == 'secrets_e2ee')
            .firstOrNull;

        final localProfiles = CloudSyncCodecs.extractRedactedProviderProfiles(
          workingConfig,
        );
        final localProfilesDigest = CloudSyncCodecs.stableJsonDigest(localProfiles);
        final prevProfilesDigest = (nextDigests[scopeId] ?? const {})['profiles'];
        final localProfilesUpdatedAt = prevProfilesDigest != localProfilesDigest
            ? nowUtc
            : (DateTime.tryParse(nextUpdatedAt['$scopeId:profiles'] ?? '')?.toUtc() ??
                  state.lastSyncAt ??
                  DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));

        final profilesDecision = _decideSingletonDoc(
          mode: mode,
          localDigest: localProfilesDigest,
          prevDigest: prevProfilesDigest,
          localUpdatedAt: localProfilesUpdatedAt,
          remoteDoc: remoteProfilesDoc,
        );

        final docsToPush = <CloudSyncDocumentRecord>[];
        var pushedCount = 0;
        var pulledCount = 0;
        final nextScopeDigests = Map<String, String>.from(
          nextDigests[scopeId] ?? const {},
        );

        if (profilesDecision == _SingletonDecision.push) {
          docsToPush.add(
            CloudSyncDocumentRecord(
              docKey: 'profiles',
              payload: localProfiles,
              updatedAt: nowUtc,
            ),
          );
          nextScopeDigests['profiles'] = localProfilesDigest;
          nextUpdatedAt['$scopeId:profiles'] = nowUtc.toIso8601String();
          pushedCount++;
        } else if (profilesDecision == _SingletonDecision.pull &&
            remoteProfilesDoc != null &&
            !remoteProfilesDoc.isDeleted) {
          configChanged = true;
          pulledCount++;
          postDownloadApplies.add((_) async {
            workingConfig = CloudSyncCodecs.applyRedactedProviderProfiles(
              workingConfig,
              remoteProfilesDoc.payload,
            );
            nextScopeDigests['profiles'] = CloudSyncCodecs.stableJsonDigest(
              remoteProfilesDoc.payload,
            );
            nextUpdatedAt['$scopeId:profiles'] = remoteProfilesDoc.updatedAt
                .toIso8601String();
          });
        }

        // 可选 E2EE 加密密钥同步（绝不以明文上传；口令为空则完全跳过）
        if (config.canSyncSecretsE2ee) {
          final localSecrets = CloudSyncCodecs.extractSecretsBundle(workingConfig);
          final localSecretsDigest = CloudSyncCodecs.stableJsonDigest(localSecrets);
          final prevSecretsDigest = nextScopeDigests['secrets_e2ee'];
          final localSecretsUpdatedAt = prevSecretsDigest != localSecretsDigest
              ? nowUtc
              : (DateTime.tryParse(
                        nextUpdatedAt['$scopeId:secrets_e2ee'] ?? '',
                      )?.toUtc() ??
                    state.lastSyncAt ??
                    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));

          final secretsDecision = _decideSingletonDoc(
            mode: mode,
            localDigest: localSecretsDigest,
            prevDigest: prevSecretsDigest,
            localUpdatedAt: localSecretsUpdatedAt,
            remoteDoc: remoteSecretsDoc,
          );

          if (secretsDecision == _SingletonDecision.push) {
            final encrypted = CloudSyncCrypto.encryptJson(
              localSecrets,
              passphrase: config.e2eePassphrase,
            );
            docsToPush.add(
              CloudSyncDocumentRecord(
                docKey: 'secrets_e2ee',
                payload: encrypted,
                updatedAt: nowUtc,
              ),
            );
            nextScopeDigests['secrets_e2ee'] = localSecretsDigest;
            nextUpdatedAt['$scopeId:secrets_e2ee'] = nowUtc.toIso8601String();
            pushedCount++;
          } else if (secretsDecision == _SingletonDecision.pull &&
              remoteSecretsDoc != null &&
              !remoteSecretsDoc.isDeleted) {
            try {
              final decrypted = CloudSyncCrypto.decryptJson(
                remoteSecretsDoc.payload,
                passphrase: config.e2eePassphrase,
              );
              configChanged = true;
              pulledCount++;
              postDownloadApplies.add((_) async {
                workingConfig = CloudSyncCodecs.applySecretsBundle(
                  workingConfig,
                  decrypted,
                );
                nextScopeDigests['secrets_e2ee'] =
                    CloudSyncCodecs.stableJsonDigest(decrypted);
                nextUpdatedAt['$scopeId:secrets_e2ee'] = remoteSecretsDoc
                    .updatedAt
                    .toIso8601String();
              });
            } on CloudSyncCryptoException catch (e) {
              warnings.add('密钥解密失败：${e.message}');
            }
          }
        }

        if (docsToPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = docsToPush;
        }
        nextRevisions[scopeId] = remoteRev;
        nextDigests[scopeId] = nextScopeDigests;
        scopeSummaries[CloudSyncScope.providerProfiles] = CloudSyncScopeSummary(
          scope: CloudSyncScope.providerProfiles,
          pushed: pushedCount,
          pulled: pulledCount,
          revision: remoteRev,
          unchanged: pushedCount == 0 && pulledCount == 0,
        );
      }

      // -------------------- G. Agent 对话会话历史 (sessions) --------------------
      if (config.isScopeEnabled(CloudSyncScope.sessions) &&
          adapter.sessionLog != null &&
          adapter.sessionLog!.isInitialized) {
        final scopeId = CloudSyncScope.sessions.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final usedCursor = cursors.containsKey(scopeId);
        final sessionLog = adapter.sessionLog!;

        final sessions = await sessionLog.listSessions();
        final prevDigests = nextDigests[scopeId] ?? const <String, String>{};
        final localDocs = <String, CloudSyncDocumentRecord>{};
        final currentDigests = <String, String>{};
        final localSessionBlobs = <String, CloudPendingBlob>{};

        for (final info in sessions) {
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

        final mergePlan = _planDocumentScopeMerge(
          mode: mode,
          usedCursor: usedCursor,
          localDocs: localDocs,
          localDigests: currentDigests,
          prevDigests: prevDigests,
          localTombstones: nextTombstones[scopeId] ?? const {},
          remoteDocs: remoteDocs,
        );

        if (mergePlan.toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = mergePlan.toPush;
          for (final d in mergePlan.toPush) {
            for (final h in d.blobHashes) {
              final blob = localSessionBlobs[h];
              if (blob != null) pendingUploadBlobs[h] = blob;
            }
          }
        }

        for (final doc in mergePlan.pulledActive) {
          for (final h in doc.blobHashes) {
            if (!localSessionBlobs.containsKey(h)) {
              neededDownloadBlobs.putIfAbsent(h, () => 'bin');
            }
          }
        }

        nextRevisions[scopeId] = remoteRev;
        nextTombstones[scopeId] = mergePlan.nextTombstones;
        scopeSummaries[CloudSyncScope.sessions] = CloudSyncScopeSummary(
          scope: CloudSyncScope.sessions,
          pushed: mergePlan.toPush.where((d) => !d.isDeleted).length,
          pulled: mergePlan.pulledActive.length,
          deletedLocal: mergePlan.deletedLocalKeys.length,
          deletedRemote: mergePlan.deletedRemoteCount,
          revision: remoteRev,
          unchanged: mergePlan.isNoop,
        );

        if (mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = currentDigests;
        } else if (mergePlan.pulledActive.isNotEmpty ||
            mergePlan.deletedLocalKeys.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          sessionsChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            if (mode == PromptLibrarySyncMode.forcePull) {
              final keepIds = {
                for (final d in mergePlan.pulledActive)
                  (d.payload['sessionId'] as String?) ??
                      d.docKey.replaceFirst('session:', ''),
              };
              for (final existing in sessions) {
                if (!keepIds.contains(existing.id)) {
                  await sessionLog.deleteSession(existing.id);
                }
              }
            } else {
              for (final delKey in mergePlan.deletedLocalKeys) {
                await sessionLog.deleteSession(
                  delKey.replaceFirst('session:', ''),
                );
              }
            }

            final allBlobs = <String, Uint8List>{
              for (final e in localSessionBlobs.entries) e.key: e.value.bytes,
              ...downloadedMap,
            };

            final updatedDigests = Map<String, String>.from(
              mode == PromptLibrarySyncMode.forcePull ? const {} : currentDigests,
            );
            for (final k in mergePlan.deletedLocalKeys) {
              updatedDigests.remove(k);
            }

            for (final doc in mergePlan.pulledActive) {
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
              final restored = CloudSyncCodecs.restoreSessionImages(jsonl, allBlobs);
              await sessionLog.importSessionFiles(
                sessionId: sessionId,
                fileName: fileName ?? '$sessionId.jsonl',
                jsonlContent: restored,
                contextJsonContent: ctxJson,
              );
              updatedDigests[doc.docKey] = CloudSyncCodecs.stableJsonDigest({
                'payload': doc.payload,
                'blobs': doc.blobHashes,
              });
            }
            nextDigests[scopeId] = updatedDigests;
          });
        } else if (mergePlan.toPush.isNotEmpty) {
          nextDigests[scopeId] = currentDigests;
        }
      }

      // -------------------- H. 个人词库语义向量缓存 (library_vectors) --------------------
      if (config.isScopeEnabled(CloudSyncScope.libraryVectors) &&
          adapter.vectorService != null) {
        final scopeId = CloudSyncScope.libraryVectors.id;
        final remoteScope = _mapOf(remoteScopesRaw[scopeId]);
        final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
        final remoteDocs = _parseDocs(remoteScope['documents']);
        final usedCursor = cursors.containsKey(scopeId);
        final vectorSvc = adapter.vectorService!;

        final localModelVectors = await vectorSvc.exportAllModelVectors();
        final prevDigests = nextDigests[scopeId] ?? const <String, String>{};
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
          final payload = {
            'modelKey': modelKey,
            'count': records.length,
            'blobHash': blobHash,
            'contentDigest': contentDigest,
          };
          localDocs[docKey] = CloudSyncDocumentRecord(
            docKey: docKey,
            payload: payload,
            blobHashes: [blobHash],
            updatedAt: updatedAt,
          );
          currentDigests[docKey] = contentDigest;
        }

        final mergePlan = _planDocumentScopeMerge(
          mode: mode,
          usedCursor: usedCursor,
          localDocs: localDocs,
          localDigests: currentDigests,
          prevDigests: prevDigests,
          localTombstones: nextTombstones[scopeId] ?? const {},
          remoteDocs: remoteDocs,
        );

        if (mergePlan.toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = mergePlan.toPush;
          for (final d in mergePlan.toPush) {
            for (final h in d.blobHashes) {
              final blob = localVecBlobs[h];
              if (blob != null) pendingUploadBlobs[h] = blob;
            }
          }
        }
        for (final doc in mergePlan.pulledActive) {
          final h = doc.payload['blobHash'] as String?;
          if (h != null && h.length == 64 && !localVecBlobs.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(h, () => 'gz');
          }
        }

        nextRevisions[scopeId] = remoteRev;
        nextTombstones[scopeId] = mergePlan.nextTombstones;
        scopeSummaries[CloudSyncScope.libraryVectors] = CloudSyncScopeSummary(
          scope: CloudSyncScope.libraryVectors,
          pushed: mergePlan.toPush.where((d) => !d.isDeleted).length,
          pulled: mergePlan.pulledActive.length,
          revision: remoteRev,
          unchanged: mergePlan.isNoop,
        );

        if (mode == PromptLibrarySyncMode.forcePush) {
          nextDigests[scopeId] = currentDigests;
        } else if (mergePlan.pulledActive.isNotEmpty) {
          vectorsChanged = true;
          postDownloadApplies.add((downloadedMap) async {
            final updatedDigests = Map<String, String>.from(currentDigests);
            for (final doc in mergePlan.pulledActive) {
              final modelKey = doc.payload['modelKey'] as String? ?? '';
              final h = doc.payload['blobHash'] as String?;
              if (modelKey.isEmpty || h == null) continue;
              final gzBytes = downloadedMap[h] ?? localVecBlobs[h]?.bytes;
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
              final digest = doc.payload['contentDigest'] as String?;
              if (digest != null) updatedDigests[doc.docKey] = digest;
            }
            nextDigests[scopeId] = updatedDigests;
          });
        } else if (mergePlan.toPush.isNotEmpty) {
          nextDigests[scopeId] = currentDigests;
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
          // 词条极大时仅对词条切片，最后一包顺带捎上文档表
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
            nextRevisions.addAll(pushedRevs);
          }
        } else {
          final pushedRevs = await _pushV2Batch(
            client,
            config,
            mode: modeStr,
            promptEntries: promptPushRequested ? (promptList ?? const []) : null,
            documentsByScope: pendingPushDocs,
          );
          nextRevisions.addAll(pushedRevs);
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

      // 更新本地持久化同步状态与当日请求计数
      final today = CloudSyncState.todayUtcDateKey(nowUtc);
      final nextDailyCount =
          (state.dailyRequestDate == today ? state.dailyRequestCount : 0) +
          client.requestCount;
      final nextState = CloudSyncState(
        lastSyncAt: nowUtc,
        lastWorkerProtocolVersion: workerProto,
        scopeRevisions: nextRevisions,
        scopeTombstones: nextTombstones,
        pushedDocDigests: nextDigests,
        pushedDocUpdatedAt: nextUpdatedAt,
        dailyRequestDate: today,
        dailyRequestCount: nextDailyCount,
      );
      await _library.saveCloudSyncState(nextState);

      return CloudSyncResult(
        mode: mode,
        scopes: scopeSummaries,
        uploadedBlobs: uploadedBlobs,
        downloadedBlobs: downloadedBlobs,
        httpRequests: client.requestCount,
        dailyRequestsUsed: nextDailyCount,
        dailyRequestBudget: budget,
        workerProtocolVersion: workerProto,
        warnings: warnings,
        syncedAt: nowUtc,
      );
    });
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
        (state.dailyRequestDate == today ? state.dailyRequestCount : 0) +
        totalReqs;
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

  // ------------------------- 通用文档合并规划 -------------------------

  _DocumentMergePlan _planDocumentScopeMerge({
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required Map<String, CloudSyncDocumentRecord> localDocs,
    required Map<String, String> localDigests,
    required Map<String, String> prevDigests,
    required Map<String, DateTime> localTombstones,
    required List<CloudSyncDocumentRecord> remoteDocs,
  }) {
    if (mode == PromptLibrarySyncMode.forcePush) {
      return _DocumentMergePlan(
        toPush: localDocs.values.toList(growable: false),
        pulledActive: const [],
        deletedLocalKeys: const {},
        deletedRemoteCount: 0,
        nextTombstones: const {},
      );
    }
    if (mode == PromptLibrarySyncMode.forcePull) {
      final active = remoteDocs.where((d) => !d.isDeleted).toList(growable: false);
      final tombs = {
        for (final d in remoteDocs)
          if (d.isDeleted) d.docKey: d.deletedAt!,
      };
      return _DocumentMergePlan(
        toPush: const [],
        pulledActive: active,
        deletedLocalKeys: const {},
        deletedRemoteCount: 0,
        nextTombstones: tombs,
      );
    }

    final remoteMap = {for (final d in remoteDocs) d.docKey: d};
    final allKeys = <String>{
      ...localDocs.keys,
      ...localTombstones.keys,
      ...remoteMap.keys,
    };

    final toPush = <CloudSyncDocumentRecord>[];
    final pulledActive = <CloudSyncDocumentRecord>[];
    final deletedLocalKeys = <String>{};
    var deletedRemoteCount = 0;
    final nextTombstones = <String, DateTime>{};

    for (final key in allKeys) {
      final local = localDocs[key];
      final localTomb = local == null ? localTombstones[key] : null;
      final remote = remoteMap[key];

      if (remote == null) {
        if (local != null) {
          if (!usedCursor || prevDigests[key] != localDigests[key]) {
            toPush.add(local);
          }
        } else if (localTomb != null) {
          if (usedCursor && prevDigests.containsKey(key)) {
            toPush.add(
              CloudSyncDocumentRecord.tombstone(
                docKey: key,
                deletedAt: localTomb,
              ),
            );
            deletedRemoteCount++;
          }
          nextTombstones[key] = localTomb;
        }
        continue;
      }

      if (local == null && localTomb == null) {
        if (remote.isDeleted) {
          nextTombstones[key] = remote.deletedAt!;
        } else {
          pulledActive.add(remote);
        }
        continue;
      }

      final localMs = (local?.updatedAt ?? localTomb!)
          .toUtc()
          .millisecondsSinceEpoch;
      final remoteMs = remote.effectiveTimestamp.millisecondsSinceEpoch;

      if (localMs > remoteMs) {
        if (local != null) {
          if (localDigests[key] != CloudSyncCodecs.stableJsonDigest(remote.payload) ||
              remote.isDeleted) {
            toPush.add(local);
          }
        } else if (localTomb != null) {
          if (!remote.isDeleted) {
            toPush.add(
              CloudSyncDocumentRecord.tombstone(
                docKey: key,
                deletedAt: localTomb,
              ),
            );
            deletedRemoteCount++;
          }
          nextTombstones[key] = localTomb;
        }
      } else if (remoteMs > localMs) {
        if (remote.isDeleted) {
          if (local != null) deletedLocalKeys.add(key);
          nextTombstones[key] = remote.deletedAt!;
        } else {
          pulledActive.add(remote);
        }
      } else {
        if (local != null && remote.isDeleted) {
          deletedLocalKeys.add(key);
          nextTombstones[key] = remote.deletedAt!;
        } else if (local == null && localTomb != null) {
          if (!remote.isDeleted) {
            toPush.add(
              CloudSyncDocumentRecord.tombstone(
                docKey: key,
                deletedAt: localTomb,
              ),
            );
            deletedRemoteCount++;
          }
          nextTombstones[key] = localTomb;
        }
      }
    }

    return _DocumentMergePlan(
      toPush: toPush,
      pulledActive: pulledActive,
      deletedLocalKeys: deletedLocalKeys,
      deletedRemoteCount: deletedRemoteCount,
      nextTombstones: nextTombstones,
    );
  }

  _SingletonDecision _decideSingletonDoc({
    required PromptLibrarySyncMode mode,
    required String localDigest,
    required String? prevDigest,
    required DateTime localUpdatedAt,
    required CloudSyncDocumentRecord? remoteDoc,
  }) {
    if (mode == PromptLibrarySyncMode.forcePush) return _SingletonDecision.push;
    if (mode == PromptLibrarySyncMode.forcePull) {
      return remoteDoc != null && !remoteDoc.isDeleted
          ? _SingletonDecision.pull
          : _SingletonDecision.noop;
    }
    if (remoteDoc == null || remoteDoc.isDeleted) {
      if (prevDigest != localDigest) return _SingletonDecision.push;
      return _SingletonDecision.noop;
    }
    final remoteDigest = CloudSyncCodecs.stableJsonDigest(remoteDoc.payload);
    if (remoteDigest == localDigest) return _SingletonDecision.noop;
    // 本机从未同步过该单例文档而云端已有数据时，优先拉取云端配置，
    // 防止新设备用出厂默认值反手覆盖云端已保存的偏好或供应商档案。
    if (prevDigest == null) return _SingletonDecision.pull;
    final localChanged = prevDigest != localDigest;
    if (!localChanged) return _SingletonDecision.pull;
    return localUpdatedAt.millisecondsSinceEpoch >=
            remoteDoc.updatedAt.toUtc().millisecondsSinceEpoch
        ? _SingletonDecision.push
        : _SingletonDecision.pull;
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
      throw PromptLibrarySyncException('文件超过 8 MiB 上传限制 (${blob.hash.substring(0, 8)})');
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
      p.join(dir.path, '${hash.substring(0, 16)}.${safeExt.isEmpty ? 'bin' : safeExt}'),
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

  static Map<String, dynamic> _mapOf(Object? raw) => raw is Map
      ? Map<String, dynamic>.from(raw)
      : const <String, dynamic>{};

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

enum _SingletonDecision { noop, push, pull }

class _DocumentMergePlan {
  final List<CloudSyncDocumentRecord> toPush;
  final List<CloudSyncDocumentRecord> pulledActive;
  final Set<String> deletedLocalKeys;
  final int deletedRemoteCount;
  final Map<String, DateTime> nextTombstones;

  const _DocumentMergePlan({
    required this.toPush,
    required this.pulledActive,
    required this.deletedLocalKeys,
    required this.deletedRemoteCount,
    required this.nextTombstones,
  });

  bool get isNoop =>
      toPush.isEmpty &&
      pulledActive.isEmpty &&
      deletedLocalKeys.isEmpty &&
      deletedRemoteCount == 0;
}
