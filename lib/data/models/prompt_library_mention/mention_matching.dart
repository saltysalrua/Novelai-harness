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

/// 角色标题隐式别名的种类，决定它在正文中的权重与消歧方式。
enum _ImplicitAliasKind {
  /// 完整标题（如 `xxx (普通)`），命中即视为点名了该条目
  fullTitle,

  /// 主名（括注前的部分，如 `xxx`），命中即视为点名了该条目（可能是任一形态）
  mainName,

  /// 独立成立的括注别名（如 `初音未来 (Hatsune Miku)` 的罗马音 / 外文名），可单独命中
  strongQualifier,

  /// 形态 / 限定词括注（如 `xxx (普通)` 的 `普通`、`xxx (泳装)` 的 `泳装`），
  /// 单独出现过于泛化不得触发关联，仅在主名同时出现时用于在同主名形态间消歧
  weakQualifier,
}

/// 形态词只用于同主名消歧，不参与名称的区间遮蔽。
class _ImplicitCharacterAlias {
  final PromptComboEntry entry;
  final String mainNameLower;
  final _ImplicitAliasKind kind;
  final _CompiledImplicitAlias matcher;

  const _ImplicitCharacterAlias({
    required this.entry,
    required this.mainNameLower,
    required this.kind,
    required this.matcher,
  });
}

bool _containsCjk(String s) =>
    RegExp(r'[\u2E80-\u9FFF\uF900-\uFAFF\uFF00-\uFFEF]').hasMatch(s);

/// 把角色标题拆成 `主名 (括注)` 结构。
///
/// 括注是否为弱限定词的判定：主名与括注同时含 CJK 字符时（`xxx (普通)`、`xxx (泳装)`），
/// 括注视为形态词；主名为外文、括注为中文译名（`Hatsune Miku (初音未来)`）或括注为
/// 罗马音（`初音未来 (Hatsune Miku)`）时，括注视为独立别名。
({String? mainName, String? qualifier, bool qualifierIsWeak})
_parseImplicitTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) {
    return (mainName: null, qualifier: null, qualifierIsWeak: false);
  }

  final openMatch = RegExp(r'[（(]').firstMatch(trimmed);
  if (openMatch == null || openMatch.start == 0) {
    return (mainName: trimmed, qualifier: null, qualifierIsWeak: false);
  }

  final mainName = trimmed.substring(0, openMatch.start).trim();
  final closeIdx = trimmed.indexOf(RegExp(r'[）)]'), openMatch.end);
  final inner = closeIdx > openMatch.end
      ? trimmed.substring(openMatch.end, closeIdx).trim()
      : '';
  final qualifierIsWeak =
      inner.isNotEmpty &&
      mainName.isNotEmpty &&
      _containsCjk(mainName) &&
      _containsCjk(inner);
  return (
    mainName: mainName.isEmpty ? null : mainName,
    qualifier: inner.isEmpty ? null : inner,
    qualifierIsWeak: qualifierIsWeak,
  );
}

List<_ImplicitCharacterAlias> _buildImplicitCharacterAliases(
  PromptComboEntry entry, {
  required Set<String> genericAliases,
}) {
  final parsed = _parseImplicitTitle(entry.title);
  final mainName = parsed.mainName;
  final qualifier = parsed.qualifier;
  final out = <_ImplicitCharacterAlias>[];
  void add(String alias, _ImplicitAliasKind kind) {
    final matcher = _CompiledImplicitAlias.tryCompile(
      alias,
      tier: kind == _ImplicitAliasKind.weakQualifier
          ? ImplicitAliasMatchTier.any
          : aliasImplicitMatchTier(alias, genericAliases),
    );
    if (matcher != null) {
      out.add(
        _ImplicitCharacterAlias(
          entry: entry,
          mainNameLower: (mainName ?? entry.title.trim()).toLowerCase(),
          kind: kind,
          matcher: matcher,
        ),
      );
    }
  }

  add(entry.title, _ImplicitAliasKind.fullTitle);
  if (mainName != null && mainName != entry.title.trim()) {
    add(mainName, _ImplicitAliasKind.mainName);
  }
  if (qualifier != null) {
    add(
      qualifier,
      parsed.qualifierIsWeak
          ? _ImplicitAliasKind.weakQualifier
          : _ImplicitAliasKind.strongQualifier,
    );
  }
  return out;
}

