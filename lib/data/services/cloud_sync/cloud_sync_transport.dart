import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';

/// 本地图片哈希信息
typedef LocalPreviewHashInfo = ({String hash, String ext});

/// 云同步 v1/v2 共用的配置校验、HTTP JSON 解码、文件哈希缓存与扩展名嗅探工具
abstract final class CloudSyncTransport {
  static final RegExp _namespacePattern = RegExp(r'^[a-zA-Z0-9._-]+$');

  /// Blob 上传/下载默认并发上限（避免内存峰值与 Cloudflare Worker 限流）
  static const int defaultBlobConcurrency = 4;

  /// 分批 Push 默认并发上限（降低 D1 写入竞争）
  static const int defaultPushBatchConcurrency = 2;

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

  static String detectExt(Uint8List bytes, String? hint) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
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

  static String mimeFromExt(String ext) => switch (ext.toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'gz' => 'application/gzip',
    'json' => 'application/json',
    'md' || 'txt' || 'yaml' || 'yml' => 'text/plain; charset=utf-8',
    _ => 'application/octet-stream',
  };

  static Future<Map<String, LocalPreviewHashInfo>> collectLocalPathHashes(
    Set<String> uniquePaths,
    Map<String, PromptPreviewHashCacheEntry> hashCache, {
    Iterable<String>? allowedRoots,
  }) async {
    final canonicalRoots = allowedRoots != null
        ? PathConfinement.canonicalizeExistingDirs(allowedRoots)
        : null;
    if (allowedRoots != null &&
        (canonicalRoots == null || canonicalRoots.isEmpty)) {
      return const <String, LocalPreviewHashInfo>{};
    }

    final result = <String, LocalPreviewHashInfo>{};
    for (final rawPath in uniquePaths) {
      final File file;
      if (canonicalRoots != null) {
        final confined = PathConfinement.resolveConfinedFile(
          rawPath,
          canonicalRoots,
        );
        if (confined == null) continue;
        file = confined;
      } else {
        file = File(rawPath);
        if (!file.existsSync()) continue;
      }
      try {
        final stat = await file.stat();
        final modMs = stat.modified.millisecondsSinceEpoch;
        final cached = hashCache[rawPath];
        if (cached != null &&
            cached.sizeBytes == stat.size &&
            cached.modifiedMs == modMs) {
          result[rawPath] = (hash: cached.sha256, ext: cached.ext);
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        final digest = sha256.convert(bytes).toString();
        final ext = detectExt(bytes, rawPath);
        hashCache[rawPath] = PromptPreviewHashCacheEntry(
          sha256: digest,
          ext: ext,
          sizeBytes: stat.size,
          modifiedMs: modMs,
        );
        result[rawPath] = (hash: digest, ext: ext);
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'CloudSyncTransport',
          operation: 'collectLocalPathHash',
          error: error,
          stackTrace: stackTrace,
        );
      }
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
    List<PromptComboEntry> activeEntries,
  ) {
    final activePaths = activeEntries
        .expand((e) => e.managedImagePaths)
        .toSet();
    return {
      for (final e in hashCache.entries)
        if (activePaths.contains(e.key)) e.key: e.value,
    };
  }
}
