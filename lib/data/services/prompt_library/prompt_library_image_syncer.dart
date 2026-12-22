import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/cloud_sync/cloud_sync_transport.dart';
import 'package:novelai_harness/data/services/path_confinement.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';

/// 词库云同步图片哈希校验、增量上传与按需下载协作者。
class PromptLibraryImageSyncer {
  PromptLibraryImageSyncer({
    required PromptLibraryService libraryService,
    Duration requestTimeout = const Duration(seconds: 30),
    int maxImageBytes = 8 * 1024 * 1024,
  }) : _library = libraryService,
       _requestTimeout = requestTimeout,
       _maxImageBytes = maxImageBytes;

  final PromptLibraryService _library;
  final Duration _requestTimeout;
  final int _maxImageBytes;

  Future<Map<String, LocalPreviewHashInfo>> collectLocalPathHashes(
    List<PromptComboEntry> entries,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) async {
    final previewDir = await _library.getPreviewDirectory();
    return CloudSyncTransport.collectLocalPathHashes(
      entries.expand((e) => e.managedImagePaths).toSet(),
      hashCache,
      allowedRoots: [previewDir.path],
    );
  }

  Map<String, LocalPreviewHashInfo> extractPreviewHashesById(
    List<PromptComboEntry> entries,
    Map<String, LocalPreviewHashInfo> pathHashes,
  ) {
    final byId = <String, LocalPreviewHashInfo>{};
    for (final entry in entries) {
      final path = entry.previewImagePath?.trim();
      if (path == null || path.isEmpty) continue;
      final info = pathHashes[path];
      if (info != null) {
        byId[entry.id] = info;
      }
    }
    return byId;
  }

  Map<String, String> buildExistingHashToPathMap(
    Map<String, LocalPreviewHashInfo> localPathHashes,
    Map<String, PromptPreviewHashCacheEntry> hashCache,
  ) => CloudSyncTransport.buildHashToLocalPath(localPathHashes, hashCache);

  Map<String, PromptPreviewHashCacheEntry> pruneStaleHashCache(
    Map<String, PromptPreviewHashCacheEntry> hashCache,
    List<PromptComboEntry> activeEntries,
  ) => CloudSyncTransport.prunePreviewHashCache(hashCache, activeEntries);

  Future<List<String>> checkMissingImages(
    http.Client client,
    PromptLibrarySyncConfig config,
    List<String> hashes,
  ) async {
    final uri = config.resolveApiUri('/api/images/check')!;
    final resp = await client
        .post(
          uri,
          headers: CloudSyncTransport.authHeaders(
            config.token,
            extra: const {'Content-Type': 'application/json'},
          ),
          body: jsonEncode({'hashes': hashes}),
        )
        .timeout(_requestTimeout);
    final data = CloudSyncTransport.decodeJsonResponse(resp);
    final rawMissing = data['missing'];
    if (rawMissing is! List) return const [];
    return rawMissing.map((e) => e.toString()).toList(growable: false);
  }

  Future<int> uploadMissingImages(
    http.Client client,
    PromptLibrarySyncConfig config, {
    required List<String> missing,
    required Map<String, LocalPreviewHashInfo> localPathHashes,
    required void Function(String) status,
  }) async {
    final hashToSource = <String, ({String path, String ext})>{};
    for (final entry in localPathHashes.entries) {
      hashToSource.putIfAbsent(
        entry.value.hash,
        () => (path: entry.key, ext: entry.value.ext),
      );
    }

    final previewDir = await _library.getPreviewDirectory();
    final canonicalRoots = PathConfinement.canonicalizeExistingDirs([
      previewDir.path,
    ]);

    var uploaded = 0;
    if (missing.isEmpty) return uploaded;

    var completed = 0;
    status('正在上传图片 (0/${missing.length})...');
    await CloudSyncTransport.runBounded<String, void>(missing, (hash, _) async {
      final source = hashToSource[hash];
      if (source == null) {
        completed++;
        return;
      }
      final file = PathConfinement.resolveConfinedFile(
        source.path,
        canonicalRoots,
      );
      if (file == null) {
        completed++;
        return;
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        completed++;
        return;
      }
      if (bytes.length > _maxImageBytes) {
        throw PromptLibrarySyncException(
          '图片超过 8 MiB 上传限制 (${p.basename(source.path)})',
        );
      }

      final uri = config.resolveApiUri('/api/images/$hash')!;
      final mime = switch (source.ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/png',
      };
      final resp = await client
          .put(
            uri,
            headers: CloudSyncTransport.authHeaders(
              config.token,
              extra: {'Content-Type': mime, 'X-Image-Ext': source.ext},
            ),
            body: bytes,
          )
          .timeout(const Duration(seconds: 60));
      CloudSyncTransport.decodeJsonResponse(resp);
      uploaded++;
      completed++;
      status('正在上传图片 ($completed/${missing.length})...');
    }, concurrency: CloudSyncTransport.defaultBlobConcurrency);

    return uploaded;
  }

