import 'package:novelai_harness/data/models/prompt_library_models.dart';

/// 系列 `@` 引用协议前缀 (`@[系列:名称]`)
const String kSeriesMentionPrefix = '系列:';

/// 正在输入中的 `@` 词库提及片段
class ActiveCharacterMention {
  final int atIndex;
  final int cursorOffset;
  final String query;

  const ActiveCharacterMention({
    required this.atIndex,
    required this.cursorOffset,
    required this.query,
  });
}

/// 词库系列分组快照（将同系列的多个形态/词条收纳为一组，支持跨分类）
class PromptLibrarySeriesGroup {
  final String name;
  final List<PromptComboEntry> entries;

  const PromptLibrarySeriesGroup({required this.name, required this.entries});

  int get count => entries.length;

  bool get isFavorite => entries.any((e) => e.isFavorite);

  /// 封面预览图（优先取带有效预览图的首个条目）
  String? get coverImagePath {
    for (final e in entries) {
      final path = e.previewImagePath?.trim();
      if (path != null && path.isNotEmpty) return path;
    }
    return null;
  }

  /// 拼贴预览图列表（最多 4 张，用于系列堆叠卡片）
  List<String> get previewImagePaths {
    final paths = <String>[];
    final seen = <String>{};
    for (final e in entries) {
      final path = e.previewImagePath?.trim();
      if (path != null && path.isNotEmpty && seen.add(path)) {
        paths.add(path);
        if (paths.length >= 4) break;
      }
    }
    return paths;
  }

  /// 系列包含的去重分类列表
  List<String> get categories {
    final out = <String>[];
    final seen = <String>{};
    for (final e in entries) {
      final cat = e.category.trim();
      if (cat.isNotEmpty && seen.add(cat)) out.add(cat);
    }
    return out;
  }

  /// 是否包含任意参考引导（精准参考或 Vibe）
  bool get hasReferenceGuides => entries.any((e) => e.hasReferenceGuides);
}

/// `@` 补全面板候选条目（支持单个词条或整个系列）
class MentionSuggestionItem {
  final PromptLibrarySeriesGroup? series;
  final PromptComboEntry? entry;

  const MentionSuggestionItem.series(PromptLibrarySeriesGroup this.series)
    : entry = null;

  const MentionSuggestionItem.entry(PromptComboEntry this.entry)
    : series = null;

  bool get isSeries => series != null;

  String get displayTitle => isSeries ? series!.name : entry!.title;

  /// 写入 `ChatMentionTextController` 占位符及 `@[...]` 协议中的令牌
  String get mentionToken =>
      isSeries ? formatSeriesMentionToken(series!.name) : entry!.title;

  String get key =>
      isSeries ? 'series:${series!.name.toLowerCase()}' : 'entry:${entry!.id}';
}

/// 文本中自动隐式关联到的词库项（供输入框实时透明展示与单条排除）
class ImplicitLibraryMatch {
  final PromptComboEntry? entry;
  final PromptLibrarySeriesGroup? series;

  const ImplicitLibraryMatch.entry(PromptComboEntry this.entry) : series = null;

  const ImplicitLibraryMatch.series(PromptLibrarySeriesGroup this.series)
    : entry = null;

  bool get isSeries => series != null;

  String get key =>
      isSeries ? 'series:${series!.name.toLowerCase()}' : 'entry:${entry!.id}';

  String get displayTitle => isSeries ? series!.name : entry!.title;
}

/// 构造系列提及令牌主体 (`系列:名称`)
String formatSeriesMentionToken(String seriesName) {
  final safe = seriesName.trim().replaceAll('[', '(').replaceAll(']', ')');
  return '$kSeriesMentionPrefix$safe';
}

/// 将系列名格式化为标准提及标记 `@[系列:名称]`
String formatSeriesMention(String seriesName) =>
    formatCharacterMention(formatSeriesMentionToken(seriesName));

/// 从提及令牌中提取系列名（识别 `系列:` 或 `series:` 前缀，非系列令牌返回 null）
String? extractSeriesNameFromMentionToken(String token) {
  final trimmed = token.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith(kSeriesMentionPrefix)) {
    final name = trimmed.substring(kSeriesMentionPrefix.length).trim();
    return name.isNotEmpty ? name : null;
  }
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('series:')) {
    final name = trimmed.substring('series:'.length).trim();
    return name.isNotEmpty ? name : null;
  }
  if (trimmed.startsWith('系列：')) {
    final name = trimmed.substring('系列：'.length).trim();
    return name.isNotEmpty ? name : null;
  }
  return null;
}

/// 预编译的隐式别名匹配器（避免每次击键重复构造 RegExp 或反复小写化）
class _CompiledImplicitAlias {
  final String lowerAlias;
  final RegExp? asciiRegex;
  final int length;

  const _CompiledImplicitAlias({
    required this.lowerAlias,
    required this.asciiRegex,
    required this.length,
  });

  static _CompiledImplicitAlias? tryCompile(String alias) {
    final trimmed = alias.trim();
    if (trimmed.isEmpty) return null;
    final ascii = _isAsciiOnly(trimmed);
    if (ascii && trimmed.length < 3) return null;
    if (!ascii && trimmed.length < 2) return null;
    final lowerAlias = trimmed.toLowerCase();
    return _CompiledImplicitAlias(
      lowerAlias: lowerAlias,
      asciiRegex: ascii
          ? RegExp(
              '(?<![a-z0-9_])${RegExp.escape(lowerAlias)}(?![a-z0-9_])',
              caseSensitive: false,
            )
          : null,
      length: trimmed.length,
    );
  }

