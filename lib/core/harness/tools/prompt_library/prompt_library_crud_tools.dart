part of '../prompt_library_tools.dart';

/// 词库条目检索/阅读工具 (无参数时列出全部条目)
class SearchPromptLibraryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptTagTranslator? translateTag;
  final PromptLibraryHybridSearcher? hybridSearch;

  SearchPromptLibraryTool({
    required this.getEntries,
    this.translateTag,
    this.hybridSearch,
  }) : super(
         name: 'search_prompt_library',
         label: '搜索词库',
         description:
             '检索本地词组合预设库 (词库)。传入 query 可按标题、提示词（含多角色提示词）、标签及中英文同义/词典释义模糊搜索'
             '（自动兼容下划线/空格、多词拆分与常见同义表达，如搜 fox girl 可命中含 fox ears / kitsune / 狐娘 的条目）；'
             '传入 category 可按分类过滤 (角色/风格/服装/构图/环境/特效/其他)；'
             '传入 id 可精确读取单条条目的完整内容。默认分页返回 ID、标题、分类与标签；'
             '传 include_prompt_preview: true 可在列表页一并查看每条的核心提示词摘要；用 id 读取完整全文。'
             '查重或新建条目之前，建议不带 query 按 category 浏览目录或结合核心特征词检索，避免漏检重复建条。',
         parameters: const {
           'type': 'object',
           'properties': {
             'query': {
               'type': 'string',
               'description': '搜索关键词 (支持多词、下划线/空格归一化、中英文同义及离线词典释义匹配)',
             },
             'category': {
               'type': 'string',
               'enum': ['角色', '风格', '服装', '构图', '环境', '特效', '其他'],
               'description': '按分类过滤',
             },
             'series': {
               'type': 'string',
               'description': '按所属系列名过滤（如同一角色的不同发型/服装形态或主题系列）',
             },
             'id': {'type': 'string', 'description': '精确条目 ID，传入时直接返回该条目的完整内容'},
             'include_prompt_preview': {
               'type': 'boolean',
               'description': '列表结果是否附带核心提示词简短摘要（适合按分类盘点查重），默认 false',
             },
             'offset': {
               'type': 'integer',
               'minimum': 0,
               'description': '分页偏移，默认 0',
             },
             'limit': {
               'type': 'integer',
               'minimum': 1,
               'maximum': 50,
               'description': '每页条数，默认 10',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final entries = getEntries();

    // 1. 按单个 id / entry_id 或批量 ids 精确读取全文
    final requestedIds = <String>[];
    final seenRequested = <String>{};
    final singleId = parseTextArg(args['id'] ?? args['entry_id']);
    if (singleId.isNotEmpty && seenRequested.add(singleId)) {
      requestedIds.add(singleId);
    }
    final rawIds = args['ids'];
    if (rawIds is List) {
      for (final item in rawIds) {
        final v = '$item'.trim();
        if (v.isNotEmpty && seenRequested.add(v)) {
          requestedIds.add(v);
        }
      }
    }
    if (requestedIds.isNotEmpty) {
      final byId = <String, PromptComboEntry>{for (final e in entries) e.id: e};
      final found = <PromptComboEntry>[];
      final missing = <String>[];
      for (final targetId in requestedIds) {
        final match = byId[targetId];
        if (match != null) {
          found.add(match);
        } else {
          missing.add(targetId);
        }
      }
      if (found.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '未找到 ID 为 ${missing.map((e) => '"$e"').join('、')} 的词库条目。可先不带参数搜索查看全部条目及其 ID。',
        );
      }
      final buf = StringBuffer(
        found.length == 1
            ? '词库条目详情：\n${formatPromptComboEntry(found.first, allEntries: entries)}'
            : '词库条目详情 (共 ${found.length} 条)：\n'
                  '${found.map((e) => formatPromptComboEntry(e, allEntries: entries)).join('\n\n')}',
      );
      if (missing.isNotEmpty) {
        buf.write('\n未找到 ID：${missing.join('、')}。');
      }
      return ToolResult(toolCallId: toolCallId, content: buf.toString());
    }

    // 1.5 若模型调用 get/search 时传了 title 且未传 query，优先按精确标题返回全文，未精确命中则回退关键词搜索
    final rawTitle = parseTextArg(args['title']);
    final explicitQuery = parseTextArg(args['query']);
    if (explicitQuery.isEmpty && rawTitle.isNotEmpty) {
      final lowerTitle = rawTitle.toLowerCase();
      final exactByTitle = entries
          .where((e) => e.title.trim().toLowerCase() == lowerTitle)
          .toList(growable: false);
      if (exactByTitle.isNotEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: exactByTitle.length == 1
              ? '词库条目详情：\n${formatPromptComboEntry(exactByTitle.first, allEntries: entries)}'
              : '词库条目详情 (共 ${exactByTitle.length} 条)：\n'
                    '${exactByTitle.map((e) => formatPromptComboEntry(e, allEntries: entries)).join('\n\n')}',
        );
      }
    }

    // 2. 多维关键词 + 分类 + 系列过滤
    final rawQuery = explicitQuery.isNotEmpty ? explicitQuery : rawTitle;
    final category = parseTextArg(args['category']);
    final series = parseTextArg(args['series']);
    final includePreview = parseBoolArg(args['include_prompt_preview'], false);

    List<PromptLibrarySearchHit> hits;
    if (rawQuery.isNotEmpty && hybridSearch != null) {
      final hybrid = await hybridSearch!(
        rawQuery,
        category: category,
        series: series,
      );
      hits = hybrid.hits;
    } else {
      hits = PromptLibrarySearchService.searchEntries(
        entries,
        query: rawQuery,
        category: category,
        series: series,
        translateTag: translateTag,
      );
    }

    if (hits.isEmpty) {
      if (entries.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '词库当前为空。可调用 prompt_library(action: "add") 新增条目。',
        );
      }

      // 关键词未命中时，直接附上同分类(或全库)现有条目速览，防止 Agent 误判不存在而重复新建
      final fallbackPool = category.isNotEmpty
          ? entries
                .where((e) => e.category.trim() == category)
                .toList(growable: false)
          : entries;
      final buf = StringBuffer(
        '没有匹配的词库条目 (关键词: "$rawQuery", 分类: "$category"${series.isNotEmpty ? ', 系列: "$series"' : ''})。',
      );
      if (rawQuery.isNotEmpty && fallbackPool.isNotEmpty) {
        const fallbackPreviewCap = 20;
        final previewList = fallbackPool
            .take(fallbackPreviewCap)
            .toList(growable: false);
        final scopeLabel = category.isNotEmpty ? '「$category」分类' : '词库';
        buf.writeln(
          '\n提示：$scopeLabel现有 ${fallbackPool.length} 条记录（已有条目可能使用不同英文 tag 或中文别名），新建前请先核对以下已有条目（可传 id 读取详情，或不带 query 分页浏览）：',
        );
        for (final entry in previewList) {
          buf.writeln(_formatSearchSummaryLine(entry, includePreview: true));
        }
        if (fallbackPool.length > fallbackPreviewCap) {
          buf.write(
            '…其余 ${fallbackPool.length - fallbackPreviewCap} 条可不带 query 调用 search 查看。',
          );
        }
      }
      return ToolResult(toolCallId: toolCallId, content: buf.toString().trim());
    }

    final header = StringBuffer('词库条目 (共 ${hits.length} 条');
    if (rawQuery.isNotEmpty) header.write(', 关键词 "$rawQuery"');
    if (category.isNotEmpty) header.write(', 分类 "$category"');
    if (series.isNotEmpty) header.write(', 系列 "$series"');
    header.writeln(')：');
    final offset = parseIntArg(args['offset'], 0).clamp(0, hits.length);
    final limit = parseIntArg(args['limit'], 10).clamp(1, 50);
    final page = hits.skip(offset).take(limit).toList();
    header.write(
      page
          .map(
            (hit) => _formatSearchSummaryLine(
              hit.entry,
              matchedTerms: rawQuery.isNotEmpty ? hit.matchedTerms : const [],
              includePreview: includePreview,
            ),
          )
          .join('\n'),
    );
    final next = offset + page.length;
    header.writeln('\n本页 ${page.length} 条；用 id 读取全文。');
    if (next < hits.length) header.writeln('下一页 offset: $next');
    return ToolResult(toolCallId: toolCallId, content: header.toString());
  }

  static String _formatSearchSummaryLine(
    PromptComboEntry entry, {
    List<String> matchedTerms = const [],
    bool includePreview = false,
  }) {
    final title = entry.title.length > 120
        ? '${entry.title.substring(0, 120)}…'
        : entry.title;
    final metaTags = <String>[
      if (entry.hasSeries) '系列: ${entry.series.trim()}',
      if (entry.preciseReferences.isNotEmpty)
        '精准参考×${entry.preciseReferences.length}',
      if (entry.vibeReferences.isNotEmpty)
        'Vibe×${entry.vibeReferences.length}',
      if (entry.tags.isNotEmpty) '标签: ${entry.tags.take(6).join(', ')}',
      if (matchedTerms.isNotEmpty) '命中: ${matchedTerms.join(', ')}',
    ];
    final suffix = metaTags.isNotEmpty ? ' [${metaTags.join(' | ')}]' : '';
    final line = '• [${entry.id}] $title (${entry.category})$suffix';
    if (!includePreview) return line;
    final preview = PromptLibrarySearchService.buildBriefPromptPreview(entry);
    if (preview.isEmpty) return line;
    return '$line\n  摘要: $preview';
  }
}

