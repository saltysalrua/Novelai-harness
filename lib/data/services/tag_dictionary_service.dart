import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Directory, File, GZipCodec;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/nai_special_tags.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_query_engine.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_scorer.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_search_worker.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_sqlite_importer.dart';
import 'package:novelai_harness/data/services/tag_dictionary_installed_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

export 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_query_engine.dart'
    show
        buildTagFtsQuery,
        buildTagMultiTokenFtsQuery,
        buildTagMultiTokenShortGramQuery,
        buildTagPrefixQuery,
        buildTagShortGramQuery,
        computePrefixUpperBound,
        queryTagDatabaseForTest;
export 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_sqlite_importer.dart'
    show buildTagDatabaseFromTsvForTest;

/// Danbooru 本地离线标签词典服务 (SQLite + FTS5 引擎，零全表常驻内存)
class TagDictionaryService {
  static final TagDictionaryService instance = TagDictionaryService._();

  TagDictionaryService._() {
    _seedSpecialLookups();
  }

  @visibleForTesting
  TagDictionaryService.forTesting() {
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
  TagDictionarySearchWorker? _searchWorker;
  Future<TagDictionarySearchWorker>? _searchWorkerStarting;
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

  /// 是否已直接加载磁盘中已安装的在线更新词库
  bool get loadedFromInstalled => _loadedFromInstalled;

  bool get isLoaded => _loaded;
  int get count => _entryCount;
  int get revision => _revision;

  /// 官方专属词条反查表 (仅数十条，体积极小，覆盖同名 Danbooru 释义)
  final Map<String, String> _specialTagToZh = {};
  final Map<String, DanbooruTagCategory> _specialTagToCat = {};

  /// 主线程点查 LRU 缓存 (上限 1024 条，null 表示已查库但未命中)
  final LinkedHashMap<String, TagLookupRecord?> _lookupLru =
      LinkedHashMap<String, TagLookupRecord?>();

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
    final task = _replaceQueue
        .catchError((Object error, StackTrace stackTrace) {
          DiagnosticLogger.logError(
            scope: 'TagDictionaryService',
            operation: 'replaceWithContent.previousQueueTask',
            error: error,
            stackTrace: stackTrace,
          );
        })
        .then((_) async {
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
        db.close();
        return false;
      }
      var schemaOk = false;
      try {
        final schemaRows = db.select(
          "SELECT value FROM meta WHERE key = 'schema_version' LIMIT 1",
        );
        if (schemaRows.isNotEmpty) {
          schemaOk =
              schemaRows.first['value'] == '$kTagDictionarySchemaVersion';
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
        db.close();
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
      final total = buildSqliteDatabaseFromTsv(
        db,
        rawTsv,
        fromInstalled: fromInstalled,
      );
      _swapDb(db, total, fromInstalled: fromInstalled);
      return;
    }

    final tmpPath = '$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final total = await runIsolated(buildDiskDbFromTsvTask, (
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
      final total = buildSqliteDatabaseFromTsv(db, raw, fromInstalled: false);
      _swapDb(db, total, fromInstalled: false);
      return;
    }

    final tmpPath = '$dbPath.${DateTime.now().microsecondsSinceEpoch}.tmp';
    final total = await runIsolated(buildDiskDbFromGzipTask, (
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

  /// Windows 下将临时 SQLite 替换到目标路径。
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
  }) => replaceTagDbFileSafely(tmpPath, dbPath, retryDelays: retryDelays);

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
    pruneStaleTagDbFiles(p.dirname(activePath), keepPath: activePath);
  }

  Future<TagDictionarySearchWorker> _ensureSearchWorker() async {
    final existing = _searchWorker;
    if (existing != null && !existing.isClosed) {
      return existing;
    }
    final starting = _searchWorkerStarting;
    if (starting != null) return starting;

    final task = () async {
      late final TagDictionarySearchWorker worker;
      worker = await TagDictionarySearchWorker.spawn(
        onUnexpectedExit: () {
          if (identical(_searchWorker, worker)) {
            _searchWorker = null;
          }
        },
      );
      _searchWorker = worker;
      return worker;
    }();
    late final Future<TagDictionarySearchWorker> tracked;
    tracked = task.whenComplete(() {
      if (identical(_searchWorkerStarting, tracked)) {
        _searchWorkerStarting = null;
      }
    });
    _searchWorkerStarting = tracked;
    return tracked;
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
      _lookupStmt?.close();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryService',
        operation: 'closeDb.closeLookupStmt',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _lookupStmt = null;
    try {
      _db?.close();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryService',
        operation: 'closeDb.closeDatabase',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _db = null;
  }

  /// 应用退出前主动释放 SQLite 句柄与常驻检索 Worker
  void disposeWorker() {
    _closeDb();
    unawaited(_shutdownSearchWorker());
    _lookupLru.clear();
    _queryCache.clear();
  }

  TagLookupRecord? _lookupTag(String key) {
    if (_lookupLru.containsKey(key)) {
      final hit = _lookupLru.remove(key);
      _lookupLru[key] = hit;
      return hit;
    }
    final stmt = _lookupStmt;
    if (stmt == null) return null;
    TagLookupRecord? record;
    try {
      final rows = stmt.select([key]);
      if (rows.isNotEmpty) {
        final row = rows.first;
        final zh = row['zh'] as String?;
        final catCode = (row['cat'] as int?) ?? 0;
        record = TagLookupRecord(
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
    final yearMatches = yearTagMatches(rawQ, limit, category: category);

    await ensureLoaded();
    final revision = _revision;
    if (_entryCount == 0 || _db == null) {
      final specialMatches = scanTagDictEntries(
        const [],
        rawQ,
        category: category,
        limit: limit,
      );
      final fallback = dedupeTagSuggestions([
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
      dictMatches = queryTagDatabase(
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

    final matches = dedupeTagSuggestions([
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
