part of '../prompt_library_search.dart';

class _EntrySearchIndex {
  final String title;
  final String series;
  final String category;
  final List<String> tags;
  final String prompt;
  final String prefix;
  final String suffix;
  final String negative;
  final List<String> charNames;
  final List<String> charPrompts;

  const _EntrySearchIndex({
    required this.title,
    required this.series,
    required this.category,
    required this.tags,
    required this.prompt,
    required this.prefix,
    required this.suffix,
    required this.negative,
    required this.charNames,
    required this.charPrompts,
  });
}

class _CachedEntryIndex {
  PromptComboEntry sourceEntry;
  final _EntrySearchIndex baseIndex;
  String? translatedZh;
  int translationRevision = -1;

  _CachedEntryIndex({required this.sourceEntry, required this.baseIndex});
}

final Map<String, _CachedEntryIndex> _entryIndexCache =
    <String, _CachedEntryIndex>{};
List<PromptComboEntry>? _lastPrunedEntriesRef;
int _lastPrunedEntriesLength = -1;
int _debugBaseIndexBuildCount = 0;
int _debugTranslationBuildCount = 0;

void _clearSearchIndexCache() {
  _entryIndexCache.clear();
  _lastPrunedEntriesRef = null;
  _lastPrunedEntriesLength = -1;
  _debugBaseIndexBuildCount = 0;
  _debugTranslationBuildCount = 0;
}

void _pruneSearchIndexCacheIfNeeded(List<PromptComboEntry> entries) {
  if (_entryIndexCache.isEmpty) return;
  if (identical(entries, _lastPrunedEntriesRef) &&
      entries.length == _lastPrunedEntriesLength) {
    return;
  }
  final activeIds = <String>{for (final e in entries) e.id};
  _entryIndexCache.removeWhere((id, _) => !activeIds.contains(id));
  _lastPrunedEntriesRef = entries;
  _lastPrunedEntriesLength = entries.length;
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _charactersEqual(
  List<PromptInboxCharacter> a,
  List<PromptInboxCharacter> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].name != b[i].name ||
        a[i].prompt != b[i].prompt ||
        a[i].negativePrompt != b[i].negativePrompt) {
      return false;
    }
  }
  return true;
}

bool _matchesCachedVersion(_CachedEntryIndex cached, PromptComboEntry entry) {
  final prev = cached.sourceEntry;
  if (identical(prev, entry)) return true;
  if (prev.updatedAt != entry.updatedAt ||
      prev.title != entry.title ||
      prev.series != entry.series ||
      prev.category != entry.category ||
      prev.prompt != entry.prompt ||
      prev.prefixPrompt != entry.prefixPrompt ||
      prev.suffixPrompt != entry.suffixPrompt ||
      prev.negativePrompt != entry.negativePrompt ||
      !_stringListsEqual(prev.tags, entry.tags) ||
      !_charactersEqual(prev.characterPrompts, entry.characterPrompts)) {
    return false;
  }
  cached.sourceEntry = entry;
  return true;
}

_CachedEntryIndex _getOrBuildCachedIndex(PromptComboEntry entry) {
  final existing = _entryIndexCache[entry.id];
  if (existing != null && _matchesCachedVersion(existing, entry)) {
    return existing;
  }

  _debugBaseIndexBuildCount++;
  const normalize = PromptLibrarySearchService.normalizeText;
  final baseIndex = _EntrySearchIndex(
    title: normalize(entry.title),
    series: normalize(entry.series),
    category: normalize(entry.category),
    tags: entry.tags
        .map(normalize)
        .where((t) => t.isNotEmpty)
        .toList(growable: false),
    prompt: normalize(entry.prompt),
    prefix: normalize(entry.prefixPrompt),
    suffix: normalize(entry.suffixPrompt),
    negative: normalize(entry.negativePrompt),
    charNames: entry.characterPrompts
        .map((c) => normalize(c.name))
        .where((s) => s.isNotEmpty)
        .toList(growable: false),
    charPrompts: entry.characterPrompts
        .map((c) => normalize('${c.prompt} ${c.negativePrompt}'))
        .where((s) => s.isNotEmpty)
        .toList(growable: false),
  );
  final cached = _CachedEntryIndex(sourceEntry: entry, baseIndex: baseIndex);
  _entryIndexCache[entry.id] = cached;
  return cached;
}

String _buildTranslatedZh(
  PromptComboEntry entry,
  List<String> tagsNorm,
  PromptTagTranslator translator,
) {
  _debugTranslationBuildCount++;
  final translatedTagsBuffer = StringBuffer();
  final rawTags = <String>{
    ...PromptLibrarySearchService.extractPromptTags(entry.prompt),
    ...PromptLibrarySearchService.extractPromptTags(entry.prefixPrompt),
    ...PromptLibrarySearchService.extractPromptTags(entry.suffixPrompt),
    for (final c in entry.characterPrompts)
      ...PromptLibrarySearchService.extractPromptTags(c.prompt),
    for (final t in tagsNorm) t,
  };
  for (final tag in rawTags) {
    if (!_isAsciiOnly(tag)) continue;
    final zh = translator(tag);
    if (zh != null && zh.isNotEmpty) {
      if (translatedTagsBuffer.isNotEmpty) translatedTagsBuffer.write(' ');
      translatedTagsBuffer.write(PromptLibrarySearchService.normalizeText(zh));
    }
  }
  return translatedTagsBuffer.toString();
}

String _resolveTranslatedZh(
  PromptComboEntry entry,
  _CachedEntryIndex cached,
  _ParsedQuery query,
  PromptTagTranslator translator, {
  required bool useDefaultTranslator,
}) {
  if (!query.needsTranslatedZh) return '';
  if (!useDefaultTranslator) {
    return _buildTranslatedZh(entry, cached.baseIndex.tags, translator);
  }
  final dictRevision = TagDictionaryService.instance.revision;
  if (cached.translatedZh != null &&
      cached.translationRevision == dictRevision) {
    return cached.translatedZh!;
  }
  final built = _buildTranslatedZh(entry, cached.baseIndex.tags, translator);
  cached.translatedZh = built;
  cached.translationRevision = dictRevision;
  return built;
}
