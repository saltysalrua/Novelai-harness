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
    final requestedIds = _parseRequestedIds(args);
    if (requestedIds.isNotEmpty) {
      return _executeLookupByIds(toolCallId, entries, requestedIds);
    }

    // 1.5 若模型调用 get/search 时传了 title 且未传 query，优先按精确标题返回全文，未精确命中则回退关键词搜索
    final rawTitle = parseTextArg(args['title']);
    final explicitQuery = parseTextArg(args['query']);
    if (explicitQuery.isEmpty && rawTitle.isNotEmpty) {
      final exactResult = _executeExactTitleLookup(
        toolCallId,
        entries,
        rawTitle,
      );
      if (exactResult != null) return exactResult;
    }

    // 2. 多维关键词 + 分类 + 系列过滤
    return _executeKeywordSearch(
      toolCallId: toolCallId,
      args: args,
      entries: entries,
      rawQuery: explicitQuery.isNotEmpty ? explicitQuery : rawTitle,
    );
  }

  List<String> _parseRequestedIds(Map<String, dynamic> args) {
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
    return requestedIds;
  }

  ToolResult _executeLookupByIds(
    String toolCallId,
    List<PromptComboEntry> entries,
    List<String> requestedIds,
  ) {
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

  ToolResult? _executeExactTitleLookup(
    String toolCallId,
    List<PromptComboEntry> entries,
    String rawTitle,
  ) {
    final lowerTitle = rawTitle.toLowerCase();
    final exactByTitle = entries
        .where((e) => e.title.trim().toLowerCase() == lowerTitle)
        .toList(growable: false);
    if (exactByTitle.isEmpty) return null;
    return ToolResult(
      toolCallId: toolCallId,
      content: exactByTitle.length == 1
          ? '词库条目详情：\n${formatPromptComboEntry(exactByTitle.first, allEntries: entries)}'
          : '词库条目详情 (共 ${exactByTitle.length} 条)：\n'
                '${exactByTitle.map((e) => formatPromptComboEntry(e, allEntries: entries)).join('\n\n')}',
    );
  }

  Future<ToolResult> _executeKeywordSearch({
    required String toolCallId,
    required Map<String, dynamic> args,
    required List<PromptComboEntry> entries,
    required String rawQuery,
  }) async {
    final category = parseTextArg(args['category']);
    final series = parseTextArg(args['series']);
    final includePreview = parseBoolArg(args['include_prompt_preview'], false);

    final List<PromptLibrarySearchHit> hits;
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
      return _buildEmptySearchResult(
        toolCallId: toolCallId,
        entries: entries,
        rawQuery: rawQuery,
        category: category,
        series: series,
      );
    }

    return _buildPaginatedSearchResult(
      toolCallId: toolCallId,
      args: args,
      hits: hits,
      rawQuery: rawQuery,
      category: category,
      series: series,
      includePreview: includePreview,
    );
  }

  ToolResult _buildEmptySearchResult({
    required String toolCallId,
    required List<PromptComboEntry> entries,
    required String rawQuery,
    required String category,
    required String series,
  }) {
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

  ToolResult _buildPaginatedSearchResult({
    required String toolCallId,
    required Map<String, dynamic> args,
    required List<PromptLibrarySearchHit> hits,
    required String rawQuery,
    required String category,
    required String series,
    required bool includePreview,
  }) {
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
