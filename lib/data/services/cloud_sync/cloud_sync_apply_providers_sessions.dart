part of '../cloud_sync_service.dart';

/// 阶段二作用域应用：供应商档案与 E2EE 密钥 / 会话历史 / 向量缓存
extension _ApplyPlanProviderSessionScopesExt on _ApplyPlanRunner {
  Future<void> _applyProviderProfilesScope() async {
    // -------------------- F. 应用供应商/MCP/语义搜索 + E2EE 逐槽位密钥 (provider_profiles) --------------------
    if (ctx.providerProfiles != null) {
      final pp = ctx.providerProfiles!;
      final scopeId = CloudSyncScope.providerProfiles.id;
      final docsToPush = <CloudSyncDocumentRecord>[];
      final pulledProviders = <String, Map<String, dynamic>>{};
      final deletedProviderIds = <String>{};
      final pulledHttpMcp = <String, Map<String, dynamic>>{};
      final deletedMcpIds = <String>{};
      Map<String, dynamic>? pulledSemantic;
      Map<String, dynamic>? pulledSelection;

      var pushedCount = 0;
      var pulledCount = 0;
      var deletedLocalCount = 0;
      var deletedRemoteCount = 0;
      var hadSkippedRemote = false;

      final nextScopeDigests = Map<String, String>.from(pp.prevDigests)
        ..remove(CloudSyncCodecs.legacyProfilesDocKey);
      final nextScopeTombs = Map<String, DateTime>.from(pp.baseTombstones)
        ..addAll(pp.passiveRemoteTombstones);

      // 对未变更项保持最新摘要基线（避免新迁移设备重复推送）
      if (mode != PromptLibrarySyncMode.forcePull) {
        for (final entry in pp.currentDigests.entries) {
          final hasPendingDiff = pp.profileItems.any(
            (i) => i.docKey == entry.key,
          );
          if (!hasPendingDiff) {
            nextScopeDigests[entry.key] = entry.value;
          }
        }
      }

      // 1) 逐项应用供应商/MCP/语义搜索/激活选择
      for (final item in pp.profileItems) {
        final res = resolveFor(item.diffItem);
        recordedItems.add(item.diffItem.copyWith(appliedResolution: res));
        if (res == CloudSyncResolution.skip) {
          if (item.diffItem.isConflict) skippedConflicts++;
          if (item.remoteDoc != null) hadSkippedRemote = true;
          continue;
        }
        if (res == CloudSyncResolution.keepLocal) {
          if (item.localDoc != null) {
            final pushTs = _ensurePushTimestampBeatsRemote(
              nowUtc,
              item.remoteDoc?.effectiveTimestamp,
            );
            docsToPush.add(
              CloudSyncDocumentRecord(
                docKey: item.docKey,
                payload: item.localDoc!.payload,
                updatedAt: pushTs,
              ),
            );
            pushedCount++;
            nextScopeTombs.remove(item.docKey);
            if (item.localDigest != null) {
              nextScopeDigests[item.docKey] = item.localDigest!;
            }
            nextUpdatedAt['$scopeId:${item.docKey}'] = pushTs
                .toIso8601String();
          } else {
            final delTs = _ensurePushTimestampBeatsRemote(
              item.localTombstone ?? nowUtc,
              item.remoteDoc?.effectiveTimestamp,
            );
            docsToPush.add(
              CloudSyncDocumentRecord.tombstone(
                docKey: item.docKey,
                deletedAt: delTs,
              ),
            );
            deletedRemoteCount++;
            nextScopeTombs[item.docKey] = delTs;
            nextScopeDigests.remove(item.docKey);
          }
        } else {
          // keepRemote
          final remote = item.remoteDoc;
          if (remote != null && !remote.isDeleted) {
            pulledCount++;
            nextScopeTombs.remove(item.docKey);
            nextScopeDigests[item.docKey] = CloudSyncCodecs.stableJsonDigest(
              remote.payload,
            );
            nextUpdatedAt['$scopeId:${item.docKey}'] = remote.updatedAt
                .toIso8601String();
            if (item.docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
              pulledProviders[item.docKey.substring(
                CloudSyncCodecs.llmProviderDocPrefix.length,
              )] = remote.payload;
            } else if (item.docKey.startsWith(
              CloudSyncCodecs.mcpHttpDocPrefix,
            )) {
              pulledHttpMcp[item.docKey.substring(
                CloudSyncCodecs.mcpHttpDocPrefix.length,
              )] = remote.payload;
            } else if (item.docKey == CloudSyncCodecs.semanticSearchDocKey) {
              pulledSemantic = remote.payload;
            } else if (item.docKey ==
                CloudSyncCodecs.providerSelectionDocKey) {
              pulledSelection = remote.payload;
            }
          } else {
            deletedLocalCount++;
            if (remote?.deletedAt != null) {
              nextScopeTombs[item.docKey] = remote!.deletedAt!;
            }
            nextScopeDigests.remove(item.docKey);
            if (item.docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
              deletedProviderIds.add(
                item.docKey.substring(
                  CloudSyncCodecs.llmProviderDocPrefix.length,
                ),
              );
            } else if (item.docKey.startsWith(
              CloudSyncCodecs.mcpHttpDocPrefix,
            )) {
              deletedMcpIds.add(
                item.docKey.substring(
                  CloudSyncCodecs.mcpHttpDocPrefix.length,
                ),
              );
            }
          }
        }
      }

      // 若是 forcePush 且存在未改动的本地细粒度文档，同样全部纳入推送
      if (mode == PromptLibrarySyncMode.forcePush) {
        final pushedKeys = {for (final d in docsToPush) d.docKey};
        for (final entry in pp.localDocs.entries) {
          if (pushedKeys.contains(entry.key)) continue;
          docsToPush.add(
            CloudSyncDocumentRecord(
              docKey: entry.key,
              payload: entry.value.payload,
              updatedAt: nowUtc,
            ),
          );
          nextScopeDigests[entry.key] = pp.currentDigests[entry.key]!;
          pushedCount++;
        }
      }

      // 2) E2EE 逐槽位密钥双向合并与冲突裁决（绝不因空远端值擦除本地密钥）
      final finalLocalSlots = Map<String, String>.from(pp.localSecretSlots);
      final mergedRemoteSlots = Map<String, String>.from(pp.remoteSecretSlots);
      var localSecretsChanged = false;
      var remoteSecretsChanged = false;

      if (pp.e2eeEnabled) {
        for (final sItem in pp.secretItems) {
          final res = resolveFor(sItem.diffItem);
          recordedItems.add(sItem.diffItem.copyWith(appliedResolution: res));
          if (res == CloudSyncResolution.skip) {
            if (sItem.diffItem.isConflict) skippedConflicts++;
            if (sItem.remoteValue != null) hadSkippedRemote = true;
            continue;
          }
          if (res == CloudSyncResolution.keepLocal) {
            if (sItem.localValue != null && sItem.localValue!.isNotEmpty) {
              mergedRemoteSlots[sItem.slotKey] = sItem.localValue!;
              nextScopeDigests['secret_slot:${sItem.slotKey}'] =
                  CloudSyncCodecs.stableJsonDigest(sItem.localValue);
            } else {
              mergedRemoteSlots.remove(sItem.slotKey);
              nextScopeDigests.remove('secret_slot:${sItem.slotKey}');
            }
            remoteSecretsChanged = true;
            pushedCount++;
          } else {
            // keepRemote
            if (sItem.remoteValue != null && sItem.remoteValue!.isNotEmpty) {
              finalLocalSlots[sItem.slotKey] = sItem.remoteValue!;
              nextScopeDigests['secret_slot:${sItem.slotKey}'] =
                  CloudSyncCodecs.stableJsonDigest(sItem.remoteValue);
              localSecretsChanged = true;
              pulledCount++;
            } else {
              finalLocalSlots.remove(sItem.slotKey);
              nextScopeDigests.remove('secret_slot:${sItem.slotKey}');
              localSecretsChanged = true;
              deletedLocalCount++;
            }
          }
        }

        // 将未发生变化的共同密钥也写入摘要基线
        for (final entry in finalLocalSlots.entries) {
          final hasItem = pp.secretItems.any((i) => i.slotKey == entry.key);
          if (!hasItem && pp.remoteSecretSlots[entry.key] == entry.value) {
            nextScopeDigests['secret_slot:${entry.key}'] =
                CloudSyncCodecs.stableJsonDigest(entry.value);
          }
        }

        if (remoteSecretsChanged ||
            (mode == PromptLibrarySyncMode.forcePush &&
                finalLocalSlots.isNotEmpty)) {
          final bundleToPush = CloudSyncCodecs.buildSecretsBundleFromSlots(
            mode == PromptLibrarySyncMode.forcePush
                ? finalLocalSlots
                : mergedRemoteSlots,
          );
          final encrypted = CloudSyncCrypto.encryptJson(
            bundleToPush,
            passphrase: config.e2eePassphrase,
          );
          final pushTs = _ensurePushTimestampBeatsRemote(
            nowUtc,
            pp.remoteSecretsDoc?.updatedAt,
          );
          docsToPush.add(
            CloudSyncDocumentRecord(
              docKey: CloudSyncCodecs.secretsE2eeDocKey,
              payload: encrypted,
              updatedAt: pushTs,
            ),
          );
          nextScopeDigests[CloudSyncCodecs.secretsE2eeDocKey] =
              CloudSyncCodecs.stableJsonDigest(bundleToPush);
          nextUpdatedAt['$scopeId:${CloudSyncCodecs.secretsE2eeDocKey}'] =
              pushTs.toIso8601String();
        }
      }

      final needsProfileLocalApply =
          pulledProviders.isNotEmpty ||
          deletedProviderIds.isNotEmpty ||
          pulledHttpMcp.isNotEmpty ||
          deletedMcpIds.isNotEmpty ||
          pulledSemantic != null ||
          pulledSelection != null ||
          localSecretsChanged;

      if (needsProfileLocalApply) {
        configChanged = true;
        postDownloadApplies.add((_) async {
          if (pulledProviders.isNotEmpty ||
              deletedProviderIds.isNotEmpty ||
              pulledHttpMcp.isNotEmpty ||
              deletedMcpIds.isNotEmpty ||
              pulledSemantic != null ||
              pulledSelection != null) {
            workingConfig = CloudSyncCodecs.applyGranularProviderProfiles(
              workingConfig,
              pulledProviders: pulledProviders,
              deletedProviderIds: deletedProviderIds,
              pulledHttpMcp: pulledHttpMcp,
              deletedMcpIds: deletedMcpIds,
              pulledSemanticSearch: pulledSemantic,
              pulledSelection: pulledSelection,
              replaceAll: mode == PromptLibrarySyncMode.forcePull,
            );
          }
          if (localSecretsChanged) {
            workingConfig = CloudSyncCodecs.applySecretsBundle(
              workingConfig,
              CloudSyncCodecs.buildSecretsBundleFromSlots(finalLocalSlots),
            );
          }
        });
      }

      if (docsToPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
        pendingPushDocs[scopeId] = docsToPush;
      }
      if (!hadSkippedRemote) nextRevisions[scopeId] = pp.remoteRev;
      nextTombstones[scopeId] = nextScopeTombs;
      nextDigests[scopeId] = nextScopeDigests;
      scopeSummaries[CloudSyncScope.providerProfiles] = CloudSyncScopeSummary(
        scope: CloudSyncScope.providerProfiles,
        pushed: pushedCount,
        pulled: pulledCount,
        deletedLocal: deletedLocalCount,
        deletedRemote: deletedRemoteCount,
        revision: hadSkippedRemote ? (pp.prevCursor ?? 0) : pp.remoteRev,
        unchanged:
            pushedCount == 0 &&
            pulledCount == 0 &&
            deletedLocalCount == 0 &&
            deletedRemoteCount == 0,
      );
    }


  }

