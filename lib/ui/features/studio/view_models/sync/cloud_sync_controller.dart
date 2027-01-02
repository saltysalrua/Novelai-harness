import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloudflare_worker_deploy_service.dart';
import 'package:novelai_harness/data/services/cloud_sync_service.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_vector_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/skill_package_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/auto_sync_timer_helper.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/sync_change_bus.dart';

/// 全域云同步独立领域控制器 (Cloudflare Workers + D1, Protocol v2)
///
/// 职责：
/// - 作为独立 [ChangeNotifier]，仅驱动云同步状态按钮/浮窗/设置页局部刷新，不触发全工作台重建
/// - 内置防抖 (8s)、最小冷却间隔 (30s)、连续失败指数退避与每日请求预算软熔断，保护免费额度
/// - 统一调度全部 8 个用户可选模块的批量同步与远端配置应用防回环保护
class CloudSyncController extends ChangeNotifier with SafeChangeNotifierMixin {
  CloudSyncController({
    required this._host,
    required this._libraryService,
    required this._syncService,
    CloudflareWorkerDeployService? workerDeployService,
    this._syncChangeBus,
  }) : _workerDeployService =
           workerDeployService ?? CloudflareWorkerDeployService.instance {
    _syncChangeBus?.addListener(_onLocalDirty);
  }

  final CloudSyncHost _host;
  final PromptLibraryService _libraryService;
  final CloudSyncService _syncService;
  final CloudflareWorkerDeployService _workerDeployService;
  final SyncChangeBus? _syncChangeBus;

  void _onLocalDirty() {
    // 远端同步落盘回写产生的本地变更回声由本订阅者单向抑制，上游域零感知。
    if (!isAlive || _isApplyingRemote) return;
    if (_syncChangeBus?.lastSource == SyncChangeSource.config) {
      _scheduleLocalConfigTimestampRecord();
    }
    scheduleAutoSync();
  }

