part of '../cloud_sync_service.dart';

extension _CloudSyncPreviewScopes on CloudSyncService {
  Future<({List<CloudSyncDiffItem> items, _PreparedSyncContext context})>
  _prepareAllEnabledScopes({
    required CloudSyncConfig config,
    required CloudSyncLocalAdapter adapter,
    required PromptLibrarySyncMode mode,
    required bool isAuto,
    required CloudSyncState initialState,
    required CloudSyncState updatedStateAfterPull,
    required int workerProtocolVersion,
    required Map<String, int> cursors,
    required Map<String, dynamic> remoteScopesRaw,
    required DateTime nowUtc,
    required int clockOffsetMs,
    required List<String> warnings,
  }) async {
    final allDiffItems = <CloudSyncDiffItem>[];
    final localConfig = adapter.readConfig();
    final localTrackDigests = CloudSyncService.computeLocalConfigTrackDigests(
      localConfig,
    );

    final contentScopes = await _prepareContentAndSettingsScopes(
      config: config,
      adapter: adapter,
      mode: mode,
      state: initialState,
      cursors: cursors,
      remoteScopesRaw: remoteScopesRaw,
      localConfig: localConfig,
      localTrackDigests: localTrackDigests,
      nowUtc: nowUtc,
      clockOffsetMs: clockOffsetMs,
      allDiffItems: allDiffItems,
    );

    final runtimeScopes = await _prepareProviderAndRuntimeScopes(
      config: config,
      adapter: adapter,
      mode: mode,
      state: initialState,
      cursors: cursors,
      remoteScopesRaw: remoteScopesRaw,
      localConfig: localConfig,
      localTrackDigests: localTrackDigests,
      nowUtc: nowUtc,
      clockOffsetMs: clockOffsetMs,
      warnings: warnings,
      allDiffItems: allDiffItems,
    );

    return (
      items: allDiffItems,
      context: _PreparedSyncContext(
        config: config,
        mode: mode,
        isAuto: isAuto,
        initialState: updatedStateAfterPull,
        workerProtocolVersion: workerProtocolVersion,
        preparedAtUtc: nowUtc,
        clockOffsetMs: clockOffsetMs,
        warnings: warnings,
        promptLibrary: contentScopes.promptLibrary,
        promptInbox: contentScopes.promptInbox,
        preferences: contentScopes.preferences,
        agentBundle: contentScopes.agentBundle,
        usageLedger: runtimeScopes.usageLedger,
        providerProfiles: runtimeScopes.providerProfiles,
        sessions: runtimeScopes.sessions,
        libraryVectors: runtimeScopes.libraryVectors,
      ),
    );
  }

  Future<
    ({
      _PreparedPromptLibraryScope? promptLibrary,
      _PreparedDocScope? promptInbox,
      _PreparedPreferencesScope? preferences,
      _PreparedDocScope? agentBundle,
    })
  >
  _prepareContentAndSettingsScopes({
    required CloudSyncConfig config,
    required CloudSyncLocalAdapter adapter,
    required PromptLibrarySyncMode mode,
    required CloudSyncState state,
    required Map<String, int> cursors,
    required Map<String, dynamic> remoteScopesRaw,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required DateTime nowUtc,
    required int clockOffsetMs,
    required List<CloudSyncDiffItem> allDiffItems,
  }) async {
    _PreparedPromptLibraryScope? preparedPromptLib;
    if (config.isScopeEnabled(CloudSyncScope.promptLibrary)) {
      preparedPromptLib = await _preparePromptLibraryScope(
        mode: mode,
        usedCursor: cursors.containsKey(CloudSyncScope.promptLibrary.id),
        prevCursor: state.scopeRevisions[CloudSyncScope.promptLibrary.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.promptLibrary.id],
        ),
        state: state,
        clockOffsetMs: clockOffsetMs,
      );
      for (final item in preparedPromptLib.items) {
        allDiffItems.add(item.diffItem);
      }
    }

