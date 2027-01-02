import 'dart:convert';
import 'dart:io' show Directory, File, FileSystemException, GZipCodec;

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/tag_dictionary/tag_dictionary_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

typedef _ParsedTsvRow = ({
  String tag,
  String tagSpaced,
  String? zh,
  String zhFull,
  String aliasesRaw,
  int categoryCode,
  int count,
});

int buildDiskDbFromTsvTask(
  ({String tmpPath, String rawTsv, bool fromInstalled}) task,
) {
  final tmpFile = File(task.tmpPath);
  if (tmpFile.existsSync()) tmpFile.deleteSync();
  final db = sqlite3.open(task.tmpPath);
  try {
    return buildSqliteDatabaseFromTsv(
      db,
      task.rawTsv,
      fromInstalled: task.fromInstalled,
    );
  } finally {
    db.close();
  }
}

int buildDiskDbFromGzipTask(
  ({String tmpPath, IsolateBytes gzipBytes, bool fromInstalled}) task,
) {
  final raw = utf8.decode(GZipCodec().decode(task.gzipBytes.materialize()));
  return buildDiskDbFromTsvTask((
    tmpPath: task.tmpPath,
    rawTsv: raw,
    fromInstalled: task.fromInstalled,
  ));
}

/// 供测试从 TSV 构建内存/临时 SQLite 词库
@visibleForTesting
int buildTagDatabaseFromTsvForTest(Database db, String raw) =>
    buildSqliteDatabaseFromTsv(db, raw, fromInstalled: false);

/// 流式逐行解析 TSV 并写入 SQLite (禁止 LineSplitter().convert 一次性分配 32 万行数组)
int buildSqliteDatabaseFromTsv(
  Database db,
  String raw, {
  required bool fromInstalled,
}) {
  _configureImportPragmas(db);
  _createSchema(db);
  db.execute('BEGIN IMMEDIATE;');
  final inserted = _importTsvRows(db, raw);
  _finalizeIndexesAndFts(db, fromInstalled: fromInstalled);
  return inserted;
}

void _configureImportPragmas(Database db) {
  db.execute('PRAGMA journal_mode = OFF;');
  db.execute('PRAGMA synchronous = OFF;');
  db.execute('PRAGMA cache_size = -8192;');
  db.execute('PRAGMA temp_store = MEMORY;');
}

