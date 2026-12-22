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
  _PromptLibraryVectorWorker._({
    required this._isolate,
    required this._commandPort,
    required this._responsePort,
    required this._errorPort,
    required this._exitPort,
    required this._errorSub,
    required this._exitSub,
    required this._onUnexpectedExit,
  }) {
    _responseSub = _responsePort.listen(_handleResponse);
  }

  final Isolate _isolate;
  final SendPort _commandPort;
  final ReceivePort _responsePort;
  final ReceivePort _errorPort;
  final ReceivePort _exitPort;
  final void Function() _onUnexpectedExit;

  late final StreamSubscription<Object?> _responseSub;
  final StreamSubscription<Object?> _errorSub;
  final StreamSubscription<Object?> _exitSub;

  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  int _nextId = 1;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  static Future<_PromptLibraryVectorWorker> spawn({
    required Duration idleEvictDelay,
    required void Function() onUnexpectedExit,
  }) async {
    final initPort = ReceivePort();
    final responsePort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final readyCompleter = Completer<SendPort>();

    _PromptLibraryVectorWorker? worker;
    var terminatedEarly = false;
    Object? earlyError;

    void handleTermination(Object error) {
      if (!readyCompleter.isCompleted) {
        readyCompleter.completeError(error);
      }
      final active = worker;
      if (active == null) {
        terminatedEarly = true;
        earlyError ??= error;
        return;
      }
      if (!active._disposed) {
        active._failAllPending(error);
        active._handleUnexpectedExit();
      }
    }

    final initSub = initPort.listen((Object? message) {
      if (!readyCompleter.isCompleted && message is SendPort) {
        readyCompleter.complete(message);
      }
    });
    final errorSub = errorPort.listen((Object? err) {
      handleTermination(StateError('PromptLibraryVector worker error: $err'));
    });
    final exitSub = exitPort.listen((Object? _) {
      handleTermination(
        StateError('PromptLibraryVector worker exited unexpectedly'),
      );
    });

    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _promptLibraryVectorWorkerMain,
        (
          initPort: initPort.sendPort,
          responsePort: responsePort.sendPort,
          idleEvictMs: idleEvictDelay.inMilliseconds,
        ),
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
        debugName: 'PromptLibraryVectorWorker',
      );
      final commandPort = await readyCompleter.future;
      await initSub.cancel();
      initPort.close();
      if (terminatedEarly) {
        throw earlyError ??
            StateError('PromptLibraryVector worker exited during startup');
      }
      worker = _PromptLibraryVectorWorker._(
        isolate: isolate,
        commandPort: commandPort,
        responsePort: responsePort,
        errorPort: errorPort,
        exitPort: exitPort,
        errorSub: errorSub,
        exitSub: exitSub,
        onUnexpectedExit: onUnexpectedExit,
      );
      return worker;
    } catch (_) {
      unawaited(initSub.cancel());
      unawaited(errorSub.cancel());
      unawaited(exitSub.cancel());
      initPort.close();
      responsePort.close();
      errorPort.close();
      exitPort.close();
      isolate?.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  Future<T> _call<T>(Map<String, Object?> payload) {
    if (_disposed) {
      return Future<T>.error(
        StateError('PromptLibraryVectorWorker is disposed'),
      );
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _commandPort.send(<String, Object?>{'id': id, ...payload});
    return completer.future.then((v) => v as T);
  }

  void _handleResponse(Object? message) {
    if (message is! Map<Object?, Object?>) return;
    final id = message['id'] as int?;
    if (id == null) return;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    final error = message['error'] as String?;
    if (error != null) {
      completer.completeError(StateError(error));
    } else {
      completer.complete(message['result']);
    }
  }

  void _failAllPending(Object error) {
    if (_pending.isEmpty) return;
    final items = _pending.values.toList(growable: false);
    _pending.clear();
    for (final c in items) {
      if (!c.isCompleted) c.completeError(error);
    }
  }

  void _handleUnexpectedExit() {
    if (_disposed) return;
    _disposed = true;
    _responseSub.cancel();
    _errorSub.cancel();
    _exitSub.cancel();
    _responsePort.close();
    _errorPort.close();
    _exitPort.close();
    _onUnexpectedExit();
  }

  Future<PromptLibraryVectorStats> getIndexStats({
    required String dbPath,
    required String modelKey,
    required List<_WorkerEntryInput>? entries,
    required List<_PrecomputedEntryDoc>? precomputed,
    required String? dictDbPath,
    required int dictRevision,
  }) async {
    final res = await _call<Map<Object?, Object?>>({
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
    final res = await _call<Map<Object?, Object?>>({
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
    return _call<int>({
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
    return _call<bool>({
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
    final res = await _call<List<Object?>>({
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
    final res = await _call<Map<Object?, Object?>>({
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
    final res = await _call<List<Object?>>({
      'op': 'exportModelVectors',
      'dbPath': dbPath,
      'modelKey': modelKey,
    });
    return [for (final item in res) item as Map<String, dynamic>];
  }

  Future<Map<String, List<Map<String, dynamic>>>> exportAllModelVectors({
    required String dbPath,
  }) async {
    final res = await _call<Map<Object?, Object?>>({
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
    return _call<int>({
      'op': 'importModelVectors',
      'dbPath': dbPath,
      'modelKey': modelKey,
      'records': records,
      'replaceModel': replaceModel,
    });
  }

  Future<void> closeTagDict() async {
    if (_disposed) return;
    await _call<bool>(const <String, Object?>{'op': 'closeTagDict'});
  }

  void releaseMemoryCache() {
    if (_disposed) return;
    _commandPort.send(const <String, Object?>{'op': 'releaseMemoryCache'});
  }

  Future<void> shutdown() async {
    if (_disposed) return;
    try {
      await _call<bool>(const {
        'op': 'shutdown',
      }).timeout(const Duration(seconds: 2), onTimeout: () => true);
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'graceful shutdown',
        error: e,
        stackTrace: st,
      );
    }
    dispose();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    try {
      _commandPort.send(const <String, Object?>{'op': 'shutdown'});
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'send shutdown signal',
        error: e,
        stackTrace: st,
      );
    }
    _failAllPending(StateError('PromptLibraryVectorWorker disposed'));
    _responseSub.cancel();
    _errorSub.cancel();
    _exitSub.cancel();
    _responsePort.close();
    _errorPort.close();
    _exitPort.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

void _promptLibraryVectorWorkerMain(
  ({SendPort initPort, SendPort responsePort, int idleEvictMs}) args,
) {
  final commandPort = ReceivePort();
  args.initPort.send(commandPort.sendPort);

  final idleDelay = Duration(milliseconds: args.idleEvictMs);
  final dictTranslator = _WorkerTagTranslator();
  final docCache = <String, _CachedSemanticDoc>{};

  Database? db;
  String? openedDbPath;
  String? loadedModelKey;
  Map<String, _StoredInt8Vector>? memoryCache;
  Timer? idleEvictTimer;

  void touchIdleTimer() {
    idleEvictTimer?.cancel();
    idleEvictTimer = Timer(idleDelay, () {
      memoryCache = null;
      loadedModelKey = null;
    });
  }

  void releaseMemory() {
    idleEvictTimer?.cancel();
    idleEvictTimer = null;
    memoryCache = null;
    loadedModelKey = null;
    docCache.clear();
  }

  Database ensureDb(String dbPath) {
    if (db != null && openedDbPath == dbPath) return db!;
    try {
      db?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'dispose previous vector db',
        error: e,
        stackTrace: st,
      );
    }
    db = null;
    memoryCache = null;
    loadedModelKey = null;

    final dir = Directory(p.dirname(dbPath));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final opened = sqlite3.open(dbPath);
    try {
      opened.execute('PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;');
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'configure vector db pragmas',
        error: e,
        stackTrace: st,
      );
    }
    opened.execute('''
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
    db = opened;
    openedDbPath = dbPath;
    return opened;
  }

  Map<String, _StoredInt8Vector> loadModelVectors(
    String dbPath,
    String modelKey,
  ) {
    if (openedDbPath == dbPath &&
        loadedModelKey == modelKey &&
        memoryCache != null) {
      if (memoryCache!.isNotEmpty) touchIdleTimer();
      return memoryCache!;
    }
    final database = ensureDb(dbPath);
    final rows = database.select(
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
      final int8 = Int8List.fromList(Int8List.sublistView(blob));
      map[id] = _StoredInt8Vector(
        contentHash: hash,
        dim: dim,
        scale: scale,
        data: int8,
      );
    }
    loadedModelKey = modelKey;
    memoryCache = map;
    if (map.isNotEmpty) touchIdleTimer();
    return map;
  }

  _CachedSemanticDoc resolveWorkerDoc(
    _WorkerEntryInput input,
    int dictRevision,
  ) {
    final cached = docCache[input.id];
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
      translator: dictTranslator.translationOf,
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
    docCache[input.id] = next;
    return next;
  }

  void disposeAll() {
    releaseMemory();
    dictTranslator.dispose();
    try {
      db?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'dispose vector db on shutdown',
        error: e,
        stackTrace: st,
      );
    }
    db = null;
    openedDbPath = null;
  }

  commandPort.listen((Object? rawMsg) {
    if (rawMsg is! Map<Object?, Object?>) return;
    final op = rawMsg['op'] as String?;
    final id = rawMsg['id'] as int?;

    if (op == 'releaseMemoryCache') {
      releaseMemory();
      return;
    }
    if (op == 'shutdown') {
      disposeAll();
      if (id != null) {
        args.responsePort.send(<String, Object?>{'id': id, 'result': true});
      }
      commandPort.close();
      return;
    }

    try {
      Object? result;
      switch (op) {
        case 'closeTagDict':
          dictTranslator.closeHandle();
          result = true;

        case 'getIndexStats':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final entries = rawMsg['entries'] as List<_WorkerEntryInput>?;
          final precomputed =
              rawMsg['precomputed'] as List<_PrecomputedEntryDoc>?;
          final stored = loadModelVectors(dbPath, modelKey);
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
            dictTranslator.sync(dbPath: dictDbPath, revision: dictRevision);
            try {
              final list = entries ?? const <_WorkerEntryInput>[];
              total = list.length;
              for (final input in list) {
                final resolved = resolveWorkerDoc(input, dictRevision);
                final existing = stored[input.id];
                if (existing != null &&
                    existing.contentHash == resolved.contentHash) {
                  indexed++;
                }
              }
            } finally {
              dictTranslator.closeHandle();
            }
          }
          result = <String, Object?>{
            'totalEntries': total,
            'indexedEntries': indexed,
            'pendingEntries': total - indexed,
            'modelKey': modelKey,
          };

        case 'prepareSync':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final forceRebuild = rawMsg['forceRebuild'] as bool;
          final entries = rawMsg['entries'] as List<_WorkerEntryInput>?;
          final precomputed =
              rawMsg['precomputed'] as List<_PrecomputedEntryDoc>?;

          final stored = forceRebuild
              ? const <String, _StoredInt8Vector>{}
              : loadModelVectors(dbPath, modelKey);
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
            dictTranslator.sync(dbPath: dictDbPath, revision: dictRevision);
            try {
              final list = entries ?? const <_WorkerEntryInput>[];
              for (final input in list) {
                currentIds.add(input.id);
                final resolved = resolveWorkerDoc(input, dictRevision);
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
              dictTranslator.closeHandle();
            }
          }

          final staleIds = forceRebuild
              ? const <String>[]
              : stored.keys.where((k) => !currentIds.contains(k)).toList();
          if (staleIds.isNotEmpty) {
            for (final stale in staleIds) {
              docCache.remove(stale);
            }
          }
          result = <String, Object?>{'staleIds': staleIds, 'pending': pending};

        case 'commitSync':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final forceRebuild = rawMsg['forceRebuild'] as bool;
          final staleIds = (rawMsg['staleIds'] as List<Object?>).cast<String>();
          final pendingIds = (rawMsg['pendingIds'] as List<Object?>)
              .cast<String>();
          final pendingHashes = (rawMsg['pendingHashes'] as List<Object?>)
              .cast<String>();
          final embeddings = (rawMsg['embeddings'] as List<Object?>)
              .cast<TransferableTypedData>();
          final nowMs = rawMsg['nowMs'] as int;

          final database = ensureDb(dbPath);
          final stored = forceRebuild
              ? <String, _StoredInt8Vector>{}
              : Map<String, _StoredInt8Vector>.of(
                  loadModelVectors(dbPath, modelKey),
                );

          database.execute('BEGIN IMMEDIATE');
          try {
            if (forceRebuild) {
              database.execute(
                'DELETE FROM entry_vectors WHERE model_key = ?',
                [modelKey],
              );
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
                  stored[entryId] = _StoredInt8Vector(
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

          loadedModelKey = modelKey;
          memoryCache = stored;
          touchIdleTimer();
          result = stored.length;

        case 'hasModelVectors':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final stored = loadModelVectors(dbPath, modelKey);
          result = stored.isNotEmpty;

        case 'scoreVector':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final queryVec = (rawMsg['queryVec'] as TransferableTypedData)
              .materialize()
              .asFloat32List();
          final candidateIds = (rawMsg['candidateIds'] as List<Object?>)
              .cast<String>();
          final maxVectorCandidates = rawMsg['maxVectorCandidates'] as int;
          final minSimilarity = rawMsg['minSimilarity'] as double;

          final stored = loadModelVectors(dbPath, modelKey);
          final scored = <({String id, double sim})>[];
          for (final entryId in candidateIds) {
            final vec = stored[entryId];
            if (vec == null || vec.dim != queryVec.length) continue;
            final sim = VectorQuantizer.dotFloat32Int8(
              queryVec,
              vec.data,
              vec.scale,
            );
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
          result = flat;

        case 'listModelVectorSummaries':
          final dbPath = rawMsg['dbPath'] as String;
          final database = ensureDb(dbPath);
          final rows = database.select(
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
          final summaryMap = <String, List<Object?>>{};
          for (final entry in partsByModel.entries) {
            final mk = entry.key;
            final digest = sha256
                .convert(utf8.encode(entry.value.join('\n')))
                .toString();
            summaryMap[mk] = <Object?>[
              countByModel[mk] ?? 0,
              latestByModel[mk] ?? 0,
              digest,
            ];
          }
          result = summaryMap;

        case 'exportModelVectors':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final database = ensureDb(dbPath);
          final rows = database.select(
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
          result = records;

        case 'exportAllModelVectors':
          final dbPath = rawMsg['dbPath'] as String;
          final database = ensureDb(dbPath);
          final rows = database.select(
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
          result = grouped;

        case 'importModelVectors':
          final dbPath = rawMsg['dbPath'] as String;
          final modelKey = rawMsg['modelKey'] as String;
          final records = (rawMsg['records'] as List<Object?>)
              .cast<Map<String, dynamic>>();
          final replaceModel = rawMsg['replaceModel'] as bool;
          final database = ensureDb(dbPath);

          final existingMap = <String, ({String hash, int updatedAt})>{};
          if (!replaceModel) {
            final rows = database.select(
              'SELECT entry_id, content_hash, updated_at FROM entry_vectors WHERE model_key = ?',
              [modelKey],
            );
            for (final row in rows) {
              final entryId = row['entry_id'] as String?;
              final h = row['content_hash'] as String?;
              final ts = (row['updated_at'] as num?)?.toInt() ?? 0;
              if (entryId != null && h != null) {
                existingMap[entryId] = (hash: h, updatedAt: ts);
              }
            }
          }

          var imported = 0;
          database.execute('BEGIN IMMEDIATE');
          try {
            if (replaceModel) {
              database.execute(
                'DELETE FROM entry_vectors WHERE model_key = ?',
                [modelKey],
              );
            }
            final stmt = database.prepare(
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
                if (entryId.isEmpty ||
                    hash.isEmpty ||
                    dim <= 0 ||
                    vecB64.isEmpty) {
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
                stmt.execute([
                  entryId,
                  modelKey,
                  hash,
                  dim,
                  scale,
                  bytes,
                  updatedAt,
                ]);
                imported++;
              }
            } finally {
              stmt.dispose();
            }
            database.execute('COMMIT');
          } catch (_) {
            database.execute('ROLLBACK');
            rethrow;
          }

          if (imported > 0 || replaceModel) {
            if (loadedModelKey == modelKey) {
              memoryCache = null;
              loadedModelKey = null;
            }
          }
          result = imported;

        default:
          throw StateError('Unknown PromptLibraryVectorWorker op: $op');
      }
      if (id != null) {
        args.responsePort.send(<String, Object?>{'id': id, 'result': result});
      }
    } catch (e) {
      if (id != null) {
        args.responsePort.send(<String, Object?>{
          'id': id,
          'error': e.toString(),
        });
      }
    }
  });
}
