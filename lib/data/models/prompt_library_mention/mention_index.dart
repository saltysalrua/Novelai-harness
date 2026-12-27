part of '../prompt_library_mention.dart';

/// 预编译的隐式别名匹配器（避免每次击键重复构造 RegExp 或反复小写化）
class _CompiledImplicitAlias {
  final String lowerAlias;
  final RegExp? asciiRegex;
  final ImplicitAliasMatchTier tier;
  final int length;

  const _CompiledImplicitAlias({
    required this.lowerAlias,
    required this.asciiRegex,
    required this.tier,
    required this.length,
  });

  static _CompiledImplicitAlias? tryCompile(
    String alias, {
    required ImplicitAliasMatchTier tier,
    bool? ascii,
  }) {
    final trimmed = alias.trim();
    if (trimmed.isEmpty) return null;
    ascii ??= _isAsciiOnly(trimmed);
    if (ascii && trimmed.length < 3) return null;
    if (!ascii && trimmed.runes.length < 2) return null;
    final lowerAlias = trimmed.toLowerCase();
    return _CompiledImplicitAlias(
      lowerAlias: lowerAlias,
      asciiRegex: ascii
          ? RegExp(
              '(?<![a-z0-9_])${RegExp.escape(lowerAlias)}(?![a-z0-9_])',
              caseSensitive: false,
            )
          : null,
      tier: tier,
      length: trimmed.length,
    );
  }

  /// 只占用实际命中的区间。相同长度的同名形态共享命中，不遮蔽彼此。
  bool matches(String lowerText, {List<int>? occupied}) {
    if (!lowerText.contains(lowerAlias)) return false;
    if (tier == ImplicitAliasMatchTier.exactOnly &&
        lowerText.replaceAll(_proseNoise, '') !=
            lowerAlias.replaceAll(_proseNoise, '')) {
      return false;
    }
    final occurrences =
        asciiRegex?.allMatches(lowerText) ?? lowerAlias.allMatches(lowerText);
    final visible = <Match>[];
    var accepted = tier != ImplicitAliasMatchTier.standalone;
    for (final match in occurrences) {
      if (occupied != null) {
        var shadowed = false;
        for (var i = match.start; i < match.end; i++) {
          if (occupied[i] > length) {
            shadowed = true;
            break;
          }
        }
        if (shadowed) continue;
      }
      visible.add(match);
      if (!accepted &&
          (visible.length >= 2 || _hasRightBoundary(lowerText, match.end))) {
        accepted = true;
      }
    }
    if (!accepted || visible.isEmpty) return false;
    if (occupied != null) {
      for (final match in visible) {
        occupied.fillRange(match.start, match.end, length);
      }
    }
    return true;
  }
}

class _IndexedSeriesMatcher {
  final PromptLibrarySeriesGroup group;
  final String lowerKey;
  final _CompiledImplicitAlias? matcher;

  const _IndexedSeriesMatcher({
    required this.group,
    required this.lowerKey,
    required this.matcher,
  });
}

class _SearchableEntry {
  final PromptComboEntry entry;
  final String titleLower;
  final String seriesLower;
  final String promptLower;
  final String categoryLower;
  final String categoryTrimmed;
  final List<String> tagsLower;

  _SearchableEntry(this.entry)
    : titleLower = entry.title.toLowerCase(),
      seriesLower = entry.series.trim().toLowerCase(),
      promptLower = entry.prompt.toLowerCase(),
      categoryLower = entry.category.toLowerCase(),
      categoryTrimmed = entry.category.trim(),
      tagsLower = List<String>.unmodifiable(
        entry.tags.map((t) => t.toLowerCase()),
      );
}

class _SearchableSeriesGroup {
  final PromptLibrarySeriesGroup group;
  final String nameLower;
  final List<_SearchableEntry> entries;

  const _SearchableSeriesGroup({
    required this.group,
    required this.nameLower,
    required this.entries,
  });
}

