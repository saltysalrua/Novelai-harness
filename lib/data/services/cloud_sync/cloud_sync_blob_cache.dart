part of '../cloud_sync_service.dart';

extension _CloudSyncBlobCache on CloudSyncService {
  Future<String> _resolveSyncCacheRoot() async {
    if (blobCacheRootProvider != null) {
      return blobCacheRootProvider!();
    }
    try {
      return p.join(
        (await getApplicationSupportDirectory()).path,
        'cloud_sync',
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncService',
        operation: 'resolveSyncCacheRoot',
        error: error,
        stackTrace: stackTrace,
      );
      return p.join(Directory.systemTemp.path, 'novelai_harness_cloud_sync');
    }
  }

  Future<String> _saveSyncedBlobFile(
    String category,
    String hash,
    String ext,
    Uint8List bytes,
  ) async {
    final root = await _resolveSyncCacheRoot();
    final dir = Directory(p.join(root, category));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final safeExt = ext.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final file = File(
      p.join(
        dir.path,
        '${hash.substring(0, 16)}.${safeExt.isEmpty ? 'bin' : safeExt}',
      ),
    );
    await AtomicFileWriter.writeBytes(file, bytes);
    if (category == 'watermark') {
      final keepPath = p.normalize(file.path);
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          if (p.normalize(entity.path) == keepPath) continue;
          try {
            await entity.delete();
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'CloudSyncService',
              operation: 'saveSyncedBlobFile.deleteOldWatermark',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncService',
          operation: 'saveSyncedBlobFile.pruneOldWatermarks',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return file.path;
  }

  Future<Map<String, LocalPreviewHashInfo>> _collectLocalPathHashes(
    Set<String> uniquePaths,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) async {
    final previewDir = await _library.getPreviewDirectory();
    return CloudSyncTransport.collectLocalPathHashes(
      uniquePaths,
      hashCache,
      allowedRoots: [previewDir.path],
    );
  }

  Future<void> _collectFileBlobsForHashes(
    Iterable<String> hashes,
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, _PendingUploadBlobDescriptor> pendingMap, {
    int concurrency = CloudSyncTransport.defaultFileIoConcurrency,
  }) async {
    final previewDir = await _library.getPreviewDirectory();
    final canonicalRoots = PathConfinement.canonicalizeExistingDirs([
      previewDir.path,
    ]);
    final hashToSource = <String, ({String path, String ext})>{};
    for (final e in localPathHashes.entries) {
      hashToSource.putIfAbsent(
        e.value.hash,
        () => (path: e.key, ext: e.value.ext),
      );
    }

    final targets = <({String hash, String path, String ext})>[];
    final seenHashes = <String>{};
    for (final h in hashes) {
      if (pendingMap.containsKey(h) || !seenHashes.add(h)) continue;
      final src = hashToSource[h];
      if (src == null) continue;
      targets.add((hash: h, path: src.path, ext: src.ext));
    }
    if (targets.isEmpty) return;

    final descriptors =
        await CloudSyncTransport.runBounded<
          ({String hash, String path, String ext}),
          _PendingUploadBlobDescriptor?
        >(targets, (target, _) async {
          final f = PathConfinement.resolveConfinedFile(
            target.path,
            canonicalRoots,
          );
          if (f == null) return null;
          try {
            final stat = await f.stat();
            if (stat.type != FileSystemEntityType.file ||
                stat.size <= 0 ||
                stat.size > CloudSyncService._maxBlobBytes) {
              return null;
            }
            return _PendingUploadBlobDescriptor(
              hash: target.hash,
              ext: target.ext,
              mimeType: CloudSyncService._mimeFromExt(target.ext),
              loadBytes: () async {
                final confined = PathConfinement.resolveConfinedFile(
                  target.path,
                  canonicalRoots,
                );
                if (confined == null) return null;
                try {
                  final bytes = await confined.readAsBytes();
                  if (bytes.isEmpty ||
                      bytes.length > CloudSyncService._maxBlobBytes) {
                    return null;
                  }
                  return bytes;
                } catch (error, stackTrace) {
                  DiagnosticLogger.logError(
                    scope: 'CloudSyncService',
                    operation: 'readPendingBlobBytes',
                    error: error,
                    stackTrace: stackTrace,
                  );
                  return null;
                }
              },
            );
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'CloudSyncService',
              operation: 'statPendingBlobFile',
              error: error,
              stackTrace: stackTrace,
            );
            return null;
          }
        }, concurrency: concurrency);

    for (final descriptor in descriptors) {
      if (descriptor != null) {
        pendingMap.putIfAbsent(descriptor.hash, () => descriptor);
      }
    }
  }

  Map<String, String> _buildHashToLocalPath(
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) => CloudSyncTransport.buildHashToLocalPath(localPathHashes, hashCache);

  Map<String, PromptPreviewHashCacheEntry> _pruneHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    List<PromptComboEntry> entries, {
    Iterable<PromptInboxItem> inboxItems = const [],
  }) => CloudSyncTransport.prunePreviewHashCache(
    hashCache,
    entries,
    activeInboxItems: inboxItems,
  );

  void _recordHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    String savedPath,
    String hash,
    String ext,
  ) {
    try {
      final stat = File(savedPath).statSync();
      hashCache[savedPath] = PromptPreviewHashCacheEntry(
        sha256: hash,
        ext: ext,
        sizeBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncService',
        operation: 'recordHashCache',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
