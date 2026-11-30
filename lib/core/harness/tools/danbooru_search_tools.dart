import 'dart:async';

import '../../../data/models/tag_models.dart';
import '../../../data/services/danbooru_search_service.dart';
import '../../../data/services/tag_dictionary_service.dart';
import '../types.dart';
import 'agent_tool.dart';

/// 解析 tags 参数（同时兼容字符串数组与逗号/顿号分隔字符串）
List<String> _parseSeedTags(dynamic rawTags) {
  if (rawTags is List) {
    return rawTags
        .map((e) => e.toString().trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }
  if (rawTags is String && rawTags.trim().isNotEmpty) {
    return rawTags
        .split(RegExp(r'[,，、\n]+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }
  return const [];
}

/// 解析 Danbooru 标签分类参数
DanbooruTagCategory? _parseTagCategory(String? raw) {
  return switch (raw?.trim().toLowerCase()) {
    'general' || '通用' => DanbooruTagCategory.general,
    'character' || '角色' => DanbooruTagCategory.character,
    'copyright' || '作品' => DanbooruTagCategory.copyright,
    'artist' || '画师' => DanbooruTagCategory.artist,
    'meta' || '元数据' => DanbooruTagCategory.meta,
    _ => null,
  };
}

/// 本地离线标签词典检索回调签名
typedef LocalTagSearcher =
    Future<List<TagSuggestion>> Function(
      String query, {
      int limit,
      DanbooruTagCategory? category,
    });

/// 工具执行超时兜底 (服务层已各自设了 60~120s 超时，这里再垫一层)
Future<T> _withToolTimeout<T>(Future<T> future, Duration timeout) async {
  try {
    return await future.timeout(timeout);
  } on TimeoutException {
    throw const DanbooruSearchException('请求超时，请稍后重试或简化查询');
  }
}

/// 1. Danbooru 语义搜词工具 (中文/英文自然语言描述 -> 标准标签)
///
/// 数据源为 SAkizuki/DanbooruSearch (HF Space 公开 API)，基于 4 维语义向量
/// 匹配，支持模糊描述、拼写容错与中文查词。适合把「想要什么画面」的
/// 自然语言转成 Danbooru 标签，与离线词库的前缀补全互补。
class DanbooruSearchTagsTool extends AgentTool {
  final DanbooruSearchService _service;

  DanbooruSearchTagsTool({DanbooruSearchService? service})
    : _service = service ?? DanbooruSearchService.instance,
      super(
        name: 'danbooru_search_tags',
        label: 'Danbooru 语义搜词',
        description:
            '用中文或英文的自然语言描述查找对应的 Danbooru 标准标签。'
            '基于语义向量匹配，支持模糊概念、整段画面描述、拼写容错与中文查询'
            '（例如"白色水手服的少女"或"雨中奔跑的城市街道"）。'
            '查询单一概念时结果更精准；返回标签、中文名与热度；简介通过 include_wiki 按需读取。'
            '注意：语义检索较慢（10~30 秒），不要在单轮对话里高频调用。',
        parameters: {
          'type': 'object',
          'properties': {
            'query': {'type': 'string', 'description': '自然语言描述或概念（中文或英文均可）'},
            'include_wiki': {
              'type': 'boolean',
              'description': '返回简短简介，默认 false',
            },
            'limit': {'type': 'integer', 'description': '返回条数上限（默认 8，最大 30）'},
            'category': {
              'type': 'string',
              'enum': ['General', 'Character', 'Copyright', 'Artist', 'Meta'],
              'description': '可选：仅返回指定类别的标签（默认检索 General/Character/Copyright）',
            },
            'use_segmentation': {
              'type': 'boolean',
              'description':
                  '是否开启智能分词：开启后自动拆分长句中的概念分别检索再合并'
                  '（适合完整画面描述）；查询单一概念时设为 false 更精准（默认 true）',
            },
          },
          'required': ['query'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：查询描述不能为空。',
        isError: true,
      );
    }

    final limit = ((args['limit'] as num?)?.toInt() ?? 8).clamp(1, 30);
    final seg = args['use_segmentation'] as bool? ?? true;
    final category = _parseTagCategory(args['category'] as String?);

    try {
      final results = await _withToolTimeout(
        _service.searchTags(
          query,
          limit: limit,
          useSegmentation: seg,
          categories: category != null ? [category] : null,
        ),
        const Duration(seconds: 100),
      );

      if (results.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '未找到与 "$query" 匹配的标签，可尝试更具体的描述或改用 action: "local" 查离线词典。',
        );
      }

      final buffer = StringBuffer();
      buffer.writeln('语义搜词 "$query" 结果：');
      for (final r in results.take(limit)) {
        final zh = r.cnHead;
        buffer.writeln(
          '- ${r.tag}${zh != null ? ' ($zh)' : ''}'
          ' [热度: ${formatTagCount(r.count)}${r.category != DanbooruTagCategory.general ? ' / ${r.category.label}' : ''}]'
          '${args['include_wiki'] == true && r.wiki.isNotEmpty ? ' -- ${r.wiki.length > 160 ? '${r.wiki.substring(0, 160)}…' : r.wiki}' : ''}',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } on DanbooruSearchException catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '语义搜词失败: ${e.message}',
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '语义搜词失败: $e',
        isError: true,
      );
    }
  }
}

/// 2. Danbooru 关联推荐工具 (标签共现)
///
/// 给定若干已选标签，返回 Danbooru 图库中经常与它们共同出现的关联标签
/// (NPMI 共现，已过滤纯热度噪声)，辅助补全画面细节与角色特征。
class DanbooruRelatedTagsTool extends AgentTool {
  final DanbooruSearchService _service;

  DanbooruRelatedTagsTool({DanbooruSearchService? service})
    : _service = service ?? DanbooruSearchService.instance,
      super(
        name: 'danbooru_related_tags',
        label: 'Danbooru 关联推荐',
        description:
            '给定一组 Danbooru 标签，推荐在图库中经常与它们共同出现的关联标签'
            '（基于共现统计，NPMI 评分）。适合补全画面细节、查角色典型特征'
            '（服装/配件/表情）、或探索某主题的标签体系。支持多个标签组合取交集推荐。'
            '输入拼写错误会自动纠错为标准标签。响应约需 10~30 秒。',
        parameters: {
          'type': 'object',
          'properties': {
            'tags': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '种子标签列表（Danbooru 英文标签名，如 ["maid", "twintails"]）',
            },
            'include_wiki': {
              'type': 'boolean',
              'description': '返回简短简介，默认 false',
            },
            'limit': {'type': 'integer', 'description': '返回条数上限（默认 8，最大 30）'},
            'category': {
              'type': 'string',
              'enum': ['General', 'Character', 'Copyright', 'Artist', 'Meta'],
              'description': '可选：仅返回指定类别的标签（默认不过滤）',
            },
          },
          'required': ['tags'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final tags = _parseSeedTags(args['tags']);
    if (tags.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：种子标签列表不能为空。',
        isError: true,
      );
    }

    final limit = ((args['limit'] as num?)?.toInt() ?? 8).clamp(1, 30);
    final category = _parseTagCategory(args['category'] as String?);

    try {
      final corrections = <String, String>{};
      final results = await _withToolTimeout(
        _service.relatedTags(
          tags,
          limit: limit,
          categories: category != null ? [category] : null,
          corrections: corrections,
        ),
        const Duration(seconds: 70),
      );

      if (results.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '未找到与 ${tags.join(', ')} 关联的标签'
              '${corrections.isNotEmpty ? '（已自动纠错: ${corrections.entries.map((e) => '${e.key}->${e.value}').join(', ')}）' : ''}。',
        );
      }

      final buffer = StringBuffer();
      buffer.writeln('关联推荐（种子: ${tags.join(', ')}）：');
      if (corrections.isNotEmpty) {
        buffer.writeln(
          '已自动纠错: ${corrections.entries.map((e) => '${e.key} -> ${e.value}').join(', ')}',
        );
      }
      for (final r in results.take(limit)) {
        final zh = r.cnHead;
        buffer.writeln(
          '- ${r.tag.replaceAll('_', ' ')}${zh != null ? ' ($zh)' : ''}'
          '${args['include_wiki'] == true && r.wiki.isNotEmpty ? ' -- ${r.wiki.length > 160 ? '${r.wiki.substring(0, 160)}…' : r.wiki}' : ''}'
          '${r.sources.isNotEmpty ? ' [来自: ${r.sources.join(',')}]' : ''}',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } on DanbooruSearchException catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '关联推荐失败: ${e.message}',
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '关联推荐失败: $e',
        isError: true,
      );
    }
  }
}

/// 3. 推荐擅长画师工具 (标签-画师 NPMI 共现)
///
/// 给定标签列表，推荐擅长绘制这些元素的画师，附共现次数与该画师
/// 最常绘制的标签画像，可直接用于提示词的 artist: 或 by_ 画风控制。
class DanbooruRecommendArtistsTool extends AgentTool {
  final DanbooruSearchService _service;

  DanbooruRecommendArtistsTool({DanbooruSearchService? service})
    : _service = service ?? DanbooruSearchService.instance,
      super(
        name: 'danbooru_recommend_artists',
        label: '推荐擅长画师',
        description:
            '给定一组 Danbooru 标签（角色/画风/画面元素），推荐擅长绘制这些内容的画师'
            '（基于标签-画师 NPMI 共现统计）。适合根据角色或风格标签找画师、'
            '为提示词加入画师串。返回画师名、共现次数与其最常绘制的标签。'
            '注意：该查询较慢（30~60 秒），单轮对话调用一次即可。',
        parameters: {
          'type': 'object',
          'properties': {
            'tags': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '种子标签列表（如 ["flat_color", "1girl"] 或角色标签）',
            },
            'limit': {
              'type': 'integer',
              'description': '返回画师数量上限（默认 12，最大 100）',
            },
            'min_cooc': {
              'type': 'integer',
              'description': '单个 (标签, 画师) 对的最小共现次数门槛（默认 3）',
            },
          },
          'required': ['tags'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final tags = _parseSeedTags(args['tags']);
    if (tags.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：种子标签列表不能为空。',
        isError: true,
      );
    }

    final limit = ((args['limit'] as num?)?.toInt() ?? 12).clamp(1, 100);
    final minCooc = ((args['min_cooc'] as num?)?.toInt() ?? 3).clamp(1, 100);

    try {
      final corrections = <String, String>{};
      final results = await _withToolTimeout(
        _service.recommendArtists(
          tags,
          limit: limit,
          minCooc: minCooc,
          corrections: corrections,
        ),
        const Duration(seconds: 130),
      );

      if (results.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '未找到擅长绘制 ${tags.join(', ')} 的画师'
              '${corrections.isNotEmpty ? '（已自动纠错: ${corrections.entries.map((e) => '${e.key}->${e.value}').join(', ')}）' : ''}，'
              '可尝试更通用的标签或降低 min_cooc 门槛。',
        );
      }

      final buffer = StringBuffer();
      buffer.writeln('擅长绘制 ${tags.join(', ')} 的画师推荐：');
      if (corrections.isNotEmpty) {
        buffer.writeln(
          '已自动纠错: ${corrections.entries.map((e) => '${e.key} -> ${e.value}').join(', ')}',
        );
      }
      for (final r in results) {
        buffer.writeln(
          '- ${r.artist} (共现: ${r.coocCount}, 总作品: ${formatTagCount(r.postCount)}'
          '${r.sources.isNotEmpty ? ', 命中: ${r.sources.join(',')}' : ''})',
        );
        if (r.topTags.isNotEmpty) {
          buffer.writeln('  常画: ${r.topTags.take(8).join(', ')}');
        }
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } on DanbooruSearchException catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '画师推荐失败: ${e.message}',
        isError: true,
      );
    } catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '画师推荐失败: $e',
        isError: true,
      );
    }
  }
}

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
  }) : _searchTool = DanbooruSearchTagsTool(service: service),
       _relatedTool = DanbooruRelatedTagsTool(service: service),
       _artistsTool = DanbooruRecommendArtistsTool(service: service),
       _localSearcher = localTagSearcher ?? _defaultLocalSearch,
       super(
         name: 'danbooru_tags',
         label: 'Danbooru 搜词与画师推荐',
         description:
             '统一执行本地离线词典查词、Danbooru 语义搜词、共现关联推荐、画师推荐与 NovelAI 官方标签联想。通过 action 选择：\n'
             '- local: 毫秒级查询本地离线 Danbooru + NovelAI 官方标签词典（query，支持中英文、别名与 category 过滤，零网络耗时，查常规标签首选）；\n'
             '- search: 在线中英文语义向量检索标准 Danbooru 标签（query，适合复杂画面描述，耗时约 10~30 秒）；\n'
             '- related: 基于已有标签推荐高频共现标签（tags，支持数组或逗号分隔字符串）；\n'
             '- artists: 基于题材/画风标签推荐擅长画师（tags，支持数组或逗号分隔字符串）；\n'
             '- suggest: NovelAI 官方前缀标签联想（query）。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['local', 'search', 'related', 'artists', 'suggest'],
               'description':
                   '操作类型：local (离线秒查，推荐) / search / related / artists / suggest',
             },
             'query': {
               'type': 'string',
               'description': '检索关键词或前缀 (local / search / suggest)',
             },
             'tags': {
               'description': '参考标签列表或逗号分隔字符串 (related / artists)',
             },
             'category': {
               'type': 'string',
               'description': '可选标签分类过滤 (local / search / related，如 General/Character/Copyright/Artist/Meta)',
             },
             'include_wiki': {
               'type': 'boolean',
               'description': '是否返回简短中文简介，默认 false (search / related)',
             },
             'use_segmentation': {
               'type': 'boolean',
               'description': '语义搜词是否自动拆分长句（查询单一概念时设为 false 更精准），默认 true (search)',
             },
             'limit': {'type': 'integer', 'description': '返回数量上限'},
           },
           'required': ['action'],
         },
       );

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

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = (args['action'] as String?)?.trim().toLowerCase() ?? '';
    return switch (action) {
      'local' || 'dict' || 'offline' => _executeLocalSearch(toolCallId, args),
      'search' => _searchTool.execute(toolCallId, args),
      'related' => _relatedTool.execute(toolCallId, args),
      'artists' => _artistsTool.execute(toolCallId, args),
      'suggest' => suggestTool != null
          ? suggestTool!.execute(toolCallId, args)
          : ToolResult(
              toolCallId: toolCallId,
              content: '当前运行时未启用 NovelAI 官方标签联想，请改用 action: "local" 或 "search"。',
              isError: true,
            ),
      _ => ToolResult(
        toolCallId: toolCallId,
        content:
            '错误：danbooru_tags 的 action 必须是 local / search / related / artists / suggest。',
        isError: true,
      ),
    };
  }

  Future<ToolResult> _executeLocalSearch(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：查询词不能为空。',
        isError: true,
      );
    }
    final limit = ((args['limit'] as num?)?.toInt() ?? 15).clamp(1, 30);
    final category = _parseTagCategory(args['category'] as String?);
    try {
      final results = await _localSearcher(
        query,
        limit: limit,
        category: category,
      );
      if (results.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content: '本地离线词典未找到与 "$query" 匹配的标签，可尝试换词或改用 action: "search" 语义搜词。',
        );
      }
      final buffer = StringBuffer('本地词典检索 "$query" 结果：\n');
      for (final r in results.take(limit)) {
        final zh = r.translation?.trim();
        final catLabel = r.customCategoryLabel ??
            (r.category != DanbooruTagCategory.general ? r.category.label : null);
        final metaParts = <String>[
          if (r.postCount > 0) '热度: ${formatTagCount(r.postCount)}',
          ?catLabel,
          if (r.matchedAlias != null && r.matchedAlias!.isNotEmpty)
            '别名: ${r.matchedAlias}',
        ];
        buffer.writeln(
          '- ${r.tag}${zh != null && zh.isNotEmpty ? ' ($zh)' : ''}'
          '${metaParts.isNotEmpty ? ' [${metaParts.join(' / ')}]' : ''}',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } catch (e) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '本地词典查词失败: $e',
        isError: true,
      );
    }
  }
}
