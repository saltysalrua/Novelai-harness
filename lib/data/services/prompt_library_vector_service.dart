import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_doc_models.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_search.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_sync.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_worker_client.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_sqlite_store.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

export 'package:novelai_harness/data/models/prompt_library_vector_models.dart';

/// 个人词组合预设库本地增量向量存储与三段式混合检索引擎
///
/// 设计特性：
/// - 本地独立 SQLite (`prompt_library_vectors.sqlite`)，按 `(entry_id, model_key)` 隔离；
/// - 采用 Int8 标量量化存储（1,000 条 × 1024 维 ≈ 1 MB），移动端内存极省、扫描 < 1ms；
/// - 磁盘实例自动将 SQLite 读写、Int8 缓存、文档哈希 diff、向量打分与云同步序列化下沉至常驻 Worker Isolate；
/// - 基于内容 SHA-1 增量 diff 与词典 revision 感知缓存，仅对新增/修改条目重新哈希与调用 Embedding API；
/// - 内置空闲内存释放机制，闲置 3 分钟自动释放内存缓存；
/// - 检索走「本地词法 + 本地 Int8 向量 → RRF 融合 → 可选在线 Rerank 精排」，任一在线环节失败均静默降级。
class PromptLibraryVectorService {
  static final PromptLibraryVectorService instance =
      PromptLibraryVectorService._();

  /// 是否允许磁盘实例将 SQLite/向量计算路由到常驻后台 Worker Isolate
  static bool backgroundWorkerEnabled = true;

  PromptLibraryVectorService._()
    : _embeddingService = EmbeddingService.instance,
      _rerankService = RerankService.instance,
      _customDbPath = null,
      _inMemory = false,
      _idleEvictDelay = _defaultIdleEvictDelay;

  @visibleForTesting
  PromptLibraryVectorService.forTesting({
    required this._embeddingService,
    required this._rerankService,
    String? dbPath,
    this._inMemory = true,
    this._idleEvictDelay = _defaultIdleEvictDelay,
  }) : _customDbPath = dbPath;

  final EmbeddingService _embeddingService;
  final RerankService _rerankService;
  final String? _customDbPath;
  final bool _inMemory;
  final Duration _idleEvictDelay;

  Database? _db;
  String? _loadedModelKey;
  Map<String, StoredInt8Vector>? _memoryCache;
  Timer? _idleEvictTimer;

  final Map<String, CachedSemanticDoc> _docCache =
      <String, CachedSemanticDoc>{};

  PromptLibraryVectorWorker? _worker;
  Future<PromptLibraryVectorWorker>? _workerStarting;
  bool _dictReplaceHookRegistered = false;

  late final PromptLibraryVectorSyncCoordinator _syncCoordinator =
      PromptLibraryVectorSyncCoordinator(
        embeddingService: _embeddingService,
        useWorker: () => _useWorker,
        resolveDbPath: _resolveDbPath,
        ensureWorker: _ensureWorker,
        prepareWorkerEntries: _prepareWorkerEntries,
        openDb: _openDb,
        loadModelVectors: _loadModelVectors,
        resolveSemanticDoc: _resolveSemanticDoc,
        removeDocCacheEntry: _docCache.remove,
        updateLocalCache: _updateLocalCache,
      );

  late final PromptLibraryVectorSearchEngine _searchEngine =
      PromptLibraryVectorSearchEngine(
        embeddingService: _embeddingService,
        rerankService: _rerankService,
        useWorker: () => _useWorker,
        resolveDbPath: _resolveDbPath,
        ensureWorker: _ensureWorker,
        loadModelVectors: _loadModelVectors,
        resolveSemanticDoc: _resolveSemanticDoc,
      );

  static const Duration _defaultIdleEvictDelay = Duration(minutes: 3);

  /// 单测可观测计数：记录主线程 computeContentHash 调用次数（仅 assert 启用时递增）
  @visibleForTesting
  static int get debugHashComputeCount => vectorHashComputeCount;
  @visibleForTesting
  static set debugHashComputeCount(int value) => vectorHashComputeCount = value;

  @visibleForTesting
  bool get debugIsWorkerRunning => _worker != null && !_worker!.isDisposed;

  bool get _useWorker => !_inMemory && backgroundWorkerEnabled;

