part of 'tag_dictionary_service.dart';

/// 内部词条结构 (内存极简化存储，节省内存开销；查询用的小写/空格形态在解析时一次性预计算)
class _DictEntry {
  final String tag;
  final String tagLower; // 小写形态 (查询预匹配)
  final String tagSpaced; // 下划线转空格的小写形态 (查询预匹配)
  final int count;
  final double popularityBoost; // 基于热度的对数加权 (解析期预计算)
  final String? zh;
  final String zhLower; // 中文释义小写形态 (中文查询预匹配)
  final List<String> aliases;
  final DanbooruTagCategory category;

  /// NovelAI 官方专属词条的分组胶囊文案 (Danbooru 词条为 null)
  final String? specialLabel;

  const _DictEntry({
    required this.tag,
    required this.tagLower,
    required this.tagSpaced,
    required this.count,
    this.popularityBoost = 0.0,
    this.zh,
    this.zhLower = '',
    this.aliases = const [],
    this.category = DanbooruTagCategory.general,
    this.specialLabel,
  });
}

/// 后台 Isolate 顶层解析函数
List<_DictEntry> _parseDanbooruTsv(String raw) {
  final list = <_DictEntry>[];
  final lines = const LineSplitter().convert(raw);

  for (final line in lines) {
    if (line.isEmpty) continue;
    final f = line.split('\t');
    if (f.length < 2) continue;

    final tag = f[0].trim();
    if (tag.isEmpty) continue;

    final count = int.tryParse(f[1]) ?? 0;
    // 过滤使用次数 < 10 的极低频冷门词，大幅精简内存
    if (count < 10) continue;

    String? zh;
    String zhSearchLower = '';
    if (f.length > 2 && f[2].trim().isNotEmpty) {
      final rawZh = f[2].trim();
      zhSearchLower = rawZh.toLowerCase();
      // 社区词库逗号/分号多释义取首段展示 (保留 '/' 以免截断 Fate/Grand Order、乱马1/2、束缚带/背带)；
      // 完整原始多释义全部保留在 zhSearchLower 参与检索，防止次要释义搜索不到。
      var cut = rawZh.length;
      for (final sep in const [',', '，', '、', ';', '；', '|']) {
        final idx = rawZh.indexOf(sep);
        if (idx >= 0 && idx < cut) cut = idx;
      }
      final first = rawZh.substring(0, cut).trim();
      if (first.isNotEmpty) zh = first;
    }

    List<String> aliases = const <String>[];
    if (f.length > 3 && f[3].trim().isNotEmpty) {
      final parsedAliases = <String>[];
      for (final a in f[3].split(',')) {
        final trimmed = a.trim();
        if (trimmed.isNotEmpty) parsedAliases.add(trimmed);
      }
      if (parsedAliases.isNotEmpty) aliases = parsedAliases;
    }

    // 分类：优先读取第 5 列官方 Danbooru 分类 ID (0/1/3/4/5)，
    // 旧版 4 列词库缺失时退回启发式推断
    final cat = f.length > 4
        ? DanbooruTagCategory.fromCode(f[4])
        : _inferCategory(tag);

    // 内存优化：已是全小写/无下划线的形态直接复用同一字符串引用，
    // 避免 30 万级词条各自多拷贝两份字符串
    final lowered = tag.toLowerCase();
    final tagLower = tag == lowered ? tag : lowered;
    final tagSpaced = tagLower.contains('_')
        ? tagLower.replaceAll('_', ' ')
        : tagLower;
    final popularityBoost = count > 0 ? (math.log(count + 1) * 8.0) : 0.0;

    list.add(
      _DictEntry(
        tag: tag,
        tagLower: tagLower,
        tagSpaced: tagSpaced,
        count: count,
        popularityBoost: popularityBoost,
        zh: zh,
        zhLower: zhSearchLower,
        aliases: aliases,
        category: cat,
      ),
    );
  }

  return list;
}