/// 词库条目新增工具
class AddPromptLibraryEntryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryAddEntry addEntry;
  final PromptLibraryInboxGetter? getInboxItems;
  final Set<String>? excludedCategories;
  final PromptLibraryWorkspacePreciseSnapshot? snapshotWorkspacePrecise;
  final PromptLibraryWorkspaceVibeSnapshot? snapshotWorkspaceVibe;

  AddPromptLibraryEntryTool({
    required this.getEntries,
    required this.addEntry,
    this.getInboxItems,
    this.excludedCategories,
    this.snapshotWorkspacePrecise,
    this.snapshotWorkspaceVibe,
  }) : super(
         name: 'add_prompt_library_entry',
         label: '新增词库条目',
         executionMode: ToolExecutionMode.sequential,
         description:
             '向本地词库新增词组合预设。title 必填；分类建议使用标准分类名 '
             '(角色/风格/服装/构图/环境/特效/其他)。「风格」分类支持 prefix_prompt、suffix_prompt 与 negative_prompt '
             '(四项提示词字段至少填一项)；「角色」与「风格」分类支持 negative_prompt，其他分类的负面与前后缀会被自动清空。'
             '新增成功后返回条目 ID。需要一次新增多条时用 entries 数组，不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'title': {
               'type': 'string',
               'description': '条目标题 (如「初音未来」「赛博水彩风」)',
             },
             'prompt': {
               'type': 'string',
               'description': '正向提示词组合 (非风格分类必填；风格分类可留空改用前后缀)',
             },
             'category': {
               'type': 'string',
               'enum': ['角色', '风格', '服装', '构图', '环境', '特效', '其他'],
               'description': '分类 (默认 其他)',
             },
             'series': {
               'type': 'string',
               'description': '可选：所属系列名，用于将同一角色的不同发型/服装形态或主题相关词条收纳到同一系列',
             },
             'prefix_prompt': {
               'type': 'string',
               'description': '前置词 (仅风格分类生效，对应工作台固定前置词缀)',
             },
             'suffix_prompt': {
               'type': 'string',
               'description': '后置词 (仅风格分类生效，对应工作台固定后置词缀)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '负面提示词 (角色与风格分类生效)',
             },
             'tags': {
               'type': 'array',
               'items': {'type': 'string'},
               'description':
                   '检索用标签列表（建议同时填写中英文核心特征与常见别名，如 ["狐娘", "fox girl", "fox ears", "白发"]）',
             },
             'favorite': {'type': 'boolean', 'description': '是否收藏'},
             'allow_duplicate': {
               'type': 'boolean',
               'description': '若与现有同分类条目高度相似，默认会拦截提醒防重；仅在核对后确认是独立新条目时设为 true',
             },
             'preview_inbox_id': {
               'type': 'string',
               'description': '可选：复用指定待整理区条目 (inbox_id) 的图片作为本条目的预览图',
             },
             'entries': {
               'type': 'array',
               'description': '批量新增多个条目：每项字段与顶层同名参数一致 (title 必填)，本次调用内一次全部新增',
               'items': {
                 'type': 'object',
                 'properties': {
                   'title': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'category': {'type': 'string'},
                   'series': {'type': 'string'},
                   'prefix_prompt': {'type': 'string'},
                   'suffix_prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'tags': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'favorite': {'type': 'boolean'},
                   'allow_duplicate': {'type': 'boolean'},
                   'preview_inbox_id': {'type': 'string'},
                 },
                 'required': ['title'],
               },
             },
           },
         },
       );

  ({List<Map<String, dynamic>>? specs, ToolResult? error}) _normalizeSpecs(
    String toolCallId,
    Map<String, dynamic> args,
  ) {
    final rawSpecs = args['entries'];
    final specs = <Map<String, dynamic>>[];
    if (rawSpecs != null) {
      if (rawSpecs is! List || rawSpecs.isEmpty) {
        return (
          specs: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: 'entries 必须是非空对象数组。',
          ),
        );
      }
      for (final item in rawSpecs) {
        if (item is! Map) {
          return (
            specs: null,
            error: ToolResult.error(
              toolCallId: toolCallId,
              content: 'entries 必须是非空对象数组。',
            ),
          );
        }
        specs.add(item.cast<String, dynamic>());
      }
    } else {
      specs.add(args);
    }
    return (specs: specs, error: null);
  }

  ToolResult? _validateSpecsPreflight(
    String toolCallId,
    List<Map<String, dynamic>> specs, {
    required bool topAllowDuplicate,
  }) {
    // 先整体校验，避免批量新增到一半才发现重名、重复建条或字段缺失
    final existingEntries = getEntries();
    final batchPreviewEntries = <PromptComboEntry>[];
    final seen = <String>{};
    for (final spec in specs) {
      final title = parseTextArg(spec['title']);
      final rawCategory = parseTextArg(spec['category']);
      final category = rawCategory.isNotEmpty
          ? rawCategory
          : PromptComboCategories.other;
      final excluded = excludedCategories;
      if (excluded != null &&
          excluded.isNotEmpty &&
          excluded.any(
            (ex) => ex.trim().toLowerCase() == category.toLowerCase(),
          )) {
        final allowed = PromptComboCategories.defaults
            .where(
              (c) => !excluded.any(
                (ex) => ex.trim().toLowerCase() == c.toLowerCase(),
              ),
            )
            .toList(growable: false);
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '用户已禁用后台整理拆分「$category」分类，请不要创建该分类条目'
              '${allowed.isNotEmpty ? '（当前允许的分类：${allowed.join(' / ')}）' : ''}。',
        );
      }
      final isStyle = PromptComboEntry.isStyleCategory(category);
      final prompt = parseTextArg(spec['prompt']);
      final prefix = parseTextArg(spec['prefix_prompt']);
      final suffix = parseTextArg(spec['suffix_prompt']);
      final negative = parseTextArg(spec['negative_prompt']);
      final chars = _parseCharacterPrompts(spec['character_prompts']);
      final hasStyleContent =
          prompt.isNotEmpty ||
          prefix.isNotEmpty ||
          suffix.isNotEmpty ||
          negative.isNotEmpty ||
          chars.isNotEmpty;
      final willAttachRefs =
          parseBoolArg(spec['attach_workspace_references'], false) ||
          parseBoolArg(spec['attach_workspace_vibes'], false);
      if (title.isEmpty ||
          (!willAttachRefs &&
              (isStyle
                  ? !hasStyleContent
                  : (prompt.isEmpty && chars.isEmpty)))) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: isStyle
              ? '风格分类下 title 为必填项，且 prompt / prefix_prompt / suffix_prompt / negative_prompt 至少需填一项（或附带工作台参考图）。'
              : 'title 与 prompt (或 character_prompts) 为必填项，不能为空（若仅保存参考图可传 attach_workspace_references / attach_workspace_vibes）。',
        );
      }
      if (existingEntries.any((e) => e.title == title) || !seen.add(title)) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '已存在同名条目「$title」。如需覆盖请先用 prompt_library(action: "search") 查到 ID 后调用更新。',
        );
      }
      final allowDup =
          topAllowDuplicate || parseBoolArg(spec['allow_duplicate'], false);
      if (!allowDup) {
        final duplicates = PromptLibrarySearchService.findPotentialDuplicates(
          title: title,
          category: category,
          prompt: prompt,
          prefixPrompt: isStyle ? prefix : '',
          suffixPrompt: isStyle ? suffix : '',
          characterPrompts: chars,
          existingEntries: [...existingEntries, ...batchPreviewEntries],
        );
        if (duplicates.isNotEmpty) {
          final lines = <String>[
            '检测到待新增的「$title」($category) 与已有词库条目高度相似，已暂停新建以防重复建条：',
            for (final dup in duplicates) ...[
              '• [${dup.entry.id}] ${dup.entry.title} (${dup.entry.category}) — ${dup.reason} (相似度 ${(dup.similarity * 100).round()}%)'
                  '${dup.sharedTags.isNotEmpty ? ' | 重合特征: ${dup.sharedTags.take(8).join(', ')}' : ''}',
              if (PromptLibrarySearchService.buildBriefPromptPreview(
                dup.entry,
              ).isNotEmpty)
                '  现有摘要: ${PromptLibrarySearchService.buildBriefPromptPreview(dup.entry)}',
            ],
            '请先调用 prompt_library(action: "get", id: "${duplicates.first.entry.id}") 核对内容：'
                '默认应直接复用或改用 action: "update" 合并补充标签与设定，严禁仅为微调姿势/表情/场景而传 allow_duplicate: true 重复建条；'
                '仅当确属同一角色截然不同的发型/造型形态且必须独立保存时，才传 allow_duplicate: true 重新调用 add（此时可设相同 series）。',
          ];
          return ToolResult.error(
            toolCallId: toolCallId,
            content: lines.join('\n'),
          );
        }
      }
      final previewInboxId = parseTextArg(spec['preview_inbox_id']);
      if (previewInboxId.isNotEmpty) {
        final inboxItems = getInboxItems?.call() ?? const <PromptInboxItem>[];
        if (!inboxItems.any((e) => e.id == previewInboxId)) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: '未找到 ID 为 "$previewInboxId" 的待整理区条目，无法复用其图片作为预览图。',
          );
        }
      }
      final placeholderNow = DateTime.now();
      batchPreviewEntries.add(
        PromptComboEntry(
          id: 'pending_$title',
          title: title,
          category: category,
          prompt: prompt,
          prefixPrompt: isStyle ? prefix : '',
          suffixPrompt: isStyle ? suffix : '',
          characterPrompts: chars,
          createdAt: placeholderNow,
          updatedAt: placeholderNow,
          tags: _parseTags(spec['tags']),
        ),
      );
    }
    return null;
  }

  Future<({List<PromptComboEntry>? created, ToolResult? error})>
  _persistEntries(String toolCallId, List<Map<String, dynamic>> specs) async {
    final inboxById = <String, PromptInboxItem>{
      for (final item in getInboxItems?.call() ?? const <PromptInboxItem>[])
        item.id: item,
    };

    final created = <PromptComboEntry>[];
    final createdIdByTitle = <String, String>{};
    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final now = DateTime.now();
      final rawCategory = parseTextArg(spec['category']);
      final category = rawCategory.isNotEmpty
          ? rawCategory
          : PromptComboCategories.other;
      final allowNeg = PromptComboEntry.supportsNegativePrompt(category);
      final allowStyle = PromptComboEntry.isStyleCategory(category);
      final attachedPrecise =
          parseBoolArg(spec['attach_workspace_references'], false) &&
              snapshotWorkspacePrecise != null
          ? await snapshotWorkspacePrecise!()
          : const <PromptLibraryPreciseRef>[];
      final attachedVibes =
          parseBoolArg(spec['attach_workspace_vibes'], false) &&
              snapshotWorkspaceVibe != null
          ? await snapshotWorkspaceVibe!()
          : const <PromptLibraryVibeRef>[];
      final promptText = parseTextArg(spec['prompt']);
      final prefixText = allowStyle ? parseTextArg(spec['prefix_prompt']) : '';
      final suffixText = allowStyle ? parseTextArg(spec['suffix_prompt']) : '';
      final negativeText = allowNeg
          ? parseTextArg(spec['negative_prompt'])
          : '';
      final charPrompts = _parseCharacterPrompts(spec['character_prompts']);
      final linkedIds = _resolveLinkedIds(
        rawIds: spec['linked_entry_ids'],
        rawTitles: spec['linked_entry_titles'],
        existingEntries: getEntries(),
        batchIdByTitle: createdIdByTitle,
      );
      final previewInboxId = parseTextArg(spec['preview_inbox_id']);
      String? resolvedPreviewPath;
      if (previewInboxId.isNotEmpty) {
        final candidatePath = inboxById[previewInboxId]?.imagePath?.trim();
        if (candidatePath != null &&
            candidatePath.isNotEmpty &&
            File(candidatePath).existsSync()) {
          resolvedPreviewPath = candidatePath;
        }
      }
      final hasAnyContent =
          promptText.isNotEmpty ||
          prefixText.isNotEmpty ||
          suffixText.isNotEmpty ||
          negativeText.isNotEmpty ||
          charPrompts.isNotEmpty ||
          attachedPrecise.isNotEmpty ||
          attachedVibes.isNotEmpty;
      if (!hasAnyContent) {
        return (
          created: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '工作台当前没有可附带的参考图/Vibe，且条目提示词为空，未创建条目。',
          ),
        );
      }
      final entryTitle = parseTextArg(spec['title']);
      final newId =
          'combo_${now.millisecondsSinceEpoch}'
          '${specs.length > 1 ? '_$i' : ''}';
      final saved = await addEntry(
        PromptComboEntry(
          id: newId,
          title: entryTitle,
          category: category,
          series: parseTextArg(spec['series']),
          prompt: promptText,
          negativePrompt: negativeText,
          prefixPrompt: prefixText,
          suffixPrompt: suffixText,
          previewImagePath: resolvedPreviewPath,
          characterPrompts: charPrompts,
          linkedEntryIds: linkedIds,
          preciseReferences: attachedPrecise,
          vibeReferences: attachedVibes,
          createdAt: now,
          updatedAt: now,
          isFavorite: parseBoolArg(spec['favorite'], false),
          tags: _parseTags(spec['tags']),
        ),
      );
      created.add(saved);
      createdIdByTitle[entryTitle.toLowerCase()] = saved.id;
    }
    return (created: created, error: null);
  }

  ToolResult _formatCreatedSummary(
    String toolCallId,
    List<PromptComboEntry> created,
    int specCount,
  ) {
    final details = created
        .map(
          (e) =>
              '• ${e.title} (id: ${e.id}) | 分类: ${e.category}'
              '${e.isFavorite ? ' | 已收藏' : ''}',
        )
        .join('\n');
    final buffer = StringBuffer(
      specCount == 1
          ? '已新增词库条目：\n${formatPromptComboEntry(created.first)}'
          : '已新增 ${created.length} 个词库条目：\n$details',
    );
    buffer.write('\n如需为条目配置预览图，可调用 set_prompt_library_preview 工具。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final normalized = _normalizeSpecs(toolCallId, args);
    if (normalized.error != null) return normalized.error!;
    final specs = normalized.specs!;

    final validationError = _validateSpecsPreflight(
      toolCallId,
      specs,
      topAllowDuplicate: parseBoolArg(args['allow_duplicate'], false),
    );
    if (validationError != null) return validationError;

    final persisted = await _persistEntries(toolCallId, specs);
    if (persisted.error != null) return persisted.error!;

    return _formatCreatedSummary(toolCallId, persisted.created!, specs.length);
  }
}

