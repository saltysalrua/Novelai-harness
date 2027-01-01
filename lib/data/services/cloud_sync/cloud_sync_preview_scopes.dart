part of '../cloud_sync_service.dart';

extension _CloudSyncPreviewScopes on CloudSyncService {
  Future<({List<CloudSyncDiffItem> items, _PreparedSyncContext context})>
  _prepareAllEnabledScopes({
    required CloudSyncConfig config,
    required CloudSyncHost adapter,
    required PromptLibrarySyncMode mode,
    required bool isAuto,
    required CloudSyncState initialState,
    required CloudSyncState updatedStateAfterPull,
    required int workerProtocolVersion,
    required Set<String> workerCapabilities,
    required Map<String, int> cursors,
    required Map<String, dynamic> remoteScopesRaw,
    required DateTime nowUtc,
    required int clockOffsetMs,
    required List<String> warnings,
  }) async {
    final localConfig = adapter.readConfig();
    final localTrackDigests = CloudSyncService.computeLocalConfigTrackDigests(
      localConfig,
    );
    final enabledOrdered = <CloudSyncScope>[
      for (final scope in CloudSyncScope.orderedAll)
        if (_isPreviewScopeRunnable(scope, config, adapter)) scope,
    ];

    _PreparedPromptLibraryScope? preparedPromptLib;
    _PreparedDocScope? preparedInbox;
    _PreparedPreferencesScope? preparedPrefs;
    _PreparedDocScope? preparedAgentBundle;
    final deferredSkillKeys = <String>{};
    _PreparedUsageLedgerScope? preparedLedger;
    _PreparedProviderProfilesScope? preparedProviders;
    _PreparedDocScope? preparedSessions;
    _PreparedDocScope? preparedVectors;

    final scopeResults =
        await CloudSyncTransport.runBounded<
          CloudSyncScope,
          ({
            CloudSyncScope scope,
            List<CloudSyncDiffItem> items,
            List<String> warnings,
          })
        >(enabledOrdered, (scope, _) async {
          final scopeItems = <CloudSyncDiffItem>[];
          final scopeWarnings = <String>[];
          switch (scope) {
            case CloudSyncScope.promptLibrary:
              final prepared = await _preparePromptLibraryScope(
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                workerCapabilities: workerCapabilities,
                state: initialState,
                clockOffsetMs: clockOffsetMs,
                warnings: scopeWarnings,
              );
              preparedPromptLib = prepared;
              for (final item in prepared.items) {
                scopeItems.add(item.diffItem);
              }
            case CloudSyncScope.promptInbox:
              final prepared = await _prepareInboxScope(
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                state: initialState,
                clockOffsetMs: clockOffsetMs,
                warnings: scopeWarnings,
              );
              preparedInbox = prepared;
              for (final item in prepared.items) {
                scopeItems.add(item.diffItem);
              }
            case CloudSyncScope.agentBundle:
              final prepared = await _prepareAgentBundleScope(
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                localConfig: localConfig,
                localTrackDigests: localTrackDigests,
                skillPkgSvc: adapter.skillPackageService,
                state: initialState,
                warnings: scopeWarnings,
                deferredSkillKeys: deferredSkillKeys,
                nowUtc: nowUtc,
                clockOffsetMs: clockOffsetMs,
              );
              preparedAgentBundle = prepared;
              for (final item in prepared.items) {
                scopeItems.add(item.diffItem);
              }
            case CloudSyncScope.preferences:
              final prepared = await _preparePreferencesScope(
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                localConfig: localConfig,
                localTrackDigests: localTrackDigests,
                state: initialState,
                nowUtc: nowUtc,
                clockOffsetMs: clockOffsetMs,
              );
              preparedPrefs = prepared;
              if (prepared.item != null) {
                scopeItems.add(prepared.item!.diffItem);
              }
            case CloudSyncScope.usageLedger:
              final prepared = await _prepareUsageLedgerScope(
                mode: mode,
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                ledger: adapter.usageLedger!,
                state: initialState,
              );
              preparedLedger = prepared;
              for (final item in prepared.items) {
                scopeItems.add(item.diffItem);
              }
            case CloudSyncScope.providerProfiles:
              final prepared = await _prepareProviderProfilesScope(
                config: config,
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                localConfig: localConfig,
                localTrackDigests: localTrackDigests,
                state: initialState,
                nowUtc: nowUtc,
                clockOffsetMs: clockOffsetMs,
                warnings: scopeWarnings,
              );
              preparedProviders = prepared;
              for (final item in prepared.profileItems) {
                scopeItems.add(item.diffItem);
              }
              for (final item in prepared.secretItems) {
                scopeItems.add(item.diffItem);
              }
            case CloudSyncScope.sessions:
              final prepared = await _prepareSessionsScope(
                config: config,
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                sessionLog: adapter.sessionLog!,
                state: initialState,
                warnings: scopeWarnings,
              );
              preparedSessions = prepared;
              for (final item in prepared.items) {
                scopeItems.add(item.diffItem);
              }
            case CloudSyncScope.libraryVectors:
              final prepared = await _prepareVectorsScope(
                mode: mode,
                usedCursor: cursors.containsKey(scope.id),
                prevCursor: initialState.scopeRevisions[scope.id],
                remoteScope: CloudSyncService._mapOf(remoteScopesRaw[scope.id]),
                vectorSvc: adapter.vectorService!,
                state: initialState,
                nowUtc: nowUtc,
                warnings: scopeWarnings,
              );
              preparedVectors = prepared;
              for (final item in prepared.items) {
                scopeItems.add(item.diffItem);
              }
          }
          return (scope: scope, items: scopeItems, warnings: scopeWarnings);
        }, concurrency: CloudSyncTransport.defaultFileIoConcurrency);

    final allDiffItems = <CloudSyncDiffItem>[];
    for (final res in scopeResults) {
      allDiffItems.addAll(res.items);
      warnings.addAll(res.warnings);
    }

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
        promptLibrary: preparedPromptLib,
        promptInbox: preparedInbox,
        preferences: preparedPrefs,
        agentBundle: preparedAgentBundle,
        deferredSkillKeys: deferredSkillKeys,
        usageLedger: preparedLedger,
        providerProfiles: preparedProviders,
        sessions: preparedSessions,
        libraryVectors: preparedVectors,
      ),
    );
  }

  bool _isPreviewScopeRunnable(
    CloudSyncScope scope,
    CloudSyncConfig config,
    CloudSyncHost adapter,
  ) {
    if (!config.isScopeEnabled(scope)) return false;
    return switch (scope) {
      CloudSyncScope.usageLedger => adapter.usageLedger != null,
      CloudSyncScope.sessions =>
        adapter.sessionLog != null && adapter.sessionLog!.isInitialized,
      CloudSyncScope.libraryVectors => adapter.vectorService != null,
      _ => true,
    };
  }
}
