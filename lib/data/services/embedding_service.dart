import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:novelai_harness/core/utils/http_protocol_helpers.dart';
import 'package:novelai_harness/core/utils/llm_endpoint_normalizer.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';

/// 统一文本向量化 (Embedding) 客户端
///
/// 支持三种主流协议：
/// 1. OpenAI 兼容 (`/v1/embeddings`) —— 通吃硅基流动免费 `BAAI/bge-m3`、本机 Ollama、LM Studio 及各类中转站
/// 2. Google Gemini (`:embedContent` / `:batchEmbedContents`) —— 支持 `gemini-embedding-001` 免费额度与维度截断
/// 3. Cohere (`/v2/embed`) —— 支持 `embed-v4.0` / `embed-multilingual-v3.0`
class EmbeddingService {
  static final EmbeddingService instance = EmbeddingService._();

  EmbeddingService._() : _client = http.Client(), _ownsClient = true;

  @visibleForTesting
  EmbeddingService.forTesting({http.Client? httpClient})
    : _client = httpClient ?? http.Client(),
      _ownsClient = httpClient == null;

  final http.Client _client;
  final bool _ownsClient;

  static const Duration _timeout = Duration(seconds: 30);
  static const int _queryCacheCapacity = 200;

  /// Query 向量 LRU 缓存（键 = modelKey|query），避免重复请求免费额度
  final LinkedHashMap<String, Float32List> _queryCache =
      LinkedHashMap<String, Float32List>();

  void clearCache() => _queryCache.clear();

  /// 将单条查询转为 L2 归一化向量（带 LRU 缓存）
  Future<Float32List> embedQuery(
    String query, {
    required SemanticSearchConfig config,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      throw const SemanticSearchException('查询内容不能为空');
    }
    final cacheKey = '${config.embeddingModelKey}|$q';
    final cached = _queryCache.remove(cacheKey);
    if (cached != null) {
      _queryCache[cacheKey] = cached;
      return cached;
    }

    final vectors = await embedTexts(
      [q],
      config: config,
      inputType: EmbeddingInputType.query,
    );
    if (vectors.isEmpty) {
      throw const SemanticSearchException('Embedding 服务未返回向量');
    }
    final vec = vectors.first;
    _queryCache[cacheKey] = vec;
    if (_queryCache.length > _queryCacheCapacity) {
      _queryCache.remove(_queryCache.keys.first);
    }
    return vec;
  }

  /// 批量将多条查询转为 L2 归一化向量（复用 LRU 缓存并对未命中项去重后单次批量请求）
  Future<List<Float32List>> embedQueries(
    List<String> queries, {
    required SemanticSearchConfig config,
  }) async {
    if (queries.isEmpty) return const [];

    final trimmed = List<String>.generate(queries.length, (i) {
      final q = queries[i].trim();
      if (q.isEmpty) {
        throw const SemanticSearchException('查询内容不能为空');
      }
      return q;
    }, growable: false);

    final results = List<Float32List?>.filled(trimmed.length, null);
    final missedQueries = <String>[];
    final missedIndices = <String, List<int>>{};

    for (var i = 0; i < trimmed.length; i++) {
      final q = trimmed[i];
      final cacheKey = '${config.embeddingModelKey}|$q';
      final cached = _queryCache.remove(cacheKey);
      if (cached != null) {
        _queryCache[cacheKey] = cached;
        results[i] = cached;
      } else {
        final indices = missedIndices.putIfAbsent(q, () {
          missedQueries.add(q);
          return <int>[];
        });
        indices.add(i);
      }
    }

    if (missedQueries.isNotEmpty) {
      final vectors = await embedTexts(
        missedQueries,
        config: config,
        inputType: EmbeddingInputType.query,
      );
      if (vectors.length != missedQueries.length) {
        throw SemanticSearchException(
          'Embedding 返回条数不匹配：期望 ${missedQueries.length}，实际 ${vectors.length}',
        );
      }
      for (var i = 0; i < missedQueries.length; i++) {
        final q = missedQueries[i];
        final vec = vectors[i];
        if (vec.isEmpty) {
          throw const SemanticSearchException('Embedding 服务未返回向量');
        }
        final cacheKey = '${config.embeddingModelKey}|$q';
        _queryCache.remove(cacheKey);
        _queryCache[cacheKey] = vec;
        while (_queryCache.length > _queryCacheCapacity) {
          _queryCache.remove(_queryCache.keys.first);
        }
        for (final targetIdx in missedIndices[q]!) {
          results[targetIdx] = vec;
        }
      }
    }

    return [for (final vec in results) vec!];
  }

