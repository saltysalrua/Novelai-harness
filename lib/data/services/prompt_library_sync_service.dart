import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_image_syncer.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_merge_applier.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';

export 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart'
    show LocalPreviewHashInfo;
export 'package:novelai_harness/data/services/prompt_library/prompt_library_merge_applier.dart'
    show PromptLibraryMergePlan, planPromptLibraryMerge;

/// 词库 Cloudflare 云同步服务 (Workers + D1)
///
/// 支持：
/// - 双向增量合并 (按条目 ID + updatedAt + 删除墓碑)
/// - 预览图按 SHA-256 去重增量上传与按需下载
/// - 强制上传覆盖云端 / 强制拉取覆盖本地
/// - 单飞锁防止并发同步冲突
class PromptLibrarySyncService {
  /// 保留公开构造作为单例规约的显式 DI 例外：`StudioViewModel` 在生产初始化时会
  /// 注入作用域化的 [PromptLibraryService] 实例。
  PromptLibrarySyncService({
    PromptLibraryService? libraryService,
    http.Client? httpClient,
  }) : _library = libraryService ?? PromptLibraryService.instance,
       _injectedClient = httpClient {
    _imageSyncer = PromptLibraryImageSyncer(
      libraryService: _library,
      requestTimeout: _requestTimeout,
      maxImageBytes: _maxImageBytes,
    );
  }

  static final PromptLibrarySyncService instance = PromptLibrarySyncService();

  static const Duration _requestTimeout = Duration(seconds: 30);
  static const int _maxImageBytes = 8 * 1024 * 1024;
  static const int _pushBatchSize = 100;
  static const PromptLibraryMergeApplier _mergeApplier =
      PromptLibraryMergeApplier();

  final PromptLibraryService _library;
  final http.Client? _injectedClient;
  late final PromptLibraryImageSyncer _imageSyncer;

  Future<PromptLibrarySyncResult>? _inFlightSync;

  /// 测试连接并读取远端命名空间统计
  Future<PromptLibrarySyncHealth> testConnection(
    PromptLibrarySyncConfig config,
  ) async {
    _validateConfig(config);
    final uri = config.resolveApiUri('/api/health', {
      'namespace': config.normalizedNamespace,
    });
    if (uri == null) {
      throw const PromptLibrarySyncException('同步服务地址格式无效');
    }

    return _withClient((client) async {
      final resp = await client
          .get(uri, headers: _authHeaders(config))
          .timeout(_requestTimeout);
      final data = _decodeJsonResponse(resp);
      return PromptLibrarySyncHealth.fromJson(data);
    });
  }

  /// 执行词库云同步 (单飞防并发)
  Future<PromptLibrarySyncResult> sync(
    PromptLibrarySyncConfig config, {
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    void Function(String stage)? onStatus,
  }) {
    final active = _inFlightSync;
    if (active != null) return active;
    return _inFlightSync = _performSync(
      config,
      mode: mode,
      onStatus: onStatus,
    ).whenComplete(() => _inFlightSync = null);
  }

  Future<PromptLibrarySyncResult> _performSync(
    PromptLibrarySyncConfig config, {
    required PromptLibrarySyncMode mode,
    void Function(String stage)? onStatus,
  }) async {
    _validateConfig(config);
    void status(String s) => onStatus?.call(s);

    return _withClient((client) async {
      switch (mode) {
        case PromptLibrarySyncMode.merge:
          return _syncMerge(client, config, status);
        case PromptLibrarySyncMode.forcePush:
          return _syncForcePush(client, config, status);
        case PromptLibrarySyncMode.forcePull:
          return _syncForcePull(client, config, status);
      }
    });
  }

  Future<PromptLibrarySyncResult> _syncMerge(
    http.Client client,
    PromptLibrarySyncConfig config,
    void Function(String) status,
  ) async {
    status('正在读取本地词库与同步状态...');
    final localEntries = await _library.loadEntries();
    final syncState = await _library.loadSyncState();

    final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
      syncState.previewHashCache,
    );
    final localPathHashes = await _imageSyncer.collectLocalPathHashes(
      localEntries,
      hashCache,
    );
    final localImageHashes = _imageSyncer.extractPreviewHashesById(
      localEntries,
      localPathHashes,
    );
    final hashToLocalPath = _imageSyncer.buildExistingHashToPathMap(
      localPathHashes,
      hashCache,
    );

    status('正在拉取云端词库索引...');
    final remoteSnap = await _fetchRemoteSync(client, config);
    final workerSupportsStyleParams =
        remoteSnap.capabilities.contains('prompt_style_params') ||
        remoteSnap.entries.any((r) => !r.isDeleted && r.styleParams != null);

