import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/novelai_service.dart'
    show AsyncLock;
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_inbox_store.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_sync_metadata_store.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 词组合预设库持久化与管理服务
class PromptLibraryService {
  static final PromptLibraryService instance = PromptLibraryService._();

  PromptLibraryService._() {
    _syncMetadata = PromptLibrarySyncMetadataStore(
      resolveDataFile: _getStorageFile,
      atomicWriteString: _atomicWriteString,
      resolvePreviewDirectory: _getPreviewDir,
    );
    _previewAssets = PromptLibraryPreviewAssetStore(
      resolveBaseDirectoryPath: _resolveBaseDirectoryPathOrNull,
      resolvePreviewDirectory: _getPreviewDir,
    );
    _inboxStore = PromptLibraryInboxStore(
      resolveDataFile: _getStorageFile,
      atomicWriteString: _atomicWriteString,
      loadEntries: () async => _cachedEntries ?? await loadEntries(),
      syncMetadata: _syncMetadata,
      previewAssets: _previewAssets,
    );
  }

  @visibleForTesting
  PromptLibraryService.forTesting() : this._();

  factory PromptLibraryService() => instance;

  String? _customStorageDir;
  final AsyncLock _writeLock = AsyncLock();
  final AsyncLock _mutationLock = AsyncLock();
  List<PromptComboEntry>? _cachedEntries;
  final Map<String, _SuggestionEntryIndex> _suggestionIndexCache = {};
  List<PromptComboEntry>? _lastSuggestionPruneRef;
  int _lastSuggestionPruneLength = -1;
  late final PromptLibrarySyncMetadataStore _syncMetadata;
  late final PromptLibraryPreviewAssetStore _previewAssets;
  late final PromptLibraryInboxStore _inboxStore;

  @visibleForTesting
  int debugEntriesWriteCount = 0;

  @visibleForTesting
  int debugEntriesReadCount = 0;

  @visibleForTesting
  int debugSuggestionIndexBuildCount = 0;

  /// 获取当前已加载的词库条目内存缓存 (未显式加载时视为空)
  List<PromptComboEntry> get cachedEntries => _cachedEntries ?? const [];

  /// 获取当前已加载的待整理区条目内存缓存
  List<PromptInboxItem> get cachedInboxItems => _inboxStore.cachedInboxItems;

  /// 获取当前已加载的同步状态内存缓存
  PromptLibrarySyncState? get cachedSyncState => _syncMetadata.cachedSyncState;

  /// 用于测试或自定义设置的存储根目录
  void setCustomStorageDirectory(String? dir) {
    _customStorageDir = dir;
    _cachedEntries = null;
    _suggestionIndexCache.clear();
    _lastSuggestionPruneRef = null;
    _lastSuggestionPruneLength = -1;
    _inboxStore.clearCache();
    _syncMetadata.clearCache();
  }

