part of '../cloud_sync_service.dart';

extension _CloudSyncLocalTracking on CloudSyncService {
  static Map<String, String> computeTrackDigests(AppConfig localConfig) {
    final digests = <String, String>{};
    final ppScope = CloudSyncScope.providerProfiles.id;
    for (final provider in localConfig.llmProviders) {
      final key = '${CloudSyncCodecs.llmProviderDocPrefix}${provider.id}';
      digests['$ppScope:$key'] = CloudSyncCodecs.stableJsonDigest(
        CloudSyncCodecs.extractRedactedLlmProvider(provider),
      );
    }
    for (final server in localConfig.mcpServers) {
      if (server.transport != McpTransportType.http) continue;
      final key = '${CloudSyncCodecs.mcpHttpDocPrefix}${server.id}';
      digests['$ppScope:$key'] = CloudSyncCodecs.stableJsonDigest(
        CloudSyncCodecs.extractRedactedHttpMcp(server),
      );
    }
    digests['$ppScope:${CloudSyncCodecs.semanticSearchDocKey}'] =
        CloudSyncCodecs.stableJsonDigest(
          localConfig.semanticSearch.toPublicJson(),
        );
    digests['$ppScope:${CloudSyncCodecs.providerSelectionDocKey}'] =
        CloudSyncCodecs.stableJsonDigest(
          CloudSyncCodecs.extractProviderSelection(localConfig),
        );

    final prefScope = CloudSyncScope.preferences.id;
    final prefPayload = CloudSyncCodecs.extractSyncablePreferences(localConfig);
    digests['$prefScope:main'] = CloudSyncCodecs.stableJsonDigest({
      'preferences': prefPayload,
      'watermarkImagePath': localConfig.watermarkConfig.imagePath?.trim() ?? '',
    });

    final abScope = CloudSyncScope.agentBundle.id;
    for (final preset in localConfig.presets) {
      if (preset.isBuiltin) continue;
      digests['$abScope:preset:${preset.id}'] =
          CloudSyncCodecs.stableJsonDigest(preset.toJson());
    }
    for (final tool in localConfig.customTools) {
      digests['$abScope:tool:${tool.name}'] = CloudSyncCodecs.stableJsonDigest(
        tool.toJson(),
      );
    }
    for (final skill in localConfig.customSkills) {
      if (skill.isBuiltin) continue;
      digests['$abScope:skill:${skill.id}'] = CloudSyncCodecs.stableJsonDigest({
        'skill': CloudSyncCodecs.encodeCustomSkillDoc(
          skill,
          resourceBlobHashes: const {},
        ),
        'packageId': skill.packageId ?? '',
        'resourcePaths': skill.resourcePaths,
      });
    }
    return digests;
  }

  Future<void> _recordLocalConfigChangeImpl(
    AppConfig localConfig, {
    DateTime? nowUtc,
  }) async {
    if (_inFlightSync != null) return;
    final state = await _library.loadCloudSyncState();
    final currentTrack = CloudSyncService.computeLocalConfigTrackDigests(
      localConfig,
    );
    final nextDigests = Map<String, String>.from(state.localDocDigests);
    final nextModified = Map<String, String>.from(state.localDocModifiedAt);
    final tsIso = (nowUtc ?? DateTime.now()).toUtc().toIso8601String();
    var mutated = false;

    for (final entry in currentTrack.entries) {
      final compositeKey = entry.key;
      final newDigest = entry.value;
      final prevTracked = nextDigests[compositeKey];
      if (prevTracked == newDigest) continue;

      // 首次初始化本地追踪摘要时，若与上次同步摘要一致，只需补齐追踪基线而不记为新修改。
      final sep = compositeKey.indexOf(':');
      final scopeId = sep > 0 ? compositeKey.substring(0, sep) : '';
      final docKey = sep > 0 ? compositeKey.substring(sep + 1) : '';
      final pushedDigest = state.pushedDocDigests[scopeId]?[docKey];
      nextDigests[compositeKey] = newDigest;
      if (prevTracked != null ||
          (pushedDigest != null && pushedDigest != newDigest) ||
          pushedDigest == null) {
        nextModified[compositeKey] = tsIso;
      }
      mutated = true;
    }

    // 清理已被删除的配置键追踪缓存，避免状态文件无限累积
    final staleKeys = nextDigests.keys
        .where((k) => !currentTrack.containsKey(k))
        .toList(growable: false);
    for (final k in staleKeys) {
      nextDigests.remove(k);
      nextModified.remove(k);
      mutated = true;
    }

    if (!mutated) return;
    await _library.saveCloudSyncState(
      state.copyWith(
        localDocDigests: nextDigests,
        localDocModifiedAt: nextModified,
      ),
    );
  }
}