    final plan = planPromptLibraryMerge(
      localEntries: localEntries,
      localImageHashes: localImageHashes,
      localPathHashes: localPathHashes,
      localTombstones: syncState.tombstones,
      remoteRecords: remoteSnap.entries,
    );

    var uploadedImages = 0;
    final pushHashes = plan.toPush
        .where((e) => !e.isDeleted)
        .expand((e) => e.allReferencedImageHashes)
        .toSet()
        .toList();
    if (pushHashes.isNotEmpty) {
      status('正在校验图片哈希...');
      final missing = await _imageSyncer.checkMissingImages(
        client,
        config,
        pushHashes,
      );
      if (missing.isNotEmpty) {
        uploadedImages = await _imageSyncer.uploadMissingImages(
          client,
          config,
          missing: missing,
          localPathHashes: localPathHashes,
          status: status,
        );
      }
    }

    var nextRevision = remoteSnap.revision;
    if (plan.toPush.isNotEmpty) {
      status('正在上传 ${plan.toPush.length} 条变更...');
      nextRevision = await _pushRecords(
        client,
        config,
        mode: 'merge',
        records: plan.toPush,
      );
    }

    final downloadedImages = await _imageSyncer.downloadNeededImages(
      client,
      config,
      entriesNeedingImage: [...plan.pulledActive, ...plan.repairPreview],
      hashToLocalPath: hashToLocalPath,
      hashCache: hashCache,
      status: status,
    );

    final syncedAt = DateTime.now().toUtc();
    final snapshotEntriesById = <String, PromptComboEntry>{
      for (final e in localEntries) e.id: e,
    };

    status('正在保存本地词库...');
    await _library.commitMergeSyncOutcome(
      resolveOutcome: (currentEntries, currentSyncState) {
        final effectivePlan = _rebasePlanForConcurrentLocalChanges(
          plan: plan,
          snapshotEntriesById: snapshotEntriesById,
          snapshotTombstones: syncState.tombstones,
          currentEntries: currentEntries,
          currentTombstones: currentSyncState.tombstones,
        );
        final finalEntries = _mergeApplier.applyMergePlan(
          localEntries: currentEntries,
          plan: effectivePlan,
          hashToLocalPath: hashToLocalPath,
          preserveLocalStyleParamsWhenRemoteEmpty: !workerSupportsStyleParams,
        );
        final activeIds = <String>{for (final e in finalEntries) e.id};
        final mergedTombstones = Map<String, DateTime>.from(
          effectivePlan.nextTombstones,
        );
        for (final entry in currentSyncState.tombstones.entries) {
          final prev = syncState.tombstones[entry.key];
          if ((prev == null || entry.value.isAfter(prev)) &&
              !activeIds.contains(entry.key)) {
            final existing = mergedTombstones[entry.key];
            if (existing == null || entry.value.isAfter(existing)) {
              mergedTombstones[entry.key] = entry.value;
            }
          }
        }
        mergedTombstones.removeWhere((id, _) => activeIds.contains(id));

        final nextState = PromptLibrarySyncState(
          lastSyncAt: syncedAt,
          lastRevision: nextRevision,
          tombstones: mergedTombstones,
          previewHashCache: _imageSyncer.pruneStaleHashCache(
            hashCache,
            finalEntries,
          ),
        );
        return (entries: finalEntries, syncState: nextState);
      },
    );