  Future<File> _getStorageFile(String fileName) async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(baseDir, fileName));
  }

  Future<String?> _resolveBaseDirectoryPathOrNull() async {
    if (_customStorageDir != null) return _customStorageDir;
    try {
      return (await getApplicationSupportDirectory()).path;
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _getPreviewDir() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(p.join(baseDir, 'prompt_previews'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// 获取托管预览图目录 (供同步服务复用或清理孤儿缓存)
  Future<Directory> getPreviewDirectory() =>
      _previewAssets.getPreviewDirectory();

  Future<Directory> _getAppSupportDir() async {
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return Directory.current;
    }
  }

  Future<void> _atomicWriteString(File file, String content) => _writeLock
      .runExclusive(() => AtomicFileWriter.writeString(file, content));

  // ------------------------- 词组合条目 (Entries) -------------------------

  /// 加载所有词组合条目 (不播种任何默认数据：文件不存在或为空即空词库，
  /// 用户删除的条目不会以任何形式复活)
  Future<List<PromptComboEntry>> loadEntries() =>
      _mutationLock.runExclusive(_loadEntriesUnlocked);

  Future<List<PromptComboEntry>> _loadEntriesUnlocked() async {
    final file = await _getStorageFile('prompt_library.json');
    if (!file.existsSync()) {
      _cachedEntries = [];
      return [];
    }

    try {
      assert((debugEntriesReadCount++) >= 0);
      final text = await file.readAsString();
      final decoded = await jsonDecodeIsolated(text);
      if (decoded is List) {
        final previewDir = await _getPreviewDir();
        var pathsRebound = false;
        final list = <PromptComboEntry>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            try {
              final parsed = PromptComboEntry.fromJson(item);
              final rebound =
                  PromptLibraryPreviewAssetStore.rebindEntryManagedPaths(
                    parsed,
                    previewDirPath: previewDir.path,
                  );
              if (rebound.changed) pathsRebound = true;
              list.add(rebound.entry);
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'PromptLibraryService',
                operation: 'parsePromptComboEntry',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
        }
        _cachedEntries = list;
        if (pathsRebound) {
          final jsonList = list.map((e) => e.toJson()).toList(growable: false);
          final encoded = await jsonEncodeIsolated(jsonList);
          await _atomicWriteString(file, encoded);
        }
        unawaited(
          PromptImageProbe.warmUpPaths(list.map((e) => e.previewImagePath)),
        );
        return list;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadEntries',
        error: error,
        stackTrace: stackTrace,
      );
    }

    _cachedEntries = [];
    return [];
  }

  /// 持久化保存词组合列表
  Future<void> saveEntries(List<PromptComboEntry> entries) =>
      _mutationLock.runExclusive(() => _saveEntriesUnlocked(entries));

  Future<void> _saveEntriesUnlocked(List<PromptComboEntry> entries) async {
    final snapshot = List<PromptComboEntry>.of(entries);
    final file = await _getStorageFile('prompt_library.json');
    final jsonList = snapshot.map((e) => e.toJson()).toList(growable: false);
    final encoded = await jsonEncodeIsolated(jsonList);
    assert((debugEntriesWriteCount++) >= 0);
    await _atomicWriteString(file, encoded);
    _cachedEntries = snapshot;
  }

  Future<List<PromptComboEntry>> _ensureEntriesLoaded() async {
    final cached = _cachedEntries;
    if (cached != null) return List<PromptComboEntry>.of(cached);
    return List<PromptComboEntry>.of(await _loadEntriesUnlocked());
  }

  /// 搜索词库中的所有词组合条目 (含角色与非角色) 并转换为自动补全建议 (TagSuggestion)
  List<TagSuggestion> searchAsSuggestions(String query, {int limit = 5}) {
    final q = query.trim().toLowerCase().replaceAll('_', ' ');
    if (q.isEmpty) return const [];
    final entries = cachedEntries;
    if (entries.isEmpty) return const [];

    _pruneSuggestionIndexIfNeeded(entries);

    final isCjk = q.runes.any((r) => r >= 0x4E00 && r <= 0x9FFF);
    final minFuzzyLen = isCjk ? 2 : 3;
    final results = <TagSuggestion>[];

    for (final entry in entries) {
      final indexed = _getOrBuildSuggestionIndex(entry);
      final score = _scoreIndexedEntryForQuery(indexed, q, minFuzzyLen);
      if (score <= 0) continue;
      if (indexed.insertText.isEmpty) continue;

      results.add(
        TagSuggestion(
          tag: entry.title,
          category: entry.isCharacter
              ? DanbooruTagCategory.character
              : DanbooruTagCategory.meta,
          customCategoryLabel: entry.category,
          translation: indexed.desc,
          insertText: indexed.insertText,
          isPromptCombo: true,
          score: score,
          postCount: 0,
        ),
      );
    }

    results.sort((a, b) => b.score.compareTo(a.score));
    if (results.length > limit) {
      return results.sublist(0, limit);
    }
    return results;
  }

  void _pruneSuggestionIndexIfNeeded(List<PromptComboEntry> entries) {
    if (_suggestionIndexCache.isEmpty) return;
    if (identical(entries, _lastSuggestionPruneRef) &&
        entries.length == _lastSuggestionPruneLength) {
      return;
    }
    final activeIds = <String>{for (final e in entries) e.id};
    _suggestionIndexCache.removeWhere((id, _) => !activeIds.contains(id));
    _lastSuggestionPruneRef = entries;
    _lastSuggestionPruneLength = entries.length;
  }

  _SuggestionEntryIndex _getOrBuildSuggestionIndex(PromptComboEntry entry) {
    final existing = _suggestionIndexCache[entry.id];
    if (existing != null && existing.matches(entry)) {
      return existing;
    }
    assert((debugSuggestionIndexBuildCount++) >= 0);
    final built = _SuggestionEntryIndex.fromEntry(entry);
    _suggestionIndexCache[entry.id] = built;
    return built;
  }

  static double _scoreIndexedEntryForQuery(
    _SuggestionEntryIndex indexed,
    String q,
    int minFuzzyLen,
  ) {
    final titleLower = indexed.titleLower;
    final seriesLower = indexed.seriesLower;
    final categoryLower = indexed.categoryLower;
    final tagsLower = indexed.tagsLower;

    if (titleLower == q) return 1500.0;
    if (titleLower.startsWith(q)) return 1000.0;
    if (seriesLower.isNotEmpty && seriesLower == q) return 950.0;
    if (tagsLower.any((t) => t == q)) return 900.0;
    if (seriesLower.isNotEmpty && seriesLower.startsWith(q) && q.length >= 2) {
      return 650.0;
    }
    if (tagsLower.any((t) => t.startsWith(q)) && q.length >= minFuzzyLen) {
      return 600.0;
    }
    if (titleLower.contains(q) && q.length >= 2) return 450.0;
    if (seriesLower.isNotEmpty && seriesLower.contains(q) && q.length >= 2) {
      return 430.0;
    }
    if (tagsLower.any((t) => t.contains(q)) && q.length >= minFuzzyLen) {
      return 420.0;
    }
    if (categoryLower.startsWith(q) && q.length >= 2) return 400.0;
    return 0.0;
  }

  /// 添加词组合条目
  Future<PromptComboEntry> addEntry(PromptComboEntry entry) async {
    await addEntries([entry]);
    return entry;
  }

  /// 批量添加词组合条目（单次落盘与墓碑清理）
  Future<List<PromptComboEntry>> addEntries(
    List<PromptComboEntry> entries,
  ) async {
    if (entries.isEmpty) return const [];
    return _mutationLock.runExclusive(() async {
      final list = await _ensureEntriesLoaded();
      for (final entry in entries) {
        list.insert(0, entry);
      }
      await _saveEntriesUnlocked(list);
      await _syncMetadata.clearTombstonesForIds(entries.map((e) => e.id));
      return List<PromptComboEntry>.unmodifiable(entries);
    });
  }

  /// 更新词组合条目 (预览图/参考图被更换或移除时自动清理不再被引用的旧托管文件)
  Future<void> updateEntry(PromptComboEntry entry) => updateEntries([entry]);

  /// 批量更新词组合条目（单次落盘、墓碑清理与孤儿预览图回收）
  Future<void> updateEntries(List<PromptComboEntry> entries) async {
    if (entries.isEmpty) return;
    final cleanup = await _mutationLock.runExclusive(() async {
      final list = await _ensureEntriesLoaded();
      final oldPaths = <String>{};
      final updatedIds = <String>[];
      for (final entry in entries) {
        final idx = list.indexWhere((e) => e.id == entry.id);
        if (idx != -1) {
          oldPaths.addAll(list[idx].managedImagePaths);
          list[idx] = entry;
          updatedIds.add(entry.id);
        }
      }
      if (updatedIds.isEmpty) return null;
      await _saveEntriesUnlocked(list);
      await _syncMetadata.clearTombstonesForIds(updatedIds);
      return oldPaths.isEmpty ? null : (oldPaths: oldPaths, remaining: list);
    });
    if (cleanup != null) {
      await _cleanupRemovedEntryPaths(cleanup.oldPaths, cleanup.remaining);
    }
  }

  /// 批量更新词组合条目的所属系列（单次落盘，返回实际变更条数）
  Future<int> assignEntriesToSeries(
    Iterable<String> entryIds,
    String seriesName,
  ) async {
    final targetIds = entryIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return 0;
    final cleanSeries = seriesName.trim();
    return _mutationLock.runExclusive(() async {
      final list = await _ensureEntriesLoaded();
      final now = DateTime.now();
      var changed = 0;
      for (var i = 0; i < list.length; i++) {
        final entry = list[i];
        if (!targetIds.contains(entry.id)) continue;
        if (entry.series.trim() == cleanSeries) continue;
        list[i] = entry.copyWith(series: cleanSeries, updatedAt: now);
        changed++;
      }
      if (changed > 0) {
        await _saveEntriesUnlocked(list);
        await _syncMetadata.clearTombstonesForIds(targetIds);
      }
      return changed;
    });
  }

  /// 重命名或解散指定系列（[newSeriesName] 为空字符串时解散该系列，仅清空系列标记不删除词条）
  Future<int> renameSeries(String oldSeriesName, String newSeriesName) async {
    final oldKey = oldSeriesName.trim().toLowerCase();
    if (oldKey.isEmpty) return 0;
    final cleanNext = newSeriesName.trim();
    return _mutationLock.runExclusive(() async {
      final list = await _ensureEntriesLoaded();
      final now = DateTime.now();
      final updatedIds = <String>[];
      for (var i = 0; i < list.length; i++) {
        final entry = list[i];
        if (entry.series.trim().toLowerCase() != oldKey) continue;
        if (entry.series.trim() == cleanNext) continue;
        list[i] = entry.copyWith(series: cleanNext, updatedAt: now);
        updatedIds.add(entry.id);
      }
      if (updatedIds.isNotEmpty) {
        await _saveEntriesUnlocked(list);
        await _syncMetadata.clearTombstonesForIds(updatedIds);
      }
      return updatedIds.length;
    });
  }

  /// 删除词组合条目 (同时记录删除墓碑，供多端云同步感知删除)
  Future<void> deleteEntry(String id) async {
    await deleteEntries([id]);
  }

  /// 批量删除词组合条目（单次落盘、墓碑记录与孤儿预览图回收）
  Future<int> deleteEntries(Iterable<String> ids) async {
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return 0;
    final outcome = await _mutationLock.runExclusive(() async {
      final list = await _ensureEntriesLoaded();
      final oldPaths = <String>{};
      final removedIds = <String>[];
      list.removeWhere((e) {
        if (targetIds.contains(e.id)) {
          oldPaths.addAll(e.managedImagePaths);
          removedIds.add(e.id);
          return true;
        }
        return false;
      });
      if (removedIds.isEmpty) {
        return (count: 0, oldPaths: const <String>{}, remaining: list);
      }
      await _saveEntriesUnlocked(list);
      await _syncMetadata.recordTombstones(removedIds);
      return (count: removedIds.length, oldPaths: oldPaths, remaining: list);
    });
    if (outcome.oldPaths.isNotEmpty) {
      await _cleanupRemovedEntryPaths(outcome.oldPaths, outcome.remaining);
    }
    return outcome.count;
  }

  Future<void> _cleanupRemovedEntryPaths(
    Set<String> oldPaths,
    List<PromptComboEntry> remainingEntries,
  ) async {
    if (oldPaths.isEmpty) return;
    final inboxItems = _inboxStore.hasCache
        ? _inboxStore.cachedInboxItems
        : await loadInboxItems();
    final remainingKeys = <String>{
      ...remainingEntries
          .expand((e) => e.managedImagePaths)
          .map(PromptLibraryPreviewAssetStore.pathComparisonKey),
      ...inboxItems
          .expand((i) => i.managedImagePaths)
          .map(PromptLibraryPreviewAssetStore.pathComparisonKey),
    };
    for (final oldPath in oldPaths) {
      if (!remainingKeys.contains(
        PromptLibraryPreviewAssetStore.pathComparisonKey(oldPath),
      )) {
        await _previewAssets.deleteManagedPreviewFile(oldPath);
      }
    }
  }

  // ------------------------- 同步状态与历史 -------------------------

  Future<PromptLibrarySyncState> loadSyncState() =>
      _syncMetadata.loadSyncState();

  Future<void> saveSyncState(PromptLibrarySyncState state) =>
      _syncMetadata.saveSyncState(state);

  Future<CloudSyncState> loadCloudSyncState() =>
      _syncMetadata.loadCloudSyncState();

  Future<void> saveCloudSyncState(CloudSyncState state) =>
      _syncMetadata.saveCloudSyncState(state);

  Future<List<CloudSyncHistoryRecord>> loadCloudSyncHistory() =>
      _syncMetadata.loadCloudSyncHistory();

  Future<List<CloudSyncHistoryRecord>> appendCloudSyncHistory(
    CloudSyncHistoryRecord record, {
    int maxRecords = 20,
  }) => _syncMetadata.appendCloudSyncHistory(record, maxRecords: maxRecords);

  Future<void> recordScopeTombstones(String scopeId, Iterable<String> keys) =>
      _syncMetadata.recordScopeTombstones(scopeId, keys);

  Future<void> clearScopeTombstones(String scopeId, Iterable<String> keys) =>
      _syncMetadata.clearScopeTombstones(scopeId, keys);

  /// 提交待整理区同步结果并清理孤儿托管图片
  Future<void> applyInboxSyncOutcome(List<PromptInboxItem> items) async {
    await saveInboxItems(items);
    final entries = await loadEntries();
    final activePaths = <String>{
      ...entries.expand((e) => e.managedImagePaths),
      ...items.expand((i) => i.managedImagePaths),
    };
    await pruneOrphanedManagedPreviews(activePaths);
  }

  /// 一次性提交云同步产物并清理孤儿托管图片（预览图 + 精准参考图 + Vibe 图 + 保留待整理区图片）
  Future<void> applySyncOutcome({
    required List<PromptComboEntry> entries,
    required PromptLibrarySyncState syncState,
  }) async {
    await _mutationLock.runExclusive(() async {
      await _saveEntriesUnlocked(entries);
      await saveSyncState(syncState);
    });
    final inboxItems = await loadInboxItems();
    final activePaths = <String>{
      ...entries.expand((e) => e.managedImagePaths),
      ...inboxItems.expand((i) => i.managedImagePaths),
    };
    await pruneOrphanedManagedPreviews(activePaths);
  }

  /// 在互斥锁内基于最新本地词库与同步状态提交双向合并结果，
  /// 防止云同步网络往返期间并发发生的本地新增/编辑/删除被旧快照覆盖。
  Future<void> commitMergeSyncOutcome({
    required ({
      List<PromptComboEntry> entries,
      PromptLibrarySyncState syncState,
    })
    Function(
      List<PromptComboEntry> currentEntries,
      PromptLibrarySyncState currentSyncState,
    )
    resolveOutcome,
  }) async {
    late final List<PromptComboEntry> finalEntries;
    await _mutationLock.runExclusive(() async {
      final currentEntries = await _ensureEntriesLoaded();
      final currentSyncState = await loadSyncState();
      final resolved = resolveOutcome(currentEntries, currentSyncState);
      finalEntries = resolved.entries;
      await _saveEntriesUnlocked(finalEntries);
      await saveSyncState(resolved.syncState);
    });
    final inboxItems = await loadInboxItems();
    final activePaths = <String>{
      ...finalEntries.expand((e) => e.managedImagePaths),
      ...inboxItems.expand((i) => i.managedImagePaths),
    };
    await pruneOrphanedManagedPreviews(activePaths);
  }

  // ------------------------- 待整理区 (Inbox) -------------------------

  Future<List<PromptInboxItem>> loadInboxItems() =>
      _inboxStore.loadInboxItems();

  Future<void> saveInboxItems(List<PromptInboxItem> items) =>
      _inboxStore.saveInboxItems(items);

  Future<PromptInboxItem> addInboxItem(PromptInboxItem item) =>
      _inboxStore.addInboxItem(item);

  Future<void> updateInboxItem(PromptInboxItem item) =>
      _inboxStore.updateInboxItem(item);

  Future<void> deleteInboxItem(String id) => _inboxStore.deleteInboxItems([id]);

  Future<int> deleteInboxItems(Iterable<String> ids) =>
      _inboxStore.deleteInboxItems(ids);

  Future<void> clearInboxItems() => _inboxStore.clearInboxItems();

  // ------------------------- 托管预览图与导入导出 -------------------------

  Future<void> pruneOrphanedManagedPreviews(
    Set<String> activePaths, {
    Duration minAge = Duration.zero,
  }) =>
      _previewAssets.pruneOrphanedManagedPreviews(activePaths, minAge: minAge);

  Future<int> cleanupStaleFiles({
    Duration minAge = const Duration(minutes: 10),
  }) => _previewAssets.cleanupStaleFiles(minAge: minAge);

  Future<bool> isManagedPreviewPath(String? rawPath) =>
      _previewAssets.isManagedPreviewPath(rawPath);

  Future<String?> savePreviewImageBytes(
    Uint8List bytes, {
    String extension = 'png',
    String prefix = 'preview',
  }) => _previewAssets.savePreviewImageBytes(
    bytes,
    extension: extension,
    prefix: prefix,
  );

  Future<String?> copyPreviewImageFromPath(String sourcePath) =>
      _previewAssets.copyPreviewImageFromPath(sourcePath);

  /// 导出为 JSON 字符串（剥离本机绝对路径以保证跨设备可移植且不泄露目录结构）
  Future<String> exportToJson() async {
    final list = await loadEntries();
    return jsonEncode(
      list
          .map(
            (e) =>
                PromptLibraryPreviewAssetStore.sanitizeEntryLocalPaths(e)
                    .toJson(),
          )
          .toList(),
    );
  }

  /// 从 JSON 字符串导入词组合条目
  Future<int> importFromJson(String jsonStr, {bool replaceAll = false}) async {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! List) return 0;

    final previewDir = await _getPreviewDir();
    final canonicalPreviewDir = PathConfinement.canonicalizeExistingDir(
      previewDir.path,
    );

    final imported = <PromptComboEntry>[];
    for (final item in decoded) {
      if (item is Map<String, dynamic>) {
        try {
          final parsed = PromptComboEntry.fromJson(item);
          imported.add(
            PromptLibraryPreviewAssetStore.sanitizeEntryLocalPaths(
              parsed,
              canonicalPreviewDir: canonicalPreviewDir,
            ),
          );
        } catch (error, stackTrace) {
          DiagnosticLogger.logError(
            scope: 'PromptLibraryService',
            operation: 'importPromptComboEntry',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }

    if (imported.isEmpty) return 0;

    if (replaceAll) {
      await _mutationLock.runExclusive(() async {
        final prevList = await _loadEntriesUnlocked();
        final importedIds = imported.map((e) => e.id).toSet();
        final removedIds = prevList
            .map((e) => e.id)
            .where((id) => !importedIds.contains(id))
            .toList();
        await _saveEntriesUnlocked(imported);
        await _syncMetadata.recordTombstones(removedIds);
        await _syncMetadata.clearTombstonesForIds(importedIds);
      });
      final inboxItems = await loadInboxItems();
      final activePaths = <String>{
        ...imported.expand((e) => e.managedImagePaths),
        ...inboxItems.expand((i) => i.managedImagePaths),
      };
      unawaited(pruneOrphanedManagedPreviews(activePaths));
      return imported.length;
    }

    return _mutationLock.runExclusive(() async {
      final currentList = await _loadEntriesUnlocked();
      final currentIds = currentList.map((e) => e.id).toSet();
      final addedIds = <String>[];
      var added = 0;
      for (final item in imported) {
        if (!currentIds.contains(item.id)) {
          currentList.add(item);
          addedIds.add(item.id);
          added++;
        }
      }
      await _saveEntriesUnlocked(currentList);
      await _syncMetadata.clearTombstonesForIds(addedIds);
      return added;
    });
  }
}

class _SuggestionEntryIndex {
  _SuggestionEntryIndex({
    required this.sourceEntry,
    required this.titleLower,
    required this.seriesLower,
    required this.categoryLower,
    required this.tagsLower,
    required this.insertText,
    required this.desc,
  });

  factory _SuggestionEntryIndex.fromEntry(PromptComboEntry entry) {
    final insertText = entry.prompt.trim().isNotEmpty
        ? entry.prompt
        : (entry.isStyle
              ? [
                  entry.prefixPrompt.trim(),
                  entry.suffixPrompt.trim(),
                ].where((s) => s.isNotEmpty).join(', ')
              : '');
    final summary = entry.displayPromptSummary.replaceAll('\n', ' · ');
    final desc = entry.tags.isNotEmpty
        ? entry.tags.join(', ')
        : '${entry.category} · $summary';
    return _SuggestionEntryIndex(
      sourceEntry: entry,
      titleLower: entry.title.toLowerCase().replaceAll('_', ' '),
      seriesLower: entry.series.trim().toLowerCase().replaceAll('_', ' '),
      categoryLower: entry.category.toLowerCase(),
      tagsLower: entry.tags
          .map((t) => t.toLowerCase().replaceAll('_', ' '))
          .toList(growable: false),
      insertText: insertText,
      desc: desc,
    );
  }

  PromptComboEntry sourceEntry;
  final String titleLower;
  final String seriesLower;
  final String categoryLower;
  final List<String> tagsLower;
  final String insertText;
  final String desc;

  bool matches(PromptComboEntry entry) {
    final prev = sourceEntry;
    if (identical(prev, entry)) return true;
    if (prev.updatedAt != entry.updatedAt ||
        prev.title != entry.title ||
        prev.series != entry.series ||
        prev.category != entry.category ||
        prev.prompt != entry.prompt ||
        prev.prefixPrompt != entry.prefixPrompt ||
        prev.suffixPrompt != entry.suffixPrompt ||
        prev.styleParams != entry.styleParams ||
        prev.tags.length != entry.tags.length) {
      return false;
    }
    for (var i = 0; i < prev.tags.length; i++) {
      if (prev.tags[i] != entry.tags[i]) return false;
    }
    sourceEntry = entry;
    return true;
  }
}
