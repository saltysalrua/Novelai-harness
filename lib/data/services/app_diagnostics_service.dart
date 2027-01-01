import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_diagnostics_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/image_storage_directory_service.dart';
import 'package:novelai_harness/data/services/session_log_store.dart';
import 'package:novelai_harness/data/services/workspace/android_proot_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_path_guard.dart';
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
    Future<String> Function(String configured)? codingWorkspaceResolver,
    Future<String?> Function(AndroidLinuxDistro distro)?
    androidProotRootfsResolver,
    bool? isAndroidProotSupported,
    String? Function()? secretStoreWarningProvider,
  }) : _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
       _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _imageOutputResolver =
           imageOutputResolver ?? ImageStorageDirectoryService().resolve,
       _sessionLogsResolver =
           sessionLogsResolver ?? SessionLogStore.resolveBaseDir,
       _codingWorkspaceResolver =
           codingWorkspaceResolver ??
           ((configured) => WorkspacePathGuard.resolveWorkspaceRoot(
             configuredDirectory: configured,
             createIfMissing: false,
           )),
       _androidProotRootfsResolver =
           androidProotRootfsResolver ??
           ((distro) async {
             final status = await AndroidProotService.instance.getStatus(
               distro,
             );
             return status.rootfsDir;
           }),
       _isAndroidProotSupported =
           isAndroidProotSupported ??
           AndroidProotService.instance.isSupportedPlatform,
       _secretStoreWarningProvider =
           secretStoreWarningProvider ??
           (() => ConfigService.instance.secretStoreWarning?.toString());

  static final AppDiagnosticsService instance = AppDiagnosticsService();

  final Future<Directory> Function() _documentsDirectoryProvider;
  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<String> Function(String configured) _imageOutputResolver;
  final Future<String> Function() _sessionLogsResolver;
  final Future<String> Function(String configured) _codingWorkspaceResolver;
  final Future<String?> Function(AndroidLinuxDistro distro)
  _androidProotRootfsResolver;
  final bool _isAndroidProotSupported;
  final String? Function() _secretStoreWarningProvider;

  static String redactPath(String rawPath) =>
      DiagnosticLogger.sanitize(rawPath.trim());

  static String redactText(String input) => DiagnosticLogger.sanitize(input);

  /// Formats a single log entry from individually redacted fields so long
  /// messages are not re-truncated by a second 512-char sanitize pass.
  static String formatRedactedLogLine(DiagnosticLogEntry entry) =>
      entry.redactedFormattedLine;

  /// Captures a redacted storage & secret-store health snapshot.
  Future<AppDiagnosticsSnapshot> captureSnapshot({
    String configuredImageDir = '',
    String configuredWorkspaceDir = '',
    AndroidLinuxDistro androidLinuxDistro = AndroidLinuxDistro.ubuntu,
    DiagnosticProxySummary? proxySummary,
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
      _resolveDirectoryEntry(
        'codingWorkspace',
        () => _codingWorkspaceResolver(configuredWorkspaceDir),
      ),
      if (_isAndroidProotSupported)
        _resolveDirectoryEntry('androidProotRootfs', () async {
          final rootfsDir = await _androidProotRootfsResolver(
            androidLinuxDistro,
          );
          return rootfsDir ?? '';
        }),
    ]);

    final rawWarning = _secretStoreWarningProvider();
    final safeWarning = rawWarning != null && rawWarning.trim().isNotEmpty
        ? redactText(rawWarning)
        : null;
    final safeProxySummary = proxySummary == null
        ? null
        : DiagnosticProxySummary(
            mode: redactText(proxySummary.mode),
            displayAddress:
                proxySummary.displayAddress != null &&
                    proxySummary.displayAddress!.trim().isNotEmpty
                ? redactText(proxySummary.displayAddress!.trim())
                : null,
            hasOnlySocksProxy: proxySummary.hasOnlySocksProxy,
          );

    return AppDiagnosticsSnapshot(
      capturedAt: DateTime.now().toUtc(),
      directories: results,
      secretStoreWarning: safeWarning,
      proxySummary: safeProxySummary,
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
        final value = dir.available ? redactPath(dir.path) : '(unavailable)';
        buf.writeln('${dir.key}: $value');
      }
      buf.writeln('');
      buf.writeln('=== Secret Store Health ===');
      if (snapshot.isSecretStoreHealthy) {
        buf.writeln('Status: Healthy');
      } else {
        buf.writeln(
          'Status: Warning (${redactText(snapshot.secretStoreWarning!)})',
        );
      }
      if (snapshot.proxySummary case final proxy?) {
        buf.writeln('');
        buf.writeln('=== Network Proxy (Redacted) ===');
        buf.writeln('Mode: ${redactText(proxy.mode)}');
        if (proxy.displayAddress case final addr? when addr.trim().isNotEmpty) {
          buf.writeln('Address: ${redactText(addr.trim())}');
        }
        if (proxy.hasOnlySocksProxy) {
          buf.writeln('Warning: SOCKS-only proxy detected');
        }
      }
    }

    buf.writeln('');
    buf.writeln('=== Recent Sanitized Logs (${logs.length}) ===');
    if (logs.isEmpty) {
      buf.writeln('(none)');
    } else {
      for (final entry in logs) {
        buf.writeln(formatRedactedLogLine(entry));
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
                for (final dir in snapshot.directories)
                  {
                    'key': dir.key,
                    'path': redactPath(dir.path),
                    'available': dir.available,
                  },
              ],
              'secretStore': {
                'healthy': snapshot.isSecretStoreHealthy,
                if (snapshot.secretStoreWarning != null)
                  'warning': redactText(snapshot.secretStoreWarning!),
              },
              if (snapshot.proxySummary case final proxy?)
                'proxy': {
                  'mode': redactText(proxy.mode),
                  if (proxy.displayAddress case final addr?
                      when addr.trim().isNotEmpty)
                    'displayAddress': redactText(addr.trim()),
                  if (proxy.hasOnlySocksProxy) 'hasOnlySocksProxy': true,
                },
            },
      'logs': [
        for (final entry in logs)
          {
            'timestamp': entry.timestamp.toIso8601String(),
            'level': entry.level.name,
            'scope': redactText(entry.scope),
            'operation': redactText(entry.operation),
            'message': redactText(entry.message),
            if (entry.stackTracePreview != null)
              'stackTracePreview': redactText(entry.stackTracePreview!),
          },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }
}
