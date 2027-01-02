import 'dart:collection';
import 'dart:developer' as developer;

/// Severity level for buffered entries recorded by [DiagnosticLogger].
enum DiagnosticLogLevel { info, error }

/// Immutable sanitized diagnostic log entry stored in [DiagnosticLogger]'s
/// in-memory ring buffer.
final class DiagnosticLogEntry {
  final DateTime timestamp;
  final DiagnosticLogLevel level;
  final String scope;
  final String operation;
  final String message;
  final String? stackTracePreview;

  const DiagnosticLogEntry({
    required this.timestamp,
    required this.level,
    required this.scope,
    required this.operation,
    required this.message,
    this.stackTracePreview,
  });

  String get formattedLine {
    final ts = timestamp.toIso8601String();
    final tag = level == DiagnosticLogLevel.error ? 'ERROR' : 'INFO';
    return '[$ts] [$tag] [$scope] $operation: $message';
  }

  String get redactedFormattedLine {
    final ts = timestamp.toIso8601String();
    final tag = level == DiagnosticLogLevel.error ? 'ERROR' : 'INFO';
    final safeScope = DiagnosticLogger.sanitize(scope);
    final safeOp = DiagnosticLogger.sanitize(operation);
    final safeMsg = DiagnosticLogger.sanitize(message);
    return '[$ts] [$tag] [$safeScope] $safeOp: $safeMsg';
  }

  Map<String, Object?> toJson() => {
    'timestamp': timestamp.toIso8601String(),
    'level': level.name,
    'scope': scope,
    'operation': operation,
    'message': message,
    if (stackTracePreview != null) 'stackTracePreview': stackTracePreview,
  };
}

/// Optional error sink callback invoked by [DiagnosticLogger.logError] when
/// bound (for example, wired to Flutter's `debugPrint` in `lib/main.dart`).
typedef DiagnosticLogSink =
    void Function(
      String message, {
      required String scope,
      required String operation,
      required String sanitizedError,
      StackTrace? stackTrace,
    });

/// Optional informational sink callback invoked by [DiagnosticLogger.logInfo]
/// when bound (for example, wired to Flutter's `debugPrint` in `lib/main.dart`).
///
/// Kept separate from [DiagnosticLogSink] so telemetry or error sinks never
/// receive informational notices disguised as errors.
typedef DiagnosticInfoLogSink =
    void Function(
      String message, {
      required String scope,
      required String operation,
      required String sanitizedMessage,
    });

/// Pure-Dart diagnostic reporter shared by `lib/core/harness/`, data services,
/// repositories, and UI view models.
///
/// Defaults to `dart:developer` [developer.log] so background isolates and
/// pure-Dart code paths work without depending on Flutter libraries.
abstract final class DiagnosticLogger {
  static const int _maxSanitizedLength = 512;
  static const int maxBufferedEntries = 250;
  static const int _maxStackTraceLines = 8;

  static DiagnosticLogSink? _sink;
  static DiagnosticInfoLogSink? _infoSink;

  static final ListQueue<DiagnosticLogEntry> _buffer =
      ListQueue<DiagnosticLogEntry>(maxBufferedEntries);
  static final List<void Function()> _listeners = <void Function()>[];

  // 必须在日志入队前处理，包括异常中的嵌入路径和 file: URI。
  // 用户目录可能含空格或单引号（如 O'Connor），按下一层目录分隔符或外围界定符取完整用户名。
  static final RegExp _homeDirectoryPattern = RegExp(
    r'''(?:[A-Za-z]:)?(?:/|\\{1,2})(?:Users|home)(?:/|\\{1,2})(?:[^/\\\r\n"'\)\]\},;]|'(?![,\s;)\]}\r\n]|$))+''',
    caseSensitive: false,
  );

  static final RegExp _urlUserInfoPattern = RegExp(
    r'([A-Za-z][A-Za-z0-9+.-]*://)([^/\s@]+@)',
  );

  static final RegExp _queryKeyPattern = RegExp(
    r'([?&]key=)([^&\s#]+)',
    caseSensitive: false,
  );

  static final RegExp _bearerPattern = RegExp(
    r'\bBearer\s+[A-Za-z0-9._~+/=-]{6,}',
    caseSensitive: false,
  );