/// 旧版 4 列词库的启发式分类推断 (无官方分类数据时兜底)
DanbooruTagCategory _inferCategory(String tag) {
  if (tag.contains('(') && tag.endsWith(')')) {
    // 包含原作括号后缀的多为角色 (如 hatsune_miku_(vocaloid))
    return DanbooruTagCategory.character;
  } else if (tag.startsWith('artist:') || tag.startsWith('by_')) {
    return DanbooruTagCategory.artist;
  } else if (tag == 'highres' ||
      tag == 'absurdres' ||
      tag.startsWith('year_') ||
      tag.contains('bad_') ||
      tag.contains('quality')) {
    return DanbooruTagCategory.meta;
  }
  return DanbooruTagCategory.general;
}

// ==================== NovelAI 官方专属词条 ====================
//
// 官方文档 (docs.novelai.net/en/image/tags) 定义的 Quality / Aesthetic /
// Complexity / Dataset / Alpha / Renamed / Other 专属标签在 Danbooru 词库中
// 完全不存在，此处转成与 Danbooru 同构的词条参与统一扫描，使标签补全、
// 灵感库、提示词高亮与 Agent 离线检索一次性全部获得官方专属词。

/// NovelAI 专属词条的词典视图 (年代标签 year XXXX 为动态合成，不在此列)
final List<_DictEntry> _naiSpecialEntries = [
  for (final t in kNaiSpecialTags)
    _DictEntry(
      tag: t.tag,
      tagLower: t.tag,
      tagSpaced: t.tag,
      count: 0,
      zh: t.displayZh,
      zhLower: t.displayZh.toLowerCase(),
      aliases: t.aliases,
      category: t.category,
      specialLabel: t.group.pillLabel,
    ),
];

/// 官方专属词条的等效热度加权
///
/// 专属词条在 Danbooru 词库里没有热度计数 (postCount = 0)，不加权就会被任何
/// 有热度的同档位词条挤到末尾 (输入 best 时 best quality 会排在 bestiality 之后)。
/// 此处按「等效 10 万热度」加权 (log(1e5) × 8 ≈ 92)：胜过冷门 Danbooru 词条，
/// 但仍让位于 long hair (616 万) / looking at viewer (487 万) 这类超高频词，
/// 因此短前缀查询的热度排序不会被破坏 (加权只影响总分，不影响展示计数)。
const double _kNaiSpecialBoost = 92.0;

/// 年代标签候选下界 (上界取当前年份，任意年份官方均可用)
const int _kOldestYearTag = 1900;

// ==================== 后台检索 Isolate (阶段2 性能治理) ====================
//
// 32 万词条的解压、解析与线性扫描全部留在常驻 worker isolate 内部：
// 主线程仅保留轻量反查表 (_tagToZh / _tagToCat)，零全表滞留、零跨 isolate 复制。
// worker 不可用时 (启动失败或测试 FakeAsync 环境) 自动退回兼容路径。

/// 可跨 Isolate 传输的词库源 (原始 TSV 文本或 gzip 压缩资产字节)
class _DictSource {
  final String? tsv;
  final IsolateBytes? gzipBytes;

  const _DictSource.tsv(String this.tsv) : gzipBytes = null;
  const _DictSource.gzip(IsolateBytes this.gzipBytes) : tsv = null;

  List<_DictEntry> parse() {
    final text =
        tsv ?? utf8.decode(GZipCodec().decode(gzipBytes!.materialize()));
    return _parseDanbooruTsv(text);
  }
}

/// 由词条表构建轻量中英文反查哈希表 (复用已预计算的 tagSpaced)
({Map<String, String> tagToZh, Map<String, DanbooruTagCategory> tagToCat})
_buildLookupMaps(List<_DictEntry> parsed) {
  final tagToZh = <String, String>{};
  final tagToCat = <String, DanbooruTagCategory>{};
  for (final entry in parsed) {
    final cleanTag = entry.tagSpaced;
    if (entry.zh != null) {
      tagToZh[cleanTag] = entry.zh!;
    }
    tagToCat[cleanTag] = entry.category;
  }
  return (tagToZh: tagToZh, tagToCat: tagToCat);
}

List<_DictEntry> _parseDictSourceTask(_DictSource source) => source.parse();

/// worker 词库加载/热替换请求：由 worker 自行解压解析并建反查表
class _SearchLoadSource {
  final int id;
  final _DictSource source;
  const _SearchLoadSource(this.id, this.source);
}

/// 将此前主线程已解析的词条迁移进新启动的 worker
class _SearchSetEntries {
  final List<_DictEntry> entries;
  const _SearchSetEntries(this.entries);
}

