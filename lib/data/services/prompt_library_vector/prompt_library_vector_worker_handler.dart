import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/services/isolate_rpc_worker.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_doc_models.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_sqlite_store.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';
import 'package:sqlite3/sqlite3.dart';

void promptLibraryVectorWorkerMain(IsolateRpcInit<int> init) {
  final handler = PromptLibraryVectorWorkerHandler(
    idleDelay: Duration(milliseconds: init.args),
  );

  IsolateRpcWorker.runWorkerLoop<int>(
    init: init,
    onShutdown: handler.disposeAll,
    wrapError: (e) => StateError('$e'),
    onRequest: (op, rawMsg) {
      if (op == 'releaseMemoryCache') {
        handler.releaseMemory();
        return null;
      }
      return handler.dispatch(op, rawMsg);
    },
  );
}

class PromptLibraryVectorWorkerHandler {
  PromptLibraryVectorWorkerHandler({required this.idleDelay});

  final Duration idleDelay;
  final WorkerTagTranslator _dictTranslator = WorkerTagTranslator();
  final Map<String, CachedSemanticDoc> _docCache =
      <String, CachedSemanticDoc>{};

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

  CachedSemanticDoc _resolveWorkerDoc(
    WorkerEntryInput input,
    int dictRevision,
  ) {
    final cached = _docCache[input.id];
    if (cached != null && cached.matchesInput(input, dictRevision)) {
      return cached;
    }
    final doc = buildSemanticDocumentFromFields(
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
    final hash = computeVectorContentHash(doc);
    final next = CachedSemanticDoc(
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
    final entries = rawMsg['entries'] as List<WorkerEntryInput>?;
    final precomputed = rawMsg['precomputed'] as List<PrecomputedEntryDoc>?;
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
        final list = entries ?? const <WorkerEntryInput>[];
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
    final entries = rawMsg['entries'] as List<WorkerEntryInput>?;
    final precomputed = rawMsg['precomputed'] as List<PrecomputedEntryDoc>?;

    final stored = forceRebuild
        ? const <String, StoredInt8Vector>{}
        : _loadModelVectors(dbPath, modelKey);
    final currentIds = <String>{};
    final pending = <PrecomputedEntryDoc>[];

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
        final list = entries ?? const <WorkerEntryInput>[];
        for (final input in list) {
          currentIds.add(input.id);
          final resolved = _resolveWorkerDoc(input, dictRevision);
          final old = stored[input.id];
          if (forceRebuild ||
              old == null ||
              old.contentHash != resolved.contentHash) {
            pending.add(
              PrecomputedEntryDoc(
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

    _applyCommitTransaction(
      database: database,
      stored: stored,
      modelKey: modelKey,
      forceRebuild: forceRebuild,
      staleIds: staleIds,
      pendingIds: pendingIds,
      pendingHashes: pendingHashes,
      embeddings: embeddings,
      nowMs: nowMs,
    );

    _loadedModelKey = modelKey;
    _memoryCache = stored;
    _touchIdleTimer();
    return stored.length;
  }

  void _applyCommitTransaction({
    required Database database,
    required Map<String, StoredInt8Vector> stored,
    required String modelKey,
    required bool forceRebuild,
    required List<String> staleIds,
    required List<String> pendingIds,
    required List<String> pendingHashes,
    required List<TransferableTypedData> embeddings,
    required int nowMs,
  }) {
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