/// 词库条目更新工具
class UpdatePromptLibraryEntryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryUpdateEntry updateEntry;

  UpdatePromptLibraryEntryTool({
    required this.getEntries,
    required this.updateEntry,
  }) : super(
         name: 'update_prompt_library_entry',
         label: '修改词库条目',
         executionMode: ToolExecutionMode.sequential,
         description:
             '按 ID 修改本地词库中的词组合条目。只需传入要修改的字段，未传入的字段保持原值。'
             'ID 可先用 search_prompt_library 查询获取；一次修改复数条目时用 updates 数组，'
             '不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'id': {'type': 'string', 'description': '要修改的条目 ID'},
             'title': {'type': 'string', 'description': '新标题'},
             'prompt': {'type': 'string', 'description': '新正向提示词'},
             'category': {
               'type': 'string',
               'enum': ['角色', '风格', '服装', '构图', '环境', '特效', '其他'],
               'description': '新分类',
             },
             'series': {'type': 'string', 'description': '新所属系列名（传入空字符串可移出系列）'},
             'prefix_prompt': {
               'type': 'string',
               'description': '新前置词 (仅风格分类保留，传入空字符串可清除)',
             },
             'suffix_prompt': {
               'type': 'string',
               'description': '新后置词 (仅风格分类保留，传入空字符串可清除)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '新负面提示词 (角色与风格分类保留，传入空字符串可清除)',
             },
             'tags': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '新标签列表 (整体替换)',
             },
             'favorite': {'type': 'boolean', 'description': '是否收藏'},
             'updates': {
               'type': 'array',
               'description':
                   '批量修改多个条目：每项含 id 与要修改的字段 (字段名与顶层同名参数一致)，本次调用内一次全部应用',
               'items': {
                 'type': 'object',
                 'properties': {
                   'id': {'type': 'string'},
                   'title': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'category': {'type': 'string'},
                   'series': {'type': 'string'},
                   'prefix_prompt': {'type': 'string'},
                   'suffix_prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'tags': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'favorite': {'type': 'boolean'},
                 },
                 'required': ['id'],
               },
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final batch = args['updates'] != null;
    final rawSpecs = args['updates'];
    final specs = <Map<String, dynamic>>[];
    if (rawSpecs != null) {
      if (rawSpecs is! List || rawSpecs.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: 'updates 必须是非空对象数组。',
        );
      }
      for (final item in rawSpecs) {
        if (item is! Map) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: 'updates 必须是非空对象数组。',
          );
        }
        specs.add(item.cast<String, dynamic>());
      }
    } else {
      specs.add(args);
    }

    if (!batch) {
      final id = parseTextArg(args['id']);
      if (id.isEmpty) {
        return ToolResult.error(toolCallId: toolCallId, content: 'id 为必填项。');
      }
      if (!getEntries().any((e) => e.id == id)) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '未找到 ID 为 "$id" 的词库条目。可先调用 prompt_library(action: "search") 查询。',
        );
      }
    }

    final applied = <String>[];
    final failed = <String>[];
    for (final spec in specs) {
      final id = (spec['id'] as String?)?.trim() ?? '';
      if (id.isEmpty) {
        failed.add('缺少条目 id');
        continue;
      }
      // 每次重新读取，保证同一批次内对同一条目的多次修改依次生效
      final current = getEntries().where((e) => e.id == id).firstOrNull;
      if (current == null) {
        failed.add('未找到 ID 为 $id 的词库条目');
        continue;
      }

      final hasLinkedField =
          spec.containsKey('linked_entry_ids') ||
          spec.containsKey('linked_entry_titles');
      final resolvedLinked = hasLinkedField
          ? _resolveLinkedIds(
              rawIds: spec['linked_entry_ids'],
              rawTitles: spec['linked_entry_titles'],
              existingEntries: getEntries(),
              excludeId: current.id,
            )
          : null;

      final updated = current.copyWith(
        title: (spec['title'] as String?)?.trim().isNotEmpty == true
            ? (spec['title'] as String).trim()
            : null,
        prompt: spec.containsKey('prompt')
            ? ((spec['prompt'] as String?)?.trim() ?? '')
            : null,
        category: (spec['category'] as String?)?.trim().isNotEmpty == true
            ? (spec['category'] as String).trim()
            : null,
        series: spec.containsKey('series')
            ? ((spec['series'] as String?)?.trim() ?? '')
            : null,
        prefixPrompt: spec.containsKey('prefix_prompt')
            ? ((spec['prefix_prompt'] as String?)?.trim() ?? '')
            : null,
        suffixPrompt: spec.containsKey('suffix_prompt')
            ? ((spec['suffix_prompt'] as String?)?.trim() ?? '')
            : null,
        negativePrompt: spec.containsKey('negative_prompt')
            ? ((spec['negative_prompt'] as String?)?.trim() ?? '')
            : null,
        characterPrompts: spec.containsKey('character_prompts')
            ? _parseCharacterPrompts(spec['character_prompts'])
            : null,
        linkedEntryIds: resolvedLinked,
        isFavorite: spec['favorite'] is bool ? spec['favorite'] as bool : null,
        tags: spec.containsKey('tags') ? _parseTags(spec['tags']) : null,
        updatedAt: DateTime.now(),
      );

      await updateEntry(updated);
      applied.add('已修改词库条目：\n${formatPromptComboEntry(updated)}');
    }

    if (applied.isEmpty) {
      if (batch) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '未修改任何条目：${failed.join('；')}。',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: '未修改任何字段 (没有传入有效的更新内容)。',
      );
    }

    final buffer = StringBuffer(applied.join('\n'));
    if (failed.isNotEmpty) buffer.write('\n未修改：${failed.join('；')}。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }
}