/// 运行期切回主线程兜底检索时按需导出现有词条
class _SearchDumpEntries {
  final int id;
  const _SearchDumpEntries(this.id);
}

/// 词库加载完成回投给主线程的轻量摘要 (仅条目数 + 反查映射)
class _DictLoadedReply {
  final int id;
  final int entryCount;
  final Map<String, String> tagToZh;
  final Map<String, DanbooruTagCategory> tagToCat;
  const _DictLoadedReply(
    this.id,
    this.entryCount,
    this.tagToZh,
    this.tagToCat,
  );
}

/// 词库在 worker 内加载失败的异常通知
class _DictLoadError {
  final int id;
  final String error;
  const _DictLoadError(this.id, this.error);
}

/// 导出的词条回投
class _SearchEntriesReply {
  final int id;
  final List<_DictEntry> entries;
  const _SearchEntriesReply(this.id, this.entries);
}

/// 一次检索请求
class _SearchQuery {
  final int id;
  final String rawQuery;
  final DanbooruTagCategory? category;
  final int limit;
  const _SearchQuery(this.id, this.rawQuery, this.category, this.limit);
}

/// 检索回投结果
class _SearchReply {
  final int id;
  final List<TagSuggestion> results;
  const _SearchReply(this.id, this.results);
}

/// 常驻检索 isolate 主入口：持有唯一词条全表，逐请求扫描 Top-K
void _searchIsolateMain(SendPort replyPort) {
  List<_DictEntry> entries = const [];
  final command = ReceivePort();
  replyPort.send(command.sendPort);
  command.listen((message) {
    if (message is _SearchQuery) {
      List<TagSuggestion> results = const [];
      try {
        results = _scanEntries(
          entries,
          message.rawQuery,
          category: message.category,
          limit: message.limit,
        );
      } catch (_) {}
      replyPort.send(_SearchReply(message.id, results));
    } else if (message is _SearchLoadSource) {
      try {
        entries = message.source.parse();
        final maps = _buildLookupMaps(entries);
        replyPort.send(
          _DictLoadedReply(
            message.id,
            entries.length,
            maps.tagToZh,
            maps.tagToCat,
          ),
        );
      } catch (e, st) {
        replyPort.send(_DictLoadError(message.id, '$e\n$st'));
      }
    } else if (message is _SearchSetEntries) {
      entries = message.entries;
    } else if (message is _SearchDumpEntries) {
      replyPort.send(_SearchEntriesReply(message.id, entries));
    }
  });
}

class _ScoredMatch {
  final _DictEntry entry;
  final double score;
  final String? matchedAlias;
  final int order;

  const _ScoredMatch(this.entry, this.score, this.matchedAlias, this.order);

  TagSuggestion toSuggestion() => TagSuggestion(
        tag: entry.tagSpaced,
        category: entry.category,
        postCount: entry.count,
        translation: entry.zh,
        aliases: entry.aliases,
        matchedAlias: matchedAlias,
        score: score,
        customCategoryLabel: entry.specialLabel,
      );
}

bool _isWorseMatch(_ScoredMatch a, _ScoredMatch b) =>
    a.score != b.score ? a.score < b.score : a.order > b.order;

void _topKHeapPush(List<_ScoredMatch> heap, _ScoredMatch item) {
  var i = heap.length;
  heap.add(item);
  while (i > 0) {
    final p = (i - 1) >> 1;
    if (!_isWorseMatch(heap[i], heap[p])) break;
    final tmp = heap[i];
    heap[i] = heap[p];
    heap[p] = tmp;
    i = p;
  }
}

void _topKHeapReplaceRoot(List<_ScoredMatch> heap, _ScoredMatch item) {
  heap[0] = item;
  final len = heap.length;
  var i = 0;
  while (true) {
    final l = (i << 1) + 1;
    if (l >= len) break;
    final r = l + 1;
    final w = (r < len && _isWorseMatch(heap[r], heap[l])) ? r : l;
    if (!_isWorseMatch(heap[w], heap[i])) break;
    final tmp = heap[i];
    heap[i] = heap[w];
    heap[w] = tmp;
    i = w;
  }
}