  bool matches(String lowerText) {
    final re = asciiRegex;
    return re != null ? re.hasMatch(lowerText) : lowerText.contains(lowerAlias);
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

class _IndexedCharacterAlias {
  final PromptComboEntry entry;
  final _CompiledImplicitAlias matcher;

  const _IndexedCharacterAlias({required this.entry, required this.matcher});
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
  final List<_IndexedCharacterAlias> _characterAliases;

  factory PromptLibraryMentionIndex(List<PromptComboEntry> entries) {
    final frozenEntries = List<PromptComboEntry>.unmodifiable(entries);

    final charByExact = <String, PromptComboEntry>{};
    final charByLower = <String, PromptComboEntry>{};
    final charByNorm = <String, PromptComboEntry>{};
    final anyByExact = <String, PromptComboEntry>{};
    final anyByLower = <String, PromptComboEntry>{};
    final anyByNorm = <String, PromptComboEntry>{};

    final categories = <String>[];
    final seenCategories = <String>{};

    final seriesDisplayNames = <String, String>{};
    final seriesBucketsByLower = <String, List<PromptComboEntry>>{};
    final seriesSearchableBuckets = <String, List<_SearchableEntry>>{};
    final seriesBucketsByNorm = <String, List<PromptComboEntry>>{};

    final searchableEntries = <_SearchableEntry>[];
    final searchableByCategory = <String, List<_SearchableEntry>>{};
    final characterAliases = <_IndexedCharacterAlias>[];

    for (final e in frozenEntries) {
      final trimmedTitle = e.title.trim();
      if (trimmedTitle.isNotEmpty) {
        final lowerTitle = trimmedTitle.toLowerCase();
        final normTitle = _normalizedMentionKey(trimmedTitle);
        if (e.isCharacter) {
          charByExact.putIfAbsent(trimmedTitle, () => e);
          charByLower.putIfAbsent(lowerTitle, () => e);
          charByNorm.putIfAbsent(normTitle, () => e);
        }
        anyByExact.putIfAbsent(trimmedTitle, () => e);
        anyByLower.putIfAbsent(lowerTitle, () => e);
        anyByNorm.putIfAbsent(normTitle, () => e);
      }

      final searchable = _SearchableEntry(e);
      searchableEntries.add(searchable);

      if (searchable.categoryTrimmed.isNotEmpty) {
        if (seenCategories.add(searchable.categoryTrimmed)) {
          categories.add(searchable.categoryTrimmed);
        }
        searchableByCategory
            .putIfAbsent(searchable.categoryTrimmed, () => <_SearchableEntry>[])
            .add(searchable);
      }

      final rawSeries = e.series.trim();
      if (rawSeries.isNotEmpty) {
        final lowerSeriesKey = rawSeries.toLowerCase();
        seriesDisplayNames.putIfAbsent(lowerSeriesKey, () => rawSeries);
        seriesBucketsByLower
            .putIfAbsent(lowerSeriesKey, () => <PromptComboEntry>[])
            .add(e);
        seriesSearchableBuckets
            .putIfAbsent(lowerSeriesKey, () => <_SearchableEntry>[])
            .add(searchable);

        final normSeriesKey = _normalizedMentionKey(rawSeries);
        if (normSeriesKey.isNotEmpty) {
          seriesBucketsByNorm
              .putIfAbsent(normSeriesKey, () => <PromptComboEntry>[])
              .add(e);
        }
      }

      if (e.isCharacter) {
        for (final alias in _candidateAliasesForTitle(e.title)) {
          final compiled = _CompiledImplicitAlias.tryCompile(alias);
          if (compiled != null) {
            characterAliases.add(
              _IndexedCharacterAlias(entry: e, matcher: compiled),
            );
          }
        }
      }
    }

    final seriesGroups = <PromptLibrarySeriesGroup>[
      for (final kv in seriesBucketsByLower.entries)
        PromptLibrarySeriesGroup(
          name: seriesDisplayNames[kv.key]!,
          entries: List<PromptComboEntry>.unmodifiable(kv.value),
        ),
    ];
    seriesGroups.sort((a, b) {
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      final countCmp = b.count.compareTo(a.count);
      if (countCmp != 0) return countCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    final frozenSeriesGroups = List<PromptLibrarySeriesGroup>.unmodifiable(
      seriesGroups,
    );

    final searchableSeries = List<_SearchableSeriesGroup>.unmodifiable([
      for (final group in frozenSeriesGroups)
        _SearchableSeriesGroup(
          group: group,
          nameLower: group.name.toLowerCase(),
          entries: List<_SearchableEntry>.unmodifiable(
            seriesSearchableBuckets[group.name.toLowerCase()] ?? const [],
          ),
        ),
    ]);

    final frozenSeriesEntriesByLower =
        Map<String, List<PromptComboEntry>>.unmodifiable({
          for (final kv in seriesBucketsByLower.entries)
            kv.key: List<PromptComboEntry>.unmodifiable(kv.value),
        });

    final frozenSeriesEntriesByNorm = <String, List<PromptComboEntry>>{};
    final frozenSeriesGroupByNorm = <String, PromptLibrarySeriesGroup>{};
    for (final kv in seriesBucketsByNorm.entries) {
      final members = List<PromptComboEntry>.unmodifiable(kv.value);
      frozenSeriesEntriesByNorm[kv.key] = members;
      frozenSeriesGroupByNorm[kv.key] = PromptLibrarySeriesGroup(
        name: members.first.series.trim(),
        entries: members,
      );
    }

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
          matcher: _CompiledImplicitAlias.tryCompile(group.name),
        ),
    ]);

    characterAliases.sort(
      (a, b) => b.matcher.length.compareTo(a.matcher.length),
    );

    return PromptLibraryMentionIndex._(
      entries: frozenEntries,
      seriesGroups: frozenSeriesGroups,
      multiEntrySeries: frozenMultiEntrySeries,
      categories: List<String>.unmodifiable(categories),
      hasMultiEntrySeries: frozenMultiEntrySeries.isNotEmpty,
      charByExactTitle: Map<String, PromptComboEntry>.unmodifiable(charByExact),
      charByLowerTitle: Map<String, PromptComboEntry>.unmodifiable(charByLower),
      charByNormTitle: Map<String, PromptComboEntry>.unmodifiable(charByNorm),
      anyByExactTitle: Map<String, PromptComboEntry>.unmodifiable(anyByExact),
      anyByLowerTitle: Map<String, PromptComboEntry>.unmodifiable(anyByLower),
      anyByNormTitle: Map<String, PromptComboEntry>.unmodifiable(anyByNorm),
      seriesEntriesByLowerKey: frozenSeriesEntriesByLower,
      seriesEntriesByNormKey: Map<String, List<PromptComboEntry>>.unmodifiable(
        frozenSeriesEntriesByNorm,
      ),
      seriesGroupByNormKey: Map<String, PromptLibrarySeriesGroup>.unmodifiable(
        frozenSeriesGroupByNorm,
      ),
      searchableEntries: List<_SearchableEntry>.unmodifiable(searchableEntries),
      searchableEntriesByCategory:
          Map<String, List<_SearchableEntry>>.unmodifiable({
            for (final kv in searchableByCategory.entries)
              kv.key: List<_SearchableEntry>.unmodifiable(kv.value),
          }),
      searchableSeries: searchableSeries,
      multiEntrySeriesMatchers: multiEntryMatchers,
      characterAliases: List<_IndexedCharacterAlias>.unmodifiable(
        characterAliases,
      ),
    );
  }

  const PromptLibraryMentionIndex._({
    required this.entries,
    required this.seriesGroups,
    required this.multiEntrySeries,
    required this.categories,
    required this.hasMultiEntrySeries,
    required Map<String, PromptComboEntry> charByExactTitle,
    required Map<String, PromptComboEntry> charByLowerTitle,
    required Map<String, PromptComboEntry> charByNormTitle,
    required Map<String, PromptComboEntry> anyByExactTitle,
    required Map<String, PromptComboEntry> anyByLowerTitle,
    required Map<String, PromptComboEntry> anyByNormTitle,
    required Map<String, List<PromptComboEntry>> seriesEntriesByLowerKey,
    required Map<String, List<PromptComboEntry>> seriesEntriesByNormKey,
    required Map<String, PromptLibrarySeriesGroup> seriesGroupByNormKey,
    required List<_SearchableEntry> searchableEntries,
    required Map<String, List<_SearchableEntry>> searchableEntriesByCategory,
    required List<_SearchableSeriesGroup> searchableSeries,
    required List<_IndexedSeriesMatcher> multiEntrySeriesMatchers,
    required List<_IndexedCharacterAlias> characterAliases,
  }) : _charByExactTitle = charByExactTitle,
       _charByLowerTitle = charByLowerTitle,
       _charByNormTitle = charByNormTitle,
       _anyByExactTitle = anyByExactTitle,
       _anyByLowerTitle = anyByLowerTitle,
       _anyByNormTitle = anyByNormTitle,
       _seriesEntriesByLowerKey = seriesEntriesByLowerKey,
       _seriesEntriesByNormKey = seriesEntriesByNormKey,
       _seriesGroupByNormKey = seriesGroupByNormKey,
       _searchableEntries = searchableEntries,
       _searchableEntriesByCategory = searchableEntriesByCategory,
       _searchableSeries = searchableSeries,
       _multiEntrySeriesMatchers = multiEntrySeriesMatchers,
       _characterAliases = characterAliases;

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

    final scored = <(MentionSuggestionItem item, int score, int order)>[];
    var orderCounter = 0;

    if (filterCat == null) {
      for (final s in _searchableSeries) {
        final group = s.group;
        if (!forceSeriesOnly && effectiveQuery.isEmpty && group.count < 2) {
          continue;
        }
        var score = 0;
        if (effectiveQuery.isEmpty) {
          score = group.isFavorite ? 920 : 880;
        } else if (s.nameLower == effectiveQuery) {
          score = 1150;
        } else if (s.nameLower.startsWith(effectiveQuery)) {
          score = 940;
        } else if (s.nameLower.contains(effectiveQuery)) {
          score = 640;
        } else if (s.entries.any(
          (e) =>
              e.titleLower.contains(effectiveQuery) ||
              e.tagsLower.any((t) => t.contains(effectiveQuery)),
        )) {
          score = 480;
        }
        if (score > 0) {
          scored.add((
            MentionSuggestionItem.series(group),
            score,
            orderCounter++,
          ));
        }
      }
    }

    if (!forceSeriesOnly) {
      final pool = filterCat == null
          ? _searchableEntries
          : (_searchableEntriesByCategory[filterCat] ?? const []);

      for (final s in pool) {
        final e = s.entry;
        var score = 0;
        if (effectiveQuery.isEmpty) {
          score = (e.isFavorite ? 820 : 740) + (e.isCharacter ? 40 : 0);
        } else if (s.titleLower == effectiveQuery) {
          score = 1100;
        } else if (s.titleLower.startsWith(effectiveQuery)) {
          score = 860;
        } else if (s.seriesLower.isNotEmpty &&
            s.seriesLower == effectiveQuery) {
          score = 820;
        } else if (s.seriesLower.isNotEmpty &&
            s.seriesLower.startsWith(effectiveQuery)) {
          score = 760;
        } else if (s.tagsLower.any((t) => t == effectiveQuery)) {
          score = 720;
        } else if (s.tagsLower.any((t) => t.startsWith(effectiveQuery))) {
          score = 620;
        } else if (s.titleLower.contains(effectiveQuery)) {
          score = 540;
        } else if (s.seriesLower.isNotEmpty &&
            s.seriesLower.contains(effectiveQuery)) {
          score = 490;
        } else if (s.tagsLower.any((t) => t.contains(effectiveQuery))) {
          score = 420;
        } else if (s.categoryLower.contains(effectiveQuery)) {
          score = 320;
        } else if (s.promptLower.contains(effectiveQuery)) {
          score = 220;
        }
        if (score > 0) {
          scored.add((MentionSuggestionItem.entry(e), score, orderCounter++));
        }
      }
    }

    scored.sort((a, b) {
      final scoreCmp = b.$2.compareTo(a.$2);
      if (scoreCmp != 0) return scoreCmp;
      return a.$3.compareTo(b.$3);
    });

    final result = scored.map((e) => e.$1).toList(growable: false);
    return result.length > limit ? result.sublist(0, limit) : result;
  }

