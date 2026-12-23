import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Decoded Int8 vector row stored in `entry_vectors`.
class StoredInt8Vector {
  final String contentHash;
  final int dim;
  final double scale;
  final Int8List data;

  const StoredInt8Vector({
    required this.contentHash,
    required this.dim,
    required this.scale,
    required this.data,
  });
}

/// Shared SQLite storage operations for prompt library `entry_vectors`.
///
/// Used by both [PromptLibraryVectorService] (in-memory / fallback mode) and
/// the resident background vector worker isolate so schema DDL, pragmas,
/// `Int8List` BLOB decoding, summaries, and cloud sync export/import never drift.
class PromptLibraryVectorSqliteStore {
  const PromptLibraryVectorSqliteStore._();

  static const String _schemaDdl = '''
    CREATE TABLE IF NOT EXISTS entry_vectors (
      entry_id TEXT NOT NULL,
      model_key TEXT NOT NULL,
      content_hash TEXT NOT NULL,
      dim INTEGER NOT NULL,
      scale REAL NOT NULL,
      vec_int8 BLOB NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (entry_id, model_key)
    );
    CREATE INDEX IF NOT EXISTS idx_entry_vectors_model
      ON entry_vectors(model_key);
  ''';

  /// Opens a disk-backed SQLite database at [dbPath], applies WAL pragmas, and
  /// ensures the `entry_vectors` schema exists.
  static Database openDiskDatabase(
    String dbPath, {
    String logScope = 'PromptLibraryVectorSqliteStore',
    bool ensureDirectorySync = true,
  }) {
    if (ensureDirectorySync) {
      final dir = Directory(p.dirname(dbPath));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
    }
    final db = sqlite3.open(dbPath);
    try {
      db.execute('PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;');
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: logScope,
        operation: 'configure vector db pragmas',
        error: e,
        stackTrace: st,
      );
    }
    ensureSchema(db);
    return db;
  }

  /// Opens an in-memory SQLite database and ensures the `entry_vectors` schema.
  static Database openInMemoryDatabase() {
    final db = sqlite3.openInMemory();
    ensureSchema(db);
    return db;
  }

  /// Ensures `entry_vectors` table and `idx_entry_vectors_model` index exist.
  static void ensureSchema(Database db) {
    db.execute(_schemaDdl);
  }

  /// Loads and decodes all valid Int8 vectors for [modelKey].
  static Map<String, StoredInt8Vector> loadModelVectors(
    Database db,
    String modelKey,
  ) {
    final rows = db.select(
      'SELECT entry_id, content_hash, dim, scale, vec_int8 '
      'FROM entry_vectors WHERE model_key = ?',
      [modelKey],
    );
    final map = <String, StoredInt8Vector>{};
    for (final row in rows) {
      final id = row['entry_id'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final blob = row['vec_int8'];
      if (id == null || hash == null || dim <= 0 || blob is! Uint8List) {
        continue;
      }
      if (blob.length != dim) continue;
      // 零装箱直接按字节位模式转为独立 Int8List
      final int8 = Int8List.fromList(Int8List.sublistView(blob));
      map[id] = StoredInt8Vector(
        contentHash: hash,
        dim: dim,
        scale: scale,
        data: int8,
      );
    }
    return map;
  }

  /// Computes per-model count, latest `updated_at`, and deterministic SHA-256
  /// summary digest without reading `vec_int8` BLOBs.
  static Map<String, VectorModelSummary> listModelVectorSummaries(Database db) {
    final rows = db.select(
      'SELECT entry_id, model_key, content_hash, dim, scale, length(vec_int8) AS vec_len, updated_at '
      'FROM entry_vectors ORDER BY model_key ASC, entry_id ASC',
    );
    final partsByModel = <String, List<String>>{};
    final countByModel = <String, int>{};
    final latestByModel = <String, int>{};

    for (final row in rows) {
      final entryId = row['entry_id'] as String?;
      final modelKey = row['model_key'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final vecLen = (row['vec_len'] as num?)?.toInt() ?? 0;
      final updatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      if (entryId == null ||
          modelKey == null ||
          hash == null ||
          dim <= 0 ||
          vecLen != dim) {
        continue;
      }
      countByModel[modelKey] = (countByModel[modelKey] ?? 0) + 1;
      final prevLatest = latestByModel[modelKey] ?? 0;
      if (updatedAt > prevLatest) latestByModel[modelKey] = updatedAt;
      partsByModel
          .putIfAbsent(modelKey, () => <String>[])
          .add('$entryId|$hash|$dim|$scale|$updatedAt');
    }

    final result = <String, VectorModelSummary>{};
    for (final entry in partsByModel.entries) {
      final mk = entry.key;
      final digest = sha256
          .convert(utf8.encode(entry.value.join('\n')))
          .toString();
      result[mk] = (
        modelKey: mk,
        count: countByModel[mk] ?? 0,
        latestUpdatedAtMs: latestByModel[mk] ?? 0,
        summaryDigest: digest,
      );
    }
    return result;
  }

  /// Exports serialized vector records for a single [modelKey].
  static List<Map<String, dynamic>> exportModelVectors(
    Database db,
    String modelKey,
  ) {
    final rows = db.select(
      'SELECT entry_id, content_hash, dim, scale, vec_int8, updated_at '
      'FROM entry_vectors WHERE model_key = ? ORDER BY entry_id ASC',
      [modelKey],
    );
    final records = <Map<String, dynamic>>[];
    for (final row in rows) {
      final entryId = row['entry_id'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final blob = row['vec_int8'];
      final updatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      if (entryId == null ||
          hash == null ||
          dim <= 0 ||
          blob is! Uint8List ||
          blob.length != dim) {
        continue;
      }
      records.add({
        'entryId': entryId,
        'contentHash': hash,
        'dim': dim,
        'scale': scale,
        'vecB64': base64Encode(blob),
        'updatedAt': updatedAt,
      });
    }
    return records;
  }

  /// Exports serialized vector records grouped by `model_key`.
  static Map<String, List<Map<String, dynamic>>> exportAllModelVectors(
    Database db,
  ) {
    final rows = db.select(
      'SELECT entry_id, model_key, content_hash, dim, scale, vec_int8, updated_at '
      'FROM entry_vectors ORDER BY model_key ASC, entry_id ASC',
    );
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final entryId = row['entry_id'] as String?;
      final modelKey = row['model_key'] as String?;
      final hash = row['content_hash'] as String?;
      final dim = (row['dim'] as num?)?.toInt() ?? 0;
      final scale = (row['scale'] as num?)?.toDouble() ?? 0.0;
      final blob = row['vec_int8'];
      final updatedAt = (row['updated_at'] as num?)?.toInt() ?? 0;
      if (entryId == null ||
          modelKey == null ||
          hash == null ||
          dim <= 0 ||
          blob is! Uint8List ||
          blob.length != dim) {
        continue;
      }
      grouped.putIfAbsent(modelKey, () => <Map<String, dynamic>>[]).add({
        'entryId': entryId,
        'contentHash': hash,
        'dim': dim,
        'scale': scale,
        'vecB64': base64Encode(blob),
        'updatedAt': updatedAt,
      });
    }
    return grouped;
  }

  /// Transactionally imports serialized vector [records] for [modelKey].
  static int importModelVectors(
    Database db,
    String modelKey,
    List<Map<String, dynamic>> records, {
    required bool replaceModel,
  }) {
    final existingMap = <String, ({String hash, int updatedAt})>{};
    if (!replaceModel) {
      final rows = db.select(
        'SELECT entry_id, content_hash, updated_at FROM entry_vectors WHERE model_key = ?',
        [modelKey],
      );
      for (final row in rows) {
        final entryId = row['entry_id'] as String?;
        final h = row['content_hash'] as String?;
        final ts = (row['updated_at'] as num?)?.toInt() ?? 0;
        if (entryId != null && h != null) {
          existingMap[entryId] = (hash: h, updatedAt: ts);
        }
      }
    }

    var imported = 0;
    db.execute('BEGIN IMMEDIATE');
    try {
      if (replaceModel) {
        db.execute('DELETE FROM entry_vectors WHERE model_key = ?', [modelKey]);
      }
      final stmt = db.prepare(
        'INSERT OR REPLACE INTO entry_vectors '
        '(entry_id, model_key, content_hash, dim, scale, vec_int8, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
      );
      try {
        for (final rec in records) {
          final entryId = (rec['entryId'] as String?)?.trim() ?? '';
          final hash = (rec['contentHash'] as String?)?.trim() ?? '';
          final dim = (rec['dim'] as num?)?.toInt() ?? 0;
          final scale = (rec['scale'] as num?)?.toDouble() ?? 0.0;
          final vecB64 = rec['vecB64'] as String? ?? '';
          final updatedAt = (rec['updatedAt'] as num?)?.toInt() ?? 0;
          if (entryId.isEmpty || hash.isEmpty || dim <= 0 || vecB64.isEmpty) {
            continue;
          }
          final prev = existingMap[entryId];
          if (!replaceModel &&
              prev != null &&
              (prev.hash == hash || prev.updatedAt >= updatedAt)) {
            continue;
          }
          final bytes = Uint8List.fromList(base64Decode(vecB64));
          if (bytes.length != dim) continue;
          stmt.execute([entryId, modelKey, hash, dim, scale, bytes, updatedAt]);
          imported++;
        }
      } finally {
        stmt.dispose();
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
    return imported;
  }
}
