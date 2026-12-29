import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync_codecs.dart';

/// `/api/v2/sync/pull` 请求的游标与全量范围规划结果。
class CloudSyncPullRequest {
  const CloudSyncPullRequest({
    required this.enabledScopes,
    required this.cursors,
    required this.fullScopes,
  });

  static const int defaultPageLimit = 200;
  static const int maxPullPages = 100;

  final List<CloudSyncScope> enabledScopes;
  final Map<String, int> cursors;
  final List<String> fullScopes;

  Map<String, dynamic> toPayload(
    String normalizedNamespace, {
    int? pageLimit = defaultPageLimit,
    Map<String, Map<String, Object>>? pageCursors,
    List<CloudSyncScope>? scopesOverride,
  }) {
    final effectiveScopes = scopesOverride ?? enabledScopes;
    final scopeIds = [for (final scope in effectiveScopes) scope.id];
    final scopeIdSet = scopeIds.toSet();
    final effectiveCursors = scopesOverride == null
        ? cursors
        : {
            for (final entry in cursors.entries)
              if (scopeIdSet.contains(entry.key)) entry.key: entry.value,
          };
    final effectiveFullScopes = scopesOverride == null
        ? fullScopes
        : [
            for (final scopeId in fullScopes)
              if (scopeIdSet.contains(scopeId)) scopeId,
          ];
    return {
      'namespace': normalizedNamespace,
      'scopes': scopeIds,
      'cursors': effectiveCursors,
      'fullScopes': effectiveFullScopes,
      'pageLimit': ?pageLimit,
      if (pageCursors != null && pageCursors.isNotEmpty)
        'pageCursors': pageCursors,
    };
  }
}

/// 阶段一预览计划规划器：负责预算短路、游标/全量范围决策、v1 降级计划构建与差异聚合。
///
/// 纯规划逻辑不触发任何本地或远端写入，保证 `previewSync` 的零副作用语义。
class CloudSyncPreviewPlanner {
  const CloudSyncPreviewPlanner();

  /// 自动同步命中每日请求预算时返回短路计划（零网络请求、零副作用）。
  CloudSyncPlan buildBudgetSkippedPlan({
    required PromptLibrarySyncMode mode,
    required CloudSyncState state,
    required int usedToday,
    required int budget,
    required DateTime nowUtc,
  }) {
    return CloudSyncPlan(
      mode: mode,
      items: const [],
      warnings: ['今日自动同步请求已达上限 ($usedToday/$budget)，已暂停自动同步以保护免费额度'],
      workerProtocolVersion: state.lastWorkerProtocolVersion,
      httpRequests: 0,
      dailyRequestsUsed: usedToday,
      dailyRequestBudget: budget,
      skippedByBudget: true,
      generatedAt: nowUtc,
    );
  }

  /// 计算每个启用模块应发送增量游标还是强制全量拉取。
  CloudSyncPullRequest buildPullRequest({
    required CloudSyncConfig config,
    required CloudSyncState state,
    required AppConfig localConfig,
    required PromptLibrarySyncMode mode,
  }) {
    final enabledList = CloudSyncScope.orderedAll
        .where(config.isScopeEnabled)
        .toList(growable: false);
    final cursors = <String, int>{};
    final fullScopes = <String>[];

    for (final scope in enabledList) {
      final rev = state.scopeRevisions[scope.id];
      final scopeDigests = state.pushedDocDigests[scope.id];
      final needsProviderGranularMigration =
          scope == CloudSyncScope.providerProfiles &&
          (scopeDigests?.containsKey(CloudSyncCodecs.legacyProfilesDocKey) ??
              false) &&
          !(scopeDigests?.keys.any(CloudSyncCodecs.isGranularProviderDocKey) ??
              false);
      final effectiveScopeDigests = scopeDigests ?? const <String, String>{};
      final hasSyncedE2eeSecretsBaseline =
          effectiveScopeDigests.containsKey(
            CloudSyncCodecs.secretsE2eeDocKey,
          ) ||
          effectiveScopeDigests.keys.any((k) => k.startsWith('secret_slot:'));
      final hasHydrationPendingNovelAiKey =
          localConfig.novelAiKeys.any((k) => k.apiKey.trim().isEmpty) &&
          !effectiveScopeDigests.containsKey(CloudSyncCodecs.secretsE2eeDocKey);
      // 若开启了 E2EE 且尚未建立密钥同步基线（例如先未开 E2EE 同步了账号名称，后开启 E2EE），
      // 或存在仅同步了名称但缺密钥的 NovelAI 槽位，或本机密钥相对上次同步发生变动，
      // 均拉取完整 provider_profiles 以便与远端 secrets_e2ee 逐槽位无损合并。
      final needsE2eeSecretsFullPull =
          scope == CloudSyncScope.providerProfiles &&
          config.canSyncSecretsE2ee &&
          (!hasSyncedE2eeSecretsBaseline ||
              hasHydrationPendingNovelAiKey ||
              hasLocalSecretSlotChanges(localConfig, effectiveScopeDigests));
      if (mode == PromptLibrarySyncMode.forcePull ||
          mode == PromptLibrarySyncMode.forcePush ||
          rev == null ||
          rev <= 0 ||
          needsProviderGranularMigration ||
          needsE2eeSecretsFullPull) {
        fullScopes.add(scope.id);
      } else {
        cursors[scope.id] = rev;
      }
    }

    return CloudSyncPullRequest(
      enabledScopes: enabledList,
      cursors: cursors,
      fullScopes: fullScopes,
    );
  }

