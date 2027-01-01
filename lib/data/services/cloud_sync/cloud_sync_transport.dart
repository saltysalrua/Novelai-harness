import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/utils/image_binary_helpers.dart';
import 'package:novelai_harness/core/utils/isolated_compute.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:path/path.dart' as p;

/// 本地图片哈希信息
typedef LocalPreviewHashInfo = ({String hash, String ext});

/// 云同步 v1/v2 共用的配置校验、HTTP JSON 解码、文件哈希缓存与扩展名嗅探工具
abstract final class CloudSyncTransport {
  static final RegExp _namespacePattern = RegExp(r'^[a-zA-Z0-9._-]+$');

  /// Blob 上传/下载默认并发上限（避免内存峰值与 Cloudflare Worker 限流）
  static const int defaultBlobConcurrency = 4;

  /// 分批 Push 默认并发上限（降低 D1 写入竞争）
  static const int defaultPushBatchConcurrency = 2;

  /// 本地文件 stat/读取/哈希与作用域并发默认上限
  static const int defaultFileIoConcurrency = 6;

  /// 以有界并发度 [concurrency] 执行异步任务列表，保持结果与输入同序。
  /// 首个任务抛出异常后立即停止领取新任务，等待已在途任务结束后抛出首个异常。
  static Future<List<R>> runBounded<T, R>(
    List<T> items,
    Future<R> Function(T item, int index) task, {
    int concurrency = defaultBlobConcurrency,
  }) async {
    if (items.isEmpty) return const [];
    final effectiveConcurrency = concurrency < 1
        ? 1
        : (concurrency > items.length ? items.length : concurrency);
    final results = List<R?>.filled(items.length, null);
    var nextIndex = 0;
    Object? firstError;
    StackTrace? firstStackTrace;

    Future<void> worker() async {
      while (firstError == null) {
        final current = nextIndex;
        if (current >= items.length) break;
        nextIndex = current + 1;
        try {
          results[current] = await task(items[current], current);
        } catch (e, st) {
          if (firstError == null) {
            firstError = e;
            firstStackTrace = st;
          }
          break;
        }
      }
    }

    await Future.wait(
      List<Future<void>>.generate(effectiveConcurrency, (_) => worker()),
    );

    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
    return List<R>.generate(
      items.length,
      (i) => results[i] as R,
      growable: false,
    );
  }

  static void validateConfig({
    required String endpoint,
    required Uri? healthUri,
    required String token,
    required String normalizedNamespace,
  }) {
    if (endpoint.trim().isEmpty) {
      throw const PromptLibrarySyncException('请先填写 Cloudflare Worker 同步服务地址');
    }
    if (healthUri == null) {
      throw const PromptLibrarySyncException('同步服务地址格式无效 (需为 http/https URL)');
    }
    if (token.trim().isEmpty) {
      throw const PromptLibrarySyncException('请先填写同步访问密钥 (Token)');
    }
    if (normalizedNamespace.length > 64 ||
        !_namespacePattern.hasMatch(normalizedNamespace)) {
      throw const PromptLibrarySyncException(
        '命名空间仅支持字母、数字、点、下划线和短横线 (最多 64 字符)',
      );
    }
  }

  static Map<String, String> authHeaders(
    String token, {
    Map<String, String>? extra,
  }) => {'Authorization': 'Bearer ${token.trim()}', ...?extra};

