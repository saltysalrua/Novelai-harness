import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'package:novelai_harness/data/models/semantic_search_models.dart';

/// 统一重排 (Rerank) 客户端
///
/// 兼容标准 Cohere Rerank 协议格式：
/// - 硅基流动免费 `BAAI/bge-reranker-v2-m3` (`https://api.siliconflow.cn/v1/rerank`)
/// - Cohere 官方 (`https://api.cohere.com/v2/rerank` / `/v1/rerank`)
/// - Jina Reranker 及各类兼容中转站 (`/v1/rerank`)
class RerankService {
  static final RerankService instance = RerankService._();

  RerankService._() : _client = http.Client();

  RerankService.forTesting({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 20);
  static const int _cacheCapacity = 128;

  final LinkedHashMap<String, List<RerankResultItem>> _cache =
      LinkedHashMap<String, List<RerankResultItem>>();

  void clearCache() => _cache.clear();

  static Uri resolveRerankUri(String baseUrl) {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.endsWith('/rerank')) {
      return Uri.parse(clean);
    }
    return Uri.parse('$clean/rerank');
  }

  /// 对候选文档列表执行 Cross-Encoder 重排，按相关性降序返回索引与得分
  Future<List<RerankResultItem>> rerank({
    required String query,
    required List<String> documents,
    required SemanticSearchConfig config,
    int? topN,
  }) async {
    final q = query.trim();
    if (q.isEmpty || documents.isEmpty) return const [];
    if (!config.isRerankReady) {
      throw const SemanticSearchException('Rerank 服务未启用或配置不完整');
    }

    final effectiveTopN = (topN ?? documents.length).clamp(1, documents.length);
    final docsDigest = sha1
        .convert(utf8.encode(documents.join('\u0000')))
        .toString();
    final cacheKey =
        '${config.rerankBaseUrl.trim()}|${config.rerankModel.trim()}|$effectiveTopN|$q|$docsDigest';
    final cached = _cache.remove(cacheKey);
    if (cached != null) {
      _cache[cacheKey] = cached;
      return cached;
    }

    final uri = resolveRerankUri(config.rerankBaseUrl);
    final apiKey = config.effectiveRerankApiKey;
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
    };
    final body = <String, dynamic>{
      'model': config.rerankModel.trim(),
      'query': q,
      'documents': documents,
      'top_n': effectiveTopN,
      'return_documents': false,
    };

    try {
      final resp = await _client
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(_timeout);
      final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
      if (resp.statusCode != 200) {
        final detail = _extractErrorMessage(text);
        final prefix = switch (resp.statusCode) {
          401 || 403 => 'Rerank 鉴权失败 (${resp.statusCode})',
          429 => 'Rerank 触发频率或额度限制 (429)',
          _ => 'Rerank 返回 HTTP ${resp.statusCode}',
        };
        throw SemanticSearchException(
          detail.isNotEmpty ? '$prefix: $detail' : prefix,
          statusCode: resp.statusCode,
        );
      }

      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        throw const SemanticSearchException('Rerank 响应格式异常');
      }
      final results = decoded['results'];
      if (results is! List) {
        throw const SemanticSearchException('Rerank 响应缺少 results 数组');
      }

      final parsed = <RerankResultItem>[];
      final seenIdx = <int>{};
      for (final raw in results) {
        if (raw is! Map<String, dynamic>) continue;
        final idx = (raw['index'] as num?)?.toInt();
        if (idx == null || idx < 0 || idx >= documents.length) continue;
        if (!seenIdx.add(idx)) continue;
        final score =
            (raw['relevance_score'] as num?)?.toDouble() ??
            (raw['score'] as num?)?.toDouble() ??
            0.0;
        parsed.add(RerankResultItem(index: idx, relevanceScore: score));
      }
      parsed.sort((a, b) => b.relevanceScore.compareTo(a.relevanceScore));

      _cache[cacheKey] = parsed;
      if (_cache.length > _cacheCapacity) {
        _cache.remove(_cache.keys.first);
      }
      return parsed;
    } on SemanticSearchException {
      rethrow;
    } on TimeoutException {
      throw const SemanticSearchException('Rerank 请求超时');
    } catch (e) {
      throw SemanticSearchException('Rerank 请求失败: $e');
    }
  }

  /// 探测 Rerank 连通性并返回最高分候选得分
  Future<double> testConnection(SemanticSearchConfig config) async {
    final testCfg = config.copyWith(rerankEnabled: true);
    if (!testCfg.isRerankReady) {
      throw const SemanticSearchException('请先填写完整的 Rerank 端点、模型与 API Key');
    }
    final res = await rerank(
      query: 'white thighhighs school uniform girl',
      documents: const [
        '1girl, white thighhighs, serafuku, school uniform',
        'mecha robot in outer space, sci-fi',
      ],
      config: testCfg,
      topN: 2,
    );
    if (res.isEmpty) {
      throw const SemanticSearchException('Rerank 返回了空结果');
    }
    return res.first.relevanceScore;
  }

  static String _extractErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return (err['message'] as String).trim();
        }
        if (err is String && err.trim().isNotEmpty) return err.trim();
        if (decoded['message'] is String) {
          return (decoded['message'] as String).trim();
        }
      }
    } catch (_) {}
    final trimmed = body.trim();
    return trimmed.length > 160 ? '${trimmed.substring(0, 160)}…' : trimmed;
  }

  void dispose() => _client.close();
}