  /// 判断本机 E2EE 密钥槽位或其绑定端点源相对上次同步记录是否发生变更。
  bool hasLocalSecretSlotChanges(
    AppConfig localConfig,
    Map<String, String> prevDigests,
  ) {
    final currentSlots = CloudSyncCodecs.extractSecretSlots(localConfig);
    final currentOrigins = CloudSyncCodecs.extractSecretSlotOrigins(
      localConfig,
    );
    final prevSlotKeys = prevDigests.keys
        .where((k) => k.startsWith('secret_slot:'))
        .map((k) => k.substring('secret_slot:'.length))
        .toSet();
    final prevOriginKeys = prevDigests.keys
        .where((k) => k.startsWith('secret_slot_origin:'))
        .map((k) => k.substring('secret_slot_origin:'.length))
        .toSet();
    final allKeys = {
      ...currentSlots.keys,
      ...prevSlotKeys,
      ...currentOrigins.keys,
      ...prevOriginKeys,
    };
    for (final slot in allKeys) {
      final val = currentSlots[slot];
      final curDigest = val != null
          ? CloudSyncCodecs.stableJsonDigest(val)
          : null;
      if (prevDigests['secret_slot:$slot'] != curDigest) {
        return true;
      }
      if (prevDigests['secret_slot_origin:$slot'] != currentOrigins[slot]) {
        return true;
      }
    }
    return false;
  }

  /// Worker 返回 404 时构建 v1 兼容模式预览计划。
  CloudSyncPlan buildLegacyV1FallbackPlan({
    required PromptLibrarySyncMode mode,
    required int httpRequests,
    required int dailyRequestsUsed,
    required int dailyRequestBudget,
    required DateTime nowUtc,
    required Object executionContext,
  }) {
    return CloudSyncPlan(
      mode: mode,
      items: [
        CloudSyncDiffItem(
          id: 'legacy_v1::prompt_library',
          scope: CloudSyncScope.promptLibrary,
          itemKey: 'legacy_v1',
          title: '词组合预设库 (Worker v1 兼容模式)',
          subtitle: '检测到旧版 Worker，仅同步词库条目',
          action: mode == PromptLibrarySyncMode.forcePush
              ? CloudSyncDiffAction.upload
              : CloudSyncDiffAction.download,
          defaultResolution: mode == PromptLibrarySyncMode.forcePush
              ? CloudSyncResolution.keepLocal
              : CloudSyncResolution.keepRemote,
        ),
      ],
      warnings: const [
        '当前云端 Worker 仍为旧版 v1，本次仅同步词库条目；请重新执行 npm run deploy 升级到 v2',
      ],
      workerProtocolVersion: 1,
      httpRequests: httpRequests,
      dailyRequestsUsed: dailyRequestsUsed,
      dailyRequestBudget: dailyRequestBudget,
      generatedAt: nowUtc,
      executionContext: executionContext,
    );
  }
}