    _PreparedDocScope? preparedInbox;
    if (config.isScopeEnabled(CloudSyncScope.promptInbox)) {
      preparedInbox = await _prepareInboxScope(
        mode: mode,
        usedCursor: cursors.containsKey(CloudSyncScope.promptInbox.id),
        prevCursor: state.scopeRevisions[CloudSyncScope.promptInbox.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.promptInbox.id],
        ),
        state: state,
        clockOffsetMs: clockOffsetMs,
      );
      for (final item in preparedInbox.items) {
        allDiffItems.add(item.diffItem);
      }
    }

    _PreparedPreferencesScope? preparedPrefs;
    if (config.isScopeEnabled(CloudSyncScope.preferences)) {
      preparedPrefs = await _preparePreferencesScope(
        mode: mode,
        prevCursor: state.scopeRevisions[CloudSyncScope.preferences.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.preferences.id],
        ),
        localConfig: localConfig,
        localTrackDigests: localTrackDigests,
        state: state,
        nowUtc: nowUtc,
        clockOffsetMs: clockOffsetMs,
      );
      if (preparedPrefs.item != null) {
        allDiffItems.add(preparedPrefs.item!.diffItem);
      }
    }

    _PreparedDocScope? preparedAgentBundle;
    if (config.isScopeEnabled(CloudSyncScope.agentBundle)) {
      preparedAgentBundle = await _prepareAgentBundleScope(
        mode: mode,
        usedCursor: cursors.containsKey(CloudSyncScope.agentBundle.id),
        prevCursor: state.scopeRevisions[CloudSyncScope.agentBundle.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.agentBundle.id],
        ),
        localConfig: localConfig,
        localTrackDigests: localTrackDigests,
        skillPkgSvc: adapter.skillPackageService,
        state: state,
        nowUtc: nowUtc,
        clockOffsetMs: clockOffsetMs,
      );
      for (final item in preparedAgentBundle.items) {
        allDiffItems.add(item.diffItem);
      }
    }

    return (
      promptLibrary: preparedPromptLib,
      promptInbox: preparedInbox,
      preferences: preparedPrefs,
      agentBundle: preparedAgentBundle,
    );
  }

  Future<
    ({
      _PreparedUsageLedgerScope? usageLedger,
      _PreparedProviderProfilesScope? providerProfiles,
      _PreparedDocScope? sessions,
      _PreparedDocScope? libraryVectors,
    })
  >
  _prepareProviderAndRuntimeScopes({
    required CloudSyncConfig config,
    required CloudSyncLocalAdapter adapter,
    required PromptLibrarySyncMode mode,
    required CloudSyncState state,
    required Map<String, int> cursors,
    required Map<String, dynamic> remoteScopesRaw,
    required AppConfig localConfig,
    required Map<String, String> localTrackDigests,
    required DateTime nowUtc,
    required int clockOffsetMs,
    required List<String> warnings,
    required List<CloudSyncDiffItem> allDiffItems,
  }) async {
    _PreparedUsageLedgerScope? preparedLedger;
    if (config.isScopeEnabled(CloudSyncScope.usageLedger) &&
        adapter.usageLedger != null) {
      preparedLedger = _prepareUsageLedgerScope(
        mode: mode,
        prevCursor: state.scopeRevisions[CloudSyncScope.usageLedger.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.usageLedger.id],
        ),
        ledger: adapter.usageLedger!,
        state: state,
      );
      for (final item in preparedLedger.items) {
        allDiffItems.add(item.diffItem);
      }
    }

    _PreparedProviderProfilesScope? preparedProviders;
    if (config.isScopeEnabled(CloudSyncScope.providerProfiles)) {
      preparedProviders = await _prepareProviderProfilesScope(
        config: config,
        mode: mode,
        usedCursor: cursors.containsKey(CloudSyncScope.providerProfiles.id),
        prevCursor: state.scopeRevisions[CloudSyncScope.providerProfiles.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.providerProfiles.id],
        ),
        localConfig: localConfig,
        localTrackDigests: localTrackDigests,
        state: state,
        nowUtc: nowUtc,
        clockOffsetMs: clockOffsetMs,
        warnings: warnings,
      );
      for (final item in preparedProviders.profileItems) {
        allDiffItems.add(item.diffItem);
      }
      for (final item in preparedProviders.secretItems) {
        allDiffItems.add(item.diffItem);
      }
    }

    _PreparedDocScope? preparedSessions;
    if (config.isScopeEnabled(CloudSyncScope.sessions) &&
        adapter.sessionLog != null &&
        adapter.sessionLog!.isInitialized) {
      preparedSessions = await _prepareSessionsScope(
        config: config,
        mode: mode,
        usedCursor: cursors.containsKey(CloudSyncScope.sessions.id),
        prevCursor: state.scopeRevisions[CloudSyncScope.sessions.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.sessions.id],
        ),
        sessionLog: adapter.sessionLog!,
        state: state,
        warnings: warnings,
      );
      for (final item in preparedSessions.items) {
        allDiffItems.add(item.diffItem);
      }
    }

    _PreparedDocScope? preparedVectors;
    if (config.isScopeEnabled(CloudSyncScope.libraryVectors) &&
        adapter.vectorService != null) {
      preparedVectors = await _prepareVectorsScope(
        mode: mode,
        usedCursor: cursors.containsKey(CloudSyncScope.libraryVectors.id),
        prevCursor: state.scopeRevisions[CloudSyncScope.libraryVectors.id],
        remoteScope: CloudSyncService._mapOf(
          remoteScopesRaw[CloudSyncScope.libraryVectors.id],
        ),
        vectorSvc: adapter.vectorService!,
        state: state,
        nowUtc: nowUtc,
        warnings: warnings,
      );
      for (final item in preparedVectors.items) {
        allDiffItems.add(item.diffItem);
      }
    }

    return (
      usageLedger: preparedLedger,
      providerProfiles: preparedProviders,
      sessions: preparedSessions,
      libraryVectors: preparedVectors,
    );
  }
}
