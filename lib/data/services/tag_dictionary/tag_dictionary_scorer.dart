import 'dart:math' as math;

import 'package:novelai_harness/data/models/nai_special_tags.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_models.dart';
import 'package:novelai_harness/data/services/top_k_min_heap.dart';

double _scoreZhMatch(String zhLower, String rawQ) {
  if (zhLower.isEmpty || !zhLower.contains(rawQ)) return 0.0;
  if (zhLower == rawQ) return 1500.0;
  if (zhLower.startsWith(rawQ)) return 1000.0;
  for (final sep in const [',', '，', '、', ';', '；', '|']) {
    if (zhLower.contains('$sep$rawQ')) return 900.0;
  }
  return 420.0;
}

(String, double)? _matchAlias(
  List<String> aliases,
  String rawQ,
  String qUnderscore,
  String qSpace,
) {
  if (aliases.isEmpty) return null;
  String? bestAlias;
  var bestScore = 0.0;
  for (final a in aliases) {
    final aLower = a.toLowerCase();
    final aSpaced = aLower.contains('_') ? aLower.replaceAll('_', ' ') : aLower;
    var score = 0.0;
    if (aLower == rawQ || aLower == qUnderscore || aSpaced == qSpace) {
      score = 1200.0;
    } else if (aLower.startsWith(rawQ) ||
        aLower.startsWith(qUnderscore) ||
        aSpaced.startsWith(qSpace)) {
      score = 750.0;
    } else if (aLower.contains(rawQ) ||
        aLower.contains(qUnderscore) ||
        aSpaced.contains(qSpace)) {
      score = 340.0;
    }
    if (score > bestScore) {
      bestScore = score;
      bestAlias = a;
    }
  }
  return bestAlias == null ? null : (bestAlias, bestScore);
}

bool _matchesAllTokens(TagDictEntry e, List<String> tokens) {
  for (final token in tokens) {
    if (e.tagSpaced.contains(token) ||
        e.tagLower.contains(token) ||
        e.zhLower.contains(token) ||
        _aliasContains(e.aliases, token)) {
      continue;
    }
    return false;
  }
  return true;
}

bool _aliasContains(List<String> aliases, String token) {
  if (aliases.isEmpty) return false;
  final tokenUnder = token.contains(' ') ? token.replaceAll(' ', '_') : token;
  for (final a in aliases) {
    final aLower = a.toLowerCase();
    if (aLower.contains(token) || aLower.contains(tokenUnder)) {
      return true;
    }
    if (aLower.contains('_') && aLower.replaceAll('_', ' ').contains(token)) {
      return true;
    }
  }
  return false;
}