  static final RegExp _jsonSensitiveFieldPattern = RegExp(
    r'("(?:(?:[a-z0-9]+[_-])*(?:api[_-]?key|access[_-]?token|refresh[_-]?token|sync[_-]?token|auth[_-]?token|token|secret|password|passphrase)|proxy-authorization|authorization|x-goog-api-key|x-api-key|x-auth-token|set-cookie|cookie)"\s*:\s*")([^"]*)(")',
    caseSensitive: false,
  );

  // Cookie / Set-Cookie 头常含多组以分号或逗号分隔的字段，双引号也可能属于值，整行脱敏且不跨行。
  static final RegExp _cookieHeaderPattern = RegExp(
    r'(\b(?:set-cookie|cookie)[ \t]*[:=][ \t]*)[^\r\n]+',
    caseSensitive: false,
  );

  static final RegExp _authHeaderPattern = RegExp(
    r'(\b(?:proxy-authorization|authorization|x-goog-api-key|x-api-key|api-key|x-auth-token)\s*[:=]\s*)(?:(?:\[REDACTED\]|[^\r\n,;}\]])+)',
    caseSensitive: false,
  );

  static final RegExp _kvSensitivePattern = RegExp(
    r'(\b(?:(?:[a-z0-9]+[_-])*(?:api[_-]?key|access[_-]?token|refresh[_-]?token|sync[_-]?token|auth[_-]?token|token|secret|password|passphrase)|x-goog-api-key|proxy-authorization|x-auth-token)\s*[=:]\s*)(?:(?:\[REDACTED\]|[^\s&;,}\]])+)',
    caseSensitive: false,
  );

  static final RegExp _knownTokenPrefixPattern = RegExp(
    r'\b(?:pst-[A-Za-z0-9_-]{8,}|sk-(?:ant-|proj-)?[A-Za-z0-9_-]{12,}|AIza[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9_]{16,}|st_mcp_[A-Za-z0-9_-]{16,})',
  );

  /// Binds (or clears when `null`) a custom error log sink such as `debugPrint`.
  static void setSink(DiagnosticLogSink? sink) {
    _sink = sink;
  }

  /// Binds (or clears when `null`) a custom informational log sink such as
  /// `debugPrint`.
  static void setInfoSink(DiagnosticInfoLogSink? sink) {
    _infoSink = sink;
  }

  /// Returns an unmodifiable snapshot of buffered sanitized log entries,
  /// ordered from oldest to newest.
  static List<DiagnosticLogEntry> get entries =>
      List<DiagnosticLogEntry>.unmodifiable(_buffer);

  /// Clears all entries from the in-memory ring buffer and notifies listeners.
  static void clearEntries() {
    if (_buffer.isEmpty) return;
    _buffer.clear();
    _notifyListeners();
  }

