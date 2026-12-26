import 'dart:math' as math;
import 'dart:typed_data';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_search_models.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_vector/nhvec_codec.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';

/// 本地 Danbooru 向量语义检索编排器（分段 Embedding、多路 RRF 融合与可选 Rerank 精排）
class DanbooruVectorSearchEngine {
  const DanbooruVectorSearchEngine({
    required this.embeddingService,
    required this.rerankService,
  });

  final EmbeddingService embeddingService;
  final RerankService rerankService;

  Future<List<DanbooruSearchResult>> execute({
    required String query,
    required SemanticSearchConfig config,
    required DanbooruVectorIndexInfo info,
    required Future<List<List<DanbooruWorkerScanHit>>> Function({
      required List<Float32List> queryVecs,
      required int catBitmask,
      required List<int>? extraCatCodes,
      required int topK,
    })
    scanWorker,
    int limit = 20,
    List<DanbooruTagCategory>? categories,
    bool useSegmentation = false,
    bool allowRerank = true,
  }) async {
    final filter = _buildCategoryFilter(categories);
    final segments = _splitQuerySegments(
      query,
      useSegmentation: useSegmentation,
    );
    final willRerank = allowRerank && config.isRerankReady;
    // Binary 量化过采样更多候选给 Rerank，Int8/Int4 适度过采样
    final oversampleCap = willRerank
        ? math.max(
            config.rerankTopK.clamp(10, 80),
            info.quantization == VectorQuantizationType.binary ? 60 : 30,
          )
        : math.max(limit, 20);

    final queryVecs = await _embedAndValidateQueries(
      segments: segments,
      config: config,
      info: info,
    );

    final perSegRanked = await scanWorker(
      queryVecs: queryVecs,
      catBitmask: filter.bitmask,
      extraCatCodes: filter.extraCodes,
      topK: oversampleCap,
    );

    final candidates = _fuseSegmentHits(perSegRanked, oversampleCap);
    if (candidates.isEmpty) return const [];

    if (willRerank && candidates.length >= 2) {
      final reranked = await _maybeRerankHits(
        query: query,
        candidates: candidates,
        config: config,
        limit: limit,
      );
      if (reranked != null) return reranked;
    }

    return [
      for (final c in candidates.take(limit))
        _hitToSearchResult(c, c.finalScore),
    ];
  }

  ({int bitmask, List<int>? extraCodes}) _buildCategoryFilter(
    List<DanbooruTagCategory>? categories,
  ) {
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
    return (bitmask: catBitmask, extraCodes: extraCatCodes);
  }

  Future<List<Float32List>> _embedAndValidateQueries({
    required List<String> segments,
    required SemanticSearchConfig config,
    required DanbooruVectorIndexInfo info,
  }) async {
    final queryVecs = await embeddingService.embedQueries(
      segments,
      config: config,
    );
    if (queryVecs.length != segments.length) {
      throw SemanticSearchException(
        'Embedding 返回条数不匹配：期望 ${segments.length}，实际 ${queryVecs.length}',
      );
    }
    for (final qVec in queryVecs) {
      if (qVec.length != info.dimensions) {
        throw SemanticSearchException(
          '向量维度不匹配：本地底包为 ${info.dimensions} 维'
          '${info.model.isNotEmpty ? ' (${info.model})' : ''}，'
          '当前 Embedding 输出 ${qVec.length} 维',
        );
      }
    }
    return queryVecs;
  }

  List<DanbooruWorkerScanHit> _fuseSegmentHits(
    List<List<DanbooruWorkerScanHit>> perSegRanked,
    int oversampleCap,
  ) {
    if (perSegRanked.length == 1) {
      return perSegRanked.first;
    }
    final fused = VectorQuantizer.rrfFuse<DanbooruWorkerScanHit>(
      perSegRanked,
      (c) => c.index.toString(),
      k: 40,
    );
    return [
      for (final item in fused.take(oversampleCap))
        DanbooruWorkerScanHit(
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

  Future<List<DanbooruSearchResult>?> _maybeRerankHits({
    required String query,
    required List<DanbooruWorkerScanHit> candidates,
    required SemanticSearchConfig config,
    required int limit,
  }) async {
    final rerankCap = math.min(
      candidates.length,
      config.rerankTopK.clamp(5, 80),
    );
    final head = candidates.take(rerankCap).toList(growable: false);
    final docs = [
      for (final c in head) _formatTagDocForRerank(c.tag, c.zhName, c.category),
    ];
    try {
      final ranked = await rerankService.rerank(
        query: query,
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
    return null;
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
    DanbooruWorkerScanHit hit,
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
}
