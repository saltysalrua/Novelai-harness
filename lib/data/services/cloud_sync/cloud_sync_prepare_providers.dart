part of '../cloud_sync_service.dart';

/// 阶段一预览作用域准备：供应商档案与 E2EE 逐槽位密钥
extension _CloudSyncPrepareProvidersExt on CloudSyncService {
  static final String _defaultSemanticSearchDigest =
      CloudSyncCodecs.stableJsonDigest(
        const AppConfig().semanticSearch.toPublicJson(),
      );

  static final String _defaultProviderSelectionDigest =
      CloudSyncCodecs.stableJsonDigest(
        CloudSyncCodecs.extractProviderSelection(const AppConfig()),
      );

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

    final localSnap = _buildLocalProviderSnapshots(
      scopeId: scopeId,
      localConfig: localConfig,
      localTrackDigests: localTrackDigests,
      prevDigests: prevDigests,
      state: state,
      nowUtc: nowUtc,
    );
    final remoteResolved = _resolveRemoteProviderDocs(
      remoteDocs: remoteDocs,
      providerNamesById: localSnap.providerNamesById,
      mcpNamesById: localSnap.mcpNamesById,
      novelAiKeyNamesById: localSnap.novelAiKeyNamesById,
    );
    final baseTombs = _buildProviderTombstones(
      scopeId: scopeId,
      state: state,
      prevDigests: prevDigests,
      localDocs: localSnap.builder.localDocs,
      nowUtc: nowUtc,
    );

    final classified = _buildPreparedDocScope(
      scope: CloudSyncScope.providerProfiles,
      mode: mode,
      usedCursor: usedCursor && !remoteResolved.migratedFromLegacy,
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      localDocs: localSnap.builder.localDocs,
      currentDigests: localSnap.builder.currentDigests,
      prevDigests: prevDigests,
      baseTombstones: baseTombs,
      remoteDocs: const [],
      remoteDocsMapOverride: remoteResolved.remoteProfileDocsMap,
      factoryDefaultKeys: localSnap.builder.factoryDefaultKeys,
      preferRemoteOnFirstFactoryDefaultTie: true,
      baseDocPayloads: basePayloads,
      localReliableTsByKey: localSnap.builder.localReliableTsByKey,
      clockOffsetMs: clockOffsetMs,
      allowStructuredMerge: true,
      describeItem: (key, local, remote) => _describeProviderProfileItem(
        key: key,
        local: local,
        remote: remote,
        providerNamesById: localSnap.providerNamesById,
      ),
    );

    final secrets = await _prepareProviderSecretSlots(
      config: config,
      mode: mode,
      usedCursor: usedCursor,
      localConfig: localConfig,
      prevDigests: prevDigests,
      remoteSecretsDoc: remoteResolved.remoteSecretsDoc,
      providerNamesById: localSnap.providerNamesById,
      mcpNamesById: localSnap.mcpNamesById,
      novelAiKeyNamesById: localSnap.novelAiKeyNamesById,
      warnings: warnings,
    );

