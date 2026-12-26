import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_scorer.dart';
import 'package:sqlite3/sqlite3.dart';

/// 计算 UTF-16/Unicode 前缀范围扫描的开区间上界 (`col >= prefix AND col < upperBound`)。
/// 若所有码元均 >= 0xFFFF 则返回 null，调用方省略上界条件。
@visibleForTesting
String? computePrefixUpperBound(String prefix) {
  if (prefix.isEmpty) return null;
  final units = prefix.codeUnits;
  for (var i = units.length - 1; i >= 0; i--) {
    var nextUnit = units[i] + 1;
    // 跳过 UTF-16 代理区，保证 UTF-8 合法
    if (nextUnit >= 0xD800 && nextUnit <= 0xDFFF) {
      nextUnit = 0xE000;
    }
    if (nextUnit <= 0xFFFF) {
      final next = List<int>.of(units.sublist(0, i + 1));
      next[i] = nextUnit;
      return String.fromCharCodes(next);
    }
  }
  return null;
}

String _quoteFtsTerm(String term) => '"${term.replaceAll('"', '""')}"';

String _escapeLike(String input) {
  return input
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}

/// 构造 Query 1 (前缀 B-tree 范围扫描) 的 SQL 与参数，供查询和单测 EXPLAIN QUERY PLAN 共用
@visibleForTesting
({String sql, List<Object?> args}) buildTagPrefixQuery(
  String qSpace, {
  DanbooruTagCategory? category,
  required int candidateLimit,
}) {
  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';
  final upperBound = computePrefixUpperBound(qSpace);
  if (upperBound != null) {
    return (
      sql:
          'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
          'FROM tags t WHERE t.tag_spaced >= ? AND t.tag_spaced < ?$catFilter '
          'ORDER BY +t.count DESC LIMIT ?',
      args: [qSpace, upperBound, candidateLimit],
    );
  }
  return (
    sql:
        'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
        'FROM tags t WHERE t.tag_spaced >= ?$catFilter '
        'ORDER BY +t.count DESC LIMIT ?',
    args: [qSpace, candidateLimit],
  );
}

/// 构造 Query 2 (FTS5 trigram 全文召回) 的 SQL 与参数
@visibleForTesting
({String sql, List<Object?> args}) buildTagFtsQuery(
  String normalizedQ,
  String qSpace,
  String qUnder, {
  DanbooruTagCategory? category,
  required int candidateLimit,
}) {
  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';
  final ftsTerms = <String>{
    _quoteFtsTerm(qSpace),
    _quoteFtsTerm(qUnder),
    _quoteFtsTerm(normalizedQ),
  };
  return (
    sql:
        'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
        'FROM tags_fts f JOIN tags t ON t.id = f.rowid '
        'WHERE tags_fts MATCH ?$catFilter '
        'ORDER BY t.count DESC LIMIT ?',
    args: [ftsTerms.join(' OR '), candidateLimit],
  );
}

/// 构造 Query 3 (多词 FTS5 预过滤) 的 SQL 与参数，仅在存在长度 >= 3 的 token 时返回非空
@visibleForTesting
({String sql, List<Object?> args})? buildTagMultiTokenFtsQuery(
  List<String> queryTokens, {
  DanbooruTagCategory? category,
  required int candidateLimit,
}) {
  final longTokens = <String>[];
  final shortTokens = <String>[];
  for (final token in queryTokens) {
    if (token.length >= 3) {
      longTokens.add(token);
    } else {
      shortTokens.add(token);
    }
  }
  if (longTokens.isEmpty) return null;
  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';
  final ftsQuery = longTokens.map(_quoteFtsTerm).join(' AND ');
  final whereParts = <String>['tags_fts MATCH ?'];
  final args = <Object?>[ftsQuery];
  for (final token in shortTokens) {
    final esc = _escapeLike(token);
    whereParts.add(
      "(t.tag_spaced LIKE ? ESCAPE '\\' OR t.zh_full LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\')",
    );
    args.addAll(['%$esc%', '%$esc%', '%$esc%']);
  }
  args.add(candidateLimit);
  return (
    sql:
        'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
        'FROM tags_fts f JOIN tags t ON t.id = f.rowid '
        'WHERE ${whereParts.join(' AND ')}$catFilter '
        'ORDER BY t.count DESC LIMIT ?',
    args: args,
  );
}

