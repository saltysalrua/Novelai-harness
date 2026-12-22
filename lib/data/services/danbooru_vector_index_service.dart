import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_search_models.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/bounded_decompression.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

export 'package:novelai_harness/data/models/danbooru_vector_models.dart';

part 'danbooru_vector_codec.dart';

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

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
    : _embeddingService = EmbeddingService.instance,
      _rerankService = RerankService.instance,
      _httpClient = http.Client(),
      _customIndexPath = null,
      _idleEvictDelay = _defaultIdleEvictDelay;

  DanbooruVectorIndexService.forTesting({
    required this._embeddingService,
    required this._rerankService,
    http.Client? httpClient,
    String? indexPath,
    Uint8List? preloadedBytes,
    this._idleEvictDelay = _defaultIdleEvictDelay,
  }) : _httpClient = httpClient ?? http.Client(),
       _customIndexPath = indexPath {
    if (preloadedBytes != null) {
      _preloadedBytes = preloadedBytes;
      _headerCache = NhvecCodec.parseHeaderOnly(preloadedBytes);
    }
  }

  final EmbeddingService _embeddingService;
  final RerankService _rerankService;
  final http.Client _httpClient;
  final String? _customIndexPath;
  final Duration _idleEvictDelay;

  Uint8List? _preloadedBytes;
  _DanbooruVectorWorker? _worker;
  Future<_DanbooruVectorWorker>? _workerStarting;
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
      return await _sweepTempFilesForTarget(targetPath);
    } catch (_) {
      return 0;
    }
  }

  Future<int> _sweepTempFilesForTarget(String targetPath) async {
    final targetDir = Directory(p.dirname(targetPath));
    if (!await targetDir.exists()) return 0;
    final prefix = '${p.basename(targetPath)}.';
    var removed = 0;
    await for (final entity in targetDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith(prefix) || !name.endsWith('.tmp')) continue;
      try {
        await entity.delete();
        removed++;
      } catch (_) {}
    }
    return removed;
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
      } on StateError {
        // Expected when startup detects generation change and self-terminates.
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

  Future<_DanbooruVectorWorker> _ensureWorkerStarted() async {
    final existing = _worker;
    if (existing != null && !existing.isClosed) {
      return existing;
    }
    final starting = _workerStarting;
    if (starting != null) return starting;

    final generation = _workerGeneration;
    final task = () async {
      late final _DanbooruVectorWorker worker;
      worker = await _DanbooruVectorWorker.spawn(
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
  }) async {
    try {
      final resp = await _httpClient
          .get(Uri.parse(manifestUrl))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final baseUrl = manifestUrl.substring(
          0,
          math.max(0, manifestUrl.lastIndexOf('/')),
        );
        final parsed = DanbooruVectorPackCatalog.parseManifestJson(
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          baseReleaseUrl: baseUrl.isNotEmpty
              ? baseUrl
              : DanbooruVectorPackCatalog.defaultReleaseBaseUrl,
        );
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DanbooruVectorIndexService',
        operation: 'fetchAvailablePacks',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return DanbooruVectorPackCatalog.builtinPacks;
  }

  /// 从指定 URL（如 GitHub Releases 直链）下载并安装 `.nhvec` / `.nhvec.gz`
  ///
  /// 若传入 [expectedSha256]，会在解包前校验下载字节完整性，防止半截损包。
  Future<DanbooruVectorIndexInfo> installFromUrl(
    String url, {
    String? expectedSha256,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      throw const SemanticSearchException('请输入有效的向量底包下载地址');
    }
    final req = http.Request('GET', uri);
    final resp = await _httpClient
        .send(req)
        .timeout(const Duration(seconds: 45));
    if (resp.statusCode != 200) {
      throw SemanticSearchException(
        '下载向量底包失败: HTTP ${resp.statusCode}',
        statusCode: resp.statusCode,
      );
    }
    final total = resp.contentLength;
    final targetPath = await _resolveIndexPath();
    final targetDir = Directory(p.dirname(targetPath));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    if (_activeInstallCount == 0) {
      await _sweepTempFilesForTarget(targetPath);
    }
    _activeInstallCount++;
    final downloadTmp = File(
      '$targetPath.dl.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final expectHash = expectedSha256?.trim().toLowerCase() ?? '';
    final digestSink = _DigestSink();
    final hashInput = expectHash.isNotEmpty
        ? sha256.startChunkedConversion(digestSink)
        : null;
    final fileSink = downloadTmp.openWrite();
    var received = 0;
    try {
      await for (final chunk in resp.stream.timeout(
        const Duration(seconds: 45),
      )) {
        fileSink.add(chunk);
        hashInput?.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await fileSink.flush();
      await fileSink.close();
      hashInput?.close();

      if (expectHash.isNotEmpty) {
        final actualHash = digestSink.value?.toString().toLowerCase() ?? '';
        if (actualHash != expectHash) {
          throw const SemanticSearchException('向量包 SHA-256 校验失败，请重试下载');
        }
      }
      return await _validateAndInstallFromFile(downloadTmp.path);
    } catch (_) {
      try {
        await fileSink.close();
      } catch (_) {}
      rethrow;
    } finally {
      _activeInstallCount--;
      try {
        if (await downloadTmp.exists()) {
          await downloadTmp.delete();
        }
      } catch (_) {}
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
    _loadingFuture = task;
    unawaited(
      task.whenComplete(() {
        if (identical(_loadingFuture, task)) _loadingFuture = null;
      }),
    );
    return task;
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

    var catBitmask = 0;
    List<int>? extraCatCodes;
    final catCodes = (categories != null && categories.isNotEmpty)
        ? [for (final c in categories) c.code]
        : const [0, 3, 4]; // 默认 General / Copyright / Character
    for (final code in catCodes) {
      if (code >= 0 && code < 31) {
        catBitmask |= 1 << code;
      } else {
        (extraCatCodes ??= <int>[]).add(code);
      }
    }

    // 长句轻量分段：仅在显式开启且包含标点分隔时拆最多 4 段
    final segments = _splitQuerySegments(q, useSegmentation: useSegmentation);
    final willRerank = allowRerank && config.isRerankReady;
    // Binary 量化过采样更多候选给 Rerank，Int8/Int4 适度过采样
    final oversampleCap = willRerank
        ? math.max(
            config.rerankTopK.clamp(10, 80),
            info.quantization == VectorQuantizationType.binary ? 60 : 30,
          )
        : math.max(limit, 20);

    final queryVecs = <Float32List>[];
    for (final seg in segments) {
      final qVec = await _embeddingService.embedQuery(seg, config: config);
      if (qVec.length != info.dimensions) {
        throw SemanticSearchException(
          '向量维度不匹配：本地底包为 ${info.dimensions} 维'
          '${info.model.isNotEmpty ? ' (${info.model})' : ''}，'
          '当前 Embedding 输出 ${qVec.length} 维',
        );
      }
      queryVecs.add(qVec);
    }

    // 确保 worker 仍在运行（若期间发生意外退出或空闲淘汰则自动重新加载）
    if (_worker == null || _worker!.isClosed || _workerLoadedInfo == null) {
      final reloaded = await _ensureLoaded();
      if (reloaded == null) {
        throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
      }
    }
    _touchIdleTimer();
    final perSegRanked = await _worker!.scan(
      queryVecs: queryVecs,
      catBitmask: catBitmask,
      extraCatCodes: extraCatCodes,
      topK: oversampleCap,
    );
    _touchIdleTimer();

    // 合并多分段结果
    List<_WorkerScanHit> candidates;
    if (perSegRanked.length == 1) {
      candidates = perSegRanked.first;
    } else {
      final fused = VectorQuantizer.rrfFuse<_WorkerScanHit>(
        perSegRanked,
        (c) => c.index.toString(),
        k: 40,
      );
      candidates = [
        for (final item in fused.take(oversampleCap))
          _WorkerScanHit(
            index: item.item.index,
            rawSim: item.item.rawSim,
            finalScore: item.score * 40.0,
            tag: item.item.tag,
            zhName: item.item.zhName,
            category: item.item.category,
            count: item.item.count,
          ),
      ];
    }

    if (candidates.isEmpty) return const [];

    // 可选 Rerank 精排（仅 Agent / 显式搜索开启，补全框关闭）
    if (willRerank && candidates.length >= 2) {
      final rerankCap = math.min(
        candidates.length,
        config.rerankTopK.clamp(5, 80),
      );
      final head = candidates.take(rerankCap).toList(growable: false);
      final docs = [
        for (final c in head)
          _formatTagDocForRerank(c.tag, c.zhName, c.category),
      ];
      try {
        final ranked = await _rerankService.rerank(
          query: q,
          documents: docs,
          config: config,
          topN: math.min(limit, head.length),
        );
        if (ranked.isNotEmpty) {
          return [
            for (final item in ranked.take(limit))
              _hitToSearchResult(head[item.index], item.relevanceScore),
          ];
        }
      } catch (error, stackTrace) {
        // Rerank 限流或超时时降级回向量排序并记录诊断日志
        DiagnosticLogger.logError(
          scope: 'DanbooruVectorIndexService',
          operation: 'rerankCandidates',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    return [
      for (final c in candidates.take(limit))
        _hitToSearchResult(c, c.finalScore),
    ];
  }

  static List<String> _splitQuerySegments(
    String query, {
    required bool useSegmentation,
  }) {
    if (!useSegmentation) return [query];
    final parts = query
        .split(RegExp(r'[,，、;；\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.length <= 1) return [query];
    return parts.take(4).toList(growable: false);
  }

  static String _formatTagDocForRerank(String tag, String zh, int catCode) {
    final spaced = tag.replaceAll('_', ' ');
    final cat = DanbooruTagCategory.fromCode('$catCode').label;
    return zh.isNotEmpty ? '$spaced ($zh) [$cat]' : '$spaced [$cat]';
  }

  static DanbooruSearchResult _hitToSearchResult(
    _WorkerScanHit hit,
    double score,
  ) {
    return DanbooruSearchResult(
      tag: hit.tag,
      cnName: hit.zhName,
      category: DanbooruTagCategory.fromCode('${hit.category}'),
      count: hit.count,
      score: score,
    );
  }

  /// 高速本地向量扫描 + 最小堆 Top-K（支持 Int8 / Int4 / Binary 三格式）
  static List<_ScanCandidate> _scanIndexTopK(
    _LoadedDanbooruIndex index,
    Float32List queryVec, {
    required int catBitmask,
    Set<int>? extraCatCodes,
    required int topK,
  }) {
    final n = index.info.count;
    final dim = index.info.dimensions;
    final quant = index.info.quantization;
    final rowBytes = index.rowBytes;
    final vecBytes = index.vectorBytes;
    final int8View = index.int8View;
    final scales = index.scales;
    final cats = index.categories;
    final popBoosts = index.popBoosts;

    final queryBinary = quant == VectorQuantizationType.binary
        ? VectorQuantizer.quantizeBinary(queryVec)
        : null;

    // 维护容量为 topK 的小顶堆
    final heap = <_ScanCandidate>[];
    for (var i = 0; i < n; i++) {
      final cat = cats[i];
      if (cat < 31) {
        if ((catBitmask & (1 << cat)) == 0) continue;
      } else if (extraCatCodes == null || !extraCatCodes.contains(cat)) {
        continue;
      }

      final double rawSim;
      switch (quant) {
        case VectorQuantizationType.int8:
          final offset = i * rowBytes;
          rawSim = VectorQuantizer.dotFloat32Int8(
            queryVec,
            int8View!,
            scales![i],
            offset: offset,
          );
        case VectorQuantizationType.int4:
          final offset = i * rowBytes;
          rawSim = VectorQuantizer.dotFloat32Int4(
            queryVec,
            vecBytes,
            dim,
            scales![i],
            offset: offset,
          );
        case VectorQuantizationType.binary:
          final offset = i * rowBytes;
          rawSim = VectorQuantizer.hammingSimilarityBinary(
            queryBinary!,
            vecBytes,
            dim,
            bOffset: offset,
          );
      }

      // 轻微热度加权（已于解码阶段预计算 log 压缩），避免生僻低频词盖过常见标准标签
      final score = rawSim + popBoosts[i];

      if (heap.length < topK) {
        _heapPush(heap, _ScanCandidate(i, rawSim, score));
      } else if (score > heap[0].finalScore) {
        _heapReplaceRoot(heap, _ScanCandidate(i, rawSim, score));
      }
    }

    heap.sort((a, b) => b.finalScore.compareTo(a.finalScore));
    return heap;
  }

  static void _heapPush(List<_ScanCandidate> heap, _ScanCandidate item) {
    var i = heap.length;
    heap.add(item);
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (heap[i].finalScore >= heap[p].finalScore) break;
      final tmp = heap[i];
      heap[i] = heap[p];
      heap[p] = tmp;
      i = p;
    }
  }

  static void _heapReplaceRoot(List<_ScanCandidate> heap, _ScanCandidate item) {
    heap[0] = item;
    final len = heap.length;
    var i = 0;
    while (true) {
      final l = (i << 1) + 1;
      if (l >= len) break;
      final r = l + 1;
      final smallest = (r < len && heap[r].finalScore < heap[l].finalScore)
          ? r
          : l;
      if (heap[smallest].finalScore >= heap[i].finalScore) break;
      final tmp = heap[i];
      heap[i] = heap[smallest];
      heap[smallest] = tmp;
      i = smallest;
    }
  }

  void dispose() {
    _idleEvictTimer?.cancel();
    _idleEvictTimer = null;
    _loadingFuture = null;
    unawaited(_terminateWorker());
    _preloadedBytes = null;
    _headerCache = null;
    _httpClient.close();
  }
}

/// 常驻 Danbooru 量化向量扫描 Worker Isolate 封装
class _DanbooruVectorWorker {
  _DanbooruVectorWorker._(
    this._isolate,
    this._sendPort,
    this._receivePort,
    this._exitPort,
    this._errorPort,
  );

  final Isolate _isolate;
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final ReceivePort _exitPort;
  final ReceivePort _errorPort;
  final Map<int, Completer<Object?>> _pending = <int, Completer<Object?>>{};
  int _nextId = 1;
  bool _closed = false;

  bool get isClosed => _closed;

  static Future<_DanbooruVectorWorker> spawn({
    void Function()? onUnexpectedExit,
  }) async {
    final receivePort = ReceivePort();
    final exitPort = ReceivePort();
    final errorPort = ReceivePort();
    final readyCompleter = Completer<SendPort>();

    _DanbooruVectorWorker? worker;
    var terminatedEarly = false;
    Object? earlyError;

    void handleTermination([Object? err]) {
      final error =
          err ?? StateError('DanbooruVectorWorker exited unexpectedly');
      if (!readyCompleter.isCompleted) {
        readyCompleter.completeError(error);
      }
      final active = worker;
      if (active == null) {
        terminatedEarly = true;
        earlyError ??= error;
        return;
      }
      if (!active._closed) {
        active._closeInternal(error: error);
        onUnexpectedExit?.call();
      }
    }

    receivePort.listen((message) {
      if (!readyCompleter.isCompleted && message is SendPort) {
        readyCompleter.complete(message);
        return;
      }
      if (worker != null && message is List && message.length == 3) {
        final id = message[0] as int;
        final ok = message[1] as bool;
        final payload = message[2];
        final completer = worker._pending.remove(id);
        if (completer != null && !completer.isCompleted) {
          if (ok) {
            completer.complete(payload);
          } else {
            completer.completeError(
              payload is Object ? payload : StateError('Worker request failed'),
            );
          }
        }
      }
    });
    exitPort.listen((_) => handleTermination());
    errorPort.listen(handleTermination);

    Isolate? isolate;
    try {
      isolate = await Isolate.spawn<SendPort>(
        _danbooruVectorWorkerMain,
        receivePort.sendPort,
        onExit: exitPort.sendPort,
        onError: errorPort.sendPort,
        debugName: 'DanbooruVectorWorker',
      );
      final sendPort = await readyCompleter.future;
      if (terminatedEarly) {
        throw earlyError ??
            StateError('DanbooruVectorWorker exited during startup');
      }
      worker = _DanbooruVectorWorker._(
        isolate,
        sendPort,
        receivePort,
        exitPort,
        errorPort,
      );
      return worker;
    } catch (_) {
      receivePort.close();
      exitPort.close();
      errorPort.close();
      isolate?.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  Future<Object?> _send(Map<String, Object?> request) {
    if (_closed) {
      return Future<Object?>.error(
        StateError('DanbooruVectorWorker is closed'),
      );
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _sendPort.send(<Object?>[id, request]);
    return completer.future;
  }

  Future<DanbooruVectorIndexInfo> loadFromFile(String path) async {
    final res = await _send(<String, Object?>{'op': 'loadFile', 'path': path});
    return res as DanbooruVectorIndexInfo;
  }

  Future<DanbooruVectorIndexInfo> loadFromBytes(Uint8List bytes) async {
    final res = await _send(<String, Object?>{
      'op': 'loadBytes',
      'bytes': TransferableTypedData.fromList([bytes]),
    });
    return res as DanbooruVectorIndexInfo;
  }

  Future<DanbooruVectorIndexInfo> installFromFile({
    required String sourcePath,
    required String targetPath,
  }) async {
    final res = await _send(<String, Object?>{
      'op': 'installFile',
      'sourcePath': sourcePath,
      'targetPath': targetPath,
    });
    return res as DanbooruVectorIndexInfo;
  }

  Future<List<List<_WorkerScanHit>>> scan({
    required List<Float32List> queryVecs,
    required int catBitmask,
    required List<int>? extraCatCodes,
    required int topK,
  }) async {
    final res = await _send(<String, Object?>{
      'op': 'scan',
      'queryVecs': queryVecs,
      'catBitmask': catBitmask,
      'extraCatCodes': extraCatCodes,
      'topK': topK,
    });
    return (res as List<Object?>)
        .map((seg) => (seg as List<Object?>).cast<_WorkerScanHit>())
        .toList(growable: false);
  }

  Future<void> shutdown() async {
    if (_closed) return;
    try {
      _sendPort.send(const <Object?>[
        -1,
        <String, Object?>{'op': 'shutdown'},
      ]);
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'DanbooruVectorWorker',
        operation: 'send shutdown',
        error: e,
        stackTrace: st,
      );
    }
    _closeInternal(error: StateError('DanbooruVectorWorker shut down'));
    _isolate.kill(priority: Isolate.immediate);
  }

  void _closeInternal({required Object error}) {
    if (_closed) return;
    _closed = true;
    _receivePort.close();
    _exitPort.close();
    _errorPort.close();
    final pending = List<Completer<Object?>>.of(_pending.values);
    _pending.clear();
    for (final c in pending) {
      if (!c.isCompleted) {
        c.completeError(error);
      }
    }
  }
}

void _danbooruVectorWorkerMain(SendPort mainSendPort) {
  final workerReceivePort = ReceivePort();
  mainSendPort.send(workerReceivePort.sendPort);

  _LoadedDanbooruIndex? loaded;

  workerReceivePort.listen((message) {
    if (message is! List || message.length != 2) return;
    final id = message[0] as int;
    final req = message[1] as Map<Object?, Object?>;
    final op = req['op'] as String?;

    if (op == 'shutdown') {
      loaded = null;
      workerReceivePort.close();
      return;
    }

    try {
      switch (op) {
        case 'loadFile':
          final path = req['path'] as String;
          final raw = File(path).readAsBytesSync();
          loaded = NhvecCodec._decode(raw, fileSizeBytes: raw.length);
          mainSendPort.send(<Object?>[id, true, loaded!.info]);
        case 'loadBytes':
          final ttd = req['bytes'] as TransferableTypedData;
          final raw = ttd.materialize().asUint8List();
          loaded = NhvecCodec._decode(raw, fileSizeBytes: raw.length);
          mainSendPort.send(<Object?>[id, true, loaded!.info]);
        case 'installFile':
          final sourcePath = req['sourcePath'] as String;
          final targetPath = req['targetPath'] as String;
          final raw = File(sourcePath).readAsBytesSync();
          final plain = NhvecCodec.maybeGunzip(raw);
          final decoded = NhvecCodec._decode(
            plain,
            fileSizeBytes: plain.length,
          );
          final targetDir = Directory(p.dirname(targetPath));
          if (!targetDir.existsSync()) {
            targetDir.createSync(recursive: true);
          }
          final tmpPath =
              '$targetPath.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp';
          final tmpFile = File(tmpPath);
          try {
            tmpFile.writeAsBytesSync(plain, flush: true);
            tmpFile.renameSync(targetPath);
          } catch (_) {
            try {
              if (tmpFile.existsSync()) tmpFile.deleteSync();
            } catch (cleanupError, cleanupStack) {
              DiagnosticLogger.logError(
                scope: 'DanbooruVectorWorker',
                operation: 'cleanup temp index file',
                error: cleanupError,
                stackTrace: cleanupStack,
              );
            }
            rethrow;
          }
          loaded = decoded;
          mainSendPort.send(<Object?>[id, true, decoded.info]);
        case 'scan':
          final index = loaded;
          if (index == null) {
            throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
          }
          final queryVecs = (req['queryVecs'] as List<Object?>)
              .cast<Float32List>();
          final catBitmask = req['catBitmask'] as int;
          final extraRaw = req['extraCatCodes'] as List<Object?>?;
          final extraSet = extraRaw == null
              ? null
              : <int>{for (final v in extraRaw) v as int};
          final topK = req['topK'] as int;

          final results = <List<_WorkerScanHit>>[];
          for (final qVec in queryVecs) {
            final top = DanbooruVectorIndexService._scanIndexTopK(
              index,
              qVec,
              catBitmask: catBitmask,
              extraCatCodes: extraSet,
              topK: topK,
            );
            results.add([
              for (final c in top)
                _WorkerScanHit(
                  index: c.index,
                  rawSim: c.rawSim,
                  finalScore: c.finalScore,
                  tag: index.tags[c.index],
                  zhName: index.zhNames[c.index],
                  category: index.categories[c.index],
                  count: index.counts[c.index],
                ),
            ]);
          }
          mainSendPort.send(<Object?>[id, true, results]);
        default:
          mainSendPort.send(<Object?>[
            id,
            false,
            ArgumentError('Unknown op: $op'),
          ]);
      }
    } catch (e) {
      mainSendPort.send(<Object?>[id, false, e]);
    }
  });
}