  /// 并发下载 [entriesNeedingImage] 引用但本地尚缺失的图片，返回实际下载数量并原地更新映射。
  Future<int> downloadNeededImages(
    http.Client client,
    PromptLibrarySyncConfig config, {
    required List<RemotePromptEntryRecord> entriesNeedingImage,
    required Map<String, String> hashToLocalPath,
    required Map<String, PromptPreviewHashCacheEntry> hashCache,
    required void Function(String) status,
  }) async {
    final neededHashes = entriesNeedingImage
        .expand((r) => r.allReferencedImageHashes)
        .where((h) => !hashToLocalPath.containsKey(h))
        .toSet()
        .toList();
    if (neededHashes.isEmpty) return 0;

    var downloadedImages = 0;
    var completed = 0;
    status('正在下载图片 (0/${neededHashes.length})...');
    await CloudSyncTransport.runBounded<String, void>(neededHashes, (
      hash,
      _,
    ) async {
      final savedPath = await downloadAndSaveImage(
        client,
        config,
        hash: hash,
        extHint: entriesNeedingImage
            .map((r) => r.extHintForHash(hash))
            .whereType<String>()
            .firstOrNull,
        hashCache: hashCache,
      );
      if (savedPath != null) {
        hashToLocalPath[hash] = savedPath;
        downloadedImages++;
      }
      completed++;
      status('正在下载图片 ($completed/${neededHashes.length})...');
    }, concurrency: CloudSyncTransport.defaultBlobConcurrency);
    return downloadedImages;
  }

  Future<String?> downloadAndSaveImage(
    http.Client client,
    PromptLibrarySyncConfig config, {
    required String hash,
    String? extHint,
    required Map<String, PromptPreviewHashCacheEntry> hashCache,
  }) async {
    final uri = config.resolveApiUri('/api/images/$hash')!;
    final resp = await client
        .get(uri, headers: CloudSyncTransport.authHeaders(config.token))
        .timeout(const Duration(seconds: 60));
    if (resp.statusCode == 404) {
      debugPrint('[PromptSync] 云端缺失预览图: $hash');
      return null;
    }
    if (resp.statusCode >= 400) {
      throw PromptLibrarySyncException(
        '下载预览图失败 (HTTP ${resp.statusCode})',
        statusCode: resp.statusCode,
      );
    }

    final bytes = resp.bodyBytes;
    if (bytes.isEmpty) return null;
    final actualHash = sha256.convert(bytes).toString();
    if (actualHash != hash) {
      throw const PromptLibrarySyncException('下载的预览图 SHA-256 校验失败');
    }

    final ext = CloudSyncTransport.detectExt(
      bytes,
      extHint != null ? 'x.$extHint' : null,
    );
    final savedPath = await _library.savePreviewImageBytes(
      bytes,
      extension: ext,
    );
    if (savedPath != null) {
      try {
        final stat = await File(savedPath).stat();
        hashCache[savedPath] = PromptPreviewHashCacheEntry(
          sha256: hash,
          ext: ext,
          sizeBytes: stat.size,
          modifiedMs: stat.modified.millisecondsSinceEpoch,
        );
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'PromptLibrarySyncService',
          operation: 'cacheDownloadedPreviewStat',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return savedPath;
  }
}