/// 构造 1~2 字短词的 `tag_short_grams` 主键预排序查询，供 Query 4 与 EXPLAIN QUERY PLAN 单测共用
@visibleForTesting
({String sql, List<Object?> args}) buildTagShortGramQuery(
  String gram, {
  DanbooruTagCategory? category,
  required int candidateLimit,
}) {
  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';
  return (
    sql:
        'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
        'FROM tag_short_grams g JOIN tags t ON t.id = g.tag_id '
        'WHERE g.gram = ?$catFilter '
        'ORDER BY g.count DESC LIMIT ?',
    args: [gram, candidateLimit],
  );
}

/// 构造全短词多 token 查询（使用首个索引化的 1~2 字短词走 `tag_short_grams` 预过滤）
@visibleForTesting
({String sql, List<Object?> args})? buildTagMultiTokenShortGramQuery(
  List<String> queryTokens, {
  DanbooruTagCategory? category,
  required int candidateLimit,
}) {
  String? anchor;
  var anchorIdx = -1;
  for (var i = 0; i < queryTokens.length; i++) {
    final token = queryTokens[i];
    if (!isIndexedShortGram(token)) continue;
    if (anchor == null || token.length > anchor.length) {
      anchor = token;
      anchorIdx = i;
      if (anchor.length == 2) break;
    }
  }
  if (anchor == null) return null;

  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';
  final whereParts = <String>['g.gram = ?'];
  final args = <Object?>[anchor];
  for (var i = 0; i < queryTokens.length; i++) {
    if (i == anchorIdx) continue;
    final token = queryTokens[i];
    final esc = _escapeLike(token);
    final escUnder = _escapeLike(token.replaceAll(' ', '_'));
    whereParts.add(
      "(t.tag_spaced LIKE ? ESCAPE '\\' OR t.zh_full LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\')",
    );
    args.addAll(['%$esc%', '%$esc%', '%$esc%', '%$escUnder%']);
  }
  args.add(candidateLimit);
  return (
    sql:
        'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
        'FROM tag_short_grams g JOIN tags t ON t.id = g.tag_id '
        'WHERE ${whereParts.join(' AND ')}$catFilter '
        'ORDER BY g.count DESC LIMIT ?',
    args: args,
  );
}

/// 从 SQLite 召回候选词条后走统一精确打分
@visibleForTesting
List<TagSuggestion> queryTagDatabaseForTest(
  Database db,
  String rawQ, {
  DanbooruTagCategory? category,
  int limit = 10,
}) => queryTagDatabase(db, rawQ, category: category, limit: limit);