  void _scheduleLocalConfigTimestampRecord() {
    if (!syncConfig.isConfigured) return;
    _localConfigTrackDebounce.schedule(() {
      if (_isApplyingRemote) return;
      unawaited(
        _syncService.recordLocalConfigChange(_host.readConfig()).catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          DiagnosticLogger.logError(
            scope: 'CloudSyncController',
            operation: 'recordLocalConfigChange',
            error: error,
            stackTrace: stackTrace,
          );
        }),
      );
    });
  }

  bool _isSyncing = false;
  bool _isTesting = false;
  bool _isCleaningUp = false;
  bool _isDeployingWorker = false;
  bool _isApplyingRemote = false;
  String? _syncStage;
  CloudflareWorkerDeployStage? _workerDeployStage;
  DateTime? _lastSyncAt;
  DateTime? _lastAutoAttemptAt;
  CloudSyncResult? _lastSyncResult;
  String? _lastSyncError;
  int _dailyRequestsUsed = 0;
  int _lastWorkerProtocolVersion = 0;
  String _lastWorkerVersion = '';
  String _lastWorkerBuildHash = '';
  int _consecutiveAutoFailures = 0;
  DateTime? _autoBackoffUntil;
  int _pendingConflictCount = 0;
  final AsyncRequestGuard _remoteConfigApplyGuard = AsyncRequestGuard();
  List<CloudSyncHistoryRecord> _history = const [];

  late final DebouncedAction _autoSyncDebounce = DebouncedAction(
    delay: _debounceDelay,
    isAlive: () => isAlive,
    onFire: () => unawaited(_runAutoSync()),
  );
  Timer? _autoSyncPeriodicTimer;
  late final DebouncedAction _localConfigTrackDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 400),
    isAlive: () => isAlive,
  );
  bool _pendingAutoSync = false;
  final Duration _debounceDelay = const Duration(seconds: 8);
  final Duration _minAutoCooldown = const Duration(seconds: 30);

  CloudSyncConfig get syncConfig => _host.readConfig().cloudSyncConfig;
  bool get isSyncing => _isSyncing;
  bool get isTesting => _isTesting;
  bool get isCleaningUp => _isCleaningUp;
  bool get isDeployingWorker => _isDeployingWorker;
  String? get syncStage => _syncStage;
  CloudflareWorkerDeployStage? get workerDeployStage => _workerDeployStage;
  DateTime? get lastSyncAt => _lastSyncAt;
  CloudSyncResult? get lastSyncResult => _lastSyncResult;
  String? get lastSyncError => _lastSyncError;
  int get dailyRequestsUsed => _dailyRequestsUsed;
  int get dailyRequestBudget => syncConfig.normalizedDailyRequestBudget;
  int get lastWorkerProtocolVersion => _lastWorkerProtocolVersion;
  String get lastWorkerVersion => _lastWorkerVersion;
  String get lastWorkerBuildHash => _lastWorkerBuildHash;
  CloudSyncWorkerVersionCheck get workerVersionCheck =>
      CloudSyncWorkerVersionCheck.evaluate(
        remoteProtocolVersion: _lastWorkerProtocolVersion,
        remoteVersion: _lastWorkerVersion,
        remoteBuildHash: _lastWorkerBuildHash,
      );
  int get pendingConflictCount => _pendingConflictCount;
  bool get hasPendingConflicts => _pendingConflictCount > 0;
  int get remoteConfigApplyEpoch => _remoteConfigApplyGuard.current;
  List<CloudSyncHistoryRecord> get history => List.unmodifiable(_history);
  bool get isBudgetExhausted => _dailyRequestsUsed >= dailyRequestBudget;
  bool get isAutoPausedByFailures => _consecutiveAutoFailures >= 3;

  bool get canRunAutoSync {
    final cfg = syncConfig;
    return cfg.autoSyncEnabled &&
        cfg.isConfigured &&
        cfg.hasAnyEnabledScope &&
        cfg.resolveApiUri('/api/health') != null;
  }

  Future<void> loadState() async {
    try {
      final state = await _libraryService.loadCloudSyncState();
      final history = await _libraryService.loadCloudSyncHistory();
      if (!isAlive) return;
      _lastSyncAt = state.lastSyncAt;
      _dailyRequestsUsed = state.requestsUsedToday();
      _lastWorkerProtocolVersion = state.lastWorkerProtocolVersion;
      _lastWorkerVersion = state.lastWorkerVersion;
      _lastWorkerBuildHash = state.lastWorkerBuildHash;
      _history = history;
      notifyListeners();
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'CloudSyncController',
        operation: 'loadState',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<List<CloudSyncHistoryRecord>> loadHistory() async {
    try {
      final history = await _libraryService.loadCloudSyncHistory();
      if (isAlive) {
        _history = history;
        notifyListeners();
      }
      return history;
    } catch (_) {
      return _history;
    }
  }

  Future<void> saveConfig(CloudSyncConfig config) async {
    final cur = _host.readConfig();
    await _host.applyConfig(
      cur.copyWith(
        promptSyncEndpoint: config.endpoint.trim(),
        promptSyncToken: config.token.trim(),
        promptSyncNamespace: config.normalizedNamespace,
        promptSyncAutoEnabled: config.autoSyncEnabled,
        promptSyncAutoIntervalMinutes: config.normalizedAutoSyncIntervalMinutes,
        cloudSyncEnabledScopes: CloudSyncScope.toIdList(config.enabledScopes),
        cloudSyncSecretsE2ee: config.syncSecretsE2ee,
        cloudSyncE2eePassphrase: config.e2eePassphrase.trim(),
        cloudSyncIncludeSessionImages: config.includeSessionImages,
        cloudSyncDailyRequestBudget: config.normalizedDailyRequestBudget,
      ),
    );
    notifyListeners();
  }

  Future<CloudSyncHealth> testConnection([
    CloudSyncConfig? overrideConfig,
  ]) async {
    final cfg = overrideConfig ?? syncConfig;
    _isTesting = true;
    notifyListeners();
    try {
      final health = await _syncService.testConnection(cfg);
      if (isAlive) {
        _lastWorkerProtocolVersion = health.protocolVersion;
        _lastWorkerVersion = health.workerVersion;
        _lastWorkerBuildHash = health.workerBuildHash;
        _lastSyncError = null;
        final state = await _libraryService.loadCloudSyncState();
        _dailyRequestsUsed = state.requestsUsedToday();
      }
      return health;
    } catch (e) {
      if (isAlive) {
        _lastSyncError = e.toString();
      }
      rethrow;
    } finally {
      if (isAlive) {
        _isTesting = false;
        notifyListeners();
      }
    }
  }

  /// 从同步地址推断 `workers.dev` 脚本名与子域名。
  ({String? scriptName, String? subdomain}) inferWorkerFromEndpoint(
    String endpoint,
  ) => CloudflareWorkerDeployService.inferFromEndpoint(endpoint);

  /// 生成新的 256-bit 随机同步访问密钥 (SYNC_TOKEN)。
  String generateWorkerSyncToken() =>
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
    CloudSyncConfig? currentSyncConfig,
    bool allowDowngrade = false,
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) async {
    _isDeployingWorker = true;
    _workerDeployStage = CloudflareWorkerDeployStage.inspectingWorker;
    notifyListeners();
    try {
      final result = await _workerDeployService.upgradeExistingWorker(
        apiToken: apiToken,
        accountId: accountId,
        scriptName: scriptName,
        currentSyncConfig: currentSyncConfig,
        healthChecker: _syncService.testConnection,
        allowDowngrade: allowDowngrade,
        onStage: (stage) {
          if (isAlive) {
            _workerDeployStage = stage;
            notifyListeners();
          }
          onStage?.call(stage);
        },
      );
      if (isAlive && result.health != null) {
        final health = result.health!;
        _lastWorkerProtocolVersion = health.protocolVersion;
        _lastWorkerVersion = health.workerVersion;
        _lastWorkerBuildHash = health.workerBuildHash;
        _lastSyncError = null;
        final state = await _libraryService.loadCloudSyncState();
        _dailyRequestsUsed = state.requestsUsedToday();
      }
      return result;
    } finally {
      if (isAlive) {
        _isDeployingWorker = false;
        _workerDeployStage = null;
        notifyListeners();
      }
    }
  }

  Future<CloudflareWorkerDeployResult> bootstrapCloudflareWorker({
    required String apiToken,
    required String accountId,
    required String scriptName,
    required String syncToken,
    required String databaseName,
    String? existingDatabaseId,
    String? registerSubdomain,
    String namespace = 'default',
    void Function(CloudflareWorkerDeployStage stage)? onStage,
  }) async {
    _isDeployingWorker = true;
    _workerDeployStage = CloudflareWorkerDeployStage.ensuringSubdomain;
    notifyListeners();
    try {
      final result = await _workerDeployService.bootstrapNewWorker(
        apiToken: apiToken,
        accountId: accountId,
        scriptName: scriptName,
        syncToken: syncToken,
        databaseName: databaseName,
        existingDatabaseId: existingDatabaseId,
        registerSubdomain: registerSubdomain,
        namespace: namespace,
        healthChecker: _syncService.testConnection,
        onStage: (stage) {
          if (isAlive) {
            _workerDeployStage = stage;
            notifyListeners();
          }
          onStage?.call(stage);
        },
      );
      if (isAlive && result.health != null) {
        final health = result.health!;
        _lastWorkerProtocolVersion = health.protocolVersion;
        _lastWorkerVersion = health.workerVersion;
        _lastWorkerBuildHash = health.workerBuildHash;
        _lastSyncError = null;
        final state = await _libraryService.loadCloudSyncState();
        _dailyRequestsUsed = state.requestsUsedToday();
      }
      return result;
    } finally {
      if (isAlive) {
        _isDeployingWorker = false;
        _workerDeployStage = null;
        notifyListeners();
      }
    }
  }

  Future<int> runGarbageCollection([CloudSyncConfig? overrideConfig]) async {
    final cfg = overrideConfig ?? syncConfig;
    _isCleaningUp = true;
    notifyListeners();
    try {
      final deleted = await _syncService.runGarbageCollection(cfg);
      if (isAlive) {
        final state = await _libraryService.loadCloudSyncState();
        _dailyRequestsUsed = state.requestsUsedToday();
      }
      return deleted;
    } finally {
      if (isAlive) {
        _isCleaningUp = false;
        notifyListeners();
      }
    }
  }

  /// 阶段一：预览云端变更与冲突，返回供 Diff 界面展示与裁决的 [CloudSyncPlan]
  Future<CloudSyncPlan> previewSync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
  }) async {
    final cfg = overrideConfig ?? syncConfig;
    _isSyncing = true;
    _syncStage = null;
    _lastSyncError = null;
    notifyListeners();

    try {
      final plan = await _syncService.previewSync(
        cfg,
        adapter: _host,
        mode: mode,
        isAuto: false,
        onStatus: (stage) {
          if (!isAlive) return;
          _syncStage = stage;
          notifyListeners();
        },
      );
      if (isAlive) {
        _dailyRequestsUsed = plan.dailyRequestsUsed;
        if (plan.workerProtocolVersion > 0) {
          _lastWorkerProtocolVersion = plan.workerProtocolVersion;
        }
        if (!plan.hasChanges && !plan.skippedByBudget) {
          _lastSyncAt = plan.generatedAt;
          _pendingConflictCount = 0;
        }
      }
      return plan;
    } catch (e) {
      if (isAlive) {
        _lastSyncError = e.toString();
      }
      rethrow;
    } finally {
      if (isAlive) {
        _isSyncing = false;
        _syncStage = null;
        notifyListeners();
      }
    }
  }

  Future<CloudSyncResult> _runSyncOperation({
    required bool clearErrorOnStart,
    required Future<CloudSyncResult> Function(
      CloudSyncHost host,
      void Function(String stage) onStatus,
    )
    operation,
  }) async {
    _isSyncing = true;
    _syncStage = null;
    if (clearErrorOnStart) {
      _lastSyncError = null;
    }
    notifyListeners();

    final guardedHost = _GuardedRemoteApplyHost(
      _host,
      onApplyingChanged: (applying) => _isApplyingRemote = applying,
      onConfigApplied: _remoteConfigApplyGuard.next,
    );

    try {
      final result = await operation(guardedHost, (stage) {
        if (!isAlive) return;
        _syncStage = stage;
        notifyListeners();
      });
      if (!isAlive) return result;
      _applyResultState(result);
      _history = await _libraryService.loadCloudSyncHistory();
      return result;
    } catch (e) {
      if (isAlive) {
        _lastSyncError = e.toString();
      }
      rethrow;
    } finally {
      if (isAlive) {
        _isSyncing = false;
        _syncStage = null;
        notifyListeners();
        if (_pendingAutoSync && canRunAutoSync && !isAutoPausedByFailures) {
          _pendingAutoSync = false;
          scheduleAutoSync();
        }
      }
    }
  }

  /// 阶段二：按用户在 Diff 界面裁决的 [resolutions] 应用同步计划（零重复 pull）
  Future<CloudSyncResult> applySyncPlan(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
  }) => _runSyncOperation(
    clearErrorOnStart: true,
    operation: (adapter, onStatus) => _syncService.applySyncPlan(
      plan,
      adapter: adapter,
      resolutions: resolutions,
      conflictPolicy: conflictPolicy,
      onStatus: onStatus,
    ),
  );

  void _applyResultState(CloudSyncResult result) {
    _lastSyncResult = result;
    _dailyRequestsUsed = result.dailyRequestsUsed;
    if (result.workerProtocolVersion > 0) {
      _lastWorkerProtocolVersion = result.workerProtocolVersion;
    }
    if (!result.skippedByBudget) {
      _lastSyncAt = result.syncedAt;
      _lastSyncError = null;
      _consecutiveAutoFailures = 0;
      _autoBackoffUntil = null;
      _pendingConflictCount = result.skippedConflicts;
    }
  }

  Future<CloudSyncResult> sync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    CloudSyncConfig? overrideConfig,
    bool isAuto = false,
  }) {
    final cfg = overrideConfig ?? syncConfig;
    return _runSyncOperation(
      clearErrorOnStart: !isAuto,
      operation: (host, onStatus) => _syncService.sync(
        cfg,
        adapter: host,
        mode: mode,
        isAuto: isAuto,
        onStatus: onStatus,
      ),
    );
  }

  /// 重新配置自动同步定时器（仅当自动同步启用且凭证/模块有效时启动）
  void reconfigureAutoSync({bool triggerImmediateIfEnabled = false}) {
    _autoSyncPeriodicTimer = AutoSyncTimerHelper.reconfigure(
      currentPeriodicTimer: _autoSyncPeriodicTimer,
      canRunAutoSync: canRunAutoSync,
      intervalMinutes: syncConfig.normalizedAutoSyncIntervalMinutes,
      onDisabled: () {
        _autoSyncDebounce.cancel();
        _pendingAutoSync = false;
      },
      onPeriodicTrigger: _runAutoSync,
      triggerImmediateIfEnabled: triggerImmediateIfEnabled,
      onImmediateTrigger: () => _runAutoSync(ignoreCooldown: true),
    );
  }

  /// 本地数据变更时调度一次防抖自动同步（严守防抖、冷却与退避保护）
  void scheduleAutoSync() {
    if (!isAlive || _isApplyingRemote || !canRunAutoSync) return;
    if (isBudgetExhausted || isAutoPausedByFailures) return;
    if (_isSyncing) {
      _pendingAutoSync = true;
      return;
    }
    _autoSyncDebounce.schedule();
  }

  Future<void> _runAutoSync({bool ignoreCooldown = false}) async {
    if (!isAlive || !canRunAutoSync) return;
    if (isBudgetExhausted || isAutoPausedByFailures) return;
    final now = DateTime.now();
    if (_autoBackoffUntil != null && now.isBefore(_autoBackoffUntil!)) {
      return;
    }
    if (!ignoreCooldown &&
        _lastAutoAttemptAt != null &&
        now.difference(_lastAutoAttemptAt!) < _minAutoCooldown) {
      return;
    }
    if (_isSyncing) {
      _pendingAutoSync = true;
      return;
    }
    _lastAutoAttemptAt = now;
    try {
      await sync(mode: PromptLibrarySyncMode.merge, isAuto: true);
    } catch (e) {
      if (!isAlive) return;
      _consecutiveAutoFailures++;
      final backoff = switch (_consecutiveAutoFailures) {
        1 => const Duration(seconds: 30),
        2 => const Duration(minutes: 2),
        _ => const Duration(minutes: 10),
      };
      _autoBackoffUntil = DateTime.now().add(backoff);
      DiagnosticLogger.logError(
        scope: 'CloudSync',
        operation:
            'autoSync(attempt=$_consecutiveAutoFailures,backoff=${backoff.inSeconds}s)',
        error: e,
      );
    }
  }

  @override
  void dispose() {
    markDisposed();
    _syncChangeBus?.removeListener(_onLocalDirty);
    _autoSyncDebounce.dispose();
    _autoSyncPeriodicTimer?.cancel();
    _localConfigTrackDebounce.dispose();
    super.dispose();
  }
}

