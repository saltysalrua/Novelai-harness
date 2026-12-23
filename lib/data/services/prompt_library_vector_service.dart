import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/nai_special_tags.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/prompt_library_search.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

export 'package:novelai_harness/data/models/prompt_library_vector_models.dart';

part 'prompt_library_vector_worker.dart';

class _StoredInt8Vector {
  final String contentHash;
  final int dim;
  final double scale;
  final Int8List data;

  const _StoredInt8Vector({
    required this.contentHash,
    required this.dim,
    required this.scale,
    required this.data,
  });
}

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
  Map<String, _StoredInt8Vector>? _memoryCache;
  Timer? _idleEvictTimer;
  Future<PromptLibraryVectorSyncResult>? _activeSync;

  final Map<String, _CachedSemanticDoc> _docCache =
      <String, _CachedSemanticDoc>{};

  _PromptLibraryVectorWorker? _worker;
  Future<_PromptLibraryVectorWorker>? _workerStarting;
  bool _dictReplaceHookRegistered = false;

  static const Duration _defaultIdleEvictDelay = Duration(minutes: 3);

  /// 预编译静态正则，避免在高频文档构建与分词路径重复编译
  static final RegExp _tokenSplitRegex = RegExp(r'[,，\n|]+');
  static final RegExp _weightWrapRegex = RegExp(r'^-?\d+(?:\.\d+)?::|::$');

  /// 向量召回最低余弦相似度门槛（过滤完全不相关的弱尾部噪声）
  static const double _minVectorSimilarity = 0.22;

  /// 单测可观测计数：记录主线程 computeContentHash 调用次数（仅 assert 启用时递增）
  @visibleForTesting
  static int debugHashComputeCount = 0;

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
    return _buildSemanticDocumentFromFields(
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

  static String _cleanTagToken(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    // 去掉 NovelAI 权重包装 (如 1.2::tag:: / {tag} / [tag])
    s = s.replaceAll(_weightWrapRegex, '').trim();
    while (s.length >= 2 &&
        ((s.startsWith('{') && s.endsWith('}')) ||
            (s.startsWith('[') && s.endsWith(']')))) {
      s = s.substring(1, s.length - 1).trim();
    }
    return s.replaceAll('_', ' ').toLowerCase();
  }

  /// 计算语义文档内容摘要（用于增量跳过未改动词条）
  static String computeContentHash(String documentText) {
    assert(() {
      debugHashComputeCount++;
      return true;
    }());
    return sha1.convert(utf8.encode(documentText)).toString();
  }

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
    _docCache[entry.id] = _CachedSemanticDoc(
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

  Future<_PromptLibraryVectorWorker> _ensureWorker() async {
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
      late final _PromptLibraryVectorWorker spawned;
      spawned = await _PromptLibraryVectorWorker.spawn(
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

  ({
    List<_WorkerEntryInput>? entries,
    List<_PrecomputedEntryDoc>? precomputed,
    String? dictDbPath,
    int dictRevision,
  })
  _prepareWorkerEntries(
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
      final precomputed = <_PrecomputedEntryDoc>[
        for (final entry in entries)
          () {
            final resolved = _resolveSemanticDoc(
              entry,
              translateTag: translateTag,
            );
            return _PrecomputedEntryDoc(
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
      entries: [for (final e in entries) _WorkerEntryInput.fromEntry(e)],
      precomputed: null,
      dictDbPath: dictDbPath,
      dictRevision: dictRevision,
    );
  }

  Future<Database> _openDb() async {
    if (_db != null) return _db!;
    final Database db;
    if (_inMemory) {
      db = sqlite3.openInMemory();
    } else {
      final path = await _resolveDbPath();
      final dir = Directory(p.dirname(path));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      db = sqlite3.open(path);
      try {
        db.execute('PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;');
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'PromptLibraryVectorService',
          operation: 'configureSqlitePragmas',
          error: e,
          stackTrace: st,
        );
      }
    }
    db.execute('''
      CREATE TABLE IF NOT EXISTS entry_vectors (
        entry_id TEXT NOT NULL,
        model_key TEXT NOT NULL,
        content_hash TEXT NOT NULL,
        dim INTEGER NOT NULL,
        scale REAL NOT NULL,
        vec_int8 BLOB NOT NULL,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (entry_id, model_key)
      );
      CREATE INDEX IF NOT EXISTS idx_entry_vectors_model
        ON entry_vectors(model_key);
    ''');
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

  Future<Map<String, _StoredInt8Vector>> _loadModelVectors(
    String modelKey,
  ) async {
    if (_loadedModelKey == modelKey && _memoryCache != null) {
      if (_memoryCache!.isNotEmpty) _touchIdleTimer();
      return _memoryCache!;
    }
    final db = await _openDb();
    final rows = db.select(
      'SELECT entry_id, content_hash, dim, scale, vec_int8 '
      'FROM entry_vectors WHERE model_key = ?',
      [modelKey],
    );
    final map = <String, _StoredInt8Vector>{};
    for (final row in rows) {
      final id = row['entry_id'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final blob = row['vec_int8'];
      if (id == null || hash == null || dim <= 0 || blob is! Uint8List) {
        continue;
      }
      if (blob.length != dim) continue;
      // 零装箱直接按字节位模式转为独立 Int8List
      final int8 = Int8List.fromList(Int8List.sublistView(blob));
      map[id] = _StoredInt8Vector(
        contentHash: hash,
        dim: dim,
        scale: scale,
        data: int8,
      );
    }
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
  }) {
    final existing = _activeSync;
    if (existing != null && !forceRebuild) return existing;
    final task = _runSync(
      entries,
      config,
      forceRebuild: forceRebuild,
      translateTag: translateTag,
      onProgress: onProgress,
    );
    _activeSync = task;
    task.whenComplete(() {
      if (identical(_activeSync, task)) _activeSync = null;
    });
    return task;
  }

  Future<PromptLibraryVectorSyncResult> _runSync(
    List<PromptComboEntry> entries,
    SemanticSearchConfig config, {
    required bool forceRebuild,
    PromptTagTranslator? translateTag,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (!config.isEmbeddingReady) {
      throw const SemanticSearchException('Embedding 服务未启用或配置不完整');
    }
    final modelKey = config.embeddingModelKey;

    if (_useWorker) {
      final dbPath = await _resolveDbPath();
      final worker = await _ensureWorker();
      final prepared = _prepareWorkerEntries(
        entries,
        translateTag: translateTag,
      );
      final diff = await worker.prepareSync(
        dbPath: dbPath,
        modelKey: modelKey,
        forceRebuild: forceRebuild,
        entries: prepared.entries,
        precomputed: prepared.precomputed,
        dictDbPath: prepared.dictDbPath,
        dictRevision: prepared.dictRevision,
      );

      if (!forceRebuild &&
          diff.staleIds.isEmpty &&
          diff.pendingEntries.isEmpty) {
        return PromptLibraryVectorSyncResult(
          totalEntries: entries.length,
          indexedEntries: entries.length,
          updatedCount: 0,
          removedCount: 0,
        );
      }

      final newVectors = diff.pendingEntries.isEmpty
          ? const <Float32List>[]
          : await _embeddingService.embedTexts(
              [for (final item in diff.pendingEntries) item.doc],
              config: config,
              inputType: EmbeddingInputType.document,
              onProgress: onProgress,
            );

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final indexedCount = await worker.commitSync(
        dbPath: dbPath,
        modelKey: modelKey,
        forceRebuild: forceRebuild,
        staleIds: diff.staleIds,
        pendingIds: [for (final item in diff.pendingEntries) item.id],
        pendingHashes: [for (final item in diff.pendingEntries) item.hash],
        embeddings: newVectors,
        nowMs: nowMs,
      );

      return PromptLibraryVectorSyncResult(
        totalEntries: entries.length,
        indexedEntries: indexedCount,
        updatedCount: diff.pendingEntries.length,
        removedCount: diff.staleIds.length,
      );
    }

    final db = await _openDb();
    final stored = forceRebuild
        ? <String, _StoredInt8Vector>{}
        : Map<String, _StoredInt8Vector>.of(await _loadModelVectors(modelKey));

    final currentIds = <String>{for (final e in entries) e.id};
    final staleIds = forceRebuild
        ? const <String>[]
        : stored.keys.where((id) => !currentIds.contains(id)).toList();

    final pendingEntries = <({String id, String hash, String doc})>[];
    for (final entry in entries) {
      final resolved = _resolveSemanticDoc(entry, translateTag: translateTag);
      final old = stored[entry.id];
      if (forceRebuild || old == null || old.contentHash != resolved.hash) {
        pendingEntries.add((
          id: entry.id,
          hash: resolved.hash,
          doc: resolved.doc,
        ));
      }
    }

    if (!forceRebuild && staleIds.isEmpty && pendingEntries.isEmpty) {
      return PromptLibraryVectorSyncResult(
        totalEntries: entries.length,
        indexedEntries: entries.length,
        updatedCount: 0,
        removedCount: 0,
      );
    }

    final newVectors = pendingEntries.isEmpty
        ? const <Float32List>[]
        : await _embeddingService.embedTexts(
            [for (final item in pendingEntries) item.doc],
            config: config,
            inputType: EmbeddingInputType.document,
            onProgress: onProgress,
          );

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    db.execute('BEGIN IMMEDIATE');
    try {
      if (forceRebuild) {
        db.execute('DELETE FROM entry_vectors WHERE model_key = ?', [modelKey]);
      } else if (staleIds.isNotEmpty) {
        final delStmt = db.prepare(
          'DELETE FROM entry_vectors WHERE entry_id = ? AND model_key = ?',
        );
        try {
          for (final id in staleIds) {
            delStmt.execute([id, modelKey]);
            stored.remove(id);
            _docCache.remove(id);
          }
        } finally {
          delStmt.dispose();
        }
      }

      if (pendingEntries.isNotEmpty) {
        final upsertStmt = db.prepare(
          'INSERT OR REPLACE INTO entry_vectors '
          '(entry_id, model_key, content_hash, dim, scale, vec_int8, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
        );
        try {
          for (var i = 0; i < pendingEntries.length; i++) {
            final item = pendingEntries[i];
            final q = VectorQuantizer.quantizeInt8(newVectors[i]);
            final bytes = Uint8List.view(
              q.data.buffer,
              q.data.offsetInBytes,
              q.data.lengthInBytes,
            );
            upsertStmt.execute([
              item.id,
              modelKey,
              item.hash,
              q.dimensions,
              q.scale,
              bytes,
              nowMs,
            ]);
            stored[item.id] = _StoredInt8Vector(
              contentHash: item.hash,
              dim: q.dimensions,
              scale: q.scale,
              data: q.data,
            );
          }
        } finally {
          upsertStmt.dispose();
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }

    _loadedModelKey = modelKey;
    _memoryCache = stored;
    _touchIdleTimer();

    return PromptLibraryVectorSyncResult(
      totalEntries: entries.length,
      indexedEntries: stored.length,
      updatedCount: pendingEntries.length,
      removedCount: staleIds.length,
    );
  }

  /// 三段式混合检索：本地词法 + 本地 Int8 向量 → RRF 融合 → 可选在线 Rerank 精排
  ///
  /// - [allowRerank] 控制是否允许调用在线 Rerank（UI 实时搜索与 Agent 工具可独立控流）
  /// - 任一在线环节出错均自动降级，保证检索永不白屏或中断。
  Future<PromptLibraryHybridSearchResult> searchHybrid(
    List<PromptComboEntry> entries, {
    required String query,
    required SemanticSearchConfig config,
    String category = '',
    String series = '',
    bool allowRerank = true,
    int maxVectorCandidates = 30,
    PromptTagTranslator? translateTag,
  }) async {
    final q = query.trim();
    // 1. 通道一：现有本地词法/同义词检索（零网络耗时）
    final lexicalHits = PromptLibrarySearchService.searchEntries(
      entries,
      query: q,
      category: category,
      series: series,
      translateTag: translateTag,
    );

    if (q.isEmpty) {
      return PromptLibraryHybridSearchResult(
        hits: lexicalHits,
        usedVector: false,
        usedRerank: false,
      );
    }

    // 预过滤分类/系列候选池
    final catNorm = category.trim();
    final seriesNorm = series.trim().toLowerCase();
    final filteredPool = <PromptComboEntry>[
      for (final e in entries)
        if ((catNorm.isEmpty || e.category.trim() == catNorm) &&
            (seriesNorm.isEmpty || e.series.trim().toLowerCase() == seriesNorm))
          e,
    ];
    if (filteredPool.isEmpty) {
      return const PromptLibraryHybridSearchResult(
        hits: [],
        usedVector: false,
        usedRerank: false,
      );
    }

    // 2. 通道二：本地 Int8 向量余弦召回
    var usedVector = false;
    final vectorHits = <PromptLibrarySearchHit>[];
    if (config.isEmbeddingReady) {
      try {
        if (_useWorker) {
          final dbPath = await _resolveDbPath();
          final worker = await _ensureWorker();
          final hasVectors = await worker.hasModelVectors(
            dbPath: dbPath,
            modelKey: config.embeddingModelKey,
          );
          if (hasVectors) {
            final queryVec = await _embeddingService.embedQuery(
              q,
              config: config,
            );
            final scored = await worker.scoreVector(
              dbPath: dbPath,
              modelKey: config.embeddingModelKey,
              queryVec: queryVec,
              candidateIds: [for (final e in filteredPool) e.id],
              maxVectorCandidates: maxVectorCandidates,
              minSimilarity: _minVectorSimilarity,
            );
            final entryById = {for (final e in filteredPool) e.id: e};
            for (final item in scored) {
              final entry = entryById[item.id];
              if (entry == null) continue;
              final pct = (item.sim.clamp(0.0, 1.0) * 100).round();
              vectorHits.add(
                PromptLibrarySearchHit(
                  entry: entry,
                  score: item.sim,
                  matchedTerms: ['语义 $pct%'],
                ),
              );
            }
            usedVector = true;
          }
        } else {
          final stored = await _loadModelVectors(config.embeddingModelKey);
          if (stored.isNotEmpty) {
            final queryVec = await _embeddingService.embedQuery(
              q,
              config: config,
            );
            final scored = <({PromptComboEntry entry, double sim})>[];
            for (final entry in filteredPool) {
              final vec = stored[entry.id];
              if (vec == null || vec.dim != queryVec.length) continue;
              final sim = VectorQuantizer.dotFloat32Int8(
                queryVec,
                vec.data,
                vec.scale,
              );
              if (sim >= _minVectorSimilarity) {
                scored.add((entry: entry, sim: sim));
              }
            }
            scored.sort((a, b) => b.sim.compareTo(a.sim));
            for (final item in scored.take(maxVectorCandidates)) {
              final pct = (item.sim.clamp(0.0, 1.0) * 100).round();
              vectorHits.add(
                PromptLibrarySearchHit(
                  entry: item.entry,
                  score: item.sim,
                  matchedTerms: ['语义 $pct%'],
                ),
              );
            }
            usedVector = true;
          }
        }
      } catch (e, st) {
        // 向量召回失败时静默降级至本地词法
        DiagnosticLogger.logError(
          scope: 'PromptLibraryVectorService',
          operation: 'hybridSearchVectorRecall',
          error: e,
          stackTrace: st,
        );
      }
    }

    // 3. RRF 倒数排名融合
    List<PromptLibrarySearchHit> merged;
    if (vectorHits.isEmpty) {
      merged = lexicalHits;
    } else if (lexicalHits.isEmpty) {
      merged = vectorHits;
    } else {
      final lexicalById = {for (final h in lexicalHits) h.entry.id: h};
      final vectorById = {for (final h in vectorHits) h.entry.id: h};
      final fused = VectorQuantizer.rrfFuse<PromptLibrarySearchHit>(
        [lexicalHits, vectorHits],
        (h) => h.entry.id,
        k: 60,
        weights: const [1.0, 1.15],
      );
      merged = [
        for (final item in fused)
          PromptLibrarySearchHit(
            entry: item.item.entry,
            score: item.score * 1000.0,
            matchedTerms: _mergeMatchedTerms(
              lexicalById[item.item.entry.id]?.matchedTerms,
              vectorById[item.item.entry.id]?.matchedTerms,
            ),
          ),
      ];
    }

    // 4. 通道三：可选在线 Cross-Encoder Rerank 精排
    var usedRerank = false;
    if (allowRerank && config.isRerankReady && merged.length >= 2) {
      final rerankCap = config.rerankTopK.clamp(5, 100);
      final head = merged.take(rerankCap).toList(growable: false);
      final tail = merged.length > rerankCap
          ? merged.sublist(rerankCap)
          : const <PromptLibrarySearchHit>[];
      try {
        final docs = [
          for (final h in head)
            _resolveSemanticDoc(h.entry, translateTag: translateTag).doc,
        ];
        final ranked = await _rerankService.rerank(
          query: q,
          documents: docs,
          config: config,
          topN: head.length,
        );
        if (ranked.isNotEmpty) {
          final rerankedHead = <PromptLibrarySearchHit>[];
          final seen = <int>{};
          for (final item in ranked) {
            if (!seen.add(item.index)) continue;
            final orig = head[item.index];
            final pct = (item.relevanceScore.clamp(0.0, 1.0) * 100).round();
            rerankedHead.add(
              PromptLibrarySearchHit(
                entry: orig.entry,
                score: item.relevanceScore * 1000.0,
                matchedTerms: _mergeMatchedTerms(orig.matchedTerms, [
                  '重排 $pct%',
                ]),
              ),
            );
          }
          // 保留未被 Rerank 返回的尾部项，防止结果意外丢失
          for (var i = 0; i < head.length; i++) {
            if (seen.add(i)) rerankedHead.add(head[i]);
          }
          merged = [...rerankedHead, ...tail];
          usedRerank = true;
        }
      } catch (e, st) {
        // Rerank 超时/限流时静默回退 RRF 融合结果
        DiagnosticLogger.logError(
          scope: 'PromptLibraryVectorService',
          operation: 'hybridSearchRerank',
          error: e,
          stackTrace: st,
        );
      }
    }

    return PromptLibraryHybridSearchResult(
      hits: merged,
      usedVector: usedVector,
      usedRerank: usedRerank,
    );
  }

  static List<String> _mergeMatchedTerms(List<String>? a, List<String>? b) {
    final out = <String>[];
    final seen = <String>{};
    for (final list in [?a, ?b]) {
      for (final term in list) {
        if (seen.add(term)) out.add(term);
      }
    }
    return out;
  }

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
    final rows = db.select(
      'SELECT entry_id, model_key, content_hash, dim, scale, length(vec_int8) AS vec_len, updated_at '
      'FROM entry_vectors ORDER BY model_key ASC, entry_id ASC',
    );
    final partsByModel = <String, List<String>>{};
    final countByModel = <String, int>{};
    final latestByModel = <String, int>{};

    for (final row in rows) {
      final entryId = row['entry_id'] as String?;
      final modelKey = row['model_key'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final vecLen = (row['vec_len'] as num?)?.toInt() ?? 0;
      final updatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      if (entryId == null ||
          modelKey == null ||
          hash == null ||
          dim <= 0 ||
          vecLen != dim) {
        continue;
      }
      countByModel[modelKey] = (countByModel[modelKey] ?? 0) + 1;
      final prevLatest = latestByModel[modelKey] ?? 0;
      if (updatedAt > prevLatest) latestByModel[modelKey] = updatedAt;
      partsByModel
          .putIfAbsent(modelKey, () => <String>[])
          .add('$entryId|$hash|$dim|$scale|$updatedAt');
    }

    final result = <String, VectorModelSummary>{};
    for (final entry in partsByModel.entries) {
      final mk = entry.key;
      final digest = sha256
          .convert(utf8.encode(entry.value.join('\n')))
          .toString();
      result[mk] = (
        modelKey: mk,
        count: countByModel[mk] ?? 0,
        latestUpdatedAtMs: latestByModel[mk] ?? 0,
        summaryDigest: digest,
      );
    }
    return result;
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
    final rows = db.select(
      'SELECT entry_id, content_hash, dim, scale, vec_int8, updated_at '
      'FROM entry_vectors WHERE model_key = ? ORDER BY entry_id ASC',
      [modelKey],
    );
    final records = <Map<String, dynamic>>[];
    for (final row in rows) {
      final entryId = row['entry_id'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final blob = row['vec_int8'];
      final updatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      if (entryId == null ||
          hash == null ||
          dim <= 0 ||
          blob is! Uint8List ||
          blob.length != dim) {
        continue;
      }
      records.add({
        'entryId': entryId,
        'contentHash': hash,
        'dim': dim,
        'scale': scale,
        'vecB64': base64Encode(blob),
        'updatedAt': updatedAt,
      });
    }
    return records;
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
    final rows = db.select(
      'SELECT entry_id, model_key, content_hash, dim, scale, vec_int8, updated_at '
      'FROM entry_vectors ORDER BY model_key ASC, entry_id ASC',
    );
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final entryId = row['entry_id'] as String?;
      final modelKey = row['model_key'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final blob = row['vec_int8'];
      final updatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      if (entryId == null ||
          modelKey == null ||
          hash == null ||
          dim <= 0 ||
          blob is! Uint8List ||
          blob.length != dim) {
        continue;
      }
      grouped.putIfAbsent(modelKey, () => <Map<String, dynamic>>[]).add({
        'entryId': entryId,
        'contentHash': hash,
        'dim': dim,
        'scale': scale,
        'vecB64': base64Encode(blob),
        'updatedAt': updatedAt,
      });
    }
    return grouped;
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
    final existingMap = <String, ({String hash, int updatedAt})>{};
    if (!replaceModel) {
      final rows = db.select(
        'SELECT entry_id, content_hash, updated_at FROM entry_vectors WHERE model_key = ?',
        [modelKey],
      );
      for (final row in rows) {
        final id = row['entry_id'] as String?;
        final h = row['content_hash'] as String?;
        final ts = (row['updated_at'] as num?)?.toInt() ?? 0;
        if (id != null && h != null) {
          existingMap[id] = (hash: h, updatedAt: ts);
        }
      }
    }

    var imported = 0;
    db.execute('BEGIN IMMEDIATE');
    try {
      if (replaceModel) {
        db.execute('DELETE FROM entry_vectors WHERE model_key = ?', [modelKey]);
      }
      final stmt = db.prepare(
        'INSERT OR REPLACE INTO entry_vectors '
        '(entry_id, model_key, content_hash, dim, scale, vec_int8, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
      );
      try {
        for (final rec in records) {
          final entryId = (rec['entryId'] as String?)?.trim() ?? '';
          final hash = (rec['contentHash'] as String?)?.trim() ?? '';
          final dim = (rec['dim'] as num?)?.toInt() ?? 0;
          final scale = (rec['scale'] as num?)?.toDouble() ?? 0.0;
          final vecB64 = rec['vecB64'] as String? ?? '';
          final updatedAt = (rec['updatedAt'] as num?)?.toInt() ?? 0;
          if (entryId.isEmpty || hash.isEmpty || dim <= 0 || vecB64.isEmpty) {
            continue;
          }
          final prev = existingMap[entryId];
          if (!replaceModel &&
              prev != null &&
              (prev.hash == hash || prev.updatedAt >= updatedAt)) {
            continue;
          }
          final bytes = Uint8List.fromList(base64Decode(vecB64));
          if (bytes.length != dim) continue;
          stmt.execute([entryId, modelKey, hash, dim, scale, bytes, updatedAt]);
          imported++;
        }
      } finally {
        stmt.dispose();
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }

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
    _db?.dispose();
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