/// 从 SQLite 召回候选词条后走统一精确打分
List<TagSuggestion> queryTagDatabase(
  Database db,
  String rawQ, {
  DanbooruTagCategory? category,
  int limit = 10,
  Map<String, PreparedStatement>? stmtCache,
}) {
  if (limit <= 0) return const [];
  final normalizedQ = rawQ.trim().toLowerCase();
  if (normalizedQ.isEmpty) return const [];
  final qSpace = normalizedQ.replaceAll('_', ' ');
  final qUnder = normalizedQ.replaceAll(' ', '_');
  final candidateLimit = math.max(limit * 6, 60);
  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';

  final collector = _TagRecallCollector(db, stmtCache);

  // 1. 高优先级前缀召回 (B-tree 范围扫描)
  final prefixQuery = buildTagPrefixQuery(
    qSpace,
    category: category,
    candidateLimit: candidateLimit,
  );
  collector.runAndCollect(prefixQuery.sql, prefixQuery.args);

  // 2. FTS5 trigram 全文召回 (3+ 字符)
  final ftsSucceeded = _recallByFts(
    collector,
    normalizedQ: normalizedQ,
    qSpace: qSpace,
    qUnder: qUnder,
    category: category,
    candidateLimit: candidateLimit,
  );

  // 3. 多词乱序 / 中英混合召回
  final queryTokens = qSpace
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  if (queryTokens.length >= 2 && collector.candidates.length < limit) {
    _recallMultiToken(
      collector,
      queryTokens: queryTokens,
      category: category,
      catFilter: catFilter,
      candidateLimit: candidateLimit,
    );
  }

  // 4. 1~2 字超短中文/日韩文/短别名召回与 LIKE 兜底
  if (collector.candidates.length < limit &&
      (normalizedQ.length < 3 || !ftsSucceeded)) {
    _recallShortOrLikeFallback(
      collector,
      normalizedQ: normalizedQ,
      qSpace: qSpace,
      qUnder: qUnder,
      category: category,
      catFilter: catFilter,
      limit: limit,
      candidateLimit: candidateLimit,
    );
  }

  return scanTagDictEntries(
    collector.candidates,
    normalizedQ,
    category: category,
    limit: limit,
  );
}

bool _recallByFts(
  _TagRecallCollector collector, {
  required String normalizedQ,
  required String qSpace,
  required String qUnder,
  required DanbooruTagCategory? category,
  required int candidateLimit,
}) {
  if (normalizedQ.length < 3) return false;
  final ftsQuery = buildTagFtsQuery(
    normalizedQ,
    qSpace,
    qUnder,
    category: category,
    candidateLimit: candidateLimit,
  );
  try {
    collector.runAndCollect(ftsQuery.sql, ftsQuery.args);
    return true;
  } catch (e, st) {
    DiagnosticLogger.logError(
      scope: 'TagDictionaryWorker',
      operation: 'fts5 trigram query',
      error: e,
      stackTrace: st,
    );
    return false;
  }
}

void _recallMultiToken(
  _TagRecallCollector collector, {
  required List<String> queryTokens,
  required DanbooruTagCategory? category,
  required String catFilter,
  required int candidateLimit,
}) {
  final multiTokenFts = buildTagMultiTokenFtsQuery(
    queryTokens,
    category: category,
    candidateLimit: candidateLimit,
  );
  if (multiTokenFts != null) {
    try {
      collector.runAndCollect(multiTokenFts.sql, multiTokenFts.args);
      return;
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryWorker',
        operation: 'multi-token fts5 query',
        error: e,
        stackTrace: st,
      );
    }
  }

  final multiTokenShort = buildTagMultiTokenShortGramQuery(
    queryTokens,
    category: category,
    candidateLimit: candidateLimit,
  );
  if (multiTokenShort != null) {
    try {
      collector.runAndCollect(multiTokenShort.sql, multiTokenShort.args);
      return;
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryWorker',
        operation: 'multi-token short-gram query',
        error: e,
        stackTrace: st,
      );
    }
  }

  final whereParts = <String>[];
  final args = <Object?>[];
  for (final token in queryTokens) {
    final esc = _escapeLike(token);
    final escUnder = _escapeLike(token.replaceAll(' ', '_'));
    whereParts.add(
      "(t.tag_spaced LIKE ? ESCAPE '\\' OR t.zh_full LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\')",
    );
    args.addAll(['%$esc%', '%$esc%', '%$esc%', '%$escUnder%']);
  }
  args.add(candidateLimit);
  collector.runAndCollect(
    'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
    'FROM tags t WHERE ${whereParts.join(' AND ')}$catFilter '
    'ORDER BY t.count DESC LIMIT ?',
    args,
  );
}