  /// 批量将文本列表转为 L2 归一化向量（自动按协议分批串行发送，防止触发免费 RPM 限流）
  Future<List<Float32List>> embedTexts(
    List<String> texts, {
    required SemanticSearchConfig config,
    EmbeddingInputType inputType = EmbeddingInputType.document,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (texts.isEmpty) return const [];
    if (!config.isEmbeddingReady) {
      throw const SemanticSearchException('Embedding 服务未启用或配置不完整');
    }

    final batchSize = switch (config.embeddingProvider) {
      EmbeddingProviderType.openaiCompatible => 32,
      EmbeddingProviderType.gemini => 64,
      EmbeddingProviderType.cohere => 64,
    };

    final all = <Float32List>[];
    for (var start = 0; start < texts.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, texts.length);
      final batch = texts.sublist(start, end);
      final batchVecs = switch (config.embeddingProvider) {
        EmbeddingProviderType.openaiCompatible => await _embedOpenAiBatch(
          batch,
          config,
        ),
        EmbeddingProviderType.gemini => await _embedGeminiBatch(
          batch,
          config,
          inputType,
        ),
        EmbeddingProviderType.cohere => await _embedCohereBatch(
          batch,
          config,
          inputType,
        ),
      };
      if (batchVecs.length != batch.length) {
        throw SemanticSearchException(
          'Embedding 返回条数不匹配：期望 ${batch.length}，实际 ${batchVecs.length}',
        );
      }
      all.addAll(batchVecs);
      onProgress?.call(all.length, texts.length);
    }
    return all;
  }

  /// 探测连通性并返回实际向量维度
  Future<int> testConnection(SemanticSearchConfig config) async {
    final testCfg = config.copyWith(embeddingEnabled: true);
    if (!testCfg.isEmbeddingReady) {
      throw const SemanticSearchException('请先填写完整的端点、模型与 API Key');
    }
    final vecs = await embedTexts(
      const ['anime illustration'],
      config: testCfg,
      inputType: EmbeddingInputType.query,
    );
    if (vecs.isEmpty || vecs.first.isEmpty) {
      throw const SemanticSearchException('返回了空向量');
    }
    return vecs.first.length;
  }

  // ── 协议 1: OpenAI 兼容 (/v1/embeddings) ──────────────────

  static Uri resolveOpenAiEmbeddingsUri(String baseUrl) =>
      Uri.parse(appendEndpointSuffix(baseUrl, '/embeddings'));

  Future<List<Float32List>> _embedOpenAiBatch(
    List<String> batch,
    SemanticSearchConfig config,
  ) async {
    final uri = resolveOpenAiEmbeddingsUri(config.embeddingBaseUrl);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (config.embeddingApiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${config.embeddingApiKey.trim()}',
    };
    final body = <String, dynamic>{
      'model': config.embeddingModel.trim(),
      'input': batch,
      'encoding_format': 'float',
      if (config.embeddingDimensions > 0)
        'dimensions': config.embeddingDimensions,
    };

    final decoded = await _postJson(uri, headers, body);
    final data = decoded['data'];
    if (data is! List) {
      throw const SemanticSearchException('OpenAI Embedding 响应缺少 data 数组');
    }

    final indexed = <({int index, Float32List vec})>[];
    for (var i = 0; i < data.length; i++) {
      final item = data[i];
      if (item is! Map<String, dynamic>) continue;
      final idx = item['index'] ?? i;
      if (idx is! num || !idx.isFinite || idx != idx.toInt()) {
        throw const SemanticSearchException('OpenAI Embedding 响应的 index 不是整数');
      }
      final rawEmb = item['embedding'];
      if (rawEmb is! List) continue;
      indexed.add((index: idx.toInt(), vec: _parseNormalizedVector(rawEmb)));
    }
    indexed.sort((a, b) => a.index.compareTo(b.index));
    return [for (final item in indexed) item.vec];
  }

  // ── 协议 2: Google Gemini (:embedContent / :batchEmbedContents) ──

  static String _normalizeGeminiModelPath(String model) {
    final trimmed = model.trim();
    return trimmed.startsWith('models/') ? trimmed : 'models/$trimmed';
  }

  static Uri resolveGeminiUri(
    String baseUrl,
    String model, {
    required bool batch,
  }) {
    final clean = trimTrailingSlashes(baseUrl);
    final modelPath = _normalizeGeminiModelPath(model);
    final action = batch ? 'batchEmbedContents' : 'embedContent';
    return Uri.parse('$clean/$modelPath:$action');
  }

  Future<List<Float32List>> _embedGeminiBatch(
    List<String> batch,
    SemanticSearchConfig config,
    EmbeddingInputType inputType,
  ) async {
    final taskType = inputType == EmbeddingInputType.query
        ? 'RETRIEVAL_QUERY'
        : 'RETRIEVAL_DOCUMENT';
    final modelPath = _normalizeGeminiModelPath(config.embeddingModel);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (config.embeddingApiKey.trim().isNotEmpty)
        'x-goog-api-key': config.embeddingApiKey.trim(),
    };

