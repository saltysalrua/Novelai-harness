part of 'prompt_library_vector_service.dart';

/// 轻量跨 isolate 词条语义载荷（仅包含构建语义文档所需字段）
class _WorkerEntryInput {
  final String id;
  final String title;
  final String category;
  final String series;
  final List<String> tags;
  final bool isStyle;
  final String prefixPrompt;
  final String suffixPrompt;
  final String prompt;
  final List<String> charNames;
  final List<String> charPrompts;

  const _WorkerEntryInput({
    required this.id,
    required this.title,
    required this.category,
    required this.series,
    required this.tags,
    required this.isStyle,
    required this.prefixPrompt,
    required this.suffixPrompt,
    required this.prompt,
    required this.charNames,
    required this.charPrompts,
  });

  factory _WorkerEntryInput.fromEntry(PromptComboEntry entry) {
    final charNames = <String>[for (final c in entry.characterPrompts) c.name];
    final charPrompts = <String>[
      for (final c in entry.characterPrompts) c.prompt,
    ];
    return _WorkerEntryInput(
      id: entry.id,
      title: entry.title,
      category: entry.category,
      series: entry.series,
      tags: List<String>.unmodifiable(entry.tags),
      isStyle: entry.isStyle,
      prefixPrompt: entry.prefixPrompt,
      suffixPrompt: entry.suffixPrompt,
      prompt: entry.prompt,
      charNames: List<String>.unmodifiable(charNames),
      charPrompts: List<String>.unmodifiable(charPrompts),
    );
  }
}

/// 预计算词条语义文档与哈希（用于自定义 translator 或纯内存词典场景）
class _PrecomputedEntryDoc {
  final String id;
  final String hash;
  final String doc;

  const _PrecomputedEntryDoc({
    required this.id,
    required this.hash,
    required this.doc,
  });
}

/// 单条词条语义文档与 SHA-1 摘要缓存项（按字段内容与词典 revision 失效）
class _CachedSemanticDoc {
  final int dictRevision;
  final String title;
  final String category;
  final String series;
  final List<String> tags;
  final bool isStyle;
  final String prefixPrompt;
  final String suffixPrompt;
  final String prompt;
  final List<String> charNames;
  final List<String> charPrompts;
  final String document;
  final String contentHash;

  const _CachedSemanticDoc({
    required this.dictRevision,
    required this.title,
    required this.category,
    required this.series,
    required this.tags,
    required this.isStyle,
    required this.prefixPrompt,
    required this.suffixPrompt,
    required this.prompt,
    required this.charNames,
    required this.charPrompts,
    required this.document,
    required this.contentHash,
  });

  bool matchesEntry(PromptComboEntry entry, int revision) {
    if (dictRevision != revision ||
        title != entry.title ||
        category != entry.category ||
        series != entry.series ||
        isStyle != entry.isStyle ||
        prefixPrompt != entry.prefixPrompt ||
        suffixPrompt != entry.suffixPrompt ||
        prompt != entry.prompt) {
      return false;
    }
    if (!_listEquals(tags, entry.tags)) return false;
    final chars = entry.characterPrompts;
    if (charNames.length != chars.length ||
        charPrompts.length != chars.length) {
      return false;
    }
    for (var i = 0; i < chars.length; i++) {
      if (charNames[i] != chars[i].name || charPrompts[i] != chars[i].prompt) {
        return false;
      }
    }
    return true;
  }

