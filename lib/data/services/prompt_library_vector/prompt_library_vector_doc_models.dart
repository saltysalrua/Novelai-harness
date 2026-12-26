import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/nai_special_tags.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/services/readonly_sqlite_handle.dart';
import 'package:sqlite3/sqlite3.dart';

/// 单测可观测计数：记录主线程 computeContentHash 调用次数（仅 assert 启用时递增）
int vectorHashComputeCount = 0;

final RegExp _tokenSplitRegex = RegExp(r'[,，\n|]+');
final RegExp _weightWrapRegex = RegExp(r'^-?\d+(?:\.\d+)?::|::$');

String cleanPromptTagToken(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return '';
  // 去掉 NovelAI 权重包装 (如 1.2::tag:: / {tag} / [tag])
  s = s.replaceAll(_weightWrapRegex, '').trim();
  while (s.length >= 2 &&
      ((s.startsWith('{') && s.endsWith('}')) ||
          (s.startsWith('[') && s.endsWith(']')))) {
    s = s.substring(1, s.length - 1).trim();
  }
  return s.replaceAll('_', ' ').toLowerCase();
}

/// 计算语义文档内容摘要（用于增量跳过未改动词条）
String computeVectorContentHash(String documentText) {
  assert(() {
    vectorHashComputeCount++;
    return true;
  }());
  return sha1.convert(utf8.encode(documentText)).toString();
}

/// 轻量跨 isolate 词条语义载荷（仅包含构建语义文档所需字段）
class WorkerEntryInput {
  final String id;
  final String title;
  final String category;
  final String series;
  final List<String> tags;
  final bool isStyle;
  final String prefixPrompt;
  final String suffixPrompt;
  final String prompt;
  final List<String> charNames;
  final List<String> charPrompts;

  const WorkerEntryInput({
    required this.id,
    required this.title,
    required this.category,
    required this.series,
    required this.tags,
    required this.isStyle,
    required this.prefixPrompt,
    required this.suffixPrompt,
    required this.prompt,
    required this.charNames,
    required this.charPrompts,
  });

  factory WorkerEntryInput.fromEntry(PromptComboEntry entry) {
    final charNames = <String>[for (final c in entry.characterPrompts) c.name];
    final charPrompts = <String>[
      for (final c in entry.characterPrompts) c.prompt,
    ];
    return WorkerEntryInput(
      id: entry.id,
      title: entry.title,
      category: entry.category,
      series: entry.series,
      tags: List<String>.unmodifiable(entry.tags),
      isStyle: entry.isStyle,
      prefixPrompt: entry.prefixPrompt,
      suffixPrompt: entry.suffixPrompt,
      prompt: entry.prompt,
      charNames: List<String>.unmodifiable(charNames),
      charPrompts: List<String>.unmodifiable(charPrompts),
    );
  }
}

/// 预计算词条语义文档与哈希（用于自定义 translator 或纯内存词典场景）
class PrecomputedEntryDoc {
  final String id;
  final String hash;
  final String doc;

  const PrecomputedEntryDoc({
    required this.id,
    required this.hash,
    required this.doc,
  });
}

/// 单条词条语义文档与 SHA-1 摘要缓存项（按字段内容与词典 revision 失效）
class CachedSemanticDoc {
  final int dictRevision;
  final String title;
  final String category;
  final String series;
  final List<String> tags;
  final bool isStyle;
  final String prefixPrompt;
  final String suffixPrompt;
  final String prompt;
  final List<String> charNames;
  final List<String> charPrompts;
  final String document;
  final String contentHash;

  const CachedSemanticDoc({
    required this.dictRevision,
    required this.title,
    required this.category,
    required this.series,
    required this.tags,
    required this.isStyle,
    required this.prefixPrompt,
    required this.suffixPrompt,
    required this.prompt,
    required this.charNames,
    required this.charPrompts,
    required this.document,
    required this.contentHash,
  });

  bool matchesEntry(PromptComboEntry entry, int revision) {
    if (dictRevision != revision ||
        title != entry.title ||
        category != entry.category ||
        series != entry.series ||
        isStyle != entry.isStyle ||
        prefixPrompt != entry.prefixPrompt ||
        suffixPrompt != entry.suffixPrompt ||
        prompt != entry.prompt) {
      return false;
    }
    if (!_listEquals(tags, entry.tags)) return false;
    final chars = entry.characterPrompts;
    if (charNames.length != chars.length ||
        charPrompts.length != chars.length) {
      return false;
    }
    for (var i = 0; i < chars.length; i++) {
      if (charNames[i] != chars[i].name || charPrompts[i] != chars[i].prompt) {
        return false;
      }
    }
    return true;
  }

