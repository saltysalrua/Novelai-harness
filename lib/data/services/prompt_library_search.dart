import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary_service.dart';

/// 词库标签释义查找器签名 (默认接入离线 Danbooru 词典内存 O(1) 反查表)
typedef PromptTagTranslator = String? Function(String tag);

/// 单条词库检索命中结果
class PromptLibrarySearchHit {
  final PromptComboEntry entry;
  final double score;

  /// 命中的代表性关键词/标签 (用于向 Agent 展示为何命中该条目)
  final List<String> matchedTerms;

  const PromptLibrarySearchHit({
    required this.entry,
    required this.score,
    this.matchedTerms = const [],
  });
}

/// 新增词库条目时检测到的疑似重复候选
class PromptLibraryDuplicateCandidate {
  final PromptComboEntry entry;
  final double similarity;
  final List<String> sharedTags;
  final String reason;

  const PromptLibraryDuplicateCandidate({
    required this.entry,
    required this.similarity,
    this.sharedTags = const [],
    required this.reason,
  });
}

/// 词库多维检索与查重引擎 (纯 Dart、无状态、支持词元拆分 + 同义/跨语言词族 + 离线词典桥接)
class PromptLibrarySearchService {
  PromptLibrarySearchService._();

  static final Map<String, _CachedEntryIndex> _entryIndexCache =
      <String, _CachedEntryIndex>{};
  static List<PromptComboEntry>? _lastPrunedEntriesRef;
  static int _lastPrunedEntriesLength = -1;
  static int _debugBaseIndexBuildCount = 0;
  static int _debugTranslationBuildCount = 0;

  /// 清空条目索引缓存 (供测试隔离使用)
  @visibleForTesting
  static void clearIndexCache() {
    _entryIndexCache.clear();
    _lastPrunedEntriesRef = null;
    _lastPrunedEntriesLength = -1;
    _debugBaseIndexBuildCount = 0;
    _debugTranslationBuildCount = 0;
  }

  @visibleForTesting
  static int get debugBaseIndexBuildCount => _debugBaseIndexBuildCount;

  @visibleForTesting
  static int get debugTranslationBuildCount => _debugTranslationBuildCount;

  @visibleForTesting
  static int get debugCachedEntryCount => _entryIndexCache.length;

  /// 查询分词中的泛化词：当查询包含更具辨识度的核心词 (如 "fox girl" 中的 "fox") 时，
  /// 仅命中泛化词 ("girl") 的条目不会被召回，避免全库 `1girl` 条目淹没结果。
  static const Set<String> _genericQueryTokens = {
    'girl',
    'girls',
    '1girl',
    '2girls',
    '3girls',
    'boy',
    'boys',
    '1boy',
    '2boys',
    'solo',
    'woman',
    'women',
    'man',
    'men',
    'female',
    'male',
    'character',
    'char',
    'person',
    'anime',
    'style',
    'outfit',
    'clothes',
    'clothing',
    'costume',
    'scene',
    'background',
    'pose',
    'composition',
    'effect',
    'tag',
    'tags',
    'a',
    'an',
    'the',
    'of',
    'in',
    'on',
    'with',
    'and',
    '角色',
    '人物',
    '女孩',
    '少女',
    '女生',
    '男孩',
    '男生',
    '风格',
    '画风',
    '服装',
    '衣服',
    '构图',
    '环境',
    '场景',
    '特效',
    '其他',
    '的',
  };

  /// 查重比对时忽略的通用质量/人数/背景噪声标签
  static const Set<String> _duplicateNoiseTags = {
    '1girl',
    '2girls',
    '3girls',
    '4girls',
    '1boy',
    '2boys',
    'solo',
    'solo focus',
    'female',
    'male',
    'masterpiece',
    'best quality',
    'amazing quality',
    'great quality',
    'very aesthetic',
    'aesthetic',
    'absurdres',
    'highres',
    'newest',
    'recent',
    'looking at viewer',
    'smile',
    'simple background',
    'white background',
    'transparent background',
    'upper body',
    'cowboy shot',
    'portrait',
    'full body',
    'nsfw',
    'safe',
    'general',
    'sensitive',
    'questionable',
    'explicit',
    'no text',
  };

