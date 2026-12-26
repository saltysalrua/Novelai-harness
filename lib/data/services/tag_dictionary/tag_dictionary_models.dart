import 'package:flutter/foundation.dart';
import 'package:novelai_harness/data/models/nai_special_tags.dart';
import 'package:novelai_harness/data/models/tag_models.dart';

const double kNaiSpecialBoost = 92.0;
const int kOldestYearTag = 1900;
const int kTagDictionarySchemaVersion = 2;

@visibleForTesting
const int tagDictionarySchemaVersionForTest = kTagDictionarySchemaVersion;

/// 主线程点查 LRU 缓存记录 (仅缓存最近访问的 1024 条，占用 < 200KB)
class TagLookupRecord {
  final String? zh;
  final DanbooruTagCategory category;

  const TagLookupRecord(this.zh, this.category);
}

/// 内部词条结构 (仅用于少量候选行打分与官方专属词，不再全表常驻内存)
class TagDictEntry {
  final String tag;
  final String tagLower;
  final String tagSpaced;
  final int count;
  final double popularityBoost;
  final String? zh;
  final String zhLower;
  final List<String> aliases;
  final DanbooruTagCategory category;
  final String? specialLabel;

  const TagDictEntry({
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

/// 打分候选记录 (供 Top-K 最小堆维护)
class ScoredTagMatch {
  final TagDictEntry entry;
  final String? matchedAlias;
  final double score;

  const ScoredTagMatch(this.entry, this.matchedAlias, this.score);
}

/// 旧版 4 列词库的启发式分类推断 (无官方分类数据时兜底)
DanbooruTagCategory inferTagCategory(String tag) {
  if (tag.contains('(') && tag.endsWith(')')) {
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

/// NovelAI 官方专属词条视图 (仅几十条，体积极小)
final List<TagDictEntry> naiSpecialTagEntries = [
  for (final t in kNaiSpecialTags)
    TagDictEntry(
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

bool _isCjkPunctuation(int cu) {
  return cu == 0x3000 || // 全角空格
      cu == 0x3001 || // 、
      cu == 0x3002 || // 。
      cu == 0xFF0C || // ，
      cu == 0xFF1B || // ；
      cu == 0xFF1A || // ：
      cu == 0xFF08 || // （
      cu == 0xFF09 || // ）
      cu == 0x3010 || // 【
      cu == 0x3011 || // 】
      cu == 0x300A || // 《
      cu == 0x300B || // 》
      cu == 0x00B7; // ·
}

bool _isNonAsciiGramChar(int cu) =>
    cu > 0x7F && (cu < 0xD800 || cu > 0xDFFF) && !_isCjkPunctuation(cu);

bool isIndexedShortGram(String s) {
  if (s.isEmpty || s.length > 2) return false;
  for (var i = 0; i < s.length; i++) {
    if (!_isNonAsciiGramChar(s.codeUnitAt(i))) return false;
  }
  return true;
}

void _collectShortGramsForText(String text, Set<String> out) {
  final len = text.length;
  for (var i = 0; i < len; i++) {
    final c0 = text.codeUnitAt(i);
    if (!_isNonAsciiGramChar(c0)) continue;
    out.add(text.substring(i, i + 1));
    if (i + 1 < len && _isNonAsciiGramChar(text.codeUnitAt(i + 1))) {
      out.add(text.substring(i, i + 2));
    }
  }
}

void collectShortGrams(String zhFull, String aliasesRaw, Set<String> out) {
  out.clear();
  if (zhFull.isNotEmpty) {
    _collectShortGramsForText(zhFull, out);
  }
  if (aliasesRaw.isNotEmpty) {
    final aliasesLower = aliasesRaw.toLowerCase();
    _collectShortGramsForText(aliasesLower, out);
    var start = 0;
    final len = aliasesLower.length;
    while (start <= len) {
      var comma = aliasesLower.indexOf(',', start);
      if (comma < 0) comma = len;
      final token = aliasesLower.substring(start, comma).trim();
      if (token.isNotEmpty && token.length <= 2) {
        out.add(token);
        if (token.contains('_')) {
          out.add(token.replaceAll('_', ' '));
        }
      }
      start = comma + 1;
    }
  }
}
