import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/isolate_rpc_worker.dart';
import 'package:novelai_harness/data/services/readonly_sqlite_handle.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_query_engine.dart';

/// 常驻离线词库只读 SQLite 检索 Worker（复用单一连接、4 MiB 页缓存与预编译语句）
class TagDictionarySearchWorker {
  TagDictionarySearchWorker._(this._rpc);

  final IsolateRpcWorker _rpc;

  bool get isClosed => _rpc.isClosed;

  static Future<TagDictionarySearchWorker> spawn({
    void Function()? onUnexpectedExit,
  }) async {
    final rpc = await IsolateRpcWorker.spawn<void>(
      entryPoint: tagDictionaryWorkerMain,
      args: null,
      debugName: 'TagDictionarySearchWorker',
      onUnexpectedExit: onUnexpectedExit,
    );
    return TagDictionarySearchWorker._(rpc);
  }

  Future<List<TagSuggestion>> search({
    required String dbPath,
    required String query,
    DanbooruTagCategory? category,
    required int limit,
  }) async {
    final res = await _rpc.call<List<Object?>>(<String, Object?>{
      'op': 'search',
      'dbPath': dbPath,
      'query': query,
      'categoryCode': category?.code,
      'limit': limit,
    });
    return res.cast<TagSuggestion>();
  }

  Future<void> closeDb() async {
    if (_rpc.isClosed) return;
    await _rpc.call<Object?>(const <String, Object?>{'op': 'closeDb'});
  }

  Future<void> shutdown() => _rpc.shutdown();
}

void tagDictionaryWorkerMain(IsolateRpcInit<void> init) {
  final dbHandle = ReadonlySqliteHandle(
    logScope: 'TagDictionaryWorker',
    cacheSizeKiB: 4096,
  );

  IsolateRpcWorker.runWorkerLoop<void>(
    init: init,
    onShutdown: dbHandle.close,
    onRequest: (op, req) {
      switch (op) {
        case 'closeDb':
          dbHandle.close();
          return true;
        case 'search':
          final dbPath = req['dbPath'] as String;
          final query = req['query'] as String;
          final catCode = req['categoryCode'] as int?;
          final limit = req['limit'] as int;
          final category = catCode == null
              ? null
              : DanbooruTagCategory.fromCode('$catCode');
          final activeDb = dbHandle.ensureOpen(dbPath);
          return queryTagDatabase(
            activeDb,
            query,
            category: category,
            limit: limit,
            stmtCache: dbHandle.statementCache,
          );
        default:
          throw ArgumentError('Unknown op: $op');
      }
    },
  );
}
