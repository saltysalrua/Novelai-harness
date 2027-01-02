import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:path/path.dart' as p;

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// Danbooru 向量底包清单拉取、流式下载、SHA-256 校验与临时文件清理器
class DanbooruVectorBundleDownloader {
  const DanbooruVectorBundleDownloader(this._httpClient);

  final http.Client _httpClient;

  /// 清理下载/解压中途异常中断遗留的 `<targetPath>.*.tmp` 大临时文件
  Future<int> sweepTempFilesForTarget(String targetPath) async {
    final targetDir = Directory(p.dirname(targetPath));
    if (!await targetDir.exists()) return 0;
    final prefix = '${p.basename(targetPath)}.';
    var removed = 0;
    await for (final entity in targetDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith(prefix) || !name.endsWith('.tmp')) continue;
      try {
        await entity.delete();
        removed++;
      } catch (error, stackTrace) {
        DiagnosticLogger.logError(
          scope: 'DanbooruVectorBundleDownloader',
          operation: 'sweepTempFilesForTarget.delete',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return removed;
  }

  /// 在线拉取 GitHub Releases 向量包清单（超时或网络异常自动回退内置清单）
  Future<List<DanbooruVectorPackOption>> fetchAvailablePacks({
    String manifestUrl = DanbooruVectorPackCatalog.defaultManifestUrl,
  }) async {
    try {
      final resp = await _httpClient
          .get(Uri.parse(manifestUrl))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final baseUrl = manifestUrl.substring(
          0,
          math.max(0, manifestUrl.lastIndexOf('/')),
        );
        final parsed = DanbooruVectorPackCatalog.parseManifestJson(
          utf8.decode(resp.bodyBytes, allowMalformed: true),
          baseReleaseUrl: baseUrl.isNotEmpty
              ? baseUrl
              : DanbooruVectorPackCatalog.defaultReleaseBaseUrl,
        );
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DanbooruVectorIndexService',
        operation: 'fetchAvailablePacks',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return DanbooruVectorPackCatalog.builtinPacks;
  }

  /// 从指定 URL 下载向量包到临时文件并校验可选 SHA-256，完成后交由 [installFromTempFile] 安装。
  Future<DanbooruVectorIndexInfo> downloadAndInstall({
    required String url,
    required String targetPath,
    required bool sweepExistingTemps,
    required Future<DanbooruVectorIndexInfo> Function(String tempPath)
    installFromTempFile,
    String? expectedSha256,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      throw const SemanticSearchException('请输入有效的向量底包下载地址');
    }
    final req = http.Request('GET', uri);
    final resp = await _httpClient
        .send(req)
        .timeout(const Duration(seconds: 45));
    if (resp.statusCode != 200) {
      throw SemanticSearchException(
        '下载向量底包失败: HTTP ${resp.statusCode}',
        statusCode: resp.statusCode,
      );
    }
    final total = resp.contentLength;
    final targetDir = Directory(p.dirname(targetPath));
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    if (sweepExistingTemps) {
      await sweepTempFilesForTarget(targetPath);
    }
    final downloadTmp = File(
      '$targetPath.dl.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final expectHash = expectedSha256?.trim().toLowerCase() ?? '';
    final digestSink = _DigestSink();
    final hashInput = expectHash.isNotEmpty
        ? sha256.startChunkedConversion(digestSink)
        : null;
    final fileSink = downloadTmp.openWrite();
    var received = 0;
    try {
      await for (final chunk in resp.stream.timeout(
        const Duration(seconds: 45),
      )) {
        fileSink.add(chunk);
        hashInput?.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await fileSink.flush();
      await fileSink.close();
      hashInput?.close();

      if (expectHash.isNotEmpty) {
        final actualHash = digestSink.value?.toString().toLowerCase() ?? '';
        if (actualHash != expectHash) {
          throw const SemanticSearchException('向量包 SHA-256 校验失败，请重试下载');
        }
      }
      return await installFromTempFile(downloadTmp.path);
    } catch (_) {
      try {
        await fileSink.close();
      } catch (closeError, closeStack) {
        DiagnosticLogger.logError(
          scope: 'DanbooruVectorBundleDownloader',
          operation: 'downloadAndInstall.closeFileSink',
          error: closeError,
          stackTrace: closeStack,
        );
      }
      rethrow;
    } finally {
      try {
        if (await downloadTmp.exists()) {
          await downloadTmp.delete();
        }
      } catch (cleanupError, cleanupStack) {
        DiagnosticLogger.logError(
          scope: 'DanbooruVectorBundleDownloader',
          operation: 'downloadAndInstall.cleanupTempFile',
          error: cleanupError,
          stackTrace: cleanupStack,
        );
      }
    }
  }
}
