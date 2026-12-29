part of '../cloud_sync_service.dart';

/// 阶段二作用域应用：供应商档案与 E2EE 密钥 / 会话历史 / 向量缓存
extension _ApplyPlanProviderSessionScopesExt on _ApplyPlanRunner {
  Future<void> _applyProviderProfilesScope() async {
    // -------------------- F. 应用供应商/MCP/语义搜索 + E2EE 逐槽位密钥 (provider_profiles) --------------------
    final pp = ctx.providerProfiles;
    if (pp == null) return;
    final scopeId = CloudSyncScope.providerProfiles.id;
    final scopeRecorded = _recordedItemsFor(CloudSyncScope.providerProfiles);
    final profileOutcome = _resolveProviderProfileItems(
      pp: pp,
      scopeId: scopeId,
      scopeRecorded: scopeRecorded,
    );
    final secretOutcome = await _resolveProviderSecretSlots(
      pp: pp,
      scopeId: scopeId,
      scopeRecorded: scopeRecorded,
      docsToPush: profileOutcome.docsToPush,
      nextScopeDigests: profileOutcome.nextScopeDigests,
    );

    final pushedCount = profileOutcome.pushedCount + secretOutcome.pushedCount;
    final pulledCount = profileOutcome.pulledCount + secretOutcome.pulledCount;
    final deletedLocalCount =
        profileOutcome.deletedLocalCount + secretOutcome.deletedLocalCount;
    final hadSkippedRemote =
        profileOutcome.hadSkippedRemote ||
        secretOutcome.hadSkippedRemote ||
        pp.secretsDecryptFailed;

    _scheduleProviderProfilesLocalApply(
      pulledProviders: profileOutcome.pulledProviders,
      deletedProviderIds: profileOutcome.deletedProviderIds,
      pulledHttpMcp: profileOutcome.pulledHttpMcp,
      deletedMcpIds: profileOutcome.deletedMcpIds,
      pulledSemantic: profileOutcome.pulledSemantic,
      pulledSelection: profileOutcome.pulledSelection,
      localSecretsChanged: secretOutcome.localSecretsChanged,
      finalLocalSlots: secretOutcome.finalLocalSlots,
      finalLocalSlotOrigins: secretOutcome.finalLocalSlotOrigins,
      clearedSecretSlots: secretOutcome.clearedSecretSlots,
    );

    if (profileOutcome.docsToPush.isNotEmpty ||
        mode == PromptLibrarySyncMode.forcePush) {
      pendingPushDocs[scopeId] = profileOutcome.docsToPush;
    }
    if (!hadSkippedRemote) nextRevisions[scopeId] = pp.remoteRev;
    nextTombstones[scopeId] = profileOutcome.nextScopeTombs;
    nextDigests[scopeId] = profileOutcome.nextScopeDigests;
    scopeSummaries[CloudSyncScope.providerProfiles] = CloudSyncScopeSummary(
      scope: CloudSyncScope.providerProfiles,
      pushed: pushedCount,
      pulled: pulledCount,
      deletedLocal: deletedLocalCount,
      deletedRemote: profileOutcome.deletedRemoteCount,
      revision: hadSkippedRemote ? (pp.prevCursor ?? 0) : pp.remoteRev,
      unchanged:
          pushedCount == 0 &&
          pulledCount == 0 &&
          deletedLocalCount == 0 &&
          profileOutcome.deletedRemoteCount == 0,
    );
  }

  ({
    List<CloudSyncDocumentRecord> docsToPush,
    Map<String, Map<String, dynamic>> pulledProviders,
    Set<String> deletedProviderIds,
    Map<String, Map<String, dynamic>> pulledHttpMcp,
    Set<String> deletedMcpIds,
    Map<String, dynamic>? pulledSemantic,
    Map<String, dynamic>? pulledSelection,
    Map<String, String> nextScopeDigests,
    Map<String, DateTime> nextScopeTombs,
    int pushedCount,
    int pulledCount,
    int deletedLocalCount,
    int deletedRemoteCount,
    bool hadSkippedRemote,
  })
  _resolveProviderProfileItems({
    required _PreparedProviderProfilesScope pp,
    required String scopeId,
    required List<CloudSyncDiffItem> scopeRecorded,
  }) {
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

    for (final item in pp.profileItems) {
      final res = resolveFor(item.diffItem);
      scopeRecorded.add(item.diffItem.copyWith(appliedResolution: res));
      if (res == CloudSyncResolution.skip) {
        if (item.diffItem.isConflict) skippedConflicts++;
        if (item.remoteDoc != null) hadSkippedRemote = true;
        continue;
      }
      if (res == CloudSyncResolution.keepLocal) {
        if (item.autoMergedPayload != null && item.autoMergedNeedsLocalApply) {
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
          } else if (item.docKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
            deletedMcpIds.add(
              item.docKey.substring(CloudSyncCodecs.mcpHttpDocPrefix.length),
            );
          }
        }
      }
    }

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

