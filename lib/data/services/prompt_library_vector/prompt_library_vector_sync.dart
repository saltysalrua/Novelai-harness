import 'dart:typed_data';

import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_doc_models.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_worker_client.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_sqlite_store.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';
import 'package:sqlite3/sqlite3.dart';

typedef PreparedWorkerEntries = ({
  List<WorkerEntryInput>? entries,
  List<PrecomputedEntryDoc>? precomputed,
  String? dictDbPath,
  int dictRevision,
});

/// 增量同步个人词库向量索引的协调器（支持单飞保护、Worker/本地双路径与事务提交）
class PromptLibraryVectorSyncCoordinator {
  PromptLibraryVectorSyncCoordinator({
    required this.embeddingService,
    required this.useWorker,
    required this.resolveDbPath,
    required this.ensureWorker,
    required this.prepareWorkerEntries,
    required this.openDb,
    required this.loadModelVectors,
    required this.resolveSemanticDoc,
    required this.removeDocCacheEntry,
    required this.updateLocalCache,
  });

  final EmbeddingService embeddingService;
  final bool Function() useWorker;
  final Future<String> Function() resolveDbPath;
  final Future<PromptLibraryVectorWorker> Function() ensureWorker;
  final PreparedWorkerEntries Function(
    List<PromptComboEntry> entries, {
    PromptTagTranslator? translateTag,
  })
  prepareWorkerEntries;
  final Future<Database> Function() openDb;
  final Future<Map<String, StoredInt8Vector>> Function(String modelKey)
  loadModelVectors;
  final ({String doc, String hash}) Function(
    PromptComboEntry entry, {
    PromptTagTranslator? translateTag,
  })
  resolveSemanticDoc;
  final void Function(String entryId) removeDocCacheEntry;
  final void Function(String modelKey, Map<String, StoredInt8Vector> stored)
  updateLocalCache;

  Future<PromptLibraryVectorSyncResult>? _activeSync;

  Future<PromptLibraryVectorSyncResult> syncEntries(
    List<PromptComboEntry> entries,
    SemanticSearchConfig config, {
    bool forceRebuild = false,
    PromptTagTranslator? translateTag,
    void Function(int completed, int total)? onProgress,
  }) {
    final existing = _activeSync;
    if (existing != null && !forceRebuild) return existing;
    late final Future<PromptLibraryVectorSyncResult> tracked;
    tracked =
        _runSync(
          entries,
          config,
          forceRebuild: forceRebuild,
          translateTag: translateTag,
          onProgress: onProgress,
        ).whenComplete(() {
          if (identical(_activeSync, tracked)) _activeSync = null;
        });
    _activeSync = tracked;
    return tracked;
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
    if (useWorker()) {
      return _runWorkerSync(
        entries,
        config,
        forceRebuild: forceRebuild,
        translateTag: translateTag,
        onProgress: onProgress,
      );
    }
    return _runLocalSync(
      entries,
      config,
      forceRebuild: forceRebuild,
      translateTag: translateTag,
      onProgress: onProgress,
    );
  }

  Future<PromptLibraryVectorSyncResult> _runWorkerSync(
    List<PromptComboEntry> entries,
    SemanticSearchConfig config, {
    required bool forceRebuild,
    PromptTagTranslator? translateTag,
    void Function(int completed, int total)? onProgress,
  }) async {
    final modelKey = config.embeddingModelKey;
    final dbPath = await resolveDbPath();
    final worker = await ensureWorker();
    final prepared = prepareWorkerEntries(entries, translateTag: translateTag);
    final diff = await worker.prepareSync(
      dbPath: dbPath,
      modelKey: modelKey,
      forceRebuild: forceRebuild,
      entries: prepared.entries,
      precomputed: prepared.precomputed,
      dictDbPath: prepared.dictDbPath,
      dictRevision: prepared.dictRevision,
    );

    if (!forceRebuild && diff.staleIds.isEmpty && diff.pendingEntries.isEmpty) {
      return PromptLibraryVectorSyncResult(
        totalEntries: entries.length,
        indexedEntries: entries.length,
        updatedCount: 0,
        removedCount: 0,
      );
    }

    final newVectors = diff.pendingEntries.isEmpty
        ? const <Float32List>[]
        : await embeddingService.embedTexts(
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

  Future<PromptLibraryVectorSyncResult> _runLocalSync(
    List<PromptComboEntry> entries,
    SemanticSearchConfig config, {
    required bool forceRebuild,
    PromptTagTranslator? translateTag,
    void Function(int completed, int total)? onProgress,
  }) async {
    final modelKey = config.embeddingModelKey;
    final db = await openDb();
    final stored = forceRebuild
        ? <String, StoredInt8Vector>{}
        : Map<String, StoredInt8Vector>.of(await loadModelVectors(modelKey));

    final currentIds = <String>{for (final e in entries) e.id};
    final staleIds = forceRebuild
        ? const <String>[]
        : stored.keys.where((id) => !currentIds.contains(id)).toList();

    final pendingEntries = <({String id, String hash, String doc})>[];
    for (final entry in entries) {
      final resolved = resolveSemanticDoc(entry, translateTag: translateTag);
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
        : await embeddingService.embedTexts(
            [for (final item in pendingEntries) item.doc],
            config: config,
            inputType: EmbeddingInputType.document,
            onProgress: onProgress,
          );

    _commitLocalSync(
      db: db,
      stored: stored,
      modelKey: modelKey,
      forceRebuild: forceRebuild,
      staleIds: staleIds,
      pendingEntries: pendingEntries,
      newVectors: newVectors,
    );
    updateLocalCache(modelKey, stored);

    return PromptLibraryVectorSyncResult(
      totalEntries: entries.length,
      indexedEntries: stored.length,
      updatedCount: pendingEntries.length,
      removedCount: staleIds.length,
    );
  }

  void _commitLocalSync({
    required Database db,
    required Map<String, StoredInt8Vector> stored,
    required String modelKey,
    required bool forceRebuild,
    required List<String> staleIds,
    required List<({String id, String hash, String doc})> pendingEntries,
    required List<Float32List> newVectors,
  }) {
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
            removeDocCacheEntry(id);
          }
        } finally {
          delStmt.close();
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
            stored[item.id] = StoredInt8Vector(
              contentHash: item.hash,
              dim: q.dimensions,
              scale: q.scale,
              data: q.data,
            );
          }
        } finally {
          upsertStmt.close();
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}