/// 词库 `@` 提及与隐式匹配的不可变只读索引快照。
///
/// 由 `PromptLibraryController` 在词库加载或变更时一次性构建，将输入框击键、
/// 光标移动、行内卡片渲染、补全打分与消息气泡渲染中的线性全库扫描与正则编译
/// 降为 O(1) 哈希查表与预编译正则匹配。
class PromptLibraryMentionIndex {
  static final PromptLibraryMentionIndex empty = PromptLibraryMentionIndex(
    const [],
  );

  final List<PromptComboEntry> entries;
  final List<PromptLibrarySeriesGroup> seriesGroups;
  final List<PromptLibrarySeriesGroup> multiEntrySeries;
  final List<String> categories;
  final bool hasMultiEntrySeries;

  final Map<String, PromptComboEntry> _charByExactTitle;
  final Map<String, PromptComboEntry> _charByLowerTitle;
  final Map<String, PromptComboEntry> _charByNormTitle;
  final Map<String, PromptComboEntry> _anyByExactTitle;
  final Map<String, PromptComboEntry> _anyByLowerTitle;
  final Map<String, PromptComboEntry> _anyByNormTitle;

  final Map<String, List<PromptComboEntry>> _seriesEntriesByLowerKey;
  final Map<String, List<PromptComboEntry>> _seriesEntriesByNormKey;
  final Map<String, PromptLibrarySeriesGroup> _seriesGroupByNormKey;

  final List<_SearchableEntry> _searchableEntries;
  final Map<String, List<_SearchableEntry>> _searchableEntriesByCategory;
  final List<_SearchableSeriesGroup> _searchableSeries;

  final List<_IndexedSeriesMatcher> _multiEntrySeriesMatchers;
  final List<_ImplicitCharacterAlias> _characterAliases;

  factory PromptLibraryMentionIndex(List<PromptComboEntry> entries) {
    final frozenEntries = List<PromptComboEntry>.unmodifiable(entries);
    final genericAliases = resolveGenericImplicitAliases(frozenEntries);
    final acc = _MentionIndexAccumulator(genericAliases: genericAliases);
    for (final entry in frozenEntries) {
      acc.addEntry(entry);
    }

    final frozenSeriesGroups = _buildSortedSeriesGroups(
      acc.seriesBucketsByLower,
      acc.seriesDisplayNames,
    );
    final searchableSeries = List<_SearchableSeriesGroup>.unmodifiable([
      for (final group in frozenSeriesGroups)
        _SearchableSeriesGroup(
          group: group,
          nameLower: group.name.toLowerCase(),
          entries: List<_SearchableEntry>.unmodifiable(
            acc.seriesSearchableBuckets[group.name.toLowerCase()] ?? const [],
          ),
        ),
    ]);
    final frozenSeriesEntriesByLower =
        Map<String, List<PromptComboEntry>>.unmodifiable({
          for (final kv in acc.seriesBucketsByLower.entries)
            kv.key: List<PromptComboEntry>.unmodifiable(kv.value),
        });
    final normSeries = _freezeNormalizedSeriesMaps(acc.seriesBucketsByNorm);

    final multiEntrySeries =
        frozenSeriesGroups.where((g) => g.count >= 2).toList()
          ..sort((a, b) => b.name.length.compareTo(a.name.length));
    final frozenMultiEntrySeries = List<PromptLibrarySeriesGroup>.unmodifiable(
      multiEntrySeries,
    );
    final multiEntryMatchers = List<_IndexedSeriesMatcher>.unmodifiable([
      for (final group in frozenMultiEntrySeries)
        _IndexedSeriesMatcher(
          group: group,
          lowerKey: group.name.toLowerCase(),
          matcher: _CompiledImplicitAlias.tryCompile(
            group.name,
            // 系列名是用户显式命名的分组，不受两字中文名的独立出现约束，只排除通用描述词
            tier: genericAliases.contains(group.name.trim().toLowerCase())
                ? ImplicitAliasMatchTier.exactOnly
                : ImplicitAliasMatchTier.any,
          ),
        ),
    ]);

    acc.characterAliases.sort(
      (a, b) => b.matcher.length.compareTo(a.matcher.length),
    );

    return PromptLibraryMentionIndex._(
      Map<String, PromptComboEntry>.unmodifiable(acc.charByExact),
      Map<String, PromptComboEntry>.unmodifiable(acc.charByLower),
      Map<String, PromptComboEntry>.unmodifiable(acc.charByNorm),
      Map<String, PromptComboEntry>.unmodifiable(acc.anyByExact),
      Map<String, PromptComboEntry>.unmodifiable(acc.anyByLower),
      Map<String, PromptComboEntry>.unmodifiable(acc.anyByNorm),
      frozenSeriesEntriesByLower,
      normSeries.entriesByNorm,
      normSeries.groupsByNorm,
      List<_SearchableEntry>.unmodifiable(acc.searchableEntries),
      Map<String, List<_SearchableEntry>>.unmodifiable({
        for (final kv in acc.searchableByCategory.entries)
          kv.key: List<_SearchableEntry>.unmodifiable(kv.value),
      }),
      searchableSeries,
      multiEntryMatchers,
      List<_ImplicitCharacterAlias>.unmodifiable(acc.characterAliases),
      entries: frozenEntries,
      seriesGroups: frozenSeriesGroups,
      multiEntrySeries: frozenMultiEntrySeries,
      categories: List<String>.unmodifiable(acc.categories),
      hasMultiEntrySeries: frozenMultiEntrySeries.isNotEmpty,
    );
  }

