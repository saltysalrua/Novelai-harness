import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/novelai/async_lock.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_sync_metadata_store.dart';

/// 词库待整理区 (Inbox) 条目持久化与清理存储。
class PromptLibraryInboxStore {
  PromptLibraryInboxStore({
    required this._resolveDataFile,
    required this._atomicWriteString,
    required this._loadEntries,
    required this._syncMetadata,
    required this._previewAssets,
  });

  final Future<File> Function(String fileName) _resolveDataFile;
  final Future<void> Function(File file, String content) _atomicWriteString;
  final Future<List<PromptComboEntry>> Function() _loadEntries;
  final PromptLibrarySyncMetadataStore _syncMetadata;
  final PromptLibraryPreviewAssetStore _previewAssets;
  final AsyncLock _mutationLock = AsyncLock();

  List<PromptInboxItem>? _cachedInboxItems;

  @visibleForTesting
  int debugInboxReadCount = 0;

  @visibleForTesting
  int debugInboxWriteCount = 0;

  bool get hasCache => _cachedInboxItems != null;

  List<PromptInboxItem> get cachedInboxItems => _cachedInboxItems ?? const [];

  void clearCache() {
    _cachedInboxItems = null;
  }

  Future<List<PromptInboxItem>> loadInboxItems() =>
      _mutationLock.runExclusive(_loadInboxItemsUnlocked);

  Future<List<PromptInboxItem>> _loadInboxItemsUnlocked() async {
    final file = await _resolveDataFile('prompt_library_inbox.json');
    if (!file.existsSync()) {
      _cachedInboxItems = const [];
      return [];
    }
    try {
      assert((debugInboxReadCount++) >= 0);
      final text = await file.readAsString();
      final decoded = await jsonDecodeIsolated(text);
      if (decoded is List) {
        final previewDir = await _previewAssets.getPreviewDirectory();
        var pathsRebound = false;
        final list = <PromptInboxItem>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            try {
              final parsed = PromptInboxItem.fromJson(item);
              final rebound =
                  PromptLibraryPreviewAssetStore.rebindInboxItemManagedPaths(
                    parsed,
                    previewDirPath: previewDir.path,
                  );
              if (rebound.changed) pathsRebound = true;
              list.add(rebound.item);
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'PromptLibraryService',
                operation: 'parsePromptInboxItem',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
        }
        _cachedInboxItems = List<PromptInboxItem>.unmodifiable(list);
        if (pathsRebound) {
          final jsonList = list.map((e) => e.toJson()).toList(growable: false);
          final encoded = await jsonEncodeIsolated(jsonList);
          await _atomicWriteString(file, encoded);
        }
        unawaited(PromptImageProbe.warmUpPaths(list.map((e) => e.imagePath)));
        return list;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'PromptLibraryService',
        operation: 'loadInboxItems',
        error: error,
        stackTrace: stackTrace,
      );
    }
    _cachedInboxItems = const [];
    return [];
  }

  Future<void> saveInboxItems(List<PromptInboxItem> items) =>
      _mutationLock.runExclusive(() => _saveInboxItemsUnlocked(items));

  Future<void> _saveInboxItemsUnlocked(List<PromptInboxItem> items) async {
    final snapshot = List<PromptInboxItem>.unmodifiable(items);
    final file = await _resolveDataFile('prompt_library_inbox.json');
    final jsonList = snapshot.map((e) => e.toJson()).toList(growable: false);
    final encoded = await jsonEncodeIsolated(jsonList);
    assert((debugInboxWriteCount++) >= 0);
    await _atomicWriteString(file, encoded);
    _cachedInboxItems = snapshot;
  }

  Future<List<PromptInboxItem>> _ensureInboxLoadedUnlocked() async {
    final cached = _cachedInboxItems;
    if (cached != null) return List<PromptInboxItem>.of(cached);
    return List<PromptInboxItem>.of(await _loadInboxItemsUnlocked());
  }

  Future<PromptInboxItem> addInboxItem(PromptInboxItem item) =>
      _mutationLock.runExclusive(() async {
        final list = await _ensureInboxLoadedUnlocked();
        list.insert(0, item);
        await _saveInboxItemsUnlocked(list);
        return item;
      });

  Future<void> updateInboxItem(PromptInboxItem item) async {
    final cleanup = await _mutationLock.runExclusive(() async {
      final list = await _ensureInboxLoadedUnlocked();
      final idx = list.indexWhere((e) => e.id == item.id);
      if (idx == -1) return null;
      final oldPaths = list[idx].managedImagePaths.toSet();
      list[idx] = item;
      await _saveInboxItemsUnlocked(list);
      return oldPaths.isEmpty ? null : (oldPaths: oldPaths, remaining: list);
    });
    if (cleanup != null) {
      await _cleanupUnreferencedPaths(cleanup.oldPaths, cleanup.remaining);
    }
  }

  Future<int> deleteInboxItems(Iterable<String> ids) async {
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return 0;

    final outcome = await _mutationLock.runExclusive(() async {
      final list = await _ensureInboxLoadedUnlocked();
      final removedPaths = <String>{};
      var removedCount = 0;
      list.removeWhere((item) {
        if (targetIds.contains(item.id)) {
          removedPaths.addAll(item.managedImagePaths);
          removedCount++;
          return true;
        }
        return false;
      });
      if (removedCount == 0) {
        return (count: 0, removedPaths: const <String>{}, remaining: list);
      }

      await _saveInboxItemsUnlocked(list);
      await _syncMetadata.recordScopeTombstones(
        CloudSyncScope.promptInbox.id,
        targetIds,
      );
      return (count: removedCount, removedPaths: removedPaths, remaining: list);
    });

    if (outcome.removedPaths.isNotEmpty) {
      await _cleanupUnreferencedPaths(outcome.removedPaths, outcome.remaining);
    }
    return outcome.count;
  }

  Future<void> clearInboxItems() async {
    final removedPaths = await _mutationLock.runExclusive(() async {
      final list = await _ensureInboxLoadedUnlocked();
      if (list.isEmpty) return const <String>{};
      final removedIds = list.map((i) => i.id).toList(growable: false);
      final paths = list.expand((i) => i.managedImagePaths).toSet();
      await _saveInboxItemsUnlocked(const []);
      await _syncMetadata.recordScopeTombstones(
        CloudSyncScope.promptInbox.id,
        removedIds,
      );
      return paths;
    });
    if (removedPaths.isNotEmpty) {
      await _cleanupUnreferencedPaths(removedPaths, const []);
    }
  }

  Future<void> _cleanupUnreferencedPaths(
    Set<String> candidatePaths,
    List<PromptInboxItem> remainingInbox,
  ) async {
    if (candidatePaths.isEmpty) return;
    final entries = await _loadEntries();
    final remainingKeys = <String>{
      ...entries
          .expand((e) => e.managedImagePaths)
          .map(PromptLibraryPreviewAssetStore.pathComparisonKey),
      ...remainingInbox
          .expand((i) => i.managedImagePaths)
          .map(PromptLibraryPreviewAssetStore.pathComparisonKey),
    };
    for (final oldPath in candidatePaths) {
      if (!remainingKeys.contains(
        PromptLibraryPreviewAssetStore.pathComparisonKey(oldPath),
      )) {
        await _previewAssets.deleteManagedPreviewFile(oldPath);
      }
    }
  }
}
