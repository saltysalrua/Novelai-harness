part of '../prompt_library_search.dart';

class _QueryTermGroup {
  final String primary;
  final Set<String> synonyms;

  const _QueryTermGroup({required this.primary, required this.synonyms});
}

class _ParsedQuery {
  final String fullPhrase;
  final Set<String> phraseSynonyms;
  final List<_QueryTermGroup> coreGroups;
  final List<String> genericTokens;
  final bool needsTranslatedZh;

  const _ParsedQuery({
    required this.fullPhrase,
    required this.phraseSynonyms,
    required this.coreGroups,
    required this.genericTokens,
    required this.needsTranslatedZh,
  });
}

_ParsedQuery _parseSearchQuery(
  String normalizedQuery,
  PromptTagTranslator translator,
) {
  final rawTokens = normalizedQuery
      .split(_querySplitRegex)
      .map((t) => t.replaceAll(_outerBracketsRegex, '').trim())
      .where((t) => t.isNotEmpty)
      .toList(growable: false);

  final specificTokens = <String>[];
  final genericTokens = <String>[];
  final seen = <String>{};
  for (final token in rawTokens) {
    if (!seen.add(token)) continue;
    if (_genericQueryTokens.contains(token)) {
      genericTokens.add(token);
    } else {
      specificTokens.add(token);
    }
  }

  // 如果全是泛化词 (如用户特意搜 "girl")，则允许按原词搜索
  final activeCoreTokens = specificTokens.isNotEmpty
      ? specificTokens
      : genericTokens;

  // 尝试将相邻双词合并为词典/同义词族中的复合概念 (如 "white hair" / "white thighhighs" / "school uniform")
  final mergedCoreTokens = <String>[];
  for (var i = 0; i < activeCoreTokens.length; i++) {
    if (i + 1 < activeCoreTokens.length) {
      final bigram = '${activeCoreTokens[i]} ${activeCoreTokens[i + 1]}';
      if (_hasKnownConcept(bigram, translator)) {
        mergedCoreTokens.add(bigram);
        i++;
        continue;
      }
    }
    mergedCoreTokens.add(activeCoreTokens[i]);
  }

  final phraseExpansions = _expandSearchTerm(normalizedQuery, translator);
  final coreGroups = <_QueryTermGroup>[];
  for (final token in mergedCoreTokens) {
    final expanded = _expandSearchTerm(token, translator);
    // 同时合并整句短语的同义扩展 (例如 "fox girl" -> 归入核心词 "fox" 的同义扩展中)
    final synonyms = <String>{
      ...expanded,
      if (mergedCoreTokens.length == 1) ...phraseExpansions,
    }..remove(token);
    coreGroups.add(_QueryTermGroup(primary: token, synonyms: synonyms));
  }

  final phraseSynonyms = phraseExpansions..remove(normalizedQuery);
  final genericList = specificTokens.isNotEmpty
      ? genericTokens
      : const <String>[];
  final needsTranslatedZh = _queryNeedsTranslatedZh(
    fullPhrase: normalizedQuery,
    phraseSynonyms: phraseSynonyms,
    coreGroups: coreGroups,
    genericTokens: genericList,
  );

  return _ParsedQuery(
    fullPhrase: normalizedQuery,
    phraseSynonyms: phraseSynonyms,
    coreGroups: coreGroups,
    genericTokens: genericList,
    needsTranslatedZh: needsTranslatedZh,
  );
}

bool _queryNeedsTranslatedZh({
  required String fullPhrase,
  required Set<String> phraseSynonyms,
  required List<_QueryTermGroup> coreGroups,
  required List<String> genericTokens,
}) {
  if (!_isAsciiOnly(fullPhrase)) return true;
  for (final syn in phraseSynonyms) {
    if (!_isAsciiOnly(syn)) return true;
  }
  for (final group in coreGroups) {
    if (!_isAsciiOnly(group.primary)) return true;
    for (final syn in group.synonyms) {
      if (!_isAsciiOnly(syn)) return true;
    }
  }
  for (final generic in genericTokens) {
    if (!_isAsciiOnly(generic)) return true;
  }
  return false;
}

bool _hasKnownConcept(String phrase, PromptTagTranslator translator) {
  for (final group in _synonymGroups) {
    if (group.contains(phrase)) return true;
  }
  final zh = translator(phrase);
  return zh != null && zh.trim().isNotEmpty;
}

Set<String> _expandSearchTerm(String term, PromptTagTranslator translator) {
  final out = <String>{term};
  if (term.isEmpty) return out;

  // 1. 匹配内置概念同义词族
  for (final group in _synonymGroups) {
    final matched = group.any((member) {
      if (member == term) return true;
      // 中文复合词如 "九尾狐娘" / "白发狐耳" 可匹配长度 >= 2 的中文族成员，
      // 或单字物种根如 "狐" (仅当 term 为含该字的中文词，如 "狐娘" / "白狐" / "狐耳")
      if (!_isAsciiOnly(term) && !_isAsciiOnly(member)) {
        if (member.length >= 2 && term.contains(member)) return true;
        if (member.length == 1 && term.length <= 4 && term.contains(member)) {
          return true;
        }
      }
      return false;
    });
    if (matched) {
      out.addAll(group);
    }
  }

  // 2. 通过离线词典反查表补充中英文映射 (O(1) 内存查询)
  final zh = translator(term);
  if (zh != null && zh.trim().isNotEmpty) {
    final normZh = PromptLibrarySearchService.normalizeText(zh);
    if (normZh.isNotEmpty) {
      out.add(normZh);
      // 若译文命中词族，进一步带出同概念英文/中文变体
      for (final group in _synonymGroups) {
        if (group.any(
          (m) =>
              m == normZh ||
              (!_isAsciiOnly(m) && m.length >= 2 && normZh.contains(m)),
        )) {
          out.addAll(group);
        }
      }
    }
  }

  return out;
}