  /// 常见二次元概念同义与中英跨语言词族 (用于解决如 "fox girl" vs "fox ears, fox tail" / "kitsune" / "狐娘" 检索错配)
  static const List<List<String>> _synonymGroups = [
    // 物种与兽耳
    [
      'fox',
      'kitsune',
      'fox girl',
      'fox ears',
      'fox tail',
      '狐',
      '狐娘',
      '狐狸',
      '妖狐',
      '九尾',
    ],
    ['cat', 'neko', 'cat girl', 'cat ears', 'cat tail', '猫', '猫娘', '猫咪'],
    ['wolf', 'wolf girl', 'wolf ears', 'wolf tail', '狼', '狼娘', '狼耳'],
    ['dog', 'inu', 'dog girl', 'dog ears', 'dog tail', '犬', '狗', '犬娘', '狗娘'],
    [
      'rabbit',
      'bunny',
      'usagi',
      'bunny girl',
      'rabbit ears',
      '兔',
      '兔娘',
      '兔女郎',
      '兔子',
    ],
    ['dragon', 'dragon girl', 'dragon horns', 'dragon tail', '龙', '龙娘'],
    ['elf', 'pointy ears', '精灵', '尖耳'],
    [
      'demon',
      'devil',
      'succubus',
      'demon girl',
      'demon horns',
      'demon tail',
      '恶魔',
      '魅魔',
    ],
    ['angel', 'angel wings', 'halo', '天使'],
    ['vampire', '吸血鬼'],
    ['kemonomimi', 'animal ears', '兽耳', '兽娘'],
    ['mecha', 'android', 'cyborg', 'robot', '机娘', '机械'],
    // 职业与服饰
    ['maid', 'maid headdress', 'maid apron', '女仆'],
    ['miko', 'shrine maiden', '巫女'],
    ['witch', 'witch hat', '魔女', '女巫'],
    ['kimono', 'yukata', '和服', '浴衣'],
    ['swimsuit', 'bikini', 'one-piece swimsuit', '泳装', '泳衣', '比基尼'],
    ['school uniform', 'serafuku', 'sailor uniform', 'jk', '校服', '水手服', '制服'],
    ['chinese clothes', 'china dress', 'qipao', '旗袍', '汉服', '古风'],
    ['gothic lolita', 'lolita fashion', '洛丽塔', '哥特'],
    // 袜类与鞋饰
    ['white thighhighs', 'white stockings', 'white pantyhose', '白丝'],
    ['black thighhighs', 'black stockings', 'black pantyhose', '黑丝'],
    ['thighhighs', 'stockings', 'pantyhose', '丝袜', '过膝袜', '长筒袜'],
    // 发色
    ['white hair', 'silver hair', '白发', '白毛', '银发', '银毛'],
    ['black hair', '黑发', '黑毛', '黑长直'],
    ['blonde hair', 'yellow hair', '金发', '金毛'],
    ['pink hair', '粉发', '粉毛'],
    ['blue hair', 'aqua hair', 'cyan hair', '蓝发', '蓝毛'],
    ['red hair', 'crimson hair', '红发', '红毛'],
    ['purple hair', 'violet hair', '紫发', '紫毛'],
    ['green hair', '绿发', '绿毛'],
    ['brown hair', '棕发', '褐发', '茶发'],
    // 发型
    ['twintails', '双马尾'],
    ['ponytail', '马尾'],
    ['short hair', '短发'],
    ['long hair', '长发'],
    ['ahoge', '呆毛'],
    // 画风与题材
    ['watercolor', '水彩'],
    ['impasto', '厚涂'],
    ['cel shading', 'flat color', '赛璐璐', '平涂'],
    ['cyberpunk', '赛博朋克', '赛博'],
    ['monochrome', 'greyscale', '黑白', '单色'],
    ['pixel art', '像素'],
  ];

  static final RegExp _weightWrapRegex = RegExp(
    r'^-?\d+(?:\.\d+)?::|::$|(?<=:)\s*-?\d+(?:\.\d+)?$',
  );
  static final RegExp _standaloneNumberRegex = RegExp(
    r'(?:^|\s)-?\d+(?:\.\d+)?(?=\s|$)',
  );
  static final RegExp _edgeCurlySquareBracketsRegex = RegExp(
    r'^[\{\[]+|[\}\]]+$',
  );
  static final RegExp _outerBracketsRegex = RegExp(r'^[\{\[\(]+|[\}\]\)]+$');
  static final RegExp _querySplitRegex = RegExp(r'[\s,，、/|;；]+');
  static final RegExp _tagSplitRegex = RegExp(r'[,，、\n\r]+');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _titleParenRegex = RegExp(r'[（(][^）)]*[）)]');
  static final RegExp _titlePunctRegex = RegExp(r'[\s\-_·•/\\,，。、!！?？:：]+');

  /// 标准化检索文本：小写、下划线/连字符统一为空格、压缩空白
  static String normalizeText(String raw) {
    if (raw.isEmpty) return '';
    return raw
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .replaceAll('\u3000', ' ')
        .replaceAll(_whitespaceRegex, ' ')
        .trim();
  }

  /// 清理单个提示词标签的权重与括号包装
  static String normalizePromptTag(String rawTag) {
    var s = rawTag.trim();
    if (s.isEmpty) return '';
    // 清理 NAI 权重语法 (如 1.2::fox ears::) 与常见括号包裹
    s = s.replaceAll('::', ' ');
    s = s.replaceAll(_standaloneNumberRegex, ' ');
    while (s.isNotEmpty) {
      final trimmed = s.trim();
      if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
          (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
        s = trimmed.substring(1, trimmed.length - 1);
      } else {
        s = trimmed;
        break;
      }
    }
    s = s.replaceAll(_weightWrapRegex, '');
    s = s.replaceAll(_edgeCurlySquareBracketsRegex, '');
    return normalizeText(s);
  }

  /// 从整段提示词中拆出标准化标签列表 (去重保序)
  static List<String> extractPromptTags(String prompt) {
    if (prompt.trim().isEmpty) return const [];
    final out = <String>[];
    final seen = <String>{};
    for (final part in prompt.split(_tagSplitRegex)) {
      final tag = normalizePromptTag(part);
      if (tag.isNotEmpty && seen.add(tag)) {
        out.add(tag);
      }
    }
    return out;
  }

