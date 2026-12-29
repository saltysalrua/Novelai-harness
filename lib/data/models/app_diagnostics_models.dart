import 'package:flutter/foundation.dart' show immutable;

/// Supported export formats for redacted diagnostic bundles.
enum DiagnosticExportFormat { txt, json }

/// Resolved storage directory entry for the diagnostics inspector.
@immutable
final class DiagnosticDirectoryEntry {
  final String key;
  final String path;
  final bool available;

  const DiagnosticDirectoryEntry({
    required this.key,
    required this.path,
    required this.available,
  });

  Map<String, Object?> toJson() => {
    'key': key,
    'path': path,
    'available': available,
  };
}

/// Sanitized storage and secret-store health snapshot surfaced to Settings UI.
@immutable
final class AppDiagnosticsSnapshot {
  final DateTime capturedAt;
  final List<DiagnosticDirectoryEntry> directories;
  final String? secretStoreWarning;

  const AppDiagnosticsSnapshot({
    required this.capturedAt,
    required this.directories,
    required this.secretStoreWarning,
  });

  bool get isSecretStoreHealthy => secretStoreWarning == null;
}
