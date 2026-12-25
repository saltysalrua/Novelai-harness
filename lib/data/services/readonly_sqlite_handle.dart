import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:sqlite3/sqlite3.dart';

/// Shared read-only SQLite connection and prepared-statement cache manager for
/// background workers.
///
/// Opens databases with [OpenMode.readOnly], applies `PRAGMA cache_size`,
/// caches prepared statements by SQL key, and safely disposes statements before
/// closing the database handle (important for releasing Windows file locks
/// prior to hot-swapping dictionary files).
class ReadonlySqliteHandle {
  ReadonlySqliteHandle({required this.logScope, this.cacheSizeKiB = 1024});

  final String logScope;
  final int cacheSizeKiB;

  Database? _db;
  String? _openedPath;
  final Map<String, PreparedStatement> _stmtCache =
      <String, PreparedStatement>{};

  Database? get database => _db;
  String? get openedPath => _openedPath;
  bool get isOpen => _db != null;
  Map<String, PreparedStatement> get statementCache => _stmtCache;

  /// Ensures [dbPath] is open in read-only mode, closing any previously opened
  /// database at a different path.
  Database ensureOpen(String dbPath) {
    if (_db != null && _openedPath == dbPath) {
      return _db!;
    }
    close();
    final opened = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    try {
      opened.execute('PRAGMA cache_size = -$cacheSizeKiB;');
      _db = opened;
      _openedPath = dbPath;
      return opened;
    } catch (_) {
      try {
        opened.dispose();
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: logScope,
          operation: 'dispose failed read-only database',
          error: e,
          stackTrace: st,
        );
      }
      rethrow;
    }
  }

  /// Prepares (or returns cached) [PreparedStatement] for [sql] on the
  /// currently open database.
  PreparedStatement prepare(String sql) {
    final activeDb = _db;
    if (activeDb == null) {
      throw StateError('$logScope database is not open');
    }
    return _stmtCache.putIfAbsent(sql, () => activeDb.prepare(sql));
  }

  /// Safely disposes all cached prepared statements and closes the database
  /// handle.
  void close() {
    for (final stmt in _stmtCache.values) {
      try {
        stmt.dispose();
      } catch (e, st) {
        DiagnosticLogger.logError(
          scope: logScope,
          operation: 'dispose cached statement',
          error: e,
          stackTrace: st,
        );
      }
    }
    _stmtCache.clear();
    try {
      _db?.dispose();
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: logScope,
        operation: 'dispose read-only database',
        error: e,
        stackTrace: st,
      );
    }
    _db = null;
    _openedPath = null;
  }
}
