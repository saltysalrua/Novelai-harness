import 'dart:async';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_search_service.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';

final RegExp _tagSplitPattern = RegExp(r'[,，、;；\n]+');
final RegExp _cjkPattern = RegExp(r'[\u4E00-\u9FFF]');

/// 安全读取字符串参数（兼容 List / num / bool，杜绝弱类型强转崩溃）
String _parseTextArg(Object? raw) {
  return switch (raw) {
    null => '',
    String s => s.trim(),
    List<Object?> l =>
      l.map(_parseTextArg).where((s) => s.isNotEmpty).join(', '),
    _ => raw.toString().trim(),
  };
}

/// 安全读取整型参数（兼容 num 与数字字符串）
int _parseIntArg(Object? raw, int fallback) {
  return switch (raw) {
    int i => i,
    num n => n.toInt(),
    String s => int.tryParse(s.trim()) ?? fallback,
    _ => fallback,
  };
}

/// 安全读取布尔参数（兼容 bool 与 "true"/"false"/"1"/"0"）
bool _parseBoolArg(Object? raw, bool fallback) {
  return switch (raw) {
    bool b => b,
    num n => n != 0,
    String s => switch (s.trim().toLowerCase()) {
      'true' || '1' || 'yes' || 'on' => true,
      'false' || '0' || 'no' || 'off' => false,
      _ => fallback,
    },
    _ => fallback,
  };
}

/// 从常见别名键提取查询文本（query / keyword / q / keywords / tags）
String _extractQueryText(Map<String, dynamic> args) {
  for (final key in const ['query', 'keyword', 'q', 'keywords', 'tags']) {
    final text = _parseTextArg(args[key]);
    if (text.isNotEmpty) return text;
  }
  return '';
}

/// 从常见别名键提取批量查询列表（支持 queries 数组或逗号/顿号分隔 query）
List<String> _extractBatchQueries(Map<String, dynamic> args) {
  final rawQueries = args['queries'];
  final out = <String>[];
  final seen = <String>{};

  void addItem(String item) {
    final clean = item.trim();
    if (clean.isNotEmpty && seen.add(clean.toLowerCase())) {
      out.add(clean);
    }
  }

  if (rawQueries is List) {
    for (final item in rawQueries) {
      final text = _parseTextArg(item);
      if (text.isNotEmpty) addItem(text);
    }
  } else if (rawQueries is String && rawQueries.trim().isNotEmpty) {
    for (final part in rawQueries.split(_tagSplitPattern)) {
      addItem(part);
    }
  }

  if (out.isNotEmpty) return out.take(8).toList(growable: false);

  final single = _extractQueryText(args);
  if (single.isEmpty) return const [];
  if (_tagSplitPattern.hasMatch(single)) {
    for (final part in single.split(_tagSplitPattern)) {
      addItem(part);
    }
    if (out.length > 1) return out.take(8).toList(growable: false);
  }
  return [single];
}

/// 解析种子标签列表（兼容数组、数组内含逗号串、逗号/顿号/分号分隔字符串，并剥离权重语法）
List<String> _parseSeedTags(Object? rawTags) {
  final rawItems = <String>[];
  if (rawTags is List) {
    for (final entry in rawTags) {
      final text = _parseTextArg(entry);
      if (text.isEmpty) continue;
      if (_tagSplitPattern.hasMatch(text)) {
        rawItems.addAll(text.split(_tagSplitPattern));
      } else {
        rawItems.add(text);
      }
    }
  } else {
    final text = _parseTextArg(rawTags);
    if (text.isNotEmpty) {
      rawItems.addAll(text.split(_tagSplitPattern));
    }
  }
  return DanbooruSearchService.normalizeSeedTags(rawItems);
}

/// 从常见别名键提取种子标签（tags / tag / seed_tags / query / keywords）
List<String> _extractSeedTags(Map<String, dynamic> args) {
  for (final key in const ['tags', 'tag', 'seed_tags', 'query', 'keywords']) {
    final parsed = _parseSeedTags(args[key]);
    if (parsed.isNotEmpty) return parsed;
  }
  return const [];
}

