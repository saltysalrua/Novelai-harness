import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart'
    show PromptLibrarySearchHit, PromptTagTranslator;
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';

export 'package:novelai_harness/data/models/prompt_library_vector_models.dart'
    show PromptLibrarySearchHit, PromptTagTranslator;

part 'prompt_library_search/search_lexicon.dart';
part 'prompt_library_search/search_query_parser.dart';
part 'prompt_library_search/search_index_cache.dart';
part 'prompt_library_search/search_scoring.dart';

/// 新增词库条目时检测到的疑似重复候选
class PromptLibraryDuplicateCandidate {
  final PromptComboEntry entry;
  final double similarity;
  final List<String> sharedTags;
  final String reason;

  const PromptLibraryDuplicateCandidate({
    required this.entry,
    required this.similarity,
    this.sharedTags = const [],
    required this.reason,
  });
}

/// 词库多维检索与查重引擎 (纯 Dart、无状态、支持词元拆分 + 同义/跨语言词族 + 离线词典桥接)
class PromptLibrarySearchService {
  PromptLibrarySearchService._();

  /// 清空条目索引缓存 (供测试隔离使用)
  @visibleForTesting
  static void clearIndexCache() => _clearSearchIndexCache();

  @visibleForTesting
  static int get debugBaseIndexBuildCount => _debugBaseIndexBuildCount;

  @visibleForTesting
  static int get debugTranslationBuildCount => _debugTranslationBuildCount;

  @visibleForTesting
  static int get debugCachedEntryCount => _entryIndexCache.length;

  /// 标准化检索文本：小写、下划线/连字符统一为空格、压缩空白
  static String normalizeText(String raw) {
    if (raw.isEmpty) return '';
    return raw
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .replaceAll('\u3000', ' ')
        .replaceAll(_whitespaceRegex, ' ')
        .trim();
  }

  /// 清理单个提示词标签的权重与括号包装
  static String normalizePromptTag(String rawTag) {
    var s = rawTag.trim();
    if (s.isEmpty) return '';
    // 清理 NAI 权重语法 (如 1.2::fox ears::) 与常见括号包裹
    s = s.replaceAll('::', ' ');
    s = s.replaceAll(_standaloneNumberRegex, ' ');
    while (s.isNotEmpty) {
      final trimmed = s.trim();
      if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
          (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
        s = trimmed.substring(1, trimmed.length - 1);
      } else {
        s = trimmed;
        break;
      }
    }
    s = s.replaceAll(_weightWrapRegex, '');
    s = s.replaceAll(_edgeCurlySquareBracketsRegex, '');
    return normalizeText(s);
  }

  /// 从整段提示词中拆出标准化标签列表 (去重保序)
  static List<String> extractPromptTags(String prompt) {
    if (prompt.trim().isEmpty) return const [];
    final out = <String>[];
    final seen = <String>{};
    for (final part in prompt.split(_tagSplitRegex)) {
      final tag = normalizePromptTag(part);
      if (tag.isNotEmpty && seen.add(tag)) {
        out.add(tag);
      }
    }
    return out;
  }

  /// 提取条目的全部提示词标签 (涵盖 prompt / prefix / suffix / characterPrompts / tags)
  static List<String> extractEntryTags(PromptComboEntry entry) {
    final out = <String>[];
    final seen = <String>{};
    void collect(String text) {
      for (final tag in extractPromptTags(text)) {
        if (seen.add(tag)) out.add(tag);
      }
    }

    collect(entry.prompt);
    collect(entry.prefixPrompt);
    collect(entry.suffixPrompt);
    for (final ch in entry.characterPrompts) {
      collect(ch.prompt);
    }
    for (final t in entry.tags) {
      final norm = normalizePromptTag(t);
      if (norm.isNotEmpty && seen.add(norm)) out.add(norm);
    }
    return out;
  }