bool _isZhSegmentBoundary(int codeUnit) =>
    codeUnit == 0x2C || // ,
    codeUnit == 0xFF0C || // ，
    codeUnit == 0x3001 || // 、
    codeUnit == 0x2F || // /
    codeUnit == 0x3B || // ;
    codeUnit == 0xFF1B || // ；
    codeUnit == 0x7C || // |
    codeUnit == 0x20; // space

/// 匹配完整中文多释义串 (兼容逗号/斜杠/空格分隔的任意次要释义段)
double _scoreZhMatch(String zh, String query) {
  if (zh.isEmpty || query.isEmpty) return 0.0;
  if (zh == query) return 1500.0;
  var searchFrom = 0;
  var best = 0.0;
  while (true) {
    final idx = zh.indexOf(query, searchFrom);
    if (idx == -1) break;
    final atStart = idx == 0 || _isZhSegmentBoundary(zh.codeUnitAt(idx - 1));
    final end = idx + query.length;
    final atEnd = end == zh.length || _isZhSegmentBoundary(zh.codeUnitAt(end));
    if (atStart && atEnd) return 1450.0;
    if (atStart) {
      if (1000.0 > best) best = 1000.0;
    } else if (600.0 > best) {
      best = 600.0;
    }
    searchFrom = idx + 1;
  }
  return best;
}

bool _matchesAllTokens(
  _DictEntry e,
  List<String> tokens,
) {
  for (final token in tokens) {
    final matched =
        e.tagSpaced.contains(token) ||
        e.tagLower.contains(token) ||
        e.zhLower.contains(token) ||
        _aliasContains(e.aliases, token);
    if (!matched) return false;
  }
  return true;
}

bool _aliasContains(List<String> aliases, String token) {
  if (aliases.isEmpty) return false;
  final tokenUnder = token.contains(' ') ? token.replaceAll(' ', '_') : token;
  for (final a in aliases) {
    final aLower = a.toLowerCase();
    if (aLower.contains(token) || aLower.contains(tokenUnder)) {
      return true;
    }
    if (aLower.contains('_') &&
        aLower.replaceAll('_', ' ').contains(token)) {
      return true;
    }
  }
  return false;
}

({double score, String? matchedAlias}) _scoreDictEntry(
  _DictEntry e,
  String rawQ,
  String qUnderscore,
  String qSpace,
  List<String> queryTokens,
  bool isCjk, {
  required bool isSpecial,
}) {
  final tagUnder = e.tagLower;
  final tagSpace = e.tagSpaced;
  final zh = e.zhLower;

  if (isCjk) {
    final zhScore = _scoreZhMatch(zh, rawQ);
    if (zhScore > 0) return (score: zhScore, matchedAlias: null);
    final aliasHit = _matchAlias(e.aliases, rawQ, qUnderscore, qSpace);
    if (aliasHit != null) {
      return (score: aliasHit.$2, matchedAlias: aliasHit.$1);
    }
    if (queryTokens.length >= 2 && _matchesAllTokens(e, queryTokens)) {
      return const (score: 480.0, matchedAlias: null);
    }
    return const (score: 0.0, matchedAlias: null);
  }

  if (tagUnder == qUnderscore || tagSpace == qSpace) {
    return const (score: 1500.0, matchedAlias: null);
  }
  if (tagUnder.startsWith(qUnderscore) || tagSpace.startsWith(qSpace)) {
    return const (score: 1000.0, matchedAlias: null);
  }
  if (tagUnder.contains(qUnderscore) || tagSpace.contains(qSpace)) {
    return const (score: 400.0, matchedAlias: null);
  }
  if (isSpecial) {
    final aliasHit = _matchAlias(e.aliases, rawQ, qUnderscore, qSpace);
    final zhHit = zh.contains(rawQ) ? 300.0 : 0.0;
    if (aliasHit != null && aliasHit.$2 >= zhHit) {
      return (score: aliasHit.$2, matchedAlias: aliasHit.$1);
    }
    if (zhHit > 0) return (score: zhHit, matchedAlias: null);
    if (queryTokens.length >= 2 && _matchesAllTokens(e, queryTokens)) {
      return const (score: 320.0, matchedAlias: null);
    }
    return const (score: 0.0, matchedAlias: null);
  }
  final aliasHit = _matchAlias(e.aliases, rawQ, qUnderscore, qSpace);
  if (aliasHit != null) {
    return (score: aliasHit.$2, matchedAlias: aliasHit.$1);
  }
  if (zh.contains(rawQ) || zh.contains(qSpace)) {
    return const (score: 300.0, matchedAlias: null);
  }
  if (queryTokens.length >= 2 && _matchesAllTokens(e, queryTokens)) {
    return const (score: 320.0, matchedAlias: null);
  }
  return const (score: 0.0, matchedAlias: null);
}