  /// 提取条目的全部提示词标签 (涵盖 prompt / prefix / suffix / characterPrompts / tags)
  static List<String> extractEntryTags(PromptComboEntry entry) {
    final out = <String>[];
    final seen = <String>{};
    void collect(String text) {
      for (final tag in extractPromptTags(text)) {
        if (seen.add(tag)) out.add(tag);
      }
    }

    collect(entry.prompt);
    collect(entry.prefixPrompt);
    collect(entry.suffixPrompt);
    for (final ch in entry.characterPrompts) {
      collect(ch.prompt);
    }
    for (final t in entry.tags) {
      final norm = normalizePromptTag(t);
      if (norm.isNotEmpty && seen.add(norm)) out.add(norm);
    }
    return out;
  }

  /// 多维检索词库条目，按相关性降序返回命中列表
  static List<PromptLibrarySearchHit> searchEntries(
    List<PromptComboEntry> entries, {
    String query = '',
    String category = '',
    String series = '',
    PromptTagTranslator? translateTag,
  }) {
    final trimmedCategory = category.trim();
    final trimmedSeries = series.trim().toLowerCase();
    var pool = trimmedCategory.isEmpty
        ? entries
        : entries
              .where((e) => e.category.trim() == trimmedCategory)
              .toList(growable: false);
    if (trimmedSeries.isNotEmpty) {
      pool = pool
          .where((e) => e.series.trim().toLowerCase() == trimmedSeries)
          .toList(growable: false);
    }

    final normalizedQuery = normalizeText(query);
    if (normalizedQuery.isEmpty) {
      return [
        for (var i = 0; i < pool.length; i++)
          PromptLibrarySearchHit(
            entry: pool[i],
            score: (pool.length - i).toDouble(),
          ),
      ];
    }

    final useDefaultTranslator = translateTag == null;
    final translator =
        translateTag ?? TagDictionaryService.instance.translationOf;
    final parsed = _parseQuery(normalizedQuery, translator);
    _pruneIndexCacheIfNeeded(entries);
    final hits = <(PromptLibrarySearchHit hit, int order)>[];

    for (var i = 0; i < pool.length; i++) {
      final entry = pool[i];
      final cached = _getOrBuildCachedIndex(entry);
      final scored = _scoreEntry(
        entry,
        cached,
        parsed,
        translator,
        useDefaultTranslator: useDefaultTranslator,
      );
      if (scored != null) {
        hits.add((scored, i));
      }
    }

    hits.sort((a, b) {
      final scoreCmp = b.$1.score.compareTo(a.$1.score);
      if (scoreCmp != 0) return scoreCmp;
      if (a.$1.entry.isFavorite != b.$1.entry.isFavorite) {
        return a.$1.entry.isFavorite ? -1 : 1;
      }
      return a.$2.compareTo(b.$2);
    });

    return hits.map((e) => e.$1).toList(growable: false);
  }

  /// 标准分类排序权重（未收录的自定义分类排在标准分类之后）
  static int categorySortRank(String category) {
    final trimmed = category.trim();
    final idx = PromptComboCategories.defaults.indexOf(trimmed);
    return idx >= 0 ? idx : PromptComboCategories.defaults.length;
  }

  /// 按指定排序模式对词库条目进行稳定排序，返回新列表
  static List<PromptComboEntry> sortEntries(
    List<PromptComboEntry> entries,
    PromptLibrarySortMode mode,
  ) {
    if (entries.length <= 1) return List<PromptComboEntry>.of(entries);
    final sorted = List<PromptComboEntry>.of(entries);

    int compareNewest(PromptComboEntry a, PromptComboEntry b) {
      final c = b.createdAt.compareTo(a.createdAt);
      if (c != 0) return c;
      final u = b.updatedAt.compareTo(a.updatedAt);
      if (u != 0) return u;
      return a.title.trim().toLowerCase().compareTo(
        b.title.trim().toLowerCase(),
      );
    }

    sorted.sort((a, b) {
      return switch (mode) {
        PromptLibrarySortMode.newest => compareNewest(a, b),
        PromptLibrarySortMode.oldest => () {
          final c = a.createdAt.compareTo(b.createdAt);
          if (c != 0) return c;
          final u = a.updatedAt.compareTo(b.updatedAt);
          if (u != 0) return u;
          return a.title.trim().toLowerCase().compareTo(
            b.title.trim().toLowerCase(),
          );
        }(),
        PromptLibrarySortMode.recentlyUpdated => () {
          final u = b.updatedAt.compareTo(a.updatedAt);
          if (u != 0) return u;
          return compareNewest(a, b);
        }(),
        PromptLibrarySortMode.favoriteFirst => () {
          if (a.isFavorite != b.isFavorite) {
            return a.isFavorite ? -1 : 1;
          }
          return compareNewest(a, b);
        }(),
        PromptLibrarySortMode.titleAsc => () {
          final t = a.title.trim().toLowerCase().compareTo(
            b.title.trim().toLowerCase(),
          );
          return t != 0 ? t : compareNewest(a, b);
        }(),
        PromptLibrarySortMode.titleDesc => () {
          final t = b.title.trim().toLowerCase().compareTo(
            a.title.trim().toLowerCase(),
          );
          return t != 0 ? t : compareNewest(a, b);
        }(),
        PromptLibrarySortMode.category => () {
          final ra = categorySortRank(a.category);
          final rb = categorySortRank(b.category);
          if (ra != rb) return ra.compareTo(rb);
          final catCmp = a.category.trim().toLowerCase().compareTo(
            b.category.trim().toLowerCase(),
          );
          if (catCmp != 0) return catCmp;
          return compareNewest(a, b);
        }(),
      };
    });
    return sorted;
  }