  bool matchesInput(WorkerEntryInput input, int revision) {
    return dictRevision == revision &&
        title == input.title &&
        category == input.category &&
        series == input.series &&
        isStyle == input.isStyle &&
        prefixPrompt == input.prefixPrompt &&
        suffixPrompt == input.suffixPrompt &&
        prompt == input.prompt &&
        _listEquals(tags, input.tags) &&
        _listEquals(charNames, input.charNames) &&
        _listEquals(charPrompts, input.charPrompts);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 纯函数构建语义索引文档（主线程与 worker isolate 共用）
String buildSemanticDocumentFromFields({
  required String title,
  required String category,
  required String series,
  required List<String> tags,
  required bool isStyle,
  required String prefixPrompt,
  required String suffixPrompt,
  required String prompt,
  required List<String> charNames,
  required List<String> charPrompts,
  required PromptTagTranslator translator,
}) {
  final parts = <String>[];
  final trimmedTitle = title.trim();
  if (trimmedTitle.isNotEmpty) parts.add('标题: $trimmedTitle');

  final trimmedCat = category.trim();
  if (trimmedCat.isNotEmpty) parts.add('分类: $trimmedCat');

  final trimmedSeries = series.trim();
  if (trimmedSeries.isNotEmpty) parts.add('系列: $trimmedSeries');

  if (tags.isNotEmpty) {
    parts.add('标签: ${tags.join(', ')}');
  }

  final promptSegments = <String>[];
  if (isStyle) {
    final prefix = prefixPrompt.trim();
    if (prefix.isNotEmpty) promptSegments.add(prefix);
    final suffix = suffixPrompt.trim();
    if (suffix.isNotEmpty) promptSegments.add(suffix);
  }
  final mainPrompt = prompt.trim();
  if (mainPrompt.isNotEmpty) {
    promptSegments.add(mainPrompt);
  }
  final charCount = charPrompts.length;
  for (var i = 0; i < charCount; i++) {
    final cp = charPrompts[i].trim();
    if (cp.isEmpty) continue;
    final cn = i < charNames.length ? charNames[i].trim() : '';
    promptSegments.add(cn.isNotEmpty ? '$cn: $cp' : cp);
  }

  final combinedPrompt = promptSegments.join(', ');
  if (combinedPrompt.isNotEmpty) {
    final clippedPrompt = combinedPrompt.length > 600
        ? combinedPrompt.substring(0, 600)
        : combinedPrompt;
    parts.add('提示词: $clippedPrompt');

    // 借助本地离线词典补充高频标签的中文释义，强化跨语言检索与 Rerank 理解
    final zhHints = <String>[];
    final seenZh = <String>{};
    for (final rawToken in combinedPrompt.split(_tokenSplitRegex)) {
      final cleaned = cleanPromptTagToken(rawToken);
      if (cleaned.isEmpty) continue;
      final zh = translator(cleaned)?.trim();
      if (zh != null && zh.isNotEmpty && seenZh.add(zh)) {
        zhHints.add(zh);
        if (zhHints.length >= 24) break;
      }
    }
    if (zhHints.isNotEmpty) {
      parts.add('释义: ${zhHints.join('、')}');
    }
  }

  return parts.join('\n');
}

/// Worker 侧只读 Danbooru 词典查询器（与 TagDictionaryService.translationOf 保持完全一致）
class WorkerTagTranslator {
  static final Map<String, String> _specialTagToZh = () {
    final map = <String, String>{};
    for (final t in kNaiSpecialTags) {
      map[t.tag.toLowerCase()] = t.zh;
    }
    return map;
  }();

  static const int _lruCapacity = 1024;
  static const String _lookupSql =
      'SELECT zh FROM tags WHERE tag_spaced = ? LIMIT 1';
  final Map<String, String?> _lru = <String, String?>{};
  final ReadonlySqliteHandle _dbHandle = ReadonlySqliteHandle(
    logScope: 'PromptLibraryVectorWorker',
    cacheSizeKiB: 1024,
  );
  PreparedStatement? _stmt;
  String? _openedPath;
  int _openedRevision = -1;

  void sync({required String? dbPath, required int revision}) {
    if (_openedPath == dbPath && _openedRevision == revision) return;
    closeHandle();
    _lru.clear();
    _openedPath = dbPath;
    _openedRevision = revision;
  }

  void _ensureOpen() {
    if (_stmt != null) return;
    final dbPath = _openedPath;
    if (dbPath == null || dbPath.isEmpty || !File(dbPath).existsSync()) {
      return;
    }
    try {
      _dbHandle.ensureOpen(dbPath);
      _stmt = _dbHandle.prepare(_lookupSql);
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryVectorWorker',
        operation: 'open tag dictionary database',
        error: e,
        stackTrace: st,
      );
      closeHandle();
    }
  }

  String? translationOf(String tagName) {
    final key = tagName.trim().replaceAll('_', ' ').toLowerCase();
    final special = _specialTagToZh[key];
    if (special != null) return special;
    if (_lru.containsKey(key)) {
      final cached = _lru.remove(key);
      _lru[key] = cached;
      if (cached != null) return cached;
      return naiYearTagTranslation(key);
    }
    _ensureOpen();
    final stmt = _stmt;
    String? zh;
    if (stmt != null) {
      try {
        final rows = stmt.select([key]);
        if (rows.isNotEmpty) {
          final raw = rows.first['zh'] as String?;
          if (raw != null && raw.isNotEmpty) {
            zh = raw;
          }
        }
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: 'PromptLibraryVectorWorker',
          operation: 'lookup tag translation',
          error: e,
          stackTrace: st,
        );
      }
    }
    if (_lru.length >= _lruCapacity) {
      _lru.remove(_lru.keys.first);
    }
    _lru[key] = zh;
    if (zh != null) return zh;
    return naiYearTagTranslation(key);
  }

  /// 仅释放底层 SQLite 句柄与预编译语句，保留同一 revision 下的 LRU 缓存
  /// 避免在 Windows 下持久锁住 `danbooru_dict.db` 阻塞词库热替换
  void closeHandle() {
    _stmt = null;
    _dbHandle.close();
  }

  void dispose() {
    _lru.clear();
    closeHandle();
    _openedPath = null;
    _openedRevision = -1;
  }
}
