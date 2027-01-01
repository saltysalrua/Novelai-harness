/// 客户端内置配套 Cloudflare Worker 源码元数据清单。
///
/// 由 `dart run tool/sync_cloudflare_worker_assets.dart` 维护，并由
/// `tool/gates.dart` 的 Worker 资产同步门禁强制校验与
/// `cloudflare/prompt-library-sync/src/` 及 `assets/cloudflare_worker/` 零漂移。
abstract final class CloudflareWorkerBundle {
  static const int protocolVersion = 2;
  static const String workerVersion = '2.1.0';
  static const String workerBuildHash = '1d24a4e55cff';
  static const String compatibilityDate = '2026-01-01';
  static const String mainModule = 'worker.js';
  static const String assetDirectory = 'assets/cloudflare_worker';

  static const List<String> moduleFiles = <String>[
    'blobs.js',
    'constants.js',
    'db.js',
    'http.js',
    'sanitizers.js',
    'sync_push_plan.js',
    'sync_v1_handlers.js',
    'sync_v2_pull.js',
    'sync_v2_push.js',
    'worker.js',
  ];

  static String assetPathFor(String fileName) => '$assetDirectory/$fileName';
}
