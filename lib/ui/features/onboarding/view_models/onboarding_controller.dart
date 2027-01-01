import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloudflare_worker_deploy_service.dart';
import 'package:novelai_harness/data/services/cloud_sync_service.dart';
import 'package:novelai_harness/data/services/comfyui_service.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/llm_model_fetcher.dart';
import 'package:novelai_harness/data/services/models_dev_catalog.dart';
import 'package:novelai_harness/data/services/novelai_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/ui/core/app_controllers_sync.dart';

/// 首次使用引导领域控制器：
/// 收口全部配置持久化、云同步一键恢复、绘图引擎探测与远程模型拉取，
/// 保持 `onboarding/views/` 与 `onboarding/widgets/` 纯声明式、零数据服务依赖。
class OnboardingController {
  OnboardingController({
    required AppConfig initialConfig,
    ConfigService? configService,
    NovelAiService? novelAiService,
    LlmModelFetcher? modelFetcher,
    ModelsDevCatalog? modelsDevCatalog,
    CloudSyncService? cloudSyncService,
    CloudflareWorkerDeployService? workerDeployService,
  }) : _config = initialConfig,
       _configService = configService ?? ConfigService.instance,
       _novelAiService = novelAiService ?? NovelAiService(),
       _ownsNovelAiService = novelAiService == null,
       _modelFetcher = modelFetcher ?? LlmModelFetcher(),
       _ownsModelFetcher = modelFetcher == null,
       _modelsDevCatalog = modelsDevCatalog ?? ModelsDevCatalog.instance,
       _cloudSyncService = cloudSyncService ?? CloudSyncService.instance,
       _workerDeployService =
           workerDeployService ?? CloudflareWorkerDeployService.instance;

  AppConfig _config;
  final ConfigService _configService;
  final NovelAiService _novelAiService;
  final bool _ownsNovelAiService;
  final LlmModelFetcher _modelFetcher;
  final bool _ownsModelFetcher;
  final ModelsDevCatalog _modelsDevCatalog;
  final CloudSyncService _cloudSyncService;
  final CloudflareWorkerDeployService _workerDeployService;

  AppConfig get config => _config;

  /// 更新并落盘外观/语言偏好，同时立即刷新全局 UI 控制器以实现实时预览。
  Future<AppConfig> updateAppearance({
    AppLocalePreference? localePreference,
    AppThemeModePreference? themeMode,
    AppAccentMode? accentMode,
    String? accentSeedColor,
  }) async {
    final next = _config.copyWith(
      localePreference: localePreference,
      themeMode: themeMode,
      accentMode: accentMode,
      accentSeedColor: accentSeedColor,
    );
    _config = next;
    syncAppControllersFromConfig(next);
    await _saveConfigSafe(next, operation: 'updateAppearance');
    return next;
  }

  /// 测试 Cloudflare Worker 云同步连通性。
  Future<CloudSyncHealth> testCloudSyncConnection({
    required String endpoint,
    required String token,
    required String namespace,
    required bool secretsE2ee,
    required String e2eePassphrase,
  }) {
    final syncConfig = _buildCloudSyncConfig(
      endpoint: endpoint,
      token: token,
      namespace: namespace,
      secretsE2ee: secretsE2ee,
      e2eePassphrase: e2eePassphrase,
    );
    return _cloudSyncService.testConnection(syncConfig);
  }

  /// 保存云同步凭据并从云端一键拉取恢复配置、密钥、词库、预设、会话与用量账本。
  Future<CloudSyncResult> restoreFromCloud({
    required String endpoint,
    required String token,
    required String namespace,
    required bool secretsE2ee,
    required String e2eePassphrase,
    void Function(String stage)? onStatus,
  }) async {
    final syncConfig = _buildCloudSyncConfig(
      endpoint: endpoint,
      token: token,
      namespace: namespace,
      secretsE2ee: secretsE2ee,
      e2eePassphrase: e2eePassphrase,
    );

    // 先保存云同步连接配置，确保即使在同步过程中刷新配置也保留凭据。
    final withCreds = _config.copyWith(
      promptSyncEndpoint: syncConfig.endpoint,
      promptSyncToken: syncConfig.token,
      promptSyncNamespace: syncConfig.namespace,
      cloudSyncEnabledScopes: CloudSyncScope.toIdList(syncConfig.enabledScopes),
      cloudSyncSecretsE2ee: syncConfig.syncSecretsE2ee,
      cloudSyncE2eePassphrase: syncConfig.e2eePassphrase,
    );
    _config = withCreds;
    await _configService.saveConfig(withCreds);

    final usageLedger = UsageLedgerService();
    final sessionLog = SessionLogService();
    final skillPackageService = SkillPackageService();
    try {
      await Future.wait<void>([usageLedger.init(), sessionLog.init()]);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingController',
        operation: 'initCloudRestoreServices',
        error: error,
        stackTrace: stackTrace,
      );
    }