  const PromptLibraryMentionIndex._(
    this._charByExactTitle,
    this._charByLowerTitle,
    this._charByNormTitle,
    this._anyByExactTitle,
    this._anyByLowerTitle,
    this._anyByNormTitle,
    this._seriesEntriesByLowerKey,
    this._seriesEntriesByNormKey,
    this._seriesGroupByNormKey,
    this._searchableEntries,
    this._searchableEntriesByCategory,
    this._searchableSeries,
    this._multiEntrySeriesMatchers,
    this._characterAliases, {
    required this.entries,
    required this.seriesGroups,
    required this.multiEntrySeries,
    required this.categories,
    required this.hasMultiEntrySeries,
  });

  bool get isEmpty => entries.isEmpty;

  /// O(1) 角色优先查表（与 [findCharacterByMentionToken] 语义完全一致）
  PromptComboEntry? findEntryByMentionToken(String token) {
    if (entries.isEmpty) return null;
    final trimmed = token.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    final norm = _normalizedMentionKey(trimmed);
    return _charByExactTitle[trimmed] ??
        _charByLowerTitle[lower] ??
        _charByNormTitle[norm] ??
        _anyByExactTitle[trimmed] ??
        _anyByLowerTitle[lower] ??
        _anyByNormTitle[norm];
  }

  /// O(1) 按系列名查全量成员
  List<PromptComboEntry> resolveSeriesEntries(String seriesName) {
    final targetKey = _normalizedMentionKey(seriesName);
    if (targetKey.isEmpty || entries.isEmpty) return const [];
    return _seriesEntriesByNormKey[targetKey] ?? const [];
  }

  /// O(1) 按 `@[系列:名称]` 令牌查系列分组
  PromptLibrarySeriesGroup? findSeriesGroupByMentionToken(String token) {
    final seriesName = extractSeriesNameFromMentionToken(token);
    if (seriesName == null || entries.isEmpty) return null;
    final targetKey = _normalizedMentionKey(seriesName);
    if (targetKey.isEmpty) return null;
    return _seriesGroupByNormKey[targetKey];
  }

  /// O(1) 判断目标条目是否存在同系列其他形态/成员
  bool hasSeriesSiblings(PromptComboEntry target) {
    final raw = target.series.trim();
    if (raw.isEmpty || entries.isEmpty) return false;
    final members = _seriesEntriesByLowerKey[raw.toLowerCase()];
    if (members == null || members.isEmpty) return false;
    if (members.length > 1) return true;
    return members.first.id != target.id;
  }

  /// 查找与 [target] 同系列的其他条目（排除自身）
  List<PromptComboEntry> resolveSeriesSiblings(PromptComboEntry target) {
    final raw = target.series.trim();
    if (raw.isEmpty || entries.isEmpty) return const [];
    final members = _seriesEntriesByLowerKey[raw.toLowerCase()];
    if (members == null || members.isEmpty) return const [];
    return members.where((e) => e.id != target.id).toList(growable: false);
  }

