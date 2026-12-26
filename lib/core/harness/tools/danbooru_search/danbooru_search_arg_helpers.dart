part of '../danbooru_search_tools.dart';

const int _kMaxLocalBatchQueries = 24;

final RegExp _tagSplitPattern = RegExp(r'[,，、;；\n]+');
final RegExp _cjkPattern = RegExp(r'[\u4E00-\u9FFF]');
final RegExp _naiWeightPattern = RegExp(r'^[+-]?\d+(?:\.\d+)?::(.*?)(?:::)?$');
final RegExp _sdWeightPattern = RegExp(r'^\((.+):\s*[+-]?\d+(?:\.\d+)?\)$');

/// 剥离误带入查词参数的外层权重壳（保留空格、连字符、中文与角色括号）
String _stripWeightShell(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return '';
  final naiMatch = _naiWeightPattern.firstMatch(s);
  if (naiMatch != null) {
    s = (naiMatch.group(1) ?? '').trim();
  }
  while (s.length >= 2) {
    if ((s.startsWith('{') && s.endsWith('}')) ||
        (s.startsWith('[') && s.endsWith(']'))) {
      s = s.substring(1, s.length - 1).trim();
      continue;
    }
    final sdMatch = _sdWeightPattern.firstMatch(s);
    if (sdMatch != null) {
      s = (sdMatch.group(1) ?? '').trim();
      continue;
    }
    break;
  }
  return s.replaceAll(r'\(', '(').replaceAll(r'\)', ')').trim();
}

/// 安全读取字符串参数（兼容 List / num / bool，杜绝弱类型强转崩溃）
String _parseTextArg(Object? raw) => parseTextArg(raw);

/// 安全读取整型参数（兼容 num 与数字字符串）
int _parseIntArg(Object? raw, int fallback) => parseIntArg(raw, fallback);

/// 安全读取布尔参数（兼容 bool 与 "true"/"false"/"1"/"0"）
bool _parseBoolArg(Object? raw, bool fallback) => parseBoolArg(raw, fallback);

/// 从常见别名键提取查询文本（query / queries / keyword / q / keywords / tags / tag）
String _extractQueryText(Map<String, dynamic> args) {
  for (final key in const [
    'query',
    'queries',
    'keyword',
    'q',
    'keywords',
    'tags',
    'tag',
  ]) {
    final text = _parseTextArg(args[key]);
    if (text.isNotEmpty) return text;
  }
  return '';
}

/// 从常见别名键提取批量查询列表（支持 queries / tags / keywords 数组或逗号/顿号分隔字符串）
///
/// 最多保留 [_kMaxLocalBatchQueries] 条去重后的查询词，超出部分放在 [truncated] 返回，
/// 避免大批量标签核验时静默丢弃尾部词条。
({List<String> queries, List<String> truncated}) _extractBatchQueries(
  Map<String, dynamic> args,
) {
  final out = <String>[];
  final seen = <String>{};

  void addItem(String item) {
    final clean = _stripWeightShell(item);
    if (clean.isNotEmpty && seen.add(clean.toLowerCase())) {
      out.add(clean);
    }
  }

  void collectRaw(Object? raw) {
    if (raw == null) return;
    if (raw is List) {
      for (final item in raw) {
        final text = _parseTextArg(item);
        if (text.isEmpty) continue;
        if (_tagSplitPattern.hasMatch(text)) {
          for (final part in text.split(_tagSplitPattern)) {
            addItem(part);
          }
        } else {
          addItem(text);
        }
      }
      return;
    }
    final text = _parseTextArg(raw);
    if (text.isEmpty) return;
    if (_tagSplitPattern.hasMatch(text)) {
      for (final part in text.split(_tagSplitPattern)) {
        addItem(part);
      }
    } else {
      addItem(text);
    }
  }

  for (final key in const [
    'queries',
    'tags',
    'keywords',
    'query',
    'keyword',
    'q',
    'tag',
  ]) {
    collectRaw(args[key]);
    if (out.isNotEmpty) break;
  }

  if (out.isEmpty) {
    return (queries: const [], truncated: const []);
  }
  if (out.length <= _kMaxLocalBatchQueries) {
    return (queries: List.unmodifiable(out), truncated: const []);
  }
  return (
    queries: List.unmodifiable(out.take(_kMaxLocalBatchQueries)),
    truncated: List.unmodifiable(out.skip(_kMaxLocalBatchQueries)),
  );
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

/// 从常见别名键提取种子标签（tags / tag / seed_tags / queries / query / keywords）
List<String> _extractSeedTags(Map<String, dynamic> args) {
  for (final key in const [
    'tags',
    'tag',
    'seed_tags',
    'queries',
    'query',
    'keywords',
  ]) {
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
        operation: 'resolve seed with local dictionary',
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