/// 对一组按长度降序的角色别名记录执行隐式扫描：
/// 1. 完整标题 / 主名 / 独立括注命中视为「点名」；
/// 2. 同一主名的多个形态若有点名命中，且正文同时出现了其中某些形态的限定词，则只保留限定词命中的形态；
/// 3. 弱限定词单独出现不触发任何关联。
void _matchImplicitCharacterAliases({
  required String proseOnly,
  required List<_ImplicitCharacterAlias> aliases,
  required Set<String> suppressedKeys,
  required Set<String> coveredIds,
  required List<ImplicitLibraryMatch> results,
}) {
  final namedEntryIds = <String>{};
  final qualifierHitIds = <String>{};
  final mainKeyByEntryId = <String, String>{};

  final occupied = List<int>.filled(proseOnly.length, 0);
  for (final alias in aliases) {
    final id = alias.entry.id;
    if (coveredIds.contains(id) || suppressedKeys.contains('entry:$id')) {
      continue;
    }
    if (alias.kind == _ImplicitAliasKind.weakQualifier) {
      if (proseOnly.contains(alias.matcher.lowerAlias)) qualifierHitIds.add(id);
      continue;
    }
    if (!alias.matcher.matches(proseOnly, occupied: occupied)) continue;
    mainKeyByEntryId.putIfAbsent(id, () => alias.mainNameLower);
    namedEntryIds.add(id);
  }

  if (namedEntryIds.isEmpty) return;

  final formsByMainKey = <String, Set<String>>{};
  for (final id in namedEntryIds) {
    formsByMainKey.putIfAbsent(mainKeyByEntryId[id]!, () => <String>{}).add(id);
  }
  final selectedIds = <String>{};
  for (final forms in formsByMainKey.values) {
    final withQualifier = forms.where(qualifierHitIds.contains);
    if (withQualifier.isNotEmpty) {
      selectedIds.addAll(withQualifier);
    } else {
      selectedIds.addAll(forms);
    }
  }

  final emitted = <String>{};
  for (final alias in aliases) {
    if (results.length >= 5) break;
    final id = alias.entry.id;
    if (!selectedIds.contains(id) || !emitted.add(id)) continue;
    coveredIds.add(id);
    results.add(ImplicitLibraryMatch.entry(alias.entry));
  }
}

bool _isAsciiOnly(String s) {
  for (final unit in s.codeUnits) {
    if (unit >= 128) return false;
  }
  return true;
}

/// 绝不应因正文顺带提到就触发隐式关联的通用描述词（形态 / 服装 / 构图 / 分类等）。
///
/// 这些词几乎只会作为 `角色名 (形态)` 的括注或画风分类名出现，正文里单独写到它们
/// （「画一个普通的女孩」「换成泳装」）并不代表在指代某个词库条目。
const Set<String> kImplicitGenericAliases = {
  '普通',
  '默认',
  '原版',
  '新版',
  '旧版',
  '版本',
  '正装',
  '常服',
  '私服',
  '便服',
  '校服',
  '制服',
  '泳装',
  '礼服',
  '和服',
  '浴衣',
  '冬装',
  '夏装',
  '睡衣',
  '内衣',
  '女仆',
  '战斗',
  '黑化',
  '幼女',
  '少女',
  '少年',
  '成熟',
  '大人',
  '性转',
  '男性',
  '女性',
  '真人',
  '写实',
  '动画',
  '漫画',
  '皮肤',
  '服装',
  '发型',
  '表情',
  '动作',
  '站姿',
  '坐姿',
  '全身',
  '半身',
  '特写',
  '正面',
  '侧面',
  '背面',
  '自定义',
  '其他',
  '系列',
  '角色',
  '画风',
  '场景',
  '风格',
  '单人',
  '双人',
  '多人',
  'default',
  'normal',
  'original',
  'variant',
  'version',
  'swimsuit',
  'uniform',
  'maid',
  'dress',
  'casual',
};

/// 同一括注由至少三个不同主名复用时，按通用修饰词处理。
const int kImplicitGenericEntryThreshold = 3;