  Future<void> _applySessionsScope() async {
    // -------------------- G. 应用会话历史 (sessions) --------------------
    if (ctx.sessions != null && adapter.sessionLog != null) {
      final ss = ctx.sessions!;
      final scopeId = CloudSyncScope.sessions.id;
      final sessionLog = adapter.sessionLog!;
      final resolved = service._resolveDocScope(
        scope: ss,
        mode: mode,
        nowUtc: nowUtc,
        resolveFor: resolveFor,
        recordedItems: recordedItems,
        onSkippedConflict: () => skippedConflicts++,
      );

      if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        pendingPushDocs[scopeId] = resolved.toPush;
        for (final d in resolved.toPush) {
          for (final h in d.blobHashes) {
            final blob = ss.localBlobs[h];
            if (blob != null) pendingUploadBlobs[h] = blob;
          }
        }
      }
      for (final doc in resolved.pulledActive) {
        for (final h in doc.blobHashes) {
          if (!ss.localBlobs.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(h, () => 'bin');
          }
        }
      }

      if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ss.remoteRev;
      nextTombstones[scopeId] = resolved.nextTombstones;
      scopeSummaries[CloudSyncScope.sessions] = CloudSyncScopeSummary(
        scope: CloudSyncScope.sessions,
        pushed: resolved.pushedActiveCount,
        pulled: resolved.pulledActive.length,
        deletedLocal: resolved.deletedLocalKeys.length,
        deletedRemote: resolved.deletedRemoteCount,
        revision: resolved.hadSkippedRemote ? (ss.prevCursor ?? 0) : ss.remoteRev,
        unchanged: resolved.isNoop,
      );

      if (resolved.pulledActive.isNotEmpty ||
          resolved.deletedLocalKeys.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePull) {
        sessionsChanged = true;
        postDownloadApplies.add((downloadedMap) async {
          if (resolved.deletedLocalKeys.isNotEmpty) {
            await sessionLog.deleteSessions(
              resolved.deletedLocalKeys.map(
                (delKey) => delKey.replaceFirst('session:', ''),
              ),
            );
          }
          final allBlobs = <String, Uint8List>{
            for (final e in ss.localBlobs.entries) e.key: e.value.bytes,
            ...downloadedMap,
          };
          for (final doc in resolved.pulledActive) {
            final sessionId =
                (doc.payload['sessionId'] as String?)?.trim() ??
                doc.docKey.replaceFirst('session:', '');
            if (!SessionLogService.isValidSessionId(sessionId)) continue;
            String? fileName = doc.payload['fileName'] as String?;
            String? jsonl;
            String? ctxJson;
            if (doc.payload['inline'] == true) {
              jsonl = doc.payload['jsonl'] as String?;
              ctxJson = doc.payload['contextJson'] as String?;
            } else {
              final archHash = doc.payload['archiveBlobHash'] as String?;
              final gzBytes = archHash != null ? allBlobs[archHash] : null;
              if (gzBytes != null) {
                final unpacked = CloudSyncCodecs.gunzipJson(gzBytes);
                if (unpacked != null) {
                  fileName ??= unpacked['fileName'] as String?;
                  jsonl = unpacked['jsonl'] as String?;
                  ctxJson = unpacked['contextJson'] as String?;
                }
              }
            }
            if (jsonl == null) continue;
            final restored = CloudSyncCodecs.restoreSessionImages(
              jsonl,
              allBlobs,
            );
            await sessionLog.importSessionFiles(
              sessionId: sessionId,
              fileName: fileName ?? '$sessionId.jsonl',
              jsonlContent: restored,
              contextJsonContent: ctxJson,
            );
          }
          nextDigests[scopeId] = resolved.nextDigests;
        });
      } else if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        nextDigests[scopeId] = resolved.nextDigests;
      }
    }


  }

  Future<void> _applyVectorsScope() async {
    // -------------------- H. 应用向量缓存 (library_vectors) --------------------
    if (ctx.libraryVectors != null && adapter.vectorService != null) {
      final lv = ctx.libraryVectors!;
      final scopeId = CloudSyncScope.libraryVectors.id;
      final vectorSvc = adapter.vectorService!;
      final resolved = service._resolveDocScope(
        scope: lv,
        mode: mode,
        nowUtc: nowUtc,
        resolveFor: resolveFor,
        recordedItems: recordedItems,
        onSkippedConflict: () => skippedConflicts++,
      );

      if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        pendingPushDocs[scopeId] = resolved.toPush;
        for (final d in resolved.toPush) {
          for (final h in d.blobHashes) {
            final blob = lv.localBlobs[h];
            if (blob != null) pendingUploadBlobs[h] = blob;
          }
        }
      }
      for (final doc in resolved.pulledActive) {
        final h = doc.payload['blobHash'] as String?;
        if (h != null && h.length == 64 && !lv.localBlobs.containsKey(h)) {
          neededDownloadBlobs.putIfAbsent(h, () => 'gz');
        }
      }

      if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = lv.remoteRev;
      nextTombstones[scopeId] = resolved.nextTombstones;
      scopeSummaries[CloudSyncScope.libraryVectors] = CloudSyncScopeSummary(
        scope: CloudSyncScope.libraryVectors,
        pushed: resolved.pushedActiveCount,
        pulled: resolved.pulledActive.length,
        revision: resolved.hadSkippedRemote ? (lv.prevCursor ?? 0) : lv.remoteRev,
        unchanged: resolved.isNoop,
      );

      if (resolved.pulledActive.isNotEmpty) {
        vectorsChanged = true;
        postDownloadApplies.add((downloadedMap) async {
          for (final doc in resolved.pulledActive) {
            final modelKey = doc.payload['modelKey'] as String? ?? '';
            final h = doc.payload['blobHash'] as String?;
            if (modelKey.isEmpty || h == null) continue;
            final gzBytes = downloadedMap[h] ?? lv.localBlobs[h]?.bytes;
            if (gzBytes == null) continue;
            final unpacked = CloudSyncCodecs.gunzipJson(gzBytes);
            final rawRecs = unpacked?['records'];
            if (rawRecs is! List) continue;
            final recs = [
              for (final r in rawRecs)
                if (r is Map) Map<String, dynamic>.from(r),
            ];
            await vectorSvc.importModelVectors(
              modelKey,
              recs,
              replaceModel: mode == PromptLibrarySyncMode.forcePull,
            );
          }
          nextDigests[scopeId] = resolved.nextDigests;
        });
      } else if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        nextDigests[scopeId] = resolved.nextDigests;
      }
    }


  }
}
