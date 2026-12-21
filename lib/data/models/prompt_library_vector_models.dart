import 'package:novelai_harness/data/models/prompt_library_models.dart';

/// 词库标签释义查找器签名 (默认接入离线 Danbooru 词典内存 O(1) 反查表)
typedef PromptTagTranslator = String? Function(String tag);

/// 单条词库检索命中结果
class PromptLibrarySearchHit {
  final PromptComboEntry entry;
  final double score;

  /// 命中的代表性关键词/标签 (用于向 Agent 展示为何命中该条目)
  final List<String> matchedTerms;

  const PromptLibrarySearchHit({
    required this.entry,
    required this.score,
    this.matchedTerms = const [],
  });
}

/// 单个模型的轻量向量摘要（不读取 vec_int8 二进制列，用于云同步增量 diff 短路）
typedef VectorModelSummary = ({
  String modelKey,
  int count,
  int latestUpdatedAtMs,
  String summaryDigest,
});

/// 个人词库向量索引同步状态快照
class PromptLibraryVectorStats {
  final int totalEntries;
  final int indexedEntries;
  final int pendingEntries;
  final String modelKey;

  const PromptLibraryVectorStats({
    required this.totalEntries,
    required this.indexedEntries,
    required this.pendingEntries,
    required this.modelKey,
  });
}

/// 个人词库向量增量同步结果
class PromptLibraryVectorSyncResult {
  final int totalEntries;
  final int indexedEntries;
  final int updatedCount;
  final int removedCount;

  const PromptLibraryVectorSyncResult({
    required this.totalEntries,
    required this.indexedEntries,
    required this.updatedCount,
    required this.removedCount,
  });
}

/// 混合检索结果（附带所用召回阶段元数据）
class PromptLibraryHybridSearchResult {
  final List<PromptLibrarySearchHit> hits;
  final bool usedVector;
  final bool usedRerank;

  const PromptLibraryHybridSearchResult({
    required this.hits,
    required this.usedVector,
    required this.usedRerank,
  });
}
