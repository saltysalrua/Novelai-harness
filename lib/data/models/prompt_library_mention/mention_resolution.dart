part of '../prompt_library_mention.dart';

({Set<String> entryIds, Set<String> seriesKeys}) _collectExplicitMentions(
  String trimmedText, {
  required PromptLibrarySeriesGroup? Function(String token) resolveSeries,
  required PromptComboEntry? Function(String token) resolveEntry,
}) {
  final explicitEntryIds = <String>{};
  final explicitSeriesKeys = <String>{};

  void collectExplicitToken(String token) {
    final seriesGroup = resolveSeries(token);
    if (seriesGroup != null) {
      explicitSeriesKeys.add(seriesGroup.name.toLowerCase());
      for (final member in seriesGroup.entries) {
        explicitEntryIds.add(member.id);
      }
      return;
    }
    final found = resolveEntry(token);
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
  return (entryIds: explicitEntryIds, seriesKeys: explicitSeriesKeys);
}

void _markSeriesCovered(
  String seriesKey,
  PromptLibrarySeriesGroup group,
  Set<String> coveredSeriesKeys,
  Set<String> coveredIds,
) {
  coveredSeriesKeys.add(seriesKey);
  for (final m in group.entries) {
    coveredIds.add(m.id);
  }
}

void _collectRawImplicitSeries({
  required List<PromptComboEntry> entries,
  required String proseOnly,
  required Set<String> suppressedKeys,
  required Set<String> coveredIds,
  required Set<String> coveredSeriesKeys,
  required List<ImplicitLibraryMatch> results,
}) {
  final genericAliases = resolveGenericImplicitAliases(entries);
  final multiEntrySeries =
      groupEntriesBySeries(entries).where((g) => g.count >= 2).toList()
        ..sort((a, b) => b.name.length.compareTo(a.name.length));

  for (final group in multiEntrySeries) {
    if (results.length >= 5) break;
    final sKey = group.name.toLowerCase();
    if (coveredSeriesKeys.contains(sKey)) continue;
    if (suppressedKeys.contains('series:$sKey')) {
      _markSeriesCovered(sKey, group, coveredSeriesKeys, coveredIds);
      continue;
    }
    final seriesTier = genericAliases.contains(group.name.trim().toLowerCase())
        ? ImplicitAliasMatchTier.exactOnly
        : ImplicitAliasMatchTier.any;
    if (_compileImplicitAliasMatcher(
          group.name,
          tier: seriesTier,
        )?.call(proseOnly) ??
        false) {
      _markSeriesCovered(sKey, group, coveredSeriesKeys, coveredIds);
      results.add(ImplicitLibraryMatch.series(group));
    }
  }
}

void _collectRawImplicitCharacters({
  required List<PromptComboEntry> entries,
  required String proseOnly,
  required Set<String> suppressedKeys,
  required Set<String> coveredIds,
  required List<ImplicitLibraryMatch> results,
}) {
  final characters = entries
      .where((e) => e.isCharacter)
      .toList(growable: false);
  final genericAliases = resolveGenericImplicitAliases(entries);
  final aliases = <_ImplicitCharacterAlias>[
    for (final c in characters)
      ..._buildImplicitCharacterAliases(
        c,
        genericAliases: genericAliases,
        compile: _compileImplicitAliasMatcher,
      ),
  ];
  aliases.sort((a, b) => b.length.compareTo(a.length));

  _matchImplicitCharacterAliases(
    proseOnly: proseOnly,
    aliases: aliases,
    suppressedKeys: suppressedKeys,
    coveredIds: coveredIds,
    results: results,
  );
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

  final explicit = _collectExplicitMentions(
    trimmedText,
    resolveSeries: (token) => findSeriesGroupByMentionToken(token, entries),
    resolveEntry: (token) => findCharacterByMentionToken(token, entries),
  );

  // 去掉显式 @[...] 标记后再做隐式名称扫描，避免显式卡片标题反过来触发其他条目的误匹配
  final proseOnly = trimmedText
      .replaceAll(bracketMentionRegex, ' ')
      .toLowerCase();
  if (proseOnly.trim().isEmpty) return const [];

  final results = <ImplicitLibraryMatch>[];
  final coveredIds = Set<String>.from(explicit.entryIds);
  final coveredSeriesKeys = Set<String>.from(explicit.seriesKeys);

  _collectRawImplicitSeries(
    entries: entries,
    proseOnly: proseOnly,
    suppressedKeys: suppressedKeys,
    coveredIds: coveredIds,
    coveredSeriesKeys: coveredSeriesKeys,
    results: results,
  );
  _collectRawImplicitCharacters(
    entries: entries,
    proseOnly: proseOnly,
    suppressedKeys: suppressedKeys,
    coveredIds: coveredIds,
    results: results,
  );

  return results;
}

({List<({PromptComboEntry entry, String via})> matched, Set<String> seenIds})
_collectMatchedEntriesForMessage(
  String trimmedText,
  List<PromptComboEntry> entries, {
  required Set<String> suppressedImplicitKeys,
  PromptLibraryMentionIndex? index,
}) {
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

  for (final match in bracketMentionRegex.allMatches(trimmedText)) {
    final token = match.group(1);
    if (token != null) addExplicitToken(token);
  }
  for (final match in _bareMentionRegex.allMatches(trimmedText)) {
    final token = match.group(1);
    if (token != null) addExplicitToken(token);
  }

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

  return (matched: matched, seenIds: seenIds);
}

void _writeMatchedLibraryCharacter(
  StringBuffer buffer,
  PromptComboEntry e, {
  required String via,
  required List<PromptComboEntry> entries,
  required Set<String> seenIds,
  required String Function(String) sanitize,
  PromptLibraryMentionIndex? index,
}) {
  final positive = sanitize(e.prompt).trim();
  final prefix = sanitize(e.prefixPrompt).trim();
  final suffix = sanitize(e.suffixPrompt).trim();
  final negative = sanitize(e.negativePrompt).trim();
  final seriesLabel = e.hasSeries ? ' [系列: ${e.series.trim()}]' : '';
  buffer.writeln(
    '- 标题: ${e.title} [id: ${e.id}] [分类: ${e.category}]$seriesLabel [方式: $via]',
  );
  if (positive.isNotEmpty) buffer.writeln('  正向提示词: $positive');
  if (e.isStyle && prefix.isNotEmpty) buffer.writeln('  前置词: $prefix');
  if (e.isStyle && suffix.isNotEmpty) buffer.writeln('  后置词: $suffix');
  if (negative.isNotEmpty) buffer.writeln('  负面提示词: $negative');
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
  if (e.tags.isNotEmpty) buffer.writeln('  标签: ${e.tags.join(', ')}');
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

  final collected = _collectMatchedEntriesForMessage(
    trimmedText,
    entries,
    suppressedImplicitKeys: suppressedImplicitKeys,
    index: index,
  );
  if (collected.matched.isEmpty) return null;

  final sanitize = sanitizeText ?? (s) => s;
  final buffer = StringBuffer()
    ..writeln('<library_characters>')
    ..writeln(
      '已自动关联本地词库中的以下条目，请直接采用其提示词设定（角色条目多角色构图优先写入角色卡，风格条目可写入固定词缀，其他分类可融入主提示词；同系列包含同一角色的不同发型/服装形态或主题成员，请结合用户需求选用合适形态；若用户要求重跑预览图，生图后可调用 prompt_library(action: "set_preview", id: "...", image_index: 0) 更新预览图）：',
    );

  for (final item in collected.matched) {
    _writeMatchedLibraryCharacter(
      buffer,
      item.entry,
      via: item.via,
      entries: entries,
      seenIds: collected.seenIds,
      sanitize: sanitize,
      index: index,
    );
  }

  buffer.write('</library_characters>');
  return buffer.toString();
}