  /// 构建单条词库的语义索引文本（同时供 Embedding 向量化与 Rerank 精排使用）
  static String buildSemanticDocument(
    PromptComboEntry entry, {
    PromptTagTranslator? translateTag,
  }) {
    final translator =
        translateTag ?? TagDictionaryService.instance.translationOf;
    final charNames = <String>[for (final c in entry.characterPrompts) c.name];
    final charPrompts = <String>[
      for (final c in entry.characterPrompts) c.prompt,
    ];
    return buildSemanticDocumentFromFields(
      title: entry.title,
      category: entry.category,
      series: entry.series,
      tags: entry.tags,
      isStyle: entry.isStyle,
      prefixPrompt: entry.prefixPrompt,
      suffixPrompt: entry.suffixPrompt,
      prompt: entry.prompt,
      charNames: charNames,
      charPrompts: charPrompts,
      translator: translator,
    );
  }

  /// 计算语义文档内容摘要（用于增量跳过未改动词条）
  static String computeContentHash(String documentText) =>
      computeVectorContentHash(documentText);

  ({String doc, String hash}) _resolveSemanticDoc(
    PromptComboEntry entry, {
    PromptTagTranslator? translateTag,
  }) {
    if (translateTag != null) {
      final doc = buildSemanticDocument(entry, translateTag: translateTag);
      return (doc: doc, hash: computeContentHash(doc));
    }
    final revision = TagDictionaryService.instance.revision;
    final cached = _docCache[entry.id];
    if (cached != null && cached.matchesEntry(entry, revision)) {
      return (doc: cached.document, hash: cached.contentHash);
    }
    final doc = buildSemanticDocument(entry);
    final hash = computeContentHash(doc);
    _docCache[entry.id] = CachedSemanticDoc(
      dictRevision: revision,
      title: entry.title,
      category: entry.category,
      series: entry.series,
      tags: List<String>.unmodifiable(entry.tags),
      isStyle: entry.isStyle,
      prefixPrompt: entry.prefixPrompt,
      suffixPrompt: entry.suffixPrompt,
      prompt: entry.prompt,
      charNames: List<String>.unmodifiable([
        for (final c in entry.characterPrompts) c.name,
      ]),
      charPrompts: List<String>.unmodifiable([
        for (final c in entry.characterPrompts) c.prompt,
      ]),
      document: doc,
      contentHash: hash,
    );
    return (doc: doc, hash: hash);
  }

  Future<String> _resolveDbPath() async =>
      _customDbPath ?? await _defaultDbPath();