class _GuardedRemoteApplyHost implements CloudSyncHost {
  _GuardedRemoteApplyHost(
    this._inner, {
    required this.onApplyingChanged,
    required this.onConfigApplied,
  });

  final CloudSyncHost _inner;
  final void Function(bool applying) onApplyingChanged;
  final VoidCallback onConfigApplied;

  @override
  AppConfig readConfig() => _inner.readConfig();

  @override
  Future<void> applyConfig(AppConfig nextConfig) async {
    onApplyingChanged(true);
    try {
      await _inner.applyConfig(nextConfig);
      onConfigApplied();
    } finally {
      onApplyingChanged(false);
    }
  }

  @override
  UsageLedgerService? get usageLedger => _inner.usageLedger;

  @override
  SessionLogService? get sessionLog => _inner.sessionLog;

  @override
  SkillPackageService? get skillPackageService => _inner.skillPackageService;

  @override
  PromptLibraryVectorService? get vectorService => _inner.vectorService;

  @override
  Future<void> onPromptLibraryApplied() async {
    onApplyingChanged(true);
    try {
      await _inner.onPromptLibraryApplied();
    } finally {
      onApplyingChanged(false);
    }
  }

  @override
  Future<void> onSessionsApplied() async {
    onApplyingChanged(true);
    try {
      await _inner.onSessionsApplied();
    } finally {
      onApplyingChanged(false);
    }
  }

  @override
  Future<void> onUsageLedgerApplied() => _inner.onUsageLedgerApplied();

  @override
  Future<void> onVectorsApplied() => _inner.onVectorsApplied();
}
