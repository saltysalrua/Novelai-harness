import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/llm_model_fetcher.dart';
import 'package:novelai_harness/data/services/models_dev_catalog.dart';

/// models.dev 目录样例数据 (节选自真实 api.json 结构)
final Map<String, dynamic> sampleCatalog = {
  'openai': {
    'models': {
      'gpt-4o': {
        'name': 'GPT-4o',
        'reasoning': false,
        'limit': {'context': 128000, 'output': 16384},
        'cost': {'input': 2.5, 'output': 10.0, 'cache_read': 1.25},
        'modalities': {
          'input': ['text', 'image'],
          'output': ['text'],
        },
      },
      'o3': {
        'name': 'o3',
        'reasoning': true,
        'reasoning_options': [
          {
            'type': 'effort',
            'values': ['low', 'medium', 'high'],
          },
        ],
        'limit': {'context': 200000, 'output': 100000},
      },
    },
  },
  'openrouter': {
    'models': {
      'deepseek/deepseek-v3.1-terminus': {
        'name': 'DeepSeek V3.1 Terminus',
        'reasoning': true,
        'reasoning_options': [
          {'type': 'toggle'},
        ],
        'limit': {'context': 163840, 'output': 32768},
        'modalities': {
          'input': ['text'],
          'output': ['text'],
        },
      },
    },
  },
  'openai-image': {
    'models': {
      'gpt-image-1': {
        'name': 'GPT Image 1',
        'modalities': {
          'input': ['text'],
          'output': ['image'],
        },
      },
      'text-embedding-3-large': {
        'name': 'Text Embedding 3 Large',
        'modalities': {
          'input': ['text'],
          'output': ['embedding'],
        },
      },
      'gpt-4o-image-edit': {
        'name': 'GPT-4o Image Edit',
        'modalities': {
          'input': ['text', 'image'],
          'output': ['text', 'image'],
        },
      },
    },
  },
  'deepseek': {
    'models': {
      'deepseek-flash': {
        'name': 'DeepSeek V4.1 Flash',
        'reasoning': true,
        'reasoning_options': [
          {
            'type': 'effort',
            'values': ['low', 'high', 'max'],
          },
        ],
        'limit': {'context': 1000000, 'output': 393216},
        'modalities': {
          'input': ['text', 'image'],
          'output': ['text'],
        },
      },
    },
  },
};

ModelsDevCatalog buildCatalog() => ModelsDevCatalog.forTesting(
  httpClient: MockClient(
    (request) async => http.Response(jsonEncode(sampleCatalog), 200),
  ),
);

