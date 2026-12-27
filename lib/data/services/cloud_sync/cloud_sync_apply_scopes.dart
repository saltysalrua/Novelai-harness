part of '../cloud_sync_service.dart';

/// 阶段二作用域应用：词库 / 待整理区 / 偏好设置 / Agent 套件 / 用量账本
extension _ApplyPlanCoreScopesExt on _ApplyPlanRunner {
  Future<void> _applyPromptLibraryScope() async {
    // -------------------- A. 应用词库 (prompt_library) --------------------
    final pl = ctx.promptLibrary;
    if (pl == null) return;
    final scopeId = CloudSyncScope.promptLibrary.id;
    final resolved = _resolvePromptLibraryItems(pl);

    if (resolved.toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
      pendingPromptPushEntries = resolved.toPush;
      promptPushRequested = true;
      await service._collectFileBlobsForHashes(
        resolved.toPush
            .where((e) => !e.isDeleted)
            .expand((e) => e.allReferencedImageHashes),
        pl.localPathHashes,
        pendingUploadBlobs,
      );
    }

    final needImgs = [...resolved.pulledActive, ...pl.repairPreviews];
    for (final r in needImgs) {
      for (final h in r.allReferencedImageHashes) {
        if (!pl.hashToLocalPath.containsKey(h)) {
          neededDownloadBlobs.putIfAbsent(
            h,
            () => r.extHintForHash(h) ?? 'png',
          );
        }
      }
    }

    if (!resolved.hadSkippedRemote) {
      nextRevisions[scopeId] = pl.remoteRev;
    }
    final pushedActive = resolved.toPush.where((e) => !e.isDeleted).length;
    scopeSummaries[CloudSyncScope.promptLibrary] = CloudSyncScopeSummary(
      scope: CloudSyncScope.promptLibrary,
      pushed: pushedActive,
      pulled: resolved.pulledActive.length,
      deletedLocal: resolved.deletedLocalIds.length,
      deletedRemote: resolved.deletedRemoteCount,
      revision: resolved.hadSkippedRemote ? (pl.prevCursor ?? 0) : pl.remoteRev,
      unchanged:
          pushedActive == 0 &&
          resolved.pulledActive.isEmpty &&
          resolved.deletedLocalIds.isEmpty &&
          resolved.deletedRemoteCount == 0 &&
          pl.repairPreviews.isEmpty,
    );

    final needsLocalApply =
        resolved.pulledActive.isNotEmpty ||
        pl.repairPreviews.isNotEmpty ||
        resolved.deletedLocalIds.isNotEmpty ||
        mode == PromptLibrarySyncMode.forcePull ||
        mode == PromptLibrarySyncMode.forcePush;
    if (needsLocalApply) {
      promptLibraryChanged =
          resolved.pulledActive.isNotEmpty ||
          pl.repairPreviews.isNotEmpty ||
          resolved.deletedLocalIds.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePull;
      nonConfigPostDownloadApplies[CloudSyncScope.promptLibrary] =
          (blobReader) => _applyPromptLibraryPostDownload(
            pl: pl,
            scopeId: scopeId,
            pulledActive: resolved.pulledActive,
            deletedLocalIds: resolved.deletedLocalIds,
            nextPromptTombs: resolved.nextPromptTombs,
            needImgs: needImgs,
            blobReader: blobReader,
          );
    } else if (resolved.toPush.isNotEmpty) {
      nextDigests[scopeId] = resolved.updatedDigests;
    }
  }

  ({
    List<RemotePromptEntryRecord> toPush,
    List<RemotePromptEntryRecord> pulledActive,
    Set<String> deletedLocalIds,
    int deletedRemoteCount,
    bool hadSkippedRemote,
    Map<String, DateTime> nextPromptTombs,
    Map<String, String> updatedDigests,
  })
  _resolvePromptLibraryItems(_PreparedPromptLibraryScope pl) {
    final toPush = <RemotePromptEntryRecord>[];
    final pulledActive = <RemotePromptEntryRecord>[];
    final deletedLocalIds = <String>{};
    var deletedRemoteCount = 0;
    var hadSkippedRemote = false;

    final nextPromptTombs = Map<String, DateTime>.from(
      pl.legacyState.tombstones,
    )..addAll(pl.passiveRemoteTombstones);
    final updatedDigests = Map<String, String>.from(
      mode == PromptLibrarySyncMode.forcePull
          ? const <String, String>{}
          : pl.prevDigests,
    );
    if (mode != PromptLibrarySyncMode.forcePull) {
      updatedDigests.addAll(pl.currentDigests);
    }

    final scopeRecorded = _recordedItemsFor(CloudSyncScope.promptLibrary);
    for (final pItem in pl.items) {
      final res = resolveFor(pItem.diffItem);
      scopeRecorded.add(pItem.diffItem.copyWith(appliedResolution: res));
      if (res == CloudSyncResolution.skip) {
        if (pItem.diffItem.isConflict) skippedConflicts++;
        if (pItem.remoteRecord != null) hadSkippedRemote = true;
        continue;
      }
      if (res == CloudSyncResolution.keepLocal) {
        if (pItem.localRecord != null) {
          final needsBeatRemote =
              pItem.diffItem.isConflict ||
              (pItem.remoteRecord != null &&
                  !pItem.localRecord!.updatedAt.toUtc().isAfter(
                    pItem.remoteRecord!.effectiveTimestamp,
                  ));
          final pushRec = needsBeatRemote
              ? RemotePromptEntryRecord.fromLocalEntry(
                  pItem.localEntry!.copyWith(
                    updatedAt: _ensurePushTimestampBeatsRemote(
                      pItem.diffItem.isConflict
                          ? nowUtc
                          : pItem.localRecord!.updatedAt.toUtc(),
                      pItem.remoteRecord?.effectiveTimestamp,
                    ),
                  ),
                  previewHash: pItem.localRecord!.previewHash,
                  previewExt: pItem.localRecord!.previewExt,
                  pathHashes: pl.localPathHashes,
                )
              : pItem.localRecord!;
          toPush.add(pushRec);
          nextPromptTombs.remove(pItem.entryId);
          if (pItem.localDigest != null) {
            updatedDigests[pItem.entryId] = pItem.localDigest!;
          }
        } else {
          final delTs = _ensurePushTimestampBeatsRemote(
            pItem.localTombstone ?? nowUtc,
            pItem.remoteRecord?.effectiveTimestamp,
          );
          toPush.add(
            RemotePromptEntryRecord.tombstone(
              id: pItem.entryId,
              deletedAt: delTs,
            ),
          );
          deletedRemoteCount++;
          nextPromptTombs[pItem.entryId] = delTs;
          updatedDigests.remove(pItem.entryId);
        }
      } else {
        final remote = pItem.remoteRecord;
        if (remote != null && !remote.isDeleted) {
          pulledActive.add(remote);
          nextPromptTombs.remove(pItem.entryId);
        } else {
          if (pItem.localEntry != null) {
            deletedLocalIds.add(pItem.entryId);
          }
          if (remote?.deletedAt != null) {
            nextPromptTombs[pItem.entryId] = remote!.deletedAt!;
          }
          updatedDigests.remove(pItem.entryId);
        }
      }
    }
    return (
      toPush: toPush,
      pulledActive: pulledActive,
      deletedLocalIds: deletedLocalIds,
      deletedRemoteCount: deletedRemoteCount,
      hadSkippedRemote: hadSkippedRemote,
      nextPromptTombs: nextPromptTombs,
      updatedDigests: updatedDigests,
    );
  }