  /// Registers a pure-Dart listener invoked whenever the ring buffer changes.
  static void addListener(void Function() listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  /// Removes a previously registered ring buffer listener.
  static void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  static void _recordEntry(DiagnosticLogEntry entry) {
    if (_buffer.length >= maxBufferedEntries) {
      _buffer.removeFirst();
    }
    _buffer.addLast(entry);
    _notifyListeners();
  }

  static void _notifyListeners() {
    if (_listeners.isEmpty) return;
    final snapshot = List<void Function()>.of(_listeners);
    for (final listener in snapshot) {
      try {
        listener();
      } catch (listenerError, listenerStack) {
        developer.log(
          '[DiagnosticLogger] listener failed: ${sanitize('$listenerError')}',
          name: 'DiagnosticLogger',
          error: sanitize('$listenerError'),
          stackTrace: listenerStack,
          level: 900,
        );
      }
    }
  }

  static String? _sanitizeStackTracePreview(StackTrace? stackTrace) {
    if (stackTrace == null) return null;
    final lines = stackTrace
        .toString()
        .split('\n')
        .map((line) => line.trimRight())
        .where((line) => line.isNotEmpty)
        .take(_maxStackTraceLines)
        .toList(growable: false);
    if (lines.isEmpty) return null;
    return sanitize(lines.join('\n'));
  }

  /// Sanitizes sensitive credentials (API keys, tokens, authorization headers)
  /// and truncates oversized payloads before emitting diagnostic output.
  static String sanitize(String input) {
    var sanitized = input
        .replaceAll(_homeDirectoryPattern, '~')
        .replaceAllMapped(
          _urlUserInfoPattern,
          (m) => '${m.group(1)}[REDACTED]@',
        )
        .replaceAllMapped(_queryKeyPattern, (m) => '${m.group(1)}[REDACTED]')
        .replaceAllMapped(
          _jsonSensitiveFieldPattern,
          (m) => '${m.group(1)}[REDACTED]${m.group(3)}',
        )
        .replaceAllMapped(
          _cookieHeaderPattern,
          (m) => '${m.group(1)}[REDACTED]',
        )
        .replaceAllMapped(_authHeaderPattern, (m) => '${m.group(1)}[REDACTED]')
        .replaceAll(_bearerPattern, 'Bearer [REDACTED]')
        .replaceAllMapped(_kvSensitivePattern, (m) => '${m.group(1)}[REDACTED]')
        .replaceAll(_knownTokenPrefixPattern, '[REDACTED]');

    if (sanitized.length > _maxSanitizedLength) {
      sanitized =
          '${sanitized.substring(0, _maxSanitizedLength)}...[truncated]';
    }
    return sanitized;
  }

  /// Sanitizes an error object for safe logging or UI display, suppressing raw
  /// source excerpts attached to [FormatException].
  static String sanitizeError(Object error) {
    // JSON 解码失败时 FormatException.toString() 会附带原文片段，
    // 其中可能包含任意名称的 MCP 自定义请求头和环境变量。
    return switch (error) {
      FormatException(:final source, :final offset) when source != null =>
        offset == null ? 'FormatException' : 'FormatException (offset $offset)',
      _ => sanitize('$error'),
    };
  }

  /// Logs an informational diagnostic notice with structured scope, operation,
  /// and sanitized detail message while never throwing back to callers.
  static void logInfo({
    required String scope,
    required String operation,
    required String message,
  }) {
    final safeDetail = sanitize(message);
    _recordEntry(
      DiagnosticLogEntry(
        timestamp: DateTime.now().toUtc(),
        level: DiagnosticLogLevel.info,
        scope: sanitize(scope),
        operation: sanitize(operation),
        message: safeDetail,
      ),
    );
    final formatted = '[$scope] $operation: $safeDetail';
    final infoSink = _infoSink;
    if (infoSink != null) {
      try {
        infoSink(
          formatted,
          scope: scope,
          operation: operation,
          sanitizedMessage: safeDetail,
        );
        return;
      } catch (sinkError, sinkStack) {
        developer.log(
          '[$scope] diagnostic info sink failed for $operation: ${sanitize('$sinkError')}',
          name: 'DiagnosticLogger',
          error: sanitize('$sinkError'),
          stackTrace: sinkStack,
          level: 900,
        );
      }
    }
    developer.log(formatted, name: scope, level: 800);
  }

  /// Logs a caught error with structured scope, operation, sanitized error text,
  /// and optional stack trace while never throwing back to callers.
  static void logError({
    required String scope,
    required String operation,
    required Object error,
    StackTrace? stackTrace,
  }) {
    final safeError = sanitizeError(error);
    final safeStackPreview = _sanitizeStackTracePreview(stackTrace);
    _recordEntry(
      DiagnosticLogEntry(
        timestamp: DateTime.now().toUtc(),
        level: DiagnosticLogLevel.error,
        scope: sanitize(scope),
        operation: sanitize(operation),
        message: safeError,
        stackTracePreview: safeStackPreview,
      ),
    );
    final message = '[$scope] $operation failed: $safeError';
    final sink = _sink;
    if (sink != null) {
      try {
        sink(
          message,
          scope: scope,
          operation: operation,
          sanitizedError: safeError,
          stackTrace: stackTrace,
        );
        return;
      } catch (sinkError, sinkStack) {
        developer.log(
          '[$scope] diagnostic sink failed for $operation: ${sanitize('$sinkError')}',
          name: 'DiagnosticLogger',
          error: sanitize('$sinkError'),
          stackTrace: sinkStack,
          level: 900,
        );
      }
    }
    developer.log(
      message,
      name: scope,
      error: safeError,
      stackTrace: stackTrace,
      level: 900,
    );
  }
}