    if (batch.length == 1) {
      final uri = resolveGeminiUri(
        config.embeddingBaseUrl,
        config.embeddingModel,
        batch: false,
      );
      final body = <String, dynamic>{
        'model': modelPath,
        'content': {
          'parts': [
            {'text': batch.first},
          ],
        },
        'taskType': taskType,
        if (config.embeddingDimensions > 0)
          'outputDimensionality': config.embeddingDimensions,
      };
      final decoded = await _postJson(uri, headers, body);
      final emb = decoded['embedding'];
      final values = emb is Map<String, dynamic> ? emb['values'] : null;
      if (values is! List) {
        throw const SemanticSearchException('Gemini 响应缺少 embedding.values');
      }
      return [_parseNormalizedVector(values)];
    }

    final uri = resolveGeminiUri(
      config.embeddingBaseUrl,
      config.embeddingModel,
      batch: true,
    );
    final body = <String, dynamic>{
      'requests': [
        for (final text in batch)
          <String, dynamic>{
            'model': modelPath,
            'content': {
              'parts': [
                {'text': text},
              ],
            },
            'taskType': taskType,
            if (config.embeddingDimensions > 0)
              'outputDimensionality': config.embeddingDimensions,
          },
      ],
    };
    final decoded = await _postJson(uri, headers, body);
    final embeddings = decoded['embeddings'];
    if (embeddings is! List) {
      throw const SemanticSearchException('Gemini 批量响应缺少 embeddings 数组');
    }
    final results = <Float32List>[];
    for (final item in embeddings) {
      if (item is Map<String, dynamic> && item['values'] is List) {
        results.add(_parseNormalizedVector(item['values'] as List<dynamic>));
      }
    }
    return results;
  }

  // ── 协议 3: Cohere (/v2/embed) ────────────────────────────

  static Uri resolveCohereEmbedUri(String baseUrl) =>
      Uri.parse(appendEndpointSuffix(baseUrl, '/embed'));

  Future<List<Float32List>> _embedCohereBatch(
    List<String> batch,
    SemanticSearchConfig config,
    EmbeddingInputType inputType,
  ) async {
    final uri = resolveCohereEmbedUri(config.embeddingBaseUrl);
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${config.embeddingApiKey.trim()}',
    };
    final body = <String, dynamic>{
      'model': config.embeddingModel.trim(),
      'texts': batch,
      'input_type': inputType == EmbeddingInputType.query
          ? 'search_query'
          : 'search_document',
      'embedding_types': const ['float'],
      if (config.embeddingDimensions > 0)
        'output_dimension': config.embeddingDimensions,
    };

    final decoded = await _postJson(uri, headers, body);
    final embeddings = decoded['embeddings'];
    List<dynamic>? rawList;
    if (embeddings is Map<String, dynamic> && embeddings['float'] is List) {
      rawList = embeddings['float'] as List<dynamic>;
    } else if (embeddings is List) {
      rawList = embeddings;
    }
    if (rawList == null) {
      throw const SemanticSearchException('Cohere 响应缺少 embeddings 数据');
    }
    return [
      for (final row in rawList)
        if (row is List) _parseNormalizedVector(row),
    ];
  }

  // ── 通用 HTTP 与向量解析 ──────────────────────────────────

  Float32List _parseNormalizedVector(List<dynamic> raw) {
    final values = List<double>.generate(
      raw.length,
      (i) => switch (raw[i]) {
        final num value when value.isFinite => value.toDouble(),
        _ => throw SemanticSearchException('Embedding 向量第 ${i + 1} 项不是有限数值'),
      },
      growable: false,
    );
    return VectorQuantizer.l2Normalize(values);
  }

  Future<Map<String, dynamic>> _postJson(
    Uri uri,
    Map<String, String> headers,
    Map<String, dynamic> body,
  ) => postJsonObjectWithStatusMapping<SemanticSearchException>(
    client: _client,
    uri: uri,
    headers: headers,
    body: body,
    timeout: _timeout,
    statusPrefixBuilder: (statusCode) => switch (statusCode) {
      401 || 403 => '鉴权失败 ($statusCode)',
      429 => '触发频率或额度限制 (429)',
      _ => '服务返回 HTTP $statusCode',
    },
    invalidJsonMessage: '响应格式不是有效的 JSON 对象',
    timeoutMessage: 'Embedding 请求超时，请检查网络或端点',
    failurePrefix: 'Embedding 请求失败',
    exceptionBuilder: (message, {statusCode}) =>
        SemanticSearchException(message, statusCode: statusCode),
  );

  void close() {
    if (_ownsClient) _client.close();
  }
}
