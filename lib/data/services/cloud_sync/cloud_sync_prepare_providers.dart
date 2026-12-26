part of '../cloud_sync_service.dart';

/// 阶段一预览作用域准备：供应商档案与 E2EE 逐槽位密钥
extension _CloudSyncPrepareProvidersExt on CloudSyncService {
  Future<_PreparedProviderProfilesScope> _prepareProviderProfilesScope({
    required CloudSyncConfig config,
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required int? prevCursor,
    required Map<String, dynamic> remoteScope,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required CloudSyncState state,
    required DateTime nowUtc,
    required int clockOffsetMs,
    required List<String> warnings,
  }) async {
    final scopeId = CloudSyncScope.providerProfiles.id;
    final remoteRev = (remoteScope['revision'] as num?)?.toInt() ?? 0;
    final remoteDocs = CloudSyncService._parseDocs(remoteScope['documents']);
    final prevDigests = Map<String, String>.from(
      state.pushedDocDigests[scopeId] ?? const {},
    );
    final basePayloads = state.baseDocPayloads[scopeId] ?? const {};

    // 1. 构造本地细粒度文档（供应商 / HTTP MCP / 语义检索 / 选中项）
    final localDocs = <String, CloudSyncDocumentRecord>{};
    final currentDigests = <String, String>{};
    final localReliableTsByKey = <String, bool>{};
    final factoryDefaultKeys = <String>{};
    final providerNamesById = <String, String>{};
    final mcpNamesById = <String, String>{};

    for (final provider in localConfig.llmProviders) {
      providerNamesById[provider.id] = provider.name;
      final key = '${CloudSyncCodecs.llmProviderDocPrefix}${provider.id}';
      final payload = CloudSyncCodecs.extractRedactedLlmProvider(provider);
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      if (CloudSyncCodecs.isFactoryDefaultLlmProvider(provider)) {
        factoryDefaultKeys.add(key);
      }
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    for (final server in localConfig.mcpServers) {
      if (server.transport != McpTransportType.http) continue;
      mcpNamesById[server.id] = server.name;
      final key = '${CloudSyncCodecs.mcpHttpDocPrefix}${server.id}';
      final payload = CloudSyncCodecs.extractRedactedHttpMcp(server);
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    {
      const key = CloudSyncCodecs.semanticSearchDocKey;
      final payload = localConfig.semanticSearch.toPublicJson();
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      if (digest ==
          CloudSyncCodecs.stableJsonDigest(
            const AppConfig().semanticSearch.toPublicJson(),
          )) {
        factoryDefaultKeys.add(key);
      }
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    {
      const key = CloudSyncCodecs.providerSelectionDocKey;
      final payload = CloudSyncCodecs.extractProviderSelection(localConfig);
      final digest = CloudSyncCodecs.stableJsonDigest(payload);
      if (digest ==
          CloudSyncCodecs.stableJsonDigest(
            CloudSyncCodecs.extractProviderSelection(const AppConfig()),
          )) {
        factoryDefaultKeys.add(key);
      }
      final changed = prevDigests[key] != digest;
      final tsInfo = _resolveTrackedLocalDocTimestamp(
        state: state,
        scopeId: scopeId,
        docKey: key,
        currentTrackDigest: localTrackDigests['$scopeId:$key'] ?? digest,
        changedAgainstPushed: changed,
        fallbackNowUtc: nowUtc,
      );
      localReliableTsByKey[key] = tsInfo.isReliable;
      localDocs[key] = CloudSyncDocumentRecord(
        docKey: key,
        payload: payload,
        updatedAt: tsInfo.updatedAt,
      );
      currentDigests[key] = digest;
    }

    // 2. 兼容解析远端细粒度文档或旧版单体 profiles 文档
    final remoteSecretsDoc = remoteDocs
        .where((d) => d.docKey == CloudSyncCodecs.secretsE2eeDocKey)
        .firstOrNull;
    final hasGranularRemote = remoteDocs.any(
      (d) => CloudSyncCodecs.isGranularProviderDocKey(d.docKey),
    );
    final remoteProfileDocsMap = <String, CloudSyncDocumentRecord>{};
    var migratedFromLegacy = false;
    if (hasGranularRemote) {
      for (final d in remoteDocs) {
        if (CloudSyncCodecs.isGranularProviderDocKey(d.docKey)) {
          remoteProfileDocsMap[d.docKey] = d;
        }
      }
    } else {
      final legacyDoc = remoteDocs
          .where((d) => d.docKey == CloudSyncCodecs.legacyProfilesDocKey)
          .firstOrNull;
      if (legacyDoc != null && !legacyDoc.isDeleted) {
        remoteProfileDocsMap.addAll(
          CloudSyncCodecs.unpackLegacyProviderProfiles(legacyDoc),
        );
        migratedFromLegacy = true;
      }
    }

    for (final d in remoteProfileDocsMap.values) {
      if (d.isDeleted) continue;
      if (d.docKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
        final id = d.docKey.substring(
          CloudSyncCodecs.llmProviderDocPrefix.length,
        );
        final name = (d.payload['name'] as String?)?.trim() ?? '';
        if (name.isNotEmpty) providerNamesById.putIfAbsent(id, () => name);
      } else if (d.docKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
        final id = d.docKey.substring(CloudSyncCodecs.mcpHttpDocPrefix.length);
        final name = (d.payload['name'] as String?)?.trim() ?? '';
        if (name.isNotEmpty) mcpNamesById.putIfAbsent(id, () => name);
      }
    }

    // 仅对细粒度供应商/MCP 键自动检测本地已删除项
    final baseTombs = Map<String, DateTime>.from(
      state.scopeTombstones[scopeId] ?? const {},
    );
    for (final prevKey in prevDigests.keys) {
      if (!prevKey.startsWith(CloudSyncCodecs.llmProviderDocPrefix) &&
          !prevKey.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
        continue;
      }
      if (!localDocs.containsKey(prevKey) && !baseTombs.containsKey(prevKey)) {
        baseTombs[prevKey] = nowUtc;
      }
    }
    for (final activeKey in localDocs.keys) {
      baseTombs.remove(activeKey);
    }

    final passiveRemoteTombstones = <String, DateTime>{};
    final profileItems = <_PreparedDocItem>[];
    final allKeys = <String>{
      ...localDocs.keys,
      ...baseTombs.keys,
      ...remoteProfileDocsMap.keys,
    };

    for (final key in allKeys) {
      final local = localDocs[key];
      final localTomb = local == null ? baseTombs[key] : null;
      final remote = remoteProfileDocsMap[key];

      if (local == null &&
          localTomb == null &&
          remote != null &&
          remote.isDeleted) {
        passiveRemoteTombstones[key] = remote.deletedAt!;
        continue;
      }

      final remoteDigest = remote != null && !remote.isDeleted
          ? CloudSyncCodecs.stableJsonDigest(remote.payload)
          : null;
      var outcome = _classifyThreeWay(
        mode: mode,
        usedCursor: usedCursor && !migratedFromLegacy,
        hasLocal: local != null,
        localDigest: currentDigests[key],
        localTombstone: localTomb,
        isLocalFactoryDefault: factoryDefaultKeys.contains(key),
        hasRemote: remote != null,
        remoteDigest: remoteDigest,
        remoteDeleted: remote?.isDeleted ?? false,
        prevDigest: prevDigests[key],
      );
      if (outcome == _ThreeWayOutcome.noop) continue;

      Map<String, dynamic>? autoMergedPayload;
      var autoMergedNeedsLocalApply = false;
      var autoMergedNeedsPush = false;

      if (outcome == _ThreeWayOutcome.conflict &&
          local != null &&
          remote != null &&
          !remote.isDeleted) {
        final isLlmProvider = key.startsWith(
          CloudSyncCodecs.llmProviderDocPrefix,
        );
        final mergeRes = isLlmProvider
            ? CloudSyncMergeEngine.mergeLlmProvider(
                base: basePayloads[key],
                local: local.payload,
                remote: remote.payload,
                localUpdatedAt: local.updatedAt,
                remoteUpdatedAt: remote.effectiveTimestamp,
                hasReliableLocalTimestamp: localReliableTsByKey[key] ?? false,
                clockOffsetMs: clockOffsetMs,
              )
            : CloudSyncMergeEngine.mergeMapThreeWay(
                base: basePayloads[key],
                local: local.payload,
                remote: remote.payload,
                localUpdatedAt: local.updatedAt,
                remoteUpdatedAt: remote.effectiveTimestamp,
                hasReliableLocalTimestamp: localReliableTsByKey[key] ?? false,
                clockOffsetMs: clockOffsetMs,
              );
        if (mergeRes.resolvedAutomatically) {
          if (!mergeRes.needsPush && !mergeRes.needsLocalApply) {
            continue;
          } else if (mergeRes.needsPush && !mergeRes.needsLocalApply) {
            outcome = _ThreeWayOutcome.upload;
          } else if (!mergeRes.needsPush && mergeRes.needsLocalApply) {
            outcome = _ThreeWayOutcome.download;
          } else {
            outcome = _ThreeWayOutcome.upload;
            autoMergedPayload = mergeRes.mergedPayload;
            autoMergedNeedsLocalApply = true;
            autoMergedNeedsPush = true;
          }
        }
      }

      final activeRemote = (remote != null && !remote.isDeleted)
          ? remote
          : null;
      final action = _outcomeToDiffAction(outcome);
      final defRes = _defaultResolutionForOutcome(
        outcome: outcome,
        localUpdatedAt: local?.updatedAt ?? localTomb,
        remoteUpdatedAt: remote?.effectiveTimestamp,
        hasLocal: local != null,
        remoteDeleted: remote?.isDeleted ?? false,
        preferRemoteOnTie:
            prevDigests[key] == null && factoryDefaultKeys.contains(key),
      );

      late final String title;
      late final String subtitle;
      String? localSummary;
      String? remoteSummary;
      var isLocalDeleted = false;
      var isRemoteDeleted = false;
      List<CloudSyncFieldDiff> fieldDiffs = const [];

      if (key.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
        final id = key.substring(CloudSyncCodecs.llmProviderDocPrefix.length);
        title =
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            id;
        subtitle = 'LLM 供应商档案 (密钥本地保留)';
        if (local != null) {
          final models = local.payload['models'] is List
              ? (local.payload['models'] as List).length
              : 0;
          localSummary = '${local.payload['baseUrl'] ?? ''} · $models 个模型';
        } else if (localTomb != null) {
          localSummary = '本地已删除';
          isLocalDeleted = true;
        }
        if (activeRemote != null) {
          final models = activeRemote.payload['models'] is List
              ? (activeRemote.payload['models'] as List).length
              : 0;
          remoteSummary =
              '${activeRemote.payload['baseUrl'] ?? ''} · $models 个模型';
        } else if (remote?.isDeleted == true) {
          remoteSummary = '云端已删除';
          isRemoteDeleted = true;
        }
        fieldDiffs = CloudSyncCodecs.diffLlmProvider(
          local?.payload,
          activeRemote?.payload,
        );
      } else if (key.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
        final id = key.substring(CloudSyncCodecs.mcpHttpDocPrefix.length);
        title =
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            id;
        subtitle = 'HTTP MCP 服务';
        localSummary = local != null
            ? (local.payload['url'] as String? ?? '')
            : (localTomb != null ? '本地已删除' : null);
        isLocalDeleted = local == null && localTomb != null;
        remoteSummary = activeRemote != null
            ? (activeRemote.payload['url'] as String? ?? '')
            : (remote?.isDeleted == true ? '云端已删除' : null);
        isRemoteDeleted = activeRemote == null && remote?.isDeleted == true;
        fieldDiffs = CloudSyncCodecs.diffHttpMcp(
          local?.payload,
          activeRemote?.payload,
        );
      } else if (key == CloudSyncCodecs.semanticSearchDocKey) {
        title = '语义检索与重排配置';
        subtitle = '语义搜索档案';
        localSummary = local != null
            ? '${local.payload['embeddingModel'] ?? '未配置'}'
            : null;
        remoteSummary = activeRemote != null
            ? '${activeRemote.payload['embeddingModel'] ?? '未配置'}'
            : null;
        fieldDiffs = CloudSyncCodecs.diffGenericMap(
          local?.payload,
          activeRemote?.payload,
        );
      } else {
        title = '当前生效供应商与编辑模型';
        subtitle = '激活选择';
        localSummary = local != null
            ? '当前: ${providerNamesById[local.payload['activeLlmProviderId']] ?? local.payload['activeLlmProviderId']}'
            : null;
        remoteSummary = activeRemote != null
            ? '当前: ${providerNamesById[activeRemote.payload['activeLlmProviderId']] ?? activeRemote.payload['activeLlmProviderId']}'
            : null;
        fieldDiffs = CloudSyncCodecs.diffProviderSelection(
          local?.payload,
          activeRemote?.payload,
        );
      }

      profileItems.add(
        _PreparedDocItem(
          docKey: key,
          localDoc: local,
          localDigest: currentDigests[key],
          localTombstone: localTomb,
          remoteDoc: remote,
          autoMergedPayload: autoMergedPayload,
          autoMergedNeedsLocalApply: autoMergedNeedsLocalApply,
          autoMergedNeedsPush: autoMergedNeedsPush,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(CloudSyncScope.providerProfiles, key),
            scope: CloudSyncScope.providerProfiles,
            itemKey: key,
            title: title,
            subtitle: autoMergedPayload != null ? '$subtitle · 自动合并' : subtitle,
            action: action,
            localSummary: localSummary,
            remoteSummary: remoteSummary,
            fieldDiffs: fieldDiffs,
            localUpdatedAt: local?.updatedAt ?? localTomb,
            remoteUpdatedAt: remote?.effectiveTimestamp,
            defaultResolution: defRes,
            isLocalDeleted: isLocalDeleted,
            isRemoteDeleted: isRemoteDeleted,
          ),
        ),
      );
    }

    // 3. E2EE 逐槽位密钥差异分析（绝不清空本地已有密钥）
    final localSecretSlots = config.canSyncSecretsE2ee
        ? CloudSyncCodecs.extractSecretSlots(localConfig)
        : const <String, String>{};
    var remoteSecretSlots = const <String, String>{};
    final secretItems = <_PreparedSecretSlotItem>[];

    if (config.canSyncSecretsE2ee) {
      var decryptFailed = false;
      if (remoteSecretsDoc != null && !remoteSecretsDoc.isDeleted) {
        try {
          final decrypted = await CloudSyncCrypto.decryptJsonAsync(
            remoteSecretsDoc.payload,
            passphrase: config.e2eePassphrase,
          );
          remoteSecretSlots = CloudSyncCodecs.extractSecretSlotsFromBundle(
            decrypted,
          );
        } on CloudSyncCryptoException catch (e) {
          decryptFailed = true;
          warnings.add('密钥解密失败：${e.message}');
        }
      }

      if (!decryptFailed) {
        // 当使用增量游标且远端未返回 secrets_e2ee（即云端密钥自上次同步以来未变动），
        // 且本机密钥槽位也无变化时，零变更短路，绝不误报冲突或重复推送。
        final remoteSecretsOmittedByCursor =
            usedCursor &&
            remoteSecretsDoc == null &&
            mode == PromptLibrarySyncMode.merge;
        final allSlots = <String>{
          ...localSecretSlots.keys,
          ...remoteSecretSlots.keys,
        }.toList()..sort();

        for (final slot in allSlots) {
          final lv = localSecretSlots[slot];
          final rv = remoteSecretSlots[slot];
          if (lv == rv) continue;

          final lDigest = lv != null
              ? CloudSyncCodecs.stableJsonDigest(lv)
              : null;
          final rDigest = rv != null
              ? CloudSyncCodecs.stableJsonDigest(rv)
              : null;
          final prevSlotDigest = prevDigests['secret_slot:$slot'];

          if (remoteSecretsOmittedByCursor &&
              lv != null &&
              prevSlotDigest == lDigest) {
            continue;
          }

          late final _ThreeWayOutcome outcome;
          late final CloudSyncResolution defRes;

          if (mode == PromptLibrarySyncMode.forcePush) {
            outcome = lv != null
                ? _ThreeWayOutcome.upload
                : _ThreeWayOutcome.deleteRemote;
            defRes = CloudSyncResolution.keepLocal;
          } else if (mode == PromptLibrarySyncMode.forcePull) {
            outcome = rv != null
                ? _ThreeWayOutcome.download
                : _ThreeWayOutcome.deleteLocal;
            defRes = CloudSyncResolution.keepRemote;
          } else if (lv != null && rv == null) {
            // 本地有密钥而云端为空：绝不静默清空本地！
            if (prevSlotDigest != null && prevSlotDigest == lDigest) {
              outcome = _ThreeWayOutcome.conflict;
              defRes = CloudSyncResolution.keepLocal;
            } else {
              outcome = _ThreeWayOutcome.upload;
              defRes = CloudSyncResolution.keepLocal;
            }
          } else if (lv == null && rv != null) {
            if (prevSlotDigest != null && prevSlotDigest == rDigest) {
              // 本地曾同步过该密钥，如今本地被清空 -> 作为冲突让用户确认
              outcome = _ThreeWayOutcome.conflict;
              defRes = CloudSyncResolution.keepRemote;
            } else {
              outcome = _ThreeWayOutcome.download;
              defRes = CloudSyncResolution.keepRemote;
            }
          } else {
            // 两端均有非空密钥且不同
            if (prevSlotDigest != null && prevSlotDigest == rDigest) {
              outcome = _ThreeWayOutcome.upload;
              defRes = CloudSyncResolution.keepLocal;
            } else if (prevSlotDigest != null && prevSlotDigest == lDigest) {
              outcome = _ThreeWayOutcome.download;
              defRes = CloudSyncResolution.keepRemote;
            } else {
              outcome = _ThreeWayOutcome.conflict;
              defRes = CloudSyncResolution.keepLocal;
            }
          }

          final maskedLocal = lv != null
              ? CloudSyncCodecs.maskSecret(lv)
              : null;
          final maskedRemote = rv != null
              ? CloudSyncCodecs.maskSecret(rv)
              : null;
          final title = _secretSlotTitle(slot, providerNamesById, mcpNamesById);
          secretItems.add(
            _PreparedSecretSlotItem(
              slotKey: slot,
              localValue: lv,
              remoteValue: rv,
              diffItem: CloudSyncDiffItem(
                id: _diffItemId(
                  CloudSyncScope.providerProfiles,
                  'secret:$slot',
                ),
                scope: CloudSyncScope.providerProfiles,
                itemKey: 'secret:$slot',
                title: title,
                subtitle: 'API 密钥 (E2EE 加密)',
                action: _outcomeToDiffAction(outcome),
                localSummary: maskedLocal ?? '(本地未配置)',
                remoteSummary: maskedRemote ?? '(云端未配置)',
                fieldDiffs: [
                  CloudSyncFieldDiff(
                    field: '密钥指纹 (已脱敏)',
                    localValue: maskedLocal ?? '(未配置)',
                    remoteValue: maskedRemote ?? '(未配置)',
                  ),
                ],
                remoteUpdatedAt: remoteSecretsDoc?.updatedAt,
                defaultResolution: defRes,
                isSecret: true,
              ),
            ),
          );
        }
      }
    }

    return _PreparedProviderProfilesScope(
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      migratedFromLegacySingleton: migratedFromLegacy,
      localDocs: localDocs,
      currentDigests: currentDigests,
      prevDigests: prevDigests,
      baseTombstones: baseTombs,
      passiveRemoteTombstones: passiveRemoteTombstones,
      profileItems: profileItems,
      e2eeEnabled: config.canSyncSecretsE2ee,
      remoteSecretsDoc: remoteSecretsDoc,
      localSecretSlots: localSecretSlots,
      remoteSecretSlots: remoteSecretSlots,
      secretItems: secretItems,
    );
  }
}