  /// 生成条目的精简核心提示词预览 (用于目录速览，避免全文撑爆上下文)
  static String buildBriefPromptPreview(
    PromptComboEntry entry, {
    int maxLength = 88,
  }) {
    final parts = <String>[];
    if (entry.isStyle) {
      if (entry.prefixPrompt.trim().isNotEmpty) {
        parts.add(entry.prefixPrompt.trim());
      }
      if (entry.suffixPrompt.trim().isNotEmpty) {
        parts.add(entry.suffixPrompt.trim());
      }
    }
    if (entry.prompt.trim().isNotEmpty) {
      parts.add(entry.prompt.trim());
    }
    if (parts.isEmpty && entry.characterPrompts.isNotEmpty) {
      for (final ch in entry.characterPrompts) {
        final label = ch.name.trim().isNotEmpty ? '${ch.name.trim()}: ' : '';
        if (ch.prompt.trim().isNotEmpty) {
          parts.add('$label${ch.prompt.trim()}');
        }
      }
    }
    final joined = parts.join(' | ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (joined.length <= maxLength) return joined;
    return '${joined.substring(0, maxLength)}…';
  }

  /// 检测待新增条目与现有同分类条目是否存在高度相似的疑似重复项
  static List<PromptLibraryDuplicateCandidate> findPotentialDuplicates({
    required String title,
    required String category,
    String prompt = '',
    String prefixPrompt = '',
    String suffixPrompt = '',
    List<PromptInboxCharacter> characterPrompts = const [],
    required List<PromptComboEntry> existingEntries,
  }) {
    final targetCat = category.trim().toLowerCase();
    final sameCategory = existingEntries
        .where((e) => e.category.trim().toLowerCase() == targetCat)
        .toList(growable: false);
    if (sameCategory.isEmpty) return const [];

    final incomingAllTags = <String>{
      ...extractPromptTags(prompt),
      ...extractPromptTags(prefixPrompt),
      ...extractPromptTags(suffixPrompt),
      for (final c in characterPrompts) ...extractPromptTags(c.prompt),
    };
    final incomingDistinctive = incomingAllTags
        .where((t) => !_duplicateNoiseTags.contains(t) && t.length >= 2)
        .toSet();
    final incomingNormPrompt = normalizeText(
      [
        prompt,
        prefixPrompt,
        suffixPrompt,
        for (final c in characterPrompts) c.prompt,
      ].where((s) => s.trim().isNotEmpty).join(', '),
    );
    final incomingCoreTitle = _normalizeCoreTitle(title);

    final candidates = <PromptLibraryDuplicateCandidate>[];
    for (final existing in sameCategory) {
      final existingAllTags = <String>{
        ...extractPromptTags(existing.prompt),
        ...extractPromptTags(existing.prefixPrompt),
        ...extractPromptTags(existing.suffixPrompt),
        for (final c in existing.characterPrompts)
          ...extractPromptTags(c.prompt),
      };
      final existingDistinctive = existingAllTags
          .where((t) => !_duplicateNoiseTags.contains(t) && t.length >= 2)
          .toSet();
      final shared = incomingDistinctive
          .where(existingDistinctive.contains)
          .toList(growable: false);

      final unionSize =
          incomingDistinctive.length +
          existingDistinctive.length -
          shared.length;
      final minSize = math.min(
        incomingDistinctive.length,
        existingDistinctive.length,
      );
      final jaccard = unionSize > 0 ? shared.length / unionSize : 0.0;
      final overlap = minSize > 0 ? shared.length / minSize : 0.0;

      // 1. 核心特征标签高度重合
      if (shared.length >= 3 && (jaccard >= 0.45 || overlap >= 0.65)) {
        candidates.add(
          PromptLibraryDuplicateCandidate(
            entry: existing,
            similarity: math.max(jaccard, overlap * 0.9),
            sharedTags: shared,
            reason: '核心特征标签高度重合 (${shared.length} 项)',
          ),
        );
        continue;
      }

      // 2. 规范化提示词完全一致 (且具有足够信息量，避免短占位测试词误报)
      final existingNormPrompt = normalizeText(
        [
          existing.prompt,
          existing.prefixPrompt,
          existing.suffixPrompt,
          for (final c in existing.characterPrompts) c.prompt,
        ].where((s) => s.trim().isNotEmpty).join(', '),
      );
      if (incomingNormPrompt.isNotEmpty &&
          incomingNormPrompt == existingNormPrompt &&
          (minSize >= 2 || incomingNormPrompt.length >= 16)) {
        candidates.add(
          PromptLibraryDuplicateCandidate(
            entry: existing,
            similarity: 1.0,
            sharedTags: shared.isNotEmpty
                ? shared
                : incomingAllTags.take(6).toList(growable: false),
            reason: '提示词内容完全一致',
          ),
        );
        continue;
      }

      // 3. 去除括号修饰后的核心标题一致且共享至少一个特征标签
      final existingCoreTitle = _normalizeCoreTitle(existing.title);
      if (incomingCoreTitle.length >= 2 &&
          incomingCoreTitle == existingCoreTitle &&
          shared.isNotEmpty) {
        candidates.add(
          PromptLibraryDuplicateCandidate(
            entry: existing,
            similarity: math.max(0.7, overlap),
            sharedTags: shared,
            reason: '核心标题近似且共享特征标签',
          ),
        );
      }
    }

    candidates.sort((a, b) => b.similarity.compareTo(a.similarity));
    return candidates.take(3).toList(growable: false);
  }

  static String _normalizeCoreTitle(String raw) {
    final withoutParens = raw.replaceAll(_titleParenRegex, '');
    return withoutParens.toLowerCase().replaceAll(_titlePunctRegex, '').trim();
  }

  static _ParsedQuery _parseQuery(
    String normalizedQuery,
    PromptTagTranslator translator,
  ) {
    final rawTokens = normalizedQuery
        .split(_querySplitRegex)
        .map((t) => t.replaceAll(_outerBracketsRegex, '').trim())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    final specificTokens = <String>[];
    final genericTokens = <String>[];
    final seen = <String>{};
    for (final token in rawTokens) {
      if (!seen.add(token)) continue;
      if (_genericQueryTokens.contains(token)) {
        genericTokens.add(token);
      } else {
        specificTokens.add(token);
      }
    }

    // 如果全是泛化词 (如用户特意搜 "girl")，则允许按原词搜索
    final activeCoreTokens = specificTokens.isNotEmpty
        ? specificTokens
        : genericTokens;

    // 尝试将相邻双词合并为词典/同义词族中的复合概念 (如 "white hair" / "white thighhighs" / "school uniform")
    final mergedCoreTokens = <String>[];
    for (var i = 0; i < activeCoreTokens.length; i++) {
      if (i + 1 < activeCoreTokens.length) {
        final bigram = '${activeCoreTokens[i]} ${activeCoreTokens[i + 1]}';
        if (_hasKnownConcept(bigram, translator)) {
          mergedCoreTokens.add(bigram);
          i++;
          continue;
        }
      }
      mergedCoreTokens.add(activeCoreTokens[i]);
    }

    final phraseExpansions = _expandTerm(normalizedQuery, translator);
    final coreGroups = <_QueryTermGroup>[];
    for (final token in mergedCoreTokens) {
      final expanded = _expandTerm(token, translator);
      // 同时合并整句短语的同义扩展 (例如 "fox girl" -> 归入核心词 "fox" 的同义扩展中)
      final synonyms = <String>{
        ...expanded,
        if (mergedCoreTokens.length == 1) ...phraseExpansions,
      }..remove(token);
      coreGroups.add(_QueryTermGroup(primary: token, synonyms: synonyms));
    }

    final phraseSynonyms = phraseExpansions..remove(normalizedQuery);
    final genericList = specificTokens.isNotEmpty
        ? genericTokens
        : const <String>[];
    final needsTranslatedZh = _queryNeedsTranslatedZh(
      fullPhrase: normalizedQuery,
      phraseSynonyms: phraseSynonyms,
      coreGroups: coreGroups,
      genericTokens: genericList,
    );

    return _ParsedQuery(
      fullPhrase: normalizedQuery,
      phraseSynonyms: phraseSynonyms,
      coreGroups: coreGroups,
      genericTokens: genericList,
      needsTranslatedZh: needsTranslatedZh,
    );
  }

  static bool _queryNeedsTranslatedZh({
    required String fullPhrase,
    required Set<String> phraseSynonyms,
    required List<_QueryTermGroup> coreGroups,
    required List<String> genericTokens,
  }) {
    if (!_isAsciiOnly(fullPhrase)) return true;
    for (final syn in phraseSynonyms) {
      if (!_isAsciiOnly(syn)) return true;
    }
    for (final group in coreGroups) {
      if (!_isAsciiOnly(group.primary)) return true;
      for (final syn in group.synonyms) {
        if (!_isAsciiOnly(syn)) return true;
      }
    }
    for (final generic in genericTokens) {
      if (!_isAsciiOnly(generic)) return true;
    }
    return false;
  }

  static void _pruneIndexCacheIfNeeded(List<PromptComboEntry> entries) {
    if (_entryIndexCache.isEmpty) return;
    if (identical(entries, _lastPrunedEntriesRef) &&
        entries.length == _lastPrunedEntriesLength) {
      return;
    }
    final activeIds = <String>{for (final e in entries) e.id};
    _entryIndexCache.removeWhere((id, _) => !activeIds.contains(id));
    _lastPrunedEntriesRef = entries;
    _lastPrunedEntriesLength = entries.length;
  }

  static bool _stringListsEqual(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _charactersEqual(
    List<PromptInboxCharacter> a,
    List<PromptInboxCharacter> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].name != b[i].name ||
          a[i].prompt != b[i].prompt ||
          a[i].negativePrompt != b[i].negativePrompt) {
        return false;
      }
    }
    return true;
  }

  static bool _matchesCachedVersion(
    _CachedEntryIndex cached,
    PromptComboEntry entry,
  ) {
    final prev = cached.sourceEntry;
    if (identical(prev, entry)) return true;
    if (prev.updatedAt != entry.updatedAt ||
        prev.title != entry.title ||
        prev.series != entry.series ||
        prev.category != entry.category ||
        prev.prompt != entry.prompt ||
        prev.prefixPrompt != entry.prefixPrompt ||
        prev.suffixPrompt != entry.suffixPrompt ||
        prev.negativePrompt != entry.negativePrompt ||
        !_stringListsEqual(prev.tags, entry.tags) ||
        !_charactersEqual(prev.characterPrompts, entry.characterPrompts)) {
      return false;
    }
    cached.sourceEntry = entry;
    return true;
  }

  static _CachedEntryIndex _getOrBuildCachedIndex(PromptComboEntry entry) {
    final existing = _entryIndexCache[entry.id];
    if (existing != null && _matchesCachedVersion(existing, entry)) {
      return existing;
    }

    _debugBaseIndexBuildCount++;
    final baseIndex = _EntrySearchIndex(
      title: normalizeText(entry.title),
      series: normalizeText(entry.series),
      category: normalizeText(entry.category),
      tags: entry.tags
          .map(normalizeText)
          .where((t) => t.isNotEmpty)
          .toList(growable: false),
      prompt: normalizeText(entry.prompt),
      prefix: normalizeText(entry.prefixPrompt),
      suffix: normalizeText(entry.suffixPrompt),
      negative: normalizeText(entry.negativePrompt),
      charNames: entry.characterPrompts
          .map((c) => normalizeText(c.name))
          .where((s) => s.isNotEmpty)
          .toList(growable: false),
      charPrompts: entry.characterPrompts
          .map((c) => normalizeText('${c.prompt} ${c.negativePrompt}'))
          .where((s) => s.isNotEmpty)
          .toList(growable: false),
    );
    final cached = _CachedEntryIndex(sourceEntry: entry, baseIndex: baseIndex);
    _entryIndexCache[entry.id] = cached;
    return cached;
  }

  static String _buildTranslatedZh(
    PromptComboEntry entry,
    List<String> tagsNorm,
    PromptTagTranslator translator,
  ) {
    _debugTranslationBuildCount++;
    final translatedTagsBuffer = StringBuffer();
    final rawTags = <String>{
      ...extractPromptTags(entry.prompt),
      ...extractPromptTags(entry.prefixPrompt),
      ...extractPromptTags(entry.suffixPrompt),
      for (final c in entry.characterPrompts) ...extractPromptTags(c.prompt),
      for (final t in tagsNorm) t,
    };
    for (final tag in rawTags) {
      if (!_isAsciiOnly(tag)) continue;
      final zh = translator(tag);
      if (zh != null && zh.isNotEmpty) {
        if (translatedTagsBuffer.isNotEmpty) translatedTagsBuffer.write(' ');
        translatedTagsBuffer.write(normalizeText(zh));
      }
    }
    return translatedTagsBuffer.toString();
  }

  static bool _hasKnownConcept(String phrase, PromptTagTranslator translator) {
    for (final group in _synonymGroups) {
      if (group.contains(phrase)) return true;
    }
    final zh = translator(phrase);
    return zh != null && zh.trim().isNotEmpty;
  }

  static Set<String> _expandTerm(String term, PromptTagTranslator translator) {
    final out = <String>{term};
    if (term.isEmpty) return out;

    // 1. 匹配内置概念同义词族
    for (final group in _synonymGroups) {
      final matched = group.any((member) {
        if (member == term) return true;
        // 中文复合词如 "九尾狐娘" / "白发狐耳" 可匹配长度 >= 2 的中文族成员，
        // 或单字物种根如 "狐" (仅当 term 为含该字的中文词，如 "狐娘" / "白狐" / "狐耳")
        if (!_isAsciiOnly(term) && !_isAsciiOnly(member)) {
          if (member.length >= 2 && term.contains(member)) return true;
          if (member.length == 1 && term.length <= 4 && term.contains(member)) {
            return true;
          }
        }
        return false;
      });
      if (matched) {
        out.addAll(group);
      }
    }

    // 2. 通过离线词典反查表补充中英文映射 (O(1) 内存查询)
    final zh = translator(term);
    if (zh != null && zh.trim().isNotEmpty) {
      final normZh = normalizeText(zh);
      if (normZh.isNotEmpty) {
        out.add(normZh);
        // 若译文命中词族，进一步带出同概念英文/中文变体
        for (final group in _synonymGroups) {
          if (group.any(
            (m) =>
                m == normZh ||
                (!_isAsciiOnly(m) && m.length >= 2 && normZh.contains(m)),
          )) {
            out.addAll(group);
          }
        }
      }
    }

    return out;
  }

  static PromptLibrarySearchHit? _scoreEntry(
    PromptComboEntry entry,
    _CachedEntryIndex cached,
    _ParsedQuery query,
    PromptTagTranslator translator, {
    required bool useDefaultTranslator,
  }) {
    final index = cached.baseIndex;
    var translatedZh = '';
    if (query.needsTranslatedZh) {
      if (useDefaultTranslator) {
        final dictRevision = TagDictionaryService.instance.revision;
        if (cached.translatedZh != null &&
            cached.translationRevision == dictRevision) {
          translatedZh = cached.translatedZh!;
        } else {
          translatedZh = _buildTranslatedZh(entry, index.tags, translator);
          cached.translatedZh = translatedZh;
          cached.translationRevision = dictRevision;
        }
      } else {
        translatedZh = _buildTranslatedZh(entry, index.tags, translator);
      }
    }

    double totalScore = 0.0;
    final matchedTerms = <String>[];
    final seenMatched = <String>{};
    void recordMatch(String label) {
      if (label.isNotEmpty &&
          seenMatched.add(label) &&
          matchedTerms.length < 5) {
        matchedTerms.add(label);
      }
    }

    // 1. 完整短语直接匹配
    final fullHit = _matchTermInIndex(
      index,
      translatedZh,
      query.fullPhrase,
      isPrimary: true,
    );
    if (fullHit.score > 0) {
      totalScore += fullHit.score * 1.45;
      recordMatch(fullHit.evidence ?? query.fullPhrase);
    } else {
      // 完整短语的同义词匹配 (如 query="fox girl" 命中 "狐娘" / "kitsune")
      var bestPhraseSyn = 0.0;
      String? bestEvidence;
      for (final syn in query.phraseSynonyms) {
        final hit = _matchTermInIndex(
          index,
          translatedZh,
          syn,
          isPrimary: false,
        );
        if (hit.score > bestPhraseSyn) {
          bestPhraseSyn = hit.score;
          bestEvidence = hit.evidence ?? syn;
        }
      }
      if (bestPhraseSyn > 0) {
        totalScore += bestPhraseSyn * 0.95;
        if (bestEvidence != null) recordMatch(bestEvidence);
      }
    }

    // 2. 核心词组匹配 (多词查询按覆盖率计分)
    var matchedCoreGroups = 0;
    for (final group in query.coreGroups) {
      final primaryHit = _matchTermInIndex(
        index,
        translatedZh,
        group.primary,
        isPrimary: true,
      );
      if (primaryHit.score > 0) {
        matchedCoreGroups++;
        totalScore += primaryHit.score;
        recordMatch(primaryHit.evidence ?? group.primary);
        continue;
      }

      var bestSynScore = 0.0;
      String? bestSynEvidence;
      for (final syn in group.synonyms) {
        final synHit = _matchTermInIndex(
          index,
          translatedZh,
          syn,
          isPrimary: false,
        );
        if (synHit.score > bestSynScore) {
          bestSynScore = synHit.score;
          bestSynEvidence = synHit.evidence ?? syn;
        }
      }
      if (bestSynScore > 0) {
        matchedCoreGroups++;
        totalScore += bestSynScore * 0.78;
        if (bestSynEvidence != null) recordMatch(bestSynEvidence);
      }
    }

    // 核心守门：若既无完整短语命中，也无任何核心词组命中，直接过滤 (绝不让纯泛化词 "girl" 误召回)
    if (totalScore <= 0 ||
        (query.coreGroups.isNotEmpty &&
            matchedCoreGroups == 0 &&
            fullHit.score <= 0)) {
      return null;
    }

    // 多核心词覆盖率加权：全部核心词都命中的条目大幅靠前
    if (query.coreGroups.length > 1) {
      final coverage = matchedCoreGroups / query.coreGroups.length;
      totalScore += coverage * 450.0;
    }

    // 3. 泛化词仅作锦上添花加分 (例如 "fox girl" 中，同时有 "1girl" 的狐娘略高于纯 "fox" 场景)
    for (final generic in query.genericTokens) {
      final gHit = _matchTermInIndex(
        index,
        translatedZh,
        generic,
        isPrimary: false,
      );
      if (gHit.score > 0) {
        totalScore += math.min(gHit.score * 0.15, 60.0);
      }
    }

    return PromptLibrarySearchHit(
      entry: entry,
      score: totalScore,
      matchedTerms: matchedTerms,
    );
  }

  static ({double score, String? evidence}) _matchTermInIndex(
    _EntrySearchIndex index,
    String translatedZh,
    String term, {
    required bool isPrimary,
  }) {
    if (term.isEmpty) return const (score: 0.0, evidence: null);

    // 标题匹配权重最高
    if (index.title == term) {
      return (score: 1200.0, evidence: index.title);
    }
    if (_containsTerm(index.title, term, strictShortAscii: !isPrimary)) {
      return (score: 900.0, evidence: term);
    }

    // 所属系列名匹配
    if (index.series.isNotEmpty) {
      if (index.series == term) {
        return (score: 950.0, evidence: '系列:${index.series}');
      }
      if (_containsTerm(index.series, term, strictShortAscii: !isPrimary)) {
        return (score: 780.0, evidence: '系列:${index.series}');
      }
    }

    // 显式标签匹配
    for (final tag in index.tags) {
      if (tag == term) {
        return (score: 860.0, evidence: tag);
      }
      if (_containsTerm(tag, term, strictShortAscii: !isPrimary)) {
        return (score: 720.0, evidence: tag);
      }
    }

    // 多角色名称匹配
    for (final name in index.charNames) {
      if (name == term ||
          _containsTerm(name, term, strictShortAscii: !isPrimary)) {
        return (score: 760.0, evidence: name);
      }
    }

    // 主提示词 / 画风前后缀 / 多角色提示词匹配
    if (_containsTerm(index.prompt, term, strictShortAscii: true)) {
      return (score: 560.0, evidence: term);
    }
    if (_containsTerm(index.prefix, term, strictShortAscii: true) ||
        _containsTerm(index.suffix, term, strictShortAscii: true)) {
      return (score: 540.0, evidence: term);
    }
    for (final cp in index.charPrompts) {
      if (_containsTerm(cp, term, strictShortAscii: true)) {
        return (score: 520.0, evidence: term);
      }
    }

    // 词典自动映射的中文释义匹配 (例如条目写 serafuku，搜索 "水手服")
    if (translatedZh.isNotEmpty &&
        !_isAsciiOnly(term) &&
        translatedZh.contains(term)) {
      return (score: 480.0, evidence: '词典:$term');
    }

    // 分类与负面词匹配
    if (index.category == term ||
        _containsTerm(index.category, term, strictShortAscii: true)) {
      return (score: 360.0, evidence: index.category);
    }
    if (_containsTerm(index.negative, term, strictShortAscii: true)) {
      return (score: 260.0, evidence: term);
    }

    return const (score: 0.0, evidence: null);
  }

  /// 词边界感知匹配：
  /// - 非 ASCII (中文等) 直接子串匹配；
  /// - 短 ASCII 词 (如 fox / cat / elf / red) 要求前边界非英文字母，避免 "cat" 误命中 "location"、"elf" 误命中 "selfie"；
  /// - 较长 ASCII 词优先词边界匹配，也兼容无空格拼接词 (如 hatsunemiku)。
  static bool _containsTerm(
    String haystack,
    String needle, {
    bool strictShortAscii = true,
  }) {
    if (haystack.isEmpty || needle.isEmpty) return false;
    if (!_isAsciiOnly(needle)) {
      return haystack.contains(needle);
    }

    var start = 0;
    while (true) {
      final idx = haystack.indexOf(needle, start);
      if (idx == -1) return false;

      final leftOk = idx == 0 || !_isAsciiLetter(haystack.codeUnitAt(idx - 1));
      final end = idx + needle.length;
      final rightOk =
          end >= haystack.length || !_isAsciiLetter(haystack.codeUnitAt(end));

      if (leftOk && rightOk) return true;
      // 允许英文词干前缀 (如 fox -> foxes, kitsune -> kitsunemimi)，但左侧必须是词首
      if (leftOk && needle.length >= 3) return true;
      // 长度 >= 4 且非严格模式时允许内部子串 (如 miku -> hatsunemiku)
      if (!strictShortAscii && needle.length >= 4) return true;

      start = idx + 1;
    }
  }

  static bool _isAsciiOnly(String s) {
    for (var i = 0; i < s.length; i++) {
      if (s.codeUnitAt(i) >= 128) return false;
    }
    return true;
  }

  static bool _isAsciiLetter(int codeUnit) =>
      (codeUnit >= 0x61 && codeUnit <= 0x7A) ||
      (codeUnit >= 0x41 && codeUnit <= 0x5A);
}

