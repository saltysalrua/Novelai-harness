part of 'prompt_library_controller.dart';

/// 词库导入导出、自动云同步与混合语义向量检索分部
mixin _PromptLibrarySyncAndVectorsMixin on _PromptLibraryControllerBase {
  // ------------------------- 导入导出与云同步 -------------------------

  /// 导出全部词组合为 JSON
  Future<String> exportJson() => _libraryService.exportToJson();

  /// 从 JSON 导入词组合
  Future<int> importJson(String jsonStr, {bool replaceAll = false}) async {
    final count = await _libraryService.importFromJson(
      jsonStr,
      replaceAll: replaceAll,
    );
    await _reloadEntries();
    if (count > 0) {
      scheduleAutoSync();
    }
    return count;
  }

  /// 保存词库云同步配置
  Future<void> saveSyncConfig(PromptLibrarySyncConfig config) async {
    final nextNs = config.normalizedNamespace;
    await _host.updateConfig(
      _host.config.copyWith(
        promptSyncEndpoint: config.endpoint.trim(),
        promptSyncToken: config.token.trim(),
        promptSyncNamespace: nextNs,
        promptSyncAutoEnabled: config.autoSyncEnabled,
        promptSyncAutoIntervalMinutes: config.normalizedAutoSyncIntervalMinutes,
      ),
    );
    notifyListeners();
  }

  bool get canRunAutoSync {
    final cfg = syncConfig;
    return cfg.autoSyncEnabled &&
        cfg.isConfigured &&
        cfg.resolveApiUri('/api/health') != null;
  }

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
      onImmediateTrigger: _runAutoSync,
    );
  }

  @override
  void scheduleAutoSync() {
    if (!isAlive) return;
    if (delegateAutoSyncToHost) {
      if (isAutoSyncSuppressed) {
        _pendingAutoSync = true;
        return;
      }
      _syncChangeBus?.markDirty(SyncChangeSource.library);
      return;
    }
    if (!canRunAutoSync) return;
    if (isAutoSyncSuppressed || _isSyncing) {
      // 后台整理或已有同步进行中：合并为结束后的一次同步，避免反复触发云同步
      _pendingAutoSync = true;
      return;
    }
    _autoSyncDebounceTimer?.cancel();
    _autoSyncDebounceTimer = Timer(_autoSyncDebounceDelay, () {
      _autoSyncDebounceTimer = null;
      unawaited(_runAutoSync());
    });
  }

  /// 后台整理结束后调用：若期间有挂起同步则立刻触发防抖同步。
  @override
  void flushDeferredAutoSyncAfterOrganizer() {
    if (!isAlive) return;
    if (_pendingAutoSync) {
      _pendingAutoSync = false;
      if (delegateAutoSyncToHost) {
        _syncChangeBus?.markDirty(SyncChangeSource.library);
      } else if (canRunAutoSync) {
        scheduleAutoSync();
      }
    }
  }

  Future<void> _runAutoSync() async {
    if (!isAlive || !canRunAutoSync) return;
    if (isAutoSyncSuppressed || _isSyncing) {
      _pendingAutoSync = true;
      return;
    }
    try {
      await sync(mode: PromptLibrarySyncMode.merge);
    } catch (e, st) {
      // 后台自动同步失败静默记录到 lastSyncError，不弹阻塞提示打断创作
      DiagnosticLogger.logError(
        scope: 'PromptLibraryController',
        operation: 'runAutoSync',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// 测试 Cloudflare 词库云同步连接
  Future<PromptLibrarySyncHealth> testSyncConnection([
    PromptLibrarySyncConfig? overrideConfig,
  ]) {
    return _syncService.testConnection(overrideConfig ?? syncConfig);
  }

  /// 执行词库云同步 (支持双向增量合并 / 强制上传覆盖 / 强制拉取覆盖)
  Future<PromptLibrarySyncResult> sync({
    PromptLibrarySyncMode mode = PromptLibrarySyncMode.merge,
    PromptLibrarySyncConfig? overrideConfig,
  }) async {
    final targetConfig = overrideConfig ?? syncConfig;
    _autoSyncDebounceTimer?.cancel();
    _autoSyncDebounceTimer = null;
    _isSyncing = true;
    _syncStage = null;
    notifyListeners();

    try {
      final result = await _syncService.sync(
        targetConfig,
        mode: mode,
        onStatus: (stage) {
          if (!isAlive) return;
          _syncStage = stage;
          notifyListeners();
        },
      );
      if (!isAlive) return result;
      _lastSyncAt = result.syncedAt;
      _lastSyncResult = result;
      _lastSyncError = null;
      await _reloadEntries();
      return result;
    } catch (e) {
      _lastSyncError = e.toString();
      rethrow;
    } finally {
      if (isAlive) {
        _isSyncing = false;
        _syncStage = null;
        notifyListeners();
        if (_pendingAutoSync) {
          _pendingAutoSync = false;
          scheduleAutoSync();
        }
      }
    }
  }

  /// 词库三段式混合检索（本地词法 + Int8 向量召回 + 可选 Rerank 精排）
  Future<PromptLibraryHybridSearchResult> searchEntriesHybrid(
    String query, {
    String category = '',
    String series = '',
    bool allowRerank = true,
  }) {
    return PromptLibraryVectorService.instance.searchHybrid(
      _entries,
      query: query,
      config: _host.config.semanticSearch,
      category: category,
      series: series,
      allowRerank: allowRerank,
    );
  }

  /// 立即执行个人词库向量索引同步（供设置页手动触发）
  Future<PromptLibraryVectorSyncResult> syncVectorIndexNow({
    SemanticSearchConfig? overrideConfig,
    bool forceRebuild = false,
    void Function(int completed, int total)? onProgress,
  }) {
    return PromptLibraryVectorService.instance.syncEntries(
      _entries,
      overrideConfig ?? _host.config.semanticSearch,
      forceRebuild: forceRebuild,
      onProgress: onProgress,
    );
  }

  /// 查询当前个人词库向量索引覆盖状态
  Future<PromptLibraryVectorStats> getVectorIndexStats({
    SemanticSearchConfig? overrideConfig,
  }) {
    return PromptLibraryVectorService.instance.getIndexStats(
      _entries,
      overrideConfig ?? _host.config.semanticSearch,
    );
  }

  /// 防抖安排后台静默增量向量同步（仅在已启用 Embedding 且有条目时触发）
  @override
  void scheduleVectorSync() {
    _vectorSyncDebounceTimer?.cancel();
    if (!isAlive || _entries.isEmpty) return;
    final cfg = _host.config.semanticSearch;
    if (!cfg.isEmbeddingReady) return;
    _vectorSyncDebounceTimer = Timer(const Duration(seconds: 2), () {
      if (!isAlive) return;
      final latestCfg = _host.config.semanticSearch;
      if (!latestCfg.isEmbeddingReady || _entries.isEmpty) return;
      unawaited(
        PromptLibraryVectorService.instance
            .syncEntries(_entries, latestCfg)
            .catchError(
              (_) => PromptLibraryVectorSyncResult(
                totalEntries: _entries.length,
                indexedEntries: 0,
                updatedCount: 0,
                removedCount: 0,
              ),
            ),
      );
    });
  }
}