  /// 多维检索词库条目，按相关性降序返回命中列表
  static List<PromptLibrarySearchHit> searchEntries(
    List<PromptComboEntry> entries, {
    String query = '',
    String category = '',
    String series = '',
    PromptTagTranslator? translateTag,
  }) {
    final trimmedCategory = category.trim();
    final trimmedSeries = series.trim().toLowerCase();
    var pool = trimmedCategory.isEmpty
        ? entries
        : entries
              .where((e) => e.category.trim() == trimmedCategory)
              .toList(growable: false);
    if (trimmedSeries.isNotEmpty) {
      pool = pool
          .where((e) => e.series.trim().toLowerCase() == trimmedSeries)
          .toList(growable: false);
    }

    final normalizedQuery = normalizeText(query);
    if (normalizedQuery.isEmpty) {
      return [
        for (var i = 0; i < pool.length; i++)
          PromptLibrarySearchHit(
            entry: pool[i],
            score: (pool.length - i).toDouble(),
          ),
      ];
    }

    final useDefaultTranslator = translateTag == null;
    final translator =
        translateTag ?? TagDictionaryService.instance.translationOf;
    final parsed = _parseSearchQuery(normalizedQuery, translator);
    _pruneSearchIndexCacheIfNeeded(entries);
    final hits = <(PromptLibrarySearchHit hit, int order)>[];

    for (var i = 0; i < pool.length; i++) {
      final entry = pool[i];
      final cached = _getOrBuildCachedIndex(entry);
      final scored = _scoreSearchEntry(
        entry,
        cached,
        parsed,
        translator,
        useDefaultTranslator: useDefaultTranslator,
      );
      if (scored != null) {
        hits.add((scored, i));
      }
    }

    hits.sort((a, b) {
      final scoreCmp = b.$1.score.compareTo(a.$1.score);
      if (scoreCmp != 0) return scoreCmp;
      if (a.$1.entry.isFavorite != b.$1.entry.isFavorite) {
        return a.$1.entry.isFavorite ? -1 : 1;
      }
      return a.$2.compareTo(b.$2);
    });

    return hits.map((e) => e.$1).toList(growable: false);
  }

  /// 标准分类排序权重（未收录的自定义分类排在标准分类之后）
  static int categorySortRank(String category) {
    final trimmed = category.trim();
    final idx = PromptComboCategories.defaults.indexOf(trimmed);
    return idx >= 0 ? idx : PromptComboCategories.defaults.length;
  }

  /// 按指定排序模式对词库条目进行稳定排序，返回新列表
  static List<PromptComboEntry> sortEntries(
    List<PromptComboEntry> entries,
    PromptLibrarySortMode mode,
  ) {
    if (entries.length <= 1) return List<PromptComboEntry>.of(entries);
    final sorted = List<PromptComboEntry>.of(entries);

    int compareNewest(PromptComboEntry a, PromptComboEntry b) {
      final c = b.createdAt.compareTo(a.createdAt);
      if (c != 0) return c;
      final u = b.updatedAt.compareTo(a.updatedAt);
      if (u != 0) return u;
      return a.title.trim().toLowerCase().compareTo(
        b.title.trim().toLowerCase(),
      );
    }

    sorted.sort((a, b) {
      return switch (mode) {
        PromptLibrarySortMode.newest => compareNewest(a, b),
        PromptLibrarySortMode.oldest => () {
          final c = a.createdAt.compareTo(b.createdAt);
          if (c != 0) return c;
          final u = a.updatedAt.compareTo(b.updatedAt);
          if (u != 0) return u;
          return a.title.trim().toLowerCase().compareTo(
            b.title.trim().toLowerCase(),
          );
        }(),
        PromptLibrarySortMode.recentlyUpdated => () {
          final u = b.updatedAt.compareTo(a.updatedAt);
          if (u != 0) return u;
          return compareNewest(a, b);
        }(),
        PromptLibrarySortMode.favoriteFirst => () {
          if (a.isFavorite != b.isFavorite) {
            return a.isFavorite ? -1 : 1;
          }
          return compareNewest(a, b);
        }(),
        PromptLibrarySortMode.titleAsc => () {
          final t = a.title.trim().toLowerCase().compareTo(
            b.title.trim().toLowerCase(),
          );
          return t != 0 ? t : compareNewest(a, b);
        }(),
        PromptLibrarySortMode.titleDesc => () {
          final t = b.title.trim().toLowerCase().compareTo(
            a.title.trim().toLowerCase(),
          );
          return t != 0 ? t : compareNewest(a, b);
        }(),
        PromptLibrarySortMode.category => () {
          final ra = categorySortRank(a.category);
          final rb = categorySortRank(b.category);
          if (ra != rb) return ra.compareTo(rb);
          final catCmp = a.category.trim().toLowerCase().compareTo(
            b.category.trim().toLowerCase(),
          );
          if (catCmp != 0) return catCmp;
          return compareNewest(a, b);
        }(),
      };
    });
    return sorted;
  }

