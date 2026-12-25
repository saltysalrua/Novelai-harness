part of '../danbooru_search_tools.dart';

final RegExp _tagSplitPattern = RegExp(r'[,，、;；\n]+');
final RegExp _cjkPattern = RegExp(r'[\u4E00-\u9FFF]');

/// 安全读取字符串参数（兼容 List / num / bool，杜绝弱类型强转崩溃）
String _parseTextArg(Object? raw) {
  return switch (raw) {
    null => '',
    final String s => s.trim(),
    final List<Object?> l =>
      l.map(_parseTextArg).where((s) => s.isNotEmpty).join(', '),
    _ => raw.toString().trim(),
  };
}

/// 安全读取整型参数（兼容 num 与数字字符串）
int _parseIntArg(Object? raw, int fallback) {
  return switch (raw) {
    final int i => i,
    final num n => n.toInt(),
    final String s => int.tryParse(s.trim()) ?? fallback,
    _ => fallback,
  };
}

/// 安全读取布尔参数（兼容 bool 与 "true"/"false"/"1"/"0"）
bool _parseBoolArg(Object? raw, bool fallback) {
  return switch (raw) {
    final bool b => b,
    final num n => n != 0,
    final String s => switch (s.trim().toLowerCase()) {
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