    final host = _OnboardingCloudSyncHost(
      read: () => _config,
      apply: (nextConfig) async {
        // 保留本机云同步连接参数，避免远端旧配置覆盖刚填好的凭据。
        final merged = nextConfig.copyWith(
          promptSyncEndpoint: syncConfig.endpoint,
          promptSyncToken: syncConfig.token,
          promptSyncNamespace: syncConfig.namespace,
          cloudSyncSecretsE2ee: syncConfig.syncSecretsE2ee,
          cloudSyncE2eePassphrase: syncConfig.e2eePassphrase,
        );
        _config = merged;
        syncAppControllersFromConfig(merged);
        await _configService.saveConfig(merged);
      },
      usageLedger: usageLedger,
      sessionLog: sessionLog,
      skillPackageService: skillPackageService,
      vectorService: PromptLibraryVectorService.instance,
    );

    try {
      final result = await _cloudSyncService.sync(
        syncConfig,
        adapter: host,
        mode: PromptLibrarySyncMode.merge,
        conflictPolicy: CloudSyncConflictPolicy.preferRemote,
        onStatus: onStatus,
      );
      await usageLedger.flush();
      return result;
    } finally {
      await usageLedger.flush();
    }
  }

  /// 持久化云同步连接凭据（用于首次自动部署完成后立即回填保存）。
  Future<AppConfig> saveCloudSyncCredentials({
    required String endpoint,
    required String token,
    required String namespace,
    required bool secretsE2ee,
    required String e2eePassphrase,
  }) async {
    final syncConfig = _buildCloudSyncConfig(
      endpoint: endpoint,
      token: token,
      namespace: namespace,
      secretsE2ee: secretsE2ee,
      e2eePassphrase: e2eePassphrase,
    );
    final next = _config.copyWith(
      promptSyncEndpoint: syncConfig.endpoint,
      promptSyncToken: syncConfig.token,
      promptSyncNamespace: syncConfig.namespace,
      cloudSyncEnabledScopes: CloudSyncScope.toIdList(syncConfig.enabledScopes),
      cloudSyncSecretsE2ee: syncConfig.syncSecretsE2ee,
      cloudSyncE2eePassphrase: syncConfig.e2eePassphrase,
    );
    _config = next;
    await _saveConfigSafe(next, operation: 'saveCloudSyncCredentials');
    return next;
  }

  // ---------------------------------------------------------------------------
  // Cloudflare Worker 自动部署代理（供首次使用一键部署弹窗复用）
  // ---------------------------------------------------------------------------

  String? inferWorkerScriptName(String endpoint) =>
      CloudflareWorkerDeployService.inferFromEndpoint(endpoint).scriptName;

  String generateSyncToken() =>
      CloudflareWorkerDeployService.generateSyncToken();

  Future<CloudflareDeployProfile> loadDeployProfile() =>
      _workerDeployService.loadLocalProfile();

  Future<void> saveDeployProfile(CloudflareDeployProfile profile) =>
      _workerDeployService.saveLocalProfile(profile);

  Future<void> clearSavedDeployToken() =>
      _workerDeployService.clearSavedApiToken();

  Future<List<CloudflareAccountInfo>> fetchCloudflareAccounts(
    String apiToken,
  ) => _workerDeployService.listAccounts(apiToken);

  Future<CloudflareAccountOverview> inspectCloudflareAccount({
    required String apiToken,
    required String accountId,
  }) => _workerDeployService.inspectAccount(
    apiToken: apiToken,
    accountId: accountId,
  );

  Future<CloudflareWorkerDeployResult> upgradeCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String endpoint,
    required String token,
    required String namespace,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) {
    final currentCfg = _buildCloudSyncConfig(
      endpoint: endpoint,
      token: token,
      namespace: namespace,
      secretsE2ee: _config.cloudSyncSecretsE2ee,
      e2eePassphrase: _config.cloudSyncE2eePassphrase,
    );
    return _workerDeployService.upgradeExistingWorker(
      apiToken: apiToken,
      accountId: accountId,
      scriptName: scriptName,
      currentSyncConfig: currentCfg.isConfigured ? currentCfg : null,
      healthChecker: _cloudSyncService.testConnection,
      onStage: onStage,
    );
  }

  Future<CloudflareWorkerDeployResult> bootstrapCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String syncToken,
    required String databaseName,
    String? existingDatabaseId,
    String? registerSubdomain,
    required String namespace,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) {
    final trimmedNs = namespace.trim();
    return _workerDeployService.bootstrapNewWorker(
      apiToken: apiToken,
      accountId: accountId,
      scriptName: scriptName,
      syncToken: syncToken,
      databaseName: databaseName,
      existingDatabaseId: existingDatabaseId,
      registerSubdomain: registerSubdomain,
      namespace: trimmedNs.isEmpty ? 'default' : trimmedNs,
      healthChecker: _cloudSyncService.testConnection,
      onStage: onStage,
    );
  }

  /// 验证 NovelAI API Key 并拉取账号订阅等级与点数。
  Future<NaiAccountInfo> verifyNovelAiKey(String apiKey) {
    return _novelAiService.fetchAccountInfo(apiKey: apiKey.trim());
  }

  /// 探测 ComfyUI PromptToolkit AI Bridge 连通性。
  Future<ComfyUiBridgeState> verifyComfyUiBridge(String baseUrl) async {
    final normalized = _normalizeComfyBaseUrl(baseUrl);
    final service = ComfyUiService(baseUrl: normalized);
    try {
      return await service.fetchBridgeState();
    } finally {
      service.close();
    }
  }

  /// 保存绘图引擎配置（安全保留老用户多账号 NovelAI Key 列表，绝不覆盖未修改的槽位）。
  Future<AppConfig> saveDrawingConfig({
    required bool comfyUiEnabled,
    required String novelAiKey,
    required bool opusFreeMode,
    required String comfyUiBaseUrl,
  }) async {
    final trimmedKey = novelAiKey.trim();
    final normalizedComfy = _normalizeComfyBaseUrl(comfyUiBaseUrl);

    var next = _config.copyWith(
      comfyUiEnabled: comfyUiEnabled,
      opusFreeMode: opusFreeMode,
      comfyUiBaseUrl: normalizedComfy.isNotEmpty
          ? normalizedComfy
          : _config.comfyUiBaseUrl,
    );

    // 仅当用户输入了非空 Key，或原激活 Key 非空且用户显式改动时才更新激活槽位；
    // 全新空输入跳过时保持原样，保护已有配置。
    if (!comfyUiEnabled &&
        trimmedKey.isNotEmpty &&
        trimmedKey != _config.novelAiKey) {
      next = next.copyWith(novelAiKey: trimmedKey);
    }

    _config = next;
    await _saveConfigSafe(next, operation: 'saveDrawingConfig');
    return next;
  }

  /// 拉取远程 LLM 模型列表（同步加载 models.dev 元数据以补全上下文窗口与能力标记）。
  Future<RemoteModelFetchResult> fetchLlmModels({
    required String baseUrl,
    required LlmProtocol protocol,
    required String apiKey,
    List<LlmModelConfig> existingModels = const [],
  }) async {
    if (!_modelsDevCatalog.isLoaded) {
      try {
        await _modelsDevCatalog.ensureLoaded();
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'OnboardingController',
          operation: 'ensureModelsDevCatalogLoaded',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return _modelFetcher.fetchRemoteModels(
      baseUrl: baseUrl.trim(),
      protocol: protocol,
      apiKey: apiKey.trim(),
      existingModels: existingModels,
    );
  }

  /// 保存 AI 助手供应商与默认对话模型（保留老用户的其他供应商，仅更新目标供应商并设为激活）。
  Future<AppConfig> saveLlmConfig({
    required String? editingProviderId,
    required String name,
    required LlmProtocol protocol,
    required String baseUrl,
    required String apiKey,
    required List<LlmModelConfig> models,
    required String activeModelId,
  }) async {
    final trimmedUrl = baseUrl.trim();
    final trimmedKey = apiKey.trim();
    final trimmedModelId = activeModelId.trim();
    final trimmedName = name.trim().isEmpty ? 'AI' : name.trim();

    // 若既没填 Key 也没改动自定义模型，视为跳过，不破坏已有供应商列表。
    if (trimmedUrl.isEmpty && trimmedKey.isEmpty) {
      return _config;
    }

    final existingProviders = _config.llmProviders.isNotEmpty
        ? List<LlmProviderConfig>.of(_config.llmProviders)
        : List<LlmProviderConfig>.of(LlmProviderConfig.defaultProviders);

    final effectiveModels = List<LlmModelConfig>.of(models);
    if (trimmedModelId.isNotEmpty &&
        !effectiveModels.any((m) => m.id == trimmedModelId)) {
      effectiveModels.insert(
        0,
        LlmModelConfig(id: trimmedModelId, name: trimmedModelId),
      );
    }

    final resolvedActiveModelId = trimmedModelId.isNotEmpty
        ? trimmedModelId
        : (effectiveModels.isNotEmpty ? effectiveModels.first.id : '');

    final targetId = editingProviderId != null && editingProviderId.isNotEmpty
        ? editingProviderId
        : 'provider_${DateTime.now().millisecondsSinceEpoch}';

    final existingIndex = existingProviders.indexWhere((p) => p.id == targetId);
    if (existingIndex >= 0) {
      final prev = existingProviders[existingIndex];
      existingProviders[existingIndex] = prev.copyWith(
        name: trimmedName,
        protocol: protocol,
        baseUrl: trimmedUrl.isNotEmpty ? trimmedUrl : prev.baseUrl,
        apiKey: trimmedKey,
        models: effectiveModels.isNotEmpty ? effectiveModels : prev.models,
        activeModelId: resolvedActiveModelId.isNotEmpty
            ? resolvedActiveModelId
            : prev.activeModelId,
      );
    } else {
      existingProviders.add(
        LlmProviderConfig(
          id: targetId,
          name: trimmedName,
          protocol: protocol,
          baseUrl: trimmedUrl,
          apiKey: trimmedKey,
          models: effectiveModels,
          activeModelId: resolvedActiveModelId,
        ),
      );
    }

    final next = _config.copyWith(
      llmProviders: existingProviders,
      activeLlmProviderId: targetId,
    );
    _config = next;
    await _saveConfigSafe(next, operation: 'saveLlmConfig');
    return next;
  }

  /// 标记本机首次使用引导已完成并落盘，返回最终配置供主工作台启动。
  Future<AppConfig> completeOnboarding() async {
    final next = _config.copyWith(onboardingCompleted: true);
    _config = next;
    syncAppControllersFromConfig(next);
    await _saveConfigSafe(next, operation: 'completeOnboarding');
    await _configService.flushPendingWrites();
    return next;
  }

  CloudSyncConfig _buildCloudSyncConfig({
    required String endpoint,
    required String token,
    required String namespace,
    required bool secretsE2ee,
    required String e2eePassphrase,
  }) {
    final trimmedNs = namespace.trim();
    final scopes = <CloudSyncScope>{
      ...CloudSyncScope.defaultEnabled,
      CloudSyncScope.sessions,
    };
    return CloudSyncConfig(
      endpoint: endpoint.trim().replaceAll(RegExp(r'/+$'), ''),
      token: token.trim(),
      namespace: trimmedNs.isEmpty ? 'default' : trimmedNs,
      enabledScopes: scopes,
      syncSecretsE2ee: secretsE2ee,
      e2eePassphrase: e2eePassphrase.trim(),
    );
  }

  String _normalizeComfyBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return 'http://127.0.0.1:8188';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return 'http://$trimmed';
    }
    return trimmed;
  }

  Future<void> _saveConfigSafe(
    AppConfig next, {
    required String operation,
  }) async {
    try {
      await _configService.saveConfig(next);
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'OnboardingController',
        operation: operation,
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  void dispose() {
    if (_ownsNovelAiService) {
      _novelAiService.close();
    }
    if (_ownsModelFetcher) {
      _modelFetcher.close();
    }
  }
}

class _OnboardingCloudSyncHost implements CloudSyncHost {
  _OnboardingCloudSyncHost({
    required this.read,
    required this.apply,
    this.usageLedger,
    this.sessionLog,
    this.skillPackageService,
    this.vectorService,
  });

  final AppConfig Function() read;
  final Future<void> Function(AppConfig nextConfig) apply;

  @override
  final UsageLedgerService? usageLedger;

  @override
  final SessionLogService? sessionLog;

  @override
  final SkillPackageService? skillPackageService;

  @override
  final PromptLibraryVectorService? vectorService;

  @override
  AppConfig readConfig() => read();

  @override
  Future<void> applyConfig(AppConfig nextConfig) => apply(nextConfig);

  @override
  Future<void> onPromptLibraryApplied() async {}

  @override
  Future<void> onSessionsApplied() async {}

  @override
  Future<void> onUsageLedgerApplied() async {}

  @override
  Future<void> onVectorsApplied() async {}
}
