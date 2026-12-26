part of '../prompt_library_mention.dart';

class _MentionIndexAccumulator {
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
  final characterAliases = <_ImplicitCharacterAlias>[];

  /// 通用描述词集合（见 [resolveGenericImplicitAliases]），决定别名是否要求独立出现
  final Set<String> genericAliases;

  _MentionIndexAccumulator({required this.genericAliases});

  void addEntry(PromptComboEntry entry) {
    _indexTitles(entry);
    final searchable = _SearchableEntry(entry);
    searchableEntries.add(searchable);
    _indexCategory(searchable);
    _indexSeries(entry, searchable);
    _indexCharacterAliases(entry);
  }

  void _indexTitles(PromptComboEntry entry) {
    final trimmedTitle = entry.title.trim();
    if (trimmedTitle.isEmpty) return;
    final lowerTitle = trimmedTitle.toLowerCase();
    final normTitle = _normalizedMentionKey(trimmedTitle);
    if (entry.isCharacter) {
      charByExact.putIfAbsent(trimmedTitle, () => entry);
      charByLower.putIfAbsent(lowerTitle, () => entry);
      charByNorm.putIfAbsent(normTitle, () => entry);
    }
    anyByExact.putIfAbsent(trimmedTitle, () => entry);
    anyByLower.putIfAbsent(lowerTitle, () => entry);
    anyByNorm.putIfAbsent(normTitle, () => entry);
  }

  void _indexCategory(_SearchableEntry searchable) {
    if (searchable.categoryTrimmed.isEmpty) return;
    if (seenCategories.add(searchable.categoryTrimmed)) {
      categories.add(searchable.categoryTrimmed);
    }
    searchableByCategory
        .putIfAbsent(searchable.categoryTrimmed, () => <_SearchableEntry>[])
        .add(searchable);
  }

  void _indexSeries(PromptComboEntry entry, _SearchableEntry searchable) {
    final rawSeries = entry.series.trim();
    if (rawSeries.isEmpty) return;
    final lowerSeriesKey = rawSeries.toLowerCase();
    seriesDisplayNames.putIfAbsent(lowerSeriesKey, () => rawSeries);
    seriesBucketsByLower
        .putIfAbsent(lowerSeriesKey, () => <PromptComboEntry>[])
        .add(entry);
    seriesSearchableBuckets
        .putIfAbsent(lowerSeriesKey, () => <_SearchableEntry>[])
        .add(searchable);

    final normSeriesKey = _normalizedMentionKey(rawSeries);
    if (normSeriesKey.isNotEmpty) {
      seriesBucketsByNorm
          .putIfAbsent(normSeriesKey, () => <PromptComboEntry>[])
          .add(entry);
    }
  }

  void _indexCharacterAliases(PromptComboEntry entry) {
    if (!entry.isCharacter) return;
    characterAliases.addAll(
      _buildImplicitCharacterAliases(
        entry,
        genericAliases: genericAliases,
        compile: (alias, {required ImplicitAliasMatchTier tier}) {
          final compiled = _CompiledImplicitAlias.tryCompile(alias, tier: tier);
          return compiled?.matches;
        },
      ),
    );
  }
}

List<PromptLibrarySeriesGroup> _buildSortedSeriesGroups(
  Map<String, List<PromptComboEntry>> seriesBucketsByLower,
  Map<String, String> seriesDisplayNames,
) {
  final seriesGroups = <PromptLibrarySeriesGroup>[
    for (final kv in seriesBucketsByLower.entries)
      PromptLibrarySeriesGroup(
        name: seriesDisplayNames[kv.key]!,
        entries: List<PromptComboEntry>.unmodifiable(kv.value),
      ),
  ];
  seriesGroups.sort(_compareSeriesGroups);
  return List<PromptLibrarySeriesGroup>.unmodifiable(seriesGroups);
}

({
  Map<String, List<PromptComboEntry>> entriesByNorm,
  Map<String, PromptLibrarySeriesGroup> groupsByNorm,
})
_freezeNormalizedSeriesMaps(
  Map<String, List<PromptComboEntry>> seriesBucketsByNorm,
) {
  final entriesByNorm = <String, List<PromptComboEntry>>{};
  final groupsByNorm = <String, PromptLibrarySeriesGroup>{};
  for (final kv in seriesBucketsByNorm.entries) {
    final members = List<PromptComboEntry>.unmodifiable(kv.value);
    entriesByNorm[kv.key] = members;
    groupsByNorm[kv.key] = PromptLibrarySeriesGroup(
      name: members.first.series.trim(),
      entries: members,
    );
  }
  return (
    entriesByNorm: Map<String, List<PromptComboEntry>>.unmodifiable(
      entriesByNorm,
    ),
    groupsByNorm: Map<String, PromptLibrarySeriesGroup>.unmodifiable(
      groupsByNorm,
    ),
  );
}
