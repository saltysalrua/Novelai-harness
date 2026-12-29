import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/pipeline_tool.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/data/services/danbooru_search_service.dart';
import 'package:novelai_harness/data/tools/danbooru_search_tools.dart';

DanbooruSearchService _svc({
  Map<String, String> routes = const {},
  int status = 200,
}) {
  return DanbooruSearchService.forTesting(
    baseUrl: 'http://test/api',
    httpClient: MockClient((request) async {
      final body = routes['${request.method} ${request.url.path}'];
      return http.Response.bytes(
        utf8.encode(body ?? '{}'),
        body == null ? 500 : status,
      );
    }),
  );
}

void main() {
  group('DanbooruSearchTagsTool', () {
    test('解析语义搜词结果', () async {
      final tool = DanbooruSearchTagsTool(
        service: _svc(
          routes: {
            'POST /api/search': jsonEncode({
              'results': [
                {
                  'tag': 'white_serafuku',
                  'cn_name': '白色水手服,水手服,制服',
                  'category': 'General',
                  'count': 3948,
                  'final_score': 0.92,
                  'wiki': '上衣和裙子均为白色的水手服',
                },
              ],
            }),
          },
        ),
      );

      final r = await tool.execute('t1', {'query': '白色水手服'});
      expect(r.isError, isFalse);
      expect(r.content, contains('white_serafuku'));
      expect(r.content, contains('白色水手服'));
      expect(r.content, isNot(contains('上衣和裙子')));
      final detailed = await tool.execute('t2', {
        'query': '白色水手服',
        'include_wiki': true,
      });
      expect(detailed.content, contains('上衣和裙子'));
    });

    test('空查询返回错误', () async {
      final tool = DanbooruSearchTagsTool(service: _svc());
      final r = await tool.execute('t1', {'query': '  '});
      expect(r.isError, isTrue);
      expect(r.content, contains('不能为空'));
    });

    test('无结果时友好提示', () async {
      final tool = DanbooruSearchTagsTool(
        service: _svc(routes: {'POST /api/search': '{"results": []}'}),
      );
      final r = await tool.execute('t1', {'query': '不存在的概念xyz'});
      expect(r.isError, isFalse);
      expect(r.content, contains('未找到'));
    });

    test('服务异常映射为错误结果', () async {
      final tool = DanbooruSearchTagsTool(
        service: _svc(routes: {'POST /api/search': '{}'}, status: 500),
      );
      final r = await tool.execute('t1', {'query': 'test'});
      expect(r.isError, isTrue);
      expect(r.content, contains('语义搜词失败'));
    });
  });

  group('DanbooruRelatedTagsTool', () {
    test('解析关联推荐与纠错说明', () async {
      final tool = DanbooruRelatedTagsTool(
        service: _svc(
          routes: {
            'POST /api/related': jsonEncode({
              'results': [
                {
                  'tag': 'maid_headdress',
                  'cn_name': '女仆发带,头饰',
                  'category': 'General',
                  'sources': ['maid'],
                  'wiki': '褶边发带',
                },
              ],
              'corrections': {'twintail': 'twintails'},
            }),
          },
        ),
      );

      final r = await tool.execute('t1', {
        'tags': ['maid', 'twintail'],
      });
      expect(r.isError, isFalse);
      expect(r.content, contains('maid headdress'));
      expect(r.content, contains('女仆发带'));
      expect(r.content, contains('twintail -> twintails'));
    });

    test('空标签列表返回错误', () async {
      final tool = DanbooruRelatedTagsTool(service: _svc());
      final r = await tool.execute('t1', {'tags': <String>[]});
      expect(r.isError, isTrue);
    });

    test('类别过滤参数透传', () async {
      var captured = <String, dynamic>{};
      final tool = DanbooruRelatedTagsTool(
        service: DanbooruSearchService.forTesting(
          baseUrl: 'http://test/api',
          httpClient: MockClient((request) async {
            captured = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response.bytes(utf8.encode('{"results": []}'), 200);
          }),
        ),
      );

      final r = await tool.execute('t1', {
        'tags': ['genshin_impact'],
        'category': 'Character',
      });
      expect(r.isError, isFalse);
      expect(captured['target_categories'], ['Character']);
      expect(r.content, contains('未找到'));
    });
  });

  group('DanbooruRecommendArtistsTool', () {
    test('解析画师推荐结果', () async {
      final tool = DanbooruRecommendArtistsTool(
        service: _svc(
          routes: {
            'POST /api/artists': jsonEncode({
              'results': [
                {
                  'artist': 'iwonu',
                  'cooc_count': 288,
                  'post_count': 193,
                  'sources': ['maid', 'twintails'],
                  'top_tags': ['maid_headdress (女仆发带)'],
                },
              ],
            }),
          },
        ),
      );

      final r = await tool.execute('t1', {
        'tags': ['maid', 'twintails'],
        'limit': 5,
      });
      expect(r.isError, isFalse);
      expect(r.content, contains('iwonu'));
      expect(r.content, contains('共现: 288'));
      expect(r.content, contains('常画:'));
    });

    test('空标签列表返回错误', () async {
      final tool = DanbooruRecommendArtistsTool(service: _svc());
      final r = await tool.execute('t1', {'tags': '   '});
      expect(r.isError, isTrue);
      expect(r.content, contains('不能为空'));
    });
  });

  group('DanbooruTagsTool', () {
    test('local 离线词典查询与字符串形式 tags 兼容', () async {
      final tool = DanbooruTagsTool(
        service: _svc(
          routes: {
            'POST /api/related': jsonEncode({
              'results': [
                {
                  'tag': 'fox_tail',
                  'cn_name': '狐尾',
                  'category': 'General',
                  'sources': ['fox_ears'],
                  'wiki': '',
                },
              ],
            }),
          },
        ),
        localTagSearcher: (query, {limit = 15, category}) async {
          if (query == '狐娘') {
            return const [
              TagSuggestion(
                tag: 'fox girl',
                category: DanbooruTagCategory.general,
                postCount: 85000,
                translation: '狐娘',
              ),
              TagSuggestion(
                tag: 'fox ears',
                category: DanbooruTagCategory.general,
                postCount: 240000,
                translation: '狐耳',
              ),
            ];
          }
          return const [];
        },
      );

      final localRes = await tool.execute('l1', {
        'action': 'local',
        'query': '狐娘',
      });
      expect(localRes.isError, isFalse);
      expect(localRes.content, contains('fox girl (狐娘)'));
      expect(localRes.content, contains('fox ears (狐耳)'));

      // 逗号分隔字符串 tags 不再误报空列表
      final relRes = await tool.execute('l2', {
        'action': 'related',
        'tags': 'fox_ears, kitsune',
      });
      expect(relRes.isError, isFalse);
      expect(relRes.content, contains('fox tail'));
    });

    test('search 透传 category 到 target_categories', () async {
      var captured = <String, dynamic>{};
      final tool = DanbooruTagsTool(
        service: DanbooruSearchService.forTesting(
          baseUrl: 'http://test/api',
          httpClient: MockClient((request) async {
            captured = jsonDecode(request.body) as Map<String, dynamic>;
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'results': [
                    {
                      'tag': 'wlop',
                      'cn_name': '画师WLOP',
                      'category': 'Artist',
                      'count': 12000,
                      'final_score': 0.9,
                      'wiki': '',
                    },
                  ],
                }),
              ),
              200,
            );
          }),
        ),
      );

      final res = await tool.execute('s_cat', {
        'action': 'search',
        'query': '厚涂光影画师',
        'category': 'Artist',
      });
      expect(res.isError, isFalse);
      expect(captured['target_categories'], ['Artist']);
      expect(res.content, contains('wlop'));
    });

    test('JSON Schema 规范完整（tags 含明确数组类型，含 min_cooc / queries）', () {
      final tool = DanbooruTagsTool(service: _svc());
      final props = tool.parameters['properties'] as Map<String, dynamic>;
      final tagsSpec = props['tags'] as Map<String, dynamic>;
      expect(tagsSpec['type'], 'array');
      expect((tagsSpec['items'] as Map<String, dynamic>)['type'], 'string');
      expect(props.containsKey('min_cooc'), isTrue);
      expect(props.containsKey('queries'), isTrue);
    });

    test('弱类型参数、漏传 action、action 别名与数组内逗号串均正常容错', () async {
      var capturedRelated = <String, dynamic>{};
      final tool = DanbooruTagsTool(
        service: DanbooruSearchService.forTesting(
          baseUrl: 'http://test/api',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/related')) {
              capturedRelated =
                  jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'results': [
                      {
                        'tag': 'maid_headdress',
                        'cn_name': '女仆发带',
                        'category': 'General',
                        'sources': ['maid'],
                      },
                    ],
                  }),
                ),
                200,
              );
            }
            return http.Response('{}', 500);
          }),
        ),
        localTagSearcher: (query, {limit = 15, category}) async {
          if (query == '白丝') {
            return const [
              TagSuggestion(
                tag: 'white thighhighs',
                category: DanbooruTagCategory.general,
                postCount: 150000,
                translation: '白丝',
              ),
            ];
          }
          if (query == '水手服') {
            return const [
              TagSuggestion(
                tag: 'serafuku',
                category: DanbooruTagCategory.general,
                postCount: 200000,
                translation: '水手服',
              ),
            ];
          }
          return const [];
        },
      );

      // 1. 漏传 action + 逗号多词 query + 字符串 limit -> 自动推断 local 并批量查词
      final batchLocal = await tool.execute('b1', {
        'query': '白丝, 水手服',
        'limit': '5',
      });
      expect(batchLocal.isError, isFalse);
      expect(batchLocal.content, contains('white thighhighs'));
      expect(batchLocal.content, contains('serafuku'));

      // 2. 漏传 action 但传了 tags（含权重/中文/数组内逗号）+ 字符串布尔 -> 自动推断 related 并预解析中文种子
      final autoRelated = await tool.execute('b2', {
        'tags': ['1.2::maid::, 白丝'],
        'include_wiki': 'false',
        'limit': '4',
        'category': ['General'],
      });
      expect(autoRelated.isError, isFalse);
      expect(capturedRelated['tags'], ['maid', 'white_thighhighs']);
      expect(autoRelated.content, contains('白丝 -> white_thighhighs'));
    });

    test('在线 search 失败时自动降级本地离线词典返回可用结果', () async {
      final tool = DanbooruTagsTool(
        service: _svc(routes: {'POST /api/search': '{}'}, status: 503),
        localTagSearcher: (query, {limit = 15, category}) async {
          if (query.contains('白丝')) {
            return const [
              TagSuggestion(
                tag: 'white thighhighs',
                category: DanbooruTagCategory.general,
                postCount: 150000,
                translation: '白丝',
              ),
            ];
          }
          return const [];
        },
      );

      final res = await tool.execute('fb1', {
        'action': 'semantic_search',
        'query': '白丝 少女',
      });
      expect(res.isError, isFalse);
      expect(res.content, contains('已自动降级为本地离线词典结果'));
      expect(res.content, contains('white thighhighs'));
    });

    test('RunPipelineTool 调用旧拆分工具名自动路由到 danbooru_tags', () async {
      final danbooruTool = DanbooruTagsTool(
        service: _svc(
          routes: {
            'POST /api/search': jsonEncode({
              'results': [
                {
                  'tag': 'silver_hair',
                  'cn_name': '银发',
                  'category': 'General',
                  'count': 100000,
                  'final_score': 0.9,
                },
              ],
            }),
          },
        ),
      );
      final registry = ToolRegistry()..register(danbooruTool);
      final pipeline = RunPipelineTool(
        registry: registry,
        isToolAllowed: (name) => name == 'danbooru_tags',
      );
      registry.register(pipeline);

      final res = await pipeline.execute('p_legacy', {
        'steps': [
          {
            'id': 's1',
            'tool': 'danbooru_search_tags',
            'args': {'query': '银发'},
          },
        ],
      });
      expect(res.isError, isFalse);
      expect(res.content, contains('silver_hair'));
    });

    test('local 兼容 tags 数组批量核验（12 词全量查询不截断）且超 24 词显式提示', () async {
      final queried = <String>[];
      final tool = DanbooruTagsTool(
        service: _svc(),
        localTagSearcher: (query, {limit = 15, category}) async {
          queried.add(query);
          return [
            TagSuggestion(
              tag: query,
              category: DanbooruTagCategory.general,
              postCount: 1000,
            ),
          ];
        },
      );
      final registry = ToolRegistry()..register(tool);
      final pipeline = RunPipelineTool(
        registry: registry,
        isToolAllowed: (name) => name == 'danbooru_tags',
      );
      registry.register(pipeline);

      const twelveTags = [
        'heart-shaped ahoge',
        'crossed bangs',
        'cross bangs',
        'hair tubes',
        'hair flaps',
        'gradient hair',
        'fur-trimmed dress',
        'christmas dress',
        'santa dress',
        'birthday cake',
        'christmas tree',
        'candlelight',
      ];
      final res = await pipeline.execute('p_batch_12', {
        'steps': [
          {
            'id': 'check_tags',
            'tool': 'danbooru_tags',
            'args': {'action': 'local', 'tags': twelveTags},
          },
        ],
      });
      expect(res.isError, isFalse);
      expect(queried, equals(twelveTags));
      expect(res.content, contains('heart-shaped ahoge'));
      expect(res.content, contains('candlelight'));

      // check/verify 别名与权重壳清洗同样走 local
      queried.clear();
      final aliasRes = await tool.execute('alias_check', {
        'action': 'check',
        'tags': ['1.2::christmas dress::', '{candlelight}'],
      });
      expect(aliasRes.isError, isFalse);
      expect(queried, equals(['christmas dress', 'candlelight']));

      // 超过 24 词上限时显式汇报截断尾部，不静默丢弃
      queried.clear();
      final twentySix = [for (var i = 1; i <= 26; i++) 'tag_$i'];
      final overRes = await tool.execute('over_24', {
        'action': 'local',
        'tags': twentySix,
      });
      expect(overRes.isError, isFalse);
      expect(queried, hasLength(24));
      expect(overRes.content, contains('tag_25'));
      expect(overRes.content, contains('tag_26'));
      expect(overRes.content, contains('未查'));
    });
  });
}
