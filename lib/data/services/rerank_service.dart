import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/utils/http_protocol_helpers.dart';
import 'package:novelai_harness/core/utils/json_read_helpers.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';

/// 统一重排 (Rerank) 客户端
///
/// 兼容标准 Cohere Rerank 协议格式：
/// - 硅基流动免费 `BAAI/bge-reranker-v2-m3` (`https://api.siliconflow.cn/v1/rerank`)
/// - Cohere 官方 (`https://api.cohere.com/v2/rerank` / `/v1/rerank`)
/// - Jina Reranker 及各类兼容中转站 (`/v1/rerank`)
class RerankService {
  static final RerankService instance = RerankService._();

  RerankService._() : _client = http.Client(), _ownsClient = true;

  @visibleForTesting
  RerankService.forTesting({http.Client? httpClient})
    : _client = httpClient ?? http.Client(),
      _ownsClient = httpClient == null;

  final http.Client _client;
  final bool _ownsClient;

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

    final decoded =
        await postJsonObjectWithStatusMapping<SemanticSearchException>(
          client: _client,
          uri: uri,
          headers: headers,
          body: body,
          timeout: _timeout,
          statusPrefixBuilder: (statusCode) => switch (statusCode) {
            401 || 403 => 'Rerank 鉴权失败 ($statusCode)',
            429 => 'Rerank 触发频率或额度限制 (429)',
            _ => 'Rerank 返回 HTTP $statusCode',
          },
          invalidJsonMessage: 'Rerank 响应格式异常',
          timeoutMessage: 'Rerank 请求超时',
          failurePrefix: 'Rerank 请求失败',
          exceptionBuilder: (message, {statusCode}) =>
              SemanticSearchException(message, statusCode: statusCode),
        );
    final results = decoded['results'];
    if (results is! List) {
      throw const SemanticSearchException('Rerank 响应缺少 results 数组');
    }

    final parsed = <RerankResultItem>[];
    final seenIdx = <int>{};
    for (final raw in results) {
      if (raw is! Map<String, dynamic>) continue;
      final idx = readJsonNullableInt(raw, 'index');
      if (idx == null || idx < 0 || idx >= documents.length) continue;
      if (!seenIdx.add(idx)) continue;
      final score =
          readJsonNullableDouble(raw, 'relevance_score') ??
          readJsonDouble(raw, 'score');
      parsed.add(RerankResultItem(index: idx, relevanceScore: score));
    }
    parsed.sort((a, b) => b.relevanceScore.compareTo(a.relevanceScore));

    _cache[cacheKey] = parsed;
    if (_cache.length > _cacheCapacity) {
      _cache.remove(_cache.keys.first);
    }
    return parsed;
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

  void close() {
    if (_ownsClient) _client.close();
  }
}
