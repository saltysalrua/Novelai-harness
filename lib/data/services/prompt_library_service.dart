import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/atomic_file_writer.dart';
import 'package:novelai_harness/data/services/novelai_service.dart'
    show AsyncLock;
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:novelai_harness/data/services/prompt_image_probe.dart';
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
    );
    _previewAssets = PromptLibraryPreviewAssetStore(
      resolveBaseDirectoryPath: _resolveBaseDirectoryPathOrNull,
      resolvePreviewDirectory: _getPreviewDir,
    );
    _inboxStore = PromptLibraryInboxStore(
      resolveDataFile: _getStorageFile,
      atomicWriteString: _atomicWriteString,
      loadEntries: loadEntries,
      syncMetadata: _syncMetadata,
      previewAssets: _previewAssets,
    );
  }
  factory PromptLibraryService() => instance;

  String? _customStorageDir;
  final AsyncLock _writeLock = AsyncLock();
  List<PromptComboEntry>? _cachedEntries;
  late final PromptLibrarySyncMetadataStore _syncMetadata;
  late final PromptLibraryPreviewAssetStore _previewAssets;
  late final PromptLibraryInboxStore _inboxStore;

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
  Future<List<PromptComboEntry>> loadEntries() async {
    final file = await _getStorageFile('prompt_library.json');
    if (!file.existsSync()) {
      _cachedEntries = [];
      return [];
    }

    try {
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is List) {
        final list = <PromptComboEntry>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            try {
              list.add(PromptComboEntry.fromJson(item));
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
  Future<void> saveEntries(List<PromptComboEntry> entries) async {
    _cachedEntries = List.from(entries);
    final file = await _getStorageFile('prompt_library.json');
    final jsonList = entries.map((e) => e.toJson()).toList();
    await _atomicWriteString(file, jsonEncode(jsonList));
  }

  /// 搜索词库中的所有词组合条目 (含角色与非角色) 并转换为自动补全建议 (TagSuggestion)
  List<TagSuggestion> searchAsSuggestions(String query, {int limit = 5}) {
    final q = query.trim().toLowerCase().replaceAll('_', ' ');
    if (q.isEmpty) return const [];
    final entries = cachedEntries;
    if (entries.isEmpty) return const [];

    final isCjk = q.runes.any((r) => r >= 0x4E00 && r <= 0x9FFF);
    final minFuzzyLen = isCjk ? 2 : 3;
    final results = <TagSuggestion>[];

    for (final entry in entries) {
      final score = _scoreEntryForQuery(entry, q, minFuzzyLen);
      if (score <= 0) continue;

      final insertText = entry.prompt.trim().isNotEmpty
          ? entry.prompt
          : (entry.isStyle
                ? [
                    entry.prefixPrompt.trim(),
                    entry.suffixPrompt.trim(),
                  ].where((s) => s.isNotEmpty).join(', ')
                : '');
      if (insertText.isEmpty) continue;

      final summary = entry.displayPromptSummary.replaceAll('\n', ' · ');
      final desc = entry.tags.isNotEmpty
          ? entry.tags.join(', ')
          : '${entry.category} · $summary';

      results.add(
        TagSuggestion(
          tag: entry.title,
          category: entry.isCharacter
              ? DanbooruTagCategory.character
              : DanbooruTagCategory.meta,
          customCategoryLabel: entry.category,
          translation: desc,
          insertText: insertText,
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

  static double _scoreEntryForQuery(
    PromptComboEntry entry,
    String q,
    int minFuzzyLen,
  ) {
    final titleLower = entry.title.toLowerCase().replaceAll('_', ' ');
    final seriesLower = entry.series.trim().toLowerCase().replaceAll('_', ' ');
    final categoryLower = entry.category.toLowerCase();
    final tagsLower = entry.tags
        .map((t) => t.toLowerCase().replaceAll('_', ' '))
        .toList(growable: false);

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
    final list = await loadEntries();
    list.insert(0, entry);
    await saveEntries(list);
    await _syncMetadata.clearTombstonesForIds([entry.id]);
    return entry;
  }

  /// 更新词组合条目 (预览图/参考图被更换或移除时自动清理不再被引用的旧托管文件)
  Future<void> updateEntry(PromptComboEntry entry) async {
    final list = await loadEntries();
    final idx = list.indexWhere((e) => e.id == entry.id);
    if (idx != -1) {
      final oldPaths = list[idx].managedImagePaths.toSet();
      list[idx] = entry;
      await saveEntries(list);
      await _syncMetadata.clearTombstonesForIds([entry.id]);
      await _cleanupRemovedEntryPaths(oldPaths, list);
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
    final list = await loadEntries();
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
      await saveEntries(list);
      await _syncMetadata.clearTombstonesForIds(targetIds);
    }
    return changed;
  }

  /// 重命名或解散指定系列（[newSeriesName] 为空字符串时解散该系列，仅清空系列标记不删除词条）
  Future<int> renameSeries(String oldSeriesName, String newSeriesName) async {
    final oldKey = oldSeriesName.trim().toLowerCase();
    if (oldKey.isEmpty) return 0;
    final cleanNext = newSeriesName.trim();
    final list = await loadEntries();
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
      await saveEntries(list);
      await _syncMetadata.clearTombstonesForIds(updatedIds);
    }
    return updatedIds.length;
  }

  /// 删除词组合条目 (同时记录删除墓碑，供多端云同步感知删除)
  Future<void> deleteEntry(String id) async {
    final list = await loadEntries();
    final idx = list.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final oldPaths = list[idx].managedImagePaths.toSet();
      list.removeAt(idx);
      await saveEntries(list);
      await _syncMetadata.recordTombstones([id]);
      await _cleanupRemovedEntryPaths(oldPaths, list);
    }
  }

  Future<void> _cleanupRemovedEntryPaths(
    Set<String> oldPaths,
    List<PromptComboEntry> remainingEntries,
  ) async {
    final inboxItems = await loadInboxItems();
    final remainingPaths = <String>{
      ...remainingEntries.expand((e) => e.managedImagePaths),
      ...inboxItems.expand((i) => i.managedImagePaths),
    };
    for (final oldPath in oldPaths) {
      if (!remainingPaths.contains(oldPath)) {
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
    await saveEntries(entries);
    await saveSyncState(syncState);
    final inboxItems = await loadInboxItems();
    final activePaths = <String>{
      ...entries.expand((e) => e.managedImagePaths),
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
            (e) => PromptLibraryPreviewAssetStore.sanitizeEntryLocalPaths(
              e,
            ).toJson(),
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
      final prevList = await loadEntries();
      final importedIds = imported.map((e) => e.id).toSet();
      final removedIds = prevList
          .map((e) => e.id)
          .where((id) => !importedIds.contains(id))
          .toList();
      await saveEntries(imported);
      await _syncMetadata.recordTombstones(removedIds);
      await _syncMetadata.clearTombstonesForIds(importedIds);
      final inboxItems = await loadInboxItems();
      final activePaths = <String>{
        ...imported.expand((e) => e.managedImagePaths),
        ...inboxItems.expand((i) => i.managedImagePaths),
      };
      unawaited(pruneOrphanedManagedPreviews(activePaths));
      return imported.length;
    }

    final currentList = await loadEntries();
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
    await saveEntries(currentList);
    await _syncMetadata.clearTombstonesForIds(addedIds);
    return added;
  }
}
