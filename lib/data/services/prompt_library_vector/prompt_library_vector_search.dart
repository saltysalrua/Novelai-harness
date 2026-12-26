import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/prompt_library_search.dart';
import 'package:novelai_harness/data/services/prompt_library_vector/prompt_library_vector_worker_client.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_sqlite_store.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';

/// 三段式混合检索引擎：本地词法 + 本地 Int8 向量 → RRF 融合 → 可选在线 Rerank 精排
class PromptLibraryVectorSearchEngine {
  const PromptLibraryVectorSearchEngine({
    required this.embeddingService,
    required this.rerankService,
    required this.useWorker,
    required this.resolveDbPath,
    required this.ensureWorker,
    required this.loadModelVectors,
    required this.resolveSemanticDoc,
  });

  /// 向量召回最低余弦相似度门槛（过滤完全不相关的弱尾部噪声）
  static const double minVectorSimilarity = 0.22;

  final EmbeddingService embeddingService;
  final RerankService rerankService;
  final bool Function() useWorker;
  final Future<String> Function() resolveDbPath;
  final Future<PromptLibraryVectorWorker> Function() ensureWorker;
  final Future<Map<String, StoredInt8Vector>> Function(String modelKey)
  loadModelVectors;
  final ({String doc, String hash}) Function(
    PromptComboEntry entry, {
    PromptTagTranslator? translateTag,
  })
  resolveSemanticDoc;

  Future<PromptLibraryHybridSearchResult> searchHybrid(
    List<PromptComboEntry> entries, {
    required String query,
    required SemanticSearchConfig config,
    String category = '',
    String series = '',
    bool allowRerank = true,
    int maxVectorCandidates = 30,
    PromptTagTranslator? translateTag,
  }) async {
    final q = query.trim();
    // 1. 通道一：现有本地词法/同义词检索（零网络耗时）
    final lexicalHits = PromptLibrarySearchService.searchEntries(
      entries,
      query: q,
      category: category,
      series: series,
      translateTag: translateTag,
    );

    if (q.isEmpty) {
      return PromptLibraryHybridSearchResult(
        hits: lexicalHits,
        usedVector: false,
        usedRerank: false,
      );
    }

    final filteredPool = _filterPool(
      entries,
      category: category,
      series: series,
    );
    if (filteredPool.isEmpty) {
      return const PromptLibraryHybridSearchResult(
        hits: [],
        usedVector: false,
        usedRerank: false,
      );
    }

    // 2. 通道二：本地 Int8 向量余弦召回
    final vectorRecall = await _recallVectorHits(
      query: q,
      config: config,
      filteredPool: filteredPool,
      maxVectorCandidates: maxVectorCandidates,
    );

    // 3. RRF 倒数排名融合
    var merged = _fuseLexicalAndVector(lexicalHits, vectorRecall.hits);

    // 4. 通道三：可选在线 Cross-Encoder Rerank 精排
    var usedRerank = false;
    if (allowRerank && config.isRerankReady && merged.length >= 2) {
      final reranked = await _rerankMergedHits(
        query: q,
        config: config,
        merged: merged,
        translateTag: translateTag,
      );
      if (reranked != null) {
        merged = reranked;
        usedRerank = true;
      }
    }

    return PromptLibraryHybridSearchResult(
      hits: merged,
      usedVector: vectorRecall.usedVector,
      usedRerank: usedRerank,
    );
  }

  List<PromptComboEntry> _filterPool(
    List<PromptComboEntry> entries, {
    required String category,
    required String series,
  }) {
    final catNorm = category.trim();
    final seriesNorm = series.trim().toLowerCase();
    return <PromptComboEntry>[
      for (final e in entries)
        if ((catNorm.isEmpty || e.category.trim() == catNorm) &&
            (seriesNorm.isEmpty || e.series.trim().toLowerCase() == seriesNorm))
          e,
    ];
  }