  bool matchesInput(_WorkerEntryInput input, int revision) {
    return dictRevision == revision &&
        title == input.title &&
        category == input.category &&
        series == input.series &&
        isStyle == input.isStyle &&
        prefixPrompt == input.prefixPrompt &&
        suffixPrompt == input.suffixPrompt &&
        prompt == input.prompt &&
        _listEquals(tags, input.tags) &&
        _listEquals(charNames, input.charNames) &&
        _listEquals(charPrompts, input.charPrompts);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 纯函数构建语义索引文档（主线程与 worker isolate 共用）
String _buildSemanticDocumentFromFields({
  required String title,
  required String category,
  required String series,
  required List<String> tags,
  required bool isStyle,
  required String prefixPrompt,
  required String suffixPrompt,
  required String prompt,
  required List<String> charNames,
  required List<String> charPrompts,
  required PromptTagTranslator translator,
}) {
  final parts = <String>[];
  final trimmedTitle = title.trim();
  if (trimmedTitle.isNotEmpty) parts.add('标题: $trimmedTitle');

  final trimmedCat = category.trim();
  if (trimmedCat.isNotEmpty) parts.add('分类: $trimmedCat');

  final trimmedSeries = series.trim();
  if (trimmedSeries.isNotEmpty) parts.add('系列: $trimmedSeries');

  if (tags.isNotEmpty) {
    parts.add('标签: ${tags.join(', ')}');
  }

  final promptSegments = <String>[];
  if (isStyle) {
    final prefix = prefixPrompt.trim();
    if (prefix.isNotEmpty) promptSegments.add(prefix);
    final suffix = suffixPrompt.trim();
    if (suffix.isNotEmpty) promptSegments.add(suffix);
  }
  final mainPrompt = prompt.trim();
  if (mainPrompt.isNotEmpty) {
    promptSegments.add(mainPrompt);
  }
  final charCount = charPrompts.length;
  for (var i = 0; i < charCount; i++) {
    final cp = charPrompts[i].trim();
    if (cp.isEmpty) continue;
    final cn = i < charNames.length ? charNames[i].trim() : '';
    promptSegments.add(cn.isNotEmpty ? '$cn: $cp' : cp);
  }

  final combinedPrompt = promptSegments.join(', ');
  if (combinedPrompt.isNotEmpty) {
    final clippedPrompt = combinedPrompt.length > 600
        ? combinedPrompt.substring(0, 600)
        : combinedPrompt;
    parts.add('提示词: $clippedPrompt');

    // 借助本地离线词典补充高频标签的中文释义，强化跨语言检索与 Rerank 理解
    final zhHints = <String>[];
    final seenZh = <String>{};
    for (final rawToken in combinedPrompt.split(
      PromptLibraryVectorService._tokenSplitRegex,
    )) {
      final cleaned = PromptLibraryVectorService._cleanTagToken(rawToken);
      if (cleaned.isEmpty) continue;
      final zh = translator(cleaned)?.trim();
      if (zh != null && zh.isNotEmpty && seenZh.add(zh)) {
        zhHints.add(zh);
        if (zhHints.length >= 24) break;
      }
    }
    if (zhHints.isNotEmpty) {
      parts.add('释义: ${zhHints.join('、')}');
    }
  }

  return parts.join('\n');
}

/// Worker 侧只读 Danbooru 词典查询器（与 TagDictionaryService.translationOf 保持完全一致）
class _WorkerTagTranslator {
  static final Map<String, String> _specialTagToZh = () {
    final map = <String, String>{};
    for (final t in kNaiSpecialTags) {
      map[t.tag.toLowerCase()] = t.zh;
    }
    return map;
  }();

  static const int _lruCapacity = 1024;
  final Map<String, String?> _lru = <String, String?>{};
  Database? _db;
  PreparedStatement? _stmt;
  String? _openedPath;
  int _openedRevision = -1;

  void sync({required String? dbPath, required int revision}) {
    if (_openedPath == dbPath && _openedRevision == revision) return;
    closeHandle();
    _lru.clear();
    _openedPath = dbPath;
    _openedRevision = revision;
  }

  void _ensureOpen() {
    if (_stmt != null) return;
    final dbPath = _openedPath;
    if (dbPath == null || dbPath.isEmpty || !File(dbPath).existsSync()) {
      return;
    }
    try {
      final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      db.execute('PRAGMA cache_size = -1024;');
      _stmt = db.prepare('SELECT zh FROM tags WHERE tag_spaced = ? LIMIT 1');
      _db = db;
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'open tag dictionary database',
        error: e,
        stackTrace: st,
      );
      closeHandle();
    }
  }

  String? translationOf(String tagName) {
    final key = tagName.trim().replaceAll('_', ' ').toLowerCase();
    final special = _specialTagToZh[key];
    if (special != null) return special;
    if (_lru.containsKey(key)) {
      final cached = _lru.remove(key);
      _lru[key] = cached;
      if (cached != null) return cached;
      return naiYearTagTranslation(key);
    }
    _ensureOpen();
    final stmt = _stmt;
    String? zh;
    if (stmt != null) {
      try {
        final rows = stmt.select([key]);
        if (rows.isNotEmpty) {
          final raw = rows.first['zh'] as String?;
          if (raw != null && raw.isNotEmpty) {
            zh = raw;
          }
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'PromptLibraryVectorWorker',
          operation: 'lookup tag translation',
          error: e,
          stackTrace: st,
        );
      }
    }
    if (_lru.length >= _lruCapacity) {
      _lru.remove(_lru.keys.first);
    }
    _lru[key] = zh;
    if (zh != null) return zh;
    return naiYearTagTranslation(key);
  }

  /// 仅释放底层 SQLite 句柄与预编译语句，保留同一 revision 下的 LRU 缓存
  /// 避免在 Windows 下持久锁住 `danbooru_dict.db` 阻塞词库热替换
  void closeHandle() {
    try {
      _stmt?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'dispose tag statement',
        error: e,
        stackTrace: st,
      );
    }
    _stmt = null;
    try {
      _db?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'dispose tag database',
        error: e,
        stackTrace: st,
      );
    }
    _db = null;
  }

  void dispose() {
    _lru.clear();
    closeHandle();
    _openedPath = null;
    _openedRevision = -1;
  }
}

