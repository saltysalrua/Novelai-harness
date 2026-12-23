part of '../danbooru_search_tools.dart';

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
    final query = _extractQueryText(args);
    if (query.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：查询描述不能为空。',
        isError: true,
      );
    }

    final limit = _parseIntArg(args['limit'], 8).clamp(1, 30);
    final seg = _parseBoolArg(args['use_segmentation'], true);
    final includeWiki = _parseBoolArg(args['include_wiki'], false);
    final categories = _parseTagCategories(args);

    try {
      final results = await _withToolTimeout(
        _service.searchTags(
          query,
          limit: limit,
          useSegmentation: seg,
          categories: categories,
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
          '${includeWiki && r.wiki.isNotEmpty ? ' -- ${r.wiki.length > 160 ? '${r.wiki.substring(0, 160)}…' : r.wiki}' : ''}',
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