  /// 使用预小写化字段与预分组系列执行 `@` 补全候选打分
  List<MentionSuggestionItem> matchMentionSuggestions(
    String query, {
    int limit = 20,
    String? categoryFilter,
  }) {
    if (entries.isEmpty) return const [];

    final parsed = _parseMentionSuggestionQuery(query, categoryFilter);
    final scored = <(MentionSuggestionItem item, int score, int order)>[];
    var orderCounter = 0;

    if (parsed.filterCat == null) {
      for (final s in _searchableSeries) {
        final score = _scoreSearchableSeries(
          s,
          parsed.effectiveQuery,
          forceSeriesOnly: parsed.forceSeriesOnly,
        );
        if (score > 0) {
          scored.add((
            MentionSuggestionItem.series(s.group),
            score,
            orderCounter++,
          ));
        }
      }
    }

    if (!parsed.forceSeriesOnly) {
      final pool = parsed.filterCat == null
          ? _searchableEntries
          : (_searchableEntriesByCategory[parsed.filterCat] ?? const []);
      for (final s in pool) {
        final score = _scoreSearchableEntry(s, parsed.effectiveQuery);
        if (score > 0) {
          scored.add((
            MentionSuggestionItem.entry(s.entry),
            score,
            orderCounter++,
          ));
        }
      }
    }

    return _sortAndLimitSuggestions(scored, limit);
  }

  /// 使用预编译正则与预排序系列/别名表执行隐式词库关联预览（零击键正则编译）
  List<ImplicitLibraryMatch> previewImplicitLibraryMatches(
    String text, {
    Set<String> suppressedKeys = const {},
  }) {
    final trimmedText = text.trim();
    if (trimmedText.isEmpty || entries.isEmpty) return const [];

    final explicit = _collectExplicitMentions(
      trimmedText,
      resolveSeries: findSeriesGroupByMentionToken,
      resolveEntry: findEntryByMentionToken,
    );
    final proseOnly = trimmedText
        .replaceAll(bracketMentionRegex, ' ')
        .toLowerCase();
    if (proseOnly.trim().isEmpty) return const [];

    final results = <ImplicitLibraryMatch>[];
    final coveredIds = Set<String>.from(explicit.entryIds);
    final coveredSeriesKeys = Set<String>.from(explicit.seriesKeys);

    _collectIndexedImplicitSeries(
      proseOnly: proseOnly,
      suppressedKeys: suppressedKeys,
      coveredIds: coveredIds,
      coveredSeriesKeys: coveredSeriesKeys,
      results: results,
    );
    _collectIndexedImplicitCharacters(
      proseOnly: proseOnly,
      suppressedKeys: suppressedKeys,
      coveredIds: coveredIds,
      results: results,
    );
    return results;
  }

  void _collectIndexedImplicitSeries({
    required String proseOnly,
    required Set<String> suppressedKeys,
    required Set<String> coveredIds,
    required Set<String> coveredSeriesKeys,
    required List<ImplicitLibraryMatch> results,
  }) {
    for (final item in _multiEntrySeriesMatchers) {
      if (results.length >= 5) break;
      final sKey = item.lowerKey;
      if (coveredSeriesKeys.contains(sKey)) continue;
      final group = item.group;
      if (suppressedKeys.contains('series:$sKey')) {
        _markSeriesCovered(sKey, group, coveredSeriesKeys, coveredIds);
        continue;
      }
      final matcher = item.matcher;
      if (matcher != null && matcher.matches(proseOnly)) {
        _markSeriesCovered(sKey, group, coveredSeriesKeys, coveredIds);
        results.add(ImplicitLibraryMatch.series(group));
      }
    }
  }

  void _collectIndexedImplicitCharacters({
    required String proseOnly,
    required Set<String> suppressedKeys,
    required Set<String> coveredIds,
    required List<ImplicitLibraryMatch> results,
  }) {
    _matchImplicitCharacterAliases(
      proseOnly: proseOnly,
      aliases: _characterAliases,
      suppressedKeys: suppressedKeys,
      coveredIds: coveredIds,
      results: results,
    );
  }
}