/// 常驻个人词库向量 Worker Isolate 客户端
///
/// 将 SQLite 读写、Int8 向量常驻缓存、文档哈希 diff、余弦打分与云同步序列化
/// 全部下沉至后台 Isolate，主线程仅处理轻量消息与网络请求。
class _PromptLibraryVectorWorker {
  _PromptLibraryVectorWorker._(this._rpc);

  final IsolateRpcWorker _rpc;

  bool get isDisposed => _rpc.isClosed;

  static Future<_PromptLibraryVectorWorker> spawn({
    required Duration idleEvictDelay,
    required void Function() onUnexpectedExit,
  }) async {
    final rpc = await IsolateRpcWorker.spawn<int>(
      entryPoint: _promptLibraryVectorWorkerMain,
      args: idleEvictDelay.inMilliseconds,
      debugName: 'PromptLibraryVectorWorker',
      onUnexpectedExit: onUnexpectedExit,
    );
    return _PromptLibraryVectorWorker._(rpc);
  }

  Future<PromptLibraryVectorStats> getIndexStats({
    required String dbPath,
    required String modelKey,
    required List<_WorkerEntryInput>? entries,
    required List<_PrecomputedEntryDoc>? precomputed,
    required String? dictDbPath,
    required int dictRevision,
  }) async {
    final res = await _rpc.call<Map<Object?, Object?>>({
      'op': 'getIndexStats',
      'dbPath': dbPath,
      'modelKey': modelKey,
      'entries': entries,
      'precomputed': precomputed,
      'dictDbPath': dictDbPath,
      'dictRevision': dictRevision,
    });
    return PromptLibraryVectorStats(
      totalEntries: res['totalEntries'] as int,
      indexedEntries: res['indexedEntries'] as int,
      pendingEntries: res['pendingEntries'] as int,
      modelKey: res['modelKey'] as String,
    );
  }

