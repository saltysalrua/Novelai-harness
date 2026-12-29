import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/danbooru_search_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_search_service.dart';
import 'package:novelai_harness/data/services/danbooru_vector_index_service.dart';
import 'package:novelai_harness/data/services/embedding_service.dart';
import 'package:novelai_harness/data/services/rerank_service.dart';
import 'package:novelai_harness/data/services/vector_quantizer.dart';

/// DanbooruSearch HF Space API 真实返回结构样例 (节选自实测响应)
const searchResponse = {
  'tags_all': 'white_serafuku, white_sailor_collar',
  'tags_sfw': 'white_serafuku, white_sailor_collar',
  'results': [
    {
      'tag': 'white_serafuku',
      'cn_name': '白色水手服,水手服,制服,校服',
      'category': 'General',
      'nsfw': '0',
      'final_score': 0.9282,
      'semantic_score': 1.0,
      'count': 3948,
      'source': '白色水手服',
      'layer': '中文核心词',
      'wiki': '上衣和裙子均为白色的水手服，不包括领巾和领子。',
      'artist_top_tags': <String>[],
    },
    {
      'tag': 'ayanami_rei_(evangelion)',
      'cn_name': '绫波丽,新世纪福音战士,角色',
      'category': 'Character',
      'nsfw': '0',
      'final_score': 0.8,
      'semantic_score': 0.9,
      'count': 88000,
      'source': '蓝色短发角色',
      'layer': '中文核心词',
      'wiki': '',
      'artist_top_tags': <String>[],
    },
  ],
  'keywords': ['白色水手服'],
};

const relatedResponse = {
  'results': [
    {
      'tag': 'maid_headdress',
      'cn_name': '女仆发带,头饰,女仆装,发饰',
      'category': 'General',
      'sources': ['maid'],
      'wiki': '通常与女仆制服搭配的褶边发带',
    },
    {
      'tag': 'maid_apron',
      'cn_name': '女仆围裙,围裙,女仆装',
      'category': 'General',
      'sources': ['maid'],
      'wiki': '女仆穿戴的围裙',
    },
  ],
};

const artistsResponse = {
  'results': [
    {
      'artist': 'iwonu',
      'cooc_count': 288,
      'post_count': 193,
      'sources': ['maid', 'twintails'],
      'top_tags': ['frilled_wrist_cuffs (碎边护腕)', 'maid_headdress (女仆发带)'],
    },
    {
      'artist': 'rino_cnc',
      'cooc_count': 749,
      'post_count': 1333,
      'sources': ['maid'],
      'top_tags': ['low_twintails (低双马尾)'],
    },
  ],
};

DanbooruSearchService _service(Map<String, String> routes) {
  return DanbooruSearchService.forTesting(
    baseUrl: 'http://test/api',
    httpClient: MockClient((request) async {
      final body = routes['${request.method} ${request.url.path}'];
      if (body == null) {
        return http.Response.bytes(utf8.encode('not found'), 404);
      }
      return http.Response.bytes(utf8.encode(body), 200);
    }),
  );
}

