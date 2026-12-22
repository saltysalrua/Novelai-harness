import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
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
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 词组合预设库持久化与管理服务
class PromptLibraryService {
  static final PromptLibraryService instance = PromptLibraryService._();

  PromptLibraryService._();
  factory PromptLibraryService() => instance;

  String? _customStorageDir;
  final AsyncLock _writeLock = AsyncLock();
  List<PromptComboEntry>? _cachedEntries;
  List<PromptInboxItem>? _cachedInboxItems;
  PromptLibrarySyncState? _cachedSyncState;
  CloudSyncState? _cachedCloudSyncState;
  List<CloudSyncHistoryRecord>? _cachedCloudSyncHistory;

  /// 获取当前已加载的词库条目内存缓存 (未显式加载时视为空)
  List<PromptComboEntry> get cachedEntries => _cachedEntries ?? const [];

  /// 获取当前已加载的待整理区条目内存缓存
  List<PromptInboxItem> get cachedInboxItems => _cachedInboxItems ?? const [];

  /// 获取当前已加载的同步状态内存缓存
  PromptLibrarySyncState? get cachedSyncState => _cachedSyncState;

  /// 用于测试或自定义设置的存储根目录
  void setCustomStorageDirectory(String? dir) {
    _customStorageDir = dir;
    _cachedEntries = null;
    _cachedInboxItems = null;
    _cachedSyncState = null;
    _cachedCloudSyncState = null;
    _cachedCloudSyncHistory = null;
  }