  Future<void> _applyPromptLibraryPostDownload({
    required _PreparedPromptLibraryScope pl,
    required String scopeId,
    required List<RemotePromptEntryRecord> pulledActive,
    required Set<String> deletedLocalIds,
    required Map<String, DateTime> nextPromptTombs,
    required List<RemotePromptEntryRecord> needImgs,
    required _SyncBlobReader blobReader,
  }) async {
    final hashCache = Map<String, PromptPreviewHashCacheEntry>.from(
      pl.hashCache,
    );
    final pathMap = Map<String, String>.from(pl.hashToLocalPath);
    for (final h
        in needImgs.expand((r) => r.allReferencedImageHashes).toSet()) {
      if (pathMap.containsKey(h)) continue;
      final bytes = await blobReader.readBytes(h);
      if (bytes == null || bytes.isEmpty) continue;
      final ext = CloudSyncService._detectExt(bytes, neededDownloadBlobs[h]);
      final saved = await service._library.savePreviewImageBytes(
        bytes,
        extension: ext,
      );
      if (saved != null) {
        pathMap[h] = saved;
        service._recordHashCache(hashCache, saved, h, ext);
      }
    }

    if (mode == PromptLibrarySyncMode.forcePush) {
      nextDigests[scopeId] = pl.currentDigests;
      await service._library.saveSyncState(
        PromptLibrarySyncState(
          lastSyncAt: nowUtc,
          lastRevision: nextRevisions[scopeId] ?? pl.remoteRev,
          tombstones: const {},
          previewHashCache: service._pruneHashCache(hashCache, pl.localEntries),
        ),
      );
      return;
    }

    final pulledById = {for (final r in pulledActive) r.id: r};
    final repairById = {for (final r in pl.repairPreviews) r.id: r};
    final merged = <PromptComboEntry>[];
    final existingIds = <String>{};

    for (final local in pl.localEntries) {
      if (deletedLocalIds.contains(local.id)) continue;
      existingIds.add(local.id);
      final pulled = pulledById[local.id];
      if (pulled != null) {
        merged.add(
          pulled.toLocalEntry(
            previewImagePath: pulled.previewHash != null
                ? pathMap[pulled.previewHash!]
                : null,
            resolveImagePath: (h) => pathMap[h],
          ),
        );
        continue;
      }
      final repaired = repairById[local.id];
      if (repaired != null) {
        merged.add(
          CloudSyncTransport.hydrateRepairedPromptComboEntry(
            local: local,
            repaired: repaired,
            hashToLocalPath: pathMap,
          ),
        );
        continue;
      }
      merged.add(local);
    }

    final prepended = CloudSyncTransport.buildPrependedRemotePromptComboEntries(
      pulledActive: pulledActive,
      existingIds: existingIds,
      hashToLocalPath: pathMap,
    );
    final finalEntries = [...prepended, ...merged];
    nextDigests[scopeId] = await _recomputePromptLibraryDigests(
      pl: pl,
      finalEntries: finalEntries,
      pulledById: pulledById,
      repairById: repairById,
      hashCache: hashCache,
    );
    await service._library.applySyncOutcome(
      entries: finalEntries,
      syncState: PromptLibrarySyncState(
        lastSyncAt: nowUtc,
        lastRevision: nextRevisions[scopeId] ?? pl.remoteRev,
        tombstones: nextPromptTombs,
        previewHashCache: service._pruneHashCache(hashCache, finalEntries),
      ),
    );
  }

