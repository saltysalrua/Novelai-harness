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
    final rawSeeds = _extractSeedTags(args);
    if (rawSeeds.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：种子标签列表不能为空（请通过 tags 传入英文标签列表，如 ["maid", "twintails"]）。',
        isError: true,
      );
    }

    var tags = rawSeeds;
    var resolvedSeeds = const <String, String>{};
    var unresolvedSeeds = const <String>[];
    if (_localSearcher != null && rawSeeds.any(_cjkPattern.hasMatch)) {
      final resolved = await _resolveSeedsWithLocalDict(
        rawSeeds,
        _localSearcher,
      );
      tags = resolved.seeds;
      resolvedSeeds = resolved.resolved;
      unresolvedSeeds = resolved.unresolved;
      if (tags.isEmpty) {
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '错误：种子标签 ${unresolvedSeeds.join(', ')} 均为中文且离线词典未能匹配到标准英文标签，'
              '请先调用 danbooru_tags(action: "local") 查出标准英文标签后再查关联推荐。',
          isError: true,
        );
      }
    }

    final limit = _parseIntArg(args['limit'], 8).clamp(1, 30);
    final includeWiki = _parseBoolArg(args['include_wiki'], false);
    final categories = _parseTagCategories(args);

    try {
      final corrections = <String, String>{};
      final results = await _withToolTimeout(
        _service.relatedTags(
          tags,
          limit: limit,
          categories: categories,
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
      if (resolvedSeeds.isNotEmpty) {
        buffer.writeln(
          '已自动解析中文种子词: ${resolvedSeeds.entries.map((e) => '${e.key} -> ${e.value}').join(', ')}',
        );
      }
      if (unresolvedSeeds.isNotEmpty) {
        buffer.writeln('已忽略未解析中文词: ${unresolvedSeeds.join(', ')}');
      }
      if (corrections.isNotEmpty) {
        buffer.writeln(
          '已自动纠错: ${corrections.entries.map((e) => '${e.key} -> ${e.value}').join(', ')}',
        );
      }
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
