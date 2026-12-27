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
    final prepared = await _prepareSeedTags(
      toolCallId: toolCallId,
      args: args,
      localSearcher: _localSearcher,
      emptyExample: '["flat_color", "1girl"]',
      unresolvedActionLabel: '推荐画师',
    );
    if (prepared.error != null) return prepared.error!;
    final tags = prepared.tags;

    final limit = _parseIntArg(args['limit'], 12).clamp(1, 100);
    final minCooc = _parseIntArg(args['min_cooc'], 3).clamp(1, 100);

    try {
      final corrections = <String, String>{};
      final results = await withToolTimeout(
        _service.recommendArtists(
          tags,
          limit: limit,
          minCooc: minCooc,
          corrections: corrections,
        ),
        const Duration(seconds: 130),
        onTimeout: _danbooruTimeoutError,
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
      _writeSeedAndCorrectionHeaders(
        buffer,
        resolvedSeeds: prepared.resolvedSeeds,
        unresolvedSeeds: prepared.unresolvedSeeds,
        corrections: corrections,
      );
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
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '画师推荐失败: ${e.message}',
      );
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '画师推荐失败: $e');
    }
  }
}