  static Map<String, dynamic> decodeJsonResponse(http.Response resp) {
    Map<String, dynamic>? decoded;
    if (resp.body.isNotEmpty) {
      try {
        final raw = jsonDecode(resp.body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncTransport',
          operation: 'decodeJsonResponse',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return _finalizeDecodedJsonResponse(resp, decoded);
  }

  /// 异步解码 HTTP JSON 响应：大响应通过 [jsonDecodeIsolated] 卸载到后台 Isolate，
  /// 保持与 [decodeJsonResponse] 完全一致的状态码与错误处理语义。
  static Future<Map<String, dynamic>> decodeJsonResponseAsync(
    http.Response resp, {
    int thresholdBytes = kIsolateJsonThresholdBytes,
  }) async {
    Map<String, dynamic>? decoded;
    if (resp.body.isNotEmpty) {
      try {
        final raw = await jsonDecodeIsolated(
          resp.body,
          thresholdBytes: thresholdBytes,
        );
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        } else if (raw is Map<Object?, Object?>) {
          decoded = Map<String, dynamic>.from(raw);
        }
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncTransport',
          operation: 'decodeJsonResponseAsync',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return _finalizeDecodedJsonResponse(resp, decoded);
  }

  static Map<String, dynamic> _finalizeDecodedJsonResponse(
    http.Response resp,
    Map<String, dynamic>? decoded,
  ) {
    if (resp.statusCode >= 400 || decoded?['ok'] == false) {
      final msg =
          decoded?['error'] as String? ??
          (resp.statusCode == 401
              ? '同步密钥验证失败 (401)'
              : '云同步请求失败 (HTTP ${resp.statusCode})');
      throw PromptLibrarySyncException(msg, statusCode: resp.statusCode);
    }

    if (decoded == null) {
      throw PromptLibrarySyncException(
        '云端返回了无法解析的响应',
        statusCode: resp.statusCode,
      );
    }
    return decoded;
  }

  static Future<T> withHttpClient<T>(
    http.Client? injectedClient,
    Future<T> Function(http.Client client) action,
  ) async {
    if (injectedClient != null) {
      return action(injectedClient);
    }
    final client = http.Client();
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  /// 将远端修复记录的水合结果合并回本地 [PromptComboEntry]（保留非空字段）。
  static PromptComboEntry hydrateRepairedPromptComboEntry({
    required PromptComboEntry local,
    required RemotePromptEntryRecord repaired,
    required Map<String, String> hashToLocalPath,
  }) {
    final previewPath = repaired.previewHash != null
        ? (hashToLocalPath[repaired.previewHash!] ?? local.previewImagePath)
        : local.previewImagePath;
    final hydrated = repaired.toLocalEntry(
      previewImagePath: previewPath,
      resolveImagePath: (h) => hashToLocalPath[h],
    );
    return local.copyWith(
      series: hydrated.series.isNotEmpty ? hydrated.series : local.series,
      styleParams: hydrated.styleParams ?? local.styleParams,
      previewImagePath: previewPath,
      characterPrompts: hydrated.characterPrompts.isNotEmpty
          ? hydrated.characterPrompts
          : local.characterPrompts,
      linkedEntryIds: hydrated.linkedEntryIds.isNotEmpty
          ? hydrated.linkedEntryIds
          : local.linkedEntryIds,
      preciseReferences: hydrated.preciseReferences.isNotEmpty
          ? hydrated.preciseReferences
          : local.preciseReferences,
      vibeReferences: hydrated.vibeReferences.isNotEmpty
          ? hydrated.vibeReferences
          : local.vibeReferences,
    );
  }

  /// 将远端新增词组合按 `updatedAt` 降序转换为本地条目列表（供前置合并）。
  static List<PromptComboEntry> buildPrependedRemotePromptComboEntries({
    required Iterable<RemotePromptEntryRecord> pulledActive,
    required Set<String> existingIds,
    required Map<String, String> hashToLocalPath,
  }) {
    final newFromRemote =
        pulledActive.where((r) => !existingIds.contains(r.id)).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return [
      for (final r in newFromRemote)
        r.toLocalEntry(
          previewImagePath: r.previewHash != null
              ? hashToLocalPath[r.previewHash!]
              : null,
          resolveImagePath: (h) => hashToLocalPath[h],
        ),
    ];
  }

  static String detectExt(Uint8List bytes, String? hint) {
    final detectedMime = detectSupportedImageMimeType(
      bytes,
      strict: true,
      allowGif: false,
      minPngLength: 8,
    );
    if (detectedMime != null) {
      return imageExtensionFromMimeType(detectedMime);
    }
    if (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B) {
      return 'gz';
    }
    if (hint != null && hint.trim().isNotEmpty) {
      final ext = p
          .extension(hint.contains('.') ? hint : 'x.$hint')
          .replaceAll('.', '')
          .toLowerCase();
      if (ext == 'jpeg') return 'jpg';
      if (ext.isNotEmpty) return ext;
    }
    return 'png';
  }

  static String mimeFromExt(String ext) {
    final imageMime = tryImageMimeFromExtension(ext);
    if (imageMime != null) return imageMime;
    return switch (ext.toLowerCase()) {
      'gz' => 'application/gzip',
      'json' => 'application/json',
      'md' || 'txt' || 'yaml' || 'yml' => 'text/plain; charset=utf-8',
      _ => 'application/octet-stream',
    };
  }

  static Future<Map<String, LocalPreviewHashInfo>> collectLocalPathHashes(
    Set<String> uniquePaths,
    Map<String, PromptPreviewHashCacheEntry> hashCache, {
    Iterable<String>? allowedRoots,
    int concurrency = defaultFileIoConcurrency,
  }) async {
    final canonicalRoots = allowedRoots != null
        ? PathConfinement.canonicalizeExistingDirs(allowedRoots)
        : null;
    if (allowedRoots != null &&
        (canonicalRoots == null || canonicalRoots.isEmpty)) {
      return const <String, LocalPreviewHashInfo>{};
    }

    final pathList = uniquePaths.toList(growable: false);
    if (pathList.isEmpty) {
      return const <String, LocalPreviewHashInfo>{};
    }

    final entries =
        await runBounded<
          String,
          ({
            String rawPath,
            LocalPreviewHashInfo info,
            PromptPreviewHashCacheEntry? updatedCache,
          })?
        >(pathList, (rawPath, _) async {
          final File file;
          if (canonicalRoots != null) {
            final confined = PathConfinement.resolveConfinedFile(
              rawPath,
              canonicalRoots,
            );
            if (confined == null) return null;
            file = confined;
          } else {
            file = File(rawPath);
            if (!file.existsSync()) return null;
          }
          try {
            final stat = await file.stat();
            final modMs = stat.modified.millisecondsSinceEpoch;
            final cached = hashCache[rawPath];
            if (cached != null &&
                cached.sizeBytes == stat.size &&
                cached.modifiedMs == modMs) {
              return (
                rawPath: rawPath,
                info: (hash: cached.sha256, ext: cached.ext),
                updatedCache: null,
              );
            }
            final bytes = await file.readAsBytes();
            if (bytes.isEmpty) return null;
            final digest = await sha256BytesIsolated(bytes);
            final ext = detectExt(bytes, rawPath);
            final cacheEntry = PromptPreviewHashCacheEntry(
              sha256: digest,
              ext: ext,
              sizeBytes: stat.size,
              modifiedMs: modMs,
            );
            return (
              rawPath: rawPath,
              info: (hash: digest, ext: ext),
              updatedCache: cacheEntry,
            );
          } catch (error, stackTrace) {
            DiagnosticLogger.logError(
              scope: 'CloudSyncTransport',
              operation: 'collectLocalPathHash',
              error: error,
              stackTrace: stackTrace,
            );
            return null;
          }
        }, concurrency: concurrency);

    final result = <String, LocalPreviewHashInfo>{};
    for (final entry in entries) {
      if (entry == null) continue;
      if (entry.updatedCache != null) {
        hashCache[entry.rawPath] = entry.updatedCache!;
      }
      result[entry.rawPath] = entry.info;
    }
    return result;
  }

  static Map<String, String> buildHashToLocalPath(
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, PromptPreviewHashCacheEntry> hashCache, {
    Iterable<String>? allowedRoots,
  }) {
    final canonicalRoots = allowedRoots != null
        ? PathConfinement.canonicalizeExistingDirs(allowedRoots)
        : null;
    final map = <String, String>{};
    for (final e in localPathHashes.entries) {
      map.putIfAbsent(e.value.hash, () => e.key);
    }
    for (final cached in hashCache.entries) {
      if (map.containsKey(cached.value.sha256)) continue;
      if (canonicalRoots != null) {
        if (PathConfinement.resolveConfinedFile(cached.key, canonicalRoots) !=
            null) {
          map[cached.value.sha256] = cached.key;
        }
      } else if (File(cached.key).existsSync()) {
        map[cached.value.sha256] = cached.key;
      }
    }
    return map;
  }

  static Map<String, PromptPreviewHashCacheEntry> prunePreviewHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    List<PromptComboEntry> activeEntries, {
    Iterable<PromptInboxItem> activeInboxItems = const [],
  }) {
    final activePaths = <String>{
      ...activeEntries.expand((e) => e.managedImagePaths),
      ...activeInboxItems.expand((i) => i.managedImagePaths),
    };
    return {
      for (final e in hashCache.entries)
        if (activePaths.contains(e.key)) e.key: e.value,
    };
  }
}
