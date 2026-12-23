part of '../danbooru_search_tools.dart';

/// 3. 推荐擅长画师工具 (标签-画师 NPMI 共现)
///
/// 给定标签列表，推荐擅长绘制这些元素的画师，附共现次数与该画师
/// 最常绘制的标签画像，可直接用于提示词的 artist: 或 by_ 画风控制。
class DanbooruRecommendArtistsTool extends AgentTool {
  final DanbooruSearchService _service;
  final LocalTagSearcher? _localSearcher;

  DanbooruRecommendArtistsTool({
    DanbooruSearchService? service,
    LocalTagSearcher? localTagSearcher,
  }) : _service = service ?? DanbooruSearchService.instance,
       _localSearcher = localTagSearcher,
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
    final rawSeeds = _extractSeedTags(args);
    if (rawSeeds.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：种子标签列表不能为空（请通过 tags 传入英文标签列表，如 ["flat_color", "1girl"]）。',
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
              '请先调用 danbooru_tags(action: "local") 查出标准英文标签后再推荐画师。',
          isError: true,
        );
      }
    }

    final limit = _parseIntArg(args['limit'], 12).clamp(1, 100);
    final minCooc = _parseIntArg(args['min_cooc'], 3).clamp(1, 100);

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