void _recallShortOrLikeFallback(
  _TagRecallCollector collector, {
  required String normalizedQ,
  required String qSpace,
  required String qUnder,
  required DanbooruTagCategory? category,
  required String catFilter,
  required int limit,
  required int candidateLimit,
}) {
  var shortGramExhaustive = false;
  if (normalizedQ.length < 3) {
    final gramQuery = buildTagShortGramQuery(
      normalizedQ,
      category: category,
      candidateLimit: candidateLimit,
    );
    try {
      collector.runAndCollect(gramQuery.sql, gramQuery.args);
      if (qUnder != normalizedQ) {
        final underQuery = buildTagShortGramQuery(
          qUnder,
          category: category,
          candidateLimit: candidateLimit,
        );
        collector.runAndCollect(underQuery.sql, underQuery.args);
      }
      if (isIndexedShortGram(normalizedQ)) {
        shortGramExhaustive = true;
      }
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'TagDictionaryWorker',
        operation: 'short-gram query',
        error: e,
        stackTrace: st,
      );
    }
  }
  if (!shortGramExhaustive && collector.candidates.length < limit) {
    final escapedRaw = _escapeLike(normalizedQ);
    final escapedSpace = _escapeLike(qSpace);
    final escapedUnder = _escapeLike(qUnder);
    collector.runAndCollect(
      'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
      "FROM tags t WHERE (t.zh_full LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\' OR t.tag_spaced LIKE ? ESCAPE '\\')$catFilter "
      'ORDER BY t.count DESC LIMIT ?',
      [
        '%$escapedRaw%',
        '%$escapedRaw%',
        '%$escapedUnder%',
        '%$escapedSpace%',
        candidateLimit,
      ],
    );
  }
}

class _TagRecallCollector {
  _TagRecallCollector(this._db, this._stmtCache);

  final Database _db;
  final Map<String, PreparedStatement>? _stmtCache;
  final Set<int> _seenIds = <int>{};
  final List<TagDictEntry> candidates = <TagDictEntry>[];

  ResultSet _select(String sql, List<Object?> args) {
    final cache = _stmtCache;
    if (cache == null) {
      return _db.select(sql, args);
    }
    var stmt = cache[sql];
    if (stmt == null) {
      if (cache.length >= 64) {
        for (final s in cache.values) {
          try {
            s.dispose();
          } catch (e, st) {
            DiagnosticLogger.logError(
              scope: 'TagDictionaryWorker',
              operation: 'evict cached statement',
              error: e,
              stackTrace: st,
            );
          }
        }
        cache.clear();
      }
      stmt = _db.prepare(sql);
      cache[sql] = stmt;
    }
    return stmt.select(args);
  }

  void runAndCollect(String sql, List<Object?> args) {
    for (final row in _select(sql, args)) {
      final id = row['id'] as int;
      if (!_seenIds.add(id)) continue;
      final tag = row['tag'] as String;
      final tagSpaced = row['tag_spaced'] as String;
      final zhRaw = row['zh'] as String?;
      final zhFull = (row['zh_full'] as String?) ?? '';
      final aliasesRaw = (row['aliases'] as String?) ?? '';
      final catCode = (row['cat'] as int?) ?? 0;
      final count = (row['count'] as int?) ?? 0;
      final aliases = aliasesRaw.isEmpty
          ? const <String>[]
          : aliasesRaw
                .split(',')
                .map((a) => a.trim())
                .where((a) => a.isNotEmpty)
                .toList(growable: false);
      candidates.add(
        TagDictEntry(
          tag: tag,
          tagLower: tag.toLowerCase(),
          tagSpaced: tagSpaced,
          count: count,
          popularityBoost: count > 0 ? (math.log(count + 1) * 8.0) : 0.0,
          zh: (zhRaw != null && zhRaw.isNotEmpty) ? zhRaw : null,
          zhLower: zhFull,
          aliases: aliases,
          category: DanbooruTagCategory.fromCode(catCode.toString()),
        ),
      );
    }
  }
}
