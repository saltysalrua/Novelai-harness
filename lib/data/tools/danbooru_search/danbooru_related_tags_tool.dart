part of '../danbooru_search_tools.dart';

/// 2. Danbooru 关联推荐工具 (标签共现)
///
/// 给定若干已选标签，返回 Danbooru 图库中经常与它们共同出现的关联标签
/// (NPMI 共现，已过滤纯热度噪声)，辅助补全画面细节与角色特征。
class DanbooruRelatedTagsTool extends AgentTool {
  final DanbooruSearchService _service;
  final LocalTagSearcher? _localSearcher;

  DanbooruRelatedTagsTool({
    DanbooruSearchService? service,
    LocalTagSearcher? localTagSearcher,
  }) : _service = service ?? DanbooruSearchService.instance,
       _localSearcher = localTagSearcher,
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
    final prepared = await _prepareSeedTags(
      toolCallId: toolCallId,
      args: args,
      localSearcher: _localSearcher,
      emptyExample: '["maid", "twintails"]',
      unresolvedActionLabel: '查关联推荐',
    );
    if (prepared.error != null) return prepared.error!;
    final tags = prepared.tags;

    final limit = _parseIntArg(args['limit'], 8).clamp(1, 30);
    final includeWiki = _parseBoolArg(args['include_wiki'], false);
    final categories = _parseTagCategories(args);

    try {
      final corrections = <String, String>{};
      final results = await withToolTimeout(
        _service.relatedTags(
          tags,
          limit: limit,
          categories: categories,
          corrections: corrections,
        ),
        const Duration(seconds: 70),
        onTimeout: _danbooruTimeoutError,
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
      _writeSeedAndCorrectionHeaders(
        buffer,
        resolvedSeeds: prepared.resolvedSeeds,
        unresolvedSeeds: prepared.unresolvedSeeds,
        corrections: corrections,
      );
      for (final r in results.take(limit)) {
        final zh = r.cnHead;
        buffer.writeln(
          '- ${r.tag.replaceAll('_', ' ')}${zh != null ? ' ($zh)' : ''}'
          '${includeWiki && r.wiki.isNotEmpty ? ' -- ${r.wiki.length > 160 ? '${r.wiki.substring(0, 160)}…' : r.wiki}' : ''}'
          '${r.sources.isNotEmpty ? ' [来自: ${r.sources.join(',')}]' : ''}',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: buffer.toString().trim(),
      );
    } on DanbooruSearchException catch (e) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '关联推荐失败: ${e.message}',
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '关联推荐失败: $e');
    }
  }
}