/// 词条线性扫描与有界 Top-K 打分 (后台 isolate 与主线程兜底共用同一实现)
List<TagSuggestion> _scanEntries(
  List<_DictEntry> entries,
  String rawQ, {
  DanbooruTagCategory? category,
  int limit = 10,
}) {
  if (limit <= 0) return const [];

  final qUnderscore = rawQ.replaceAll(' ', '_');
  final qSpace = rawQ.replaceAll('_', ' ');
  final queryTokens = qSpace
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  final isCjk = rawQ.runes.any((r) => r >= 0x4E00 && r <= 0x9FFF);

  // 先扫描少量 NovelAI 官方专属词条，记录需要与 Danbooru 同名合并的标签集合
  final specialMatches = <TagSuggestion>[];
  final specialTagSet = <String>{};
  for (final e in _naiSpecialEntries) {
    if (category != null && e.category != category) continue;
    final hit = _scoreDictEntry(
      e,
      rawQ,
      qUnderscore,
      qSpace,
      queryTokens,
      isCjk,
      isSpecial: true,
    );
    if (hit.score > 0) {
      final totalScore = hit.score + e.popularityBoost + _kNaiSpecialBoost;
      specialTagSet.add(e.tagSpaced);
      specialMatches.add(
        TagSuggestion(
          tag: e.tagSpaced,
          category: e.category,
          postCount: e.count,
          translation: e.zh,
          aliases: e.aliases,
          matchedAlias: hit.matchedAlias,
          score: totalScore,
          customCategoryLabel: e.specialLabel,
        ),
      );
    }
  }

  // 主词典维持容量为 limit 的最小堆：未进入 Top-K 的低分命中直接丢弃，零对象分配
  final heap = <_ScoredMatch>[];
  final specialDanbooruMerges = <TagSuggestion>[];
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    if (category != null && e.category != category) continue;
    final hit = _scoreDictEntry(
      e,
      rawQ,
      qUnderscore,
      qSpace,
      queryTokens,
      isCjk,
      isSpecial: false,
    );
    if (hit.score <= 0) continue;

    final totalScore = hit.score + e.popularityBoost;
    if (specialTagSet.isNotEmpty && specialTagSet.contains(e.tagSpaced)) {
      specialDanbooruMerges.add(
        TagSuggestion(
          tag: e.tagSpaced,
          category: e.category,
          postCount: e.count,
          translation: e.zh,
          aliases: e.aliases,
          matchedAlias: hit.matchedAlias,
          score: totalScore,
          customCategoryLabel: e.specialLabel,
        ),
      );
      continue;
    }

    if (heap.length < limit) {
      _topKHeapPush(heap, _ScoredMatch(e, totalScore, hit.matchedAlias, i));
    } else {
      final worst = heap[0];
      if (totalScore > worst.score ||
          (totalScore == worst.score && i < worst.order)) {
        _topKHeapReplaceRoot(
          heap,
          _ScoredMatch(e, totalScore, hit.matchedAlias, i),
        );
      }
    }
  }

  // 按扫描顺序排好 Top-K，确保后续合并与稳定排序与全量扫描 100% 一致
  heap.sort((a, b) => a.order.compareTo(b.order));
  final combined = <TagSuggestion>[
    ...specialDanbooruMerges,
    for (final m in heap) m.toSuggestion(),
    ...specialMatches,
  ];
  final results = _dedupeSuggestions(combined);
  results.sort((a, b) => b.score.compareTo(a.score));
  return results.take(limit).toList();
}

