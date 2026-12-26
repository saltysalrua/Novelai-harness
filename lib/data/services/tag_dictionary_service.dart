import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Directory, File, FileSystemException, GZipCodec;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/nai_special_tags.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/isolate_rpc_worker.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/readonly_sqlite_handle.dart';
import 'package:novelai_harness/data/services/tag_dictionary_installed_storage.dart';
import 'package:novelai_harness/data/services/top_k_min_heap.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

part 'tag_dictionary_worker.dart';

/// 主线程点查 LRU 缓存记录 (仅缓存最近访问的 1024 条，占用 < 200KB)
class _TagLookupRecord {
  final String? zh;
  final DanbooruTagCategory category;

  const _TagLookupRecord(this.zh, this.category);
}

/// Danbooru 本地离线标签词典服务 (SQLite + FTS5 引擎，零全表常驻内存)
class TagDictionaryService {
  static final TagDictionaryService instance = TagDictionaryService._();

  TagDictionaryService._() {
    _seedSpecialLookups();
  }

  /// 后台检索 Isolate 开关：
  /// 生产环境默认开启 (短生命周期 Isolate 打开只读 SQLite 检索，不占 UI 主线程)；
  /// widget 测试的 FakeAsync 环境无法处理真实 Isolate 回投，
  /// 相关测试在 setUp 中置 false 退回当前线程 SQLite 查询。
  static bool backgroundSearchEnabled = true;

  static const int _lookupLruCapacity = 1024;
  static const int _queryCacheCapacity = 256;
  static const String _dbFileName = 'danbooru_dict.db';

  Database? _db;
  PreparedStatement? _lookupStmt;
  String? _canonicalDbPath;
  String? _dbPath;
  bool _loaded = false;
  bool _loadedFromInstalled = false;
  int _entryCount = 0;
  int _revision = 0;
  int _activeSearchCount = 0;
  Completer<void>? _searchDrainCompleter;
  Future<void> _replaceQueue = Future.value();
  Future<void>? _loadingFuture;
  _TagDictionarySearchWorker? _searchWorker;
  Future<_TagDictionarySearchWorker>? _searchWorkerStarting;
  final List<Future<void> Function()> _beforeDbReplaceHooks =
      <Future<void> Function()>[];

  /// 注册词库 SQLite 热替换前的句柄释放钩子（供其他只读打开 `danbooru_dict.db` 的后台 Worker 使用）
  void addBeforeDbReplaceHook(Future<void> Function() hook) {
    if (!_beforeDbReplaceHooks.contains(hook)) {
      _beforeDbReplaceHooks.add(hook);
    }
  }

  /// 移除词库 SQLite 热替换前的句柄释放钩子
  void removeBeforeDbReplaceHook(Future<void> Function() hook) {
    _beforeDbReplaceHooks.remove(hook);
  }

  /// 主线程零全表滞留：始终为 0
  @visibleForTesting
  int get retainedMainEntryCount => 0;

  /// 测试入口：直接验证磁盘 SQLite 词库打开与 meta 读取降级路径
  @visibleForTesting
  bool tryOpenExistingDiskDbForTest(String dbPath) =>
      _tryOpenExistingDiskDb(dbPath);

  /// 当前活跃磁盘 SQLite 路径（供其他后台 Worker 以只读方式打开词典）
  String? get activeDbPath => _dbPath;

  @visibleForTesting
  bool get debugIsSearchWorkerRunning =>
      _searchWorker != null && !_searchWorker!.isClosed;

  /// 是否已直接加载磁盘中已安装的在线更新词库
  bool get loadedFromInstalled => _loadedFromInstalled;

  bool get isLoaded => _loaded;
  int get count => _entryCount;
  int get revision => _revision;

  /// 官方专属词条反查表 (仅数十条，体积极小，覆盖同名 Danbooru 释义)
  final Map<String, String> _specialTagToZh = {};
  final Map<String, DanbooruTagCategory> _specialTagToCat = {};

  /// 主线程点查 LRU 缓存 (上限 1024 条，null 表示已查库但未命中)
  final LinkedHashMap<String, _TagLookupRecord?> _lookupLru =
      LinkedHashMap<String, _TagLookupRecord?>();

