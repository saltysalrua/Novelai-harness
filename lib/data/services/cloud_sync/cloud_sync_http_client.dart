part of '../cloud_sync_service.dart';

/// 精确记录每次 HTTP 请求数的包装客户端
class _CountingHttpClient {
  _CountingHttpClient(this._inner);

  final http.Client _inner;
  int requestCount = 0;

  Future<http.Response> get(
    Uri url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
  }) {
    requestCount++;
    return _inner.get(url, headers: headers).timeout(timeout);
  }

  Future<http.Response> post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 45),
  }) {
    requestCount++;
    return _inner.post(url, headers: headers, body: body).timeout(timeout);
  }

  Future<http.Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 60),
  }) {
    requestCount++;
    return _inner.put(url, headers: headers, body: body).timeout(timeout);
  }
}

extension _CloudSyncHttpClient on CloudSyncService {
  void _validateConfig(CloudSyncConfig config) =>
      CloudSyncTransport.validateConfig(
        endpoint: config.endpoint,
        healthUri: config.resolveApiUri('/api/health'),
        token: config.token,
        normalizedNamespace: config.normalizedNamespace,
      );

  Map<String, String> _authHeaders(
    CloudSyncConfig config, {
    Map<String, String>? extra,
  }) => CloudSyncTransport.authHeaders(config.token, extra: extra);

  Future<T> _withClient<T>(
    Future<T> Function(_CountingHttpClient client) action,
  ) => CloudSyncTransport.withHttpClient(
    _injectedClient,
    (client) => action(_CountingHttpClient(client)),
  );

  Future<Map<String, dynamic>> _decodeJsonResponseAsync(http.Response resp) =>
      CloudSyncTransport.decodeJsonResponseAsync(resp);

  Future<List<String>> _checkMissingBlobs(
    _CountingHttpClient client,
    CloudSyncConfig config,
    List<String> hashes,
  ) async {
    final uri = config.resolveApiUri('/api/blobs/check')!;
    final resp = await client.post(
      uri,
      headers: _authHeaders(
        config,
        extra: const {'Content-Type': 'application/json'},
      ),
      body: jsonEncode({'hashes': hashes}),
    );
    final data = await _decodeJsonResponseAsync(resp);
    final rawMissing = data['missing'];
    if (rawMissing is! List) return const [];
    return rawMissing.map((e) => e.toString()).toList(growable: false);
  }

  Future<void> _uploadBlob(
    _CountingHttpClient client,
    CloudSyncConfig config,
    CloudPendingBlob blob,
  ) async {
    if (blob.bytes.length > CloudSyncService._maxBlobBytes) {
      throw PromptLibrarySyncException(
        '文件超过 8 MiB 上传限制 (${blob.hash.substring(0, 8)})',
      );
    }
    final uri = config.resolveApiUri('/api/blobs/${blob.hash}')!;
    final resp = await client.put(
      uri,
      headers: _authHeaders(
        config,
        extra: {
          'Content-Type': blob.mimeType,
          'X-Blob-Ext': blob.ext,
          'X-Image-Ext': blob.ext,
        },
      ),
      body: blob.bytes,
    );
    await _decodeJsonResponseAsync(resp);
  }

  Future<Uint8List?> _downloadBlob(
    _CountingHttpClient client,
    CloudSyncConfig config,
    String hash,
  ) async {
    final uri = config.resolveApiUri('/api/blobs/$hash')!;
    final resp = await client.get(
      uri,
      headers: _authHeaders(config),
      timeout: const Duration(seconds: 60),
    );
    if (resp.statusCode == 404) {
      DiagnosticLogger.logInfo(
        scope: 'CloudSync',
        operation: 'downloadBlob',
        message: 'missing remote blob: $hash',
      );
      return null;
    }
    if (resp.statusCode >= 400) {
      throw PromptLibrarySyncException(
        '下载文件失败 (HTTP ${resp.statusCode})',
        statusCode: resp.statusCode,
      );
    }
    final bytes = resp.bodyBytes;
    if (bytes.isEmpty) return null;
    if (bytes.length > CloudSyncService._maxBlobBytes) {
      throw PromptLibrarySyncException(
        '下载的文件超过 8 MiB 限制 (${hash.substring(0, 8)})',
      );
    }
    final actualHash = await CloudSyncCodecs.sha256BytesAsync(bytes);
    if (actualHash != hash) {
      throw const PromptLibrarySyncException('下载的文件 SHA-256 校验失败');
    }
    return bytes;
  }

