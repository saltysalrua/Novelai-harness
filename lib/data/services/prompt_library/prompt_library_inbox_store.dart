import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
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

  Future<List<PromptInboxItem>> loadInboxItems() async {
    final file = await _resolveDataFile('prompt_library_inbox.json');
    if (!file.existsSync()) {
      _cachedInboxItems = [];
      return [];
    }
    try {
      assert((debugInboxReadCount++) >= 0);
      final text = await file.readAsString();
      final decoded = await Isolate.run(() => jsonDecode(text));
      if (decoded is List) {
        final list = <PromptInboxItem>[];
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            try {
              list.add(PromptInboxItem.fromJson(item));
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
        _cachedInboxItems = list;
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
    _cachedInboxItems = [];
    return [];
  }

  Future<void> saveInboxItems(List<PromptInboxItem> items) async {
    final snapshot = List<PromptInboxItem>.of(items);
    _cachedInboxItems = snapshot;
    final file = await _resolveDataFile('prompt_library_inbox.json');
    final jsonList = snapshot.map((e) => e.toJson()).toList(growable: false);
    final encoded = await Isolate.run(() => jsonEncode(jsonList));
    assert((debugInboxWriteCount++) >= 0);
    await _atomicWriteString(file, encoded);
  }

  Future<List<PromptInboxItem>> _ensureInboxLoaded() async {
    final cached = _cachedInboxItems;
    if (cached != null) return List<PromptInboxItem>.of(cached);
    return List<PromptInboxItem>.of(await loadInboxItems());
  }

  Future<PromptInboxItem> addInboxItem(PromptInboxItem item) =>
      _mutationLock.runExclusive(() async {
        final list = await _ensureInboxLoaded();
        list.insert(0, item);
        await saveInboxItems(list);
        return item;
      });

  Future<void> updateInboxItem(PromptInboxItem item) =>
      _mutationLock.runExclusive(() async {
        final list = await _ensureInboxLoaded();
        final idx = list.indexWhere((e) => e.id == item.id);
        if (idx == -1) return;
        final oldPaths = list[idx].managedImagePaths.toSet();
        list[idx] = item;
        await saveInboxItems(list);
        if (oldPaths.isNotEmpty) {
          await _cleanupUnreferencedPaths(oldPaths, list);
        }
      });

  Future<int> deleteInboxItems(Iterable<String> ids) async {
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return 0;

    return _mutationLock.runExclusive(() async {
      final list = await _ensureInboxLoaded();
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
      if (removedCount == 0) return 0;

      await saveInboxItems(list);
      await _syncMetadata.recordScopeTombstones(
        CloudSyncScope.promptInbox.id,
        targetIds,
      );
      if (removedPaths.isNotEmpty) {
        await _cleanupUnreferencedPaths(removedPaths, list);
      }
      return removedCount;
    });
  }

  Future<void> clearInboxItems() => _mutationLock.runExclusive(() async {
    final list = await _ensureInboxLoaded();
    if (list.isEmpty) return;
    final removedIds = list.map((i) => i.id).toList(growable: false);
    final removedPaths = list.expand((i) => i.managedImagePaths).toSet();
    await saveInboxItems(const []);
    await _syncMetadata.recordScopeTombstones(
      CloudSyncScope.promptInbox.id,
      removedIds,
    );
    if (removedPaths.isNotEmpty) {
      await _cleanupUnreferencedPaths(removedPaths, const []);
    }
  });

  Future<void> _cleanupUnreferencedPaths(
    Set<String> candidatePaths,
    List<PromptInboxItem> remainingInbox,
  ) async {
    if (candidatePaths.isEmpty) return;
    final entries = await _loadEntries();
    final remainingPaths = <String>{
      ...entries.expand((e) => e.managedImagePaths),
      ...remainingInbox.expand((i) => i.managedImagePaths),
    };
    for (final oldPath in candidatePaths) {
      if (!remainingPaths.contains(oldPath)) {
        await _previewAssets.deleteManagedPreviewFile(oldPath);
      }
    }
  }
}