    final pushedActive = plan.toPush.where((e) => !e.isDeleted).length;
    return PromptLibrarySyncResult(
      mode: PromptLibrarySyncMode.merge,
      pushedEntries: pushedActive,
      pulledEntries: plan.pulledActive.length,
      deletedLocal: plan.deletedLocalIds.length,
      deletedRemote: plan.deletedRemoteCount,
      uploadedImages: uploadedImages,
      downloadedImages: downloadedImages,
      revision: nextRevision,
      syncedAt: syncedAt,
    );
  }

  PromptLibraryMergePlan _rebasePlanForConcurrentLocalChanges({
    required PromptLibraryMergePlan plan,
    required Map<String, PromptComboEntry> snapshotEntriesById,
    required Map<String, DateTime> snapshotTombstones,
    required List<PromptComboEntry> currentEntries,
    required Map<String, DateTime> currentTombstones,
  }) {
    final currentById = <String, PromptComboEntry>{
      for (final e in currentEntries) e.id: e,
    };

    final filteredPulled = <RemotePromptEntryRecord>[];
    for (final remote in plan.pulledActive) {
      final current = currentById[remote.id];
      final snapshot = snapshotEntriesById[remote.id];
      final locallyModifiedDuringSync =
          current != null &&
          (snapshot == null ||
              current.updatedAt.toUtc().isAfter(snapshot.updatedAt.toUtc()));
      if (locallyModifiedDuringSync &&
          current.updatedAt.toUtc().isAfter(remote.effectiveTimestamp)) {
        continue;
      }
      final currentTomb = currentTombstones[remote.id];
      final snapshotTomb = snapshotTombstones[remote.id];
      final locallyDeletedDuringSync =
          current == null &&
          currentTomb != null &&
          (snapshotTomb == null || currentTomb.isAfter(snapshotTomb));
      if (locallyDeletedDuringSync &&
          currentTomb.isAfter(remote.effectiveTimestamp)) {
        continue;
      }
      filteredPulled.add(remote);
    }

    final filteredDeletedLocalIds = <String>{};
    for (final id in plan.deletedLocalIds) {
      final current = currentById[id];
      final snapshot = snapshotEntriesById[id];
      final remoteDeletedAt = plan.nextTombstones[id];
      final locallyModifiedDuringSync =
          current != null &&
          (snapshot == null ||
              current.updatedAt.toUtc().isAfter(snapshot.updatedAt.toUtc()));
      if (locallyModifiedDuringSync &&
          (remoteDeletedAt == null ||
              current.updatedAt.toUtc().isAfter(remoteDeletedAt))) {
        continue;
      }
      filteredDeletedLocalIds.add(id);
    }

    final filteredRepairPreview = <RemotePromptEntryRecord>[];
    for (final remote in plan.repairPreview) {
      final current = currentById[remote.id];
      final snapshot = snapshotEntriesById[remote.id];
      if (current == null || snapshot == null) {
        continue;
      }
      if (_hasConcurrentLocalEdit(snapshot, current)) {
        continue;
      }
      filteredRepairPreview.add(remote);
    }

    return PromptLibraryMergePlan(
      toPush: plan.toPush,
      pulledActive: filteredPulled,
      repairPreview: filteredRepairPreview,
      deletedLocalIds: filteredDeletedLocalIds,
      deletedRemoteCount: plan.deletedRemoteCount,
      nextTombstones: plan.nextTombstones,
    );
  }

  bool _hasConcurrentLocalEdit(
    PromptComboEntry snapshot,
    PromptComboEntry current,
  ) {
    if (current.updatedAt.toUtc().isAfter(snapshot.updatedAt.toUtc())) {
      return true;
    }
    if (current.series != snapshot.series ||
        current.previewImagePath != snapshot.previewImagePath) {
      return true;
    }
    return jsonEncode(current.toJson()) != jsonEncode(snapshot.toJson());
  }

  Future<PromptLibrarySyncResult> _syncForcePush(
    http.Client client,
    PromptLibrarySyncConfig config,
    void Function(String) status,
  ) async {
    status('正在准备全量上传...');
    final localEntries = await _library.loadEntries();
    final syncState = await _library.loadSyncState();
    final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
      syncState.previewHashCache,
    );
    final localPathHashes = await _imageSyncer.collectLocalPathHashes(
      localEntries,
      hashCache,
    );
    final localImageHashes = _imageSyncer.extractPreviewHashesById(
      localEntries,
      localPathHashes,
    );

    for (final entry in localEntries) {
      final hasMissingManagedImage = entry.managedImagePaths.any(
        (path) =>
            !localPathHashes.containsKey(path) &&
            PromptLibraryPreviewAssetStore.looksLikeManagedPreviewPath(path),
      );
      if (hasMissingManagedImage) {
        throw PromptLibrarySyncException(
          '词条「${entry.title}」的本地预览图或参考图文件缺失，已中止强制上传以防覆盖云端图片',
        );
      }
    }

    final records = localEntries
        .map((entry) {
          final img = localImageHashes[entry.id];
          return RemotePromptEntryRecord.fromLocalEntry(
            entry,
            previewHash: img?.hash,
            previewExt: img?.ext,
            pathHashes: localPathHashes,
          );
        })
        .toList(growable: false);

    var uploadedImages = 0;
    final hashes = records
        .expand((r) => r.allReferencedImageHashes)
        .toSet()
        .toList();
    if (hashes.isNotEmpty) {
      status('正在检查云端图片...');
      final missing = await _imageSyncer.checkMissingImages(
        client,
        config,
        hashes,
      );
      if (missing.isNotEmpty) {
        uploadedImages = await _imageSyncer.uploadMissingImages(
          client,
          config,
          missing: missing,
          localPathHashes: localPathHashes,
          status: status,
        );
      }
    }

    status('正在覆盖云端词库 (${records.length} 条)...');
    final nextRevision = await _pushRecords(
      client,
      config,
      mode: 'replace',
      records: records,
    );

    final syncedAt = DateTime.now().toUtc();
    final nextState = PromptLibrarySyncState(
      lastSyncAt: syncedAt,
      lastRevision: nextRevision,
      tombstones: const {},
      previewHashCache: _imageSyncer.pruneStaleHashCache(
        hashCache,
        localEntries,
      ),
    );
    await _library.saveSyncState(nextState);

    return PromptLibrarySyncResult(
      mode: PromptLibrarySyncMode.forcePush,
      pushedEntries: records.length,
      pulledEntries: 0,
      deletedLocal: 0,
      deletedRemote: 0,
      uploadedImages: uploadedImages,
      downloadedImages: 0,
      revision: nextRevision,
      syncedAt: syncedAt,
    );
  }

  Future<PromptLibrarySyncResult> _syncForcePull(
    http.Client client,
    PromptLibrarySyncConfig config,
    void Function(String) status,
  ) async {
    status('正在拉取云端全量词库...');
    final localEntries = await _library.loadEntries();
    final syncState = await _library.loadSyncState();
    final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
      syncState.previewHashCache,
    );
    final localPathHashes = await _imageSyncer.collectLocalPathHashes(
      localEntries,
      hashCache,
    );
    final hashToLocalPath = _imageSyncer.buildExistingHashToPathMap(
      localPathHashes,
      hashCache,
    );

    final remoteSnap = await _fetchRemoteSync(client, config);
    final workerSupportsStyleParams =
        remoteSnap.capabilities.contains('prompt_style_params') ||
        remoteSnap.entries.any((r) => !r.isDeleted && r.styleParams != null);
    final activeRemote = remoteSnap.entries
        .where((r) => !r.isDeleted)
        .toList(growable: false);
    final remoteTombstones = <String, DateTime>{
      for (final r in remoteSnap.entries)
        if (r.isDeleted) r.id: r.deletedAt!,
    };

    final downloadedImages = await _imageSyncer.downloadNeededImages(
      client,
      config,
      entriesNeedingImage: activeRemote,
      hashToLocalPath: hashToLocalPath,
      hashCache: hashCache,
      status: status,
    );

    final finalEntries = _mergeApplier.applyForcePull(
      activeRemote: activeRemote,
      hashToLocalPath: hashToLocalPath,
      previousLocalEntries: localEntries,
      preserveLocalStyleParamsWhenRemoteEmpty: !workerSupportsStyleParams,
    );

    final syncedAt = DateTime.now().toUtc();
    final nextState = PromptLibrarySyncState(
      lastSyncAt: syncedAt,
      lastRevision: remoteSnap.revision,
      tombstones: remoteTombstones,
      previewHashCache: _imageSyncer.pruneStaleHashCache(
        hashCache,
        finalEntries,
      ),
    );

    status('正在覆盖本地词库...');
    await _library.applySyncOutcome(
      entries: finalEntries,
      syncState: nextState,
    );

    return PromptLibrarySyncResult(
      mode: PromptLibrarySyncMode.forcePull,
      pushedEntries: 0,
      pulledEntries: finalEntries.length,
      deletedLocal: localEntries.length,
      deletedRemote: 0,
      uploadedImages: 0,
      downloadedImages: downloadedImages,
      revision: remoteSnap.revision,
      syncedAt: syncedAt,
    );
  }

  // ------------------------- HTTP 通信 -------------------------

  void _validateConfig(PromptLibrarySyncConfig config) =>
      CloudSyncTransport.validateConfig(
        endpoint: config.endpoint,
        healthUri: config.resolveApiUri('/api/health'),
        token: config.token,
        normalizedNamespace: config.normalizedNamespace,
      );

  Map<String, String> _authHeaders(
    PromptLibrarySyncConfig config, {
    Map<String, String>? extra,
  }) => CloudSyncTransport.authHeaders(config.token, extra: extra);

  Future<T> _withClient<T>(Future<T> Function(http.Client client) action) =>
      CloudSyncTransport.withHttpClient(_injectedClient, action);

  Map<String, dynamic> _decodeJsonResponse(http.Response resp) =>
      CloudSyncTransport.decodeJsonResponse(resp);

  Future<
    ({
      int revision,
      List<RemotePromptEntryRecord> entries,
      Set<String> capabilities,
    })
  >
  _fetchRemoteSync(http.Client client, PromptLibrarySyncConfig config) async {
    final uri = config.resolveApiUri('/api/sync', {
      'namespace': config.normalizedNamespace,
    })!;
    final resp = await client
        .get(uri, headers: _authHeaders(config))
        .timeout(_requestTimeout);
    final data = _decodeJsonResponse(resp);
    final revision = readJsonInt(data, 'revision');
    final rawCaps = data['capabilities'];
    final capabilities = rawCaps is List
        ? rawCaps.map((e) => e.toString()).toSet()
        : const <String>{};
    final rawEntries = data['entries'];
    final entries = <RemotePromptEntryRecord>[];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        if (item is Map<String, dynamic>) {
          final parsed = RemotePromptEntryRecord.fromJson(item);
          if (parsed.id.isNotEmpty) {
            entries.add(parsed);
          }
        }
      }
    }
    return (revision: revision, entries: entries, capabilities: capabilities);
  }

  Never _rethrowPushError(
    PromptLibrarySyncException e,
    List<RemotePromptEntryRecord> records,
  ) {
    final hasAffixOnlyStyle = records.any(
      (r) =>
          !r.isDeleted &&
          PromptComboEntry.isStyleCategory(r.category) &&
          r.prompt.trim().isEmpty &&
          (r.prefixPrompt.trim().isNotEmpty ||
              r.suffixPrompt.trim().isNotEmpty ||
              r.negativePrompt.trim().isNotEmpty ||
              r.styleParams != null),
    );
    final hasRefOnlyEntry = records.any(
      (r) =>
          !r.isDeleted &&
          r.prompt.trim().isEmpty &&
          (r.preciseReferences.isNotEmpty || r.vibeReferences.isNotEmpty),
    );
    if (e.statusCode == 400 &&
        (hasAffixOnlyStyle || hasRefOnlyEntry) &&
        e.message.contains('缺少 title 或 prompt')) {
      throw PromptLibrarySyncException(
        '云端 Worker 版本过旧，不支持新版词条（画风前后缀 / 关联参考图与 Vibe）同步，请在 cloudflare/prompt-library-sync 目录重新执行 npm run deploy 升级后重试 (${e.message})',
        statusCode: e.statusCode,
      );
    }
    throw e;
  }

  Future<int> _pushRecords(
    http.Client client,
    PromptLibrarySyncConfig config, {
    required String mode,
    required List<RemotePromptEntryRecord> records,
  }) async {
    final uri = config.resolveApiUri('/api/sync/push')!;
    if (mode == 'replace' || records.length <= _pushBatchSize) {
      final resp = await client
          .post(
            uri,
            headers: _authHeaders(
              config,
              extra: const {'Content-Type': 'application/json'},
            ),
            body: jsonEncode({
              'namespace': config.normalizedNamespace,
              'mode': mode,
              'entries': records
                  .map((e) => e.toJson(includeEmptyStyleParams: true))
                  .toList(),
            }),
          )
          .timeout(const Duration(seconds: 60));
      try {
        final data = _decodeJsonResponse(resp);
        return readJsonInt(data, 'revision');
      } on PromptLibrarySyncException catch (e) {
        _rethrowPushError(e, records);
      }
    }

    final slices = <List<RemotePromptEntryRecord>>[
      for (var i = 0; i < records.length; i += _pushBatchSize)
        records.sublist(
          i,
          (i + _pushBatchSize < records.length)
              ? i + _pushBatchSize
              : records.length,
        ),
    ];
    var latestRevision = 0;
    await CloudSyncTransport.runBounded<List<RemotePromptEntryRecord>, void>(
      slices,
      (slice, _) async {
        final resp = await client
            .post(
              uri,
              headers: _authHeaders(
                config,
                extra: const {'Content-Type': 'application/json'},
              ),
              body: jsonEncode({
                'namespace': config.normalizedNamespace,
                'mode': mode,
                'entries': slice
                    .map((e) => e.toJson(includeEmptyStyleParams: true))
                    .toList(),
              }),
            )
            .timeout(const Duration(seconds: 60));
        try {
          final data = _decodeJsonResponse(resp);
          final rev = readJsonInt(data, 'revision');
          if (rev > latestRevision) latestRevision = rev;
        } on PromptLibrarySyncException catch (e) {
          _rethrowPushError(e, slice);
        }
      },
      concurrency: CloudSyncTransport.defaultPushBatchConcurrency,
    );
    return latestRevision;
  }
}
