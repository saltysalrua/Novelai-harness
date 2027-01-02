import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_search_models.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_vector/danbooru_vector_bundle_downloader.dart';
import 'package:novelai_harness/data/services/danbooru_vector/danbooru_vector_search.dart';
import 'package:novelai_harness/data/services/danbooru_vector/danbooru_vector_worker.dart';
import 'package:novelai_harness/data/services/danbooru_vector/nhvec_codec.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

export 'package:novelai_harness/data/models/danbooru_vector_models.dart';
export 'package:novelai_harness/data/services/danbooru_vector/nhvec_codec.dart'
    show NhvecCodec;

/// 本地 Danbooru 量化向量索引服务
///
/// 职责：
/// - 管理本地按需下载或导入的 `.nhvec` / `.nhvec.gz` 向量底包（不进安装包）；
/// - 使用用户自配 Embedding API 算单条 Query 向量 + 本地极速量化扫描 + 可选免费 Rerank；
/// - 闲置 3 分钟自动释放内存中的大向量数组，对移动端内存与发热极度友好。
class DanbooruVectorIndexService {
  static final DanbooruVectorIndexService instance =
      DanbooruVectorIndexService._();

  DanbooruVectorIndexService._()
    : _httpClient = http.Client(),
      _ownsClient = true,
      _customIndexPath = null,
      _idleEvictDelay = _defaultIdleEvictDelay,
      _searchEngine = DanbooruVectorSearchEngine(
        embeddingService: EmbeddingService.instance,
        rerankService: RerankService.instance,
      ) {
    _downloader = DanbooruVectorBundleDownloader(_httpClient);
  }

  @visibleForTesting
  DanbooruVectorIndexService.forTesting({
    required EmbeddingService embeddingService,
    required RerankService rerankService,
    http.Client? httpClient,
    String? indexPath,
    Uint8List? preloadedBytes,
    this._idleEvictDelay = _defaultIdleEvictDelay,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _customIndexPath = indexPath,
       _searchEngine = DanbooruVectorSearchEngine(
         embeddingService: embeddingService,
         rerankService: rerankService,
       ) {
    _downloader = DanbooruVectorBundleDownloader(_httpClient);
    if (preloadedBytes != null) {
      _preloadedBytes = preloadedBytes;
      _headerCache = NhvecCodec.parseHeaderOnly(preloadedBytes);
    }
  }

  final http.Client _httpClient;
  final bool _ownsClient;
  final String? _customIndexPath;
  final Duration _idleEvictDelay;
  final DanbooruVectorSearchEngine _searchEngine;
  late final DanbooruVectorBundleDownloader _downloader;

  Uint8List? _preloadedBytes;
  DanbooruVectorWorker? _worker;
  Future<DanbooruVectorWorker>? _workerStarting;
  int _workerGeneration = 0;
  DanbooruVectorIndexInfo? _workerLoadedInfo;
  DanbooruVectorIndexInfo? _headerCache;
  Future<DanbooruVectorIndexInfo?>? _loadingFuture;
  Timer? _idleEvictTimer;
  int _activeInstallCount = 0;

  static const Duration _defaultIdleEvictDelay = Duration(minutes: 3);

  @visibleForTesting
  bool get debugIsWorkerRunning => _worker != null && !_worker!.isClosed;

  /// 清理下载/解压中途异常中断遗留的 `danbooru_index.nhvec.*.tmp` 大临时文件
  Future<int> cleanupStaleTempFiles() async {
    if (_activeInstallCount > 0) return 0;
    try {
      final targetPath = await _resolveIndexPath();
      return await _downloader.sweepTempFilesForTarget(targetPath);
    } catch (_) {
      return 0;
    }
  }

  Future<String> _resolveIndexPath() async {
    if (_customIndexPath != null && _customIndexPath.isNotEmpty) {
      return _customIndexPath;
    }
    final supportDir = await getApplicationSupportDirectory();
    return p.join(supportDir.path, 'semantic_index', 'danbooru_index.nhvec');
  }

  void _touchIdleTimer() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = Timer(_idleEvictDelay, () {
      unawaited(_terminateWorker());
    });
  }

  /// 内存告警或切后台时立即取消空闲回收定时器并终止常驻向量 Worker Isolate。
  Future<void> releaseMemoryCache() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    return _terminateWorker();
  }