  Future<Map<String, int>> _pushV2Batch(
    _CountingHttpClient client,
    CloudSyncConfig config, {
    required String mode,
    List<RemotePromptEntryRecord>? promptEntries,
    required Map<String, List<CloudSyncDocumentRecord>> documentsByScope,
  }) async {
    final uri = config.resolveApiUri('/api/v2/sync/push')!;
    final payload = <String, dynamic>{
      'namespace': config.normalizedNamespace,
      'mode': mode,
      if (promptEntries != null)
        'prompt_library': {
          'entries': [
            for (final e in promptEntries)
              e.toJson(includeEmptyStyleParams: true),
          ],
        },
      if (documentsByScope.isNotEmpty)
        'documents': {
          for (final entry in documentsByScope.entries)
            entry.key: [for (final d in entry.value) d.toJson()],
        },
    };
    final encodedBody = await jsonEncodeIsolated(payload);
    final resp = await client.post(
      uri,
      headers: _authHeaders(
        config,
        extra: const {'Content-Type': 'application/json'},
      ),
      body: encodedBody,
      timeout: const Duration(seconds: 60),
    );
    final Map<String, dynamic> data;
    try {
      data = await _decodeJsonResponseAsync(resp);
    } on PromptLibrarySyncException catch (e) {
      final hasStyleParamsOnly =
          promptEntries != null &&
          promptEntries.any(
            (r) =>
                !r.isDeleted &&
                r.isStyle &&
                r.prompt.trim().isEmpty &&
                r.prefixPrompt.trim().isEmpty &&
                r.suffixPrompt.trim().isEmpty &&
                r.negativePrompt.trim().isEmpty &&
                r.styleParams != null,
          );
      if (e.statusCode == 400 &&
          hasStyleParamsOnly &&
          e.message.contains('缺少 title 或 prompt')) {
        throw PromptLibrarySyncException(
          '云端 Worker 版本过旧，不支持仅含画风参数的词条同步，请在 cloudflare/prompt-library-sync 目录重新执行 npm run deploy 升级后重试 (${e.message})',
          statusCode: e.statusCode,
        );
      }
      rethrow;
    }
    final out = <String, int>{};
    final scopes = data['scopes'];
    if (scopes is Map<Object?, Object?>) {
      for (final e in scopes.entries) {
        if (e.value case final Map<Object?, Object?> scopeMap) {
          if (scopeMap['revision'] case final num rev) {
            out[e.key.toString()] = rev.toInt();
          }
        }
      }
    }
    return out;
  }

  Future<void> _recordDailyRequests(
    CloudSyncState state,
    int delta, {
    int? protocolVersion,
    String? workerVersion,
    String? workerBuildHash,
  }) async {
    if (delta <= 0 &&
        protocolVersion == null &&
        workerVersion == null &&
        workerBuildHash == null) {
      return;
    }
    final today = CloudSyncState.todayUtcDateKey();
    final nextCount =
        (state.dailyRequestDate == today ? state.dailyRequestCount : 0) + delta;
    await _library.saveCloudSyncState(
      state.copyWith(
        dailyRequestDate: today,
        dailyRequestCount: nextCount,
        lastWorkerProtocolVersion:
            protocolVersion ?? state.lastWorkerProtocolVersion,
        lastWorkerVersion: workerVersion ?? state.lastWorkerVersion,
        lastWorkerBuildHash: workerBuildHash ?? state.lastWorkerBuildHash,
      ),
    );
  }
}
