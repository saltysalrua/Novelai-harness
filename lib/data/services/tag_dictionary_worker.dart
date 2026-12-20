part of 'tag_dictionary_service.dart';

/// 内部词条结构 (仅用于少量候选行打分与官方专属词，不再全表常驻内存)
class _DictEntry {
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

/// 旧版 4 列词库的启发式分类推断 (无官方分类数据时兜底)
DanbooruTagCategory _inferCategory(String tag) {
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

const double _kNaiSpecialBoost = 92.0;
const int _kOldestYearTag = 1900;

// ==================== SQLite 流式建库与检索 ====================

int _buildDiskDbFromTsvTask(
  ({String tmpPath, String rawTsv, bool fromInstalled}) task,
) {
  final tmpFile = File(task.tmpPath);
  if (tmpFile.existsSync()) tmpFile.deleteSync();
  final db = sqlite3.open(task.tmpPath);
  try {
    return _buildSqliteDatabaseFromTsv(
      db,
      task.rawTsv,
      fromInstalled: task.fromInstalled,
    );
  } finally {
    db.dispose();
  }
}

int _buildDiskDbFromGzipTask(
  ({String tmpPath, IsolateBytes gzipBytes, bool fromInstalled}) task,
) {
  final raw = utf8.decode(GZipCodec().decode(task.gzipBytes.materialize()));
  return _buildDiskDbFromTsvTask((
    tmpPath: task.tmpPath,
    rawTsv: raw,
    fromInstalled: task.fromInstalled,
  ));
}

/// 流式逐行解析 TSV 并写入 SQLite (禁止 LineSplitter().convert 一次性分配 32 万行数组)
int _buildSqliteDatabaseFromTsv(
  Database db,
  String raw, {
  required bool fromInstalled,
}) {
  db.execute('PRAGMA journal_mode = OFF;');
  db.execute('PRAGMA synchronous = OFF;');
  db.execute('PRAGMA cache_size = -1024;');

  db.execute('''
    CREATE TABLE meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE tags (
      id INTEGER PRIMARY KEY,
      tag TEXT NOT NULL,
      tag_spaced TEXT NOT NULL,
      zh TEXT,
      zh_full TEXT,
      aliases TEXT,
      cat INTEGER NOT NULL,
      count INTEGER NOT NULL
    );
  ''');

  db.execute('BEGIN IMMEDIATE;');
  final insertStmt = db.prepare(
    'INSERT OR REPLACE INTO tags (tag, tag_spaced, zh, zh_full, aliases, cat, count) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
  );

  var inserted = 0;
  final len = raw.length;
  var lineStart = 0;

  while (lineStart < len) {
    var lineEnd = raw.indexOf('\n', lineStart);
    if (lineEnd < 0) lineEnd = len;
    var effectiveEnd = lineEnd;
    if (effectiveEnd > lineStart && raw.codeUnitAt(effectiveEnd - 1) == 13) {
      effectiveEnd--;
    }

    if (effectiveEnd > lineStart) {
      final line = raw.substring(lineStart, effectiveEnd);
      final f = line.split('\t');
      if (f.length >= 2) {
        final tag = f[0].trim();
        final count = int.tryParse(f[1]) ?? 0;
        if (tag.isNotEmpty && count >= 10) {
          String? zh;
          String zhFull = '';
          if (f.length > 2 && f[2].trim().isNotEmpty) {
            final rawZh = f[2].trim();
            zhFull = rawZh.toLowerCase();
            var cut = rawZh.length;
            for (final sep in const [',', '，', '、', ';', '；', '|']) {
              final idx = rawZh.indexOf(sep);
              if (idx >= 0 && idx < cut) cut = idx;
            }
            final first = rawZh.substring(0, cut).trim();
            if (first.isNotEmpty) zh = first;
          }

          final aliasesRaw = (f.length > 3) ? f[3].trim() : '';
          final cat = f.length > 4
              ? DanbooruTagCategory.fromCode(f[4])
              : _inferCategory(tag);
          final tagLower = tag.toLowerCase();
          final tagSpaced = tagLower.contains('_')
              ? tagLower.replaceAll('_', ' ')
              : tagLower;

          insertStmt.execute([
            tag,
            tagSpaced,
            zh ?? '',
            zhFull,
            aliasesRaw,
            cat.code,
            count,
          ]);
          inserted++;
        }
      }
    }
    lineStart = lineEnd + 1;
  }

  insertStmt.dispose();
  db.execute(
    'INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)',
    ['from_installed', fromInstalled ? '1' : '0'],
  );
  db.execute(
    'CREATE UNIQUE INDEX idx_tags_spaced ON tags(tag_spaced);',
  );
  db.execute(
    'CREATE INDEX idx_tags_tag_prefix ON tags(tag COLLATE NOCASE);',
  );
  db.execute(
    'CREATE INDEX idx_tags_count ON tags(count DESC);',
  );
  db.execute('''
    CREATE VIRTUAL TABLE tags_fts USING fts5(
      tag_spaced,
      zh_full,
      aliases,
      content='tags',
      content_rowid='id',
      tokenize='trigram'
    );
  ''');
  db.execute("INSERT INTO tags_fts(tags_fts) VALUES('rebuild');");
  db.execute('COMMIT;');
  // 词库构建完成后仅以只读模式查询；切回 DELETE 避免 Windows 下遗留 -wal/-shm 文件锁导致热替换 rename errno=5
  db.execute('PRAGMA journal_mode = DELETE;');
  db.execute('PRAGMA synchronous = NORMAL;');
  return inserted;
}

List<TagSuggestion> _searchDiskDbTask(
  ({
    String dbPath,
    String query,
    DanbooruTagCategory? category,
    int limit,
  })
  task,
) {
  final db = sqlite3.open(task.dbPath, mode: OpenMode.readOnly);
  try {
    db.execute('PRAGMA cache_size = -1024;');
    return _queryDatabase(
      db,
      task.query,
      category: task.category,
      limit: task.limit,
    );
  } finally {
    db.dispose();
  }
}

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

/// 从 SQLite 召回候选词条后走统一精确打分
@visibleForTesting
List<TagSuggestion> queryTagDatabaseForTest(
  Database db,
  String rawQ, {
  DanbooruTagCategory? category,
  int limit = 10,
}) => _queryDatabase(db, rawQ, category: category, limit: limit);

/// 供测试从 TSV 构建内存/临时 SQLite 词库
@visibleForTesting
int buildTagDatabaseFromTsvForTest(Database db, String raw) =>
    _buildSqliteDatabaseFromTsv(db, raw, fromInstalled: false);

/// 从 SQLite 召回候选词条后走统一精确打分
List<TagSuggestion> _queryDatabase(
  Database db,
  String rawQ, {
  DanbooruTagCategory? category,
  int limit = 10,
}) {
  if (limit <= 0) return const [];
  final normalizedQ = rawQ.trim().toLowerCase();
  if (normalizedQ.isEmpty) return const [];
  final qSpace = normalizedQ.replaceAll('_', ' ');
  final qUnder = normalizedQ.replaceAll(' ', '_');
  final candidateLimit = math.max(limit * 6, 60);
  final catFilter = category != null ? ' AND t.cat = ${category.code}' : '';

  final seenIds = <int>{};
  final candidates = <_DictEntry>[];

  void collectRows(ResultSet rows) {
    for (final row in rows) {
      final id = row['id'] as int;
      if (!seenIds.add(id)) continue;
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
        _DictEntry(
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

  // 1. 高优先级前缀召回 (使用 idx_tags_spaced 的 B-tree 范围扫描，亚毫秒级)
  final prefixQuery = buildTagPrefixQuery(
    qSpace,
    category: category,
    candidateLimit: candidateLimit,
  );
  collectRows(db.select(prefixQuery.sql, prefixQuery.args));

  // 2. FTS5 trigram 全文召回 (3+ 字符支持英文子串、中文多字与下划线/空格别名)
  var ftsSucceeded = false;
  if (normalizedQ.length >= 3) {
    final ftsQuery = buildTagFtsQuery(
      normalizedQ,
      qSpace,
      qUnder,
      category: category,
      candidateLimit: candidateLimit,
    );
    try {
      collectRows(db.select(ftsQuery.sql, ftsQuery.args));
      ftsSucceeded = true;
    } catch (_) {}
  }

  // 3. 多词乱序 / 中英混合召回：优先用 >=3 字符 token 走 tags_fts 预过滤，仅对短 token 追加 LIKE
  final queryTokens = qSpace
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  if (queryTokens.length >= 2 && candidates.length < limit) {
    var multiTokenHandled = false;
    final multiTokenFts = buildTagMultiTokenFtsQuery(
      queryTokens,
      category: category,
      candidateLimit: candidateLimit,
    );
    if (multiTokenFts != null) {
      try {
        collectRows(db.select(multiTokenFts.sql, multiTokenFts.args));
        multiTokenHandled = true;
      } catch (_) {}
    }
    if (!multiTokenHandled) {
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
      collectRows(
        db.select(
          'SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count '
          'FROM tags t WHERE ${whereParts.join(' AND ')}$catFilter '
          'ORDER BY t.count DESC LIMIT ?',
          args,
        ),
      );
    }
  }

  // 4. 1~2 字超短中文/别名或 FTS5 失败时，走受限扫描补齐
  if (candidates.length < limit && (normalizedQ.length < 3 || !ftsSucceeded)) {
    final escapedRaw = _escapeLike(normalizedQ);
    final escapedSpace = _escapeLike(qSpace);
    final escapedUnder = _escapeLike(qUnder);
    collectRows(
      db.select(
        "SELECT t.id, t.tag, t.tag_spaced, t.zh, t.zh_full, t.aliases, t.cat, t.count "
        "FROM tags t WHERE (t.zh_full LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\' OR t.aliases LIKE ? ESCAPE '\\' OR t.tag_spaced LIKE ? ESCAPE '\\')$catFilter "
        "ORDER BY t.count DESC LIMIT ?",
        [
          '%$escapedRaw%',
          '%$escapedRaw%',
          '%$escapedUnder%',
          '%$escapedSpace%',
          candidateLimit,
        ],
      ),
    );
  }

  return _scanEntries(candidates, normalizedQ, category: category, limit: limit);
}

String _escapeLike(String input) {
  return input
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');
}

// ==================== 打分与年代/专属词条辅助 ====================

class _ScoredMatch {
  final _DictEntry entry;
  final String? matchedAlias;
  final double score;

  const _ScoredMatch(this.entry, this.matchedAlias, this.score);
}

void _heapPushMin(List<_ScoredMatch> heap, _ScoredMatch item) {
  heap.add(item);
  var i = heap.length - 1;
  while (i > 0) {
    final parent = (i - 1) >> 1;
    if (heap[parent].score <= heap[i].score) break;
    final tmp = heap[parent];
    heap[parent] = heap[i];
    heap[i] = tmp;
    i = parent;
  }
}

void _heapReplaceMin(List<_ScoredMatch> heap, _ScoredMatch item) {
  heap[0] = item;
  var i = 0;
  final n = heap.length;
  while (true) {
    final left = (i << 1) + 1;
    final right = left + 1;
    var smallest = i;
    if (left < n && heap[left].score < heap[smallest].score) {
      smallest = left;
    }
    if (right < n && heap[right].score < heap[smallest].score) {
      smallest = right;
    }
    if (smallest == i) break;
    final tmp = heap[i];
    heap[i] = heap[smallest];
    heap[smallest] = tmp;
    i = smallest;
  }
}

double _scoreZhMatch(String zhLower, String rawQ) {
  if (zhLower.isEmpty || !zhLower.contains(rawQ)) return 0.0;
  if (zhLower == rawQ) return 1500.0;
  if (zhLower.startsWith(rawQ)) return 1000.0;
  for (final sep in const [',', '，', '、', ';', '；', '|']) {
    if (zhLower.contains('$sep$rawQ')) return 900.0;
  }
  return 420.0;
}

(String, double)? _matchAlias(
  List<String> aliases,
  String rawQ,
  String qUnderscore,
  String qSpace,
) {
  if (aliases.isEmpty) return null;
  String? bestAlias;
  var bestScore = 0.0;
  for (final a in aliases) {
    final aLower = a.toLowerCase();
    final aSpaced = aLower.contains('_') ? aLower.replaceAll('_', ' ') : aLower;
    double score = 0.0;
    if (aLower == rawQ || aLower == qUnderscore || aSpaced == qSpace) {
      score = 1200.0;
    } else if (aLower.startsWith(rawQ) ||
        aLower.startsWith(qUnderscore) ||
        aSpaced.startsWith(qSpace)) {
      score = 750.0;
    } else if (aLower.contains(rawQ) ||
        aLower.contains(qUnderscore) ||
        aSpaced.contains(qSpace)) {
      score = 340.0;
    }
    if (score > bestScore) {
      bestScore = score;
      bestAlias = a;
    }
  }
  return bestAlias == null ? null : (bestAlias, bestScore);
}

bool _matchesAllTokens(_DictEntry e, List<String> tokens) {
  for (final token in tokens) {
    if (e.tagSpaced.contains(token) ||
        e.tagLower.contains(token) ||
        e.zhLower.contains(token) ||
        _aliasContains(e.aliases, token)) {
      continue;
    }
    return false;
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
      _heapPushMin(heap, _ScoredMatch(e, hit.matchedAlias, totalScore));
    } else if (totalScore > heap[0].score) {
      _heapReplaceMin(heap, _ScoredMatch(e, hit.matchedAlias, totalScore));
    }
  }

  final results = <TagSuggestion>[
    ...specialMatches,
    ...specialDanbooruMerges,
    for (final m in heap)
      TagSuggestion(
        tag: m.entry.tagSpaced,
        category: m.entry.category,
        postCount: m.entry.count,
        translation: m.entry.zh,
        aliases: m.entry.aliases,
        matchedAlias: m.matchedAlias,
        score: m.score,
        customCategoryLabel: m.entry.specialLabel,
      ),
  ];

  final deduped = _dedupeSuggestions(results)
    ..sort((a, b) => b.score.compareTo(a.score));
  return deduped.take(limit).toList();
}

List<TagSuggestion> _yearTagMatches(
  String rawQ,
  int limit, {
  DanbooruTagCategory? category,
}) {
  if (category != null && category != DanbooruTagCategory.meta) {
    return const [];
  }
  final maxYear = DateTime.now().year;
  final qSpace = rawQ.replaceAll('_', ' ');

  final exactYear = parseNaiYearTag(qSpace);
  if (exactYear != null) {
    return [
      TagSuggestion(
        tag: 'year $exactYear',
        category: DanbooruTagCategory.meta,
        postCount: 0,
        translation: naiYearTagTranslation('year $exactYear'),
        score: 1500.0 + _kNaiSpecialBoost,
        customCategoryLabel: NaiSpecialTagGroup.year.pillLabel,
      ),
    ];
  }

  String? prefix;
  if (qSpace == 'year' || qSpace == 'year ') {
    prefix = '';
  } else if (qSpace.startsWith('year ')) {
    final rest = qSpace.substring(5).trim();
    if (RegExp(r'^\d{1,3}$').hasMatch(rest)) {
      prefix = rest;
    }
  } else if (RegExp(r'^(19|20)\d{0,2}$').hasMatch(qSpace)) {
    prefix = qSpace;
  } else if (rawQ == '年代' || rawQ == '年份') {
    prefix = '';
  }

  if (prefix == null) return const [];

  final matches = <TagSuggestion>[];
  for (var y = maxYear; y >= _kOldestYearTag && matches.length < limit; y--) {
    final ys = y.toString();
    if (prefix.isEmpty || ys.startsWith(prefix)) {
      matches.add(
        TagSuggestion(
          tag: 'year $y',
          category: DanbooruTagCategory.meta,
          postCount: 0,
          translation: naiYearTagTranslation('year $y'),
          score: 1000.0 + _kNaiSpecialBoost - (maxYear - y) * 0.01,
          customCategoryLabel: NaiSpecialTagGroup.year.pillLabel,
        ),
      );
    }
  }
  return matches;
}

List<TagSuggestion> _dedupeSuggestions(List<TagSuggestion> items) {
  final map = <String, TagSuggestion>{};
  for (final item in items) {
    final key = item.tag.toLowerCase();
    final existing = map[key];
    if (existing == null) {
      map[key] = item;
    } else if (item.customCategoryLabel != null &&
        existing.customCategoryLabel == null) {
      map[key] = TagSuggestion(
        tag: item.tag,
        category: item.category,
        postCount: math.max(item.postCount, existing.postCount),
        translation: item.translation ?? existing.translation,
        aliases: item.aliases.isNotEmpty ? item.aliases : existing.aliases,
        matchedAlias: item.matchedAlias ?? existing.matchedAlias,
        score: math.max(item.score, existing.score),
        customCategoryLabel: item.customCategoryLabel,
      );
    } else if (existing.customCategoryLabel != null &&
        item.customCategoryLabel == null) {
      map[key] = TagSuggestion(
        tag: existing.tag,
        category: existing.category,
        postCount: math.max(item.postCount, existing.postCount),
        translation: existing.translation ?? item.translation,
        aliases: existing.aliases.isNotEmpty ? existing.aliases : item.aliases,
        matchedAlias: existing.matchedAlias ?? item.matchedAlias,
        score: math.max(item.score, existing.score),
        customCategoryLabel: existing.customCategoryLabel,
      );
    } else if (item.score > existing.score) {
      map[key] = item;
    }
  }
  return map.values.toList();
}