  Future<({List<PromptLibrarySearchHit> hits, bool usedVector})>
  _recallVectorHits({
    required String query,
    required SemanticSearchConfig config,
    required List<PromptComboEntry> filteredPool,
    required int maxVectorCandidates,
  }) async {
    if (!config.isEmbeddingReady) {
      return const (hits: <PromptLibrarySearchHit>[], usedVector: false);
    }
    try {
      if (useWorker()) {
        return await _recallVectorHitsViaWorker(
          query: query,
          config: config,
          filteredPool: filteredPool,
          maxVectorCandidates: maxVectorCandidates,
        );
      }
      return await _recallVectorHitsLocally(
        query: query,
        config: config,
        filteredPool: filteredPool,
        maxVectorCandidates: maxVectorCandidates,
      );
    } catch (e, st) {
      // 向量召回失败时静默降级至本地词法
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorService',
        operation: 'hybridSearchVectorRecall',
        error: e,
        stackTrace: st,
      );
      return const (hits: <PromptLibrarySearchHit>[], usedVector: false);
    }
  }

  Future<({List<PromptLibrarySearchHit> hits, bool usedVector})>
  _recallVectorHitsViaWorker({
    required String query,
    required SemanticSearchConfig config,
    required List<PromptComboEntry> filteredPool,
    required int maxVectorCandidates,
  }) async {
    final dbPath = await resolveDbPath();
    final worker = await ensureWorker();
    final hasVectors = await worker.hasModelVectors(
      dbPath: dbPath,
      modelKey: config.embeddingModelKey,
    );
    if (!hasVectors) {
      return const (hits: <PromptLibrarySearchHit>[], usedVector: false);
    }
    final queryVec = await embeddingService.embedQuery(query, config: config);
    final scored = await worker.scoreVector(
      dbPath: dbPath,
      modelKey: config.embeddingModelKey,
      queryVec: queryVec,
      candidateIds: [for (final e in filteredPool) e.id],
      maxVectorCandidates: maxVectorCandidates,
      minSimilarity: minVectorSimilarity,
    );
    final entryById = {for (final e in filteredPool) e.id: e};
    final vectorHits = <PromptLibrarySearchHit>[];
    for (final item in scored) {
      final entry = entryById[item.id];
      if (entry == null) continue;
      final pct = (item.sim.clamp(0.0, 1.0) * 100).round();
      vectorHits.add(
        PromptLibrarySearchHit(
          entry: entry,
          score: item.sim,
          matchedTerms: ['语义 $pct%'],
        ),
      );
    }
    return (hits: vectorHits, usedVector: true);
  }

  Future<({List<PromptLibrarySearchHit> hits, bool usedVector})>
  _recallVectorHitsLocally({
    required String query,
    required SemanticSearchConfig config,
    required List<PromptComboEntry> filteredPool,
    required int maxVectorCandidates,
  }) async {
    final stored = await loadModelVectors(config.embeddingModelKey);
    if (stored.isEmpty) {
      return const (hits: <PromptLibrarySearchHit>[], usedVector: false);
    }
    final queryVec = await embeddingService.embedQuery(query, config: config);
    final scored = <({PromptComboEntry entry, double sim})>[];
    for (final entry in filteredPool) {
      final vec = stored[entry.id];
      if (vec == null || vec.dim != queryVec.length) continue;
      final sim = VectorQuantizer.dotFloat32Int8(queryVec, vec.data, vec.scale);
      if (sim >= minVectorSimilarity) {
        scored.add((entry: entry, sim: sim));
      }
    }
    scored.sort((a, b) => b.sim.compareTo(a.sim));
    final vectorHits = <PromptLibrarySearchHit>[
      for (final item in scored.take(maxVectorCandidates))
        PromptLibrarySearchHit(
          entry: item.entry,
          score: item.sim,
          matchedTerms: ['语义 ${(item.sim.clamp(0.0, 1.0) * 100).round()}%'],
        ),
    ];
    return (hits: vectorHits, usedVector: true);
  }

  List<PromptLibrarySearchHit> _fuseLexicalAndVector(
    List<PromptLibrarySearchHit> lexicalHits,
    List<PromptLibrarySearchHit> vectorHits,
  ) {
    if (vectorHits.isEmpty) return lexicalHits;
    if (lexicalHits.isEmpty) return vectorHits;

    final lexicalById = {for (final h in lexicalHits) h.entry.id: h};
    final vectorById = {for (final h in vectorHits) h.entry.id: h};
    final fused = VectorQuantizer.rrfFuse<PromptLibrarySearchHit>(
      [lexicalHits, vectorHits],
      (h) => h.entry.id,
      k: 60,
      weights: const [1.0, 1.15],
    );
    return [
      for (final item in fused)
        PromptLibrarySearchHit(
          entry: item.item.entry,
          score: item.score * 1000.0,
          matchedTerms: _mergeMatchedTerms(
            lexicalById[item.item.entry.id]?.matchedTerms,
            vectorById[item.item.entry.id]?.matchedTerms,
          ),
        ),
    ];
  }

  Future<List<PromptLibrarySearchHit>?> _rerankMergedHits({
    required String query,
    required SemanticSearchConfig config,
    required List<PromptLibrarySearchHit> merged,
    PromptTagTranslator? translateTag,
  }) async {
    final rerankCap = config.rerankTopK.clamp(5, 100);
    final head = merged.take(rerankCap).toList(growable: false);
    final tail = merged.length > rerankCap
        ? merged.sublist(rerankCap)
        : const <PromptLibrarySearchHit>[];
    try {
      final docs = [
        for (final h in head)
          resolveSemanticDoc(h.entry, translateTag: translateTag).doc,
      ];
      final ranked = await rerankService.rerank(
        query: query,
        documents: docs,
        config: config,
        topN: head.length,
      );
      if (ranked.isEmpty) return null;

      final rerankedHead = <PromptLibrarySearchHit>[];
      final seen = <int>{};
      for (final item in ranked) {
        if (!seen.add(item.index)) continue;
        final orig = head[item.index];
        final pct = (item.relevanceScore.clamp(0.0, 1.0) * 100).round();
        rerankedHead.add(
          PromptLibrarySearchHit(
            entry: orig.entry,
            score: item.relevanceScore * 1000.0,
            matchedTerms: _mergeMatchedTerms(orig.matchedTerms, ['重排 $pct%']),
          ),
        );
      }
      // 保留未被 Rerank 返回的尾部项，防止结果意外丢失
      for (var i = 0; i < head.length; i++) {
        if (seen.add(i)) rerankedHead.add(head[i]);
      }
      return [...rerankedHead, ...tail];
    } catch (e, st) {
      // Rerank 超时/限流时静默回退 RRF 融合结果
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorService',
        operation: 'hybridSearchRerank',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  static List<String> _mergeMatchedTerms(List<String>? a, List<String>? b) {
    final out = <String>[];
    final seen = <String>{};
    for (final list in [?a, ?b]) {
      for (final term in list) {
        if (seen.add(term)) out.add(term);
      }
    }
    return out;
  }
}