  /// 使用预编译正则与预排序系列/别名表执行隐式词库关联预览（零击键正则编译）
  List<ImplicitLibraryMatch> previewImplicitLibraryMatches(
    String text, {
    Set<String> suppressedKeys = const {},
  }) {
    final trimmedText = text.trim();
    if (trimmedText.isEmpty || entries.isEmpty) return const [];

    final explicitEntryIds = <String>{};
    final explicitSeriesKeys = <String>{};

    void collectExplicitToken(String token) {
      final seriesGroup = findSeriesGroupByMentionToken(token);
      if (seriesGroup != null) {
        explicitSeriesKeys.add(seriesGroup.name.toLowerCase());
        for (final member in seriesGroup.entries) {
          explicitEntryIds.add(member.id);
        }
        return;
      }
      final found = findEntryByMentionToken(token);
      if (found != null) {
        explicitEntryIds.add(found.id);
        if (found.hasSeries) {
          explicitSeriesKeys.add(found.series.trim().toLowerCase());
        }
      }
    }

    for (final match in bracketMentionRegex.allMatches(trimmedText)) {
      final token = match.group(1);
      if (token != null) collectExplicitToken(token);
    }
    for (final match in _bareMentionRegex.allMatches(trimmedText)) {
      final token = match.group(1);
      if (token != null) collectExplicitToken(token);
    }

    final proseOnly = trimmedText
        .replaceAll(bracketMentionRegex, ' ')
        .toLowerCase();
    if (proseOnly.trim().isEmpty) return const [];

    final results = <ImplicitLibraryMatch>[];
    final coveredIds = Set<String>.from(explicitEntryIds);
    final coveredSeriesKeys = Set<String>.from(explicitSeriesKeys);

    for (final item in _multiEntrySeriesMatchers) {
      if (results.length >= 5) break;
      final sKey = item.lowerKey;
      if (coveredSeriesKeys.contains(sKey)) continue;
      final group = item.group;
      final matchKey = 'series:$sKey';
      if (suppressedKeys.contains(matchKey)) {
        coveredSeriesKeys.add(sKey);
        for (final m in group.entries) {
          coveredIds.add(m.id);
        }
        continue;
      }
      final matcher = item.matcher;
      if (matcher != null && matcher.matches(proseOnly)) {
        coveredSeriesKeys.add(sKey);
        for (final m in group.entries) {
          coveredIds.add(m.id);
        }
        results.add(ImplicitLibraryMatch.series(group));
      }
    }

    for (final pair in _characterAliases) {
      if (results.length >= 5) break;
      if (coveredIds.contains(pair.entry.id)) continue;
      final matchKey = 'entry:${pair.entry.id}';
      if (suppressedKeys.contains(matchKey)) {
        coveredIds.add(pair.entry.id);
        continue;
      }
      if (pair.matcher.matches(proseOnly)) {
        coveredIds.add(pair.entry.id);
        results.add(ImplicitLibraryMatch.entry(pair.entry));
      }
    }

    return results;
  }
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

