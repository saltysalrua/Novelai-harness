import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_storage_directory_service.dart';
import 'package:novelai_harness/data/services/session_log_store.dart';
import 'package:path_provider/path_provider.dart';

/// Resolves redacted storage directories, secret-store health status, and
/// formats redacted plain-text / JSON diagnostic bundles without ever reading
/// credential values from `SecretStore`.
class AppDiagnosticsService {
  AppDiagnosticsService({
    Future<Directory> Function()? documentsDirectoryProvider,
    Future<Directory> Function()? supportDirectoryProvider,
    Future<String> Function(String configured)? imageOutputResolver,
    Future<String> Function()? sessionLogsResolver,
    String? Function()? secretStoreWarningProvider,
  }) : _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
       _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _imageOutputResolver =
           imageOutputResolver ?? ImageStorageDirectoryService().resolve,
       _sessionLogsResolver =
           sessionLogsResolver ?? SessionLogStore.resolveBaseDir,
       _secretStoreWarningProvider =
           secretStoreWarningProvider ??
           (() => ConfigService.instance.secretStoreWarning?.toString());

  static final AppDiagnosticsService instance = AppDiagnosticsService();

  final Future<Directory> Function() _documentsDirectoryProvider;
  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<String> Function(String configured) _imageOutputResolver;
  final Future<String> Function() _sessionLogsResolver;
  final String? Function() _secretStoreWarningProvider;

  static final RegExp _unixHomePrefixPattern = RegExp(
    r'^/(?:Users|home)/[^/]+(?=/|$)',
  );
  static final RegExp _windowsHomePrefixPattern = RegExp(
    r'^[A-Za-z]:\\Users\\[^\\]+(?=\\|$)',
    caseSensitive: false,
  );
  static final RegExp _embeddedUnixHomePattern = RegExp(
    r'/(?:Users|home)/[^/\s:,;"\x27]+',
  );
  static final RegExp _embeddedWindowsHomePattern = RegExp(
    r'[A-Za-z]:\\Users\\[^\\\s:,;"\x27]+',
    caseSensitive: false,
  );

  /// Redacts OS user home directory prefixes to `~` so exported bundles and
  /// clipboard summaries do not leak local OS usernames.
  static String redactPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return trimmed;
    var redacted = trimmed
        .replaceFirst(_unixHomePrefixPattern, '~')
        .replaceFirst(_windowsHomePrefixPattern, '~');
    redacted = redacted
        .replaceAll(_embeddedUnixHomePattern, '~')
        .replaceAll(_embeddedWindowsHomePattern, '~');
    return DiagnosticLogger.sanitize(redacted);
  }

  /// Redacts embedded OS home directory prefixes and secrets from free-form text.
  static String redactText(String input) {
    if (input.isEmpty) return input;
    final redacted = input
        .replaceAll(_embeddedUnixHomePattern, '~')
        .replaceAll(_embeddedWindowsHomePattern, '~');
    return DiagnosticLogger.sanitize(redacted);
  }

  /// Captures a redacted storage & secret-store health snapshot.
  Future<AppDiagnosticsSnapshot> captureSnapshot({
    String configuredImageDir = '',
  }) async {
    final results = await Future.wait<DiagnosticDirectoryEntry>([
      _resolveDirectoryEntry('documents', () async {
        final dir = await _documentsDirectoryProvider();
        return dir.path;
      }),
      _resolveDirectoryEntry('support', () async {
        final dir = await _supportDirectoryProvider();
        return dir.path;
      }),
      _resolveDirectoryEntry(
        'imageOutput',
        () => _imageOutputResolver(configuredImageDir),
      ),
      _resolveDirectoryEntry('sessionLogs', _sessionLogsResolver),
    ]);

    final rawWarning = _secretStoreWarningProvider();
    final safeWarning = rawWarning != null && rawWarning.trim().isNotEmpty
        ? redactText(rawWarning)
        : null;

    return AppDiagnosticsSnapshot(
      capturedAt: DateTime.now().toUtc(),
      directories: results,
      secretStoreWarning: safeWarning,
    );
  }

  Future<DiagnosticDirectoryEntry> _resolveDirectoryEntry(
    String key,
    Future<String> Function() resolver,
  ) async {
    try {
      final path = await resolver();
      final redacted = redactPath(path);
      return DiagnosticDirectoryEntry(
        key: key,
        path: redacted,
        available: redacted.isNotEmpty,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'AppDiagnosticsService',
        operation: 'resolve_$key',
        error: error,
        stackTrace: stackTrace,
      );
      return DiagnosticDirectoryEntry(key: key, path: '', available: false);
    }
  }

  /// Formats a redacted plain-text diagnostics bundle suitable for clipboard
  /// copy or `.txt` file export.
  String formatPlainText({
    required Map<String, String> runtimeMetadata,
    required AppDiagnosticsSnapshot? snapshot,
    required List<DiagnosticLogEntry> logs,
  }) {
    final buf = StringBuffer();
    buf.writeln('=== Runtime ===');
    for (final entry in runtimeMetadata.entries) {
      buf.writeln('${entry.key}: ${redactText(entry.value)}');
    }

    if (snapshot != null) {
      buf.writeln('');
      buf.writeln('=== Storage Directories (Redacted) ===');
      for (final dir in snapshot.directories) {
        final value = dir.available ? dir.path : '(unavailable)';
        buf.writeln('${dir.key}: $value');
      }
      buf.writeln('');
      buf.writeln('=== Secret Store Health ===');
      if (snapshot.isSecretStoreHealthy) {
        buf.writeln('Status: Healthy');
      } else {
        buf.writeln('Status: Warning (${snapshot.secretStoreWarning})');
      }
    }

    buf.writeln('');
    buf.writeln('=== Recent Sanitized Logs (${logs.length}) ===');
    if (logs.isEmpty) {
      buf.writeln('(none)');
    } else {
      for (final entry in logs) {
        buf.writeln(redactText(entry.formattedLine));
        if (entry.stackTracePreview case final stack?) {
          for (final line in stack.split('\n')) {
            buf.writeln('  ${redactText(line)}');
          }
        }
      }
    }
    return buf.toString().trimRight();
  }

  /// Formats a redacted JSON diagnostics bundle suitable for `.json` export.
  String formatJson({
    required Map<String, String> runtimeMetadata,
    required AppDiagnosticsSnapshot? snapshot,
    required List<DiagnosticLogEntry> logs,
  }) {
    final payload = <String, Object?>{
      'capturedAt': (snapshot?.capturedAt ?? DateTime.now().toUtc())
          .toIso8601String(),
      'runtime': {
        for (final entry in runtimeMetadata.entries)
          entry.key: redactText(entry.value),
      },
      'storage': snapshot == null
          ? null
          : {
              'directories': [
                for (final dir in snapshot.directories) dir.toJson(),
              ],
              'secretStore': {
                'healthy': snapshot.isSecretStoreHealthy,
                if (snapshot.secretStoreWarning != null)
                  'warning': snapshot.secretStoreWarning,
              },
            },
      'logs': [
        for (final entry in logs)
          {
            'timestamp': entry.timestamp.toIso8601String(),
            'level': entry.level.name,
            'scope': entry.scope,
            'operation': entry.operation,
            'message': redactText(entry.message),
            if (entry.stackTracePreview != null)
              'stackTracePreview': redactText(entry.stackTracePreview!),
          },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }
}