  /// 生成条目的精简核心提示词预览 (用于目录速览，避免全文撑爆上下文)
  static String buildBriefPromptPreview(
    PromptComboEntry entry, {
    int maxLength = 88,
  }) {
    final parts = <String>[];
    if (entry.isStyle) {
      if (entry.prefixPrompt.trim().isNotEmpty) {
        parts.add(entry.prefixPrompt.trim());
      }
      if (entry.suffixPrompt.trim().isNotEmpty) {
        parts.add(entry.suffixPrompt.trim());
      }
    }
    if (entry.prompt.trim().isNotEmpty) {
      parts.add(entry.prompt.trim());
    }
    if (parts.isEmpty && entry.characterPrompts.isNotEmpty) {
      for (final ch in entry.characterPrompts) {
        final label = ch.name.trim().isNotEmpty ? '${ch.name.trim()}: ' : '';
        if (ch.prompt.trim().isNotEmpty) {
          parts.add('$label${ch.prompt.trim()}');
        }
      }
    }
    final joined = parts.join(' | ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (joined.length <= maxLength) return joined;
    return '${joined.substring(0, maxLength)}…';
  }

  /// 检测待新增条目与现有同分类条目是否存在高度相似的疑似重复项
  static List<PromptLibraryDuplicateCandidate> findPotentialDuplicates({
    required String title,
    required String category,
    String prompt = '',
    String prefixPrompt = '',
    String suffixPrompt = '',
    List<PromptInboxCharacter> characterPrompts = const [],
    required List<PromptComboEntry> existingEntries,
  }) {
    final targetCat = category.trim().toLowerCase();
    final sameCategory = existingEntries
        .where((e) => e.category.trim().toLowerCase() == targetCat)
        .toList(growable: false);
    if (sameCategory.isEmpty) return const [];

    final incomingAllTags = <String>{
      ...extractPromptTags(prompt),
      ...extractPromptTags(prefixPrompt),
      ...extractPromptTags(suffixPrompt),
      for (final c in characterPrompts) ...extractPromptTags(c.prompt),
    };
    final incomingDistinctive = incomingAllTags
        .where((t) => !_duplicateNoiseTags.contains(t) && t.length >= 2)
        .toSet();
    final incomingNormPrompt = normalizeText(
      [
        prompt,
        prefixPrompt,
        suffixPrompt,
        for (final c in characterPrompts) c.prompt,
      ].where((s) => s.trim().isNotEmpty).join(', '),
    );
    final incomingCoreTitle = _normalizeCoreTitle(title);

    final candidates = <PromptLibraryDuplicateCandidate>[];
    for (final existing in sameCategory) {
      final candidate = _evaluateDuplicateCandidate(
        existing: existing,
        incomingAllTags: incomingAllTags,
        incomingDistinctive: incomingDistinctive,
        incomingNormPrompt: incomingNormPrompt,
        incomingCoreTitle: incomingCoreTitle,
      );
      if (candidate != null) {
        candidates.add(candidate);
      }
    }

    candidates.sort((a, b) => b.similarity.compareTo(a.similarity));
    return candidates.take(3).toList(growable: false);
  }
}