  Future<
    ({
      List<String> staleIds,
      List<({String id, String hash, String doc})> pendingEntries,
    })
  >
  prepareSync({
    required String dbPath,
    required String modelKey,
    required bool forceRebuild,
    required List<_WorkerEntryInput>? entries,
    required List<_PrecomputedEntryDoc>? precomputed,
    required String? dictDbPath,
    required int dictRevision,
  }) async {
    final res = await _rpc.call<Map<Object?, Object?>>({
      'op': 'prepareSync',
      'dbPath': dbPath,
      'modelKey': modelKey,
      'forceRebuild': forceRebuild,
      'entries': entries,
      'precomputed': precomputed,
      'dictDbPath': dictDbPath,
      'dictRevision': dictRevision,
    });
    final staleIds = (res['staleIds'] as List<Object?>).cast<String>();
    final rawPending = res['pending'] as List<Object?>;
    final pendingEntries = <({String id, String hash, String doc})>[
      for (final item in rawPending)
        if (item is _PrecomputedEntryDoc)
          (id: item.id, hash: item.hash, doc: item.doc),
    ];
    return (staleIds: staleIds, pendingEntries: pendingEntries);
  }

  Future<int> commitSync({
    required String dbPath,
    required String modelKey,
    required bool forceRebuild,
    required List<String> staleIds,
    required List<String> pendingIds,
    required List<String> pendingHashes,
    required List<Float32List> embeddings,
    required int nowMs,
  }) {
    final transferable = <TransferableTypedData>[
      for (final vec in embeddings) TransferableTypedData.fromList([vec]),
    ];
    return _rpc.call<int>({
      'op': 'commitSync',
      'dbPath': dbPath,
      'modelKey': modelKey,
      'forceRebuild': forceRebuild,
      'staleIds': staleIds,
      'pendingIds': pendingIds,
      'pendingHashes': pendingHashes,
      'embeddings': transferable,
      'nowMs': nowMs,
    });
  }

  Future<bool> hasModelVectors({
    required String dbPath,
    required String modelKey,
  }) {
    return _rpc.call<bool>({
      'op': 'hasModelVectors',
      'dbPath': dbPath,
      'modelKey': modelKey,
    });
  }

  Future<List<({String id, double sim})>> scoreVector({
    required String dbPath,
    required String modelKey,
    required Float32List queryVec,
    required List<String> candidateIds,
    required int maxVectorCandidates,
    required double minSimilarity,
  }) async {
    final res = await _rpc.call<List<Object?>>({
      'op': 'scoreVector',
      'dbPath': dbPath,
      'modelKey': modelKey,
      'queryVec': TransferableTypedData.fromList([queryVec]),
      'candidateIds': candidateIds,
      'maxVectorCandidates': maxVectorCandidates,
      'minSimilarity': minSimilarity,
    });
    final out = <({String id, double sim})>[];
    for (var i = 0; i + 1 < res.length; i += 2) {
      out.add((id: res[i] as String, sim: res[i + 1] as double));
    }
    return out;
  }

