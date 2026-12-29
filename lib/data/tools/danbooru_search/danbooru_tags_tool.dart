part of '../danbooru_search_tools.dart';

/// 统一 Danbooru 与 NovelAI 标签检索工具（合并 local / search / related / artists / suggest）
class DanbooruTagsTool extends AgentTool {
  final DanbooruSearchTagsTool _searchTool;
  final DanbooruRelatedTagsTool _relatedTool;
  final DanbooruRecommendArtistsTool _artistsTool;
  final AgentTool? suggestTool;
  final LocalTagSearcher _localSearcher;

  DanbooruTagsTool({
    DanbooruSearchService? service,
    this.suggestTool,
    LocalTagSearcher? localTagSearcher,
  }) : _localSearcher = localTagSearcher ?? _defaultLocalSearch,
       _searchTool = DanbooruSearchTagsTool(service: service),
       _relatedTool = DanbooruRelatedTagsTool(
         service: service,
         localTagSearcher: localTagSearcher ?? _defaultLocalSearch,
       ),
       _artistsTool = DanbooruRecommendArtistsTool(
         service: service,
         localTagSearcher: localTagSearcher ?? _defaultLocalSearch,
       ),
       super(
         name: 'danbooru_tags',
         label: 'Danbooru 搜词与画师推荐',
         description:
             'Danbooru/NAI 标签与画师检索。action：\n'
             '- local: 离线词典秒查（query/queries/tags 批量最多 $_kMaxLocalBatchQueries 条，常规查词首选）；\n'
             '- search: 在线语义搜词（适合复杂描述，失败自动降级 local）；\n'
             '- related / artists: 按 tags 推荐共现标签或画师；\n'
             '- suggest: NAI 官方前缀联想。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['local', 'search', 'related', 'artists', 'suggest'],
               'description': 'local(首选)/search/related/artists/suggest',
             },
             'query': {
               'type': 'string',
               'description': '关键词或逗号分隔多词 (local/search/suggest)',
             },
             'queries': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量查词（≤$_kMaxLocalBatchQueries 条，local）',
             },
             'tags': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '种子标签 (related/artists；local 等价于 queries)',
             },
             'category': {
               'type': 'string',
               'enum': ['General', 'Character', 'Copyright', 'Artist', 'Meta'],
               'description': '分类过滤',
             },
             'include_wiki': {
               'type': 'boolean',
               'description': '附简短中文释义 (search/related)',
             },
             'use_segmentation': {
               'type': 'boolean',
               'description': '长句自动拆分（默认 true，search）',
             },
             'limit': {'type': 'integer', 'description': '返回上限'},
             'min_cooc': {
               'type': 'integer',
               'description': '画师最小共现门槛（默认 3，artists）',
             },
           },
           'required': ['action'],
         },
       );

  /// 旧拆分 Danbooru 工具名 -> 统一工具 action 映射（供 Harness / Pipeline 透明兼容）
  static const Map<String, String> legacyToolActions =
      kLegacyDanbooruToolActions;

  /// 根据旧工具名解析对应 action；非旧工具名返回 null
  static String? legacyActionForToolName(String toolName) =>
      legacyDanbooruActionForToolName(toolName);

  static Future<List<TagSuggestion>> _defaultLocalSearch(
    String query, {
    int limit = 15,
    DanbooruTagCategory? category,
  }) => TagDictionaryService.instance.search(
    query,
    limit: limit,
    category: category,
    includePromptCombos: false,
  );

  /// 规范化 action 别名；若模型漏传 action，则按 query / tags 智能推断
  static String _resolveAction(Map<String, dynamic> args) {
    final raw = parseTextArg(args['action']).toLowerCase();
    if (raw.isEmpty) {
      final hasQuery =
          parseTextArg(args['query']).isNotEmpty ||
          args['queries'] != null ||
          parseTextArg(args['keyword']).isNotEmpty ||
          parseTextArg(args['q']).isNotEmpty;
      final hasTags =
          args['tags'] != null ||
          args['tag'] != null ||
          args['seed_tags'] != null;
      if (hasTags && !hasQuery) return 'related';
      if (hasQuery) return 'local';
      return '';
    }
    return switch (raw) {
      'local' ||
      'dict' ||
      'dictionary' ||
      'offline' ||
      'lookup' ||
      'find' ||
      'query' ||
      'tag' ||
      'tags' ||
      'check' ||
      'verify' ||
      'validate' ||
      'batch' ||
      'local_search' ||
      'exact' => 'local',
      'search' ||
      'semantic' ||
      'semantic_search' ||
      'vector' ||
      'danbooru_search_tags' ||
      'search_danbooru_tags' => 'search',
      'related' ||
      'related_tags' ||
      'cooc' ||
      'cooccurrence' ||
      'danbooru_related_tags' => 'related',
      'artists' ||
      'artist' ||
      'recommend_artists' ||
      'recommend' ||
      'danbooru_recommend_artists' => 'artists',
      'suggest' ||
      'autocomplete' ||
      'complete' ||
      'prefix' ||
      'novelai_suggest_tags' => 'suggest',
      _ => raw,
    };
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = _resolveAction(args);
    return switch (action) {
      'local' => _executeLocalSearch(toolCallId, args),
      'search' => _executeSemanticSearchWithFallback(toolCallId, args),
      'related' => _relatedTool.execute(toolCallId, args),
      'artists' => _artistsTool.execute(toolCallId, args),
      'suggest' => _executeSuggestWithFallback(toolCallId, args),
      _ => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：danbooru_tags 的 action 必须是 local / search / related / artists / suggest'
            '（收到 "${parseTextArg(args['action'])}"）。'
            '常用示例：{"action": "local", "query": "白丝"} 或 {"action": "related", "tags": ["maid"]}。',
      ),
    };
  }

  Future<ToolResult> _executeSemanticSearchWithFallback(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final query = _extractQueryText(args);
    if (query.isEmpty) {
      return ToolResult.error(toolCallId: toolCallId, content: '错误：查询描述不能为空。');
    }

    final result = await _searchTool.execute(toolCallId, args);
    if (!result.isError) return result;

    // 在线语义检索失败（超时/休眠/限流/网络故障等）时，自动降级到本地离线词典兜底
    final limit = parseIntArg(args['limit'], 8).clamp(1, 30);
    final categories = _parseTagCategories(args);
    final primaryCategory = categories?.length == 1 ? categories!.first : null;
    final fallbackHits = await _fallbackLocalSearch(
      query,
      limit: limit,
      category: primaryCategory,
    );
    if (fallbackHits.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '${result.content}。已尝试回退本地离线词典也未命中，'
            '请拆分为更简短的单个中英文关键词调用 action: "local"。',
      );
    }

    final buffer = StringBuffer(
      '（${result.content}，已自动降级为本地离线词典结果）\n'
      '本地词典检索 "$query" 结果：\n',
    );
    for (final r in fallbackHits.take(limit)) {
      buffer.writeln(_formatLocalSuggestionLine(r));
    }
    return ToolResult(
      toolCallId: toolCallId,
      content: buffer.toString().trim(),
    );
  }

  Future<ToolResult> _executeSuggestWithFallback(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final query = _extractQueryText(args);
    if (query.isEmpty) {
      return ToolResult.error(toolCallId: toolCallId, content: '错误：查询词不能为空。');
    }

    String? fallbackReason;
    if (suggestTool != null) {
      final normalizedArgs = Map<String, dynamic>.from(args)..['query'] = query;
      final res = await suggestTool!.execute(toolCallId, normalizedArgs);
      if (!res.isError) return res;
      fallbackReason = res.content;
    } else {
      fallbackReason = '当前运行时未启用 NovelAI 官方标签联想';
    }

    final limit = parseIntArg(args['limit'], 10).clamp(1, 30);
    final categories = _parseTagCategories(args);
    final primaryCategory = categories?.length == 1 ? categories!.first : null;
    final localHits = await _fallbackLocalSearch(
      query,
      limit: limit,
      category: primaryCategory,
    );
    if (localHits.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '$fallbackReason，且本地离线词典未找到 "$query" 相关标签。',
      );
    }
    final buffer = StringBuffer(
      '（$fallbackReason，已自动回退本地离线词典结果）\n'
      '本地词典检索 "$query" 结果：\n',
    );
    for (final r in localHits.take(limit)) {
      buffer.writeln(_formatLocalSuggestionLine(r));
    }
    return ToolResult(
      toolCallId: toolCallId,
      content: buffer.toString().trim(),
    );
  }

  Future<List<TagSuggestion>> _fallbackLocalSearch(
    String query, {
    required int limit,
    DanbooruTagCategory? category,
  }) async {
    try {
      final direct = await _localSearcher(
        query,
        limit: limit,
        category: category,
      );
      if (direct.isNotEmpty) return direct;

      // 整句未命中时按标点/空白拆分为候选词并合并去重
      final parts = query
          .split(RegExp(r'[,，、;；。！？!?\s\n]+'))
          .map((s) => s.trim())
          .where((s) => s.length >= 2 || _cjkPattern.hasMatch(s))
          .toSet()
          .take(5)
          .toList(growable: false);
      if (parts.length <= 1) return const [];

      final seenTags = <String>{};
      final merged = <TagSuggestion>[];
      final perPartLimit = (limit ~/ parts.length).clamp(2, 6);
      for (final part in parts) {
        final hits = await _localSearcher(
          part,
          limit: perPartLimit,
          category: category,
        );
        for (final hit in hits) {
          final key = hit.tag.toLowerCase();
          if (seenTags.add(key)) {
            merged.add(hit);
            if (merged.length >= limit) return merged;
          }
        }
      }
      return merged;
    } catch (_) {
      return const [];
    }
  }

  Future<ToolResult> _executeLocalSearch(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final extracted = _extractBatchQueries(args);
    final queries = extracted.queries;
    final truncated = extracted.truncated;
    if (queries.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '错误：查询词不能为空（请传入 query、queries 或 tags）。',
      );
    }

    final explicitLimit = parseNullableIntArg(args['limit']);
    final limit = (explicitLimit ?? 15).clamp(1, 30);
    final categories = _parseTagCategories(args);
    final category = categories?.length == 1 ? categories!.first : null;

    try {
      if (queries.length == 1) {
        final query = queries.first;
        final results = await _localSearcher(
          query,
          limit: limit,
          category: category,
        );
        if (results.isEmpty) {
          return ToolResult(
            toolCallId: toolCallId,
            content:
                '本地离线词典未找到与 "$query" 匹配的标签，可尝试换更短的关键词或改用 action: "search" 语义搜词。',
          );
        }
        final buffer = StringBuffer('本地词典检索 "$query" 结果：\n');
        for (final r in results.take(limit)) {
          buffer.writeln(_formatLocalSuggestionLine(r));
        }
        return ToolResult(
          toolCallId: toolCallId,
          content: buffer.toString().trim(),
        );
      }

      // 批量多词查询：并行查本地离线词典，避免逗号拼接串查空；未显式传 limit 时按词数收敛单条上限防上下文膨胀
      final perQueryLimit = explicitLimit != null
          ? explicitLimit.clamp(1, 15)
          : (queries.length > 6 ? 3 : 5);
      final batchResults = await Future.wait([
        for (final q in queries)
          _localSearcher(q, limit: perQueryLimit, category: category),
      ]);

      final buffer = StringBuffer();
      var totalHits = 0;
      for (var i = 0; i < queries.length; i++) {
        final q = queries[i];
        final hits = batchResults[i];
        totalHits += hits.length;
        buffer.writeln('本地词典检索 "$q" 结果：');
        if (hits.isEmpty) {
          buffer.writeln('（未找到匹配标签）');
        } else {
          for (final r in hits.take(perQueryLimit)) {
            buffer.writeln(_formatLocalSuggestionLine(r));
          }
        }
      }
      if (truncated.isNotEmpty) {
        buffer.writeln(
          '（单次批量上限 $_kMaxLocalBatchQueries 条，以下 ${truncated.length} 项未查：${truncated.join('、')}，可分批继续查询）',
        );
      }
      if (totalHits == 0) {
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '本地离线词典未找到与 ${queries.map((q) => '"$q"').join('、')} 匹配的标签，'
              '可尝试换更短的关键词或改用 action: "search" 语义搜词。'
              '${truncated.isNotEmpty ? '\n（单次批量上限 $_kMaxLocalBatchQueries 条，以下 ${truncated.length} 项未查：${truncated.join('、')}）' : ''}',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '本地词典查词失败: $e');
    }
  }
}