    return _PreparedProviderProfilesScope(
      remoteRev: remoteRev,
      prevCursor: prevCursor,
      migratedFromLegacySingleton: remoteResolved.migratedFromLegacy,
      localDocs: classified.localDocs,
      currentDigests: classified.currentDigests,
      prevDigests: prevDigests,
      baseTombstones: baseTombs,
      passiveRemoteTombstones: classified.passiveRemoteTombstones,
      profileItems: classified.items,
      e2eeEnabled: config.canSyncSecretsE2ee,
      secretsDecryptFailed: secrets.decryptFailed,
      remoteSecretsDoc: remoteResolved.remoteSecretsDoc,
      localSecretSlots: secrets.localSlots,
      remoteSecretSlots: secrets.remoteSlots,
      localSecretSlotOrigins: secrets.localOrigins,
      remoteSecretSlotOrigins: secrets.remoteOrigins,
      secretItems: secrets.items,
    );
  }

  ({
    _LocalDocSnapshotBuilder builder,
    Map<String, String> providerNamesById,
    Map<String, String> mcpNamesById,
    Map<String, String> novelAiKeyNamesById,
  })
  _buildLocalProviderSnapshots({
    required String scopeId,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required Map<String, String> prevDigests,
    required CloudSyncState state,
    required DateTime nowUtc,
  }) {
    final builder = _LocalDocSnapshotBuilder(
      scopeId: scopeId,
      prevDigests: prevDigests,
      state: state,
      nowUtc: nowUtc,
      localTrackDigests: localTrackDigests,
    );
    final providerNamesById = <String, String>{};
    final mcpNamesById = <String, String>{};
    final novelAiKeyNamesById = <String, String>{
      for (final key in localConfig.novelAiKeys)
        if (key.name.trim().isNotEmpty) key.id: key.name.trim(),
    };

    for (final provider in localConfig.llmProviders) {
      providerNamesById[provider.id] = provider.name;
      builder.addDoc(
        docKey: '${CloudSyncCodecs.llmProviderDocPrefix}${provider.id}',
        payload: CloudSyncCodecs.extractRedactedLlmProvider(provider),
        isFactoryDefault: CloudSyncCodecs.isFactoryDefaultLlmProvider(provider),
      );
    }

    for (final server in localConfig.mcpServers) {
      if (server.transport != McpTransportType.http) continue;
      mcpNamesById[server.id] = server.name;
      builder.addDoc(
        docKey: '${CloudSyncCodecs.mcpHttpDocPrefix}${server.id}',
        payload: CloudSyncCodecs.extractRedactedHttpMcp(server),
      );
    }

    final semanticPayload = localConfig.semanticSearch.toPublicJson();
    final semanticDigest = CloudSyncCodecs.stableJsonDigest(semanticPayload);
    builder.addDoc(
      docKey: CloudSyncCodecs.semanticSearchDocKey,
      payload: semanticPayload,
      precomputedDigest: semanticDigest,
      isFactoryDefault: semanticDigest == _defaultSemanticSearchDigest,
    );

    final selectionPayload = CloudSyncCodecs.extractProviderSelection(
      localConfig,
    );
    final selectionDigest = CloudSyncCodecs.stableJsonDigest(selectionPayload);
    builder.addDoc(
      docKey: CloudSyncCodecs.providerSelectionDocKey,
      payload: selectionPayload,
      precomputedDigest: selectionDigest,
      isFactoryDefault: selectionDigest == _defaultProviderSelectionDigest,
    );

    return (
      builder: builder,
      providerNamesById: providerNamesById,
      mcpNamesById: mcpNamesById,
      novelAiKeyNamesById: novelAiKeyNamesById,
    );
  }

  ({
    CloudSyncDocumentRecord? remoteSecretsDoc,
    Map<String, CloudSyncDocumentRecord> remoteProfileDocsMap,
    bool migratedFromLegacy,
  })
  _resolveRemoteProviderDocs({
    required List<CloudSyncDocumentRecord> remoteDocs,
    required Map<String, String> providerNamesById,
    required Map<String, String> mcpNamesById,
    required Map<String, String> novelAiKeyNamesById,
  }) {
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
      } else if (d.docKey == CloudSyncCodecs.providerSelectionDocKey) {
        final rawNaiKeys = d.payload['novelAiKeys'];
        if (rawNaiKeys is List) {
          for (final item in rawNaiKeys) {
            if (item is! Map) continue;
            final id = (item['id'] as String?)?.trim() ?? '';
            final name = (item['name'] as String?)?.trim() ?? '';
            if (id.isNotEmpty && name.isNotEmpty) {
              novelAiKeyNamesById.putIfAbsent(id, () => name);
            }
          }
        }
      }
    }

    return (
      remoteSecretsDoc: remoteSecretsDoc,
      remoteProfileDocsMap: remoteProfileDocsMap,
      migratedFromLegacy: migratedFromLegacy,
    );
  }

  Map<String, DateTime> _buildProviderTombstones({
    required String scopeId,
    required CloudSyncState state,
    required Map<String, String> prevDigests,
    required Map<String, CloudSyncDocumentRecord> localDocs,
    required DateTime nowUtc,
  }) {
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
    return baseTombs;
  }

  ({
    String title,
    String subtitle,
    String? localSummary,
    String? remoteSummary,
    List<CloudSyncFieldDiff> fieldDiffs,
  })
  _describeProviderProfileItem({
    required String key,
    required CloudSyncDocumentRecord? local,
    required CloudSyncDocumentRecord? remote,
    required Map<String, String> providerNamesById,
  }) {
    final activeRemote = (remote != null && !remote.isDeleted) ? remote : null;
    if (key.startsWith(CloudSyncCodecs.llmProviderDocPrefix)) {
      final id = key.substring(CloudSyncCodecs.llmProviderDocPrefix.length);
      final localModels = switch (local?.payload['models']) {
        final List<Object?> models => models.length,
        _ => 0,
      };
      final remoteModels = switch (activeRemote?.payload['models']) {
        final List<Object?> models => models.length,
        _ => 0,
      };
      return (
        title:
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            id,
        subtitle: 'LLM 供应商档案 (密钥本地保留)',
        localSummary: local != null
            ? '${local.payload['baseUrl'] ?? ''} · $localModels 个模型'
            : null,
        remoteSummary: activeRemote != null
            ? '${activeRemote.payload['baseUrl'] ?? ''} · $remoteModels 个模型'
            : null,
        fieldDiffs: CloudSyncCodecs.diffLlmProvider(
          local?.payload,
          activeRemote?.payload,
        ),
      );
    }
    if (key.startsWith(CloudSyncCodecs.mcpHttpDocPrefix)) {
      final id = key.substring(CloudSyncCodecs.mcpHttpDocPrefix.length);
      return (
        title:
            (local?.payload['name'] as String?) ??
            (activeRemote?.payload['name'] as String?) ??
            id,
        subtitle: 'HTTP MCP 服务',
        localSummary: local != null
            ? (local.payload['url'] as String? ?? '')
            : null,
        remoteSummary: activeRemote != null
            ? (activeRemote.payload['url'] as String? ?? '')
            : null,
        fieldDiffs: CloudSyncCodecs.diffHttpMcp(
          local?.payload,
          activeRemote?.payload,
        ),
      );
    }
    if (key == CloudSyncCodecs.semanticSearchDocKey) {
      return (
        title: '语义检索与重排配置',
        subtitle: '语义搜索档案',
        localSummary: local != null
            ? '${local.payload['embeddingModel'] ?? '未配置'}'
            : null,
        remoteSummary: activeRemote != null
            ? '${activeRemote.payload['embeddingModel'] ?? '未配置'}'
            : null,
        fieldDiffs: CloudSyncCodecs.diffGenericMap(
          local?.payload,
          activeRemote?.payload,
        ),
      );
    }
    return (
      title: '当前生效供应商与编辑模型',
      subtitle: '激活选择',
      localSummary: local != null
          ? '当前: ${providerNamesById[local.payload['activeLlmProviderId']] ?? local.payload['activeLlmProviderId']}'
          : null,
      remoteSummary: activeRemote != null
          ? '当前: ${providerNamesById[activeRemote.payload['activeLlmProviderId']] ?? activeRemote.payload['activeLlmProviderId']}'
          : null,
      fieldDiffs: CloudSyncCodecs.diffProviderSelection(
        local?.payload,
        activeRemote?.payload,
      ),
    );
  }

  Future<
    ({
      Map<String, String> localSlots,
      Map<String, String> remoteSlots,
      Map<String, String> localOrigins,
      Map<String, String> remoteOrigins,
      List<_PreparedSecretSlotItem> items,
      bool decryptFailed,
    })
  >
  _prepareProviderSecretSlots({
    required CloudSyncConfig config,
    required PromptLibrarySyncMode mode,
    required bool usedCursor,
    required AppConfig localConfig,
    required Map<String, String> prevDigests,
    required CloudSyncDocumentRecord? remoteSecretsDoc,
    required Map<String, String> providerNamesById,
    required Map<String, String> mcpNamesById,
    required Map<String, String> novelAiKeyNamesById,
    required List<String> warnings,
  }) async {
    if (!config.canSyncSecretsE2ee) {
      return (
        localSlots: const <String, String>{},
        remoteSlots: const <String, String>{},
        localOrigins: const <String, String>{},
        remoteOrigins: const <String, String>{},
        items: const <_PreparedSecretSlotItem>[],
        decryptFailed: false,
      );
    }

    final localSlots = CloudSyncCodecs.extractSecretSlots(localConfig);
    final localOrigins = CloudSyncCodecs.extractSecretSlotOrigins(localConfig);
    var remoteSlots = const <String, String>{};
    var remoteOrigins = const <String, String>{};

    if (remoteSecretsDoc != null && !remoteSecretsDoc.isDeleted) {
      try {
        final decrypted = await CloudSyncCrypto.decryptJsonAsync(
          remoteSecretsDoc.payload,
          passphrase: config.e2eePassphrase,
        );
        remoteSlots = CloudSyncCodecs.extractSecretSlotsFromBundle(decrypted);
        remoteOrigins = CloudSyncCodecs.extractSecretSlotOriginsFromBundle(
          decrypted,
        );
      } on CloudSyncCryptoException catch (e) {
        warnings.add('密钥解密失败：${e.message}');
        return (
          localSlots: localSlots,
          remoteSlots: remoteSlots,
          localOrigins: localOrigins,
          remoteOrigins: remoteOrigins,
          items: const <_PreparedSecretSlotItem>[],
          decryptFailed: true,
        );
      }
    }

    final remoteSecretsOmittedByCursor =
        usedCursor &&
        remoteSecretsDoc == null &&
        mode == PromptLibrarySyncMode.merge;
    if (remoteSecretsOmittedByCursor) {
      return (
        localSlots: localSlots,
        remoteSlots: remoteSlots,
        localOrigins: localOrigins,
        remoteOrigins: remoteOrigins,
        items: const <_PreparedSecretSlotItem>[],
        decryptFailed: false,
      );
    }
    final allSlots = <String>{...localSlots.keys, ...remoteSlots.keys}.toList()
      ..sort();
    final secretItems = <_PreparedSecretSlotItem>[];

    for (final slot in allSlots) {
      final lv = localSlots[slot];
      final rv = remoteSlots[slot];
      final lo = localOrigins[slot];
      final ro = remoteOrigins[slot];
      if (lv == rv && lo == ro) continue;

      final lDigest = lv != null ? CloudSyncCodecs.stableJsonDigest(lv) : null;
      final rDigest = rv != null ? CloudSyncCodecs.stableJsonDigest(rv) : null;
      final prevSlotDigest = prevDigests['secret_slot:$slot'];
      final prevSlotOrigin = prevDigests['secret_slot_origin:$slot'];

      final classified = _classifySecretSlot(
        mode: mode,
        lv: lv,
        rv: rv,
        lo: lo,
        ro: ro,
        lDigest: lDigest,
        rDigest: rDigest,
        prevSlotDigest: prevSlotDigest,
        prevSlotOrigin: prevSlotOrigin,
      );
      final maskedLocal = lv != null ? CloudSyncCodecs.maskSecret(lv) : null;
      final maskedRemote = rv != null ? CloudSyncCodecs.maskSecret(rv) : null;
      secretItems.add(
        _PreparedSecretSlotItem(
          slotKey: slot,
          localValue: lv,
          remoteValue: rv,
          diffItem: CloudSyncDiffItem(
            id: _diffItemId(CloudSyncScope.providerProfiles, 'secret:$slot'),
            scope: CloudSyncScope.providerProfiles,
            itemKey: 'secret:$slot',
            title: _secretSlotTitle(
              slot,
              providerNamesById,
              mcpNamesById,
              novelAiKeyNamesById,
            ),
            subtitle: 'API 密钥 (E2EE 加密)',
            action: _outcomeToDiffAction(classified.outcome),
            localSummary: maskedLocal ?? '(本地未配置)',
            remoteSummary: maskedRemote ?? '(云端未配置)',
            fieldDiffs: [
              CloudSyncFieldDiff(
                field: '密钥指纹 (已脱敏)',
                localValue: maskedLocal ?? '(未配置)',
                remoteValue: maskedRemote ?? '(未配置)',
              ),
              if (lo != ro)
                CloudSyncFieldDiff(
                  field: '绑定端点源',
                  localValue: lo ?? '(未绑定)',
                  remoteValue: ro ?? '(未绑定)',
                ),
            ],
            remoteUpdatedAt: remoteSecretsDoc?.updatedAt,
            defaultResolution: classified.defaultResolution,
            isSecret: true,
          ),
        ),
      );
    }

    return (
      localSlots: localSlots,
      remoteSlots: remoteSlots,
      localOrigins: localOrigins,
      remoteOrigins: remoteOrigins,
      items: secretItems,
      decryptFailed: false,
    );
  }

  ({_ThreeWayOutcome outcome, CloudSyncResolution defaultResolution})
  _classifySecretSlot({
    required PromptLibrarySyncMode mode,
    required String? lv,
    required String? rv,
    required String? lo,
    required String? ro,
    required String? lDigest,
    required String? rDigest,
    required String? prevSlotDigest,
    required String? prevSlotOrigin,
  }) {
    if (mode == PromptLibrarySyncMode.forcePush) {
      return (
        outcome: lv != null
            ? _ThreeWayOutcome.upload
            : _ThreeWayOutcome.deleteRemote,
        defaultResolution: CloudSyncResolution.keepLocal,
      );
    }
    if (mode == PromptLibrarySyncMode.forcePull) {
      return (
        outcome: rv != null
            ? _ThreeWayOutcome.download
            : _ThreeWayOutcome.deleteLocal,
        defaultResolution: CloudSyncResolution.keepRemote,
      );
    }
    final localMatchesPrev =
        prevSlotDigest != null &&
        prevSlotDigest == lDigest &&
        prevSlotOrigin == lo;
    final remoteMatchesPrev =
        prevSlotDigest != null &&
        prevSlotDigest == rDigest &&
        prevSlotOrigin == ro;
    if (lv != null && rv == null) {
      return (
        outcome: localMatchesPrev
            ? _ThreeWayOutcome.conflict
            : _ThreeWayOutcome.upload,
        defaultResolution: CloudSyncResolution.keepLocal,
      );
    }
    if (lv == null && rv != null) {
      return (
        outcome: remoteMatchesPrev
            ? _ThreeWayOutcome.conflict
            : _ThreeWayOutcome.download,
        defaultResolution: CloudSyncResolution.keepRemote,
      );
    }
    if (remoteMatchesPrev) {
      return (
        outcome: _ThreeWayOutcome.upload,
        defaultResolution: CloudSyncResolution.keepLocal,
      );
    }
    if (localMatchesPrev) {
      return (
        outcome: _ThreeWayOutcome.download,
        defaultResolution: CloudSyncResolution.keepRemote,
      );
    }
    return (
      outcome: _ThreeWayOutcome.conflict,
      defaultResolution: CloudSyncResolution.keepLocal,
    );
  }
}