void main() {
  group('ModelsDevCatalog.buildIndex', () {
    test('解析模型能力与思考等级', () {
      final index = ModelsDevCatalog.buildIndex(sampleCatalog);

      final gpt4o = index['gpt-4o']!.first;
      expect(gpt4o.providerId, 'openai');
      expect(gpt4o.name, 'GPT-4o');
      expect(gpt4o.reasoning, isFalse);
      expect(gpt4o.input, ['text', 'image']);
      expect(gpt4o.contextWindow, 128000);
      expect(gpt4o.maxTokens, 16384);

      final o3 = index['o3']!.first;
      expect(o3.reasoning, isTrue);
      expect(o3.thinkingLevels, [
        ThinkingEffort.low,
        ThinkingEffort.medium,
        ThinkingEffort.high,
      ]);
      expect(o3.contextWindow, 200000);

      // xhigh / max / none / minimal 各自归档，不再折叠到 high
      final levels = ModelsDevCatalog.parseThinkingLevelsForTest([
        {
          'type': 'effort',
          'values': ['max', 'xhigh', 'minimal', 'none', 'high'],
        },
      ]);
      expect(levels, [
        ThinkingEffort.none,
        ThinkingEffort.low,
        ThinkingEffort.high,
        ThinkingEffort.xhigh,
        ThinkingEffort.max,
      ]);

      // 供应商前缀形式也可裸名命中
      expect(index['deepseek-v3.1-terminus'], isNotNull);

      // 纯图像输出模型也索引，并携带 imageOutput 能力 (绘图模型识别)
      final gptImage = index['gpt-image-1']!.first;
      expect(gptImage.imageOutput, isTrue);
      expect(gptImage.input, ['text']);

      // 文本+图像双输出模型带 imageOutput 能力
      final imageEdit = index['gpt-4o-image-edit']!.first;
      expect(imageEdit.imageOutput, isTrue);
      expect(imageEdit.input, ['text', 'image']);

      // gpt-4o 纯文本输出不带图像输出能力
      expect(gpt4o.imageOutput, isFalse);

      // embedding 等专用模型仍然不索引
      expect(index['text-embedding-3-large'], isNull);
    });

    test('candidateKeys 逐级放宽', () {
      expect(
        ModelsDevCatalog.candidateKeys('deepseek-r1:14b'),
        contains('deepseek-r1'),
      );
      expect(
        ModelsDevCatalog.candidateKeys('gpt-4o-2024-08-06'),
        contains('gpt-4o'),
      );
      expect(
        ModelsDevCatalog.candidateKeys('openai/gpt-4o'),
        contains('gpt-4o'),
      );
      expect(
        ModelsDevCatalog.candidateKeys('DeepSeek/deepseek-v3.1-Terminus'),
        contains('deepseek-v3.1-terminus'),
      );
    });
  });

  group('ModelsDevCatalog.lookup', () {
    test('精确与模糊匹配', () async {
      final catalog = buildCatalog();
      final gpt4o = await catalog.lookup('gpt-4o');
      expect(gpt4o?.name, 'GPT-4o');

      final dated = await catalog.lookup('gpt-4o-2024-08-06');
      expect(dated?.name, 'GPT-4o');

      final prefixed = await catalog.lookup('deepseek/deepseek-v3.1-terminus');
      expect(prefixed?.name, 'DeepSeek V3.1 Terminus');
      expect(prefixed?.reasoning, isTrue);
      expect(prefixed?.contextWindow, 163840);

      expect(await catalog.lookup('totally-unknown-model'), isNull);
    });

    test('目录加载失败时静默返回 null', () async {
      final catalog = ModelsDevCatalog.forTesting(
        httpClient: MockClient(
          (request) async => http.Response('server error', 500),
        ),
      );
      expect(await catalog.lookup('gpt-4o'), isNull);
    });
  });

  group('LlmModelFetcher.fetchRemoteModels', () {
    test('OpenRouter 原生元数据优先，models.dev 补齐，启发式兜底', () async {
      final fetcher = LlmModelFetcher(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'openai/gpt-4o',
                  'name': 'GPT-4o (openrouter)',
                  'architecture': {
                    'input_modalities': ['text', 'image'],
                  },
                  'context_length': 128000,
                  'top_provider': {'max_completion_tokens': 16384},
                },
                {
                  'id': 'deepseek/deepseek-v3.1-terminus',
                  'name': 'DeepSeek V3.1 Terminus (openrouter)',
                },
                {'id': 'mystery-model'},
              ],
            }),
            200,
          ),
        ),
        modelsDevCatalog: buildCatalog(),
      );

      final result = await fetcher.fetchRemoteModels(
        baseUrl: 'https://openrouter.ai/api/v1',
        protocol: LlmProtocol.openAiChat,
        apiKey: '',
      );

      expect(result.models.length, 3);
      expect(result.enrichedCount, 2);

      final gpt4o = result.models.firstWhere((m) => m.id == 'openai/gpt-4o');
      expect(gpt4o.isMultimodal, isTrue);
      expect(gpt4o.contextWindow, 128000);
      expect(gpt4o.maxTokens, 16384);
      expect(gpt4o.name, 'GPT-4o (openrouter)');

      final deepseek = result.models.firstWhere(
        (m) => m.id == 'deepseek/deepseek-v3.1-terminus',
      );
      expect(deepseek.reasoning, isTrue);
      expect(deepseek.contextWindow, 163840);
      expect(deepseek.maxTokens, 32768);
      expect(deepseek.temperature, 0.6);

      // 未知模型回退启发式默认值 (默认温度 1.0)
      final mystery = result.models.firstWhere((m) => m.id == 'mystery-model');
      expect(mystery.reasoning, isFalse);
      expect(mystery.contextWindow, 128000);
      expect(mystery.temperature, 1.0);
    });

    test('合并既有配置：保留用户名称温度，移除渠道已删除的旧模型并去重', () async {
      final fetcher = LlmModelFetcher(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'data': [
                {'id': 'openai/gpt-4o'},
                {'id': 'openai/gpt-4o'},
              ],
            }),
            200,
          ),
        ),
        modelsDevCatalog: buildCatalog(),
      );

      final existing = [
        LlmModelConfig(
          id: 'openai/gpt-4o',
          name: '我的定制 GPT',
          temperature: 0.3,
          contextWindow: 1000,
        ),
        const LlmModelConfig(
          id: 'removed-remote-model',
          name: '渠道已删除模型',
          temperature: 0.5,
        ),
      ];

      final result = await fetcher.fetchRemoteModels(
        baseUrl: 'https://openrouter.ai/api/v1',
        protocol: LlmProtocol.openAiChat,
        apiKey: '',
        existingModels: existing,
      );

      expect(result.models.length, 1);
      final gpt4o = result.models.single;
      // 用户设置保留，能力被远端刷新
      expect(gpt4o.id, 'openai/gpt-4o');
      expect(gpt4o.name, '我的定制 GPT');
      expect(gpt4o.temperature, 0.3);
      expect(gpt4o.contextWindow, 128000);
      expect(gpt4o.isMultimodal, isTrue);

      // 渠道已删除的模型不再保留
      expect(result.models.any((m) => m.id == 'removed-remote-model'), isFalse);
    });

    test('刷新模型保留仍受支持的默认思考档位并清理失效档位', () async {
      final fetcher = LlmModelFetcher(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'data': [
                {'id': 'deepseek-flash'},
              ],
            }),
            200,
          ),
        ),
        modelsDevCatalog: buildCatalog(),
      );
      final catalogModel =
          LlmProviderConfig.defaultDeepSeekProvider.activeModel;

      final preserved = await fetcher.fetchRemoteModels(
        baseUrl: 'https://api.deepseek.com',
        protocol: LlmProtocol.openAiChat,
        apiKey: 'synthetic-key',
        existingModels: [catalogModel],
      );
      expect(
        preserved.models.single.preferredThinkingEffort,
        ThinkingEffort.high,
      );
      expect(
        preserved.models.single.defaultThinkingEffort,
        ThinkingEffort.high,
      );

      final cleared = await fetcher.fetchRemoteModels(
        baseUrl: 'https://api.deepseek.com',
        protocol: LlmProtocol.openAiChat,
        apiKey: 'synthetic-key',
        existingModels: [
          LlmModelConfig(
            id: catalogModel.id,
            name: catalogModel.name,
            reasoning: true,
            supportedThinkingLevels: catalogModel.supportedThinkingLevels,
            preferredThinkingEffort: ThinkingEffort.medium,
          ),
        ],
      );
      expect(cleared.models.single.preferredThinkingEffort, isNull);
      expect(cleared.models.single.defaultThinkingEffort, ThinkingEffort.max);
    });

    test('models.dev 不可用时回退启发式判断', () async {
      final failingCatalog = ModelsDevCatalog.forTesting(
        httpClient: MockClient((request) async => http.Response('oops', 500)),
      );
      final fetcher = LlmModelFetcher(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'data': [
                {'id': 'deepseek-reasoner'},
              ],
            }),
            200,
          ),
        ),
        modelsDevCatalog: failingCatalog,
      );

      final result = await fetcher.fetchRemoteModels(
        baseUrl: 'https://api.deepseek.com/v1',
        protocol: LlmProtocol.openAiChat,
        apiKey: '',
      );

      expect(result.enrichedCount, 0);
      final model = result.models.single;
      expect(model.reasoning, isTrue);
      expect(model.supportedThinkingLevels, [ThinkingEffort.high]);
      expect(model.contextWindow, 64000);
    });

    test('Ollama /api/tags 格式解析', () async {
      final fetcher = LlmModelFetcher(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'models': [
                {'name': 'llama3.3:latest', 'model': 'llama3.3:latest'},
              ],
            }),
            200,
          ),
        ),
        modelsDevCatalog: buildCatalog(),
      );

      final result = await fetcher.fetchRemoteModels(
        baseUrl: 'http://localhost:11434',
        protocol: LlmProtocol.openAiChat,
        apiKey: '',
      );

      final model = result.models.single;
      expect(model.id, 'llama3.3:latest');
      expect(model.reasoning, isFalse);
      expect(model.contextWindow, 128000);
    });

    test('解析 models.dev cost 与 OpenRouter pricing 单价并按优先级合并', () async {
      final catalog = buildCatalog();
      expect(catalog.lookupCached('gpt-4o'), isNull);
      expect(await catalog.ensureLoaded(), isTrue);
      final cachedGpt4o = catalog.lookupCached('gpt-4o-2024-08-06');
      expect(cachedGpt4o?.pricing?.inputPerMillion, 2.5);
      expect(cachedGpt4o?.pricing?.outputPerMillion, 10.0);
      expect(cachedGpt4o?.pricing?.cacheReadPerMillion, 1.25);

      final fetcher = LlmModelFetcher(
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'openai/gpt-4o',
                  'pricing': {
                    'prompt': '0.000003',
                    'completion': '0.000012',
                    'input_cache_read': '0.0000015',
                    'input_cache_write': '-1',
                  },
                },
                {'id': 'gpt-4o'},
                {'id': 'custom-relay-model'},
              ],
            }),
            200,
          ),
        ),
        modelsDevCatalog: catalog,
      );

      final result = await fetcher.fetchRemoteModels(
        baseUrl: 'https://openrouter.ai/api/v1',
        protocol: LlmProtocol.openAiChat,
        apiKey: '',
        existingModels: const [
          LlmModelConfig(
            id: 'custom-relay-model',
            name: 'Relay Model',
            pricing: LlmModelPricing(
              inputPerMillion: 0.8,
              outputPerMillion: 2.4,
            ),
          ),
        ],
      );

      final orGpt4o = result.models.firstWhere((m) => m.id == 'openai/gpt-4o');
      expect(orGpt4o.pricing?.inputPerMillion, 3.0);
      expect(orGpt4o.pricing?.outputPerMillion, 12.0);
      expect(orGpt4o.pricing?.cacheReadPerMillion, 1.5);
      // 负哨兵值 (-1) 忽略，不写入脏单价
      expect(orGpt4o.pricing?.cacheWritePerMillion, isNull);

      final bareGpt4o = result.models.firstWhere((m) => m.id == 'gpt-4o');
      expect(bareGpt4o.pricing?.inputPerMillion, 2.5);
      expect(bareGpt4o.pricing?.outputPerMillion, 10.0);

      final relay = result.models.firstWhere(
        (m) => m.id == 'custom-relay-model',
      );
      expect(relay.pricing?.inputPerMillion, 0.8);
      expect(relay.pricing?.outputPerMillion, 2.4);
    });
  });
}
