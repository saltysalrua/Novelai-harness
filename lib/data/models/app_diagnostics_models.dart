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

/// Redacted network proxy summary captured alongside diagnostics snapshots.
@immutable
final class DiagnosticProxySummary {
  final String mode;
  final String? displayAddress;
  final bool hasOnlySocksProxy;

  const DiagnosticProxySummary({
    required this.mode,
    this.displayAddress,
    this.hasOnlySocksProxy = false,
  });

  Map<String, Object?> toJson() => {
    'mode': mode,
    if (displayAddress != null) 'displayAddress': displayAddress,
    if (hasOnlySocksProxy) 'hasOnlySocksProxy': true,
  };
}

/// Sanitized storage and secret-store health snapshot surfaced to Settings UI.
@immutable
final class AppDiagnosticsSnapshot {
  final DateTime capturedAt;
  final List<DiagnosticDirectoryEntry> directories;
  final String? secretStoreWarning;
  final DiagnosticProxySummary? proxySummary;

  const AppDiagnosticsSnapshot({
    required this.capturedAt,
    required this.directories,
    required this.secretStoreWarning,
    this.proxySummary,
  });

  bool get isSecretStoreHealthy => secretStoreWarning == null;
}