  Future<Map<String, VectorModelSummary>> listModelVectorSummaries({
    required String dbPath,
  }) async {
    final res = await _rpc.call<Map<Object?, Object?>>({
      'op': 'listModelVectorSummaries',
      'dbPath': dbPath,
    });
    final out = <String, VectorModelSummary>{};
    for (final entry in res.entries) {
      final mk = entry.key as String;
      final fields = entry.value as List<Object?>;
      out[mk] = (
        modelKey: mk,
        count: fields[0] as int,
        latestUpdatedAtMs: fields[1] as int,
        summaryDigest: fields[2] as String,
      );
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> exportModelVectors({
    required String dbPath,
    required String modelKey,
  }) async {
    final res = await _rpc.call<List<Object?>>({
      'op': 'exportModelVectors',
      'dbPath': dbPath,
      'modelKey': modelKey,
    });
    return [for (final item in res) item as Map<String, dynamic>];
  }

  Future<Map<String, List<Map<String, dynamic>>>> exportAllModelVectors({
    required String dbPath,
  }) async {
    final res = await _rpc.call<Map<Object?, Object?>>({
      'op': 'exportAllModelVectors',
      'dbPath': dbPath,
    });
    return {
      for (final entry in res.entries)
        entry.key as String: [
          for (final item in entry.value as List<Object?>)
            item as Map<String, dynamic>,
        ],
    };
  }

  Future<int> importModelVectors({
    required String dbPath,
    required String modelKey,
    required List<Map<String, dynamic>> records,
    required bool replaceModel,
  }) {
    return _rpc.call<int>({
      'op': 'importModelVectors',
      'dbPath': dbPath,
      'modelKey': modelKey,
      'records': records,
      'replaceModel': replaceModel,
    });
  }

  Future<void> closeTagDict() async {
    if (_rpc.isClosed) return;
    await _rpc.call<bool>(const <String, Object?>{'op': 'closeTagDict'});
  }

  void releaseMemoryCache() {
    _rpc.notify(const <String, Object?>{'op': 'releaseMemoryCache'});
  }

  Future<void> shutdown() {
    return _rpc.shutdown(
      gracefulTimeout: const Duration(seconds: 2),
      killPriority: Isolate.beforeNextEvent,
    );
  }

  void dispose() {
    _rpc.dispose(killPriority: Isolate.beforeNextEvent);
  }
}

void _promptLibraryVectorWorkerMain(IsolateRpcInit<int> init) {
  final commandPort = ReceivePort();
  init.mainSendPort.send(commandPort.sendPort);

  final handler = _PromptLibraryVectorWorkerHandler(
    idleDelay: Duration(milliseconds: init.args),
  );

  commandPort.listen((Object? message) {
    if (message is! List || message.length != 2) return;
    final id = message[0] as int;
    final rawMsg = message[1];
    if (rawMsg is! Map<Object?, Object?>) return;
    final op = rawMsg['op'] as String?;

    if (op == 'releaseMemoryCache') {
      handler.releaseMemory();
      return;
    }
    if (op == 'shutdown') {
      handler.disposeAll();
      IsolateRpcWorker.replyOk(init.mainSendPort, id, true);
      commandPort.close();
      return;
    }

    try {
      final result = handler.dispatch(op, rawMsg);
      IsolateRpcWorker.replyOk(init.mainSendPort, id, result);
    } catch (e) {
      IsolateRpcWorker.replyError(init.mainSendPort, id, StateError('$e'));
    }
  });
}

class _PromptLibraryVectorWorkerHandler {
  _PromptLibraryVectorWorkerHandler({required this.idleDelay});

  final Duration idleDelay;
  final _WorkerTagTranslator _dictTranslator = _WorkerTagTranslator();
  final Map<String, _CachedSemanticDoc> _docCache =
      <String, _CachedSemanticDoc>{};

  Database? _db;
  String? _openedDbPath;
  String? _loadedModelKey;
  Map<String, StoredInt8Vector>? _memoryCache;
  Timer? _idleEvictTimer;

  void _touchIdleTimer() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = Timer(idleDelay, () {
      _memoryCache = null;
      _loadedModelKey = null;
    });
  }

  void releaseMemory() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    _memoryCache = null;
    _loadedModelKey = null;
    _docCache.clear();
  }