  Future<Map<String, String>> _recomputePromptLibraryDigests({
    required _PreparedPromptLibraryScope pl,
    required List<PromptComboEntry> finalEntries,
    required Map<String, RemotePromptEntryRecord> pulledById,
    required Map<String, RemotePromptEntryRecord> repairById,
    required Map<String, PromptPreviewHashCacheEntry> hashCache,
  }) async {
    final skippedEntryIds = <String>{
      for (final i in pl.items)
        if (resolveFor(i.diffItem) == CloudSyncResolution.skip) i.entryId,
    };
    final dirtyEntries = <PromptComboEntry>[];
    final recomputed = <String, String>{};
    for (final e in finalEntries) {
      if (skippedEntryIds.contains(e.id) && pl.prevDigests.containsKey(e.id)) {
        recomputed[e.id] = pl.prevDigests[e.id]!;
        continue;
      }
      final isModified =
          pulledById.containsKey(e.id) || repairById.containsKey(e.id);
      final cachedDigest = pl.currentDigests[e.id];
      if (!isModified && cachedDigest != null) {
        recomputed[e.id] = cachedDigest;
        continue;
      }
      dirtyEntries.add(e);
    }
    if (dirtyEntries.isNotEmpty) {
      final dirtyPaths = dirtyEntries
          .expand((e) => e.managedImagePaths)
          .toSet();
      final dirtyPathHashes = dirtyPaths.isEmpty
          ? const <String, LocalPreviewHashInfo>{}
          : await service._collectLocalPathHashes(dirtyPaths, hashCache);
      final mergedPathHashes = <String, LocalPreviewHashInfo>{
        ...pl.localPathHashes,
        ...dirtyPathHashes,
      };
      final dirtyPayloads = <String, Object?>{
        for (final e in dirtyEntries)
          e.id: RemotePromptEntryRecord.fromLocalEntry(
            e,
            previewHash: e.previewImagePath != null
                ? mergedPathHashes[e.previewImagePath!.trim()]?.hash
                : null,
            previewExt: e.previewImagePath != null
                ? mergedPathHashes[e.previewImagePath!.trim()]?.ext
                : null,
            pathHashes: mergedPathHashes,
          ).toJson(),
      };
      final computedDirty = await CloudSyncCodecs.stableJsonDigestBatchAsync(
        dirtyPayloads,
      );
      recomputed.addAll(computedDirty);
    }
    return recomputed;
  }