({double score, String? matchedAlias}) _scoreDictEntry(
  TagDictEntry e,
  String rawQ,
  String qUnderscore,
  String qSpace,
  List<String> queryTokens,
  bool isCjk, {
  required bool isSpecial,
}) {
  final tagUnder = e.tagLower;
  final tagSpace = e.tagSpaced;
  final zh = e.zhLower;

  if (isCjk) {
    final zhScore = _scoreZhMatch(zh, rawQ);
    if (zhScore > 0) return (score: zhScore, matchedAlias: null);
    final aliasHit = _matchAlias(e.aliases, rawQ, qUnderscore, qSpace);
    if (aliasHit != null) {
      return (score: aliasHit.$2, matchedAlias: aliasHit.$1);
    }
    if (queryTokens.length >= 2 && _matchesAllTokens(e, queryTokens)) {
      return const (score: 480.0, matchedAlias: null);
    }
    return const (score: 0.0, matchedAlias: null);
  }

  if (tagUnder == qUnderscore || tagSpace == qSpace) {
    return const (score: 1500.0, matchedAlias: null);
  }
  if (tagUnder.startsWith(qUnderscore) || tagSpace.startsWith(qSpace)) {
    return const (score: 1000.0, matchedAlias: null);
  }
  if (tagUnder.contains(qUnderscore) || tagSpace.contains(qSpace)) {
    return const (score: 400.0, matchedAlias: null);
  }
  if (isSpecial) {
    final aliasHit = _matchAlias(e.aliases, rawQ, qUnderscore, qSpace);
    final zhHit = zh.contains(rawQ) ? 300.0 : 0.0;
    if (aliasHit != null && aliasHit.$2 >= zhHit) {
      return (score: aliasHit.$2, matchedAlias: aliasHit.$1);
    }
    if (zhHit > 0) return (score: zhHit, matchedAlias: null);
    if (queryTokens.length >= 2 && _matchesAllTokens(e, queryTokens)) {
      return const (score: 320.0, matchedAlias: null);
    }
    return const (score: 0.0, matchedAlias: null);
  }
  final aliasHit = _matchAlias(e.aliases, rawQ, qUnderscore, qSpace);
  if (aliasHit != null) {
    return (score: aliasHit.$2, matchedAlias: aliasHit.$1);
  }
  if (zh.contains(rawQ) || zh.contains(qSpace)) {
    return const (score: 300.0, matchedAlias: null);
  }
  if (queryTokens.length >= 2 && _matchesAllTokens(e, queryTokens)) {
    return const (score: 320.0, matchedAlias: null);
  }
  return const (score: 0.0, matchedAlias: null);
}

TagSuggestion _toSuggestion(
  TagDictEntry e, {
  required String? matchedAlias,
  required double score,
}) => TagSuggestion(
  tag: e.tagSpaced,
  category: e.category,
  postCount: e.count,
  translation: e.zh,
  aliases: e.aliases,
  matchedAlias: matchedAlias,
  score: score,
  customCategoryLabel: e.specialLabel,
);

List<TagSuggestion> scanTagDictEntries(
  List<TagDictEntry> entries,
  String rawQ, {
  DanbooruTagCategory? category,
  int limit = 10,
}) {
  if (limit <= 0) return const [];

  final qUnderscore = rawQ.replaceAll(' ', '_');
  final qSpace = rawQ.replaceAll('_', ' ');
  final queryTokens = qSpace
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  final isCjk = rawQ.runes.any((r) => r >= 0x4E00 && r <= 0x9FFF);

  final specialMatches = <TagSuggestion>[];
  final specialTagSet = <String>{};
  for (final e in naiSpecialTagEntries) {
    if (category != null && e.category != category) continue;
    final hit = _scoreDictEntry(
      e,
      rawQ,
      qUnderscore,
      qSpace,
      queryTokens,
      isCjk,
      isSpecial: true,
    );
    if (hit.score > 0) {
      final totalScore = hit.score + e.popularityBoost + kNaiSpecialBoost;
      specialTagSet.add(e.tagSpaced);
      specialMatches.add(
        _toSuggestion(e, matchedAlias: hit.matchedAlias, score: totalScore),
      );
    }
  }

  final heap = TopKMinHeap<ScoredTagMatch>(
    capacity: limit,
    scoreOf: (m) => m.score,
  );
  final specialDanbooruMerges = <TagSuggestion>[];
  for (final e in entries) {
    if (category != null && e.category != category) continue;
    final hit = _scoreDictEntry(
      e,
      rawQ,
      qUnderscore,
      qSpace,
      queryTokens,
      isCjk,
      isSpecial: false,
    );
    if (hit.score <= 0) continue;

    final totalScore = hit.score + e.popularityBoost;
    if (specialTagSet.isNotEmpty && specialTagSet.contains(e.tagSpaced)) {
      specialDanbooruMerges.add(
        _toSuggestion(e, matchedAlias: hit.matchedAlias, score: totalScore),
      );
      continue;
    }

    if (heap.accepts(totalScore)) {
      heap.add(ScoredTagMatch(e, hit.matchedAlias, totalScore));
    }
  }

  final results = <TagSuggestion>[
    ...specialMatches,
    ...specialDanbooruMerges,
    for (final m in heap.items)
      _toSuggestion(m.entry, matchedAlias: m.matchedAlias, score: m.score),
  ];

  final deduped = dedupeTagSuggestions(results)
    ..sort((a, b) => b.score.compareTo(a.score));
  return deduped.take(limit).toList();
}