/// 每个标题只拆解一次，同一角色的多个形态不重复计数。
Set<String> resolveGenericImplicitAliases(List<PromptComboEntry> entries) {
  final generic = {...kImplicitGenericAliases};
  final owners = <String, Set<String>>{};
  for (final entry in entries) {
    final parsed = _parseImplicitTitle(entry.title);
    final main = parsed.mainName?.toLowerCase();
    final alias = parsed.qualifier?.toLowerCase();
    if (main == null ||
        alias == null ||
        main == alias ||
        generic.contains(alias)) {
      continue;
    }
    final names = owners.putIfAbsent(alias, () => <String>{})..add(main);
    if (names.length >= kImplicitGenericEntryThreshold) {
      generic.add(alias);
      owners.remove(alias);
    }
  }
  return generic;
}

/// 隐式别名在正文中的触发门槛。
enum ImplicitAliasMatchTier {
  /// 直接子串命中即可（三字及以上中文名、外文名）
  any,

  /// 需有右边界出现（后面不是构词的中文字）或在正文中重复出现（两字中文名）
  standalone,

  /// 仅当正文几乎只有这个词时才触发（通用描述词）
  exactOnly,
}

/// 别名的触发门槛：
/// - 通用描述词只会被顺带提到，正文几乎只有它才算指代；
/// - 两字中文名极易嵌在普通词组里（`未来` 之于「未来的计划」、`天然` 之于「天然气」），
///   要求独立出现或重复出现；
/// - 三字及以上的中文名与外文名在中文正文里几乎不会偶然连写出现，允许直接子串命中。
ImplicitAliasMatchTier aliasImplicitMatchTier(
  String alias,
  Set<String> genericAliases,
) {
  final trimmed = alias.trim();
  if (trimmed.isEmpty) return ImplicitAliasMatchTier.exactOnly;
  if (genericAliases.contains(trimmed.toLowerCase())) {
    return ImplicitAliasMatchTier.exactOnly;
  }
  if (!_isAsciiOnly(trimmed) && trimmed.runes.length < 3) {
    return ImplicitAliasMatchTier.standalone;
  }
  return ImplicitAliasMatchTier.any;
}

final RegExp _cjkWordChar = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);
final RegExp _proseNoise = RegExp(r'[\s\p{P}\p{S}]+', unicode: true);

/// 紧跟在名字后面却不构成新词的常用虚词 / 介词（「画小祈在教室」「未来和初音」；
/// 注意不含「的」——「未来的计划」这类复合词正是要排除的误触发），
/// 右邻是这些字时视为名字的右边界，而不是「未来的计划」那种复合词。
const Set<String> _cjkRightBoundaryChars = {
  '了',
  '吧',
  '呢',
  '啊',
  '呀',
  '哦',
  '嘛',
  '吗',
  '啦',
  '和',
  '与',
  '跟',
  '是',
  '也',
  '都',
  '就',
  '才',
  '还',
  '又',
  '再',
  '已',
  '被',
  '把',
  '给',
  '对',
  '向',
  '从',
  '到',
  '不',
  '没',
  '很',
  '太',
  '更',
  '最',
  '别',
  '让',
  '使',
  '像',
  '在',
  '去',
  '来',
  '上',
  '下',
  '里',
  '中',
  '外',
  '前',
  '后',
  '边',
  '时',
  '们',
  '之',
  '或',
  '及',
  '而',
  '并',
  '但',
  '要',
  '会',
  '能',
  '想',
  '请',
  '帮',
  '画',
  '穿',
  '戴',
  '站',
  '坐',
  '躺',
  '看',
  '走',
  '跑',
  '笑',
  '哭',
  '说',
  '道',
  '着',
  '过',
  '得',
  '地',
  '等',
  '暨',
  '同',
  '比',
  '为',
  '以',
  '于',
  '由',
};

/// 只检查相邻的 Unicode 字符，句号、顿号等标点自然形成边界。
bool _hasRightBoundary(String text, int end) {
  if (end >= text.length || _cjkRightBoundaryChars.contains(text[end])) {
    return true;
  }
  return _cjkWordChar.matchAsPrefix(text, end) == null;
}

/// 单独匹配一个已小写化的别名，与系列和角色索引共用门槛。
bool implicitAliasMatchesText(
  String lowerText,
  String lowerAlias, {
  required bool ascii,
  required ImplicitAliasMatchTier tier,
}) {
  final matcher = _CompiledImplicitAlias.tryCompile(
    lowerAlias,
    tier: tier,
    ascii: ascii,
  );
  return matcher != null && matcher.matches(lowerText);
}
