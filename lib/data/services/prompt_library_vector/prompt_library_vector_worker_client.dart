import 'dart:isolate';
import 'dart:typed_data';

import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/services/isolate_rpc_worker.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_doc_models.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_worker_handler.dart';

/// 常驻个人词库向量 Worker Isolate 客户端
///
/// 将 SQLite 读写、Int8 向量常驻缓存、文档哈希 diff、余弦打分与云同步序列化
/// 全部下沉至后台 Isolate，主线程仅处理轻量消息与网络请求。
class PromptLibraryVectorWorker {
  PromptLibraryVectorWorker._(this._rpc);

  final IsolateRpcWorker _rpc;

  bool get isDisposed => _rpc.isClosed;

  static Future<PromptLibraryVectorWorker> spawn({
    required Duration idleEvictDelay,
    required void Function() onUnexpectedExit,
  }) async {
    final rpc = await IsolateRpcWorker.spawn<int>(
      entryPoint: promptLibraryVectorWorkerMain,
      args: idleEvictDelay.inMilliseconds,
      debugName: 'PromptLibraryVectorWorker',
      onUnexpectedExit: onUnexpectedExit,
    );
    return PromptLibraryVectorWorker._(rpc);
  }

  Future<PromptLibraryVectorStats> getIndexStats({
    required String dbPath,
    required String modelKey,
    required List<WorkerEntryInput>? entries,
    required List<PrecomputedEntryDoc>? precomputed,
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
    required List<WorkerEntryInput>? entries,
    required List<PrecomputedEntryDoc>? precomputed,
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
        if (item is PrecomputedEntryDoc)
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
