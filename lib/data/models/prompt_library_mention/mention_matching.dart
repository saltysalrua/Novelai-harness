part of '../prompt_library_mention.dart';

int _compareSeriesGroups(
  PromptLibrarySeriesGroup a,
  PromptLibrarySeriesGroup b,
) {
  if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
  final countCmp = b.count.compareTo(a.count);
  if (countCmp != 0) return countCmp;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// 按系列归类词库中的有系列条目（大小写不敏感合并，保留首次出现的规范展示名）
List<PromptLibrarySeriesGroup> groupEntriesBySeries(
  List<PromptComboEntry> entries, {
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) return index.seriesGroups;
  if (entries.isEmpty) return const [];
  final displayNames = <String, String>{};
  final buckets = <String, List<PromptComboEntry>>{};

  for (final e in entries) {
    final raw = e.series.trim();
    if (raw.isEmpty) continue;
    final key = raw.toLowerCase();
    displayNames.putIfAbsent(key, () => raw);
    buckets.putIfAbsent(key, () => <PromptComboEntry>[]).add(e);
  }

  final groups = [
    for (final kv in buckets.entries)
      PromptLibrarySeriesGroup(
        name: displayNames[kv.key]!,
        entries: List<PromptComboEntry>.unmodifiable(kv.value),
      ),
  ];

  groups.sort(_compareSeriesGroups);
  return groups;
}

/// 列出词库中所有已有系列名（按常用/字母排序去重）
List<String> listLibrarySeriesNames(List<PromptComboEntry> entries) =>
    groupEntriesBySeries(entries).map((g) => g.name).toList(growable: false);

/// 按系列名查找该系列全部条目
List<PromptComboEntry> resolveSeriesEntries(
  String seriesName,
  List<PromptComboEntry> allEntries, {
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) return index.resolveSeriesEntries(seriesName);
  final targetKey = _normalizedMentionKey(seriesName);
  if (targetKey.isEmpty || allEntries.isEmpty) return const [];
  return allEntries
      .where(
        (e) =>
            e.series.trim().isNotEmpty &&
            _normalizedMentionKey(e.series) == targetKey,
      )
      .toList(growable: false);
}

/// 查找与 [target] 属于同一系列的其他条目（同系列形态/关联成员，排除自身）
List<PromptComboEntry> resolveSeriesSiblings(
  PromptComboEntry target,
  List<PromptComboEntry> allEntries, {
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) return index.resolveSeriesSiblings(target);
  final raw = target.series.trim();
  if (raw.isEmpty || allEntries.isEmpty) return const [];
  final key = raw.toLowerCase();
  return allEntries
      .where((e) => e.id != target.id && e.series.trim().toLowerCase() == key)
      .toList(growable: false);
}

/// 根据 `@[系列:名称]` 令牌解析对应的系列分组
PromptLibrarySeriesGroup? findSeriesGroupByMentionToken(
  String token,
  List<PromptComboEntry> entries, {
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) return index.findSeriesGroupByMentionToken(token);
  final seriesName = extractSeriesNameFromMentionToken(token);
  if (seriesName == null) return null;
  final members = resolveSeriesEntries(seriesName, entries);
  if (members.isEmpty) return null;
  return PromptLibrarySeriesGroup(
    name: members.first.series.trim(),
    entries: members,
  );
}

PromptComboEntry? _findEntryByMentionToken(
  String token,
  List<PromptComboEntry> entries,
) {
  final trimmed = token.trim();
  if (trimmed.isEmpty) return null;

  for (final c in entries) {
    if (c.title.trim() == trimmed) return c;
  }
  final lower = trimmed.toLowerCase();
  for (final c in entries) {
    if (c.title.trim().toLowerCase() == lower) return c;
  }
  final norm = _normalizedMentionKey(trimmed);
  for (final c in entries) {
    if (_normalizedMentionKey(c.title) == norm) return c;
  }
  return null;
}

/// 根据提及标题在词库条目中查找对应条目（优先角色分类，其次全部分类）
PromptComboEntry? findCharacterByMentionToken(
  String token,
  List<PromptComboEntry> entries, {
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) return index.findEntryByMentionToken(token);
  if (entries.isEmpty) return null;
  final characters = entries
      .where((e) => e.isCharacter)
      .toList(growable: false);
  return _findEntryByMentionToken(token, characters) ??
      _findEntryByMentionToken(token, entries);
}

/// 按关键词过滤并排序词库条目（供输入框 `@` 浮层使用；[charactersOnly] 默认 true 保持兼容）
List<PromptComboEntry> matchCharacterMentionSuggestions(
  String query,
  List<PromptComboEntry> entries, {
  int limit = 12,
  bool charactersOnly = true,
}) {
  final pool = charactersOnly
      ? entries.where((e) => e.isCharacter).toList(growable: false)
      : entries;
  if (pool.isEmpty) return const [];

  final q = query.trim().toLowerCase();
  if (q.isEmpty) {
    final sorted = List<PromptComboEntry>.from(pool)
      ..sort((a, b) => _compareEmptyQueryEntries(a, b, charactersOnly));
    return sorted.length > limit ? sorted.sublist(0, limit) : sorted;
  }

  final scored = <(PromptComboEntry entry, int score, int order)>[];
  for (var i = 0; i < pool.length; i++) {
    final e = pool[i];
    final score = _scoreCharacterSuggestion(
      e,
      q,
      charactersOnly: charactersOnly,
    );
    if (score > 0) {
      scored.add((e, score, i));
    }
  }

  scored.sort((a, b) {
    final scoreCmp = b.$2.compareTo(a.$2);
    if (scoreCmp != 0) return scoreCmp;
    final tie = _compareEmptyQueryEntries(a.$1, b.$1, charactersOnly);
    if (tie != 0) return tie;
    return a.$3.compareTo(b.$3);
  });

  final result = scored.map((item) => item.$1).toList(growable: false);
  return result.length > limit ? result.sublist(0, limit) : result;
}

int _compareEmptyQueryEntries(
  PromptComboEntry a,
  PromptComboEntry b,
  bool charactersOnly,
) {
  if (a.isFavorite != b.isFavorite) {
    return a.isFavorite ? -1 : 1;
  }
  if (!charactersOnly && a.isCharacter != b.isCharacter) {
    return a.isCharacter ? -1 : 1;
  }
  return 0;
}

int _scoreCharacterSuggestion(
  PromptComboEntry e,
  String q, {
  required bool charactersOnly,
}) {
  final titleLower = e.title.toLowerCase();
  final seriesLower = e.series.trim().toLowerCase();
  final promptLower = e.prompt.toLowerCase();
  final catLower = e.category.toLowerCase();
  if (titleLower == q) return 1000;
  if (titleLower.startsWith(q)) return 800;
  if (seriesLower.isNotEmpty && seriesLower == q) return 780;
  if (seriesLower.isNotEmpty && seriesLower.startsWith(q)) return 720;
  if (e.tags.any((t) => t.toLowerCase() == q)) return 700;
  if (e.tags.any((t) => t.toLowerCase().startsWith(q))) return 600;
  if (titleLower.contains(q)) return 500;
  if (seriesLower.isNotEmpty && seriesLower.contains(q)) return 460;
  if (e.tags.any((t) => t.toLowerCase().contains(q))) return 400;
  if (!charactersOnly && catLower.contains(q)) return 300;
  if (promptLower.contains(q)) return 200;
  return 0;
}

({String effectiveQuery, bool forceSeriesOnly, String? filterCat})
_parseMentionSuggestionQuery(String query, String? categoryFilter) {
  final rawQuery = query.trim();
  final seriesPrefixQuery = extractSeriesNameFromMentionToken(rawQuery);
  final forceSeriesOnly =
      categoryFilter == kMentionFilterSeries || seriesPrefixQuery != null;
  final effectiveQuery = (seriesPrefixQuery ?? rawQuery).trim().toLowerCase();
  final filterCat =
      (categoryFilter != null &&
          categoryFilter.isNotEmpty &&
          categoryFilter != '全部' &&
          categoryFilter != kMentionFilterSeries)
      ? categoryFilter
      : null;
  return (
    effectiveQuery: effectiveQuery,
    forceSeriesOnly: forceSeriesOnly,
    filterCat: filterCat,
  );
}

int _scoreSearchableSeries(
  _SearchableSeriesGroup s,
  String effectiveQuery, {
  required bool forceSeriesOnly,
}) {
  final group = s.group;
  if (!forceSeriesOnly && effectiveQuery.isEmpty && group.count < 2) {
    return 0;
  }
  if (effectiveQuery.isEmpty) return group.isFavorite ? 920 : 880;
  if (s.nameLower == effectiveQuery) return 1150;
  if (s.nameLower.startsWith(effectiveQuery)) return 940;
  if (s.nameLower.contains(effectiveQuery)) return 640;
  if (s.entries.any(
    (e) =>
        e.titleLower.contains(effectiveQuery) ||
        e.tagsLower.any((t) => t.contains(effectiveQuery)),
  )) {
    return 480;
  }
  return 0;
}

int _scoreSeriesGroupRaw(
  PromptLibrarySeriesGroup group,
  String effectiveQuery, {
  required bool forceSeriesOnly,
}) {
  if (!forceSeriesOnly && effectiveQuery.isEmpty && group.count < 2) {
    return 0;
  }
  final nameLower = group.name.toLowerCase();
  if (effectiveQuery.isEmpty) return group.isFavorite ? 920 : 880;
  if (nameLower == effectiveQuery) return 1150;
  if (nameLower.startsWith(effectiveQuery)) return 940;
  if (nameLower.contains(effectiveQuery)) return 640;
  if (group.entries.any(
    (e) =>
        e.title.toLowerCase().contains(effectiveQuery) ||
        e.tags.any((t) => t.toLowerCase().contains(effectiveQuery)),
  )) {
    return 480;
  }
  return 0;
}

int _scoreSearchableEntry(_SearchableEntry s, String effectiveQuery) {
  final e = s.entry;
  if (effectiveQuery.isEmpty) {
    return (e.isFavorite ? 820 : 740) + (e.isCharacter ? 40 : 0);
  }
  if (s.titleLower == effectiveQuery) return 1100;
  if (s.titleLower.startsWith(effectiveQuery)) return 860;
  if (s.seriesLower.isNotEmpty && s.seriesLower == effectiveQuery) return 820;
  if (s.seriesLower.isNotEmpty && s.seriesLower.startsWith(effectiveQuery)) {
    return 760;
  }
  if (s.tagsLower.any((t) => t == effectiveQuery)) return 720;
  if (s.tagsLower.any((t) => t.startsWith(effectiveQuery))) return 620;
  if (s.titleLower.contains(effectiveQuery)) return 540;
  if (s.seriesLower.isNotEmpty && s.seriesLower.contains(effectiveQuery)) {
    return 490;
  }
  if (s.tagsLower.any((t) => t.contains(effectiveQuery))) return 420;
  if (s.categoryLower.contains(effectiveQuery)) return 320;
  if (s.promptLower.contains(effectiveQuery)) return 220;
  return 0;
}

int _scoreEntryRaw(PromptComboEntry e, String effectiveQuery) {
  if (effectiveQuery.isEmpty) {
    return (e.isFavorite ? 820 : 740) + (e.isCharacter ? 40 : 0);
  }
  final titleLower = e.title.toLowerCase();
  final seriesLower = e.series.trim().toLowerCase();
  final promptLower = e.prompt.toLowerCase();
  final catLower = e.category.toLowerCase();
  if (titleLower == effectiveQuery) return 1100;
  if (titleLower.startsWith(effectiveQuery)) return 860;
  if (seriesLower.isNotEmpty && seriesLower == effectiveQuery) return 820;
  if (seriesLower.isNotEmpty && seriesLower.startsWith(effectiveQuery)) {
    return 760;
  }
  if (e.tags.any((t) => t.toLowerCase() == effectiveQuery)) return 720;
  if (e.tags.any((t) => t.toLowerCase().startsWith(effectiveQuery))) return 620;
  if (titleLower.contains(effectiveQuery)) return 540;
  if (seriesLower.isNotEmpty && seriesLower.contains(effectiveQuery)) {
    return 490;
  }
  if (e.tags.any((t) => t.toLowerCase().contains(effectiveQuery))) return 420;
  if (catLower.contains(effectiveQuery)) return 320;
  if (promptLower.contains(effectiveQuery)) return 220;
  return 0;
}

List<MentionSuggestionItem> _sortAndLimitSuggestions(
  List<(MentionSuggestionItem item, int score, int order)> scored,
  int limit,
) {
  scored.sort((a, b) {
    final scoreCmp = b.$2.compareTo(a.$2);
    if (scoreCmp != 0) return scoreCmp;
    return a.$3.compareTo(b.$3);
  });
  final result = scored.map((e) => e.$1).toList(growable: false);
  return result.length > limit ? result.sublist(0, limit) : result;
}

/// 综合匹配 `@` 补全候选（同时支持系列整体引用与单条词库条目，支持按分类或系列过滤）
List<MentionSuggestionItem> matchMentionSuggestions(
  String query,
  List<PromptComboEntry> entries, {
  int limit = 20,
  String? categoryFilter,
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) {
    return index.matchMentionSuggestions(
      query,
      limit: limit,
      categoryFilter: categoryFilter,
    );
  }
  if (entries.isEmpty) return const [];

  final parsed = _parseMentionSuggestionQuery(query, categoryFilter);
  final scored = <(MentionSuggestionItem item, int score, int order)>[];
  var orderCounter = 0;

  if (parsed.filterCat == null) {
    for (final group in groupEntriesBySeries(entries)) {
      final score = _scoreSeriesGroupRaw(
        group,
        parsed.effectiveQuery,
        forceSeriesOnly: parsed.forceSeriesOnly,
      );
      if (score > 0) {
        scored.add((
          MentionSuggestionItem.series(group),
          score,
          orderCounter++,
        ));
      }
    }
  }

  if (!parsed.forceSeriesOnly) {
    final pool = parsed.filterCat == null
        ? entries
        : entries
              .where((e) => e.category.trim() == parsed.filterCat)
              .toList(growable: false);
    for (final e in pool) {
      final score = _scoreEntryRaw(e, parsed.effectiveQuery);
      if (score > 0) {
        scored.add((MentionSuggestionItem.entry(e), score, orderCounter++));
      }
    }
  }

  return _sortAndLimitSuggestions(scored, limit);
}

Iterable<String> _candidateAliasesForTitle(String title) sync* {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return;
  yield trimmed;

  final parenIdx = trimmed.indexOf(RegExp(r'[（(]'));
  if (parenIdx > 0) {
    final mainName = trimmed.substring(0, parenIdx).trim();
    if (mainName.isNotEmpty) yield mainName;

    final closeIdx = trimmed.indexOf(RegExp(r'[）)]'), parenIdx + 1);
    if (closeIdx > parenIdx + 1) {
      final inner = trimmed.substring(parenIdx + 1, closeIdx).trim();
      if (inner.isNotEmpty) yield inner;
    }
  }
}

bool _isAsciiOnly(String s) {
  for (final unit in s.codeUnits) {
    if (unit >= 128) return false;
  }
  return true;
}

bool _matchesImplicitAlias(String lowerText, String alias) {
  final trimmed = alias.trim();
  if (trimmed.isEmpty) return false;
  final ascii = _isAsciiOnly(trimmed);
  if (ascii && trimmed.length < 3) return false;
  if (!ascii && trimmed.length < 2) return false;

  final lowerAlias = trimmed.toLowerCase();
  if (!ascii) {
    return lowerText.contains(lowerAlias);
  }
  final escaped = RegExp.escape(lowerAlias);
  return RegExp(
    '(?<![a-z0-9_])$escaped(?![a-z0-9_])',
    caseSensitive: false,
  ).hasMatch(lowerText);
}
