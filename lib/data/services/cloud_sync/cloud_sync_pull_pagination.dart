part of '../cloud_sync_service.dart';

sealed class _PullRemotePagesResult {
  const _PullRemotePagesResult();
}

final class _PullRemotePagesBudgetSkipped extends _PullRemotePagesResult {
  const _PullRemotePagesBudgetSkipped(this.plan);

  final CloudSyncPlan plan;
}

final class _PullRemotePagesLoaded extends _PullRemotePagesResult {
  const _PullRemotePagesLoaded({
    required this.workerProtocolVersion,
    required this.workerCapabilities,
    required this.clockOffsetMs,
    required this.remoteScopesRaw,
  });

  final int workerProtocolVersion;
  final Set<String> workerCapabilities;
  final int clockOffsetMs;
  final Map<String, dynamic> remoteScopesRaw;
}

extension _CloudSyncPullPagination on CloudSyncService {
  Future<_PullRemotePagesResult> _resolvePaginatedPull({
    required _CountingHttpClient client,
    required CloudSyncConfig config,
    required Uri pullUri,
    required CloudSyncPullRequest pullRequest,
    required http.Response firstPullResp,
    required PromptLibrarySyncMode mode,
    required CloudSyncState state,
    required bool isAuto,
    required int usedToday,
    required int budget,
    required DateTime nowUtc,
    required void Function(String msg) status,
  }) async {
    final pullJson = await _decodeJsonResponseAsync(firstPullResp);
    final workerProto = readJsonInt(pullJson, 'protocolVersion', 2);
    final rawCapabilities = pullJson['capabilities'];
    final workerCapabilities = rawCapabilities is List
        ? rawCapabilities.map((e) => e.toString()).toSet()
        : const <String>{};
    final serverTimeUtc = switch (pullJson['serverTime']) {
      final String rawServerTime => DateTime.tryParse(rawServerTime)?.toUtc(),
      _ => null,
    };
    final clockOffsetMs = CloudSyncMergeEngine.computeClockOffsetMs(
      serverTimeUtc: serverTimeUtc,
      clientNowUtc: DateTime.now().toUtc(),
    );
    final remoteScopesRaw = _normalizeRawScopesMap(pullJson['scopes']);
    final previousPageCursors = <String, ({int revision, String key})>{};
    var nextPageState = _extractNextPageState(
      remoteScopesRaw,
      pullRequest.enabledScopes,
      previousPageCursors,
    );
    var pageCount = 1;

    while (nextPageState.pendingScopes.isNotEmpty) {
      if (pageCount >= CloudSyncPullRequest.maxPullPages) {
        await _recordDailyRequests(
          state,
          client.requestCount,
          protocolVersion: workerProto,
        );
        throw const PromptLibrarySyncException(
          '云端拉取分页超过安全上限 (${CloudSyncPullRequest.maxPullPages} 页)，已中止以防止无限循环',
        );
      }
      if (isAuto && usedToday + client.requestCount >= budget) {
        await _recordDailyRequests(
          state,
          client.requestCount,
          protocolVersion: workerProto,
        );
        final usedAfter = (await _library.loadCloudSyncState())
            .requestsUsedToday(nowUtc);
        return _PullRemotePagesBudgetSkipped(
          CloudSyncService._previewPlanner.buildBudgetSkippedPlan(
            mode: mode,
            state: state,
            usedToday: usedAfter,
            budget: budget,
            nowUtc: nowUtc,
          ),
        );
      }

      pageCount++;
      status('正在分页拉取云端数据 (第 $pageCount 页)...');
      final pendingScopes = nextPageState.pendingScopes;
      previousPageCursors.addAll(nextPageState.pageCursors);

      final pageCursorPayload = nextPageState.pageCursors.isEmpty
          ? null
          : <String, Map<String, Object>>{
              for (final entry in nextPageState.pageCursors.entries)
                entry.key: {
                  'revision': entry.value.revision,
                  'key': entry.value.key,
                },
            };
      final nextPullResp = await client.post(
        pullUri,
        headers: _authHeaders(
          config,
          extra: const {'Content-Type': 'application/json'},
        ),
        body: jsonEncode(
          pullRequest.toPayload(
            config.normalizedNamespace,
            pageCursors: pageCursorPayload,
            scopesOverride: pendingScopes,
          ),
        ),
      );
      final nextPullJson = await _decodeJsonResponseAsync(nextPullResp);
      final rawNextScopes = nextPullJson['scopes'];
      if (rawNextScopes is! Map<Object?, Object?>) {
        await _recordDailyRequests(
          state,
          client.requestCount,
          protocolVersion: workerProto,
        );
        throw const PromptLibrarySyncException(
          '云端分页拉取响应缺少有效的 scopes 对象，已中止同步预览以避免提交不完整数据',
        );
      }
      final nextScopesRaw = Map<String, dynamic>.from(rawNextScopes);
      final validatedNextScopes = <String, dynamic>{};
      for (final scope in pendingScopes) {
        final rawIncoming = nextScopesRaw[scope.id];
        if (rawIncoming is! Map<Object?, Object?>) {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          throw PromptLibrarySyncException(
            '云端分页拉取缺少作用域 ${scope.id} 的续页数据，已中止同步预览以避免提交不完整数据',
          );
        }
        final incoming = Map<String, dynamic>.from(rawIncoming);
        final isPromptLibrary = scope == CloudSyncScope.promptLibrary;
        final itemsField = isPromptLibrary ? 'entries' : 'documents';
        final rawItems = incoming[itemsField];
        if (rawItems is! List ||
            rawItems.any((item) => item is! Map<Object?, Object?>)) {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          throw PromptLibrarySyncException(
            '云端分页拉取作用域 ${scope.id} 缺少有效的 $itemsField 列表，已中止同步预览以避免提交不完整数据',
          );
        }
        if (incoming.containsKey('hasMore') && incoming['hasMore'] is! bool) {
          await _recordDailyRequests(
            state,
            client.requestCount,
            protocolVersion: workerProto,
          );
          throw PromptLibrarySyncException(
            '云端分页拉取作用域 ${scope.id} 的 hasMore 字段格式无效，已中止同步预览',
          );
        }
        validatedNextScopes[scope.id] = incoming;
        final rawExisting = remoteScopesRaw[scope.id];
        if (rawExisting is! Map<Object?, Object?>) {
          remoteScopesRaw[scope.id] = incoming;
        } else {
          remoteScopesRaw[scope.id] = _mergePaginatedScope(
            Map<String, dynamic>.from(rawExisting),
            incoming,
            isPromptLibrary: isPromptLibrary,
          );
        }
      }
      try {
        nextPageState = _extractNextPageState(
          validatedNextScopes,
          pendingScopes,
          previousPageCursors,
        );
      } on PromptLibrarySyncException {
        await _recordDailyRequests(
          state,
          client.requestCount,
          protocolVersion: workerProto,
        );
        rethrow;
      }
    }

    return _PullRemotePagesLoaded(
      workerProtocolVersion: workerProto,
      workerCapabilities: workerCapabilities,
      clockOffsetMs: clockOffsetMs,
      remoteScopesRaw: remoteScopesRaw,
    );
  }

