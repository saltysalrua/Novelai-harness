import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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
      _customIndexPath = null;

  DanbooruVectorIndexService.forTesting({
    required this._embeddingService,
    required this._rerankService,
    http.Client? httpClient,
    String? indexPath,
    Uint8List? preloadedBytes,
  }) : _httpClient = httpClient ?? http.Client(),
       _customIndexPath = indexPath {
    if (preloadedBytes != null) {
      _loaded = NhvecCodec._decode(preloadedBytes);
      _headerCache = _loaded!.info;
    }
  }

  final EmbeddingService _embeddingService;
  final RerankService _rerankService;
  final http.Client _httpClient;
  final String? _customIndexPath;

  _LoadedDanbooruIndex? _loaded;
  DanbooruVectorIndexInfo? _headerCache;
  Future<_LoadedDanbooruIndex?>? _loadingFuture;
  Timer? _idleEvictTimer;
  int _activeInstallCount = 0;

  static const Duration _idleEvictDelay = Duration(minutes: 3);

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
      _loaded = null;
    });
  }

  /// 是否有已安装的本地底包（同步快速判断：已读过头缓存或文件存在）
  Future<bool> hasInstalledIndex() async {
    if (_loaded != null || _headerCache != null) return true;
    final path = await _resolveIndexPath();
    return File(path).existsSync();
  }

  /// 读取已安装底包头信息（优先读缓存；未安装返回 null）
  Future<DanbooruVectorIndexInfo?> getInstalledInfo() async {
    if (_headerCache != null) return _headerCache;
    if (_loaded != null) {
      _headerCache = _loaded!.info;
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
      final decoded = await compute(_installIndexFileIsolate, (
        sourcePath: sourcePath,
        targetPath: targetPath,
      ));
      _loaded = decoded;
      _headerCache = decoded.info;
      _touchIdleTimer();
      return decoded.info;
    } finally {
      _activeInstallCount--;
    }
  }

  /// 删除本地已安装的 Danbooru 向量底包并释放内存
  Future<void> deleteInstalledIndex() async {
    _idleEvictTimer?.cancel();
    _loaded = null;
    _headerCache = null;
    final path = await _resolveIndexPath();
    final file = File(path);
    if (file.existsSync()) {
      await file.delete();
    }
    await cleanupStaleTempFiles();
  }

  Future<_LoadedDanbooruIndex?> _ensureLoaded() async {
    if (_loaded != null) {
      _touchIdleTimer();
      return _loaded;
    }
    final existing = _loadingFuture;
    if (existing != null) return existing;

    final task = () async {
      final path = await _resolveIndexPath();
      if (!File(path).existsSync()) return null;
      final decoded = await compute(_decodeIndexFromFileIsolate, path);
      _loaded = decoded;
      _headerCache = decoded.info;
      _touchIdleTimer();
      return decoded;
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

    final index = await _ensureLoaded();
    if (index == null) {
      throw const SemanticSearchException('尚未安装 Danbooru 本地向量底包');
    }

    final allowedCatCodes = <int>{
      if (categories != null && categories.isNotEmpty)
        for (final c in categories) c.code
      else ...const [0, 3, 4], // 默认 General / Copyright / Character
    };

    // 长句轻量分段：仅在显式开启且包含标点分隔时拆最多 4 段
    final segments = _splitQuerySegments(q, useSegmentation: useSegmentation);
    final willRerank = allowRerank && config.isRerankReady;
    // Binary 量化过采样更多候选给 Rerank，Int8/Int4 适度过采样
    final oversampleCap = willRerank
        ? math.max(
            config.rerankTopK.clamp(10, 80),
            index.info.quantization == VectorQuantizationType.binary ? 60 : 30,
          )
        : math.max(limit, 20);

    final perSegRanked = <List<_ScanCandidate>>[];
    for (final seg in segments) {
      final qVec = await _embeddingService.embedQuery(seg, config: config);
      if (qVec.length != index.info.dimensions) {
        throw SemanticSearchException(
          '向量维度不匹配：本地底包为 ${index.info.dimensions} 维'
          '${index.info.model.isNotEmpty ? ' (${index.info.model})' : ''}，'
          '当前 Embedding 输出 ${qVec.length} 维',
        );
      }
      final segTop = _scanIndexTopK(
        index,
        qVec,
        allowedCatCodes: allowedCatCodes,
        topK: oversampleCap,
      );
      perSegRanked.add(segTop);
    }

    // 合并多分段结果
    List<_ScanCandidate> candidates;
    if (perSegRanked.length == 1) {
      candidates = perSegRanked.first;
    } else {
      final fused = VectorQuantizer.rrfFuse<_ScanCandidate>(
        perSegRanked,
        (c) => c.index.toString(),
        k: 40,
      );
      candidates = [
        for (final item in fused.take(oversampleCap))
          _ScanCandidate(item.item.index, item.item.rawSim, item.score * 40.0),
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
          _formatTagDocForRerank(
            index.tags[c.index],
            index.zhNames[c.index],
            index.categories[c.index],
          ),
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
              _toSearchResult(
                index,
                head[item.index].index,
                item.relevanceScore,
              ),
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
        _toSearchResult(index, c.index, c.finalScore),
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

  static DanbooruSearchResult _toSearchResult(
    _LoadedDanbooruIndex index,
    int rowIdx,
    double score,
  ) {
    return DanbooruSearchResult(
      tag: index.tags[rowIdx],
      cnName: index.zhNames[rowIdx],
      category: DanbooruTagCategory.fromCode('${index.categories[rowIdx]}'),
      count: index.counts[rowIdx],
      score: score,
    );
  }

  /// 高速本地向量扫描 + 最小堆 Top-K（支持 Int8 / Int4 / Binary 三格式）
  static List<_ScanCandidate> _scanIndexTopK(
    _LoadedDanbooruIndex index,
    Float32List queryVec, {
    required Set<int> allowedCatCodes,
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
    final counts = index.counts;

    final queryBinary = quant == VectorQuantizationType.binary
        ? VectorQuantizer.quantizeBinary(queryVec)
        : null;

    // 维护容量为 topK 的小顶堆
    final heap = <_ScanCandidate>[];
    for (var i = 0; i < n; i++) {
      if (!allowedCatCodes.contains(cats[i])) continue;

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

      // 轻微热度加权（log 压缩），避免生僻低频词盖过常见标准标签
      final popBoost = counts[i] > 0 ? math.log(counts[i] + 1) * 0.008 : 0.0;
      final score = rawSim + popBoost;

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
    _loaded = null;
    _headerCache = null;
    _httpClient.close();
  }
}