class _QueryTermGroup {
  final String primary;
  final Set<String> synonyms;

  const _QueryTermGroup({required this.primary, required this.synonyms});
}

class _ParsedQuery {
  final String fullPhrase;
  final Set<String> phraseSynonyms;
  final List<_QueryTermGroup> coreGroups;
  final List<String> genericTokens;
  final bool needsTranslatedZh;

  const _ParsedQuery({
    required this.fullPhrase,
    required this.phraseSynonyms,
    required this.coreGroups,
    required this.genericTokens,
    required this.needsTranslatedZh,
  });
}

class _EntrySearchIndex {
  final String title;
  final String series;
  final String category;
  final List<String> tags;
  final String prompt;
  final String prefix;
  final String suffix;
  final String negative;
  final List<String> charNames;
  final List<String> charPrompts;

  const _EntrySearchIndex({
    required this.title,
    required this.series,
    required this.category,
    required this.tags,
    required this.prompt,
    required this.prefix,
    required this.suffix,
    required this.negative,
    required this.charNames,
    required this.charPrompts,
  });
}

class _CachedEntryIndex {
  PromptComboEntry sourceEntry;
  final _EntrySearchIndex baseIndex;
  String? translatedZh;
  int translationRevision = -1;

  _CachedEntryIndex({required this.sourceEntry, required this.baseIndex});
}
