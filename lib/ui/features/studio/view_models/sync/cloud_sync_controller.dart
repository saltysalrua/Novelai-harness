import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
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
    this._syncChangeBus,
  }) {
    _syncChangeBus?.addListener(_onLocalDirty);
  }

  final CloudSyncHost _host;
  final PromptLibraryService _libraryService;
  final CloudSyncService _syncService;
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
    _localConfigTrackTimer?.cancel();
    _localConfigTrackTimer = Timer(const Duration(milliseconds: 400), () {
      if (!isAlive || _isApplyingRemote) return;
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
  bool _isApplyingRemote = false;
  String? _syncStage;
  DateTime? _lastSyncAt;
  DateTime? _lastAutoAttemptAt;
  CloudSyncResult? _lastSyncResult;
  CloudSyncHealth? _lastHealth;
  String? _lastSyncError;
  int _dailyRequestsUsed = 0;
  int _lastWorkerProtocolVersion = 0;
  int _consecutiveAutoFailures = 0;
  DateTime? _autoBackoffUntil;
  int _pendingConflictCount = 0;
  final AsyncRequestGuard _remoteConfigApplyGuard = AsyncRequestGuard();
  List<CloudSyncHistoryRecord> _history = const [];

  Timer? _autoSyncDebounceTimer;
  Timer? _autoSyncPeriodicTimer;
  Timer? _localConfigTrackTimer;
  bool _pendingAutoSync = false;
  Duration _debounceDelay = const Duration(seconds: 8);
  Duration _minAutoCooldown = const Duration(seconds: 30);

  CloudSyncConfig get syncConfig => _host.readConfig().cloudSyncConfig;
  bool get isSyncing => _isSyncing;
  bool get isTesting => _isTesting;
  bool get isCleaningUp => _isCleaningUp;
  bool get isApplyingRemoteConfig => _isApplyingRemote;
  String? get syncStage => _syncStage;
  DateTime? get lastSyncAt => _lastSyncAt;
  CloudSyncResult? get lastSyncResult => _lastSyncResult;
  CloudSyncHealth? get lastHealth => _lastHealth;
  String? get lastSyncError => _lastSyncError;
  int get dailyRequestsUsed => _dailyRequestsUsed;
  int get dailyRequestBudget => syncConfig.normalizedDailyRequestBudget;
  int get lastWorkerProtocolVersion => _lastWorkerProtocolVersion;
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

  @visibleForTesting
  void setAutoSyncTimingsForTest({
    Duration? debounceDelay,
    Duration? minCooldown,
  }) {
    if (debounceDelay != null) _debounceDelay = debounceDelay;
    if (minCooldown != null) _minAutoCooldown = minCooldown;
  }

  Future<void> loadState() async {
    try {
      final state = await _libraryService.loadCloudSyncState();
      final history = await _libraryService.loadCloudSyncHistory();
      if (!isAlive) return;
      _lastSyncAt = state.lastSyncAt;
      _dailyRequestsUsed = state.requestsUsedToday();
      _lastWorkerProtocolVersion = state.lastWorkerProtocolVersion;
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
        _lastHealth = health;
        _lastWorkerProtocolVersion = health.protocolVersion;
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

  /// 阶段二：按用户在 Diff 界面裁决的 [resolutions] 应用同步计划（零重复 pull）
  Future<CloudSyncResult> applySyncPlan(
    CloudSyncPlan plan, {
    Map<String, CloudSyncResolution> resolutions = const {},
    CloudSyncConflictPolicy conflictPolicy = CloudSyncConflictPolicy.autoMerge,
  }) async {
    _isSyncing = true;
    _syncStage = null;
    _lastSyncError = null;
    notifyListeners();

    final guardedHost = _GuardedRemoteApplyHost(
      _host,
      onApplyingChanged: (applying) => _isApplyingRemote = applying,
      onConfigApplied: _remoteConfigApplyGuard.next,
    );

    try {
      final result = await _syncService.applySyncPlan(
        plan,
        adapter: guardedHost,
        resolutions: resolutions,
        conflictPolicy: conflictPolicy,
        onStatus: (stage) {
          if (!isAlive) return;
          _syncStage = stage;
          notifyListeners();
        },
      );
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
  }) async {
    final cfg = overrideConfig ?? syncConfig;
    _isSyncing = true;
    _syncStage = null;
    if (!isAuto) {
      _lastSyncError = null;
    }
    notifyListeners();

    final guardedHost = _GuardedRemoteApplyHost(
      _host,
      onApplyingChanged: (applying) => _isApplyingRemote = applying,
      onConfigApplied: _remoteConfigApplyGuard.next,
    );

    try {
      final result = await _syncService.sync(
        cfg,
        adapter: guardedHost,
        mode: mode,
        isAuto: isAuto,
        onStatus: (stage) {
          if (!isAlive) return;
          _syncStage = stage;
          notifyListeners();
        },
      );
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

  /// 重新配置自动同步定时器（仅当自动同步启用且凭证/模块有效时启动）
  void reconfigureAutoSync({bool triggerImmediateIfEnabled = false}) {
    _autoSyncPeriodicTimer = AutoSyncTimerHelper.reconfigure(
      currentPeriodicTimer: _autoSyncPeriodicTimer,
      canRunAutoSync: canRunAutoSync,
      intervalMinutes: syncConfig.normalizedAutoSyncIntervalMinutes,
      onDisabled: () {
        _autoSyncDebounceTimer?.cancel();
        _autoSyncDebounceTimer = null;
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
    _autoSyncDebounceTimer?.cancel();
    _autoSyncDebounceTimer = Timer(_debounceDelay, () {
      unawaited(_runAutoSync());
    });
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
    _autoSyncDebounceTimer?.cancel();
    _autoSyncPeriodicTimer?.cancel();
    _localConfigTrackTimer?.cancel();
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