  /// 显式释放后台 Worker 中可能打开的 `danbooru_dict.db` 只读句柄（供词库热替换前调用）
  Future<void> closeTagDictionaryHandle() async {
    final worker = _worker;
    if (worker == null || worker.isDisposed) return;
    try {
      await worker.closeTagDict();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorService',
        operation: 'closeTagDictionaryHandle',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<PromptLibraryVectorWorker> _ensureWorker() async {
    if (!_dictReplaceHookRegistered) {
      _dictReplaceHookRegistered = true;
      TagDictionaryService.instance.addBeforeDbReplaceHook(
        closeTagDictionaryHandle,
      );
    }
    final existing = _worker;
    if (existing != null && !existing.isDisposed) return existing;
    final starting = _workerStarting;
    if (starting != null) return starting;

    final future = () async {
      late final PromptLibraryVectorWorker spawned;
      spawned = await PromptLibraryVectorWorker.spawn(
        idleEvictDelay: _idleEvictDelay,
        onUnexpectedExit: () {
          if (identical(_worker, spawned)) {
            _worker = null;
          }
        },
      );
      _worker = spawned;
      return spawned;
    }();
    _workerStarting = future;
    try {
      return await future;
    } finally {
      if (identical(_workerStarting, future)) {
        _workerStarting = null;
      }
    }
  }

  PreparedWorkerEntries _prepareWorkerEntries(
    List<PromptComboEntry> entries, {
    PromptTagTranslator? translateTag,
  }) {
    final dict = TagDictionaryService.instance;
    final dictDbPath = dict.activeDbPath;
    final dictRevision = dict.revision;
    final needsMainPrecompute =
        translateTag != null ||
        (dict.isLoaded && dictDbPath == null && dict.count > 0);
    if (needsMainPrecompute) {
      final precomputed = <PrecomputedEntryDoc>[
        for (final entry in entries)
          () {
            final resolved = _resolveSemanticDoc(
              entry,
              translateTag: translateTag,
            );
            return PrecomputedEntryDoc(
              id: entry.id,
              hash: resolved.hash,
              doc: resolved.doc,
            );
          }(),
      ];
      return (
        entries: null,
        precomputed: precomputed,
        dictDbPath: dictDbPath,
        dictRevision: dictRevision,
      );
    }
    return (
      entries: [for (final e in entries) WorkerEntryInput.fromEntry(e)],
      precomputed: null,
      dictDbPath: dictDbPath,
      dictRevision: dictRevision,
    );
  }

  Future<Database> _openDb() async {
    if (_db != null) return _db!;
    final Database db;
    if (_inMemory) {
      db = PromptLibraryVectorSqliteStore.openInMemoryDatabase();
    } else {
      final path = await _resolveDbPath();
      final dir = Directory(p.dirname(path));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      db = PromptLibraryVectorSqliteStore.openDiskDatabase(
        path,
        logScope: 'PromptLibraryVectorService',
        ensureDirectorySync: false,
      );
    }
    _db = db;
    return db;
  }

  Future<String> _defaultDbPath() async {
    final supportDir = await getApplicationSupportDirectory();
    return p.join(
      supportDir.path,
      'semantic_index',
      'prompt_library_vectors.sqlite',
    );
  }

  void _touchIdleTimer() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = Timer(_idleEvictDelay, () {
      _memoryCache = null;
      _loadedModelKey = null;
    });
  }

  void _updateLocalCache(
    String modelKey,
    Map<String, StoredInt8Vector> stored,
  ) {
    _loadedModelKey = modelKey;
    _memoryCache = stored;
    _touchIdleTimer();
  }

  Future<Map<String, StoredInt8Vector>> _loadModelVectors(
    String modelKey,
  ) async {
    if (_loadedModelKey == modelKey && _memoryCache != null) {
      if (_memoryCache!.isNotEmpty) _touchIdleTimer();
      return _memoryCache!;
    }
    final db = await _openDb();
    final map = PromptLibraryVectorSqliteStore.loadModelVectors(db, modelKey);
    _loadedModelKey = modelKey;
    _memoryCache = map;
    if (map.isNotEmpty) _touchIdleTimer();
    return map;
  }

  /// 查看当前词库在指定模型下的索引覆盖状态（零网络请求）
  Future<PromptLibraryVectorStats> getIndexStats(
    List<PromptComboEntry> entries,
    SemanticSearchConfig config, {
    PromptTagTranslator? translateTag,
  }) async {
    final modelKey = config.embeddingModelKey;
    if (_useWorker) {
      final dbPath = await _resolveDbPath();
      final worker = await _ensureWorker();
      final prepared = _prepareWorkerEntries(
        entries,
        translateTag: translateTag,
      );
      return worker.getIndexStats(
        dbPath: dbPath,
        modelKey: modelKey,
        entries: prepared.entries,
        precomputed: prepared.precomputed,
        dictDbPath: prepared.dictDbPath,
        dictRevision: prepared.dictRevision,
      );
    }

    final stored = await _loadModelVectors(modelKey);
    var indexed = 0;
    for (final entry in entries) {
      final resolved = _resolveSemanticDoc(entry, translateTag: translateTag);
      final existing = stored[entry.id];
      if (existing != null && existing.contentHash == resolved.hash) {
        indexed++;
      }
    }
    return PromptLibraryVectorStats(
      totalEntries: entries.length,
      indexedEntries: indexed,
      pendingEntries: entries.length - indexed,
      modelKey: modelKey,
    );
  }

  /// 增量同步个人词库向量索引（单飞保护，仅向量化新增或修改条目）
  Future<PromptLibraryVectorSyncResult> syncEntries(
    List<PromptComboEntry> entries,
    SemanticSearchConfig config, {
    bool forceRebuild = false,
    PromptTagTranslator? translateTag,
    void Function(int completed, int total)? onProgress,
  }) => _syncCoordinator.syncEntries(
    entries,
    config,
    forceRebuild: forceRebuild,
    translateTag: translateTag,
    onProgress: onProgress,
  );

  /// 三段式混合检索：本地词法 + 本地 Int8 向量 → RRF 融合 → 可选在线 Rerank 精排
  Future<PromptLibraryHybridSearchResult> searchHybrid(
    List<PromptComboEntry> entries, {
    required String query,
    required SemanticSearchConfig config,
    String category = '',
    String series = '',
    bool allowRerank = true,
    int maxVectorCandidates = 30,
    PromptTagTranslator? translateTag,
  }) => _searchEngine.searchHybrid(
    entries,
    query: query,
    config: config,
    category: category,
    series: series,
    allowRerank: allowRerank,
    maxVectorCandidates: maxVectorCandidates,
    translateTag: translateTag,
  );

  /// 单测可观测计数：记录单模型/全量向量导出次数（仅在启用 assert 的调试/测试环境下递增）
  @visibleForTesting
  static int debugExportModelVectorsCallCount = 0;

  /// 轻量查询各模型的向量条数、最新更新时间与有序摘要指纹（不读取 vec_int8 BLOB）
  Future<Map<String, VectorModelSummary>> listModelVectorSummaries() async {
    if (_useWorker) {
      final dbPath = await _resolveDbPath();
      final worker = await _ensureWorker();
      return worker.listModelVectorSummaries(dbPath: dbPath);
    }

    final db = await _openDb();
    return PromptLibraryVectorSqliteStore.listModelVectorSummaries(db);
  }

  /// 按单个 model_key 导出本地 Int8 向量记录（仅导出发生变更或待推送的模型）
  Future<List<Map<String, dynamic>>> exportModelVectors(String modelKey) async {
    assert(() {
      debugExportModelVectorsCallCount++;
      return true;
    }());
    if (_useWorker) {
      final dbPath = await _resolveDbPath();
      final worker = await _ensureWorker();
      return worker.exportModelVectors(dbPath: dbPath, modelKey: modelKey);
    }

    final db = await _openDb();
    return PromptLibraryVectorSqliteStore.exportModelVectors(db, modelKey);
  }

  /// 导出本地全部模型下的 Int8 向量缓存（供云同步按 model_key 打包传输）
  Future<Map<String, List<Map<String, dynamic>>>>
  exportAllModelVectors() async {
    assert(() {
      debugExportModelVectorsCallCount++;
      return true;
    }());
    if (_useWorker) {
      final dbPath = await _resolveDbPath();
      final worker = await _ensureWorker();
      return worker.exportAllModelVectors(dbPath: dbPath);
    }

    final db = await _openDb();
    return PromptLibraryVectorSqliteStore.exportAllModelVectors(db);
  }

  /// 导入云端同步下来的单个模型 Int8 向量包（仅覆盖不存在或较新的条目）
  Future<int> importModelVectors(
    String modelKey,
    List<Map<String, dynamic>> records, {
    bool replaceModel = false,
  }) async {
    if (modelKey.trim().isEmpty) return 0;
    if (_useWorker) {
      final dbPath = await _resolveDbPath();
      final worker = await _ensureWorker();
      return worker.importModelVectors(
        dbPath: dbPath,
        modelKey: modelKey,
        records: records,
        replaceModel: replaceModel,
      );
    }

    final db = await _openDb();
    final imported = PromptLibraryVectorSqliteStore.importModelVectors(
      db,
      modelKey,
      records,
      replaceModel: replaceModel,
    );

    if (imported > 0 || replaceModel) {
      if (_loadedModelKey == modelKey) {
        _memoryCache = null;
        _loadedModelKey = null;
      }
    }
    return imported;
  }

  /// 释放内存向量缓存并取消空闲回收定时器（保留底层 SQLite 连接）
  void releaseMemoryCache() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    _memoryCache = null;
    _loadedModelKey = null;
    _docCache.clear();
    _worker?.releaseMemoryCache();
  }

  /// 清空内存缓存并关闭数据库连接与后台 Worker（测试清理用）
  void dispose() {
    if (_dictReplaceHookRegistered) {
      _dictReplaceHookRegistered = false;
      TagDictionaryService.instance.removeBeforeDbReplaceHook(
        closeTagDictionaryHandle,
      );
    }
    releaseMemoryCache();
    final worker = _worker;
    _worker = null;
    _workerStarting = null;
    worker?.dispose();
    _db?.close();
    _db = null;
  }

  /// 异步优雅关闭后台 Worker（测试在删除临时目录前等待文件句柄释放）
  @visibleForTesting
  Future<void> shutdownWorkerForTesting() async {
    if (_dictReplaceHookRegistered) {
      _dictReplaceHookRegistered = false;
      TagDictionaryService.instance.removeBeforeDbReplaceHook(
        closeTagDictionaryHandle,
      );
    }
    final worker = _worker;
    _worker = null;
    _workerStarting = null;
    if (worker != null) {
      await worker.shutdown();
    }
  }
}
