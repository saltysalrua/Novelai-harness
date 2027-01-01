import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';

/// 词库同步状态、全域云同步状态、墓碑与同步历史持久化存储。
class PromptLibrarySyncMetadataStore {
  PromptLibrarySyncMetadataStore({
    required this._resolveDataFile,
    required this._atomicWriteString,
    this._resolvePreviewDirectory,
  });

  final Future<File> Function(String fileName) _resolveDataFile;
  final Future<void> Function(File file, String content) _atomicWriteString;
  final Future<Directory> Function()? _resolvePreviewDirectory;

  PromptLibrarySyncState? _cachedSyncState;
  CloudSyncState? _cachedCloudSyncState;
  List<CloudSyncHistoryRecord>? _cachedCloudSyncHistory;

  PromptLibrarySyncState? get cachedSyncState => _cachedSyncState;

  void clearCache() {
    _cachedSyncState = null;
    _cachedCloudSyncState = null;
    _cachedCloudSyncHistory = null;
  }

  Future<PromptLibrarySyncState> loadSyncState() async {
    if (_cachedSyncState != null) return _cachedSyncState!;
    final file = await _resolveDataFile('prompt_library_sync_state.json');
    if (!file.existsSync()) {
      _cachedSyncState = const PromptLibrarySyncState();
      return _cachedSyncState!;
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        var parsed = PromptLibrarySyncState.fromJson(decoded);
        final resolvePreviewDir = _resolvePreviewDirectory;
        if (resolvePreviewDir != null && parsed.previewHashCache.isNotEmpty) {
          final previewDir = await resolvePreviewDir();
          final rebound = PromptLibraryPreviewAssetStore.rebindPreviewHashCache(
            parsed.previewHashCache,
            previewDirPath: previewDir.path,
          );
          if (rebound.changed) {
            parsed = parsed.copyWith(previewHashCache: rebound.cache);
            await _atomicWriteString(file, jsonEncode(parsed.toJson()));
          }
        }
        _cachedSyncState = parsed;
        return _cachedSyncState!;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadSyncState',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedSyncState = const PromptLibrarySyncState();
    return _cachedSyncState!;
  }

  Future<void> saveSyncState(PromptLibrarySyncState state) async {
    _cachedSyncState = state;
    final file = await _resolveDataFile('prompt_library_sync_state.json');
    await _atomicWriteString(file, jsonEncode(state.toJson()));
  }

  Future<CloudSyncState> loadCloudSyncState() async {
    if (_cachedCloudSyncState != null) return _cachedCloudSyncState!;
    final file = await _resolveDataFile('cloud_sync_state.json');
    if (!file.existsSync()) {
      _cachedCloudSyncState = const CloudSyncState();
      return _cachedCloudSyncState!;
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _cachedCloudSyncState = CloudSyncState.fromJson(decoded);
        return _cachedCloudSyncState!;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadCloudSyncState',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedCloudSyncState = const CloudSyncState();
    return _cachedCloudSyncState!;
  }

  Future<void> saveCloudSyncState(CloudSyncState state) async {
    _cachedCloudSyncState = state;
    final file = await _resolveDataFile('cloud_sync_state.json');
    await _atomicWriteString(file, jsonEncode(state.toJson()));
  }

  Future<List<CloudSyncHistoryRecord>> loadCloudSyncHistory() async {
    if (_cachedCloudSyncHistory != null) {
      return List.unmodifiable(_cachedCloudSyncHistory!);
    }
    final file = await _resolveDataFile('cloud_sync_history.json');
    if (!file.existsSync()) {
      _cachedCloudSyncHistory = const [];
      return const [];
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final parsed = [
          for (final item in decoded)
            if (item is Map)
              CloudSyncHistoryRecord.fromJson(Map<String, dynamic>.from(item)),
        ];
        _cachedCloudSyncHistory = parsed;
        return List.unmodifiable(parsed);
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadCloudSyncHistory',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedCloudSyncHistory = const [];
    return const [];
  }

  Future<List<CloudSyncHistoryRecord>> appendCloudSyncHistory(
    CloudSyncHistoryRecord record, {
    int maxRecords = 20,
  }) async {
    final existing = await loadCloudSyncHistory();
    final next = <CloudSyncHistoryRecord>[
      record,
      ...existing.where((r) => r.id != record.id),
    ];
    final trimmed = next.length > maxRecords
        ? next.sublist(0, maxRecords)
        : next;
    _cachedCloudSyncHistory = trimmed;
    final file = await _resolveDataFile('cloud_sync_history.json');
    await _atomicWriteString(
      file,
      jsonEncode([for (final r in trimmed) r.toJson()]),
    );
    return List.unmodifiable(trimmed);
  }

  Future<void> recordScopeTombstones(
    String scopeId,
    Iterable<String> keys,
  ) async {
    final targetKeys = keys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet();
    if (targetKeys.isEmpty) return;
    final state = await loadCloudSyncState();
    final nextMap = <String, Map<String, DateTime>>{
      for (final e in state.scopeTombstones.entries)
        e.key: Map<String, DateTime>.from(e.value),
    };
    final scopeMap = nextMap.putIfAbsent(scopeId, () => <String, DateTime>{});
    final now = DateTime.now().toUtc();
    for (final key in targetKeys) {
      scopeMap[key] = now;
    }
    await saveCloudSyncState(state.copyWith(scopeTombstones: nextMap));
  }

  Future<void> clearScopeTombstones(
    String scopeId,
    Iterable<String> keys,
  ) async {
    final targetKeys = keys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet();
    if (targetKeys.isEmpty) return;
    final state = await loadCloudSyncState();
    final existing = state.scopeTombstones[scopeId];
    if (existing == null || !targetKeys.any(existing.containsKey)) return;
    final nextMap = <String, Map<String, DateTime>>{
      for (final e in state.scopeTombstones.entries)
        e.key: Map<String, DateTime>.from(e.value),
    };
    nextMap[scopeId]?.removeWhere((k, _) => targetKeys.contains(k));
    await saveCloudSyncState(state.copyWith(scopeTombstones: nextMap));
  }

  Future<void> clearTombstonesForIds(Iterable<String> ids) async {
    final targetIds = ids.where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return;
    final state = await loadSyncState();
    if (!targetIds.any(state.tombstones.containsKey)) return;
    final nextTombstones = Map<String, DateTime>.from(state.tombstones)
      ..removeWhere((key, _) => targetIds.contains(key));
    await saveSyncState(state.copyWith(tombstones: nextTombstones));
  }

  Future<void> recordTombstones(Iterable<String> ids) async {
    final targetIds = ids.where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return;
    final state = await loadSyncState();
    final now = DateTime.now().toUtc();
    final nextTombstones = Map<String, DateTime>.from(state.tombstones);
    for (final id in targetIds) {
      nextTombstones[id] = now;
    }
    await saveSyncState(state.copyWith(tombstones: nextTombstones));
  }
}