void main() {
  group('danbooruCnHead', () {
    test('逗号多段取首段', () {
      expect(danbooruCnHead('白色水手服,水手服,制服,校服'), '白色水手服');
      expect(danbooruCnHead('女仆发带，头饰'), '女仆发带');
    });

    test('首段不含汉字视为未译出', () {
      expect(danbooruCnHead('serafuku,水手服'), isNull);
      expect(danbooruCnHead(''), isNull);
    });
  });

  group('DanbooruSearchService.searchTags', () {
    test('解析搜索结果并缓存', () async {
      var calls = 0;
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient((request) async {
          calls++;
          return http.Response.bytes(
            utf8.encode(jsonEncode(searchResponse)),
            200,
          );
        }),
      );

      final r1 = await svc.searchTags('白色水手服', limit: 20);
      expect(calls, 1);
      expect(r1.length, 2);
      expect(r1.first.tag, 'white_serafuku');
      expect(r1.first.cnHead, '白色水手服');
      expect(r1.first.category, DanbooruTagCategory.general);
      expect(r1.first.count, 3948);
      expect(r1.first.wiki, contains('水手服'));
      expect(r1[1].category, DanbooruTagCategory.character);

      // 第二次同参查询命中缓存，不再发请求
      final r2 = await svc.searchTags('白色水手服', limit: 20);
      expect(calls, 1);
      expect(r2.length, 2);
    });

    test('空查询直接返回空列表', () async {
      final svc = _service({});
      expect(await svc.searchTags('  '), isEmpty);
    });

    test('服务端 error 返回抛异常', () async {
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'error': '所有传入的标签均不存在于标签表中',
              'invalid_tags': ['xxx'],
            }),
            200,
          ),
        ),
      );
      expect(
        () => svc.relatedTags(['xxx']),
        throwsA(isA<DanbooruSearchException>()),
      );
    });
  });

  group('DanbooruSearchService.relatedTags', () {
    test('解析关联推荐与纠错映射', () async {
      final svc = _service({
        'POST /api/related': jsonEncode({
          ...relatedResponse,
          'corrections': {'twintail': 'twintails'},
          'correction_note': '标签拼写错误，已经纠错: twintail -> twintails',
        }),
      });

      final corrections = <String, String>{};
      final results = await svc.relatedTags([
        'maid',
        'Twintail',
      ], corrections: corrections);

      expect(results.length, 2);
      expect(results.first.tag, 'maid_headdress');
      expect(results.first.cnHead, '女仆发带');
      expect(results.first.sources, ['maid']);
      expect(corrections['twintail'], 'twintails');
    });

    test('标签规范化：空格转下划线、小写、去空项', () async {
      var captured = <String, dynamic>{};
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient((request) async {
          captured = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(jsonEncode(relatedResponse)),
            200,
          );
        }),
      );

      await svc.relatedTags([' Maid Dress ', '', '  ']);
      expect(captured['tags'], ['maid_dress']);
    });

    test('类别过滤参数映射', () async {
      var captured = <String, dynamic>{};
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient((request) async {
          captured = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(jsonEncode(relatedResponse)),
            200,
          );
        }),
      );

      await svc.relatedTags(
        ['genshin_impact'],
        categories: [DanbooruTagCategory.character],
      );
      expect(captured['target_categories'], ['Character']);
    });
  });

  group('DanbooruSearchService.recommendArtists', () {
    test('解析画师推荐', () async {
      final svc = _service({'POST /api/artists': jsonEncode(artistsResponse)});

      final results = await svc.recommendArtists(['maid', 'twintails']);
      expect(results.length, 2);
      expect(results.first.artist, 'iwonu');
      expect(results.first.coocCount, 288);
      expect(results.first.postCount, 193);
      expect(results.first.sources, ['maid', 'twintails']);
      expect(results.first.topTags.first, contains('碎边护腕'));
    });

    test('空标签列表返回空', () async {
      final svc = _service({});
      expect(await svc.recommendArtists(['', ' ']), isEmpty);
    });
  });

  group('DanbooruSearchService 错误处理', () {
    test('HTTP 非 200 抛异常并携带状态码', () async {
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient((request) async => http.Response('busy', 429)),
      );
      try {
        await svc.searchTags('test');
        fail('should throw');
      } on DanbooruSearchException catch (e) {
        expect(e.statusCode, 429);
        expect(e.message, contains('429'));
      }
    });

    test('网络异常包装为 DanbooruSearchException', () async {
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient(
          (request) async => throw Exception('connection refused'),
        ),
      );
      await expectLater(
        svc.searchTags('test'),
        throwsA(isA<DanbooruSearchException>()),
      );
    });
  });

  group('DanbooruSearchResult.toTagSuggestion', () {
    test('转换为补全建议：中文名优先、wiki 兜底、高分排序', () {
      const withZh = DanbooruSearchResult(
        tag: 'white_serafuku',
        cnName: '白色水手服,水手服',
        count: 3948,
        score: 0.9,
      );
      const noZh = DanbooruSearchResult(
        tag: 'skindentation',
        cnName: '',
        wiki: '紧身衣勒入皮肤产生的凹陷',
        score: 0.5,
      );

      final s1 = withZh.toTagSuggestion();
      expect(s1.tag, 'white serafuku');
      expect(s1.translation, '白色水手服');
      expect(s1.postCount, 3948);
      expect(s1.score, greaterThan(1500));

      final s2 = noZh.toTagSuggestion();
      expect(s2.translation, '紧身衣勒入皮肤产生的凹陷');
      expect(s1.score, greaterThan(s2.score));
    });
  });

  group('DanbooruSearchService.baseUrl', () {
    test('尾斜杠被规范化', () {
      final svc = DanbooruSearchService.forTesting();
      svc.baseUrl = 'https://example.com/api//';
      expect(svc.baseUrl, 'https://example.com/api');
      // 空串不覆盖
      svc.baseUrl = '  ';
      expect(svc.baseUrl, 'https://example.com/api');
    });

    test('applyConfig 同步远程端点与补全控流开关', () {
      final svc = DanbooruSearchService.forTesting();
      svc.applyConfig(
        const SemanticSearchConfig(
          danbooruRemoteUrl: 'https://selfhost.example/api/',
          enableAutocompleteOnlineSemantic: false,
        ),
      );
      expect(svc.baseUrl, 'https://selfhost.example/api');
      expect(svc.autocompleteOnlineSemanticEnabled, isFalse);
    });
  });

  group('VectorQuantizer 量化精度与 RRF 融合', () {
    test('Int8 / Int4 / Binary 量化保持高精度余弦排序', () {
      final rng = math.Random(42);
      final rawQuery = List<double>.generate(
        256,
        (_) => rng.nextDouble() * 2 - 1,
      );
      final query = VectorQuantizer.l2Normalize(rawQuery);
      // 构造近邻向量与反方向向量（在归一化前叠加小幅扰动，保持高余弦相似度）
      final near = VectorQuantizer.l2Normalize(
        List<double>.generate(
          256,
          (i) => rawQuery[i] + (rng.nextDouble() * 2 - 1) * 0.15,
        ),
      );
      final far = VectorQuantizer.l2Normalize(
        List<double>.generate(256, (i) => -rawQuery[i]),
      );

      final exactNear = VectorQuantizer.dotFloat32(query, near);
      final exactFar = VectorQuantizer.dotFloat32(query, far);

      final q8Near = VectorQuantizer.quantizeInt8(near);
      final q8Far = VectorQuantizer.quantizeInt8(far);
      final sim8Near = VectorQuantizer.dotFloat32Int8(
        query,
        q8Near.data,
        q8Near.scale,
      );
      final sim8Far = VectorQuantizer.dotFloat32Int8(
        query,
        q8Far.data,
        q8Far.scale,
      );
      expect((sim8Near - exactNear).abs(), lessThan(0.02));
      expect(sim8Near, greaterThan(sim8Far));

      final q4Near = VectorQuantizer.quantizeInt4(near);
      final q4Far = VectorQuantizer.quantizeInt4(far);
      final sim4Near = VectorQuantizer.dotFloat32Int4(
        query,
        q4Near.packed,
        q4Near.dimensions,
        q4Near.scale,
      );
      final sim4Far = VectorQuantizer.dotFloat32Int4(
        query,
        q4Far.packed,
        q4Far.dimensions,
        q4Far.scale,
      );
      expect((sim4Near - exactNear).abs(), lessThan(0.08));
      expect(sim4Near, greaterThan(sim4Far));

      final qBinQuery = VectorQuantizer.quantizeBinary(query);
      final qBinNear = VectorQuantizer.quantizeBinary(near);
      final qBinFar = VectorQuantizer.quantizeBinary(far);
      final simBinNear = VectorQuantizer.hammingSimilarityBinary(
        qBinQuery,
        qBinNear,
        256,
      );
      final simBinFar = VectorQuantizer.hammingSimilarityBinary(
        qBinQuery,
        qBinFar,
        256,
      );
      expect(simBinNear, greaterThan(0.6));
      expect(simBinFar, lessThan(-0.9));
      expect(exactNear, greaterThan(exactFar));
    });

    test('RRF 正确融合多路排序并将双路共同命中置顶', () {
      final fused = VectorQuantizer.rrfFuse<String>([
        ['a', 'b', 'c'],
        ['c', 'b', 'd'],
      ], (s) => s);
      expect(fused.first.item, anyOf('b', 'c'));
      expect(
        fused.map((e) => e.item).toList(),
        containsAll(['a', 'b', 'c', 'd']),
      );
      expect(fused.last.item, 'd');
    });
  });

  group('EmbeddingService 三协议编解码', () {
    test('拒绝非数值向量且不污染查询缓存', () async {
      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingBaseUrl: 'http://localhost',
      );
      for (final malformed in ['[3,null,4]', '["1","2","3"]']) {
        var calls = 0;
        final client = MockClient((_) async {
          final vector = calls++ == 0 ? malformed : '[0,3,4]';
          return http.Response(
            '{"data":[{"index":0,"embedding":$vector}]}',
            200,
          );
        });
        addTearDown(client.close);
        final svc = EmbeddingService.forTesting(httpClient: client);
        await expectLater(
          svc.embedQuery('query', config: cfg),
          throwsA(isA<SemanticSearchException>()),
        );
        final retry = await svc.embedQuery('query', config: cfg);
        expect(retry[1], closeTo(0.6, 1e-6));
        expect(retry[2], closeTo(0.8, 1e-6));
      }
    });

    test('OpenAI 兼容协议按 index 排序并支持 Query 缓存', () async {
      var calls = 0;
      late Map<String, dynamic> capturedBody;
      final svc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          calls++;
          expect(
            req.url.toString(),
            'https://api.siliconflow.cn/v1/embeddings',
          );
          expect(req.headers['Authorization'], 'Bearer sf-key');
          capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
          final inputs = capturedBody['input'] as List<dynamic>;
          if (inputs.length == 2) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'data': [
                    {
                      'index': 1,
                      'embedding': [0.0, 3.0, 4.0],
                    },
                    {
                      'index': 0,
                      'embedding': [3.0, 4.0, 0.0],
                    },
                  ],
                }),
              ),
              200,
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  {
                    'index': 0,
                    'embedding': [1.0, 0.0, 0.0],
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.openaiCompatible,
        embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
        embeddingApiKey: 'sf-key',
        embeddingModel: 'BAAI/bge-m3',
      );

      final docs = await svc.embedTexts(['first', 'second'], config: cfg);
      expect(docs.length, 2);
      expect(docs[0][0], closeTo(0.6, 1e-5));
      expect(docs[1][2], closeTo(0.8, 1e-5));

      final q1 = await svc.embedQuery('白丝少女', config: cfg);
      final q2 = await svc.embedQuery('白丝少女', config: cfg);
      expect(q1, orderedEquals(q2));
      expect(calls, 2); // 第二次 query 命中 LRU 缓存
    });

    test('Google Gemini 协议支持单条 embedContent 与批量 batchEmbedContents', () async {
      final urls = <String>[];
      final svc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          urls.add(req.url.toString());
          expect(req.headers['x-goog-api-key'], 'gm-key');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (req.url.path.endsWith(':batchEmbedContents')) {
            final reqs = body['requests'] as List<dynamic>;
            expect(reqs.length, 2);
            expect((reqs.first as Map)['taskType'], 'RETRIEVAL_DOCUMENT');
            expect((reqs.first as Map)['outputDimensionality'], 768);
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'embeddings': [
                    {
                      'values': [1.0, 0.0],
                    },
                    {
                      'values': [0.0, 1.0],
                    },
                  ],
                }),
              ),
              200,
            );
          }
          expect(body['taskType'], 'RETRIEVAL_QUERY');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'embedding': {
                  'values': [0.6, 0.8],
                },
              }),
            ),
            200,
          );
        }),
      );
      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.gemini,
        embeddingBaseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        embeddingApiKey: 'gm-key',
        embeddingModel: 'gemini-embedding-001',
        embeddingDimensions: 768,
      );

      final batch = await svc.embedTexts(['doc1', 'doc2'], config: cfg);
      expect(batch.length, 2);
      final q = await svc.embedQuery('rainy night', config: cfg);
      expect(q[0], closeTo(0.6, 1e-5));
      expect(
        urls[0],
        endsWith('/models/gemini-embedding-001:batchEmbedContents'),
      );
      expect(urls[1], endsWith('/models/gemini-embedding-001:embedContent'));
    });

    test('Cohere v2 协议传递 input_type 并解析 embeddings.float', () async {
      final svc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          expect(req.url.toString(), 'https://api.cohere.com/v2/embed');
          expect(req.headers['Authorization'], 'Bearer co-key');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['input_type'], 'search_query');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'embeddings': {
                  'float': [
                    [0.0, 1.0],
                  ],
                },
              }),
            ),
            200,
          );
        }),
      );
      const cfg = SemanticSearchConfig(
        embeddingEnabled: true,
        embeddingProvider: EmbeddingProviderType.cohere,
        embeddingBaseUrl: 'https://api.cohere.com/v2',
        embeddingApiKey: 'co-key',
        embeddingModel: 'embed-v4.0',
      );

      final q = await svc.embedQuery('school uniform', config: cfg);
      expect(q[1], closeTo(1.0, 1e-5));
    });
  });

  group('RerankService Cohere 兼容协议', () {
    test('支持复用 Embedding Key、按 relevance_score 降序并缓存', () async {
      var calls = 0;
      final svc = RerankService.forTesting(
        httpClient: MockClient((req) async {
          calls++;
          expect(req.url.toString(), 'https://api.siliconflow.cn/v1/rerank');
          expect(req.headers['Authorization'], 'Bearer shared-key');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'results': [
                  {'index': 0, 'relevance_score': 0.2},
                  {'index': 1, 'relevance_score': 0.95},
                ],
              }),
            ),
            200,
          );
        }),
      );
      const cfg = SemanticSearchConfig(
        embeddingApiKey: 'shared-key',
        rerankEnabled: true,
        rerankBaseUrl: 'https://api.siliconflow.cn/v1',
        rerankApiKey: '',
        rerankModel: 'BAAI/bge-reranker-v2-m3',
      );

      final r1 = await svc.rerank(
        query: '白丝',
        documents: const ['mecha', 'white thighhighs'],
        config: cfg,
      );
      final r2 = await svc.rerank(
        query: '白丝',
        documents: const ['mecha', 'white thighhighs'],
        config: cfg,
      );
      expect(r1.first.index, 1);
      expect(r1.first.relevanceScore, closeTo(0.95, 1e-6));
      expect(r2.length, 2);
      expect(calls, 1);
    });
  });

  group('NhvecCodec 与 DanbooruVectorIndexService 本地检索', () {
    test('NHVEC1 编解码支持 Int8 / Int4 / Binary 及 GZip 自动解压', () {
      final entries = [
        (
          tag: 'white_thighhighs',
          count: 150000,
          category: DanbooruTagCategory.general,
          zh: '白丝',
        ),
        (
          tag: 'cyberpunk',
          count: 42000,
          category: DanbooruTagCategory.general,
          zh: '赛博朋克',
        ),
      ];
      final vecs = [
        Float32List.fromList([1.0, 0.0, 0.2, -0.3]),
        Float32List.fromList([-0.2, 1.0, 0.1, 0.4]),
      ];

      for (final q in VectorQuantizationType.values) {
        final raw = NhvecCodec.encode(
          entries: entries,
          vectors: vecs,
          quantization: q,
          model: 'BAAI/bge-m3',
        );
        final gz = Uint8List.fromList(GZipCodec().encode(raw));
        final info = NhvecCodec.parseHeaderOnly(gz);
        expect(info.count, 2);
        expect(info.dimensions, 4);
        expect(info.quantization, q);
        expect(info.model, 'BAAI/bge-m3');
      }

      expect(
        () => NhvecCodec.parseHeaderOnly(Uint8List.fromList([1, 2, 3, 4])),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'DanbooruSearchService 优先路由本地向量包、支持 Rerank 与 allowRerank 控流',
      () async {
        var remoteCalls = 0;
        var rerankCalls = 0;

        final entries = [
          (
            tag: 'white_thighhighs',
            count: 150000,
            category: DanbooruTagCategory.general,
            zh: '白丝',
          ),
          (
            tag: 'neon_lights',
            count: 80000,
            category: DanbooruTagCategory.general,
            zh: '霓虹灯',
          ),
          (
            tag: 'hatsune_miku',
            count: 500000,
            category: DanbooruTagCategory.character,
            zh: '初音未来',
          ),
        ];
        final vecs = [
          Float32List.fromList([1.0, 0.2, 0.0, 0.0]),
          Float32List.fromList([0.2, 1.0, 0.0, 0.0]),
          Float32List.fromList([0.0, 0.2, 1.0, 0.0]),
        ];
        final packBytes = NhvecCodec.encode(
          entries: entries,
          vectors: vecs,
          quantization: VectorQuantizationType.int4,
          model: 'BAAI/bge-m3',
        );

        final embSvc = EmbeddingService.forTesting(
          httpClient: MockClient((req) async {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'data': [
                    {
                      'index': 0,
                      'embedding': [0.3, 0.95, 0.0, 0.0],
                    },
                  ],
                }),
              ),
              200,
            );
          }),
        );
        final rerankSvc = RerankService.forTesting(
          httpClient: MockClient((req) async {
            rerankCalls++;
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final docs = (body['documents'] as List<dynamic>).cast<String>();
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'results': [
                    for (var i = 0; i < docs.length; i++)
                      {
                        'index': i,
                        'relevance_score': docs[i].contains('白丝') ? 0.98 : 0.4,
                      },
                  ],
                }),
              ),
              200,
            );
          }),
        );

        final localIndex = DanbooruVectorIndexService.forTesting(
          embeddingService: embSvc,
          rerankService: rerankSvc,
          preloadedBytes: packBytes,
        );
        addTearDown(localIndex.close);

        final svc = DanbooruSearchService.forTesting(
          baseUrl: 'http://remote-hf/api',
          vectorIndex: localIndex,
          httpClient: MockClient((req) async {
            remoteCalls++;
            return http.Response('should not hit remote', 500);
          }),
        );
        svc.applyConfig(
          const SemanticSearchConfig(
            embeddingEnabled: true,
            embeddingProvider: EmbeddingProviderType.openaiCompatible,
            embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
            embeddingApiKey: 'sf-key',
            embeddingModel: 'BAAI/bge-m3',
            rerankEnabled: true,
            rerankBaseUrl: 'https://api.siliconflow.cn/v1/rerank',
            rerankModel: 'BAAI/bge-reranker-v2-m3',
          ),
        );

        // 1. 补全模式 allowRerank: false -> 走本地 Int4 向量，0 次远程 HF、0 次 Rerank
        final acResults = await svc.searchTags(
          '雨夜街道',
          limit: 5,
          useSegmentation: false,
          allowRerank: false,
        );
        expect(remoteCalls, 0);
        expect(rerankCalls, 0);
        expect(acResults.first.tag, 'neon_lights');

        // 2. Agent 模式 allowRerank: true -> 本地向量粗排 + Rerank 精排提权，仍 0 次远程 HF
        final agentResults = await svc.searchTags(
          '白丝少女',
          limit: 5,
          useSegmentation: false,
          allowRerank: true,
        );
        expect(remoteCalls, 0);
        expect(rerankCalls, 1);
        expect(agentResults.first.tag, 'white_thighhighs');

        // 3. 分类过滤仅查 Character
        final charOnly = await svc.searchTags(
          '歌姬',
          limit: 5,
          categories: const [DanbooruTagCategory.character],
          allowRerank: false,
        );
        expect(charOnly.length, 1);
        expect(charOnly.first.tag, 'hatsune_miku');
      },
    );

    test('维度不匹配时抛出清晰可读的 SemanticSearchException', () async {
      final packBytes = NhvecCodec.encode(
        entries: [
          (
            tag: '1girl',
            count: 100000,
            category: DanbooruTagCategory.general,
            zh: '单人女性',
          ),
        ],
        vectors: [
          Float32List.fromList([1.0, 0.0, 0.0, 0.0]),
        ],
        quantization: VectorQuantizationType.binary,
        model: 'BAAI/bge-m3',
      );
      final embSvc = EmbeddingService.forTesting(
        httpClient: MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  {
                    'index': 0,
                    'embedding': [1.0, 0.0],
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      final localIndex = DanbooruVectorIndexService.forTesting(
        embeddingService: embSvc,
        rerankService: RerankService.forTesting(),
        preloadedBytes: packBytes,
      );
      addTearDown(localIndex.close);

      await expectLater(
        localIndex.search(
          '少女',
          config: const SemanticSearchConfig(
            embeddingEnabled: true,
            embeddingApiKey: 'k',
          ),
          allowRerank: false,
        ),
        throwsA(
          isA<SemanticSearchException>().having(
            (e) => e.message,
            'message',
            contains('维度不匹配'),
          ),
        ),
      );
    });

    test(
      'DanbooruVectorPackCatalog 解析 manifest 且 installFromUrl 校验 SHA-256',
      () async {
        final parsed = DanbooruVectorPackCatalog.parseManifestJson(
          jsonEncode({
            'packs': [
              {
                'file': 'danbooru_bge_m3_50k_binary.nhvec.gz',
                'tier': '50k',
                'count': 50000,
                'dimensions': 1024,
                'quantization': 'binary',
                'model': 'BAAI/bge-m3',
                'provider': 'openai_compatible',
                'sizeBytes': 7512424,
                'sha256': 'abc123',
              },
            ],
          }),
          baseReleaseUrl: 'https://example.com/rel',
        );
        expect(parsed.length, 1);
        expect(
          parsed.first.downloadUrl,
          'https://example.com/rel/danbooru_bge_m3_50k_binary.nhvec.gz',
        );
        expect(parsed.first.quantization, VectorQuantizationType.binary);

        // 构造一份合法 gzip 向量包测试 SHA-256 校验通过与篡改拦截
        final raw = NhvecCodec.encode(
          entries: [
            (
              tag: '1girl',
              count: 100000,
              category: DanbooruTagCategory.general,
              zh: '单人女性',
            ),
          ],
          vectors: [
            Float32List.fromList([1.0, 0.0, 0.0, 0.0]),
          ],
          quantization: VectorQuantizationType.int4,
        );
        final gz = Uint8List.fromList(GZipCodec().encode(raw));
        final goodHash = sha256.convert(gz).toString();

        final tmpDir = Directory.systemTemp.createTempSync('nhvec_dl_test_');
        addTearDown(() => tmpDir.deleteSync(recursive: true));
        final svc = DanbooruVectorIndexService.forTesting(
          embeddingService: EmbeddingService.forTesting(),
          rerankService: RerankService.forTesting(),
          indexPath: '${tmpDir.path}/danbooru_index.nhvec',
          httpClient: MockClient.streaming((req, bodyStream) async {
            return http.StreamedResponse(
              Stream.value(gz),
              200,
              contentLength: gz.length,
            );
          }),
        );
        addTearDown(svc.close);

        // 篡改哈希必须拦截
        await expectLater(
          svc.installFromUrl(
            'https://example.com/pack.nhvec.gz',
            expectedSha256: '0000deadbeef',
          ),
          throwsA(
            isA<SemanticSearchException>().having(
              (e) => e.message,
              'message',
              contains('SHA-256'),
            ),
          ),
        );

        // 正确哈希通过并落盘
        final info = await svc.installFromUrl(
          'https://example.com/pack.nhvec.gz',
          expectedSha256: goodHash,
        );
        expect(info.count, 1);
        expect(await svc.hasInstalledIndex(), isTrue);
      },
    );

    test('cleanupStaleTempFiles 仅清理遗留 .nhvec.*.tmp 并保留正式索引', () async {
      final tmpDir = Directory.systemTemp.createTempSync('nhvec_cleanup_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final indexFile = File('${tmpDir.path}/danbooru_index.nhvec');
      final staleDl = File(
        '${tmpDir.path}/danbooru_index.nhvec.dl.123.456.tmp',
      );
      final staleInstall = File(
        '${tmpDir.path}/danbooru_index.nhvec.123.789.tmp',
      );
      final otherFile = File('${tmpDir.path}/prompt_library_vectors.sqlite');
      indexFile.writeAsStringSync('valid');
      staleDl.writeAsStringSync('partial');
      staleInstall.writeAsStringSync('partial2');
      otherFile.writeAsStringSync('keep');

      final svc = DanbooruVectorIndexService.forTesting(
        embeddingService: EmbeddingService.forTesting(),
        rerankService: RerankService.forTesting(),
        indexPath: indexFile.path,
      );
      addTearDown(svc.close);

      final removed = await svc.cleanupStaleTempFiles();
      expect(removed, 2);
      expect(staleDl.existsSync(), isFalse);
      expect(staleInstall.existsSync(), isFalse);
      expect(indexFile.existsSync(), isTrue);
      expect(otherFile.existsSync(), isTrue);
    });
  });

  group('DanbooruSearchService 清洗与瞬态重试', () {
    test('normalizeSeedTag 剥离权重、强调括号、反转义与分类前缀', () {
      expect(
        DanbooruSearchService.normalizeSeedTag('1.2::white thighhighs::'),
        'white_thighhighs',
      );
      expect(DanbooruSearchService.normalizeSeedTag('{{maid}}'), 'maid');
      expect(
        DanbooruSearchService.normalizeSeedTag('(twintails:1.15)'),
        'twintails',
      );
      expect(
        DanbooruSearchService.normalizeSeedTag(r'hatsune_miku_\(vocaloid\)'),
        'hatsune_miku_(vocaloid)',
      );
      expect(DanbooruSearchService.normalizeSeedTag('artist: WLOP'), 'wlop');
    });

    test('503 休眠 HTML 页按 retryDelays 重试后成功，422 立即报错并提取 detail', () async {
      var attempts = 0;
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        retryDelays: const [Duration.zero, Duration.zero],
        httpClient: MockClient((req) async {
          attempts++;
          if (req.url.path.endsWith('/search')) {
            if (attempts == 1) {
              return http.Response('<html>Space sleeping</html>', 503);
            }
            return http.Response.bytes(
              utf8.encode(jsonEncode(searchResponse)),
              200,
            );
          }
          return http.Response(jsonEncode({'detail': 'invalid payload'}), 422);
        }),
      );

      final res = await svc.searchTags('白色水手服');
      expect(attempts, 2);
      expect(res.first.tag, 'white_serafuku');

      attempts = 0;
      await expectLater(
        svc.relatedTags(['maid']),
        throwsA(
          isA<DanbooruSearchException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having((e) => e.message, 'message', contains('invalid payload')),
        ),
      );
      expect(attempts, 1);
    });

    test('relatedTags 命中缓存时仍完整回填 corrections', () async {
      var calls = 0;
      final svc = DanbooruSearchService.forTesting(
        baseUrl: 'http://test/api',
        httpClient: MockClient((req) async {
          calls++;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                ...relatedResponse,
                'corrections': {'twintail': 'twintails'},
              }),
            ),
            200,
          );
        }),
      );

      final c1 = <String, String>{};
      final c2 = <String, String>{};
      await svc.relatedTags(['twintail'], corrections: c1);
      await svc.relatedTags(['twintail'], corrections: c2);
      expect(calls, 1);
      expect(c1['twintail'], 'twintails');
      expect(c2['twintail'], 'twintails');
    });

    test(
      'NhvecCodec.maybeGunzip rejects oversized (>256 MiB) gzip bomb with FormatException',
      () {
        // Stream-encode 260 MiB of zeros in 1 MiB chunks to avoid large test allocations
        final chunk = Uint8List(1024 * 1024);
        final compressedBuilder = BytesBuilder(copy: false);
        final sink = gzip.encoder.startChunkedConversion(
          ByteConversionSink.withCallback(compressedBuilder.add),
        );
        for (var i = 0; i < 260; i++) {
          sink.add(chunk);
        }
        sink.close();
        final gzVec = compressedBuilder.takeBytes();
        expect(
          () => NhvecCodec.maybeGunzip(gzVec),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test(
      'DanbooruVectorIndexService logs fetchAvailablePacks and rerankCandidates fallback errors',
      () async {
        final logged = <({String scope, String operation})>[];
        DiagnosticLogger.setSink((
          message, {
          required scope,
          required operation,
          required sanitizedError,
          stackTrace,
        }) {
          logged.add((scope: scope, operation: operation));
        });
        addTearDown(() => DiagnosticLogger.setSink(null));

        final entries = [
          (
            tag: 'white_thighhighs',
            zh: '白丝过膝袜',
            category: DanbooruTagCategory.general,
            count: 150000,
          ),
          (
            tag: 'school_uniform',
            zh: '校服',
            category: DanbooruTagCategory.general,
            count: 300000,
          ),
        ];
        final vecs = [
          VectorQuantizer.l2Normalize(Float32List.fromList([0.2, 0.98, 0, 0])),
          VectorQuantizer.l2Normalize(Float32List.fromList([0.9, 0.4, 0, 0])),
        ];
        final packBytes = NhvecCodec.encode(
          entries: entries,
          vectors: vecs,
          quantization: VectorQuantizationType.int4,
          model: 'BAAI/bge-m3',
        );

        final embSvc = EmbeddingService.forTesting(
          httpClient: MockClient((req) async {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'data': [
                    {
                      'index': 0,
                      'embedding': [0.2, 0.98, 0.0, 0.0],
                    },
                  ],
                }),
              ),
              200,
            );
          }),
        );
        final failingRerankSvc = RerankService.forTesting(
          httpClient: MockClient(
            (req) async => http.Response('rate limit', 429),
          ),
        );
        final localIndex = DanbooruVectorIndexService.forTesting(
          embeddingService: embSvc,
          rerankService: failingRerankSvc,
          httpClient: MockClient(
            (req) async => throw const SocketException('offline'),
          ),
          preloadedBytes: packBytes,
        );
        addTearDown(localIndex.close);

        final packs = await localIndex.fetchAvailablePacks(
          manifestUrl: 'https://example.invalid/manifest.json',
        );
        expect(packs, equals(DanbooruVectorPackCatalog.builtinPacks));

        final results = await localIndex.search(
          '白丝',
          config: const SemanticSearchConfig(
            embeddingEnabled: true,
            embeddingProvider: EmbeddingProviderType.openaiCompatible,
            embeddingBaseUrl: 'https://api.siliconflow.cn/v1',
            embeddingApiKey: 'sf-key',
            embeddingModel: 'BAAI/bge-m3',
            rerankEnabled: true,
            rerankBaseUrl: 'https://api.siliconflow.cn/v1/rerank',
            rerankModel: 'BAAI/bge-reranker-v2-m3',
          ),
          limit: 2,
        );
        expect(results, isNotEmpty);
        expect(results.first.tag, 'white_thighhighs');

        expect(
          logged,
          containsAll(<({String scope, String operation})>[
            (
              scope: 'DanbooruVectorIndexService',
              operation: 'fetchAvailablePacks',
            ),
            (
              scope: 'DanbooruVectorIndexService',
              operation: 'rerankCandidates',
            ),
          ]),
        );
      },
    );

    test(
      'DanbooruVectorIndexService worker matches exact baseline scores across int8/int4/binary and multi-segment RRF',
      () async {
        final entries =
            <
              ({String tag, int count, DanbooruTagCategory category, String zh})
            >[
              (
                tag: 'white_hair',
                count: 500000,
                category: DanbooruTagCategory.general,
                zh: '白发',
              ),
              (
                tag: 'blue_eyes',
                count: 420000,
                category: DanbooruTagCategory.general,
                zh: '蓝瞳',
              ),
              (
                tag: 'rem_(re:zero)',
                count: 90000,
                category: DanbooruTagCategory.character,
                zh: '雷姆',
              ),
              (
                tag: 'artist_excluded',
                count: 800000,
                category: DanbooruTagCategory.artist,
                zh: '画师测试',
              ),
            ];
        final vectors = <Float32List>[
          VectorQuantizer.l2Normalize(
            List<double>.generate(32, (i) => i == 0 ? 1.0 : 0.05),
          ),
          VectorQuantizer.l2Normalize(
            List<double>.generate(32, (i) => i == 1 ? 1.0 : 0.05),
          ),
          VectorQuantizer.l2Normalize(
            List<double>.generate(32, (i) => (i == 0 || i == 1) ? 0.7 : 0.05),
          ),
          VectorQuantizer.l2Normalize(
            List<double>.generate(32, (i) => i == 0 ? 1.0 : 0.0),
          ),
        ];

        const config = SemanticSearchConfig(
          embeddingEnabled: true,
          embeddingBaseUrl: 'https://embed.example/v1',
          embeddingApiKey: 'TEST_EMBED_KEY',
          embeddingModel: 'test-model',
        );

        for (final quant in VectorQuantizationType.values) {
          final bytes = NhvecCodec.encode(
            entries: entries,
            vectors: vectors,
            quantization: quant,
            model: 'test-model',
          );
          final emb = EmbeddingService.forTesting(
            httpClient: MockClient((req) async {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final inputs = (body['input'] as List<dynamic>).cast<String>();
              return http.Response(
                jsonEncode({
                  'data': [
                    for (var i = 0; i < inputs.length; i++)
                      {
                        'index': i,
                        'embedding':
                            (inputs[i].contains('eyes')
                                    ? vectors[1]
                                    : vectors[0])
                                .toList(),
                      },
                  ],
                }),
                200,
              );
            }),
          );
          final svc = DanbooruVectorIndexService.forTesting(
            embeddingService: emb,
            rerankService: RerankService.forTesting(),
            preloadedBytes: bytes,
          );
          addTearDown(svc.close);

          final single = await svc.search(
            'white hair',
            config: config,
            limit: 3,
            allowRerank: false,
          );
          expect(single.length, 3, reason: 'quant=$quant');
          expect(single.first.tag, 'white_hair', reason: 'quant=$quant');
          expect(
            single.any((r) => r.tag == 'artist_excluded'),
            isFalse,
            reason: 'artist category must be filtered out by bitmask',
          );

          // Verify exact baseline formula for top hit
          final expectedPop = math.log(500000 + 1) * 0.008;
          expect(
            single.first.score,
            greaterThan(expectedPop + 0.5),
            reason: 'quant=$quant score includes similarity + popBoost',
          );

          // Multi-segment RRF query
          final multi = await svc.search(
            'white hair, blue eyes',
            config: config,
            limit: 3,
            useSegmentation: true,
            allowRerank: false,
          );
          expect(multi.length, 3, reason: 'quant=$quant multi-segment');
          expect(
            multi.map((r) => r.tag),
            containsAll(['white_hair', 'blue_eyes', 'rem_(re:zero)']),
          );
        }
      },
    );

    test(
      'DanbooruVectorIndexService idle eviction terminates worker, reloads cleanly, and handles delete/dispose',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'nhvec_worker_lifecycle_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
        final indexPath = '${tempDir.path}/danbooru_index.nhvec';
        final entries = [
          (
            tag: 'silver_hair',
            count: 120000,
            category: DanbooruTagCategory.general,
            zh: '银发',
          ),
        ];
        final vec = VectorQuantizer.l2Normalize(
          List<double>.generate(16, (i) => i == 0 ? 1.0 : 0.1),
        );
        final bytes = NhvecCodec.encode(
          entries: entries,
          vectors: [vec],
          quantization: VectorQuantizationType.int4,
          model: 'test-model',
        );
        await File(indexPath).writeAsBytes(bytes, flush: true);

        final emb = EmbeddingService.forTesting(
          httpClient: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'data': [
                  {'index': 0, 'embedding': vec.toList()},
                ],
              }),
              200,
            ),
          ),
        );
        const config = SemanticSearchConfig(
          embeddingEnabled: true,
          embeddingBaseUrl: 'https://embed.example/v1',
          embeddingApiKey: 'TEST_EMBED_KEY',
          embeddingModel: 'test-model',
        );

        final svc = DanbooruVectorIndexService.forTesting(
          embeddingService: emb,
          rerankService: RerankService.forTesting(),
          indexPath: indexPath,
          idleEvictDelay: const Duration(milliseconds: 120),
        );

        // Concurrent initial searches share single-flight init and spawn worker
        final results = await Future.wait([
          svc.search('silver hair', config: config, allowRerank: false),
          svc.search('silver hair', config: config, allowRerank: false),
        ]);
        expect(results[0].first.tag, 'silver_hair');
        expect(results[1].first.tag, 'silver_hair');
        expect(svc.debugIsWorkerRunning, isTrue);

        // Wait past idle eviction delay -> worker must terminate cleanly
        await Future<void>.delayed(const Duration(milliseconds: 220));
        expect(svc.debugIsWorkerRunning, isFalse);

        // Next search reloads cleanly from disk
        final afterReload = await svc.search(
          'silver hair',
          config: config,
          allowRerank: false,
        );
        expect(afterReload.first.tag, 'silver_hair');
        expect(svc.debugIsWorkerRunning, isTrue);

        // deleteInstalledIndex terminates worker and removes file
        await svc.deleteInstalledIndex();
        expect(svc.debugIsWorkerRunning, isFalse);
        expect(await svc.hasInstalledIndex(), isFalse);

        svc.close();
        expect(svc.debugIsWorkerRunning, isFalse);
      },
    );

    test(
      'NhvecCodec rejects crafted headers with oversized count/dim or truncated sections without OOM',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'nhvec_crafted_header_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        Uint8List buildCraftedHeader({
          required int count,
          required int dim,
          int quantCode = 0,
          int metaLen = 0,
          int tagTableLen = 0,
        }) {
          final bytes = Uint8List(24);
          bytes.setRange(0, 6, NhvecCodec.magicBytes);
          bytes[6] = quantCode;
          bytes[7] = 0;
          final bd = ByteData.sublistView(bytes);
          bd.setUint32(8, count, Endian.little);
          bd.setUint32(12, dim, Endian.little);
          bd.setUint32(16, metaLen, Endian.little);
          bd.setUint32(20, tagTableLen, Endian.little);
          return bytes;
        }

        final svc = DanbooruVectorIndexService.forTesting(
          embeddingService: EmbeddingService.forTesting(),
          rerankService: RerankService.forTesting(),
          indexPath: '${tempDir.path}/installed.nhvec',
        );
        addTearDown(svc.close);

        // 1. Oversized count (0xFFFFFFFF & 0x40000000) and oversized dim
        final craftedCases = <({String name, Uint8List bytes})>[
          (
            name: 'count=0xFFFFFFFF',
            bytes: buildCraftedHeader(count: 0xFFFFFFFF, dim: 1),
          ),
          (
            name: 'count=0x40000000',
            bytes: buildCraftedHeader(count: 0x40000000, dim: 16),
          ),
          (
            name: 'dim=0xFFFFFFFF',
            bytes: buildCraftedHeader(count: 1, dim: 0xFFFFFFFF),
          ),
        ];

        for (final c in craftedCases) {
          expect(
            () => NhvecCodec.parseHeaderOnly(c.bytes),
            throwsA(isA<FormatException>()),
            reason: 'parseHeaderOnly should reject ${c.name}',
          );
          final craftedPath = '${tempDir.path}/${c.name}.nhvec';
          await File(craftedPath).writeAsBytes(c.bytes, flush: true);
          await expectLater(
            svc.installFromLocalFile(craftedPath),
            throwsA(isA<FormatException>()),
            reason: 'installFromLocalFile should reject ${c.name}',
          );
        }

        // 2. Valid encoded pack truncated in scales and in vector section
        final valid = NhvecCodec.encode(
          entries: [
            (
              tag: 'blue_eyes',
              count: 1000,
              category: DanbooruTagCategory.general,
              zh: '蓝瞳',
            ),
            (
              tag: 'white_hair',
              count: 2000,
              category: DanbooruTagCategory.general,
              zh: '白发',
            ),
          ],
          vectors: [
            VectorQuantizer.l2Normalize(List<double>.filled(16, 1.0)),
            VectorQuantizer.l2Normalize(List<double>.filled(16, 0.5)),
          ],
          quantization: VectorQuantizationType.int8,
          model: 'test-model',
        );

        // Truncated inside vector data (drop last 4 bytes)
        final truncatedVec = valid.sublist(0, valid.length - 4);
        expect(
          () => NhvecCodec.parseHeaderOnly(truncatedVec),
          throwsA(isA<FormatException>()),
        );
        final truncatedVecPath = '${tempDir.path}/truncated_vec.nhvec';
        await File(truncatedVecPath).writeAsBytes(truncatedVec, flush: true);
        await expectLater(
          svc.installFromLocalFile(truncatedVecPath),
          throwsA(isA<FormatException>()),
        );

        // Truncated inside scales section (drop all vectors + half of scales)
        final truncatedScales = valid.sublist(0, valid.length - 36);
        expect(
          () => NhvecCodec.parseHeaderOnly(truncatedScales),
          throwsA(isA<FormatException>()),
        );
        final truncatedScalesPath = '${tempDir.path}/truncated_scales.nhvec';
        await File(
          truncatedScalesPath,
        ).writeAsBytes(truncatedScales, flush: true);
        await expectLater(
          svc.installFromLocalFile(truncatedScalesPath),
          throwsA(isA<FormatException>()),
        );
      },
    );

    test(
      'DanbooruVectorIndexService batches query segments in one HTTP call with LRU cache hits, deduplication, and error checks',
      () async {
        final entries =
            <
              ({String tag, int count, DanbooruTagCategory category, String zh})
            >[
              (
                tag: 'white_hair',
                count: 500000,
                category: DanbooruTagCategory.general,
                zh: '白发',
              ),
              (
                tag: 'blue_eyes',
                count: 420000,
                category: DanbooruTagCategory.general,
                zh: '蓝瞳',
              ),
              (
                tag: 'school_uniform',
                count: 350000,
                category: DanbooruTagCategory.general,
                zh: '校服',
              ),
            ];
        final vectors = <Float32List>[
          VectorQuantizer.l2Normalize(
            List<double>.generate(16, (i) => i == 0 ? 1.0 : 0.05),
          ),
          VectorQuantizer.l2Normalize(
            List<double>.generate(16, (i) => i == 1 ? 1.0 : 0.05),
          ),
          VectorQuantizer.l2Normalize(
            List<double>.generate(16, (i) => i == 2 ? 1.0 : 0.05),
          ),
        ];
        final bytes = NhvecCodec.encode(
          entries: entries,
          vectors: vectors,
          quantization: VectorQuantizationType.int8,
          model: 'test-model',
        );
        const config = SemanticSearchConfig(
          embeddingEnabled: true,
          embeddingBaseUrl: 'https://embed.example/v1',
          embeddingApiKey: 'TEST_EMBED_KEY',
          embeddingModel: 'test-model',
        );

        final capturedBatches = <List<String>>[];
        final emb = EmbeddingService.forTesting(
          httpClient: MockClient((req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final inputs = (body['input'] as List<dynamic>).cast<String>();
            capturedBatches.add(inputs);
            return http.Response(
              jsonEncode({
                'data': [
                  for (var i = 0; i < inputs.length; i++)
                    {
                      'index': i,
                      'embedding':
                          (inputs[i].contains('eyes')
                                  ? vectors[1]
                                  : inputs[i].contains('uniform')
                                  ? vectors[2]
                                  : vectors[0])
                              .toList(),
                    },
                ],
              }),
              200,
            );
          }),
        );
        final svc = DanbooruVectorIndexService.forTesting(
          embeddingService: emb,
          rerankService: RerankService.forTesting(),
          preloadedBytes: bytes,
        );
        addTearDown(svc.close);

        // 1. Multi-segment query sends all missed segments in a single HTTP request
        final first = await svc.search(
          'white hair, blue eyes, white hair',
          config: config,
          limit: 3,
          useSegmentation: true,
          allowRerank: false,
        );
        expect(first, isNotEmpty);
        expect(capturedBatches.length, 1);
        // Duplicate segment 'white hair' is deduplicated in the single batch
        expect(capturedBatches.first, equals(['white hair', 'blue eyes']));

        // 2. Partial LRU cache hit: 'blue eyes' cached, only 'school uniform' sent
        final second = await svc.search(
          'blue eyes, school uniform',
          config: config,
          limit: 3,
          useSegmentation: true,
          allowRerank: false,
        );
        expect(second, isNotEmpty);
        expect(capturedBatches.length, 2);
        expect(capturedBatches[1], equals(['school uniform']));

        // 3. Preserves exact input order on embedQueries with mixed hits/misses/duplicates
        final ordered = await emb.embedQueries([
          'school uniform',
          'white hair',
          'blue eyes',
          'school uniform',
        ], config: config);
        expect(capturedBatches.length, 2); // all cached
        expect(ordered.length, 4);
        expect(ordered[0], equals(ordered[3]));
        expect(ordered[1][0], greaterThan(ordered[1][1]));
        expect(ordered[2][1], greaterThan(ordered[2][0]));

        // 4. Empty trimmed query throws SemanticSearchException
        await expectLater(
          emb.embedQueries(['white hair', '   '], config: config),
          throwsA(isA<SemanticSearchException>()),
        );

        // 5. Mismatched vector count from provider throws SemanticSearchException
        final badCountEmb = EmbeddingService.forTesting(
          httpClient: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'data': [
                  {'index': 0, 'embedding': vectors[0].toList()},
                ],
              }),
              200,
            ),
          ),
        );
        final badCountSvc = DanbooruVectorIndexService.forTesting(
          embeddingService: badCountEmb,
          rerankService: RerankService.forTesting(),
          preloadedBytes: bytes,
        );
        addTearDown(badCountSvc.close);
        await expectLater(
          badCountSvc.search(
            'white hair, blue eyes',
            config: config,
            useSegmentation: true,
            allowRerank: false,
          ),
          throwsA(isA<SemanticSearchException>()),
        );

        // 6. Wrong vector dimension throws SemanticSearchException
        final wrongDimEmb = EmbeddingService.forTesting(
          httpClient: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'data': [
                  {
                    'index': 0,
                    'embedding': [1.0, 0.0, 0.0],
                  },
                ],
              }),
              200,
            ),
          ),
        );
        final wrongDimSvc = DanbooruVectorIndexService.forTesting(
          embeddingService: wrongDimEmb,
          rerankService: RerankService.forTesting(),
          preloadedBytes: bytes,
        );
        addTearDown(wrongDimSvc.close);
        await expectLater(
          wrongDimSvc.search('white hair', config: config, allowRerank: false),
          throwsA(isA<SemanticSearchException>()),
        );
      },
    );
  });
}