  /// 查询结果缓存
  final Map<String, List<TagSuggestion>> _queryCache = {};

  void _seedSpecialLookups() {
    for (final t in kNaiSpecialTags) {
      final key = t.tag.toLowerCase();
      _specialTagToZh[key] = t.displayZh;
      _specialTagToCat[key] = t.category;
    }
  }

  /// 按需打开/构建本地 SQLite 词库 (幂等)
  Future<void> ensureLoaded({String? rawTsvContent}) async {
    if (_loaded && rawTsvContent == null) return;
    if (rawTsvContent != null) {
      await replaceWithContent(rawTsvContent);
      return;
    }
    return _loadingFuture ??= _loadDefault();
  }

  /// 清空查询结果缓存与点查 LRU
  void clearQueryCache() => _queryCache.clear();

  /// 用外部下载的新词库内容整体热替换当前词库 (后台流式事务建库 + 原子 rename)
  Future<void> replaceWithContent(String rawTsv, {bool fromInstalled = false}) {
    final task = _replaceQueue.catchError((Object _) {}).then((_) async {
      await _loadingFuture;
      await _rebuildFromTsv(rawTsv, fromInstalled: fromInstalled);
    });
    _replaceQueue = task;
    return task;
  }

  Future<String?> _resolveDbPath() async {
    if (_canonicalDbPath != null) return _canonicalDbPath;
    try {
      final dir = await getApplicationSupportDirectory();
      final dbDir = Directory(p.join(dir.path, 'tagdict'));
      if (!dbDir.existsSync()) {
        dbDir.createSync(recursive: true);
      }
      _canonicalDbPath = p.join(dbDir.path, _dbFileName);
      _dbPath ??= _canonicalDbPath;
      return _canonicalDbPath;
    } catch (_) {
      // 纯 Dart / 无 path_provider 绑定的测试环境回退内存 SQLite
      return null;
    }
  }