/// 词库条目删除工具
class DeletePromptLibraryEntryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryDeleteEntry deleteEntry;

  DeletePromptLibraryEntryTool({
    required this.getEntries,
    required this.deleteEntry,
  }) : super(
         name: 'delete_prompt_library_entry',
         label: '删除词库条目',
         executionMode: ToolExecutionMode.sequential,
         description:
             '按 ID 删除本地词库中的词组合条目 (不可恢复)。ID 可先用 search_prompt_library 查询获取；'
             '删除复数条目时用 ids 数组一次完成，不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'id': {'type': 'string', 'description': '要删除的单个条目 ID'},
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量删除的条目 ID 列表 (与 id 可并用)',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final ids = <String>{};
    final single = parseTextArg(args['id']);
    if (single.isNotEmpty) ids.add(single);
    final many = args['ids'];
    if (many != null) {
      if (many is! List || many.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: 'ids 必须是非空字符串数组。',
        );
      }
      for (final item in many) {
        final value = '$item'.trim();
        if (value.isNotEmpty) ids.add(value);
      }
    }
    if (ids.isEmpty) {
      return ToolResult.error(toolCallId: toolCallId, content: 'id 为必填项。');
    }

    final entries = getEntries();
    final targets = entries.where((e) => ids.contains(e.id)).toList();
    if (targets.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到 ID 为 ${ids.join('、')} 的词库条目。',
      );
    }

    for (final target in targets) {
      await deleteEntry(target.id);
    }

    final missing = ids.where((id) => !targets.any((e) => e.id == id)).toList();
    final buffer = StringBuffer(
      targets.length == 1
          ? '已删除词库条目「${targets.first.title}」(${targets.first.id})。'
          : '已删除 ${targets.length} 个词库条目：'
                '${targets.map((e) => '“${e.title}”(${e.id})').join('、')}。',
    );
    if (missing.isNotEmpty) buffer.write('未找到 ${missing.join('、')}。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }
}