/// 解析单个 Danbooru 标签分类名
DanbooruTagCategory? _parseTagCategory(Object? raw) {
  final text = _parseTextArg(raw).toLowerCase();
  return switch (text) {
    'general' || '通用' || '0' => DanbooruTagCategory.general,
    'artist' || '画师' || '1' => DanbooruTagCategory.artist,
    'copyright' || '作品' || '系列' || '3' => DanbooruTagCategory.copyright,
    'character' || '角色' || '4' => DanbooruTagCategory.character,
    'meta' || '元数据' || '5' => DanbooruTagCategory.meta,
    _ => null,
  };
}

/// 解析分类过滤参数（同时兼容 category / categories，单值、逗号串或数组）
List<DanbooruTagCategory>? _parseTagCategories(Map<String, dynamic> args) {
  final raw = args['categories'] ?? args['category'];
  if (raw == null) return null;

  final seen = <DanbooruTagCategory>{};
  final result = <DanbooruTagCategory>[];

  void collect(Object? item) {
    if (item is List) {
      for (final child in item) {
        collect(child);
      }
      return;
    }
    final text = _parseTextArg(item);
    if (text.isEmpty) return;
    for (final part in text.split(_tagSplitPattern)) {
      final cat = _parseTagCategory(part);
      if (cat != null && seen.add(cat)) {
        result.add(cat);
      }
    }
  }

  collect(raw);
  return result.isEmpty ? null : result;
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

/// 将含中文的非标准种子词通过本地离线词典预解析为标准英文 Danbooru 标签
Future<
  ({List<String> seeds, Map<String, String> resolved, List<String> unresolved})
>
_resolveSeedsWithLocalDict(
  List<String> rawSeeds,
  LocalTagSearcher localSearcher,
) async {
  final seeds = <String>[];
  final seen = <String>{};
  final resolved = <String, String>{};
  final unresolved = <String>[];

  for (final seed in rawSeeds) {
    if (!_cjkPattern.hasMatch(seed)) {
      if (seen.add(seed)) seeds.add(seed);
      continue;
    }
    try {
      final hits = await localSearcher(seed, limit: 3);
      if (hits.isNotEmpty) {
        final canonical = DanbooruSearchService.normalizeSeedTag(
          hits.first.tag,
        );
        if (canonical.isNotEmpty) {
          resolved[seed] = canonical;
          if (seen.add(canonical)) seeds.add(canonical);
          continue;
        }
      }
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'DanbooruSearchTools',
        operation: 'resolveCjkSeedTag',
        error: e,
        stackTrace: st,
      );
    }
    unresolved.add(seed);
  }

  return (seeds: seeds, resolved: resolved, unresolved: unresolved);
}