List<TagSuggestion> yearTagMatches(
  String rawQ,
  int limit, {
  DanbooruTagCategory? category,
}) {
  if (category != null && category != DanbooruTagCategory.meta) {
    return const [];
  }
  final maxYear = DateTime.now().year;
  final qSpace = rawQ.replaceAll('_', ' ');

  final exactYear = parseNaiYearTag(qSpace);
  if (exactYear != null) {
    return [
      TagSuggestion(
        tag: 'year $exactYear',
        category: DanbooruTagCategory.meta,
        postCount: 0,
        translation: naiYearTagTranslation('year $exactYear'),
        score: 1500.0 + kNaiSpecialBoost,
        customCategoryLabel: NaiSpecialTagGroup.year.pillLabel,
      ),
    ];
  }

  String? prefix;
  if (qSpace == 'year' || qSpace == 'year ') {
    prefix = '';
  } else if (qSpace.startsWith('year ')) {
    final rest = qSpace.substring(5).trim();
    if (RegExp(r'^\d{1,3}$').hasMatch(rest)) {
      prefix = rest;
    }
  } else if (RegExp(r'^(19|20)\d{0,2}$').hasMatch(qSpace)) {
    prefix = qSpace;
  } else if (rawQ == '年代' || rawQ == '年份') {
    prefix = '';
  }

  if (prefix == null) return const [];

  final matches = <TagSuggestion>[];
  for (var y = maxYear; y >= kOldestYearTag && matches.length < limit; y--) {
    final ys = y.toString();
    if (prefix.isEmpty || ys.startsWith(prefix)) {
      matches.add(
        TagSuggestion(
          tag: 'year $y',
          category: DanbooruTagCategory.meta,
          postCount: 0,
          translation: naiYearTagTranslation('year $y'),
          score: 1000.0 + kNaiSpecialBoost - (maxYear - y) * 0.01,
          customCategoryLabel: NaiSpecialTagGroup.year.pillLabel,
        ),
      );
    }
  }
  return matches;
}

List<TagSuggestion> dedupeTagSuggestions(List<TagSuggestion> items) {
  final map = <String, TagSuggestion>{};
  for (final item in items) {
    final key = item.tag.toLowerCase();
    final existing = map[key];
    if (existing == null) {
      map[key] = item;
    } else if (item.customCategoryLabel != null &&
        existing.customCategoryLabel == null) {
      map[key] = TagSuggestion(
        tag: item.tag,
        category: item.category,
        postCount: math.max(item.postCount, existing.postCount),
        translation: item.translation ?? existing.translation,
        aliases: item.aliases.isNotEmpty ? item.aliases : existing.aliases,
        matchedAlias: item.matchedAlias ?? existing.matchedAlias,
        score: math.max(item.score, existing.score),
        customCategoryLabel: item.customCategoryLabel,
      );
    } else if (existing.customCategoryLabel != null &&
        item.customCategoryLabel == null) {
      map[key] = TagSuggestion(
        tag: existing.tag,
        category: existing.category,
        postCount: math.max(item.postCount, existing.postCount),
        translation: existing.translation ?? item.translation,
        aliases: existing.aliases.isNotEmpty ? existing.aliases : item.aliases,
        matchedAlias: existing.matchedAlias ?? item.matchedAlias,
        score: math.max(item.score, existing.score),
        customCategoryLabel: existing.customCategoryLabel,
      );
    } else if (item.score > existing.score) {
      map[key] = item;
    }
  }
  return map.values.toList();
}