  static Map<String, dynamic> _normalizeRawScopesMap(Object? raw) =>
      switch (raw) {
        final Map<Object?, Object?> rawScopes => Map<String, dynamic>.from(
          rawScopes,
        ),
        _ => <String, dynamic>{},
      };

  static ({
    List<CloudSyncScope> pendingScopes,
    Map<String, ({int revision, String key})> pageCursors,
  })
  _extractNextPageState(
    Map<String, dynamic> pageScopesRaw,
    List<CloudSyncScope> requestedScopes,
    Map<String, ({int revision, String key})> previousCursors,
  ) {
    final pendingScopes = <CloudSyncScope>[];
    final nextCursors = <String, ({int revision, String key})>{};
    var pageMadeProgress = false;
    var hasDeferredScope = false;

    for (final scope in requestedScopes) {
      final scopeData = CloudSyncService._mapOf(pageScopesRaw[scope.id]);
      final itemsField = scope == CloudSyncScope.promptLibrary
          ? 'entries'
          : 'documents';
      final rawItems = scopeData[itemsField];
      final itemCount = rawItems is List ? rawItems.length : 0;

      if (scopeData['hasMore'] != true) {
        if (scopeData.isNotEmpty) {
          pageMadeProgress = true;
        }
        continue;
      }

      final prev = previousCursors[scope.id];
      final hasRawCursor =
          scopeData.containsKey('nextPageCursor') &&
          scopeData['nextPageCursor'] != null;

      if (!hasRawCursor) {
        // A scope deferred on its first page by the Worker byte budget emits
        // `hasMore: true`, empty items, and omits `nextPageCursor`.
        if (itemCount == 0 && prev == null) {
          hasDeferredScope = true;
          pendingScopes.add(scope);
          continue;
        }
        throw PromptLibrarySyncException('云端同步分页游标格式无效 (${scope.id})');
      }

      final cursorRaw = CloudSyncService._mapOf(scopeData['nextPageCursor']);
      final revRaw = cursorRaw['revision'];
      final keyRaw = cursorRaw['key'];
      if (revRaw is! num ||
          revRaw.toInt() != revRaw ||
          revRaw < 0 ||
          keyRaw is! String ||
          keyRaw.isEmpty) {
        throw PromptLibrarySyncException('云端同步分页游标格式无效 (${scope.id})');
      }
      final cursor = (revision: revRaw.toInt(), key: keyRaw);
      final cursorUnchanged =
          prev != null &&
          prev.revision == cursor.revision &&
          prev.key == cursor.key;
      if (cursorUnchanged) {
        // Deferred scope on a subsequent page keeps its previous cursor with 0 items;
        // allowed only if another scope made forward progress on this page.
        if (itemCount > 0) {
          throw PromptLibrarySyncException(
            '云端同步分页游标未推进 (${scope.id})，已中止以防止无限循环',
          );
        }
        hasDeferredScope = true;
      } else {
        pageMadeProgress = true;
      }
      pendingScopes.add(scope);
      nextCursors[scope.id] = cursor;
    }

    if (pendingScopes.isNotEmpty && hasDeferredScope && !pageMadeProgress) {
      throw const PromptLibrarySyncException('云端同步分页游标未推进，已中止以防止无限循环');
    }

    return (pendingScopes: pendingScopes, pageCursors: nextCursors);
  }

