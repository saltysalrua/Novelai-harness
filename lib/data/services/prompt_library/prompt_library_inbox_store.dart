import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/prompt_image_probe.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_preview_asset_store.dart';
import 'package:novelai_harness/data/services/prompt_library/prompt_library_sync_metadata_store.dart';

/// 词库待整理区 (Inbox) 条目持久化与清理存储。
class PromptLibraryInboxStore {
  PromptLibraryInboxStore({
    required Future<File> Function(String fileName) resolveDataFile,
    required Future<void> Function(File file, String content) atomicWriteString,
    required Future<List<PromptComboEntry>> Function() loadEntries,
    required PromptLibrarySyncMetadataStore syncMetadata,
    required PromptLibraryPreviewAssetStore previewAssets,
  }) : _resolveDataFile = resolveDataFile,
       _atomicWriteString = atomicWriteString,
       _loadEntries = loadEntries,
       _syncMetadata = syncMetadata,
       _previewAssets = previewAssets;

  final Future<File> Function(String fileName) _resolveDataFile;
  final Future<void> Function(File file, String content) _atomicWriteString;
  final Future<List<PromptComboEntry>> Function() _loadEntries;
  final PromptLibrarySyncMetadataStore _syncMetadata;
  final PromptLibraryPreviewAssetStore _previewAssets;

  List<PromptInboxItem>? _cachedInboxItems;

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
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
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
    _cachedInboxItems = List.from(items);
    final file = await _resolveDataFile('prompt_library_inbox.json');
    final jsonList = items.map((e) => e.toJson()).toList();
    await _atomicWriteString(file, jsonEncode(jsonList));
  }

  Future<PromptInboxItem> addInboxItem(PromptInboxItem item) async {
    final list = await loadInboxItems();
    list.insert(0, item);
    await saveInboxItems(list);
    return item;
  }

  Future<void> updateInboxItem(PromptInboxItem item) async {
    final list = await loadInboxItems();
    final idx = list.indexWhere((e) => e.id == item.id);
    if (idx == -1) return;
    final oldPaths = list[idx].managedImagePaths.toSet();
    list[idx] = item;
    await saveInboxItems(list);
    if (oldPaths.isNotEmpty) {
      await _cleanupUnreferencedPaths(oldPaths, list);
    }
  }

  Future<int> deleteInboxItems(Iterable<String> ids) async {
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (targetIds.isEmpty) return 0;

    final list = await loadInboxItems();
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
  }

  Future<void> clearInboxItems() async {
    final list = await loadInboxItems();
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
  }

  Future<void> _cleanupUnreferencedPaths(
    Set<String> candidatePaths,
    List<PromptInboxItem> remainingInbox,
  ) async {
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