  groups.sort((a, b) {
    if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
    final countCmp = b.count.compareTo(a.count);
    if (countCmp != 0) return countCmp;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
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

/// 将角色标题格式化为标准提及标记 `@[标题]`（规避中括号冲突）
String formatCharacterMention(String title) {
  final safe = title.trim().replaceAll('[', '(').replaceAll(']', ')');
  return '@[$safe]';
}

String _normalizedMentionKey(String title) =>
    title.trim().replaceAll('[', '(').replaceAll(']', ')').toLowerCase();

/// 从光标位置提取正在输入中的 `@查询`（无命中或光标前在邮箱/空格后则返回 null）
ActiveCharacterMention? extractActiveCharacterMention(String text, int cursor) {
  if (cursor < 1 || cursor > text.length) return null;

  var atIndex = -1;
  for (var i = cursor - 1; i >= 0; i--) {
    final ch = text[i];
    if (ch == '@') {
      atIndex = i;
      break;
    }
    if (ch == ' ' ||
        ch == '\n' ||
        ch == '\t' ||
        ch == '\r' ||
        ch == '[' ||
        ch == ']' ||
        (ch.codeUnitAt(0) >= 0xE000 && ch.codeUnitAt(0) <= 0xF8FF)) {
      return null;
    }
  }

  if (atIndex == -1) return null;
  if (atIndex > 0) {
    final prev = text[atIndex - 1];
    if (RegExp(r'[A-Za-z0-9_.]').hasMatch(prev)) {
      return null;
    }
  }

  return ActiveCharacterMention(
    atIndex: atIndex,
    cursorOffset: cursor,
    query: text.substring(atIndex + 1, cursor),
  );
}

/// 解析指定条目的关联条目（默认仅解析单向显式出链 linkedEntryIds，避免角色被大量服装反链撑爆；
/// 如确需包含其他条目指向本条目的反链，可传 [includeIncoming] 为 true）
List<PromptComboEntry> resolveLinkedLibraryEntries(
  PromptComboEntry target,
  List<PromptComboEntry> allEntries, {
  bool includeIncoming = false,
}) {
  if (allEntries.isEmpty) return const [];
  final byId = <String, PromptComboEntry>{
    for (final e in allEntries)
      if (e.id.isNotEmpty) e.id: e,
  };
  final result = <PromptComboEntry>[];
  final seen = <String>{target.id};

  for (final id in target.linkedEntryIds) {
    final found = byId[id];
    if (found != null && seen.add(found.id)) {
      result.add(found);
    }
  }
  if (includeIncoming) {
    for (final other in allEntries) {
      if (other.id == target.id) continue;
      if (other.linkedEntryIds.contains(target.id) && seen.add(other.id)) {
        result.add(other);
      }
    }
  }
  return result;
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
      ..sort((a, b) {
        if (a.isFavorite != b.isFavorite) {
          return a.isFavorite ? -1 : 1;
        }
        if (!charactersOnly && a.isCharacter != b.isCharacter) {
          return a.isCharacter ? -1 : 1;
        }
        return 0;
      });
    return sorted.length > limit ? sorted.sublist(0, limit) : sorted;
  }

  final scored = <(PromptComboEntry entry, int score, int order)>[];
  for (var i = 0; i < pool.length; i++) {
    final e = pool[i];
    final titleLower = e.title.toLowerCase();
    final seriesLower = e.series.trim().toLowerCase();
    final promptLower = e.prompt.toLowerCase();
    final catLower = e.category.toLowerCase();
    var score = 0;
    if (titleLower == q) {
      score = 1000;
    } else if (titleLower.startsWith(q)) {
      score = 800;
    } else if (seriesLower.isNotEmpty && seriesLower == q) {
      score = 780;
    } else if (seriesLower.isNotEmpty && seriesLower.startsWith(q)) {
      score = 720;
    } else if (e.tags.any((t) => t.toLowerCase() == q)) {
      score = 700;
    } else if (e.tags.any((t) => t.toLowerCase().startsWith(q))) {
      score = 600;
    } else if (titleLower.contains(q)) {
      score = 500;
    } else if (seriesLower.isNotEmpty && seriesLower.contains(q)) {
      score = 460;
    } else if (e.tags.any((t) => t.toLowerCase().contains(q))) {
      score = 400;
    } else if (!charactersOnly && catLower.contains(q)) {
      score = 300;
    } else if (promptLower.contains(q)) {
      score = 200;
    }

    if (score > 0) {
      scored.add((e, score, i));
    }
  }

  scored.sort((a, b) {
    final scoreCmp = b.$2.compareTo(a.$2);
    if (scoreCmp != 0) return scoreCmp;
    if (a.$1.isFavorite != b.$1.isFavorite) {
      return a.$1.isFavorite ? -1 : 1;
    }
    if (!charactersOnly && a.$1.isCharacter != b.$1.isCharacter) {
      return a.$1.isCharacter ? -1 : 1;
    }
    return a.$3.compareTo(b.$3);
  });

  final result = scored.map((item) => item.$1).toList(growable: false);
  return result.length > limit ? result.sublist(0, limit) : result;
}

/// 分类筛选哨兵：仅查看系列
const String kMentionFilterSeries = '__series__';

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

  final rawQuery = query.trim();
  final seriesPrefixQuery = extractSeriesNameFromMentionToken(rawQuery);
  final forceSeriesOnly =
      categoryFilter == kMentionFilterSeries || seriesPrefixQuery != null;
  final effectiveQuery = (seriesPrefixQuery ?? rawQuery).trim().toLowerCase();

  final allSeries = groupEntriesBySeries(entries);
  final filterCat =
      (categoryFilter != null &&
          categoryFilter.isNotEmpty &&
          categoryFilter != '全部' &&
          categoryFilter != kMentionFilterSeries)
      ? categoryFilter
      : null;

  final scored = <(MentionSuggestionItem item, int score, int order)>[];
  var orderCounter = 0;

  // 1. 匹配系列（仅在全部或系列筛选下展示，且至少包含 2 个条目或显式命中系列名）
  if (filterCat == null) {
    for (final group in allSeries) {
      if (!forceSeriesOnly && effectiveQuery.isEmpty && group.count < 2) {
        continue;
      }
      final nameLower = group.name.toLowerCase();
      var score = 0;
      if (effectiveQuery.isEmpty) {
        score = group.isFavorite ? 920 : 880;
      } else if (nameLower == effectiveQuery) {
        score = 1150;
      } else if (nameLower.startsWith(effectiveQuery)) {
        score = 940;
      } else if (nameLower.contains(effectiveQuery)) {
        score = 640;
      } else if (group.entries.any(
        (e) =>
            e.title.toLowerCase().contains(effectiveQuery) ||
            e.tags.any((t) => t.toLowerCase().contains(effectiveQuery)),
      )) {
        score = 480;
      }
      if (score > 0) {
        scored.add((
          MentionSuggestionItem.series(group),
          score,
          orderCounter++,
        ));
      }
    }
  }

  // 2. 匹配单条词库条目
  if (!forceSeriesOnly) {
    final pool = filterCat == null
        ? entries
        : entries
              .where((e) => e.category.trim() == filterCat)
              .toList(growable: false);

    for (final e in pool) {
      final titleLower = e.title.toLowerCase();
      final seriesLower = e.series.trim().toLowerCase();
      final promptLower = e.prompt.toLowerCase();
      final catLower = e.category.toLowerCase();
      var score = 0;
      if (effectiveQuery.isEmpty) {
        score = (e.isFavorite ? 820 : 740) + (e.isCharacter ? 40 : 0);
      } else if (titleLower == effectiveQuery) {
        score = 1100;
      } else if (titleLower.startsWith(effectiveQuery)) {
        score = 860;
      } else if (seriesLower.isNotEmpty && seriesLower == effectiveQuery) {
        score = 820;
      } else if (seriesLower.isNotEmpty &&
          seriesLower.startsWith(effectiveQuery)) {
        score = 760;
      } else if (e.tags.any((t) => t.toLowerCase() == effectiveQuery)) {
        score = 720;
      } else if (e.tags.any(
        (t) => t.toLowerCase().startsWith(effectiveQuery),
      )) {
        score = 620;
      } else if (titleLower.contains(effectiveQuery)) {
        score = 540;
      } else if (seriesLower.isNotEmpty &&
          seriesLower.contains(effectiveQuery)) {
        score = 490;
      } else if (e.tags.any((t) => t.toLowerCase().contains(effectiveQuery))) {
        score = 420;
      } else if (catLower.contains(effectiveQuery)) {
        score = 320;
      } else if (promptLower.contains(effectiveQuery)) {
        score = 220;
      }
      if (score > 0) {
        scored.add((MentionSuggestionItem.entry(e), score, orderCounter++));
      }
    }
  }

  scored.sort((a, b) {
    final scoreCmp = b.$2.compareTo(a.$2);
    if (scoreCmp != 0) return scoreCmp;
    return a.$3.compareTo(b.$3);
  });

  final result = scored.map((e) => e.$1).toList(growable: false);
  return result.length > limit ? result.sublist(0, limit) : result;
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

/// 匹配显式 `@[标题]` 词库条目提及的正则表达式
final RegExp bracketMentionRegex = RegExp(r'@\[([^\[\]\r\n]+)\]');
final RegExp _bareMentionRegex = RegExp(
  r'(?<![A-Za-z0-9_.])@([^\s@,\[\]，。！？；：]+)',
);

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

/// 提取消息中已显式 `@[标题]` 引用的词库条目列表（全部分类，按出现顺序去重）
List<PromptComboEntry> extractLinkedCharacters(
  String text,
  List<PromptComboEntry> entries,
) {
  if (text.isEmpty || entries.isEmpty) return const [];

  final result = <PromptComboEntry>[];
  final seenIds = <String>{};
  for (final match in bracketMentionRegex.allMatches(text)) {
    final token = match.group(1);
    if (token == null) continue;
    final matched = findCharacterByMentionToken(token, entries);
    if (matched != null && seenIds.add(matched.id)) {
      result.add(matched);
    }
  }
  return result;
}

/// 从输入文本中移除指定角色的 `@[标题]` 引用并清理多余空白
String removeCharacterMention(String text, PromptComboEntry entry) {
  final targetKey = _normalizedMentionKey(entry.title);
  var updated = text.replaceAllMapped(bracketMentionRegex, (match) {
    final token = match.group(1) ?? '';
    return _normalizedMentionKey(token) == targetKey ? '' : match.group(0)!;
  });
  updated = updated
      .replaceAll(RegExp(r' {2,}'), ' ')
      .replaceAll(RegExp(r'^ +| +$', multiLine: true), '')
      .trim();
  return updated;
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

/// 提取用户消息中未显式 `@` 引用、但正文通过名称/系列名自动隐式关联到的词库项
/// （同时供输入栏实时预览与 [resolveLibraryCharactersForMessage] 共用，保证前后端完全一致）。
List<ImplicitLibraryMatch> previewImplicitLibraryMatches(
  String text,
  List<PromptComboEntry> entries, {
  Set<String> suppressedKeys = const {},
  PromptLibraryMentionIndex? index,
}) {
  if (index != null) {
    return index.previewImplicitLibraryMatches(
      text,
      suppressedKeys: suppressedKeys,
    );
  }
  final trimmedText = text.trim();
  if (trimmedText.isEmpty || entries.isEmpty) return const [];

  final explicitEntryIds = <String>{};
  final explicitSeriesKeys = <String>{};

  void collectExplicitToken(String token) {
    final seriesGroup = findSeriesGroupByMentionToken(token, entries);
    if (seriesGroup != null) {
      explicitSeriesKeys.add(seriesGroup.name.toLowerCase());
      for (final member in seriesGroup.entries) {
        explicitEntryIds.add(member.id);
      }
      return;
    }
    final found = findCharacterByMentionToken(token, entries);
    if (found != null) {
      explicitEntryIds.add(found.id);
      if (found.hasSeries) {
        explicitSeriesKeys.add(found.series.trim().toLowerCase());
      }
    }
  }

  for (final match in bracketMentionRegex.allMatches(trimmedText)) {
    final token = match.group(1);
    if (token != null) collectExplicitToken(token);
  }
  for (final match in _bareMentionRegex.allMatches(trimmedText)) {
    final token = match.group(1);
    if (token != null) collectExplicitToken(token);
  }

  // 去掉显式 @[...] 标记后再做隐式名称扫描，避免显式卡片标题反过来触发其他条目的误匹配
  final proseOnly = trimmedText
      .replaceAll(bracketMentionRegex, ' ')
      .toLowerCase();
  if (proseOnly.trim().isEmpty) return const [];

  final results = <ImplicitLibraryMatch>[];
  final coveredIds = Set<String>.from(explicitEntryIds);
  final coveredSeriesKeys = Set<String>.from(explicitSeriesKeys);

  // 1. 优先匹配含多条形态的系列名（如正文提到“小祈”且词库存在“小祈”系列）
  final multiEntrySeries =
      groupEntriesBySeries(entries).where((g) => g.count >= 2).toList()
        ..sort((a, b) => b.name.length.compareTo(a.name.length));

  for (final group in multiEntrySeries) {
    if (results.length >= 5) break;
    final sKey = group.name.toLowerCase();
    if (coveredSeriesKeys.contains(sKey)) continue;
    final matchKey = 'series:$sKey';
    if (suppressedKeys.contains(matchKey)) {
      coveredSeriesKeys.add(sKey);
      for (final m in group.entries) {
        coveredIds.add(m.id);
      }
      continue;
    }
    if (_matchesImplicitAlias(proseOnly, group.name)) {
      coveredSeriesKeys.add(sKey);
      for (final m in group.entries) {
        coveredIds.add(m.id);
      }
      results.add(ImplicitLibraryMatch.series(group));
    }
  }

  // 2. 匹配未覆盖的单条角色名称及括号别名
  final characters = entries
      .where((e) => e.isCharacter)
      .toList(growable: false);
  final aliasPairs = <({String alias, PromptComboEntry entry})>[];
  for (final c in characters) {
    if (coveredIds.contains(c.id)) continue;
    for (final alias in _candidateAliasesForTitle(c.title)) {
      aliasPairs.add((alias: alias, entry: c));
    }
  }
  aliasPairs.sort((a, b) => b.alias.length.compareTo(a.alias.length));

  for (final pair in aliasPairs) {
    if (results.length >= 5) break;
    if (coveredIds.contains(pair.entry.id)) continue;
    final matchKey = 'entry:${pair.entry.id}';
    if (suppressedKeys.contains(matchKey)) {
      coveredIds.add(pair.entry.id);
      continue;
    }
    if (_matchesImplicitAlias(proseOnly, pair.alias)) {
      coveredIds.add(pair.entry.id);
      results.add(ImplicitLibraryMatch.entry(pair.entry));
    }
  }

  return results;
}

/// 自动解析用户消息中提及的词库条目（显式 `@[标题]` / `@[系列:名称]` / 裸 `@标题` 覆盖全分类 + 隐式名称/系列自动关联），
/// 生成注入 LLM 请求上下文的 `<library_characters>` 块。未命中时返回 null。
String? resolveLibraryCharactersForMessage(
  String text,
  List<PromptComboEntry> entries, {
  String Function(String)? sanitizeText,
  Set<String> suppressedImplicitKeys = const {},
  PromptLibraryMentionIndex? index,
}) {
  final trimmedText = text.trim();
  if (trimmedText.isEmpty || entries.isEmpty) return null;

  final matched = <({PromptComboEntry entry, String via})>[];
  final seenIds = <String>{};

  void addExplicitToken(String token) {
    final seriesGroup = findSeriesGroupByMentionToken(
      token,
      entries,
      index: index,
    );
    if (seriesGroup != null) {
      for (final member in seriesGroup.entries) {
        if (seenIds.add(member.id)) {
          matched.add((entry: member, via: '@系列「${seriesGroup.name}」'));
        }
      }
      return;
    }
    final found = findCharacterByMentionToken(token, entries, index: index);
    if (found != null && seenIds.add(found.id)) {
      matched.add((entry: found, via: '@引用'));
    }
  }

  // 1. 显式 @[标题] / @[系列:名称] 引用 (支持全分类与整个系列)
  for (final match in bracketMentionRegex.allMatches(trimmedText)) {
    final token = match.group(1);
    if (token != null) addExplicitToken(token);
  }

  // 2. 裸 @标题 / @系列:名称 引用 (支持全分类)
  for (final match in _bareMentionRegex.allMatches(trimmedText)) {
    final token = match.group(1);
    if (token != null) addExplicitToken(token);
  }

  // 3. 隐式系列与角色名称自动匹配（与输入栏实时预览共享同一事实源，并遵守用户单次排除集合）
  final implicitMatches = previewImplicitLibraryMatches(
    trimmedText,
    entries,
    suppressedKeys: suppressedImplicitKeys,
    index: index,
  );
  for (final item in implicitMatches) {
    if (item.isSeries) {
      final group = item.series!;
      for (final member in group.entries) {
        if (seenIds.add(member.id)) {
          matched.add((entry: member, via: '系列自动关联「${group.name}」'));
        }
      }
    } else if (item.entry != null) {
      final e = item.entry!;
      if (seenIds.add(e.id)) {
        matched.add((entry: e, via: '名称自动关联'));
      }
    }
  }

  if (matched.isEmpty) return null;

  final sanitize = sanitizeText ?? (s) => s;
  final buffer = StringBuffer()
    ..writeln('<library_characters>')
    ..writeln(
      '已自动关联本地词库中的以下条目，请直接采用其提示词设定（角色条目多角色构图优先写入角色卡，风格条目可写入固定词缀，其他分类可融入主提示词；同系列包含同一角色的不同发型/服装形态或主题成员，请结合用户需求选用合适形态；若用户要求重跑预览图，生图后可调用 prompt_library(action: "set_preview", id: "...", image_index: 0) 更新预览图）：',
    );

  for (final item in matched) {
    final e = item.entry;
    final positive = sanitize(e.prompt).trim();
    final prefix = sanitize(e.prefixPrompt).trim();
    final suffix = sanitize(e.suffixPrompt).trim();
    final negative = sanitize(e.negativePrompt).trim();
    final seriesLabel = e.hasSeries ? ' [系列: ${e.series.trim()}]' : '';
    buffer.writeln(
      '- 标题: ${e.title} [id: ${e.id}] [分类: ${e.category}]$seriesLabel [方式: ${item.via}]',
    );
    if (positive.isNotEmpty) {
      buffer.writeln('  正向提示词: $positive');
    }
    if (e.isStyle && prefix.isNotEmpty) {
      buffer.writeln('  前置词: $prefix');
    }
    if (e.isStyle && suffix.isNotEmpty) {
      buffer.writeln('  后置词: $suffix');
    }
    if (negative.isNotEmpty) {
      buffer.writeln('  负面提示词: $negative');
    }
    if (e.characterPrompts.isNotEmpty) {
      buffer.writeln('  多角色提示词 (${e.characterPrompts.length} 个):');
      for (var i = 0; i < e.characterPrompts.length; i++) {
        final c = e.characterPrompts[i];
        final cName = c.name.trim().isNotEmpty ? c.name.trim() : '角色 ${i + 1}';
        buffer.writeln('    * [$cName]: ${sanitize(c.prompt).trim()}');
        if (c.negativePrompt.trim().isNotEmpty) {
          buffer.writeln('      负面词: ${sanitize(c.negativePrompt).trim()}');
        }
      }
    }
    if (e.tags.isNotEmpty) {
      buffer.writeln('  标签: ${e.tags.join(', ')}');
    }
    if (e.hasSeries) {
      final siblings = resolveSeriesSiblings(
        e,
        entries,
        index: index,
      ).where((s) => !seenIds.contains(s.id)).toList(growable: false);
      if (siblings.isNotEmpty) {
        final sibSummary = siblings
            .map((s) => '${s.title} (${s.category}, id: ${s.id})')
            .join('、');
        buffer.writeln('  同系列其他形态/条目: $sibSummary');
      }
    }
    final linked = resolveLinkedLibraryEntries(e, entries);
    if (linked.isNotEmpty) {
      final linkedSummary = linked
          .map((le) => '${le.title} (${le.category}, id: ${le.id})')
          .join('、');
      buffer.writeln('  关联词库条目: $linkedSummary');
    }
    if (e.hasReferenceGuides) {
      final refSummary = <String>[
        if (e.preciseReferences.isNotEmpty)
          '精准参考 ${e.preciseReferences.length} 张 (${e.preciseReferences.map((r) => r.type.id).join('/')})',
        if (e.vibeReferences.isNotEmpty) 'Vibe ${e.vibeReferences.length} 条',
      ].join(' + ');
      buffer.writeln(
        '  已关联参考图: $refSummary（如需挂载到工作台参考栏，可调用 reference_guides(action: "add_from_library", entry_id: "${e.id}")）',
      );
    }
  }

  buffer.write('</library_characters>');
  return buffer.toString();
}
