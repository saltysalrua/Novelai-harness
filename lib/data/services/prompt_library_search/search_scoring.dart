part of '../prompt_library_search.dart';

({double score, String? evidence}) _bestSynonymMatch(
  _EntrySearchIndex index,
  String translatedZh,
  Set<String> synonyms,
) {
  var bestScore = 0.0;
  String? bestEvidence;
  for (final syn in synonyms) {
    final hit = _matchTermInIndex(index, translatedZh, syn, isPrimary: false);
    if (hit.score > bestScore) {
      bestScore = hit.score;
      bestEvidence = hit.evidence ?? syn;
    }
  }
  return (score: bestScore, evidence: bestEvidence);
}

({double score, bool fullMatched}) _scoreFullPhraseOrSynonyms(
  _EntrySearchIndex index,
  String translatedZh,
  _ParsedQuery query,
  void Function(String) recordMatch,
) {
  final fullHit = _matchTermInIndex(
    index,
    translatedZh,
    query.fullPhrase,
    isPrimary: true,
  );
  if (fullHit.score > 0) {
    recordMatch(fullHit.evidence ?? query.fullPhrase);
    return (score: fullHit.score * 1.45, fullMatched: true);
  }
  final synHit = _bestSynonymMatch(index, translatedZh, query.phraseSynonyms);
  if (synHit.score > 0) {
    if (synHit.evidence != null) recordMatch(synHit.evidence!);
    return (score: synHit.score * 0.95, fullMatched: false);
  }
  return const (score: 0.0, fullMatched: false);
}

({double score, int matchedGroups}) _scoreCoreTermGroups(
  _EntrySearchIndex index,
  String translatedZh,
  List<_QueryTermGroup> coreGroups,
  void Function(String) recordMatch,
) {
  var score = 0.0;
  var matchedCoreGroups = 0;
  for (final group in coreGroups) {
    final primaryHit = _matchTermInIndex(
      index,
      translatedZh,
      group.primary,
      isPrimary: true,
    );
    if (primaryHit.score > 0) {
      matchedCoreGroups++;
      score += primaryHit.score;
      recordMatch(primaryHit.evidence ?? group.primary);
      continue;
    }
    final synHit = _bestSynonymMatch(index, translatedZh, group.synonyms);
    if (synHit.score > 0) {
      matchedCoreGroups++;
      score += synHit.score * 0.78;
      if (synHit.evidence != null) recordMatch(synHit.evidence!);
    }
  }
  return (score: score, matchedGroups: matchedCoreGroups);
}

PromptLibrarySearchHit? _scoreSearchEntry(
  PromptComboEntry entry,
  _CachedEntryIndex cached,
  _ParsedQuery query,
  PromptTagTranslator translator, {
  required bool useDefaultTranslator,
}) {
  final index = cached.baseIndex;
  final translatedZh = _resolveTranslatedZh(
    entry,
    cached,
    query,
    translator,
    useDefaultTranslator: useDefaultTranslator,
  );

  final matchedTerms = <String>[];
  final seenMatched = <String>{};
  void recordMatch(String label) {
    if (label.isNotEmpty && seenMatched.add(label) && matchedTerms.length < 5) {
      matchedTerms.add(label);
    }
  }

  final phraseResult = _scoreFullPhraseOrSynonyms(
    index,
    translatedZh,
    query,
    recordMatch,
  );
  final coreResult = _scoreCoreTermGroups(
    index,
    translatedZh,
    query.coreGroups,
    recordMatch,
  );
  var totalScore = phraseResult.score + coreResult.score;

  // 核心守门：若既无完整短语命中，也无任何核心词组命中，直接过滤 (绝不让纯泛化词 "girl" 误召回)
  if (totalScore <= 0 ||
      (query.coreGroups.isNotEmpty &&
          coreResult.matchedGroups == 0 &&
          !phraseResult.fullMatched)) {
    return null;
  }

  // 多核心词覆盖率加权：全部核心词都命中的条目大幅靠前
  if (query.coreGroups.length > 1) {
    final coverage = coreResult.matchedGroups / query.coreGroups.length;
    totalScore += coverage * 450.0;
  }

  // 泛化词仅作锦上添花加分 (例如 "fox girl" 中，同时有 "1girl" 的狐娘略高于纯 "fox" 场景)
  for (final generic in query.genericTokens) {
    final gHit = _matchTermInIndex(
      index,
      translatedZh,
      generic,
      isPrimary: false,
    );
    if (gHit.score > 0) {
      totalScore += math.min(gHit.score * 0.15, 60.0);
    }
  }

  return PromptLibrarySearchHit(
    entry: entry,
    score: totalScore,
    matchedTerms: matchedTerms,
  );
}