  Future<void> _applyInboxScope() async {
    // -------------------- B. 应用待整理区 (prompt_inbox) --------------------
    if (ctx.promptInbox != null) {
      final ib = ctx.promptInbox!;
      final scopeId = CloudSyncScope.promptInbox.id;
      final resolved = service._resolveDocScope(
        scope: ib,
        mode: mode,
        nowUtc: nowUtc,
        resolveFor: resolveFor,
        recordedItems: _recordedItemsFor(CloudSyncScope.promptInbox),
        onSkippedConflict: () => skippedConflicts++,
      );
      if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        pendingPushDocs[scopeId] = resolved.toPush;
        await service._collectFileBlobsForHashes(
          resolved.toPush.expand((d) => d.blobHashes),
          ib.localPathHashes,
          pendingUploadBlobs,
        );
      }
      for (final doc in resolved.pulledActive) {
        final h = doc.payload['imageHash'] as String?;
        if (h != null && h.length == 64 && !ib.hashToLocalPath.containsKey(h)) {
          neededDownloadBlobs.putIfAbsent(
            h,
            () => (doc.payload['imageExt'] as String?) ?? 'png',
          );
        }
      }
      if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ib.remoteRev;
      nextTombstones[scopeId] = resolved.nextTombstones;
      scopeSummaries[CloudSyncScope.promptInbox] = CloudSyncScopeSummary(
        scope: CloudSyncScope.promptInbox,
        pushed: resolved.pushedActiveCount,
        pulled: resolved.pulledActive.length,
        deletedLocal: resolved.deletedLocalKeys.length,
        deletedRemote: resolved.deletedRemoteCount,
        revision: resolved.hadSkippedRemote
            ? (ib.prevCursor ?? 0)
            : ib.remoteRev,
        unchanged: resolved.isNoop,
      );
      if (resolved.pulledActive.isNotEmpty ||
          resolved.deletedLocalKeys.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePull) {
        inboxChanged = true;
        nonConfigPostDownloadApplies[CloudSyncScope.promptInbox] =
            (blobReader) async {
              final pathMap = Map<String, String>.from(ib.hashToLocalPath);
              for (final doc in resolved.pulledActive) {
                final h = doc.payload['imageHash'] as String?;
                if (h == null || h.length != 64 || pathMap.containsKey(h)) {
                  continue;
                }
                final bytes = await blobReader.readBytes(h);
                if (bytes == null || bytes.isEmpty) continue;
                final ext = CloudSyncService._detectExt(
                  bytes,
                  neededDownloadBlobs[h],
                );
                final saved = await service._library.savePreviewImageBytes(
                  bytes,
                  extension: ext,
                  prefix: 'inbox',
                );
                if (saved != null) pathMap[h] = saved;
              }
              final pulledMap = {
                for (final d in resolved.pulledActive) d.docKey: d,
              };
              final finalItems = <PromptInboxItem>[];
              final seenIds = <String>{};
              for (final local in ib.localInbox) {
                if (resolved.deletedLocalKeys.contains(local.id)) continue;
                seenIds.add(local.id);
                final pulled = pulledMap[local.id];
                if (pulled != null) {
                  final h = pulled.payload['imageHash'] as String?;
                  finalItems.add(
                    CloudSyncCodecs.decodeInboxItem(
                      pulled.payload,
                      resolvedImagePath: h != null ? pathMap[h] : null,
                    ),
                  );
                } else {
                  finalItems.add(local);
                }
              }
              for (final d in resolved.pulledActive) {
                if (!seenIds.add(d.docKey)) continue;
                final h = d.payload['imageHash'] as String?;
                finalItems.insert(
                  0,
                  CloudSyncCodecs.decodeInboxItem(
                    d.payload,
                    resolvedImagePath: h != null ? pathMap[h] : null,
                  ),
                );
              }
              await service._library.applyInboxSyncOutcome(finalItems);
              nextDigests[scopeId] = resolved.nextDigests;
            };
      } else if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        nextDigests[scopeId] = resolved.nextDigests;
      }
    }
  }

  void _applyPreferencesScope() {
    // -------------------- C. 应用通用偏好 (preferences) --------------------
    if (ctx.preferences != null) {
      final pref = ctx.preferences!;
      final scopeId = CloudSyncScope.preferences.id;
      var pushed = 0;
      var pulled = 0;
      var hadSkippedRemote = false;

      if (pref.item != null) {
        final prefItem = pref.item!;
        final res = resolveFor(prefItem.diffItem);
        _recordedItemsFor(
          CloudSyncScope.preferences,
        ).add(prefItem.diffItem.copyWith(appliedResolution: res));
        if (res == CloudSyncResolution.skip) {
          if (prefItem.diffItem.isConflict) skippedConflicts++;
          if (pref.remoteDoc != null) hadSkippedRemote = true;
        } else if (res == CloudSyncResolution.keepLocal &&
            prefItem.autoMergedPayload != null &&
            prefItem.autoMergedNeedsLocalApply) {
          final mergedPayload = prefItem.autoMergedPayload!;
          final mergedWm = mergedPayload['watermarkConfig'];
          final mergedWmHash = mergedWm is Map
              ? (mergedWm['imageHash'] as String?)
              : null;
          final mergedWmExt = mergedWm is Map
              ? (mergedWm['imageExt'] as String?)
              : null;
          if (mergedWmHash != null &&
              mergedWmHash.length == 64 &&
              mergedWmHash != pref.wmHash) {
            neededDownloadBlobs.putIfAbsent(
              mergedWmHash,
              () => mergedWmExt ?? 'png',
            );
          } else if (pref.wmHash != null &&
              pref.wmPath != null &&
              mergedWmHash == pref.wmHash) {
            final wmHash = pref.wmHash!;
            final wmPath = pref.wmPath!;
            final wmExt = pref.wmExt ?? 'png';
            pendingUploadBlobs.putIfAbsent(
              wmHash,
              () => _PendingUploadBlobDescriptor(
                hash: wmHash,
                ext: wmExt,
                mimeType: CloudSyncService._mimeFromExt(wmExt),
                loadBytes: () async {
                  try {
                    final f = File(wmPath);
                    final stat = await f.stat();
                    if (stat.type != FileSystemEntityType.file ||
                        stat.size <= 0 ||
                        stat.size > CloudSyncService._maxBlobBytes) {
                      return null;
                    }
                    final bytes = await f.readAsBytes();
                    return bytes.isEmpty ? null : bytes;
                  } catch (error, stackTrace) {
                    DiagnosticLogger.logError(
                      scope: 'CloudSyncApplyScopes',
                      operation: 'readWatermarkForUpload',
                      error: error,
                      stackTrace: stackTrace,
                    );
                    return null;
                  }
                },
              ),
            );
          }
          final pushTs = _ensurePushTimestampBeatsRemote(
            nowUtc,
            pref.remoteDoc?.updatedAt,
          );
          pendingPushDocs[scopeId] = [
            CloudSyncDocumentRecord(
              docKey: 'main',
              payload: mergedPayload,
              blobHashes: mergedWmHash != null && mergedWmHash.length == 64
                  ? [mergedWmHash]
                  : const [],
              updatedAt: pushTs,
            ),
          ];
          configChanged = true;
          pushed = 1;
          pulled = 1;
          configPostDownloadApplies[CloudSyncScope
              .preferences] = (blobReader) async {
            String? savedWmPath;
            Uint8List? savedWmBytes;
            if (mergedWmHash != null && mergedWmHash.length == 64) {
              if (mergedWmHash == pref.wmHash && pref.wmPath != null) {
                savedWmPath = pref.wmPath;
                try {
                  final bytes = await File(pref.wmPath!).readAsBytes();
                  if (bytes.isNotEmpty) savedWmBytes = bytes;
                } catch (error, stackTrace) {
                  DiagnosticLogger.logError(
                    scope: 'CloudSyncApplyScopes',
                    operation: 'readLocalWatermarkBytes',
                    error: error,
                    stackTrace: stackTrace,
                  );
                }
              } else {
                final bytes = await blobReader.readBytes(mergedWmHash);
                if (bytes != null && bytes.isNotEmpty) {
                  final ext = CloudSyncService._detectExt(bytes, mergedWmExt);
                  savedWmPath = await service._saveSyncedBlobFile(
                    'watermark',
                    mergedWmHash,
                    ext,
                    bytes,
                  );
                  savedWmBytes = bytes;
                }
              }
            }
            workingConfig = CloudSyncCodecs.applySyncedPreferences(
              workingConfig,
              mergedPayload,
              resolvedWatermarkImagePath: savedWmPath,
              resolvedWatermarkImageBytes: savedWmBytes,
            );
            nextDigests[scopeId] = {
              'main': CloudSyncCodecs.stableJsonDigest(mergedPayload),
            };
            nextUpdatedAt['$scopeId:main'] = pushTs.toIso8601String();
            recordBaseDocPayload(scopeId, 'main', mergedPayload);
          };
        } else if (res == CloudSyncResolution.keepLocal) {
          final pushTs = _ensurePushTimestampBeatsRemote(
            nowUtc,
            pref.remoteDoc?.updatedAt,
          );
          pendingPushDocs[scopeId] = [
            CloudSyncDocumentRecord(
              docKey: 'main',
              payload: pref.localPayload,
              blobHashes: pref.wmHash != null ? [pref.wmHash!] : const [],
              updatedAt: pushTs,
            ),
          ];
          if (pref.wmHash != null && pref.wmPath != null) {
            final wmHash = pref.wmHash!;
            final wmPath = pref.wmPath!;
            final wmExt = pref.wmExt ?? 'png';
            pendingUploadBlobs.putIfAbsent(
              wmHash,
              () => _PendingUploadBlobDescriptor(
                hash: wmHash,
                ext: wmExt,
                mimeType: CloudSyncService._mimeFromExt(wmExt),
                loadBytes: () async {
                  try {
                    final f = File(wmPath);
                    final stat = await f.stat();
                    if (stat.type != FileSystemEntityType.file ||
                        stat.size <= 0 ||
                        stat.size > CloudSyncService._maxBlobBytes) {
                      return null;
                    }
                    final bytes = await f.readAsBytes();
                    return bytes.isEmpty ? null : bytes;
                  } catch (error, stackTrace) {
                    DiagnosticLogger.logError(
                      scope: 'CloudSyncApplyScopes',
                      operation: 'readWatermarkForUpload',
                      error: error,
                      stackTrace: stackTrace,
                    );
                    return null;
                  }
                },
              ),
            );
          }
          nextDigests[scopeId] = {'main': pref.localDigest};
          nextUpdatedAt['$scopeId:main'] = pushTs.toIso8601String();
          recordBaseDocPayload(scopeId, 'main', pref.localPayload);
          pushed = 1;
        } else if (res == CloudSyncResolution.keepRemote &&
            pref.remoteDoc != null &&
            !pref.remoteDoc!.isDeleted) {
          final remoteDoc = pref.remoteDoc!;
          final watermarkConfig = remoteDoc.payload['watermarkConfig'];
          final remoteWmHash = watermarkConfig is Map<Object?, Object?>
              ? watermarkConfig['imageHash'] as String?
              : null;
          final remoteWmExt = watermarkConfig is Map<Object?, Object?>
              ? watermarkConfig['imageExt'] as String?
              : null;
          if (remoteWmHash != null &&
              remoteWmHash.length == 64 &&
              remoteWmHash != pref.wmHash) {
            neededDownloadBlobs.putIfAbsent(
              remoteWmHash,
              () => remoteWmExt ?? 'png',
            );
          }
          configChanged = true;
          pulled = 1;
          configPostDownloadApplies[CloudSyncScope
              .preferences] = (blobReader) async {
            String? savedWmPath;
            Uint8List? savedWmBytes;
            if (remoteWmHash != null && remoteWmHash.length == 64) {
              if (remoteWmHash == pref.wmHash && pref.wmPath != null) {
                savedWmPath = pref.wmPath;
                try {
                  final bytes = await File(pref.wmPath!).readAsBytes();
                  if (bytes.isNotEmpty) savedWmBytes = bytes;
                } catch (error, stackTrace) {
                  DiagnosticLogger.logError(
                    scope: 'CloudSyncApplyScopes',
                    operation: 'readLocalWatermarkBytes',
                    error: error,
                    stackTrace: stackTrace,
                  );
                }
              } else {
                final bytes = await blobReader.readBytes(remoteWmHash);
                if (bytes != null && bytes.isNotEmpty) {
                  final ext = CloudSyncService._detectExt(bytes, remoteWmExt);
                  savedWmPath = await service._saveSyncedBlobFile(
                    'watermark',
                    remoteWmHash,
                    ext,
                    bytes,
                  );
                  savedWmBytes = bytes;
                }
              }
            }
            workingConfig = CloudSyncCodecs.applySyncedPreferences(
              workingConfig,
              remoteDoc.payload,
              resolvedWatermarkImagePath: savedWmPath,
              resolvedWatermarkImageBytes: savedWmBytes,
            );
            nextDigests[scopeId] = {
              'main': CloudSyncCodecs.stableJsonDigest(remoteDoc.payload),
            };
            nextUpdatedAt['$scopeId:main'] = remoteDoc.updatedAt
                .toIso8601String();
            recordBaseDocPayload(scopeId, 'main', remoteDoc.payload);
          };
        }
      } else {
        recordBaseDocPayload(scopeId, 'main', pref.localPayload);
      }
      if (!hadSkippedRemote) nextRevisions[scopeId] = pref.remoteRev;
      scopeSummaries[CloudSyncScope.preferences] = CloudSyncScopeSummary(
        scope: CloudSyncScope.preferences,
        pushed: pushed,
        pulled: pulled,
        revision: hadSkippedRemote ? (pref.prevCursor ?? 0) : pref.remoteRev,
        unchanged: pushed == 0 && pulled == 0,
      );
    }
  }

  Future<void> _applyAgentBundleScope() async {
    // -------------------- D. 应用 Agent 预设 / 工具 / 技能包 (agent_bundle) --------------------
    if (ctx.agentBundle != null) {
      final ab = ctx.agentBundle!;
      final scopeId = CloudSyncScope.agentBundle.id;
      final skillPkgSvc = adapter.skillPackageService;
      final resolved = service._resolveDocScope(
        scope: ab,
        mode: mode,
        nowUtc: nowUtc,
        resolveFor: resolveFor,
        recordedItems: _recordedItemsFor(CloudSyncScope.agentBundle),
        onSkippedConflict: () => skippedConflicts++,
      );

      nextSkillResourceFingerprints =
          Map<String, SkillResourceFingerprint>.from(
            ab.skillResourceFingerprints,
          );

      // 维护 Agent 套件 3-Way 祖先基线
      if (mode != PromptLibrarySyncMode.forcePull) {
        for (final entry in ab.localDocs.entries) {
          final hasItem = ab.items.any((i) => i.docKey == entry.key);
          if (!hasItem) {
            recordBaseDocPayload(scopeId, entry.key, entry.value.payload);
          }
        }
      }
      for (final d in resolved.toPush) {
        if (d.isDeleted) {
          removeBaseDocPayload(scopeId, d.docKey);
        } else {
          recordBaseDocPayload(scopeId, d.docKey, d.payload);
        }
      }
      for (final delKey in resolved.deletedLocalKeys) {
        removeBaseDocPayload(scopeId, delKey);
      }

      if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        pendingPushDocs[scopeId] = resolved.toPush;
        for (final d in resolved.toPush) {
          nextUpdatedAt['$scopeId:${d.docKey}'] = d.updatedAt.toIso8601String();
          for (final h in d.blobHashes) {
            if (pendingUploadBlobs.containsKey(h)) continue;
            final blob = ab.localBlobs[h];
            if (blob != null) {
              pendingUploadBlobs[h] = _PendingUploadBlobDescriptor(
                hash: blob.hash,
                ext: blob.ext,
                mimeType: blob.mimeType,
                loadBytes: () async => blob.bytes,
              );
              continue;
            }
            final src = ab.skillResourceSourcesByHash[h];
            if (src != null && skillPkgSvc != null) {
              pendingUploadBlobs[h] = _PendingUploadBlobDescriptor(
                hash: h,
                ext: src.ext,
                mimeType: CloudSyncService._mimeFromExt(src.ext),
                loadBytes: () async {
                  try {
                    final bytes = await skillPkgSvc.readResource(
                      src.skill,
                      src.relPath,
                    );
                    if (bytes.isEmpty ||
                        bytes.length > CloudSyncService._maxBlobBytes) {
                      return null;
                    }
                    return bytes;
                  } catch (error, stackTrace) {
                    DiagnosticLogger.logError(
                      scope: 'CloudSyncApplyScopes',
                      operation: 'readSkillResourceForUpload',
                      error: error,
                      stackTrace: stackTrace,
                    );
                    return null;
                  }
                },
              );
            }
          }
        }
      }
      for (final doc in resolved.pulledActive) {
        if (!doc.docKey.startsWith('skill:')) continue;
        for (final h in doc.blobHashes) {
          if (!ab.localBlobs.containsKey(h) &&
              !ab.skillResourceSourcesByHash.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(h, () => 'bin');
          }
        }
      }

      if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ab.remoteRev;
      nextTombstones[scopeId] = resolved.nextTombstones;
      nextDigests[scopeId] = resolved.nextDigests;

      void summarize({int skipped = 0}) {
        final pulled = resolved.pulledActive.length - skipped;
        scopeSummaries[CloudSyncScope.agentBundle] = CloudSyncScopeSummary(
          scope: CloudSyncScope.agentBundle,
          pushed: resolved.pushedActiveCount,
          pulled: pulled,
          deletedLocal: resolved.deletedLocalKeys.length,
          deletedRemote: resolved.deletedRemoteCount,
          revision:
              resolved.hadSkippedRemote ||
                  skipped > 0 ||
                  ctx.deferredSkillKeys.isNotEmpty
              ? (ab.prevCursor ?? 0)
              : ab.remoteRev,
          unchanged:
              pulled == 0 &&
              resolved.toPush.isEmpty &&
              resolved.deletedLocalKeys.isEmpty,
        );
      }

      summarize();

      if (resolved.pulledActive.isNotEmpty ||
          resolved.deletedLocalKeys.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePull) {
        configPostDownloadApplies[CloudSyncScope
            .agentBundle] = (blobReader) async {
          final customPresetsMap = <String, AgentPreset>{
            for (final pItem in workingConfig.presets)
              if (!pItem.isBuiltin &&
                  !resolved.deletedLocalKeys.contains('preset:${pItem.id}'))
                pItem.id: pItem,
          };
          final customToolsMap = <String, CustomAgentTool>{
            for (final tItem in workingConfig.customTools)
              if (!resolved.deletedLocalKeys.contains('tool:${tItem.name}'))
                tItem.name: tItem,
          };
          final customSkillsMap = <String, Skill>{
            for (final sItem in workingConfig.customSkills)
              if (!sItem.isBuiltin &&
                  !resolved.deletedLocalKeys.contains('skill:${sItem.id}'))
                sItem.id: sItem,
          };

          final skippedSkills = <String>{};
          for (final doc in resolved.pulledActive) {
            if (doc.docKey.startsWith('preset:')) {
              try {
                final parsed = AgentPreset.fromJson(
                  doc.payload,
                ).copyWith(isBuiltin: false);
                customPresetsMap[parsed.id] = parsed;
              } catch (error, stackTrace) {
                DiagnosticLogger.logError(
                  scope: 'CloudSyncApplyScopes',
                  operation: 'decodePulledAgentPreset',
                  error: error,
                  stackTrace: stackTrace,
                );
              }
            } else if (doc.docKey.startsWith('tool:')) {
              try {
                final parsed = CloudSyncCodecs.decodeCustomToolDoc(doc.payload);
                customToolsMap[parsed.name] = parsed;
              } catch (error, stackTrace) {
                DiagnosticLogger.logError(
                  scope: 'CloudSyncApplyScopes',
                  operation: 'decodePulledCustomTool',
                  error: error,
                  stackTrace: stackTrace,
                );
              }
            } else if (doc.docKey.startsWith('skill:')) {
              Skill? skill;
              try {
                skill = await _installPulledSkill(
                  doc,
                  ab,
                  blobReader,
                  skillPkgSvc,
                );
              } catch (error, stackTrace) {
                DiagnosticLogger.logError(
                  scope: 'CloudSyncApplyScopes',
                  operation: 'applyPulledCustomSkill',
                  error: error,
                  stackTrace: stackTrace,
                );
              }
              if (skill == null) {
                skippedSkills.add(doc.docKey);
                warnings.add(
                  '${doc.payload['name'] ?? doc.docKey} · ${SkillPackageService.missingPackageError.message}',
                );
                continue;
              }
              // 配置尚未提交，旧包还可能是其他资源的读取源。由启动时的孤儿清理统一回收。
              customSkillsMap[skill.id] = skill;
            }
            nextUpdatedAt['$scopeId:${doc.docKey}'] = doc.updatedAt
                .toIso8601String();
            recordBaseDocPayload(scopeId, doc.docKey, doc.payload);
          }

          if (skippedSkills.isNotEmpty) {
            // 下载不完整时保留原摘要和游标，下次同步仍能拿到这份文档。
            nextRevisions[scopeId] = ab.prevCursor ?? 0;
            for (final key in skippedSkills) {
              resolved.nextDigests.remove(key);
              if (ab.prevDigests[key] case final previous?) {
                resolved.nextDigests[key] = previous;
              }
            }
            for (var i = 0; i < recordedItems.length; i++) {
              final item = recordedItems[i];
              if (item.scope == ab.scope &&
                  skippedSkills.contains(item.itemKey)) {
                recordedItems[i] = item.copyWith(
                  appliedResolution: CloudSyncResolution.skip,
                );
              }
            }
            summarize(skipped: skippedSkills.length);
            if (skippedSkills.length == resolved.pulledActive.length &&
                resolved.deletedLocalKeys.isEmpty) {
              return;
            }
          }

          configChanged = true;
          final mergedPresets = CloudSyncCodecs.mergeCustomPresets(
            currentPresets: workingConfig.presets,
            incomingCustomPresets: customPresetsMap.values.toList(
              growable: false,
            ),
          );
          final activePresetValid = mergedPresets.any(
            (p) => p.id == workingConfig.activePresetId,
          );
          workingConfig = workingConfig.copyWith(
            presets: mergedPresets,
            activePresetId: activePresetValid
                ? workingConfig.activePresetId
                : mergedPresets.first.id,
            customTools: customToolsMap.values.toList(growable: false),
            customSkills: customSkillsMap.values.toList(growable: false),
          );
        };
      }
    }
  }

  Future<Skill?> _installPulledSkill(
    CloudSyncDocumentRecord doc,
    _PreparedDocScope ab,
    _SyncBlobReader blobReader,
    SkillPackageService? packages,
  ) async {
    final (:skill, :resourceBlobHashes) = CloudSyncCodecs.decodeCustomSkillDoc(
      doc.payload,
    );
    if (!skill.resourcePaths.every(resourceBlobHashes.containsKey)) return null;
    if (resourceBlobHashes.isEmpty) return skill;
    if (packages == null) return null;
    final files = <String, Uint8List>{};
    for (final entry in resourceBlobHashes.entries) {
      final hash = entry.value;
      if (hash == _emptySkillResourceHash) {
        files[entry.key] = Uint8List(0);
        continue;
      }
      var bytes =
          await blobReader.readBytes(hash) ?? ab.localBlobs[hash]?.bytes;
      final src = ab.skillResourceSourcesByHash[hash];
      if (bytes == null && src != null) {
        bytes = await packages.readResource(src.skill, src.relPath);
      }
      if (bytes == null) return null;
      files[entry.key] = bytes;
    }
    return packages.install(SkillPackage(skill: skill, files: files), skill);
  }

  Future<void> _applyUsageLedgerScope() async {
    // -------------------- E. 应用账单账本 (usage_ledger) --------------------
    if (ctx.usageLedger != null && adapter.usageLedger != null) {
      final ul = ctx.usageLedger!;
      final scopeId = CloudSyncScope.usageLedger.id;
      final ledger = adapter.usageLedger!;
      final inlineToMerge = <String, Map<String, dynamic>>{};
      final remoteBlobDocs = <String, CloudSyncDocumentRecord>{};
      final monthsToPush = <String>{};
      var hadSkippedRemote = false;

      final scopeRecorded = _recordedItemsFor(CloudSyncScope.usageLedger);
      final scopeWarnings = _warningsFor(CloudSyncScope.usageLedger);
      final skippedMonths = <String>{};
      for (final mItem in ul.items) {
        final res = resolveFor(mItem.diffItem);
        scopeRecorded.add(mItem.diffItem.copyWith(appliedResolution: res));
        if (res == CloudSyncResolution.skip) {
          skippedMonths.add(mItem.month);
          if (mItem.remoteInlineBucket != null || mItem.remoteBlobDoc != null) {
            hadSkippedRemote = true;
          }
          continue;
        }
        if (res == CloudSyncResolution.keepRemote ||
            mode == PromptLibrarySyncMode.merge) {
          if (mItem.remoteInlineBucket != null) {
            inlineToMerge[mItem.month] = mItem.remoteInlineBucket!;
          }
          if (mItem.remoteBlobDoc != null) {
            remoteBlobDocs[mItem.month] = mItem.remoteBlobDoc!;
            final h =
                mItem.remoteBlobDoc!.payload['archiveBlobHash'] as String?;
            if (h != null && h.length == 64) {
              neededDownloadBlobs.putIfAbsent(h, () => 'gz');
            }
          }
        }
        if (res == CloudSyncResolution.keepLocal ||
            (mode == PromptLibrarySyncMode.merge &&
                mItem.needsPushAfterMerge)) {
          monthsToPush.add(mItem.month);
        }
      }

      var pulledRecords = 0;
      Map<String, Map<String, dynamic>> mergedBuckets;
      if (mode == PromptLibrarySyncMode.forcePush) {
        mergedBuckets = ul.localBuckets;
      } else if (inlineToMerge.isNotEmpty ||
          (mode == PromptLibrarySyncMode.forcePull && remoteBlobDocs.isEmpty)) {
        // 阶段一仅在内存中预演合并结果，避免并发阶段直接写盘留下部分落盘副作用
        final previewed = await ledger.previewMergeMonthlyBucketsAsync(
          inlineToMerge,
          replaceAll: mode == PromptLibrarySyncMode.forcePull,
        );
        pulledRecords = previewed.changes;
        mergedBuckets = previewed.buckets;
      } else {
        mergedBuckets = ledger.exportMonthlyBuckets();
      }
      final toPushMonths = <CloudSyncDocumentRecord>[];
      final nextMonthDigests = Map<String, String>.from(ul.prevDigests);
      final bucketDigests = await CloudSyncCodecs.stableJsonDigestBatchAsync({
        for (final entry in mergedBuckets.entries) entry.key: entry.value,
      });

      for (final entry in mergedBuckets.entries) {
        final key = 'month:${entry.key}';
        final digest = bucketDigests[entry.key]!;
        final wasSkipped = skippedMonths.contains(entry.key);
        if (!wasSkipped) nextMonthDigests[key] = digest;
        if (mode == PromptLibrarySyncMode.forcePull) continue;
        if (mode == PromptLibrarySyncMode.forcePush ||
            monthsToPush.contains(entry.key)) {
          final rawJson = await jsonEncodeIsolated(entry.value);
          final rawLen = utf8.encode(rawJson).length;
          if (rawLen <= CloudSyncService._inlineLedgerLimitBytes) {
            toPushMonths.add(
              CloudSyncDocumentRecord(
                docKey: key,
                payload: entry.value,
                updatedAt: nowUtc,
              ),
            );
          } else {
            final gzBytes = await CloudSyncCodecs.gzipJsonAsync(entry.value);
            if (gzBytes.length > CloudSyncService._maxBlobBytes) {
              scopeWarnings.add('账单月份 ${entry.key} 压缩后超过 8 MiB，已跳过云同步');
              continue;
            }
            final gzHash = await CloudSyncCodecs.sha256BytesAsync(gzBytes);
            await _spillUploadBlob(
              hash: gzHash,
              bytes: gzBytes,
              ext: 'gz',
              mimeType: 'application/gzip',
            );
            toPushMonths.add(
              CloudSyncDocumentRecord(
                docKey: key,
                payload: {
                  'month': entry.key,
                  'inline': false,
                  'archiveBlobHash': gzHash,
                  'contentDigest': digest,
                },
                blobHashes: [gzHash],
                updatedAt: nowUtc,
              ),
            );
          }
        }
      }
      if (toPushMonths.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
        pendingPushDocs[scopeId] = toPushMonths;
      }

      final needsLedgerLocalApply =
          inlineToMerge.isNotEmpty ||
          remoteBlobDocs.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePull;
      if (needsLedgerLocalApply) {
        if (pulledRecords > 0 ||
            remoteBlobDocs.isNotEmpty ||
            mode == PromptLibrarySyncMode.forcePull) {
          ledgerChanged = true;
        }
        nonConfigPostDownloadApplies[CloudSyncScope
            .usageLedger] = (blobReader) async {
          final unpackedBuckets = <String, Map<String, dynamic>>{};
          for (final entry in remoteBlobDocs.entries) {
            final archHash = entry.value.payload['archiveBlobHash'] as String?;
            final gzBytes = archHash != null
                ? await blobReader.readBytes(archHash)
                : null;
            if (gzBytes == null) continue;
            final unpacked = await CloudSyncCodecs.gunzipJsonAsync(gzBytes);
            if (unpacked != null) {
              unpackedBuckets[entry.key] = unpacked;
            }
          }
          if (inlineToMerge.isNotEmpty ||
              unpackedBuckets.isNotEmpty ||
              mode == PromptLibrarySyncMode.forcePull) {
            await ledger.mergeMonthlyBuckets({
              ...inlineToMerge,
              ...unpackedBuckets,
            }, replaceAll: mode == PromptLibrarySyncMode.forcePull);
            if (unpackedBuckets.isNotEmpty ||
                (remoteBlobDocs.isNotEmpty &&
                    mode == PromptLibrarySyncMode.forcePull)) {
              final finalBuckets = ledger.exportMonthlyBuckets();
              final finalDigests =
                  await CloudSyncCodecs.stableJsonDigestBatchAsync({
                    for (final e in finalBuckets.entries)
                      'month:${e.key}': e.value,
                  });
              nextDigests[scopeId] = finalDigests;
            }
          }
        };
      }

      if (!hadSkippedRemote) nextRevisions[scopeId] = ul.remoteRev;
      nextDigests[scopeId] = nextMonthDigests;
      final pulledMonthsCount =
          (pulledRecords > 0 ? inlineToMerge.length : 0) +
          remoteBlobDocs.length;
      scopeSummaries[CloudSyncScope.usageLedger] = CloudSyncScopeSummary(
        scope: CloudSyncScope.usageLedger,
        pushed: toPushMonths.length,
        pulled: pulledMonthsCount,
        revision: hadSkippedRemote ? (ul.prevCursor ?? 0) : ul.remoteRev,
        unchanged: toPushMonths.isEmpty && pulledMonthsCount == 0,
      );
    }
  }
}