    return (
      docsToPush: docsToPush,
      pulledProviders: pulledProviders,
      deletedProviderIds: deletedProviderIds,
      pulledHttpMcp: pulledHttpMcp,
      deletedMcpIds: deletedMcpIds,
      pulledSemantic: pulledSemantic,
      pulledSelection: pulledSelection,
      nextScopeDigests: nextScopeDigests,
      nextScopeTombs: nextScopeTombs,
      pushedCount: pushedCount,
      pulledCount: pulledCount,
      deletedLocalCount: deletedLocalCount,
      deletedRemoteCount: deletedRemoteCount,
      hadSkippedRemote: hadSkippedRemote,
    );
  }

  Future<
    ({
      Map<String, String> finalLocalSlots,
      Map<String, String> finalLocalSlotOrigins,
      Set<String> clearedSecretSlots,
      bool localSecretsChanged,
      int pushedCount,
      int pulledCount,
      int deletedLocalCount,
      bool hadSkippedRemote,
    })
  >
  _resolveProviderSecretSlots({
    required _PreparedProviderProfilesScope pp,
    required String scopeId,
    required List<CloudSyncDiffItem> scopeRecorded,
    required List<CloudSyncDocumentRecord> docsToPush,
    required Map<String, String> nextScopeDigests,
  }) async {
    final finalLocalSlots = Map<String, String>.from(pp.localSecretSlots);
    final finalLocalSlotOrigins = Map<String, String>.from(
      pp.localSecretSlotOrigins,
    );
    final mergedRemoteSlots = Map<String, String>.from(pp.remoteSecretSlots);
    final mergedRemoteSlotOrigins = Map<String, String>.from(
      pp.remoteSecretSlotOrigins,
    );
    final clearedSecretSlots = <String>{};
    var localSecretsChanged = false;
    var remoteSecretsChanged = false;
    var pushedCount = 0;
    var pulledCount = 0;
    var deletedLocalCount = 0;
    var hadSkippedRemote = false;

    if (pp.e2eeEnabled && !pp.secretsDecryptFailed) {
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
            final localOrigin = pp.localSecretSlotOrigins[sItem.slotKey];
            if (localOrigin != null && localOrigin.isNotEmpty) {
              mergedRemoteSlotOrigins[sItem.slotKey] = localOrigin;
              nextScopeDigests['secret_slot_origin:${sItem.slotKey}'] =
                  localOrigin;
            } else {
              mergedRemoteSlotOrigins.remove(sItem.slotKey);
              nextScopeDigests.remove('secret_slot_origin:${sItem.slotKey}');
            }
            nextScopeDigests['secret_slot:${sItem.slotKey}'] =
                CloudSyncCodecs.stableJsonDigest(sItem.localValue);
          } else {
            mergedRemoteSlots.remove(sItem.slotKey);
            mergedRemoteSlotOrigins.remove(sItem.slotKey);
            nextScopeDigests.remove('secret_slot:${sItem.slotKey}');
            nextScopeDigests.remove('secret_slot_origin:${sItem.slotKey}');
          }
          remoteSecretsChanged = true;
          pushedCount++;
        } else {
          if (sItem.remoteValue != null && sItem.remoteValue!.isNotEmpty) {
            finalLocalSlots[sItem.slotKey] = sItem.remoteValue!;
            final remoteOrigin = pp.remoteSecretSlotOrigins[sItem.slotKey];
            if (remoteOrigin != null && remoteOrigin.isNotEmpty) {
              finalLocalSlotOrigins[sItem.slotKey] = remoteOrigin;
              nextScopeDigests['secret_slot_origin:${sItem.slotKey}'] =
                  remoteOrigin;
            } else {
              finalLocalSlotOrigins.remove(sItem.slotKey);
              nextScopeDigests.remove('secret_slot_origin:${sItem.slotKey}');
            }
            nextScopeDigests['secret_slot:${sItem.slotKey}'] =
                CloudSyncCodecs.stableJsonDigest(sItem.remoteValue);
            localSecretsChanged = true;
            pulledCount++;
          } else {
            finalLocalSlots.remove(sItem.slotKey);
            finalLocalSlotOrigins.remove(sItem.slotKey);
            clearedSecretSlots.add(sItem.slotKey);
            nextScopeDigests.remove('secret_slot:${sItem.slotKey}');
            nextScopeDigests.remove('secret_slot_origin:${sItem.slotKey}');
            localSecretsChanged = true;
            deletedLocalCount++;
          }
        }
      }

      final secretItemKeys = <String>{
        for (final i in pp.secretItems) i.slotKey,
      };
      for (final entry in finalLocalSlots.entries) {
        if (!secretItemKeys.contains(entry.key) &&
            pp.remoteSecretSlots[entry.key] == entry.value &&
            pp.localSecretSlotOrigins[entry.key] ==
                pp.remoteSecretSlotOrigins[entry.key]) {
          nextScopeDigests['secret_slot:${entry.key}'] =
              CloudSyncCodecs.stableJsonDigest(entry.value);
          final origin = pp.localSecretSlotOrigins[entry.key];
          if (origin != null && origin.isNotEmpty) {
            nextScopeDigests['secret_slot_origin:${entry.key}'] = origin;
          } else {
            nextScopeDigests.remove('secret_slot_origin:${entry.key}');
          }
        }
      }

      if (remoteSecretsChanged ||
          (mode == PromptLibrarySyncMode.forcePush &&
              finalLocalSlots.isNotEmpty)) {
        final isForcePush = mode == PromptLibrarySyncMode.forcePush;
        final bundleToPush = CloudSyncCodecs.buildSecretsBundleFromSlots(
          isForcePush ? finalLocalSlots : mergedRemoteSlots,
          slotOrigins: isForcePush
              ? finalLocalSlotOrigins
              : mergedRemoteSlotOrigins,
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
        nextUpdatedAt['$scopeId:${CloudSyncCodecs.secretsE2eeDocKey}'] = pushTs
            .toIso8601String();
      } else if (!hadSkippedRemote && pp.remoteSecretsDoc != null) {
        final syncedBundle = CloudSyncCodecs.buildSecretsBundleFromSlots(
          finalLocalSlots,
          slotOrigins: finalLocalSlotOrigins,
        );
        nextScopeDigests[CloudSyncCodecs.secretsE2eeDocKey] =
            CloudSyncCodecs.stableJsonDigest(syncedBundle);
      }
    }

    return (
      finalLocalSlots: finalLocalSlots,
      finalLocalSlotOrigins: finalLocalSlotOrigins,
      clearedSecretSlots: clearedSecretSlots,
      localSecretsChanged: localSecretsChanged,
      pushedCount: pushedCount,
      pulledCount: pulledCount,
      deletedLocalCount: deletedLocalCount,
      hadSkippedRemote: hadSkippedRemote,
    );
  }

  void _scheduleProviderProfilesLocalApply({
    required Map<String, Map<String, dynamic>> pulledProviders,
    required Set<String> deletedProviderIds,
    required Map<String, Map<String, dynamic>> pulledHttpMcp,
    required Set<String> deletedMcpIds,
    required Map<String, dynamic>? pulledSemantic,
    required Map<String, dynamic>? pulledSelection,
    required bool localSecretsChanged,
    required Map<String, String> finalLocalSlots,
    required Map<String, String> finalLocalSlotOrigins,
    required Set<String> clearedSecretSlots,
  }) {
    final hasProfileChanges =
        pulledProviders.isNotEmpty ||
        deletedProviderIds.isNotEmpty ||
        pulledHttpMcp.isNotEmpty ||
        deletedMcpIds.isNotEmpty ||
        pulledSemantic != null ||
        pulledSelection != null;
    if (!hasProfileChanges && !localSecretsChanged) return;

    configChanged = true;
    configPostDownloadApplies[CloudSyncScope.providerProfiles] = (_) async {
      if (hasProfileChanges) {
        workingConfig = CloudSyncCodecs.applyGranularProviderProfiles(
          workingConfig,
          pulledProviders: pulledProviders,
          deletedProviderIds: deletedProviderIds,
          pulledHttpMcp: pulledHttpMcp,
          deletedMcpIds: deletedMcpIds,
          pulledSemanticSearch: pulledSemantic,
          pulledSelection: pulledSelection,
          replaceAll: mode == PromptLibrarySyncMode.forcePull,
          originMismatchWarnings: warnings,
        );
      }
      if (localSecretsChanged) {
        workingConfig = CloudSyncCodecs.applySecretsBundle(
          workingConfig,
          CloudSyncCodecs.buildSecretsBundleFromSlots(
            finalLocalSlots,
            slotOrigins: finalLocalSlotOrigins,
          ),
          clearedSlots: clearedSecretSlots,
          originMismatchWarnings: warnings,
        );
      }
    };
  }

  Future<void> _applySessionsScope() async {
    // -------------------- G. 应用会话历史 (sessions) --------------------
    final ss = ctx.sessions;
    final sessionLog = adapter.sessionLog;
    if (ss == null || sessionLog == null) return;
    final scopeId = CloudSyncScope.sessions.id;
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
    if (resolved.toPush.isNotEmpty || mode == PromptLibrarySyncMode.forcePush) {
      for (final doc in resolved.toPush) {
        if (doc.isDeleted) {
          finalToPush.add(doc);
          nextSessionFingerprints.remove(doc.docKey);
          continue;
        }
        final materialized = await _materializeSessionForPush(
          doc: doc,
          ss: ss,
          sessionLog: sessionLog,
          scopeRecorded: scopeRecorded,
          scopeWarnings: scopeWarnings,
          finalNextDigests: finalNextDigests,
        );
        if (materialized != null) {
          finalToPush.add(materialized);
        }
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
      revision: resolved.hadSkippedRemote ? (ss.prevCursor ?? 0) : ss.remoteRev,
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
      nonConfigPostDownloadApplies[CloudSyncScope.sessions] = (blobReader) =>
          _restorePulledSessions(
            ss: ss,
            scopeId: scopeId,
            sessionLog: sessionLog,
            resolved: resolved,
            finalNextDigests: finalNextDigests,
            blobReader: blobReader,
          );
    } else if (finalToPush.isNotEmpty ||
        mode == PromptLibrarySyncMode.forcePush) {
      nextDigests[scopeId] = finalNextDigests;
    }
  }

  Future<CloudSyncDocumentRecord?> _materializeSessionForPush({
    required CloudSyncDocumentRecord doc,
    required _PreparedDocScope ss,
    required SessionLogService sessionLog,
    required List<CloudSyncDiffItem> scopeRecorded,
    required List<String> scopeWarnings,
    required Map<String, String> finalNextDigests,
  }) async {
    final info = ss.sessionInfoByDocKey[doc.docKey];
    if (info == null) return null;

    final jsonlStat = await File(info.filePath).stat();
    if (jsonlStat.type != FileSystemEntityType.file) return null;
    final jsonlSize = jsonlStat.size;
    final jsonlModifiedMs = jsonlStat.modified.toUtc().millisecondsSinceEpoch;
    int? ctxSize;
    int? ctxModifiedMs;
    final ctxStat = await File('${info.filePath}.context.json').stat();
    if (ctxStat.type == FileSystemEntityType.file) {
      ctxSize = ctxStat.size;
      ctxModifiedMs = ctxStat.modified.toUtc().millisecondsSinceEpoch;
    }

    final extAtts = <SessionExternalAttachmentMeta>[];
    final exported = await sessionLog.exportSessionFiles(
      info.id,
      filePath: info.filePath,
      includeImages: config.includeSessionImages,
      externalAttachmentsOut: config.includeSessionImages ? extAtts : null,
    );
    if (exported == null) return null;
    final processed = await CloudSyncCodecs.processSessionImagesAsync(
      exported.jsonl,
      includeImages: config.includeSessionImages,
      collectBlobs: true,
    );

    final blobHashes = <String>[];
    for (final meta in extAtts) {
      if (meta.sizeBytes <= 0 ||
          meta.sizeBytes > CloudSyncService._maxBlobBytes) {
        continue;
      }
      final filePath = meta.filePath;
      pendingUploadBlobs.putIfAbsent(
        meta.hash,
        () => _PendingUploadBlobDescriptor(
          hash: meta.hash,
          ext: meta.ext,
          mimeType: meta.mimeType,
          loadBytes: () async {
            try {
              final bytes = await File(filePath).readAsBytes();
              if (bytes.isEmpty ||
                  bytes.length > CloudSyncService._maxBlobBytes) {
                return null;
              }
              return bytes;
            } catch (error, stackTrace) {
              DiagnosticLogger.logError(
                scope: 'CloudSyncApplyProvidersSessions',
                operation: 'readSessionAttachmentBlob',
                error: error,
                stackTrace: stackTrace,
              );
              return null;
            }
          },
        ),
      );
      blobHashes.add(meta.hash);
    }
    for (final b in processed.blobs) {
      if (b.bytes.length <= CloudSyncService._maxBlobBytes) {
        await _spillUploadBlob(
          hash: b.hash,
          bytes: b.bytes,
          ext: b.ext,
          mimeType: b.mimeType,
        );
        blobHashes.add(b.hash);
      }
    }

    final archiveContent = <String, dynamic>{
      'fileName': exported.fileName,
      'jsonl': processed.jsonl,
      if (exported.contextJson != null) 'contextJson': exported.contextJson,
    };
    final rawJson = await jsonEncodeIsolated(archiveContent);
    final rawJsonLen = utf8.encode(rawJson).length;
    Map<String, dynamic> payload;
    String? contentDigest;
    if (rawJsonLen <= CloudSyncService._inlineSessionLimitBytes) {
      payload = {
        'sessionId': info.id,
        'fileName': exported.fileName,
        'inline': true,
        'jsonl': processed.jsonl,
        if (exported.contextJson != null) 'contextJson': exported.contextJson,
      };
    } else {
      contentDigest = await CloudSyncCodecs.stableJsonDigestAsync({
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
        return null;
      }
      final gzHash = await CloudSyncCodecs.sha256BytesAsync(gzBytes);
      await _spillUploadBlob(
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

    final digest = await CloudSyncCodecs.stableJsonDigestAsync({
      'payload': payload,
      'blobs': blobHashes,
    });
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
    return CloudSyncDocumentRecord(
      docKey: doc.docKey,
      payload: payload,
      blobHashes: blobHashes.toSet().toList(growable: false),
      updatedAt: doc.updatedAt,
    );
  }

  Future<void> _restorePulledSessions({
    required _PreparedDocScope ss,
    required String scopeId,
    required SessionLogService sessionLog,
    required _ResolvedDocScope resolved,
    required Map<String, String> finalNextDigests,
    required _SyncBlobReader blobReader,
  }) async {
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
        final gzBytes = archHash != null
            ? (await blobReader.readBytes(archHash) ??
                  ss.localBlobs[archHash]?.bytes)
            : null;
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
      final neededHashes = CloudSyncCodecs.extractSessionBlobHashes(jsonl);
      final sessionBlobs = <String, Uint8List>{};
      for (final h in neededHashes) {
        final bytes = await blobReader.readBytes(h) ?? ss.localBlobs[h]?.bytes;
        if (bytes != null) {
          sessionBlobs[h] = bytes;
        }
      }
      final restored = await CloudSyncCodecs.restoreSessionImagesAsync(
        jsonl,
        sessionBlobs,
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
          final blobHash = await CloudSyncCodecs.sha256BytesAsync(gzBytes);
          final contentDigest = await CloudSyncCodecs.stableJsonDigestAsync(
            records,
          );
          await _spillUploadBlob(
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
            .libraryVectors] = (blobReader) async {
          for (final doc in resolved.pulledActive) {
            final modelKey = doc.payload['modelKey'] as String? ?? '';
            final h = doc.payload['blobHash'] as String?;
            if (modelKey.isEmpty || h == null) continue;
            final gzBytes =
                await blobReader.readBytes(h) ?? lv.localBlobs[h]?.bytes;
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