({double score, String? evidence}) _matchTermInIndex(
  _EntrySearchIndex index,
  String translatedZh,
  String term, {
  required bool isPrimary,
}) {
  if (term.isEmpty) return const (score: 0.0, evidence: null);

  if (index.title == term) {
    return (score: 1200.0, evidence: index.title);
  }
  if (_containsTerm(index.title, term, strictShortAscii: !isPrimary)) {
    return (score: 900.0, evidence: term);
  }

  if (index.series.isNotEmpty) {
    if (index.series == term) {
      return (score: 950.0, evidence: '系列:${index.series}');
    }
    if (_containsTerm(index.series, term, strictShortAscii: !isPrimary)) {
      return (score: 780.0, evidence: '系列:${index.series}');
    }
  }

  for (final tag in index.tags) {
    if (tag == term) {
      return (score: 860.0, evidence: tag);
    }
    if (_containsTerm(tag, term, strictShortAscii: !isPrimary)) {
      return (score: 720.0, evidence: tag);
    }
  }

  for (final name in index.charNames) {
    if (name == term ||
        _containsTerm(name, term, strictShortAscii: !isPrimary)) {
      return (score: 760.0, evidence: name);
    }
  }

  if (_containsTerm(index.prompt, term, strictShortAscii: true)) {
    return (score: 560.0, evidence: term);
  }
  if (_containsTerm(index.prefix, term, strictShortAscii: true) ||
      _containsTerm(index.suffix, term, strictShortAscii: true)) {
    return (score: 540.0, evidence: term);
  }
  for (final cp in index.charPrompts) {
    if (_containsTerm(cp, term, strictShortAscii: true)) {
      return (score: 520.0, evidence: term);
    }
  }

  if (translatedZh.isNotEmpty &&
      !_isAsciiOnly(term) &&
      translatedZh.contains(term)) {
    return (score: 480.0, evidence: '词典:$term');
  }

  if (index.category == term ||
      _containsTerm(index.category, term, strictShortAscii: true)) {
    return (score: 360.0, evidence: index.category);
  }
  if (_containsTerm(index.negative, term, strictShortAscii: true)) {
    return (score: 260.0, evidence: term);
  }

  return const (score: 0.0, evidence: null);
}

/// 词边界感知匹配：
/// - 非 ASCII (中文等) 直接子串匹配；
/// - 短 ASCII 词 (如 fox / cat / elf / red) 要求前边界非英文字母，避免 "cat" 误命中 "location"、"elf" 误命中 "selfie"；
/// - 较长 ASCII 词优先词边界匹配，也兼容无空格拼接词 (如 hatsunemiku)。
bool _containsTerm(
  String haystack,
  String needle, {
  bool strictShortAscii = true,
}) {
  if (haystack.isEmpty || needle.isEmpty) return false;
  if (!_isAsciiOnly(needle)) {
    return haystack.contains(needle);
  }

  var start = 0;
  while (true) {
    final idx = haystack.indexOf(needle, start);
    if (idx == -1) return false;

    final leftOk = idx == 0 || !_isAsciiLetter(haystack.codeUnitAt(idx - 1));
    final end = idx + needle.length;
    final rightOk =
        end >= haystack.length || !_isAsciiLetter(haystack.codeUnitAt(end));

    if (leftOk && rightOk) return true;
    // 允许英文词干前缀 (如 fox -> foxes, kitsune -> kitsunemimi)，但左侧必须是词首
    if (leftOk && needle.length >= 3) return true;
    // 长度 >= 4 且非严格模式时允许内部子串 (如 miku -> hatsunemiku)
    if (!strictShortAscii && needle.length >= 4) return true;

    start = idx + 1;
  }
}

PromptLibraryDuplicateCandidate? _evaluateDuplicateCandidate({
  required PromptComboEntry existing,
  required Set<String> incomingAllTags,
  required Set<String> incomingDistinctive,
  required String incomingNormPrompt,
  required String incomingCoreTitle,
}) {
  final existingAllTags = <String>{
    ...PromptLibrarySearchService.extractPromptTags(existing.prompt),
    ...PromptLibrarySearchService.extractPromptTags(existing.prefixPrompt),
    ...PromptLibrarySearchService.extractPromptTags(existing.suffixPrompt),
    for (final c in existing.characterPrompts)
      ...PromptLibrarySearchService.extractPromptTags(c.prompt),
  };
  final existingDistinctive = existingAllTags
      .where((t) => !_duplicateNoiseTags.contains(t) && t.length >= 2)
      .toSet();
  final shared = incomingDistinctive
      .where(existingDistinctive.contains)
      .toList(growable: false);

  final unionSize =
      incomingDistinctive.length + existingDistinctive.length - shared.length;
  final minSize = math.min(
    incomingDistinctive.length,
    existingDistinctive.length,
  );
  final jaccard = unionSize > 0 ? shared.length / unionSize : 0.0;
  final overlap = minSize > 0 ? shared.length / minSize : 0.0;

  if (shared.length >= 3 && (jaccard >= 0.45 || overlap >= 0.65)) {
    return PromptLibraryDuplicateCandidate(
      entry: existing,
      similarity: math.max(jaccard, overlap * 0.9),
      sharedTags: shared,
      reason: '核心特征标签高度重合 (${shared.length} 项)',
    );
  }

  final existingNormPrompt = PromptLibrarySearchService.normalizeText(
    [
      existing.prompt,
      existing.prefixPrompt,
      existing.suffixPrompt,
      for (final c in existing.characterPrompts) c.prompt,
    ].where((s) => s.trim().isNotEmpty).join(', '),
  );
  if (incomingNormPrompt.isNotEmpty &&
      incomingNormPrompt == existingNormPrompt &&
      (minSize >= 2 || incomingNormPrompt.length >= 16)) {
    return PromptLibraryDuplicateCandidate(
      entry: existing,
      similarity: 1.0,
      sharedTags: shared.isNotEmpty
          ? shared
          : incomingAllTags.take(6).toList(growable: false),
      reason: '提示词内容完全一致',
    );
  }

  final existingCoreTitle = _normalizeCoreTitle(existing.title);
  if (incomingCoreTitle.length >= 2 &&
      incomingCoreTitle == existingCoreTitle &&
      shared.isNotEmpty) {
    return PromptLibraryDuplicateCandidate(
      entry: existing,
      similarity: math.max(0.7, overlap),
      sharedTags: shared,
      reason: '核心标题近似且共享特征标签',
    );
  }

  return null;
}