  Future<void> _terminateWorker() async {
    _workerGeneration++;
    final starting = _workerStarting;
    _workerStarting = null;
    final worker = _worker;
    _worker = null;
    _workerLoadedInfo = null;
    if (worker != null) {
      await worker.shutdown();
    }
    if (starting != null) {
      try {
        final spawned = await starting;
        await spawned.shutdown();
      } on StateError catch (e) {
        // Expected when startup detects generation change and self-terminates.
        DiagnosticLogger.logInfo(
          scope: 'DanbooruVectorIndexService',
          operation: 'terminateWorker',
          message: 'in-flight worker startup cancelled: $e',
        );
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'DanbooruVectorIndexService',
          operation: 'terminate in-flight worker startup',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<DanbooruVectorWorker> _ensureWorkerStarted() async {
    final existing = _worker;
    if (existing != null && !existing.isClosed) {
      return existing;
    }
    final starting = _workerStarting;
    if (starting != null) return starting;

    final generation = _workerGeneration;
    final task = () async {
      late final DanbooruVectorWorker worker;
      worker = await DanbooruVectorWorker.spawn(
        onUnexpectedExit: () {
          if (identical(_worker, worker)) {
            _worker = null;
            _workerLoadedInfo = null;
          }
        },
      );
      if (_workerGeneration != generation) {
        await worker.shutdown();
        throw StateError('DanbooruVectorWorker was terminated during startup');
      }
      _worker = worker;
      return worker;
    }();
    _workerStarting = task;
    try {
      return await task;
    } finally {
      if (identical(_workerStarting, task)) {
        _workerStarting = null;
      }
    }
  }

  /// 是否有已安装的本地底包（同步快速判断：已读过头缓存或文件存在）
  Future<bool> hasInstalledIndex() async {
    if (_workerLoadedInfo != null ||
        _headerCache != null ||
        _preloadedBytes != null) {
      return true;
    }
    final path = await _resolveIndexPath();
    return File(path).existsSync();
  }

  /// 读取已安装底包头信息（优先读缓存；未安装返回 null）
  Future<DanbooruVectorIndexInfo?> getInstalledInfo() async {
    if (_headerCache != null) return _headerCache;
    if (_workerLoadedInfo != null) {
      _headerCache = _workerLoadedInfo;
      return _headerCache;
    }
    final path = await _resolveIndexPath();
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      final stat = file.statSync();
      // 仅读取文件前 8 KB 即可解析未压缩头，若是 gzip 才整文件读取
      final raf = file.openSync();
      Uint8List head;
      try {
        head = raf.readSync(math.min(8192, stat.size));
      } finally {
        raf.closeSync();
      }
      final isGzip = head.length >= 2 && head[0] == 0x1F && head[1] == 0x8B;
      final bytes = isGzip ? await file.readAsBytes() : head;
      final info = NhvecCodec.parseHeaderOnly(bytes, fileSizeBytes: stat.size);
      _headerCache = info;
      return info;
    } catch (_) {
      return null;
    }
  }

  /// 从本地文件导入 `.nhvec` 或 `.nhvec.gz` 向量底包
  Future<DanbooruVectorIndexInfo> installFromLocalFile(
    String sourcePath,
  ) async {
    final src = File(sourcePath);
    if (!await src.exists()) {
      throw const SemanticSearchException('所选向量底包文件不存在');
    }
    await cleanupStaleTempFiles();
    return _validateAndInstallFromFile(sourcePath);
  }

  /// 在线拉取 GitHub Releases 向量包清单（超时或网络异常自动回退内置清单）
  Future<List<DanbooruVectorPackOption>> fetchAvailablePacks({
    String manifestUrl = DanbooruVectorPackCatalog.defaultManifestUrl,
  }) => _downloader.fetchAvailablePacks(manifestUrl: manifestUrl);

  /// 从指定 URL（如 GitHub Releases 直链）下载并安装 `.nhvec` / `.nhvec.gz`
  ///
  /// 若传入 [expectedSha256]，会在解包前校验下载字节完整性，防止半截损包。
  Future<DanbooruVectorIndexInfo> installFromUrl(
    String url, {
    String? expectedSha256,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final targetPath = await _resolveIndexPath();
    final shouldSweep = _activeInstallCount == 0;
    _activeInstallCount++;
    try {
      return await _downloader.downloadAndInstall(
        url: url,
        targetPath: targetPath,
        sweepExistingTemps: shouldSweep,
        expectedSha256: expectedSha256,
        onProgress: onProgress,
        installFromTempFile: _validateAndInstallFromFile,
      );
    } finally {
      _activeInstallCount--;
    }
  }

  Future<DanbooruVectorIndexInfo> _validateAndInstallFromFile(
    String sourcePath,
  ) async {
    _activeInstallCount++;
    try {
      final targetPath = await _resolveIndexPath();
      final worker = await _ensureWorkerStarted();
      final info = await worker.installFromFile(
        sourcePath: sourcePath,
        targetPath: targetPath,
      );
      _preloadedBytes = null;
      _workerLoadedInfo = info;
      _headerCache = info;
      _touchIdleTimer();
      return info;
    } finally {
      _activeInstallCount--;
    }
  }

  /// 删除本地已安装的 Danbooru 向量底包并释放内存
  Future<void> deleteInstalledIndex() async {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    _loadingFuture = null;
    await _terminateWorker();
    _preloadedBytes = null;
    _headerCache = null;
    final path = await _resolveIndexPath();
    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
    }
    await cleanupStaleTempFiles();
  }

  Future<DanbooruVectorIndexInfo?> _ensureLoaded() async {
    if (_worker != null && !_worker!.isClosed && _workerLoadedInfo != null) {
      _touchIdleTimer();
      return _workerLoadedInfo;
    }
    final existing = _loadingFuture;
    if (existing != null) return existing;

    final task = () async {
      final preloaded = _preloadedBytes;
      if (preloaded != null) {
        final worker = await _ensureWorkerStarted();
        final info = await worker.loadFromBytes(preloaded);
        _workerLoadedInfo = info;
        _headerCache = info;
        _touchIdleTimer();
        return info;
      }
      final path = await _resolveIndexPath();
      if (!File(path).existsSync()) return null;
      final worker = await _ensureWorkerStarted();
      final info = await worker.loadFromFile(path);
      _workerLoadedInfo = info;
      _headerCache = info;
      _touchIdleTimer();
      return info;
    }();
    late final Future<DanbooruVectorIndexInfo?> tracked;
    tracked = task.whenComplete(() {
      if (identical(_loadingFuture, tracked)) _loadingFuture = null;
    });
    _loadingFuture = tracked;
    return tracked;
  }

  /// 执行本地 Danbooru 向量语义检索（可选分段 + 可选在线 Rerank 精排）
  Future<List<DanbooruSearchResult>> search(
    String query, {
    required SemanticSearchConfig config,
    int limit = 20,
    List<DanbooruTagCategory>? categories,
    bool useSegmentation = false,
    bool allowRerank = true,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    if (!config.isEmbeddingReady) {
      throw const SemanticSearchException('Embedding 服务未启用或配置不完整');
    }

    final info = await _ensureLoaded();
    if (info == null) {
      throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
    }

    return _searchEngine.execute(
      query: q,
      config: config,
      info: info,
      limit: limit,
      categories: categories,
      useSegmentation: useSegmentation,
      allowRerank: allowRerank,
      scanWorker:
          ({
            required queryVecs,
            required catBitmask,
            required extraCatCodes,
            required topK,
          }) async {
            if (_worker == null ||
                _worker!.isClosed ||
                _workerLoadedInfo == null) {
              final reloaded = await _ensureLoaded();
              if (reloaded == null) {
                throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
              }
            }
            _touchIdleTimer();
            final hits = await _worker!.scan(
              queryVecs: queryVecs,
              catBitmask: catBitmask,
              extraCatCodes: extraCatCodes,
              topK: topK,
            );
            _touchIdleTimer();
            return hits;
          },
    );
  }

  void close() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    _loadingFuture = null;
    unawaited(_terminateWorker());
    _preloadedBytes = null;
    _headerCache = null;
    if (_ownsClient) _httpClient.close();
  }
}