  void disposeAll() {
    releaseMemory();
    _dictTranslator.dispose();
    try {
      _db?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'dispose vector db on shutdown',
        error: e,
        stackTrace: st,
      );
    }
    _db = null;
    _openedDbPath = null;
  }

  Database _ensureDb(String dbPath) {
    if (_db != null && _openedDbPath == dbPath) return _db!;
    try {
      _db?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'dispose previous vector db',
        error: e,
        stackTrace: st,
      );
    }
    _db = null;
    _memoryCache = null;
    _loadedModelKey = null;

    final opened = PromptLibraryVectorSqliteStore.openDiskDatabase(
      dbPath,
      logScope: 'PromptLibraryVectorWorker',
    );
    _db = opened;
    _openedDbPath = dbPath;
    return opened;
  }

  Map<String, StoredInt8Vector> _loadModelVectors(
    String dbPath,
    String modelKey,
  ) {
    if (_openedDbPath == dbPath &&
        _loadedModelKey == modelKey &&
        _memoryCache != null) {
      if (_memoryCache!.isNotEmpty) _touchIdleTimer();
      return _memoryCache!;
    }
    final database = _ensureDb(dbPath);
    final map = PromptLibraryVectorSqliteStore.loadModelVectors(
      database,
      modelKey,
    );
    _loadedModelKey = modelKey;
    _memoryCache = map;
    if (map.isNotEmpty) _touchIdleTimer();
    return map;
  }

  _CachedSemanticDoc _resolveWorkerDoc(
    _WorkerEntryInput input,
    int dictRevision,
  ) {
    final cached = _docCache[input.id];
    if (cached != null && cached.matchesInput(input, dictRevision)) {
      return cached;
    }
    final doc = _buildSemanticDocumentFromFields(
      title: input.title,
      category: input.category,
      series: input.series,
      tags: input.tags,
      isStyle: input.isStyle,
      prefixPrompt: input.prefixPrompt,
      suffixPrompt: input.suffixPrompt,
      prompt: input.prompt,
      charNames: input.charNames,
      charPrompts: input.charPrompts,
      translator: _dictTranslator.translationOf,
    );
    final hash = PromptLibraryVectorService.computeContentHash(doc);
    final next = _CachedSemanticDoc(
      dictRevision: dictRevision,
      title: input.title,
      category: input.category,
      series: input.series,
      tags: input.tags,
      isStyle: input.isStyle,
      prefixPrompt: input.prefixPrompt,
      suffixPrompt: input.suffixPrompt,
      prompt: input.prompt,
      charNames: input.charNames,
      charPrompts: input.charPrompts,
      document: doc,
      contentHash: hash,
    );
    _docCache[input.id] = next;
    return next;
  }

  Object? dispatch(String? op, Map<Object?, Object?> rawMsg) {
    return switch (op) {
      'closeTagDict' => _handleCloseTagDict(),
      'getIndexStats' => _handleGetIndexStats(rawMsg),
      'prepareSync' => _handlePrepareSync(rawMsg),
      'commitSync' => _handleCommitSync(rawMsg),
      'hasModelVectors' => _handleHasModelVectors(rawMsg),
      'scoreVector' => _handleScoreVector(rawMsg),
      'listModelVectorSummaries' => _handleListModelVectorSummaries(rawMsg),
      'exportModelVectors' => _handleExportModelVectors(rawMsg),
      'exportAllModelVectors' => _handleExportAllModelVectors(rawMsg),
      'importModelVectors' => _handleImportModelVectors(rawMsg),
      _ => throw StateError('Unknown PromptLibraryVectorWorker op: $op'),
    };
  }

  bool _handleCloseTagDict() {
    _dictTranslator.closeHandle();
    return true;
  }

  Map<String, Object?> _handleGetIndexStats(Map<Object?, Object?> rawMsg) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    final entries = rawMsg['entries'] as List<_WorkerEntryInput>?;
    final precomputed = rawMsg['precomputed'] as List<_PrecomputedEntryDoc>?;
    final stored = _loadModelVectors(dbPath, modelKey);
    var indexed = 0;
    int total;
    if (precomputed != null) {
      total = precomputed.length;
      for (final item in precomputed) {
        final existing = stored[item.id];
        if (existing != null && existing.contentHash == item.hash) {
          indexed++;
        }
      }
    } else {
      final dictDbPath = rawMsg['dictDbPath'] as String?;
      final dictRevision = rawMsg['dictRevision'] as int;
      _dictTranslator.sync(dbPath: dictDbPath, revision: dictRevision);
      try {
        final list = entries ?? const <_WorkerEntryInput>[];
        total = list.length;
        for (final input in list) {
          final resolved = _resolveWorkerDoc(input, dictRevision);
          final existing = stored[input.id];
          if (existing != null &&
              existing.contentHash == resolved.contentHash) {
            indexed++;
          }
        }
      } finally {
        _dictTranslator.closeHandle();
      }
    }
    return <String, Object?>{
      'totalEntries': total,
      'indexedEntries': indexed,
      'pendingEntries': total - indexed,
      'modelKey': modelKey,
    };
  }

  Map<String, Object?> _handlePrepareSync(Map<Object?, Object?> rawMsg) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    final forceRebuild = rawMsg['forceRebuild'] as bool;
    final entries = rawMsg['entries'] as List<_WorkerEntryInput>?;
    final precomputed = rawMsg['precomputed'] as List<_PrecomputedEntryDoc>?;

    final stored = forceRebuild
        ? const <String, StoredInt8Vector>{}
        : _loadModelVectors(dbPath, modelKey);
    final currentIds = <String>{};
    final pending = <_PrecomputedEntryDoc>[];

    if (precomputed != null) {
      for (final item in precomputed) {
        currentIds.add(item.id);
        final old = stored[item.id];
        if (forceRebuild || old == null || old.contentHash != item.hash) {
          pending.add(item);
        }
      }
    } else {
      final dictDbPath = rawMsg['dictDbPath'] as String?;
      final dictRevision = rawMsg['dictRevision'] as int;
      _dictTranslator.sync(dbPath: dictDbPath, revision: dictRevision);
      try {
        final list = entries ?? const <_WorkerEntryInput>[];
        for (final input in list) {
          currentIds.add(input.id);
          final resolved = _resolveWorkerDoc(input, dictRevision);
          final old = stored[input.id];
          if (forceRebuild ||
              old == null ||
              old.contentHash != resolved.contentHash) {
            pending.add(
              _PrecomputedEntryDoc(
                id: input.id,
                hash: resolved.contentHash,
                doc: resolved.document,
              ),
            );
          }
        }
      } finally {
        _dictTranslator.closeHandle();
      }
    }

    final staleIds = forceRebuild
        ? const <String>[]
        : stored.keys.where((k) => !currentIds.contains(k)).toList();
    for (final stale in staleIds) {
      _docCache.remove(stale);
    }
    return <String, Object?>{'staleIds': staleIds, 'pending': pending};
  }

  int _handleCommitSync(Map<Object?, Object?> rawMsg) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    final forceRebuild = rawMsg['forceRebuild'] as bool;
    final staleIds = (rawMsg['staleIds'] as List<Object?>).cast<String>();
    final pendingIds = (rawMsg['pendingIds'] as List<Object?>).cast<String>();
    final pendingHashes = (rawMsg['pendingHashes'] as List<Object?>)
        .cast<String>();
    final embeddings = (rawMsg['embeddings'] as List<Object?>)
        .cast<TransferableTypedData>();
    final nowMs = rawMsg['nowMs'] as int;

    final database = _ensureDb(dbPath);
    final stored = forceRebuild
        ? <String, StoredInt8Vector>{}
        : Map<String, StoredInt8Vector>.of(_loadModelVectors(dbPath, modelKey));

    database.execute('BEGIN IMMEDIATE');
    try {
      if (forceRebuild) {
        database.execute('DELETE FROM entry_vectors WHERE model_key = ?', [
          modelKey,
        ]);
      } else if (staleIds.isNotEmpty) {
        final delStmt = database.prepare(
          'DELETE FROM entry_vectors WHERE entry_id = ? AND model_key = ?',
        );
        try {
          for (final staleId in staleIds) {
            delStmt.execute([staleId, modelKey]);
            stored.remove(staleId);
          }
        } finally {
          delStmt.dispose();
        }
      }

      if (pendingIds.isNotEmpty) {
        final upsertStmt = database.prepare(
          'INSERT OR REPLACE INTO entry_vectors '
          '(entry_id, model_key, content_hash, dim, scale, vec_int8, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
        );
        try {
          for (var i = 0; i < pendingIds.length; i++) {
            final vec = embeddings[i].materialize().asFloat32List();
            final q = VectorQuantizer.quantizeInt8(vec);
            final bytes = Uint8List.view(
              q.data.buffer,
              q.data.offsetInBytes,
              q.data.lengthInBytes,
            );
            final entryId = pendingIds[i];
            final hash = pendingHashes[i];
            upsertStmt.execute([
              entryId,
              modelKey,
              hash,
              q.dimensions,
              q.scale,
              bytes,
              nowMs,
            ]);
            stored[entryId] = StoredInt8Vector(
              contentHash: hash,
              dim: q.dimensions,
              scale: q.scale,
              data: q.data,
            );
          }
        } finally {
          upsertStmt.dispose();
        }
      }
      database.execute('COMMIT');
    } catch (_) {
      database.execute('ROLLBACK');
      rethrow;
    }

    _loadedModelKey = modelKey;
    _memoryCache = stored;
    _touchIdleTimer();
    return stored.length;
  }

  bool _handleHasModelVectors(Map<Object?, Object?> rawMsg) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    return _loadModelVectors(dbPath, modelKey).isNotEmpty;
  }

  List<Object?> _handleScoreVector(Map<Object?, Object?> rawMsg) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    final queryVec = (rawMsg['queryVec'] as TransferableTypedData)
        .materialize()
        .asFloat32List();
    final candidateIds = (rawMsg['candidateIds'] as List<Object?>)
        .cast<String>();
    final maxVectorCandidates = rawMsg['maxVectorCandidates'] as int;
    final minSimilarity = rawMsg['minSimilarity'] as double;

    final stored = _loadModelVectors(dbPath, modelKey);
    final scored = <({String id, double sim})>[];
    for (final entryId in candidateIds) {
      final vec = stored[entryId];
      if (vec == null || vec.dim != queryVec.length) continue;
      final sim = VectorQuantizer.dotFloat32Int8(queryVec, vec.data, vec.scale);
      if (sim >= minSimilarity) {
        scored.add((id: entryId, sim: sim));
      }
    }
    scored.sort((a, b) => b.sim.compareTo(a.sim));
    final flat = <Object?>[];
    for (final item in scored.take(maxVectorCandidates)) {
      flat.add(item.id);
      flat.add(item.sim);
    }
    return flat;
  }

  Map<String, List<Object?>> _handleListModelVectorSummaries(
    Map<Object?, Object?> rawMsg,
  ) {
    final dbPath = rawMsg['dbPath'] as String;
    final database = _ensureDb(dbPath);
    final summaries = PromptLibraryVectorSqliteStore.listModelVectorSummaries(
      database,
    );
    return <String, List<Object?>>{
      for (final entry in summaries.entries)
        entry.key: <Object?>[
          entry.value.count,
          entry.value.latestUpdatedAtMs,
          entry.value.summaryDigest,
        ],
    };
  }

  List<Map<String, dynamic>> _handleExportModelVectors(
    Map<Object?, Object?> rawMsg,
  ) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    final database = _ensureDb(dbPath);
    return PromptLibraryVectorSqliteStore.exportModelVectors(
      database,
      modelKey,
    );
  }

  Map<String, List<Map<String, dynamic>>> _handleExportAllModelVectors(
    Map<Object?, Object?> rawMsg,
  ) {
    final dbPath = rawMsg['dbPath'] as String;
    final database = _ensureDb(dbPath);
    return PromptLibraryVectorSqliteStore.exportAllModelVectors(database);
  }

  int _handleImportModelVectors(Map<Object?, Object?> rawMsg) {
    final dbPath = rawMsg['dbPath'] as String;
    final modelKey = rawMsg['modelKey'] as String;
    final records = (rawMsg['records'] as List<Object?>)
        .cast<Map<String, dynamic>>();
    final replaceModel = rawMsg['replaceModel'] as bool;
    final database = _ensureDb(dbPath);
    final imported = PromptLibraryVectorSqliteStore.importModelVectors(
      database,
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
}
