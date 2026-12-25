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

      // 对未变更项保持最新摘要与 3-Way 祖先基线（避免新迁移设备重复推送或缺少 base）
      final scopeRecorded = _recordedItemsFor(CloudSyncScope.providerProfiles);
      if (mode != PromptLibrarySyncMode.forcePull) {
        final profileItemKeys = <String>{
          for (final i in pp.profileItems) i.docKey,
        };
        for (final entry in pp.currentDigests.entries) {
          if (!profileItemKeys.contains(entry.key)) {
            nextScopeDigests[entry.key] = entry.value;
            final localDoc = pp.localDocs[entry.key];
            if (localDoc != null) {
              recordBaseDocPayload(scopeId, entry.key, localDoc.payload);
            }
          }
        }
      }

      void stagePulledPayload(String docKey, Map<String, dynamic> payload) {
        if (docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
          pulledProviders[docKey.substring(
                CloudSyncCodecs.llmProviderDocPrefix.length,
              )] =
              payload;
        } else if (docKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
          pulledHttpMcp[docKey.substring(
                CloudSyncCodecs.mcpHttpDocPrefix.length,
              )] =
              payload;
        } else if (docKey == CloudSyncCodecs.semanticSearchDocKey) {
          pulledSemantic = payload;
        } else if (docKey == CloudSyncCodecs.providerSelectionDocKey) {
          pulledSelection = payload;
        }
      }

      // 1) 逐项应用供应商/MCP/语义搜索/激活选择
      for (final item in pp.profileItems) {
        final res = resolveFor(item.diffItem);
        scopeRecorded.add(item.diffItem.copyWith(appliedResolution: res));
        if (res == CloudSyncResolution.skip) {
          if (item.diffItem.isConflict) skippedConflicts++;
          if (item.remoteDoc != null) hadSkippedRemote = true;
          continue;
        }
        if (res == CloudSyncResolution.keepLocal) {
          if (item.autoMergedPayload != null &&
              item.autoMergedNeedsLocalApply) {
            final mergedPayload = item.autoMergedPayload!;
            final pushTs = _ensurePushTimestampBeatsRemote(
              nowUtc,
              item.remoteDoc?.effectiveTimestamp,
            );
            docsToPush.add(
              CloudSyncDocumentRecord(
                docKey: item.docKey,
                payload: mergedPayload,
                updatedAt: pushTs,
              ),
            );
            stagePulledPayload(item.docKey, mergedPayload);
            pushedCount++;
            pulledCount++;
            nextScopeTombs.remove(item.docKey);
            nextScopeDigests[item.docKey] = CloudSyncCodecs.stableJsonDigest(
              mergedPayload,
            );
            nextUpdatedAt['$scopeId:${item.docKey}'] = pushTs.toIso8601String();
            recordBaseDocPayload(scopeId, item.docKey, mergedPayload);
          } else if (item.localDoc != null) {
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
            nextUpdatedAt['$scopeId:${item.docKey}'] = pushTs.toIso8601String();
            recordBaseDocPayload(scopeId, item.docKey, item.localDoc!.payload);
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
            removeBaseDocPayload(scopeId, item.docKey);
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
            recordBaseDocPayload(scopeId, item.docKey, remote.payload);
            stagePulledPayload(item.docKey, remote.payload);
          } else {
            deletedLocalCount++;
            if (remote?.deletedAt != null) {
              nextScopeTombs[item.docKey] = remote!.deletedAt!;
            }
            nextScopeDigests.remove(item.docKey);
            removeBaseDocPayload(scopeId, item.docKey);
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
                item.docKey.substring(CloudSyncCodecs.mcpHttpDocPrefix.length),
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
          recordBaseDocPayload(scopeId, entry.key, entry.value.payload);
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
          scopeRecorded.add(sItem.diffItem.copyWith(appliedResolution: res));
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
        final secretItemKeys = <String>{
          for (final i in pp.secretItems) i.slotKey,
        };
        for (final entry in finalLocalSlots.entries) {
          if (!secretItemKeys.contains(entry.key) &&
              pp.remoteSecretSlots[entry.key] == entry.value) {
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
          final encrypted = await CloudSyncCrypto.encryptJsonAsync(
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
        configPostDownloadApplies[CloudSyncScope.providerProfiles] = (_) async {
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
        };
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
      final scopeRecorded = _recordedItemsFor(CloudSyncScope.sessions);
      final scopeWarnings = _warningsFor(CloudSyncScope.sessions);
      final resolved = service._resolveDocScope(
        scope: ss,
        mode: mode,
        nowUtc: nowUtc,
        resolveFor: resolveFor,
        recordedItems: scopeRecorded,
        onSkippedConflict: () => skippedConflicts++,
      );

      final finalNextDigests = Map<String, String>.from(resolved.nextDigests);
      nextSessionFingerprints = mode == PromptLibrarySyncMode.forcePull
          ? <String, SessionSyncFingerprint>{}
          : Map<String, SessionSyncFingerprint>.from(ss.sessionFingerprints);

      final finalToPush = <CloudSyncDocumentRecord>[];
      if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        for (final doc in resolved.toPush) {
          if (doc.isDeleted) {
            finalToPush.add(doc);
            nextSessionFingerprints.remove(doc.docKey);
            continue;
          }
          final info = ss.sessionInfoByDocKey[doc.docKey];
          if (info == null) continue;

          final jsonlFile = File(info.filePath);
          final jsonlStat = await jsonlFile.stat();
          if (jsonlStat.type != FileSystemEntityType.file) continue;
          final jsonlSize = jsonlStat.size;
          final jsonlModifiedMs = jsonlStat.modified
              .toUtc()
              .millisecondsSinceEpoch;
          int? ctxSize;
          int? ctxModifiedMs;
          final ctxFile = File('${info.filePath}.context.json');
          final ctxStat = await ctxFile.stat();
          if (ctxStat.type == FileSystemEntityType.file) {
            ctxSize = ctxStat.size;
            ctxModifiedMs = ctxStat.modified.toUtc().millisecondsSinceEpoch;
          }

          final extAtts = <SessionExternalAttachmentMeta>[];
          final exported = await sessionLog.exportSessionFiles(
            info.id,
            filePath: info.filePath,
            includeImages: config.includeSessionImages,
            externalAttachmentsOut: config.includeSessionImages
                ? extAtts
                : null,
          );
          if (exported == null) continue;
          final processed = await CloudSyncCodecs.processSessionImagesAsync(
            exported.jsonl,
            includeImages: config.includeSessionImages,
            collectBlobs: true,
          );

          final docBlobs = <String, CloudPendingBlob>{};
          final blobHashes = <String>[];
          for (final meta in extAtts) {
            if (meta.sizeBytes > CloudSyncService._maxBlobBytes) continue;
            try {
              final bytes = await File(meta.filePath).readAsBytes();
              if (bytes.isNotEmpty &&
                  bytes.length <= CloudSyncService._maxBlobBytes) {
                docBlobs[meta.hash] = CloudPendingBlob(
                  hash: meta.hash,
                  bytes: bytes,
                  ext: meta.ext,
                  mimeType: meta.mimeType,
                );
                blobHashes.add(meta.hash);
              }
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'CloudSyncApplyProvidersSessions',
                operation: 'readSessionAttachmentBlob',
                error: error,
                stackTrace: stackTrace,
              );
            }
          }
          for (final b in processed.blobs) {
            if (b.bytes.length <= CloudSyncService._maxBlobBytes) {
              docBlobs[b.hash] = b;
              blobHashes.add(b.hash);
            }
          }

          final archiveContent = <String, dynamic>{
            'fileName': exported.fileName,
            'jsonl': processed.jsonl,
            if (exported.contextJson != null)
              'contextJson': exported.contextJson,
          };
          final rawJsonLen = utf8.encode(jsonEncode(archiveContent)).length;
          Map<String, dynamic> payload;
          String? contentDigest;
          if (rawJsonLen <= CloudSyncService._inlineSessionLimitBytes) {
            payload = {
              'sessionId': info.id,
              'fileName': exported.fileName,
              'inline': true,
              'jsonl': processed.jsonl,
              if (exported.contextJson != null)
                'contextJson': exported.contextJson,
            };
          } else {
            contentDigest = CloudSyncCodecs.stableJsonDigest({
              'archive': archiveContent,
              'blobs': blobHashes,
            });
            final gzBytes = await CloudSyncCodecs.gzipJsonAsync(archiveContent);
            if (gzBytes.length > CloudSyncService._maxBlobBytes) {
              scopeWarnings.add('会话 ${info.title} 体积超过 8 MiB，已跳过云同步');
              scopeRecorded.removeWhere((r) => r.itemKey == doc.docKey);
              final prev = ss.prevDigests[doc.docKey];
              if (prev != null) {
                finalNextDigests[doc.docKey] = prev;
              } else {
                finalNextDigests.remove(doc.docKey);
              }
              nextSessionFingerprints.remove(doc.docKey);
              continue;
            }
            final gzHash = CloudSyncCodecs.sha256Bytes(gzBytes);
            docBlobs[gzHash] = CloudPendingBlob(
              hash: gzHash,
              bytes: gzBytes,
              ext: 'gz',
              mimeType: 'application/gzip',
            );
            blobHashes.add(gzHash);
            payload = {
              'sessionId': info.id,
              'fileName': exported.fileName,
              'inline': false,
              'archiveBlobHash': gzHash,
            };
          }

          final digest = CloudSyncCodecs.stableJsonDigest({
            'payload': payload,
            'blobs': blobHashes,
          });
          finalToPush.add(
            CloudSyncDocumentRecord(
              docKey: doc.docKey,
              payload: payload,
              blobHashes: blobHashes.toSet().toList(growable: false),
              updatedAt: doc.updatedAt,
            ),
          );
          pendingUploadBlobs.addAll(docBlobs);
          finalNextDigests[doc.docKey] = digest;
          nextSessionFingerprints[doc.docKey] = SessionSyncFingerprint(
            jsonlSize: jsonlSize,
            jsonlModifiedMs: jsonlModifiedMs,
            contextSize: ctxSize,
            contextModifiedMs: ctxModifiedMs,
            includeSessionImages: config.includeSessionImages,
            digest: digest,
            fileName: exported.fileName,
            contentDigest: contentDigest,
          );
        }
        if (finalToPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = finalToPush;
        }
      }
      for (final doc in resolved.pulledActive) {
        for (final h in doc.blobHashes) {
          if (!ss.localBlobs.containsKey(h) &&
              !pendingUploadBlobs.containsKey(h)) {
            neededDownloadBlobs.putIfAbsent(h, () => 'bin');
          }
        }
      }

      final pushedActiveCount = finalToPush.where((d) => !d.isDeleted).length;
      if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = ss.remoteRev;
      nextTombstones[scopeId] = resolved.nextTombstones;
      scopeSummaries[CloudSyncScope.sessions] = CloudSyncScopeSummary(
        scope: CloudSyncScope.sessions,
        pushed: pushedActiveCount,
        pulled: resolved.pulledActive.length,
        deletedLocal: resolved.deletedLocalKeys.length,
        deletedRemote: resolved.deletedRemoteCount,
        revision: resolved.hadSkippedRemote
            ? (ss.prevCursor ?? 0)
            : ss.remoteRev,
        unchanged:
            pushedActiveCount == 0 &&
            resolved.pulledActive.isEmpty &&
            resolved.deletedLocalKeys.isEmpty &&
            resolved.deletedRemoteCount == 0,
      );

      if (resolved.pulledActive.isNotEmpty ||
          resolved.deletedLocalKeys.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePull) {
        sessionsChanged = true;
        nonConfigPostDownloadApplies[CloudSyncScope
            .sessions] = (downloadedMap) async {
          if (resolved.deletedLocalKeys.isNotEmpty) {
            await sessionLog.deleteSessions(
              resolved.deletedLocalKeys.map(
                (delKey) => delKey.replaceFirst('session:', ''),
              ),
            );
            for (final delKey in resolved.deletedLocalKeys) {
              nextSessionFingerprints.remove(delKey);
            }
          }
          final allBlobs = <String, Uint8List>{
            for (final e in ss.localBlobs.entries) e.key: e.value.bytes,
            for (final e in pendingUploadBlobs.entries) e.key: e.value.bytes,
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
                final unpacked = await CloudSyncCodecs.gunzipJsonAsync(gzBytes);
                if (unpacked != null) {
                  fileName ??= unpacked['fileName'] as String?;
                  jsonl = unpacked['jsonl'] as String?;
                  ctxJson = unpacked['contextJson'] as String?;
                }
              }
            }
            if (jsonl == null) continue;
            final restored = await CloudSyncCodecs.restoreSessionImagesAsync(
              jsonl,
              allBlobs,
            );
            await sessionLog.importSessionFiles(
              sessionId: sessionId,
              fileName: fileName ?? '$sessionId.jsonl',
              jsonlContent: restored,
              contextJsonContent: ctxJson,
            );
            nextSessionFingerprints.remove(doc.docKey);
          }
          nextDigests[scopeId] = finalNextDigests;
        };
      } else if (finalToPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        nextDigests[scopeId] = finalNextDigests;
      }
    }
  }

  Future<void> _applyVectorsScope() async {
    // -------------------- H. 应用向量缓存 (library_vectors) --------------------
    if (ctx.libraryVectors != null && adapter.vectorService != null) {
      final lv = ctx.libraryVectors!;
      final scopeId = CloudSyncScope.libraryVectors.id;
      final vectorSvc = adapter.vectorService!;
      final scopeRecorded = _recordedItemsFor(CloudSyncScope.libraryVectors);
      final scopeWarnings = _warningsFor(CloudSyncScope.libraryVectors);
      final resolved = service._resolveDocScope(
        scope: lv,
        mode: mode,
        nowUtc: nowUtc,
        resolveFor: resolveFor,
        recordedItems: scopeRecorded,
        onSkippedConflict: () => skippedConflicts++,
      );

      final finalNextDigests = Map<String, String>.from(resolved.nextDigests);
      nextVectorFingerprints = mode == PromptLibrarySyncMode.forcePull
          ? <String, VectorSyncFingerprint>{}
          : Map<String, VectorSyncFingerprint>.from(lv.vectorFingerprints);

      final finalToPush = <CloudSyncDocumentRecord>[];
      if (resolved.toPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        for (final doc in resolved.toPush) {
          if (doc.isDeleted) {
            finalToPush.add(doc);
            nextVectorFingerprints.remove(doc.docKey);
            continue;
          }
          final modelKey = (doc.payload['modelKey'] as String?) ?? '';
          if (modelKey.isEmpty) continue;
          final records = await vectorSvc.exportModelVectors(modelKey);
          if (records.isEmpty) continue;

          final gzBytes = await CloudSyncCodecs.gzipJsonAsync({
            'modelKey': modelKey,
            'records': records,
          });
          if (gzBytes.length > CloudSyncService._maxBlobBytes) {
            scopeWarnings.add('向量索引 $modelKey 压缩后超过 8 MiB，已跳过云同步');
            scopeRecorded.removeWhere((r) => r.itemKey == doc.docKey);
            final prev = lv.prevDigests[doc.docKey];
            if (prev != null) {
              finalNextDigests[doc.docKey] = prev;
            } else {
              finalNextDigests.remove(doc.docKey);
            }
            nextVectorFingerprints.remove(doc.docKey);
            continue;
          }
          final blobHash = CloudSyncCodecs.sha256Bytes(gzBytes);
          final contentDigest = CloudSyncCodecs.stableJsonDigest(records);
          pendingUploadBlobs[blobHash] = CloudPendingBlob(
            hash: blobHash,
            bytes: gzBytes,
            ext: 'gz',
            mimeType: 'application/gzip',
          );
          finalToPush.add(
            CloudSyncDocumentRecord(
              docKey: doc.docKey,
              payload: {
                'modelKey': modelKey,
                'count': records.length,
                'blobHash': blobHash,
                'contentDigest': contentDigest,
              },
              blobHashes: [blobHash],
              updatedAt: doc.updatedAt,
            ),
          );
          finalNextDigests[doc.docKey] = contentDigest;
          final summary = lv.vectorSummariesByDocKey[doc.docKey];
          if (summary != null) {
            nextVectorFingerprints[doc.docKey] = VectorSyncFingerprint(
              modelKey: modelKey,
              count: summary.count,
              latestUpdatedAtMs: summary.latestUpdatedAtMs,
              summaryDigest: summary.summaryDigest,
              contentDigest: contentDigest,
            );
          }
        }
        if (finalToPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
          pendingPushDocs[scopeId] = finalToPush;
        }
      }
      for (final doc in resolved.pulledActive) {
        final h = doc.payload['blobHash'] as String?;
        if (h != null &&
            h.length == 64 &&
            !lv.localBlobs.containsKey(h) &&
            !pendingUploadBlobs.containsKey(h)) {
          neededDownloadBlobs.putIfAbsent(h, () => 'gz');
        }
      }

      final pushedActiveCount = finalToPush.where((d) => !d.isDeleted).length;
      if (!resolved.hadSkippedRemote) nextRevisions[scopeId] = lv.remoteRev;
      nextTombstones[scopeId] = resolved.nextTombstones;
      scopeSummaries[CloudSyncScope.libraryVectors] = CloudSyncScopeSummary(
        scope: CloudSyncScope.libraryVectors,
        pushed: pushedActiveCount,
        pulled: resolved.pulledActive.length,
        revision: resolved.hadSkippedRemote
            ? (lv.prevCursor ?? 0)
            : lv.remoteRev,
        unchanged:
            pushedActiveCount == 0 &&
            resolved.pulledActive.isEmpty &&
            resolved.deletedLocalKeys.isEmpty &&
            resolved.deletedRemoteCount == 0,
      );

      if (resolved.pulledActive.isNotEmpty) {
        vectorsChanged = true;
        nonConfigPostDownloadApplies[CloudSyncScope
            .libraryVectors] = (downloadedMap) async {
          for (final doc in resolved.pulledActive) {
            final modelKey = doc.payload['modelKey'] as String? ?? '';
            final h = doc.payload['blobHash'] as String?;
            if (modelKey.isEmpty || h == null) continue;
            final gzBytes =
                downloadedMap[h] ??
                lv.localBlobs[h]?.bytes ??
                pendingUploadBlobs[h]?.bytes;
            if (gzBytes == null) continue;
            final unpacked = await CloudSyncCodecs.gunzipJsonAsync(gzBytes);
            final rawRecs = unpacked?['records'];
            if (rawRecs is! List) continue;
            final recs = [
              for (final r in rawRecs)
                if (r is Map<Object?, Object?>) Map<String, dynamic>.from(r),
            ];
            await vectorSvc.importModelVectors(
              modelKey,
              recs,
              replaceModel: mode == PromptLibrarySyncMode.forcePull,
            );
            nextVectorFingerprints.remove(doc.docKey);
          }
          nextDigests[scopeId] = finalNextDigests;
        };
      } else if (finalToPush.isNotEmpty ||
          mode == PromptLibrarySyncMode.forcePush) {
        nextDigests[scopeId] = finalNextDigests;
      }
    }
  }
}