  Future<void> _loadDefault() async {
    try {
      final dbPath = await _resolveDbPath();
      if (dbPath != null && File(dbPath).existsSync()) {
        if (_tryOpenExistingDiskDb(dbPath)) {
          return;
        }
      }

      // 优先读取已安装的在线词库，否则解压内置资产流式建库
      final installed = await TagDictionaryInstalledStorage.instance
          .readInstalledTsvIfPresent();
      if (installed != null) {
        await _rebuildFromTsv(installed, fromInstalled: true);
        return;
      }

      final data = await rootBundle.load('assets/danbooru.tsv.gz');
      final compressed = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await _rebuildFromGzip(compressed);
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryService',
        operation: 'loadBundledDictionary',
        error: e,
        stackTrace: stackTrace,
      );
      _closeDb();
      _entryCount = 0;
      _loaded = true;
      _loadedFromInstalled = false;
    }
  }

  bool _tryOpenExistingDiskDb(String dbPath) {
    try {
      final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      db.execute('PRAGMA cache_size = -1024;');
      final countRows = db.select('SELECT COUNT(*) AS c FROM tags');
      final total = (countRows.first['c'] as int?) ?? 0;
      if (total <= 0) {
        db.dispose();
        return false;
      }
      var schemaOk = false;
      try {
        final schemaRows = db.select(
          "SELECT value FROM meta WHERE key = 'schema_version' LIMIT 1",
        );
        if (schemaRows.isNotEmpty) {
          schemaOk =
              schemaRows.first['value'] == '$_kTagDictionarySchemaVersion';
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'TagDictionaryService',
          operation: 'read schema_version',
          error: e,
          stackTrace: st,
        );
      }
      if (!schemaOk) {
        db.dispose();
        return false;
      }
      var fromInstalled = false;
      try {
        final metaRows = db.select(
          "SELECT value FROM meta WHERE key = 'from_installed' LIMIT 1",
        );
        if (metaRows.isNotEmpty) {
          fromInstalled = metaRows.first['value'] == '1';
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'TagDictionaryService',
          operation: 'readMetaFromInstalled',
          error: error,
          stackTrace: stackTrace,
        );
      }

      _swapDb(db, total, fromInstalled: fromInstalled);
      return true;
    } catch (e, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryService',
        operation: 'openExistingDatabase',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  Future<void> _rebuildFromTsv(
    String rawTsv, {
    required bool fromInstalled,
  }) async {
    final dbPath = await _resolveDbPath();
    if (dbPath == null || !backgroundSearchEnabled) {
      final db = sqlite3.openInMemory();
      final total = _buildSqliteDatabaseFromTsv(
        db,
        rawTsv,
        fromInstalled: fromInstalled,
      );
      _swapDb(db, total, fromInstalled: fromInstalled);
      return;
    }

    final tmpPath = '$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final total = await runIsolated(_buildDiskDbFromTsvTask, (
      tmpPath: tmpPath,
      rawTsv: rawTsv,
      fromInstalled: fromInstalled,
    ));
    await _atomicReplaceAndOpen(
      tmpPath,
      dbPath,
      total,
      fromInstalled: fromInstalled,
    );
  }

  Future<void> _rebuildFromGzip(Uint8List compressed) async {
    final dbPath = await _resolveDbPath();
    if (dbPath == null) {
      final raw = utf8.decode(GZipCodec().decode(compressed));
      final db = sqlite3.openInMemory();
      final total = _buildSqliteDatabaseFromTsv(db, raw, fromInstalled: false);
      _swapDb(db, total, fromInstalled: false);
      return;
    }

    final tmpPath = '$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final total = await runIsolated(_buildDiskDbFromGzipTask, (
      tmpPath: tmpPath,
      gzipBytes: IsolateBytes(compressed),
      fromInstalled: false,
    ));
    await _atomicReplaceAndOpen(tmpPath, dbPath, total, fromInstalled: false);
  }

  Future<void> _waitForActiveSearches() async {
    while (_activeSearchCount > 0) {
      _searchDrainCompleter ??= Completer<void>();
      await _searchDrainCompleter!.future;
    }
  }

  static void _tryDeleteSidecarFiles(String dbPath) {
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final sidecar = File('$dbPath$suffix');
      if (sidecar.existsSync()) {
        try {
          sidecar.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Windows 下将临时 SQLite 替换到目标路径：等待在途检索释放句柄、清理残留 WAL/SHM、
  /// 失败时短退避重试；若目标文件仍被外部进程/杀毒占用，则降级切至带时间戳的独立 DB 文件，
  /// 避免直接失败回退旧词库。
  @visibleForTesting
  static Future<String> replaceDbFileSafely(
    String tmpPath,
    String dbPath, {
    List<Duration> retryDelays = const [
      Duration(milliseconds: 30),
      Duration(milliseconds: 80),
      Duration(milliseconds: 160),
      Duration(milliseconds: 300),
    ],
  }) async {
    final tmpFile = File(tmpPath);
    final target = File(dbPath);

    for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
      _tryDeleteSidecarFiles(dbPath);
      if (target.existsSync()) {
        try {
          target.deleteSync();
        } catch (_) {}
      }
      try {
        tmpFile.renameSync(dbPath);
        _tryDeleteSidecarFiles(tmpPath);
        return dbPath;
      } on FileSystemException {
        if (attempt < retryDelays.length) {
          await Future<void>.delayed(retryDelays[attempt]);
          continue;
        }
      }
    }

    // 目标文件持续被外部占用 (典型为 Windows errno=5): 启用独立版本化 DB 文件，不丢失在线词库
    final dir = p.dirname(dbPath);
    final baseName = p.basenameWithoutExtension(dbPath);
    final ext = p.extension(dbPath);
    final fallbackPath = p.join(
      dir,
      '${baseName}_${DateTime.now().microsecondsSinceEpoch}$ext',
    );
    tmpFile.renameSync(fallbackPath);
    _tryDeleteSidecarFiles(tmpPath);
    return fallbackPath;
  }

  Future<void> _runBeforeDbReplaceHooks() async {
    if (_beforeDbReplaceHooks.isEmpty) return;
    final hooks = List<Future<void> Function()>.of(_beforeDbReplaceHooks);
    for (final hook in hooks) {
      try {
        await hook();
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'TagDictionaryService',
          operation: 'beforeDbReplaceHook',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _atomicReplaceAndOpen(
    String tmpPath,
    String dbPath,
    int total, {
    required bool fromInstalled,
  }) async {
    await _waitForActiveSearches();
    await _closeSearchWorkerDb();
    await _runBeforeDbReplaceHooks();
    _closeDb();
    final activePath = await replaceDbFileSafely(tmpPath, dbPath);
    _dbPath = activePath;
    final db = sqlite3.open(activePath, mode: OpenMode.readOnly);
    db.execute('PRAGMA cache_size = -1024;');
    _swapDb(db, total, fromInstalled: fromInstalled);
    _pruneStaleDbFiles(p.dirname(activePath), keepPath: activePath);
  }

  Future<_TagDictionarySearchWorker> _ensureSearchWorker() async {
    final existing = _searchWorker;
    if (existing != null && !existing.isClosed) {
      return existing;
    }
    final starting = _searchWorkerStarting;
    if (starting != null) return starting;

    final task = () async {
      late final _TagDictionarySearchWorker worker;
      worker = await _TagDictionarySearchWorker.spawn(
        onUnexpectedExit: () {
          if (identical(_searchWorker, worker)) {
            _searchWorker = null;
          }
        },
      );
      _searchWorker = worker;
      return worker;
    }();
    _searchWorkerStarting = task;
    unawaited(
      task.whenComplete(() {
        if (identical(_searchWorkerStarting, task)) {
          _searchWorkerStarting = null;
        }
      }),
    );
    return task;
  }

  Future<void> _closeSearchWorkerDb() async {
    final worker = _searchWorker;
    if (worker == null || worker.isClosed) return;
    try {
      await worker.closeDb();
    } catch (_) {
      await _shutdownSearchWorker();
    }
  }

  Future<void> _shutdownSearchWorker() async {
    final worker = _searchWorker;
    _searchWorker = null;
    if (worker != null) {
      await worker.shutdown();
    }
  }

  static void _pruneStaleDbFiles(String dirPath, {required String keepPath}) {
    try {
      final keepBase = p.basename(keepPath).toLowerCase();
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final lower = name.toLowerCase();
        if (lower == keepBase) continue;
        final isStaleTemp =
            lower.startsWith('danbooru_dict.db.') && lower.endsWith('.tmp');
        final isOldVersioned =
            lower.startsWith('danbooru_dict_') && lower.endsWith('.db');
        if (!isStaleTemp && !isOldVersioned) continue;
        try {
          entity.deleteSync();
          _tryDeleteSidecarFiles(entity.path);
        } catch (_) {}
      }
    } catch (_) {}
  }

  void _swapDb(Database db, int total, {required bool fromInstalled}) {
    _closeDb();
    _db = db;
    _lookupStmt = db.prepare(
      'SELECT zh, cat FROM tags WHERE tag_spaced = ? LIMIT 1',
    );
    _entryCount = total;
    _loadedFromInstalled = fromInstalled;
    _loaded = true;
    _revision++;
    _lookupLru.clear();
    _queryCache.clear();
  }

  void _closeDb() {
    try {
      _lookupStmt?.dispose();
    } catch (_) {}
    _lookupStmt = null;
    try {
      _db?.dispose();
    } catch (_) {}
    _db = null;
  }

  /// 应用退出前主动释放 SQLite 句柄与常驻检索 Worker
  void disposeWorker() {
    _closeDb();
    unawaited(_shutdownSearchWorker());
    _lookupLru.clear();
    _queryCache.clear();
  }

  _TagLookupRecord? _lookupTag(String key) {
    if (_lookupLru.containsKey(key)) {
      final hit = _lookupLru.remove(key);
      _lookupLru[key] = hit;
      return hit;
    }
    final stmt = _lookupStmt;
    if (stmt == null) return null;
    _TagLookupRecord? record;
    try {
      final rows = stmt.select([key]);
      if (rows.isNotEmpty) {
        final row = rows.first;
        final zh = row['zh'] as String?;
        final catCode = (row['cat'] as int?) ?? 0;
        record = _TagLookupRecord(
          (zh != null && zh.isNotEmpty) ? zh : null,
          DanbooruTagCategory.fromCode(catCode.toString()),
        );
      }
    } catch (_) {
      return null;
    }
    if (_lookupLru.length >= _lookupLruCapacity) {
      _lookupLru.remove(_lookupLru.keys.first);
    }
    _lookupLru[key] = record;
    return record;
  }

  /// 快速查询标签中文释义 (官方专属词 → LRU → SQLite 主键点查 → 年代词)
  String? translationOf(String tagName) {
    final key = tagName.trim().replaceAll('_', ' ').toLowerCase();
    final special = _specialTagToZh[key];
    if (special != null) return special;
    final hit = _lookupTag(key);
    if (hit?.zh != null) return hit!.zh;
    return naiYearTagTranslation(key);
  }

  /// 快速查询标签分类 (官方专属词 → LRU → SQLite 主键点查 → 年代词)
  DanbooruTagCategory? categoryOf(String tagName) {
    final key = tagName.trim().replaceAll('_', ' ').toLowerCase();
    final special = _specialTagToCat[key];
    if (special != null) return special;
    final hit = _lookupTag(key);
    if (hit != null) return hit.category;
    return parseNaiYearTag(key) == null ? null : DanbooruTagCategory.meta;
  }

  /// 智能多模态标签搜索 (SQLite FTS5 + B-Tree 前缀扫描 + 精准打分排序)
  Future<List<TagSuggestion>> search(
    String query, {
    int limit = 10,
    DanbooruTagCategory? category,
    bool includePromptCombos = true,
  }) async {
    final rawQ = query.trim().toLowerCase();
    if (rawQ.isEmpty) return const [];

    // 1. 若无特定 Danbooru 分类过滤，检索词库中的所有自定义词组合
    final comboMatches = (category == null && includePromptCombos)
        ? PromptLibraryService.instance.searchAsSuggestions(query, limit: 5)
        : const <TagSuggestion>[];

    // 2. 年代标签 (year XXXX) 动态合成
    final yearMatches = _yearTagMatches(rawQ, limit, category: category);

    await ensureLoaded();
    final revision = _revision;
    if (_entryCount == 0 || _db == null) {
      final specialMatches = _scanEntries(
        const [],
        rawQ,
        category: category,
        limit: limit,
      );
      final fallback = _dedupeSuggestions([
        ...comboMatches,
        ...yearMatches,
        ...specialMatches,
      ])..sort((a, b) => b.score.compareTo(a.score));
      return fallback.take(limit).toList();
    }

    final cacheKey =
        '$rawQ|${category?.code ?? -1}|$limit|$includePromptCombos';
    final hit = _queryCache[cacheKey];
    if (hit != null) return hit;

    // 3. SQLite 候选召回 + 打分：有磁盘 DB 且开启后台检索时走常驻 Worker Isolate
    final List<TagSuggestion> dictMatches;
    final dbPath = _dbPath;
    if (backgroundSearchEnabled &&
        dbPath != null &&
        File(dbPath).existsSync()) {
      _activeSearchCount++;
      try {
        final worker = await _ensureSearchWorker();
        dictMatches = await worker.search(
          dbPath: dbPath,
          query: rawQ,
          category: category,
          limit: limit,
        );
      } finally {
        _activeSearchCount--;
        if (_activeSearchCount == 0) {
          final completer = _searchDrainCompleter;
          _searchDrainCompleter = null;
          if (completer != null && !completer.isCompleted) {
            completer.complete();
          }
        }
      }
    } else {
      dictMatches = _queryDatabase(
        _db!,
        rawQ,
        category: category,
        limit: limit,
      );
    }

    if (revision != _revision) {
      return search(
        query,
        limit: limit,
        category: category,
        includePromptCombos: includePromptCombos,
      );
    }

    final matches = _dedupeSuggestions([
      ...comboMatches,
      ...yearMatches,
      ...dictMatches,
    ]);
    matches.sort((a, b) => b.score.compareTo(a.score));
    final results = matches.take(limit).toList();

    if (_queryCache.length >= _queryCacheCapacity) {
      _queryCache.clear();
    }
    _queryCache[cacheKey] = results;

    return results;
  }
}