  static Map<String, dynamic> _mergePaginatedScope(
    Map<String, dynamic> existing,
    Map<String, dynamic> incoming, {
    required bool isPromptLibrary,
  }) {
    final itemsField = isPromptLibrary ? 'entries' : 'documents';
    final keyField = isPromptLibrary ? 'id' : 'docKey';
    final mergedByKey = <String, Map<String, dynamic>>{};
    final passthrough = <Object?>[];

    void appendItems(Object? rawList) {
      if (rawList is! List) return;
      for (final item in rawList) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final key = map[keyField];
          if (key is String && key.isNotEmpty) {
            mergedByKey[key] = map;
          } else {
            passthrough.add(map);
          }
        }
      }
    }

    appendItems(existing[itemsField]);
    appendItems(incoming[itemsField]);

    final existingRev = readJsonInt(existing, 'revision');
    final incomingRev = readJsonInt(incoming, 'revision');
    final merged = Map<String, dynamic>.from(existing)
      ..['revision'] = incomingRev > existingRev ? incomingRev : existingRev
      ..['unchanged'] = false
      ..['hasMore'] = incoming['hasMore'] == true
      ..[itemsField] = <Object?>[...mergedByKey.values, ...passthrough];
    if (incoming.containsKey('nextPageCursor')) {
      merged['nextPageCursor'] = incoming['nextPageCursor'];
    } else {
      merged.remove('nextPageCursor');
    }
    return merged;
  }
}