/// 别名匹配：返回命中别名与其档位分数 (精确命中 1100 / 前缀命中 800 / 包含命中 250)，兼容下划线与空格互转
(String, double)? _matchAlias(
  List<String> aliases,
  String rawQ,
  String qUnderscore,
  String qSpace,
) {
  if (aliases.isEmpty) return null;
  (String, double)? best;
  for (final a in aliases) {
    final aLower = a.toLowerCase();
    final aSpaced = aLower.contains('_') ? aLower.replaceAll('_', ' ') : aLower;
    if (aLower == rawQ || aLower == qUnderscore || aSpaced == qSpace) {
      return (a, 1100.0);
    }
    if (aLower.startsWith(rawQ) ||
        aLower.startsWith(qUnderscore) ||
        aSpaced.startsWith(qSpace)) {
      if (best == null || best.$2 < 800.0) best = (a, 800.0);
    } else if (aLower.contains(rawQ) ||
        aLower.contains(qUnderscore) ||
        aSpaced.contains(qSpace)) {
      best ??= (a, 250.0);
    }
  }
  return best;
}

/// 同名词条去重 (Danbooru 词库 / NovelAI 专属清单 / 年代合成 / 词组合)
///
/// `transparent background`、`alpha transparency` 等词条两侧都有：保留携带官方
/// 分组胶囊与模型可用范围说明的专属词条，并合并 Danbooru 侧的热度计数与别名。
List<TagSuggestion> _dedupeSuggestions(List<TagSuggestion> matches) {
  final byTag = <String, TagSuggestion>{};
  for (final m in matches) {
    final prev = byTag[m.tag];
    byTag[m.tag] = prev == null ? m : _mergeSuggestions(prev, m);
  }
  return byTag.values.toList();
}

TagSuggestion _mergeSuggestions(TagSuggestion a, TagSuggestion b) {
  final keep = a.customCategoryLabel != null ? a : b;
  final other = identical(keep, a) ? b : a;
  return TagSuggestion(
    tag: keep.tag,
    category: keep.category,
    postCount: math.max(keep.postCount, other.postCount),
    translation: (keep.translation?.isNotEmpty ?? false)
        ? keep.translation
        : other.translation,
    aliases: keep.aliases.isNotEmpty ? keep.aliases : other.aliases,
    matchedAlias: keep.matchedAlias ?? other.matchedAlias,
    score: math.max(keep.score, other.score),
    insertText: keep.insertText ?? other.insertText,
    customCategoryLabel: keep.customCategoryLabel ?? other.customCategoryLabel,
    isPromptCombo: keep.isPromptCombo || other.isPromptCombo,
  );
}

/// 年代标签 (`year XXXX`) 动态合成
///
/// 官方文档：XXXX 可为任意年份，词典无法穷举，故按查询前缀实时生成候选并
/// 近年优先。支持 `year` / `year 20` / `year 2014` / `year_2014` 与中文 `年*`。
List<TagSuggestion> _yearTagMatches(
  String rawQ,
  int limit, {
  DanbooruTagCategory? category,
}) {
  if (category != null && category != DanbooruTagCategory.meta) {
    return const [];
  }

  final q = rawQ.replaceAll('_', ' ').trim();
  final match = RegExp(r'^year\s*(\d{0,4})$').firstMatch(q);
  final String digits;
  if (match != null) {
    digits = match.group(1) ?? '';
  } else if (q.startsWith('年')) {
    digits = ''; // 中文「年 / 年代 / 年份」
  } else {
    return const [];
  }

  if (digits.length == 4) return [_yearSuggestion(digits, exact: true)];

  final results = <TagSuggestion>[];
  for (
    var year = DateTime.now().year;
    year >= _kOldestYearTag && results.length < limit;
    year--
  ) {
    if ('$year'.startsWith(digits)) {
      results.add(_yearSuggestion('$year', exact: false));
    }
  }
  return results;
}

/// 单条年代建议：[exact] 为真表示查询已给出完整四位年份 (精确档)，
/// 否则仅是 `year` / `year 20` 这类前缀查询 (前缀档，不越级抬高)
TagSuggestion _yearSuggestion(String year, {required bool exact}) {
  final tag = 'year $year';
  return TagSuggestion(
    tag: tag,
    category: DanbooruTagCategory.meta,
    customCategoryLabel: NaiSpecialTagGroup.year.pillLabel,
    translation: naiYearTagTranslation(tag),
    // 同档位内以年份新近度决定先后
    score:
        (exact ? 1500.0 : 1000.0) + _kNaiSpecialBoost + int.parse(year) * 0.001,
  );
}