  /// 获取存储词库数据的目标文件
  Future<File> _getDataFile() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(baseDir, 'prompt_library.json'));
  }

  /// 获取存储待整理区数据的目标文件
  Future<File> _getInboxFile() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(baseDir, 'prompt_library_inbox.json'));
  }

  /// 获取同步状态持久化文件 (删除墓碑与图片哈希缓存)
  Future<File> _getSyncStateFile() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(baseDir, 'prompt_library_sync_state.json'));
  }

  /// 获取全域云同步状态持久化文件 (各作用域游标/墓碑/每日请求计数)
  Future<File> _getCloudSyncStateFile() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(baseDir, 'cloud_sync_state.json'));
  }

  /// 获取全域云同步历史记录文件 (最近 N 次同步明细 Diff)
  Future<File> _getCloudSyncHistoryFile() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return File(p.join(baseDir, 'cloud_sync_history.json'));
  }

  /// 获取本地预览图存储目录
  Future<Directory> _getPreviewDir() async {
    final baseDir = _customStorageDir ?? (await _getAppSupportDir()).path;
    final dir = Directory(p.join(baseDir, 'prompt_previews'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// 获取托管预览图目录 (供同步服务复用或清理孤儿缓存)
  Future<Directory> getPreviewDirectory() => _getPreviewDir();

  Future<Directory> _getAppSupportDir() async {
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return Directory.current;
    }
  }

  /// 加载所有词组合条目 (不播种任何默认数据：文件不存在或为空即空词库，
  /// 用户删除的条目不会以任何形式复活)
  Future<List<PromptComboEntry>> loadEntries() async {
    final file = await _getDataFile();
    if (!file.existsSync()) {
      // 返回可增长列表 (addEntry 等会直接在返回值上修改)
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

  Future<void> _atomicWriteString(File file, String content) => _writeLock
      .runExclusive(() => AtomicFileWriter.writeString(file, content));

  /// 持久化保存词组合列表
  Future<void> saveEntries(List<PromptComboEntry> entries) async {
    _cachedEntries = List.from(entries);
    final file = await _getDataFile();
    final jsonList = entries.map((e) => e.toJson()).toList();
    await _atomicWriteString(file, jsonEncode(jsonList));
  }

  /// 搜索词库中的所有词组合条目 (含角色与非角色) 并转换为自动补全建议 (TagSuggestion)
  /// 角色分类同样只提取主提示词作为 insertText，使用同等标准打分参与公平排序
  List<TagSuggestion> searchAsSuggestions(String query, {int limit = 5}) {
    final q = query.trim().toLowerCase().replaceAll('_', ' ');
    if (q.isEmpty) return const [];
    final entries = cachedEntries;
    if (entries.isEmpty) return const [];

    final isCjk = q.runes.any((r) => r >= 0x4E00 && r <= 0x9FFF);
    final minFuzzyLen = isCjk ? 2 : 3;
    final results = <TagSuggestion>[];

    for (final entry in entries) {
      final titleLower = entry.title.toLowerCase().replaceAll('_', ' ');
      final seriesLower = entry.series.trim().toLowerCase().replaceAll(
        '_',
        ' ',
      );
      final categoryLower = entry.category.toLowerCase();
      final tagsLower = entry.tags
          .map((t) => t.toLowerCase().replaceAll('_', ' '))
          .toList(growable: false);

      double score = 0.0;
      if (titleLower == q) {
        score = 1500.0; // 完全精确匹配 (与 Danbooru 精确匹配同分)
      } else if (titleLower.startsWith(q)) {
        score = 1000.0; // 名称前缀匹配
      } else if (seriesLower.isNotEmpty && seriesLower == q) {
        score = 950.0; // 系列名精确匹配
      } else if (tagsLower.any((t) => t == q)) {
        score = 900.0; // 标签完全匹配
      } else if (seriesLower.isNotEmpty &&
          seriesLower.startsWith(q) &&
          q.length >= 2) {
        score = 650.0; // 系列名前缀匹配
      } else if (tagsLower.any((t) => t.startsWith(q)) &&
          q.length >= minFuzzyLen) {
        score = 600.0; // 标签前缀匹配
      } else if (titleLower.contains(q) && q.length >= 2) {
        score = 450.0; // 名称包含匹配
      } else if (seriesLower.isNotEmpty &&
          seriesLower.contains(q) &&
          q.length >= 2) {
        score = 430.0; // 系列名包含匹配
      } else if (tagsLower.any((t) => t.contains(q)) &&
          q.length >= minFuzzyLen) {
        score = 420.0; // 标签包含匹配
      } else if (categoryLower.startsWith(q) && q.length >= 2) {
        score = 400.0; // 分类前缀匹配
      }

      if (score > 0) {
        final insertText = entry.prompt.trim().isNotEmpty
            ? entry.prompt
            : (entry.isStyle
                  ? [
                      entry.prefixPrompt.trim(),
                      entry.suffixPrompt.trim(),
                    ].where((s) => s.isNotEmpty).join(', ')
                  : '');
        if (insertText.isEmpty) continue;

        // 辅助描述：若有 tags 则展示 tags，否则展示分类与摘要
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
    }

    results.sort((a, b) => b.score.compareTo(a.score));
    if (results.length > limit) {
      return results.sublist(0, limit);
    }
    return results;
  }

  /// 加载同步状态 (墓碑与本地预览图哈希缓存)
  Future<PromptLibrarySyncState> loadSyncState() async {
    if (_cachedSyncState != null) return _cachedSyncState!;
    final file = await _getSyncStateFile();
    if (!file.existsSync()) {
      _cachedSyncState = const PromptLibrarySyncState();
      return _cachedSyncState!;
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _cachedSyncState = PromptLibrarySyncState.fromJson(decoded);
        return _cachedSyncState!;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadSyncState',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedSyncState = const PromptLibrarySyncState();
    return _cachedSyncState!;
  }

  /// 持久化保存同步状态
  Future<void> saveSyncState(PromptLibrarySyncState state) async {
    _cachedSyncState = state;
    final file = await _getSyncStateFile();
    await _atomicWriteString(file, jsonEncode(state.toJson()));
  }

  /// 加载全域云同步持久化状态
  Future<CloudSyncState> loadCloudSyncState() async {
    if (_cachedCloudSyncState != null) return _cachedCloudSyncState!;
    final file = await _getCloudSyncStateFile();
    if (!file.existsSync()) {
      _cachedCloudSyncState = const CloudSyncState();
      return _cachedCloudSyncState!;
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _cachedCloudSyncState = CloudSyncState.fromJson(decoded);
        return _cachedCloudSyncState!;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadCloudSyncState',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedCloudSyncState = const CloudSyncState();
    return _cachedCloudSyncState!;
  }

  /// 保存全域云同步持久化状态
  Future<void> saveCloudSyncState(CloudSyncState state) async {
    _cachedCloudSyncState = state;
    final file = await _getCloudSyncStateFile();
    await _atomicWriteString(file, jsonEncode(state.toJson()));
  }

  /// 加载全域云同步历史记录（按时间倒序，最多保留最近 20 条）
  Future<List<CloudSyncHistoryRecord>> loadCloudSyncHistory() async {
    if (_cachedCloudSyncHistory != null) {
      return List.unmodifiable(_cachedCloudSyncHistory!);
    }
    final file = await _getCloudSyncHistoryFile();
    if (!file.existsSync()) {
      _cachedCloudSyncHistory = const [];
      return const [];
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final parsed = [
          for (final item in decoded)
            if (item is Map)
              CloudSyncHistoryRecord.fromJson(Map<String, dynamic>.from(item)),
        ];
        _cachedCloudSyncHistory = parsed;
        return List.unmodifiable(parsed);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadCloudSyncHistory',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedCloudSyncHistory = const [];
    return const [];
  }

  /// 追加一条云同步历史记录并裁剪上限（默认保留最近 20 条）
  Future<List<CloudSyncHistoryRecord>> appendCloudSyncHistory(
    CloudSyncHistoryRecord record, {
    int maxRecords = 20,
  }) async {
    final existing = await loadCloudSyncHistory();
    final next = <CloudSyncHistoryRecord>[
      record,
      ...existing.where((r) => r.id != record.id),
    ];
    final trimmed = next.length > maxRecords
        ? next.sublist(0, maxRecords)
        : next;
    _cachedCloudSyncHistory = trimmed;
    final file = await _getCloudSyncHistoryFile();
    await _atomicWriteString(
      file,
      jsonEncode([for (final r in trimmed) r.toJson()]),
    );
    return List.unmodifiable(trimmed);
  }

  /// 记录指定作用域下的删除墓碑（如待整理区条目删除）
  Future<void> recordScopeTombstones(
    String scopeId,
    Iterable<String> keys,
  ) async {
    final targetKeys = keys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet();
    if (targetKeys.isEmpty) return;
    final state = await loadCloudSyncState();
    final nextMap = <String, Map<String, DateTime>>{
      for (final e in state.scopeTombstones.entries)
        e.key: Map<String, DateTime>.from(e.value),
    };
    final scopeMap = nextMap.putIfAbsent(scopeId, () => <String, DateTime>{});
    final now = DateTime.now().toUtc();
    for (final key in targetKeys) {
      scopeMap[key] = now;
    }
    await saveCloudSyncState(state.copyWith(scopeTombstones: nextMap));
  }

  /// 清除指定作用域下的墓碑（当条目重新创建或恢复时）
  Future<void> clearScopeTombstones(
    String scopeId,
    Iterable<String> keys,
  ) async {
    final targetKeys = keys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet();
    if (targetKeys.isEmpty) return;
    final state = await loadCloudSyncState();
    final existing = state.scopeTombstones[scopeId];
    if (existing == null || !targetKeys.any(existing.containsKey)) return;
    final nextMap = <String, Map<String, DateTime>>{
      for (final e in state.scopeTombstones.entries)
        e.key: Map<String, DateTime>.from(e.value),
    };
    nextMap[scopeId]?.removeWhere((k, _) => targetKeys.contains(k));
    await saveCloudSyncState(state.copyWith(scopeTombstones: nextMap));
  }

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

  /// 清理托管预览目录中不再被任何活跃条目引用的文件
  Future<void> pruneOrphanedManagedPreviews(
    Set<String> activePaths, {
    Duration minAge = Duration.zero,
  }) async {
    try {
      final previewDir = await _getPreviewDir();
      if (!previewDir.existsSync()) return;
      final normalizedActive = activePaths.map(p.normalize).toSet();
      final cutoff = DateTime.now().subtract(minAge);
      await for (final entity in previewDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final normalized = p.normalize(entity.path);
        if (normalizedActive.contains(normalized)) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete();
          PromptImageProbe.invalidate(entity.path);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// 清理存储目录与托管预览目录中残留的 `.tmp` 临时文件及孤儿预览图。
  /// 仅当 `prompt_library.json` 与 `prompt_library_inbox.json` 均可正常解析（或尚未创建）时
  /// 才回收孤儿预览图，防止配置损坏时误删图片；同时跳过近期写入文件避免与编辑草稿竞态。
  Future<int> cleanupStaleFiles({
    Duration minAge = const Duration(minutes: 10),
  }) async {
    String baseDirPath;
    if (_customStorageDir != null) {
      baseDirPath = _customStorageDir!;
    } else {
      try {
        baseDirPath = (await getApplicationSupportDirectory()).path;
      } catch (_) {
        return 0;
      }
    }

    final baseDir = Directory(baseDirPath);
    if (!await baseDir.exists()) return 0;
    final previewDir = Directory(p.join(baseDirPath, 'prompt_previews'));
    final cutoff = DateTime.now().subtract(minAge);
    var removed = 0;

    // 1. 清理历史崩溃残留的原子写 .tmp 文件
    for (final dir in [baseDir, previewDir]) {
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File || !entity.path.endsWith('.tmp')) continue;
          try {
            if (minAge > Duration.zero) {
              final stat = await entity.stat();
              if (stat.modified.isAfter(cutoff)) continue;
            }
            await entity.delete();
            removed++;
          } catch (_) {}
        }
      } catch (_) {}
    }

    // 2. 校验主库与待整理区均可无损解析后，回收未被引用的孤儿托管预览图
    if (!await previewDir.exists()) return removed;
    final activePaths = <String>{};
    if (!await _collectManagedPathsFromJsonFile(
          File(p.join(baseDirPath, 'prompt_library.json')),
          (item) => PromptComboEntry.fromJson(item).managedImagePaths,
          activePaths,
        ) ||
        !await _collectManagedPathsFromJsonFile(
          File(p.join(baseDirPath, 'prompt_library_inbox.json')),
          (item) => PromptInboxItem.fromJson(item).managedImagePaths,
          activePaths,
        )) {
      return removed;
    }

    final normalizedActive = activePaths.map(p.normalize).toSet();
    try {
      await for (final entity in previewDir.list(followLinks: false)) {
        if (entity is! File || entity.path.endsWith('.tmp')) continue;
        if (normalizedActive.contains(p.normalize(entity.path))) continue;
        try {
          if (minAge > Duration.zero) {
            final stat = await entity.stat();
            if (stat.modified.isAfter(cutoff)) continue;
          }
          await entity.delete();
          PromptImageProbe.invalidate(entity.path);
          removed++;
        } catch (_) {}
      }
    } catch (_) {}
    return removed;
  }

  Future<bool> _collectManagedPathsFromJsonFile(
    File file,
    Iterable<String> Function(Map<String, dynamic> item) extractPaths,
    Set<String> out,
  ) async {
    if (!file.existsSync()) return true;
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return true;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) return false;
        out.addAll(extractPaths(item));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearTombstonesForIds(Iterable<String> ids) async {
    final targetIds = ids.where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return;
    final state = await loadSyncState();
    if (!targetIds.any(state.tombstones.containsKey)) return;
    final nextTombstones = Map<String, DateTime>.from(state.tombstones)
      ..removeWhere((key, _) => targetIds.contains(key));
    await saveSyncState(state.copyWith(tombstones: nextTombstones));
  }

  Future<void> _recordTombstones(Iterable<String> ids) async {
    final targetIds = ids.where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return;
    final state = await loadSyncState();
    final now = DateTime.now().toUtc();
    final nextTombstones = Map<String, DateTime>.from(state.tombstones);
    for (final id in targetIds) {
      nextTombstones[id] = now;
    }
    await saveSyncState(state.copyWith(tombstones: nextTombstones));
  }

  /// 添加词组合条目
  Future<PromptComboEntry> addEntry(PromptComboEntry entry) async {
    final list = await loadEntries();
    list.insert(0, entry);
    await saveEntries(list);
    await _clearTombstonesForIds([entry.id]);
    return entry;
  }

  /// 校验 [rawPath] 是否为位于托管 `prompt_previews` 目录内的规范常规文件（展开符号链接后判定）。
  Future<bool> isManagedPreviewPath(String? rawPath) async {
    if (rawPath == null || rawPath.trim().isEmpty) return false;
    final previewDir = await _getPreviewDir();
    return PathConfinement.isFileConfinedToDir(rawPath, previewDir.path);
  }

  /// 仅当预览图位于本地托管预览目录内才删除 (导入的外部 JSON 可能携带任意路径或越界符号链接，
  /// 不能信任其中的 previewImagePath 指向的文件)
  Future<void> _deleteManagedPreviewFile(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final previewDir = await _getPreviewDir();
      final canonicalDir = PathConfinement.canonicalizeExistingDir(
        previewDir.path,
      );
      if (canonicalDir == null) return;
      final confined = PathConfinement.resolveConfinedFile(path, [
        canonicalDir,
      ]);
      if (confined == null) return;
      if (confined.existsSync()) {
        confined.deleteSync();
      }
      PromptImageProbe.invalidate(path);
      if (confined.path != path) {
        PromptImageProbe.invalidate(confined.path);
      }
    } catch (_) {}
  }

  /// 更新词组合条目 (预览图/参考图被更换或移除时自动清理不再被引用的旧托管文件)
  Future<void> updateEntry(PromptComboEntry entry) async {
    final list = await loadEntries();
    final idx = list.indexWhere((e) => e.id == entry.id);
    if (idx != -1) {
      final oldPaths = list[idx].managedImagePaths.toSet();
      list[idx] = entry;
      await saveEntries(list);
      await _clearTombstonesForIds([entry.id]);
      final inboxItems = await loadInboxItems();
      final remainingPaths = <String>{
        ...list.expand((e) => e.managedImagePaths),
        ...inboxItems.expand((i) => i.managedImagePaths),
      };
      for (final oldPath in oldPaths) {
        if (!remainingPaths.contains(oldPath)) {
          await _deleteManagedPreviewFile(oldPath);
        }
      }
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
      await _clearTombstonesForIds(targetIds);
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
      await _clearTombstonesForIds(updatedIds);
    }
    return updatedIds.length;
  }

  /// 删除词组合条目 (同时记录删除墓碑，供多端云同步感知删除)
  Future<void> deleteEntry(String id) async {
    final list = await loadEntries();
    final idx = list.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final item = list[idx];
      final oldPaths = item.managedImagePaths.toSet();
      list.removeAt(idx);
      await saveEntries(list);
      await _recordTombstones([id]);
      final inboxItems = await loadInboxItems();
      final remainingPaths = <String>{
        ...list.expand((e) => e.managedImagePaths),
        ...inboxItems.expand((i) => i.managedImagePaths),
      };
      for (final oldPath in oldPaths) {
        if (!remainingPaths.contains(oldPath)) {
          await _deleteManagedPreviewFile(oldPath);
        }
      }
    }
  }

  // ------------------------- 待整理区 (Inbox) -------------------------

  /// 加载待整理区条目列表
  Future<List<PromptInboxItem>> loadInboxItems() async {
    final file = await _getInboxFile();
    if (!file.existsSync()) {
      _cachedInboxItems = [];
      return [];
    }
    try {
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is List) {
        final list = <PromptInboxItem>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            try {
              list.add(PromptInboxItem.fromJson(item));
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'PromptLibraryService',
                operation: 'parsePromptInboxItem',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
        }
        _cachedInboxItems = list;
        unawaited(PromptImageProbe.warmUpPaths(list.map((e) => e.imagePath)));
        return list;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadInboxItems',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedInboxItems = [];
    return [];
  }

  /// 持久化保存待整理区列表
  Future<void> saveInboxItems(List<PromptInboxItem> items) async {
    _cachedInboxItems = List.from(items);
    final file = await _getInboxFile();
    final jsonList = items.map((e) => e.toJson()).toList();
    await _atomicWriteString(file, jsonEncode(jsonList));
  }

  /// 添加条目到待整理区头部
  Future<PromptInboxItem> addInboxItem(PromptInboxItem item) async {
    final list = await loadInboxItems();
    list.insert(0, item);
    await saveInboxItems(list);
    return item;
  }

  /// 更新待整理区条目（保留或清理不再被引用的旧托管图片）
  Future<void> updateInboxItem(PromptInboxItem item) async {
    final list = await loadInboxItems();
    final idx = list.indexWhere((e) => e.id == item.id);
    if (idx == -1) return;
    final oldPaths = list[idx].managedImagePaths.toSet();
    list[idx] = item;
    await saveInboxItems(list);
    if (oldPaths.isNotEmpty) {
      final entries = await loadEntries();
      final remainingPaths = <String>{
        ...entries.expand((e) => e.managedImagePaths),
        ...list.expand((i) => i.managedImagePaths),
      };
      for (final oldPath in oldPaths) {
        if (!remainingPaths.contains(oldPath)) {
          await _deleteManagedPreviewFile(oldPath);
        }
      }
    }
  }

  /// 删除单条待整理区条目 (仅当图片不再被任何词库正式条目或待整理条目引用时才清理磁盘文件)
  Future<void> deleteInboxItem(String id) async {
    await deleteInboxItems([id]);
  }

  /// 批量删除待整理区条目，返回实际删除数量
  Future<int> deleteInboxItems(Iterable<String> ids) async {
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return 0;

    final list = await loadInboxItems();
    final removedPaths = <String>{};
    var removedCount = 0;
    list.removeWhere((item) {
      if (targetIds.contains(item.id)) {
        removedPaths.addAll(item.managedImagePaths);
        removedCount++;
        return true;
      }
      return false;
    });
    if (removedCount == 0) return 0;

    await saveInboxItems(list);
    await recordScopeTombstones(CloudSyncScope.promptInbox.id, targetIds);
    if (removedPaths.isNotEmpty) {
      final entries = await loadEntries();
      final remainingPaths = <String>{
        ...entries.expand((e) => e.managedImagePaths),
        ...list.expand((i) => i.managedImagePaths),
      };
      for (final oldPath in removedPaths) {
        if (!remainingPaths.contains(oldPath)) {
          await _deleteManagedPreviewFile(oldPath);
        }
      }
    }
    return removedCount;
  }

  /// 清空待整理区 (保留被正式词库条目引用的图片文件)
  Future<void> clearInboxItems() async {
    final list = await loadInboxItems();
    if (list.isEmpty) return;
    final removedIds = list.map((i) => i.id).toList(growable: false);
    final removedPaths = list.expand((i) => i.managedImagePaths).toSet();
    await saveInboxItems(const []);
    await recordScopeTombstones(CloudSyncScope.promptInbox.id, removedIds);
    if (removedPaths.isNotEmpty) {
      final entries = await loadEntries();
      final remainingPaths = entries.expand((e) => e.managedImagePaths).toSet();
      for (final oldPath in removedPaths) {
        if (!remainingPaths.contains(oldPath)) {
          await _deleteManagedPreviewFile(oldPath);
        }
      }
    }
  }

  /// 保存图片字节到本地托管目录并返回持久化路径（预览图 / 精准参考图 / Vibe 原图共用）
  Future<String?> savePreviewImageBytes(
    Uint8List bytes, {
    String extension = 'png',
    String prefix = 'preview',
  }) async {
    if (bytes.isEmpty) return null;
    try {
      final previewDir = await _getPreviewDir();
      final hash = md5.convert(bytes).toString().substring(0, 12);
      final safePrefix = prefix.trim().isEmpty ? 'preview' : prefix.trim();
      // 按内容哈希命名自动去重：同图不重复落盘，降低托管目录体积膨胀
      final filename = '${safePrefix}_$hash.$extension';
      final file = File(p.join(previewDir.path, filename));
      if (!await file.exists()) {
        await AtomicFileWriter.writeBytes(file, bytes);
      }
      PromptImageProbe.recordBytes(file.path, bytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// 将外部图片文件复制到本地安全预览图目录
  Future<String?> copyPreviewImageFromPath(String sourcePath) async {
    final sourceFile = File(sourcePath);
    if (!sourceFile.existsSync()) return null;
    try {
      final bytes = await sourceFile.readAsBytes();
      final ext = p.extension(sourcePath).replaceAll('.', '').toLowerCase();
      return await savePreviewImageBytes(
        bytes,
        extension: ext.isNotEmpty ? ext : 'png',
      );
    } catch (_) {
      return null;
    }
  }

  /// 清除或约束词库条目中的本地文件路径，仅保留规范位于 [canonicalPreviewDir] 内的文件。
  /// 当 [canonicalPreviewDir] 为 null 时清除所有本地路径（用于可移植 JSON 导出）。
  static PromptComboEntry _sanitizeEntryLocalPaths(
    PromptComboEntry entry, {
    String? canonicalPreviewDir,
  }) {
    String? keepIfConfined(String? rawPath) {
      if (canonicalPreviewDir == null) return null;
      final resolved = PathConfinement.resolveConfinedFile(rawPath, [
        canonicalPreviewDir,
      ]);
      return resolved?.path;
    }

    final safePreview = keepIfConfined(entry.previewImagePath);

    final safePrecise = <PromptLibraryPreciseRef>[];
    for (final ref in entry.preciseReferences) {
      final resolved = keepIfConfined(ref.imagePath);
      if (resolved != null) {
        safePrecise.add(ref.copyWith(imagePath: resolved));
      }
    }

    final safeVibes = <PromptLibraryVibeRef>[];
    for (final vibe in entry.vibeReferences) {
      final safeRaw = keepIfConfined(vibe.rawImagePath);
      final safeThumb = keepIfConfined(vibe.thumbnailPath);
      final sanitized = vibe.copyWith(
        rawImagePath: safeRaw,
        clearRawImagePath: safeRaw == null,
        thumbnailPath: safeThumb,
        clearThumbnailPath: safeThumb == null,
      );
      if (sanitized.hasImageOrEncoding) {
        safeVibes.add(sanitized);
      }
    }

    return entry.copyWith(
      previewImagePath: safePreview,
      clearPreviewImage: safePreview == null,
      preciseReferences: safePrecise,
      vibeReferences: safeVibes,
    );
  }

  /// 导出为 JSON 字符串（剥离本机绝对路径以保证跨设备可移植且不泄露目录结构）
  Future<String> exportToJson() async {
    final list = await loadEntries();
    return jsonEncode(
      list.map((e) => _sanitizeEntryLocalPaths(e).toJson()).toList(),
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
            _sanitizeEntryLocalPaths(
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
      await _recordTombstones(removedIds);
      await _clearTombstonesForIds(importedIds);
      final inboxItems = await loadInboxItems();
      final activePaths = <String>{
        ...imported.expand((e) => e.managedImagePaths),
        ...inboxItems.expand((i) => i.managedImagePaths),
      };
      unawaited(pruneOrphanedManagedPreviews(activePaths));
      return imported.length;
    } else {
      final currentList = await loadEntries();
      final currentIds = currentList.map((e) => e.id).toSet();
      final addedIds = <String>[];
      int added = 0;
      for (final item in imported) {
        if (!currentIds.contains(item.id)) {
          currentList.add(item);
          addedIds.add(item.id);
          added++;
        }
      }
      await saveEntries(currentList);
      await _clearTombstonesForIds(addedIds);
      return added;
    }
  }
}