void _createSchema(Database db) {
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
    CREATE TABLE tag_short_grams (
      gram TEXT NOT NULL,
      count INTEGER NOT NULL,
      tag_id INTEGER NOT NULL,
      PRIMARY KEY (gram, count DESC, tag_id)
    ) WITHOUT ROWID;
  ''');
}

_ParsedTsvRow? _parseTsvLine(String line) {
  final f = line.split('\t');
  if (f.length < 2) return null;
  final tag = f[0].trim();
  final count = int.tryParse(f[1]) ?? 0;
  if (tag.isEmpty || count < 10) return null;

  String? zh;
  var zhFull = '';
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
      : inferTagCategory(tag);
  final tagLower = tag.toLowerCase();
  final tagSpaced = tagLower.contains('_')
      ? tagLower.replaceAll('_', ' ')
      : tagLower;

  return (
    tag: tag,
    tagSpaced: tagSpaced,
    zh: zh,
    zhFull: zhFull,
    aliasesRaw: aliasesRaw,
    categoryCode: cat.code,
    count: count,
  );
}

int _importTsvRows(Database db, String raw) {
  final insertStmt = db.prepare(
    'INSERT OR REPLACE INTO tags (tag, tag_spaced, zh, zh_full, aliases, cat, count) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
  );
  final insertGramStmt = db.prepare(
    'INSERT OR IGNORE INTO tag_short_grams (gram, count, tag_id) '
    'VALUES (?, ?, ?)',
  );

  var inserted = 0;
  final shortGrams = <String>{};
  final len = raw.length;
  var lineStart = 0;

  try {
    while (lineStart < len) {
      var lineEnd = raw.indexOf('\n', lineStart);
      if (lineEnd < 0) lineEnd = len;
      var effectiveEnd = lineEnd;
      if (effectiveEnd > lineStart && raw.codeUnitAt(effectiveEnd - 1) == 13) {
        effectiveEnd--;
      }

      if (effectiveEnd > lineStart) {
        final parsed = _parseTsvLine(raw.substring(lineStart, effectiveEnd));
        if (parsed != null) {
          insertStmt.execute([
            parsed.tag,
            parsed.tagSpaced,
            parsed.zh ?? '',
            parsed.zhFull,
            parsed.aliasesRaw,
            parsed.categoryCode,
            parsed.count,
          ]);
          final tagId = db.lastInsertRowId;
          collectShortGrams(parsed.zhFull, parsed.aliasesRaw, shortGrams);
          for (final gram in shortGrams) {
            insertGramStmt.execute([gram, parsed.count, tagId]);
          }
          inserted++;
        }
      }
      lineStart = lineEnd + 1;
    }
  } finally {
    insertGramStmt.close();
    insertStmt.close();
  }
  return inserted;
}

void _finalizeIndexesAndFts(Database db, {required bool fromInstalled}) {
  db.execute('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [
    'from_installed',
    fromInstalled ? '1' : '0',
  ]);
  db.execute('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [
    'schema_version',
    '$kTagDictionarySchemaVersion',
  ]);
  db.execute('CREATE UNIQUE INDEX idx_tags_spaced ON tags(tag_spaced);');
  db.execute('CREATE INDEX idx_tags_tag_prefix ON tags(tag COLLATE NOCASE);');
  db.execute('CREATE INDEX idx_tags_count ON tags(count DESC);');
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
  db.execute('PRAGMA cache_size = -1024;');
}

void _tryDeleteSidecarFiles(String dbPath) {
  for (final suffix in const ['-wal', '-shm', '-journal']) {
    final sidecar = File('$dbPath$suffix');
    if (sidecar.existsSync()) {
      try {
        sidecar.deleteSync();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'TagDictionarySqliteImporter',
          operation: 'deleteSidecarFile',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }
}

/// Windows 下将临时 SQLite 替换到目标路径：等待在途检索释放句柄、清理残留 WAL/SHM、
/// 失败时短退避重试；若目标文件仍被外部进程/杀毒占用，则降级切至带时间戳的独立 DB 文件，
/// 避免直接失败回退旧词库。
Future<String> replaceTagDbFileSafely(
  String tmpPath,
  String dbPath, {
  List<Duration> retryDelays = const [
    Duration(milliseconds: 30),
    Duration(milliseconds: 80),
    Duration(milliseconds: 160),
    Duration(milliseconds: 300),
  ],
}) async {
  final tmpFile = File(tmpPath);
  final target = File(dbPath);

  for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
    _tryDeleteSidecarFiles(dbPath);
    if (target.existsSync()) {
      try {
        target.deleteSync();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'TagDictionarySqliteImporter',
          operation: 'replaceTagDbFileSafely.deleteTarget',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    try {
      tmpFile.renameSync(dbPath);
      _tryDeleteSidecarFiles(tmpPath);
      return dbPath;
    } on FileSystemException {
      if (attempt < retryDelays.length) {
        await Future<void>.delayed(retryDelays[attempt]);
        continue;
      }
    }
  }

  // 目标文件持续被外部占用 (典型为 Windows errno=5): 启用独立版本化 DB 文件，不丢失在线词库
  final dir = p.dirname(dbPath);
  final baseName = p.basenameWithoutExtension(dbPath);
  final ext = p.extension(dbPath);
  final fallbackPath = p.join(
    dir,
    '${baseName}_${DateTime.now().microsecondsSinceEpoch}$ext',
  );
  tmpFile.renameSync(fallbackPath);
  _tryDeleteSidecarFiles(tmpPath);
  return fallbackPath;
}

void pruneStaleTagDbFiles(String dirPath, {required String keepPath}) {
  try {
    final keepBase = p.basename(keepPath).toLowerCase();
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final lower = name.toLowerCase();
      if (lower == keepBase) continue;
      final isStaleTemp =
          lower.startsWith('danbooru_dict.db.') && lower.endsWith('.tmp');
      final isOldVersioned =
          lower.startsWith('danbooru_dict_') && lower.endsWith('.db');
      if (!isStaleTemp && !isOldVersioned) continue;
      try {
        entity.deleteSync();
        _tryDeleteSidecarFiles(entity.path);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'TagDictionarySqliteImporter',
          operation: 'pruneStaleTagDbFiles.deleteFile',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  } catch (error, stackTrace) {
    DiagnosticLogger.logError(
      scope: 'TagDictionarySqliteImporter',
      operation: 'pruneStaleTagDbFiles',
      error: error,
      stackTrace: stackTrace,
    );
  }
}