/// 格式化单条本地词典检索结果行
String _formatLocalSuggestionLine(TagSuggestion r) {
  final zh = r.translation?.trim();
  final catLabel =
      r.customCategoryLabel ??
      (r.category != DanbooruTagCategory.general ? r.category.label : null);
  final metaParts = <String>[
    if (r.postCount > 0) '热度: ${formatTagCount(r.postCount)}',
    ?catLabel,
    if (r.matchedAlias != null && r.matchedAlias!.isNotEmpty)
      '别名: ${r.matchedAlias}',
  ];
  return '- ${r.tag}${zh != null && zh.isNotEmpty ? ' ($zh)' : ''}'
      '${metaParts.isNotEmpty ? ' [${metaParts.join(' / ')}]' : ''}';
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
             '统一执行本地离线词典查词、Danbooru 语义搜词、共现关联推荐、画师推荐与 NovelAI 官方标签联想。通过 action 选择：\n'
             '- local: 毫秒级查询本地离线 Danbooru + NovelAI 官方标签词典（query 或 queries，支持中英文、别名、批量多词与 category 过滤，零网络耗时，查常规标签首选）；\n'
             '- search: 在线中英文语义向量检索标准 Danbooru 标签（query，适合复杂画面描述，耗时约 10~30 秒；在线不可用时自动降级本地离线词典）；\n'
             '- related: 基于已有标签推荐高频共现标签（tags，支持数组或逗号分隔字符串，中文种子词会自动经本地词典转英文）；\n'
             '- artists: 基于题材/画风标签推荐擅长画师（tags，支持数组或逗号分隔字符串，可用 min_cooc 调门槛）；\n'
             '- suggest: NovelAI 官方前缀标签联想（query，不可用时自动回退本地词典）。',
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
               'description': '检索关键词或前缀，支持逗号分隔多词批量查 (local / search / suggest)',
             },
             'queries': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量离线查词列表，最多 8 条 (local)',
             },
             'tags': {
               'type': 'array',
               'items': {'type': 'string'},
               'description':
                   '参考种子标签列表，如 ["maid", "twintails"] (related / artists)',
             },
             'category': {
               'type': 'string',
               'enum': ['General', 'Character', 'Copyright', 'Artist', 'Meta'],
               'description': '可选标签分类过滤 (local / search / related)',
             },
             'include_wiki': {
               'type': 'boolean',
               'description': '是否返回简短中文简介，默认 false (search / related)',
             },
             'use_segmentation': {
               'type': 'boolean',
               'description':
                   '语义搜词是否自动拆分长句（查询单一概念时设为 false 更精准），默认 true (search)',
             },
             'limit': {'type': 'integer', 'description': '返回数量上限'},
             'min_cooc': {
               'type': 'integer',
               'description': '画师推荐的最小共现次数门槛，默认 3 (artists)',
             },
           },
           'required': ['action'],
         },
       );

  /// 旧拆分 Danbooru 工具名 -> 统一工具 action 映射（供 Harness / Pipeline 透明兼容）
  static const Map<String, String> legacyToolActions = {
    'danbooru_search_tags': 'search',
    'search_danbooru_tags': 'search',
    'danbooru_related_tags': 'related',
    'danbooru_recommend_artists': 'artists',
    'novelai_suggest_tags': 'suggest',
  };

  /// 根据旧工具名解析对应 action；非旧工具名返回 null
  static String? legacyActionForToolName(String toolName) =>
      legacyToolActions[toolName.trim().toLowerCase()];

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
    final raw = _parseTextArg(args['action']).toLowerCase();
    if (raw.isEmpty) {
      final hasQuery =
          _parseTextArg(args['query']).isNotEmpty ||
          args['queries'] != null ||
          _parseTextArg(args['keyword']).isNotEmpty ||
          _parseTextArg(args['q']).isNotEmpty;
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
      'tags' => 'local',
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
      _ => ToolResult(
        toolCallId: toolCallId,
        content:
            '错误：danbooru_tags 的 action 必须是 local / search / related / artists / suggest'
            '（收到 "${_parseTextArg(args['action'])}"）。'
            '常用示例：{"action": "local", "query": "白丝"} 或 {"action": "related", "tags": ["maid"]}。',
        isError: true,
      ),
    };
  }

  Future<ToolResult> _executeSemanticSearchWithFallback(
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

    final result = await _searchTool.execute(toolCallId, args);
    if (!result.isError) return result;

    // 在线语义检索失败（超时/休眠/限流/网络故障等）时，自动降级到本地离线词典兜底
    final limit = _parseIntArg(args['limit'], 8).clamp(1, 30);
    final categories = _parseTagCategories(args);
    final primaryCategory = categories?.length == 1 ? categories!.first : null;
    final fallbackHits = await _fallbackLocalSearch(
      query,
      limit: limit,
      category: primaryCategory,
    );
    if (fallbackHits.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content:
            '${result.content}。已尝试回退本地离线词典也未命中，'
            '请拆分为更简短的单个中英文关键词调用 action: "local"。',
        isError: true,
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
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：查询词不能为空。',
        isError: true,
      );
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

    final limit = _parseIntArg(args['limit'], 10).clamp(1, 30);
    final categories = _parseTagCategories(args);
    final primaryCategory = categories?.length == 1 ? categories!.first : null;
    final localHits = await _fallbackLocalSearch(
      query,
      limit: limit,
      category: primaryCategory,
    );
    if (localHits.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '$fallbackReason，且本地离线词典未找到 "$query" 相关标签。',
        isError: true,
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
    final queries = _extractBatchQueries(args);
    if (queries.isEmpty) {
      return ToolResult(
        toolCallId: toolCallId,
        content: '错误：查询词不能为空（请传入 query 或 queries）。',
        isError: true,
      );
    }

    final limit = _parseIntArg(args['limit'], 15).clamp(1, 30);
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

      // 批量多词查询：并行查本地离线词典，避免逗号拼接串查空
      final perQueryLimit = limit.clamp(1, 10);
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
      if (totalHits == 0) {
        return ToolResult(
          toolCallId: toolCallId,
          content:
              '本地离线词典未找到与 ${queries.map((q) => '"$q"').join('、')} 匹配的标签，'
              '可尝试换更短的关键词或改用 action: "search" 语义搜词。',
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
