import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/openai_provider.dart';
import 'package:novelai_harness/core/harness/providers/provider_http_transport.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/pipeline_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';

/// 内嵌思考标签 (与 openai_provider 的 _openThinkTag/_closeThinkTag 一致)
/// 用转义书写，避免源码出现裸标签干扰工具链
const String kOpenThinkTag = '\u003Cthink\u003E';
const String kCloseThinkTag = '\u003C\u002Fthink\u003E';

/// 构造一条 chat/completions SSE 流式响应
http.StreamedResponse _sse(List<Map<String, dynamic>> chunks) {
  final body =
      '${chunks.map((c) => 'data: ${jsonEncode(c)}\n').join()}data: [DONE]\n';
  return http.StreamedResponse(
    http.ByteStream.fromBytes(utf8.encode(body)),
    200,
  );
}

Map<String, dynamic> _delta(Map<String, dynamic> delta) => {
  'choices': [
    {'delta': delta},
  ],
};

OpenAiCompatibleProvider _provider(http.Client client) =>
    OpenAiCompatibleProvider(
      baseUrl: 'https://api.test/v1',
      apiKey: 'test-key',
      model: 'test-model',
      client: client,
    );

List<String> _thoughts(List<HarnessEvent> events) =>
    events.whereType<ThoughtDeltaEvent>().map((e) => e.delta).toList();

List<String> _contents(List<HarnessEvent> events) =>
    events.whereType<ContentDeltaEvent>().map((e) => e.delta).toList();

class _ProtocolEchoTool extends AgentTool {
  const _ProtocolEchoTool()
    : super(
        name: 'echo_protocol',
        label: 'Echo protocol',
        description: 'Echo a value for protocol tests.',
        parameters: const {
          'type': 'object',
          'properties': {
            'text': {'type': 'string'},
          },
          'required': ['text'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(toolCallId: toolCallId, content: '${args['text']}');
}

void main() {
  test('空 API Key 使用可本地化的应用内置错误代码', () async {
    final provider = OpenAiCompatibleProvider(
      baseUrl: 'https://api.test/v1',
      apiKey: '   ',
      model: 'test-model',
    );

    final events = await provider.streamChat(messages: [], tools: []).toList();

    final error = events.whereType<ErrorEvent>().single;
    expect(error.code, HarnessErrorCode.apiKeyMissing);
  });

  group('思考流字段解析', () {
    test('OpenRouter reasoning 字段解析为思考流', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'reasoning': '内心思考'}),
            _delta({'content': '最终回答'}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(_thoughts(events), equals(['内心思考']));
      expect(_contents(events), equals(['最终回答']));
    });

    test('DeepSeek reasoning_content 字段解析为思考流', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'reasoning_content': '推理中'}),
            _delta({'content': '答案'}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(_thoughts(events), equals(['推理中']));
      expect(_contents(events), equals(['答案']));
    });

    test('双字段同时回传时优先级短路，思考不重复 (对齐 pi)', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'reasoning_content': '同一段思考', 'reasoning': '同一段思考'}),
            _delta({'content': '正文'}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      // 只取第一个非空字段，避免个别网关双字段回传同样内容
      expect(_thoughts(events), equals(['同一段思考']));
      expect(_contents(events), equals(['正文']));
    });

    test('reasoning_text 第三优先级字段也可解析', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'reasoning_text': '第三字段思考'}),
            _delta({'content': '正文'}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(_thoughts(events), equals(['第三字段思考']));
    });

    test('内嵌思考标签跨 chunk 拆分也能正确分流', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'content': '前缀'}),
            _delta({'content': kOpenThinkTag.substring(0, 4)}),
            _delta({'content': kOpenThinkTag.substring(4)}),
            _delta({'content': '思考文字'}),
            _delta({'content': kCloseThinkTag.substring(0, 4)}),
            _delta({'content': kCloseThinkTag.substring(4)}),
            _delta({'content': '正文'}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(_contents(events), equals(['前缀', '正文']));
      expect(_thoughts(events), equals(['思考文字']));
    });

    test('单个 chunk 内完整思考块与前后正文正确分流', () async {
      const chunk = 'A$kOpenThinkTag${'T'}$kCloseThinkTag${'B'}';
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'content': chunk}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(_contents(events), equals(['A', 'B']));
      expect(_thoughts(events), equals(['T']));
    });

    test('流结束时残缺标签片段按状态冲刷输出', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'content': '文字'}),
            _delta({'content': kOpenThinkTag.substring(0, 4)}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      // 没等到完整标签出现，残缺片段按正文原文输出
      expect(_contents(events), equals(['文字', kOpenThinkTag.substring(0, 4)]));
      expect(_thoughts(events), isEmpty);
    });
  });

  group('DeepSeek 工具请求思考历史回传', () {
    const tool = _ProtocolEchoTool();

    Future<Map<String, dynamic>> captureBody({
      required String baseUrl,
      required List<AgentMessage> messages,
      required List<AgentTool> tools,
      String? format,
      bool reasoning = true,
      String? effort = 'high',
    }) async {
      Map<String, dynamic>? captured;
      final provider = OpenAiCompatibleProvider(
        baseUrl: baseUrl,
        apiKey: 'test-key',
        model: 'test-model',
        reasoning: reasoning,
        thinkingEffort: effort,
        thinkingParamFormat: format,
        client: MockClient.streaming((request, body) async {
          captured = jsonDecode(
            utf8.decode(await body.toBytes()),
          ) as Map<String, dynamic>;
          return _sse([
            _delta({'content': 'ok'}),
          ]);
        }),
      );

      await provider.streamChat(messages: messages, tools: tools).toList();
      return captured!;
    }

    test('流式工具续接和下一用户轮完整回传每个 assistant 的原始思考', () async {
      final bodies = <Map<String, dynamic>>[];
      final provider = OpenAiCompatibleProvider(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'test-key',
        model: 'deepseek-flash',
        reasoning: true,
        thinkingEffort: 'high',
        client: MockClient.streaming((request, body) async {
          bodies.add(
            jsonDecode(utf8.decode(await body.toBytes()))
                as Map<String, dynamic>,
          );
          return switch (bodies.length) {
            1 => _sse([
              _delta({
                'reasoning_content': '  first tool thought\n',
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call_1',
                    'type': 'function',
                    'function': {
                      'name': 'echo_protocol',
                      'arguments': '{"text":"one"}',
                    },
                  },
                ],
              }),
            ]),
            2 => _sse([
              _delta({'reasoning_content': '\tfinal thought  '}),
              _delta({'content': 'first answer'}),
            ]),
            _ => _sse([
              _delta({'reasoning_content': 'next thought'}),
              _delta({'content': 'next answer'}),
            ]),
          };
        }),
      );
      final registry = ToolRegistry()..register(tool);
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'protocol-test',
          name: 'Protocol test',
          description: '',
          systemPrompt: '',
          enabledToolNames: ['echo_protocol'],
        ),
      );

      await harness.send('first question').toList();
      await harness.send('later question').toList();

      expect(bodies, hasLength(3));
      for (final body in bodies) {
        expect(body['tools'], hasLength(1));
        expect(body.containsKey('tool_choice'), isFalse);
      }
      final continuationMessages = bodies[1]['messages'] as List<dynamic>;
      final firstAssistant = continuationMessages
          .whereType<Map<String, dynamic>>()
          .singleWhere((message) => message['role'] == 'assistant');
      expect(firstAssistant['content'], isA<String>());
      final toolResult = continuationMessages
          .whereType<Map<String, dynamic>>()
          .singleWhere((message) => message['role'] == 'tool');
      expect(toolResult['content'], 'one');
      expect(
        firstAssistant['reasoning_content'],
        equals('  first tool thought\n'),
      );

      final laterMessages = bodies[2]['messages'] as List<dynamic>;
      final assistants = laterMessages
          .whereType<Map<String, dynamic>>()
          .where((message) => message['role'] == 'assistant')
          .toList();
      expect(
        assistants.map((message) => message['reasoning_content']).toList(),
        equals(['  first tool thought\n', '\tfinal thought  ']),
      );
    });

    test('DeepSeek 无工具请求不发送 reasoning_content', () async {
      final body = await captureBody(
        baseUrl: 'https://api.deepseek.com/v1',
        messages: [
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            content: 'answer',
            thoughts: 'stored thought',
          ),
        ],
        tools: const [],
      );

      final assistant = (body['messages'] as List<dynamic>).single as Map;
      expect(assistant.containsKey('reasoning_content'), isFalse);
    });

    test('显式 DeepSeek 格式的中转站回传现有思考且不臆造缺失思考', () async {
      final body = await captureBody(
        baseUrl: 'https://relay.example/v1',
        format: 'deepseek',
        messages: [
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            content: 'with thought',
            thoughts: ' \n exact whitespace\t ',
          ),
          AgentMessage(
            id: 'a2',
            role: AgentRole.assistant,
            content: 'without thought',
          ),
        ],
        tools: [tool],
      );

      final assistants = (body['messages'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();
      expect(
        assistants.first['reasoning_content'],
        equals(' \n exact whitespace\t '),
      );
      expect(assistants.last.containsKey('reasoning_content'), isFalse);
      expect(body.containsKey('tool_choice'), isFalse);
    });

    test('伪装 DeepSeek 后缀的第三方主机保持 OpenAI 请求形状', () async {
      final body = await captureBody(
        baseUrl: 'https://api.deepseek.com.evil.example/v1',
        messages: [
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            content: 'answer',
            thoughts: 'private thought',
          ),
        ],
        tools: [tool],
      );

      final assistant = (body['messages'] as List<dynamic>).single as Map;
      expect(assistant.containsKey('reasoning_content'), isFalse);
      expect(body.containsKey('thinking'), isFalse);
      expect(body['reasoning_effort'], equals('high'));
      expect(body['tool_choice'], 'auto');
    });
  });

  group('思考参数请求格式 (对齐 pi thinkingFormat 兼容矩阵)', () {
    Map<String, dynamic>? capturedBody;

    OpenAiCompatibleProvider fmtProvider(
      String baseUrl, {
      bool reasoning = true,
      String? effort = 'high',
      String? format,
      String model = 'test-model',
    }) {
      final client = MockClient.streaming((req, body) async {
        capturedBody = jsonDecode(
          utf8.decode(await body.toBytes()),
        ) as Map<String, dynamic>;
        return _sse([
          _delta({'content': 'ok'}),
        ]);
      });
      return OpenAiCompatibleProvider(
        baseUrl: baseUrl,
        apiKey: 'test-key',
        model: model,
        reasoning: reasoning,
        thinkingEffort: effort,
        thinkingParamFormat: format,
        client: client,
      );
    }

    Future<Map<String, dynamic>> requestBody(
      OpenAiCompatibleProvider p, {
      double temperature = 0.7,
    }) async {
      await p
          .streamChat(messages: [], tools: [], temperature: temperature)
          .toList();
      return capturedBody!;
    }

    test('默认 OpenAI 格式: 开思考时发送 reasoning_effort', () async {
      final body = await requestBody(fmtProvider('https://api.test/v1'));
      expect(body['reasoning_effort'], equals('high'));
      expect(body.containsKey('thinking'), isFalse);
      expect(body.containsKey('reasoning'), isFalse);
    });

    test('默认 OpenAI 格式: 关思考时不发送任何思考字段', () async {
      final body = await requestBody(
        fmtProvider('https://api.test/v1', reasoning: false, effort: 'off'),
      );
      expect(body.containsKey('reasoning_effort'), isFalse);
      expect(body.containsKey('thinking'), isFalse);
    });

    test(
      'Gemini compatibility explicitly sends none when thinking is off',
      () async {
        final body = await requestBody(
          fmtProvider(
            'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
            reasoning: false,
            effort: 'none',
            model: 'gemini-2.5-flash',
          ),
        );

        expect(body['reasoning_effort'], 'none');
        expect(body.containsKey('thinking'), isFalse);
      },
    );

    for (final model in [
      'gemini-2.5-pro',
      'gemini-3-flash',
      'gemini-2.5-flash-image',
      'test-model',
    ]) {
      test('Gemini compatibility does not send none for $model', () async {
        final body = await requestBody(
          fmtProvider(
            'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
            reasoning: false,
            effort: 'none',
            model: model,
          ),
        );

        expect(body.containsKey('reasoning_effort'), isFalse);
      });
    }

    test('Official Anthropic Sonnet 5 omits temperature', () async {
      final body = await requestBody(
        fmtProvider(
          'https://api.anthropic.com/v1/chat/completions',
          reasoning: false,
          effort: null,
          model: 'claude-sonnet-5',
        ),
        temperature: 0.3,
      );

      expect(body.containsKey('temperature'), isFalse);
    });

    for (final (endpoint, model) in [
      (
        'https://anthropic-relay.example/v1/chat/completions',
        'claude-sonnet-5',
      ),
      (
        'https://api.anthropic.com/v1/chat/completions',
        'claude-haiku-4-5-20251001',
      ),
    ]) {
      test('Temperature remains for $endpoint $model', () async {
        final body = await requestBody(
          fmtProvider(endpoint, reasoning: false, effort: null, model: model),
          temperature: 0.3,
        );

        expect(body['temperature'], 0.3);
      });
    }

    test('模型不具备思考能力时不发送思考参数', () async {
      final body = await requestBody(
        fmtProvider('https://api.test/v1', reasoning: false, effort: null),
      );
      expect(body.containsKey('reasoning_effort'), isFalse);
      expect(body.containsKey('thinking'), isFalse);
      expect(body.containsKey('enable_thinking'), isFalse);
    });

    test(
      'DeepSeek 格式: thinking 开关 + reasoning_effort，关闭时显式 disabled',
      () async {
        final on = await requestBody(
          fmtProvider('https://api.deepseek.com/v1', format: 'deepseek'),
        );
        expect(on['thinking'], equals({'type': 'enabled'}));
        expect(on['reasoning_effort'], equals('high'));

        final off = await requestBody(
          fmtProvider(
            'https://api.deepseek.com/v1',
            reasoning: false,
            effort: 'off',
            format: 'deepseek',
          ),
        );
        expect(off['thinking'], equals({'type': 'disabled'}));
        expect(off.containsKey('reasoning_effort'), isFalse);
      },
    );

    test('DeepSeek 域名自动识别', () async {
      final body = await requestBody(
        fmtProvider('https://api.deepseek.com/v1'),
      );
      expect(body['thinking'], equals({'type': 'enabled'}));
    });

    test('Qwen 格式: enable_thinking 布尔开关', () async {
      final on = await requestBody(
        fmtProvider(
          'https://dashscope.aliyuncs.com/compatible-mode/v1',
          format: 'qwen',
        ),
      );
      expect(on['enable_thinking'], isTrue);
      expect(on['reasoning_effort'], equals('high'));

      final off = await requestBody(
        fmtProvider(
          'https://dashscope.aliyuncs.com/compatible-mode/v1',
          reasoning: false,
          effort: 'off',
          format: 'qwen',
        ),
      );
      expect(off['enable_thinking'], isFalse);
    });

    test(
      'Qwen Chat Template 格式: chat_template_kwargs 携带 preserve_thinking',
      () async {
        final body = await requestBody(
          fmtProvider('https://api.test/v1', format: 'qwen_chat_template'),
        );
        expect(
          body['chat_template_kwargs'],
          equals({'enable_thinking': true, 'preserve_thinking': true}),
        );
      },
    );

    test('Z.ai 格式: thinking + clear_thinking，关闭时 disabled', () async {
      final on = await requestBody(
        fmtProvider('https://api.z.ai/v1', format: 'zai'),
      );
      expect(
        on['thinking'],
        equals({'type': 'enabled', 'clear_thinking': false}),
      );

      final off = await requestBody(
        fmtProvider(
          'https://api.z.ai/v1',
          reasoning: false,
          effort: 'off',
          format: 'zai',
        ),
      );
      expect(off['thinking'], equals({'type': 'disabled'}));
    });

    test('OpenRouter 域名自动识别: 嵌套 reasoning.effort 对象', () async {
      final on = await requestBody(fmtProvider('https://openrouter.ai/api/v1'));
      expect(on['reasoning'], equals({'effort': 'high'}));

      final off = await requestBody(
        fmtProvider(
          'https://openrouter.ai/api/v1',
          reasoning: false,
          effort: 'off',
        ),
      );
      expect(off['reasoning'], equals({'effort': 'none'}));
    });

    test('Together 格式: reasoning.enabled 布尔对象', () async {
      final on = await requestBody(
        fmtProvider('https://api.together.xyz/v1', format: 'together'),
      );
      expect(on['reasoning'], equals({'enabled': true}));
      expect(on['reasoning_effort'], equals('high'));
    });

    test('LlmProviderConfig.thinkingParamFormat JSON 往返与旧配置兼容', () {
      const provider = LlmProviderConfig(
        id: 'p1',
        name: '测试',
        baseUrl: 'https://api.test/v1',
        apiKey: 'k',
        models: [LlmModelConfig(id: 'm1', name: 'M1')],
        thinkingParamFormat: ThinkingParamFormat.deepseek,
      );

      final restored = LlmProviderConfig.fromJson(provider.toJson());
      expect(
        restored.thinkingParamFormat,
        equals(ThinkingParamFormat.deepseek),
      );

      // 旧配置无该字段时回退 auto
      final legacy = LlmProviderConfig.fromJson({
        'id': 'p2',
        'name': '旧配置',
        'baseUrl': 'https://api.test/v1',
        'apiKey': 'k',
        'models': [
          {'id': 'm1', 'name': 'M1'},
        ],
      });
      expect(legacy.thinkingParamFormat, equals(ThinkingParamFormat.auto));

      // copyWith 透传
      expect(
        provider.copyWith(name: '改名').thinkingParamFormat,
        equals(ThinkingParamFormat.deepseek),
      );
    });
  });

  group('Ollama loopback authentication', () {
    test('Exact local compatibility endpoint accepts an empty key', () async {
      http.BaseRequest? captured;
      final provider = OpenAiCompatibleProvider(
        baseUrl: 'http://localhost:11434/v1/chat/completions',
        apiKey: '',
        model: 'llama3.3',
        client: MockClient.streaming((request, body) async {
          captured = request;
          return _sse([
            _delta({'content': 'local response'}),
          ]);
        }),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(_contents(events), ['local response']);
      expect(captured, isNotNull);
      expect(captured!.headers.containsKey('Authorization'), isFalse);
    });

    for (final endpoint in [
      'http://ollama.example:11434/v1/chat/completions',
      'http://localhost.example:11434/v1/chat/completions',
      'http://localhost:11435/v1/chat/completions',
      'http://localhost:11434/api/chat',
      'https://localhost:11434/v1/chat/completions',
    ]) {
      test('Empty key remains rejected for $endpoint', () async {
        var requestCount = 0;
        final provider = OpenAiCompatibleProvider(
          baseUrl: endpoint,
          apiKey: '',
          model: 'llama3.3',
          client: MockClient.streaming((request, body) async {
            requestCount++;
            return _sse([]);
          }),
        );

        final events = await provider
            .streamChat(messages: [], tools: [])
            .toList();

        expect(requestCount, 0);
        expect(
          events.whereType<ErrorEvent>().single.error,
          contains('API Key'),
        );
      });
    }
  });

  group('流式 usage 记账 (对齐 pi last-wins 语义)', () {
    test('逐 chunk 回传全量累计 usage 时只发一次 UsageEvent，取最后快照', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'content': '你'})
              ..['usage'] = {'prompt_tokens': 100000, 'completion_tokens': 1},
            _delta({'content': '好'})
              ..['usage'] = {'prompt_tokens': 100000, 'completion_tokens': 2},
            {
              'choices': <dynamic>[],
              'usage': {'prompt_tokens': 100000, 'completion_tokens': 3},
            },
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      final usageEvents = events.whereType<UsageEvent>().toList();
      // 整条流只发一次，否则账本会按 chunk 数重复记账 (input 虚增数十倍)
      expect(usageEvents, hasLength(1));
      expect(usageEvents.single.usage.input, equals(100000));
      expect(usageEvents.single.usage.output, equals(3));
      expect(usageEvents.single.usage.total, equals(100003));
    });

    test('标准 include_usage 尾部空 choices chunk 正常记账', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'content': 'ok'}),
            {
              'choices': <dynamic>[],
              'usage': {
                'prompt_tokens': 42,
                'completion_tokens': 7,
                'prompt_tokens_details': {'cached_tokens': 20},
              },
            },
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      final usageEvents = events.whereType<UsageEvent>().toList();
      expect(usageEvents, hasLength(1));
      expect(usageEvents.single.usage.input, equals(22));
      expect(usageEvents.single.usage.cacheRead, equals(20));
      expect(usageEvents.single.usage.output, equals(7));
    });

    test('Moonshot 风格 usage 藏在 choice 内也只取最后快照', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            {
              'choices': [
                {
                  'delta': {'content': 'a'},
                  'usage': {'prompt_tokens': 10, 'completion_tokens': 1},
                },
              ],
            },
            {
              'choices': [
                {
                  'delta': {'content': 'b'},
                  'usage': {'prompt_tokens': 10, 'completion_tokens': 2},
                },
              ],
            },
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      final usageEvents = events.whereType<UsageEvent>().toList();
      expect(usageEvents, hasLength(1));
      expect(usageEvents.single.usage.output, equals(2));
    });

    test('无任何 usage 字段的流不产生 UsageEvent', () async {
      final provider = _provider(
        MockClient.streaming(
          (req, body) async => _sse([
            _delta({'content': 'plain'}),
          ]),
        ),
      );

      final events = await provider
          .streamChat(messages: [], tools: [])
          .toList();

      expect(events.whereType<UsageEvent>(), isEmpty);
    });
  });

  group('Google Interactions API & Gemini 4 Argon 兼容', () {
    test(
      'OpenAI 兼容端口调用 gemini-4-argon 时收敛 thinking 档位并回传 thought_signature',
      () async {
        late Map<String, dynamic> capturedBody;

        final client = MockClient.streaming((request, bodyStream) async {
          final raw = await bodyStream.bytesToString();
          capturedBody = jsonDecode(raw) as Map<String, dynamic>;
          return _sse([
            {
              'choices': [
                {
                  'delta': {
                    'tool_calls': [
                      {
                        'index': 0,
                        'id': 'call_1',
                        'function': {
                          'name': 'generate_image',
                          'arguments': '{"prompt":"1girl"}',
                        },
                        'extra_content': {
                          'google': {'thought_signature': 'sig_abc_123'},
                        },
                      },
                    ],
                  },
                },
              ],
            },
          ]);
        });

        final provider = OpenAiCompatibleProvider(
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
          apiKey: 'test-key',
          model: 'gemini-4-argon',
          reasoning: true,
          thinkingEffort: 'xhigh',
          client: client,
        );

        final firstTurnEvents = await provider
            .streamChat(
              messages: [
                AgentMessage(id: 'u1', role: AgentRole.user, content: 'draw'),
              ],
              tools: const [],
            )
            .toList();

        expect(capturedBody['reasoning_effort'], 'high');
        final tcEvent = firstTurnEvents.whereType<ToolCallEvent>().single;
        expect(tcEvent.toolCall.thoughtSignature, 'sig_abc_123');
        final sigEvent = firstTurnEvents
            .whereType<ThoughtSignatureEvent>()
            .single;
        expect(sigEvent.signature, 'sig_abc_123');

        await provider
            .streamChat(
              messages: [
                AgentMessage(id: 'u1', role: AgentRole.user, content: 'draw'),
                AgentMessage(
                  id: 'a1',
                  role: AgentRole.assistant,
                  content: '',
                  thoughtSignature: sigEvent.signature,
                  toolCalls: [tcEvent.toolCall],
                ),
                AgentMessage(
                  id: 't1',
                  role: AgentRole.tool,
                  content: '{"ok":true}',
                  toolCallId: 'call_1',
                ),
              ],
              tools: const [],
            )
            .toList();

        final sentMessages = capturedBody['messages'] as List<dynamic>;
        final assistantMsg = sentMessages[1] as Map<String, dynamic>;
        final firstToolCall =
            (assistantMsg['tool_calls'] as List<dynamic>).first
                as Map<String, dynamic>;
        expect(
          ((firstToolCall['extra_content'] as Map<String, dynamic>)['google']
              as Map<String, dynamic>)['thought_signature'],
          'sig_abc_123',
        );
      },
    );

    test('Google Interactions 端口支持 SSE 事件流、thought 签名回传与工具调用', () async {
      late Map<String, dynamic> capturedBody;
      late Map<String, String> capturedHeaders;

      final client = MockClient.streaming((request, bodyStream) async {
        capturedHeaders = request.headers;
        final raw = await bodyStream.bytesToString();
        capturedBody = jsonDecode(raw) as Map<String, dynamic>;
        return _sse([
          {
            'event': 'step.start',
            'step_id': 's_thought',
            'step': {'type': 'thought'},
          },
          {
            'event': 'step.delta',
            'step_id': 's_thought',
            'delta': {
              'summary': [
                {'type': 'text', 'text': 'Thinking about prompt...'},
              ],
              'signature': 'interactions_sig_999',
            },
          },
          {
            'event': 'step.start',
            'step_id': 's_call',
            'step': {
              'type': 'function_call',
              'id': 'fc_1',
              'name': 'generate_image',
            },
          },
          {
            'event': 'step.delta',
            'step_id': 's_call',
            'delta': {'arguments': '{"prompt":"1girl"}'},
          },
          {
            'event': 'step.start',
            'step_id': 's_out',
            'step': {'type': 'model_output'},
          },
          {
            'event': 'step.delta',
            'step_id': 's_out',
            'delta': {
              'content': [
                {'type': 'text', 'text': 'Done!'},
              ],
            },
          },
          {
            'event': 'interaction.completed',
            'interaction': {
              'usage': {
                'total_input_tokens': 120,
                'total_cached_tokens': 20,
                'total_output_tokens': 30,
                'total_thought_tokens': 15,
              },
            },
          },
        ]);
      });

      final provider = OpenAiCompatibleProvider(
        baseUrl:
            'https://generativelanguage.googleapis.com/v1beta/interactions',
        apiKey: 'goog-key',
        model: 'models/gemini-4-argon',
        reasoning: true,
        thinkingEffort: 'medium',
        client: client,
      );

      final events = await provider
          .streamChat(
            messages: [
              AgentMessage(
                id: 's1',
                role: AgentRole.system,
                content: 'Sys prompt',
              ),
              AgentMessage(id: 'u1', role: AgentRole.user, content: 'Hello'),
              AgentMessage(
                id: 'a1',
                role: AgentRole.assistant,
                content: 'Checking',
                thoughts: 'Prior thought',
                thoughtSignature: 'prev_sig_001',
                toolCalls: const [
                  ToolCall(
                    id: 'fc_0',
                    name: 'lookup',
                    arguments: {'q': 'test'},
                    thoughtSignature: 'prev_sig_001',
                  ),
                ],
              ),
              AgentMessage(
                id: 't1',
                role: AgentRole.tool,
                content: 'result_ok',
                toolCallId: 'fc_0',
                toolName: 'lookup',
              ),
            ],
            tools: const [],
          )
          .toList();

      expect(capturedHeaders['x-goog-api-key'], 'goog-key');
      expect(capturedBody['model'], 'gemini-4-argon');
      expect(
        (capturedBody['generation_config']
            as Map<String, dynamic>)['thinking_level'],
        'medium',
      );
      final inputSteps = capturedBody['input'] as List<dynamic>;
      expect(
        inputSteps.any(
          (s) =>
              s is Map<String, dynamic> &&
              s['type'] == 'thought' &&
              s['signature'] == 'prev_sig_001',
        ),
        isTrue,
      );

      expect(_thoughts(events).join(), 'Thinking about prompt...');
      expect(_contents(events).join(), 'Done!');
      final tc = events.whereType<ToolCallEvent>().single.toolCall;
      expect(tc.id, 'fc_1');
      expect(tc.name, 'generate_image');
      expect(tc.arguments, equals({'prompt': '1girl'}));
      expect(tc.thoughtSignature, 'interactions_sig_999');

      final usage = events.whereType<UsageEvent>().single.usage;
      expect(usage.input, 100);
      expect(usage.cacheRead, 20);
      expect(usage.output, 45);
    });
  });

  group('假流式/慢首包超时与断连中止', () {
    test('默认首包与流空闲超时覆盖 60s 以上假流式生成窗口', () {
      expect(
        ProviderHttpTransport.requestStartupTimeout,
        greaterThanOrEqualTo(const Duration(minutes: 3)),
      );
      expect(
        ProviderHttpTransport.streamIdleTimeout,
        greaterThanOrEqualTo(const Duration(minutes: 3)),
      );
      final interactions = GoogleInteractionsProvider(apiKey: 'test-key');
      expect(
        interactions.requestStartupTimeout,
        equals(ProviderHttpTransport.requestStartupTimeout),
      );
      expect(
        interactions.streamIdleTimeout,
        equals(ProviderHttpTransport.streamIdleTimeout),
      );
    });

    test('sendJsonPost 发出可中止请求，避免超时后上游继续空跑扣费', () async {
      http.BaseRequest? capturedRequest;
      final client = MockClient.streaming((req, body) async {
        capturedRequest = req;
        return _sse([
          _delta({'content': 'ok'}),
        ]);
      });

      final response = await ProviderHttpTransport.sendJsonPost(
        client: client,
        endpoint: 'https://api.test/v1/chat/completions',
        apiKey: 'test-key',
        requestBody: const {'model': 'test-model', 'stream': true},
        cacheHeaders: const {},
      );
      await response.stream.drain<void>();

      expect(capturedRequest, isA<http.Abortable>());
      expect((capturedRequest! as http.Abortable).abortTrigger, isNotNull);
    });

    test('假流式首包超限时立刻触发 abortTrigger 断开底层连接', () async {
      final aborted = Completer<void>();
      final neverResponds = Completer<http.StreamedResponse>();
      final client = MockClient.streaming((req, body) {
        final trigger = (req as http.Abortable).abortTrigger;
        if (trigger != null) {
          unawaited(
            trigger.then((_) {
              if (!aborted.isCompleted) aborted.complete();
            }),
          );
        }
        return neverResponds.future;
      });

      final provider = OpenAiCompatibleProvider(
        baseUrl: 'https://api.test/v1',
        apiKey: 'test-key',
        model: 'test-model',
        requestStartupTimeout: const Duration(milliseconds: 40),
        client: client,
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();

      await aborted.future.timeout(const Duration(seconds: 1));
      final error = events.whereType<ErrorEvent>().single;
      expect(error.transient, isTrue);
      expect(error.error, contains('等待模型响应头超时'));
    });

    test('非流式整包读取超时时同样触发 abortTrigger 断开底层连接', () async {
      final aborted = Completer<void>();
      final bodyController = StreamController<List<int>>();
      addTearDown(bodyController.close);

      final client = MockClient.streaming((req, body) async {
        final trigger = (req as http.Abortable).abortTrigger;
        if (trigger != null) {
          unawaited(
            trigger.then((_) {
              if (!aborted.isCompleted) aborted.complete();
            }),
          );
        }
        return http.StreamedResponse(bodyController.stream, 200);
      });

      final provider = OpenAiCompatibleProvider(
        baseUrl: 'https://api.test/v1',
        apiKey: 'test-key',
        model: 'test-model',
        streaming: false,
        requestStartupTimeout: const Duration(milliseconds: 40),
        client: client,
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();

      await aborted.future.timeout(const Duration(seconds: 1));
      final error = events.whereType<ErrorEvent>().single;
      expect(error.transient, isTrue);
      expect(error.error, contains('读取模型完整响应超时'));
    });

    test('Google Interactions 首包超限时也会触发 abortTrigger', () async {
      final aborted = Completer<void>();
      final neverResponds = Completer<http.StreamedResponse>();
      final client = MockClient.streaming((req, body) {
        final trigger = (req as http.Abortable).abortTrigger;
        if (trigger != null) {
          unawaited(
            trigger.then((_) {
              if (!aborted.isCompleted) aborted.complete();
            }),
          );
        }
        return neverResponds.future;
      });

      final provider = GoogleInteractionsProvider(
        apiKey: 'test-key',
        requestStartupTimeout: const Duration(milliseconds: 40),
        client: client,
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();

      await aborted.future.timeout(const Duration(seconds: 1));
      final error = events.whereType<ErrorEvent>().single;
      expect(error.transient, isTrue);
      expect(error.error, contains('等待模型响应头超时'));
    });

    test('慢首包假流式在超时上限前返回 200 SSE 时正常完成', () async {
      final client = MockClient.streaming((req, body) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return _sse([
          _delta({'content': '假流式完整回复'}),
        ]);
      });

      final provider = OpenAiCompatibleProvider(
        baseUrl: 'https://api.test/v1',
        apiKey: 'test-key',
        model: 'test-model',
        requestStartupTimeout: const Duration(milliseconds: 250),
        client: client,
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();

      expect(events.whereType<ErrorEvent>(), isEmpty);
      expect(_contents(events).join(), '假流式完整回复');
    });
  });

  group('Google Interactions 中段 system_input 与动态工具差量', () {
    const baseTool = _SimpleTestTool(
      name: 'get_time',
      description: 'Get time',
      parameters: {
        'type': 'object',
        'properties': {
          'tz': {'type': 'string'},
        },
      },
    );
    const addedSpec = MidConversationToolSpec(
      name: 'ring_bell',
      description: 'Ring bell',
      parameters: {
        'type': 'object',
        'properties': {
          'count': {'type': 'integer'},
        },
      },
    );

    test('gemini-4 在 user_input 前合并输出 system_input 并保持顶层前缀稳定', () {
      final body = GoogleInteractionsProvider.buildRequestBody(
        modelId: 'gemini-4-hydrogen',
        reasoning: true,
        thinkingEffort: 'low',
        promptToolUse: false,
        tools: const [baseTool],
        messages: [
          AgentMessage(
            id: 'system_prompt',
            role: AgentRole.system,
            content: 'Base system prompt',
          ),
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'Hi'),
          AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'Hello'),
          AgentMessage(
            id: 'sys_delta_u2',
            role: AgentRole.system,
            content: 'Preset updated',
            removedToolNames: const ['get_time'],
            addedTools: const [addedSpec],
          ),
          AgentMessage(
            id: 'sys_user_1',
            role: AgentRole.system,
            content: 'Reply in English only',
          ),
          AgentMessage(id: 'u2', role: AgentRole.user, content: 'Ring twice'),
        ],
      );

      expect(body['system_instruction'], 'Base system prompt');
      final topTools = body['tools'] as List<dynamic>;
      expect(topTools.map((t) => (t as Map)['name']), ['get_time']);

      final input = body['input'] as List<dynamic>;
      expect(input.map((s) => (s as Map)['type']).toList(), [
        'user_input',
        'model_output',
        'system_input',
        'user_input',
      ]);
      final sysStep = input[2] as Map<String, dynamic>;
      expect(sysStep['content'], [
        {'type': 'text', 'text': 'Preset updated\n\nReply in English only'},
      ]);
      expect(sysStep['removed_tools'], [
        {'type': 'function', 'name': 'get_time'},
      ]);
      expect(sysStep['added_tools'], [addedSpec.toInteractionsJson()]);
    });

    test('紧跟 function_result 之后绝不发出非法 system_input，避免触发 400', () {
      final body = GoogleInteractionsProvider.buildRequestBody(
        modelId: 'gemini-4-hydrogen',
        reasoning: true,
        thinkingEffort: 'low',
        promptToolUse: false,
        tools: const [baseTool],
        messages: [
          AgentMessage(
            id: 'system_prompt',
            role: AgentRole.system,
            content: 'Base system prompt',
          ),
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'Check time'),
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            toolCalls: const [
              ToolCall(
                id: 'call_1',
                name: 'get_time',
                arguments: {'tz': 'UTC'},
              ),
            ],
          ),
          AgentMessage(
            id: 't1',
            role: AgentRole.tool,
            toolCallId: 'call_1',
            toolName: 'get_time',
            content: '12:00 UTC',
          ),
          AgentMessage(
            id: 'sys_after_tool',
            role: AgentRole.system,
            content: 'Wrap up now',
            removedToolNames: const ['get_time'],
          ),
          AgentMessage(id: 'u2', role: AgentRole.user, content: 'Summarize'),
        ],
      );

      final input = body['input'] as List<dynamic>;
      expect(input.any((s) => (s as Map)['type'] == 'system_input'), isFalse);
      expect(body['system_instruction'] as String, contains('Wrap up now'));
      expect(body.containsKey('tools'), isFalse);
    });

    test('非 gemini-4 模型安全降级回顶层 system_instruction 与 tools', () {
      final body = GoogleInteractionsProvider.buildRequestBody(
        modelId: 'gemini-3.8-flash',
        reasoning: true,
        thinkingEffort: 'low',
        promptToolUse: false,
        tools: const [baseTool],
        messages: [
          AgentMessage(
            id: 'system_prompt',
            role: AgentRole.system,
            content: 'Base',
          ),
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'Hi'),
          AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'Hello'),
          AgentMessage(
            id: 'sys_delta_u2',
            role: AgentRole.system,
            content: 'Mid override',
            removedToolNames: const ['get_time'],
            addedTools: const [addedSpec],
          ),
          AgentMessage(id: 'u2', role: AgentRole.user, content: 'Go'),
        ],
      );

      final input = body['input'] as List<dynamic>;
      expect(input.any((s) => (s as Map)['type'] == 'system_input'), isFalse);
      expect(body['system_instruction'], 'Base\n\nMid override');
      final topTools = body['tools'] as List<dynamic>;
      expect(topTools.map((t) => (t as Map)['name']), ['ring_bell']);
    });

    test('disableToolCalling 保留顶层 tools 前缀并设置 tool_choice 为 none', () {
      final body = GoogleInteractionsProvider.buildRequestBody(
        modelId: 'gemini-4-argon',
        reasoning: true,
        thinkingEffort: 'low',
        promptToolUse: false,
        disableToolCalling: true,
        tools: const [baseTool],
        messages: [
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'Summarize'),
        ],
      );

      expect((body['tools'] as List).length, 1);
      final genConfig = body['generation_config'] as Map<String, dynamic>;
      expect(genConfig['tool_choice'], 'none');
    });

    test('降级移除工具时同步清理历史 inline system_input.added_tools 避免旧工具复活', () {
      final body = GoogleInteractionsProvider.buildRequestBody(
        modelId: 'gemini-4-hydrogen',
        reasoning: true,
        thinkingEffort: 'low',
        promptToolUse: false,
        tools: const [baseTool],
        messages: [
          AgentMessage(
            id: 'system_prompt',
            role: AgentRole.system,
            content: 'Base',
          ),
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'Hi'),
          AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'Hello'),
          AgentMessage(
            id: 'sys_add',
            role: AgentRole.system,
            content: '',
            addedTools: const [addedSpec],
          ),
          AgentMessage(id: 'u2', role: AgentRole.user, content: 'Ring'),
          AgentMessage(
            id: 'a2',
            role: AgentRole.assistant,
            toolCalls: const [
              ToolCall(
                id: 'call_1',
                name: 'ring_bell',
                arguments: {'count': 1},
              ),
            ],
          ),
          AgentMessage(
            id: 't2',
            role: AgentRole.tool,
            toolCallId: 'call_1',
            toolName: 'ring_bell',
            content: 'done',
          ),
          AgentMessage(
            id: 'sys_remove_after_tool',
            role: AgentRole.system,
            content: '',
            removedToolNames: const ['ring_bell'],
          ),
          AgentMessage(id: 'u3', role: AgentRole.user, content: 'Next'),
        ],
      );

      final input = (body['input'] as List).cast<Map<String, dynamic>>();
      expect(input.where((step) => step['type'] == 'system_input'), isEmpty);
      final topTools = (body['tools'] as List).cast<Map<String, dynamic>>();
      expect(topTools.map((t) => t['name']), ['get_time']);
    });
  });

  group('ResponseTruncatedEvent 协议解析', () {
    test('Chat Completions finish_reason=length 发出截断事件并容错残缺工具参数', () async {
      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                'data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {
                        'tool_calls': [
                          {
                            'index': 0,
                            'id': 'call_1',
                            'function': {'name': 'echo_protocol', 'arguments': '{"text":"cut'},
                          },
                        ],
                      },
                    },
                  ],
                })}\n'
                'data: ${jsonEncode({
                  'choices': [
                    {'delta': <String, dynamic>{}, 'finish_reason': 'length'},
                  ],
                })}\n'
                'data: [DONE]\n',
              ),
            ),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: [], tools: const [_ProtocolEchoTool()])
          .toList();
      expect(
        events.whereType<ResponseTruncatedEvent>().single.reason,
        'length',
      );
      expect(
        events.whereType<ToolCallEvent>().single.toolCall.name,
        'echo_protocol',
      );
      expect(events.whereType<ErrorEvent>(), isEmpty);
    });

    test('Anthropic /v1/messages stop_reason=max_tokens 发出截断事件', () async {
      final provider = OpenAiCompatibleProvider(
        baseUrl: 'https://api.anthropic.com/v1/messages',
        apiKey: 'test-key',
        model: 'claude-sonnet-4-5',
        client: MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(
                'event: content_block_start\ndata: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"toolu_1","name":"echo_protocol"}}\n\n'
                'event: content_block_delta\ndata: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\\"text\\":\\"ok\\"}"}}\n\n'
                'event: content_block_stop\ndata: {"type":"content_block_stop","index":0}\n\n'
                'event: message_delta\ndata: {"type":"message_delta","delta":{"stop_reason":"max_tokens"},"usage":{"output_tokens":12}}\n\n'
                'event: message_stop\ndata: {"type":"message_stop"}\n\n',
              ),
            ),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: [], tools: const [_ProtocolEchoTool()])
          .toList();
      expect(
        events.whereType<ResponseTruncatedEvent>().single.reason,
        'max_tokens',
      );
      expect(
        events.whereType<ToolCallEvent>().single.toolCall.name,
        'echo_protocol',
      );
    });

    test('Anthropic /v1/messages 首个 SSE 事件被截断时仍报提前结束错误', () async {
      for (final payload in const [
        'event: message_start\n',
        'event: message_start\ndata: {"type":"message_start"',
      ]) {
        final provider = OpenAiCompatibleProvider(
          baseUrl: 'https://api.anthropic.com/v1/messages',
          apiKey: 'test-key',
          model: 'claude-sonnet-4-5',
          client: MockClient.streaming(
            (req, body) async =>
                http.StreamedResponse(Stream.value(utf8.encode(payload)), 200),
          ),
        );

        final events = await provider
            .streamChat(messages: [], tools: const [_ProtocolEchoTool()])
            .toList();
        final error = events.whereType<ErrorEvent>().single;
        expect(error.error, 'Anthropic 响应流提前结束，未执行工具调用。');
        expect(error.transient, isTrue);
        expect(events.whereType<ToolCallEvent>(), isEmpty);
      }
    });

    test('Cloudflare 524 HTML 错误页被净化为精炼提示且标记为瞬态可重试', () async {
      const cfHtml =
          '<!DOCTYPE html><html><head><title>api.example.com | 524: A timeout occurred</title></head><body><h1>A timeout occurred</h1></body></html>';
      final provider = OpenAiCompatibleProvider(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'test-key',
        model: 'gpt-4o',
        client: MockClient.streaming((request, _) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(utf8.encode(cfHtml)),
            524,
            headers: const {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      final err = events.whereType<ErrorEvent>().single;
      expect(err.transient, isTrue);
      expect(err.error, contains('Cloudflare 524'));
      expect(err.error, contains('524: A timeout occurred'));
      expect(err.error, isNot(contains('<html')));
    });
  });

  group('Google Interactions 自由字典 Object Schema 双向适配', () {
    test('将 run_pipeline 等工具中无 properties 的裸 object 改写为 JSON 字符串并保留固定子对象', () {
      final pipeline = RunPipelineTool(registry: ToolRegistry());
      const addedDynamic = MidConversationToolSpec(
        name: 'anysearch',
        description: 'Search',
        parameters: {
          'type': 'object',
          'properties': {
            'action': {'type': 'string'},
            'params': {'type': 'object', 'description': '垂直域附加参数'},
          },
          'required': ['action'],
        },
      );

      final body = GoogleInteractionsProvider.buildRequestBody(
        modelId: 'gemini-4-argon',
        reasoning: true,
        thinkingEffort: 'medium',
        promptToolUse: false,
        tools: [pipeline],
        messages: [
          AgentMessage(id: 'u1', role: AgentRole.user, content: '开始'),
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            toolCalls: const [
              ToolCall(
                id: 'call_1',
                name: 'run_pipeline',
                arguments: {
                  'vars': {'tag': 'white_thighhighs'},
                  'steps': [
                    {
                      'id': 'check',
                      'tool': 'danbooru_tags',
                      'args': {'action': 'local', 'query': '白丝'},
                      'filter': {'max_lines': 5},
                    },
                  ],
                },
              ),
            ],
          ),
          AgentMessage(
            id: 't1',
            role: AgentRole.tool,
            toolCallId: 'call_1',
            toolName: 'run_pipeline',
            content: '[check] ok',
          ),
          AgentMessage(id: 'a2', role: AgentRole.assistant, content: '已查完'),
          AgentMessage(
            id: 'sys_mount',
            role: AgentRole.system,
            content: '',
            addedTools: const [addedDynamic],
          ),
          AgentMessage(id: 'u2', role: AgentRole.user, content: '再搜一下'),
        ],
      );

      final topTool =
          (body['tools'] as List<dynamic>).single as Map<String, dynamic>;
      final topParams = topTool['parameters'] as Map<String, dynamic>;
      expect(topParams['type'], 'object');
      final props = topParams['properties'] as Map<String, dynamic>;
      final varsSchema = props['vars'] as Map<String, dynamic>;
      expect(varsSchema['type'], 'string');
      expect(varsSchema['description'] as String, contains('JSON 对象字符串'));

      final stepProps =
          ((props['steps'] as Map<String, dynamic>)['items']
                  as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      final argsSchema = stepProps['args'] as Map<String, dynamic>;
      expect(argsSchema['type'], 'string');
      expect(argsSchema['description'] as String, contains('JSON 对象字符串'));
      // 有显式 properties 的子对象保持 object 不变
      final filterSchema = stepProps['filter'] as Map<String, dynamic>;
      expect(filterSchema['type'], 'object');
      expect((filterSchema['properties'] as Map).isNotEmpty, isTrue);

      // 历史 function_call 回放时，自由字典字段重新编码为 JSON 字符串以匹配声明类型
      final input = body['input'] as List<dynamic>;
      final replayedCall = input.whereType<Map<String, dynamic>>().firstWhere(
        (s) => s['type'] == 'function_call',
      );
      final replayedArgs = replayedCall['arguments'] as Map<String, dynamic>;
      expect(replayedArgs['vars'], '{"tag":"white_thighhighs"}');
      final replayedStep =
          (replayedArgs['steps'] as List<dynamic>).single
              as Map<String, dynamic>;
      expect(replayedStep['args'], '{"action":"local","query":"白丝"}');
      expect(replayedStep['filter'], {'max_lines': 5});

      // 中段 system_input.added_tools 同样走 Schema 适配
      final sysStep = input.whereType<Map<String, dynamic>>().firstWhere(
        (s) => s['type'] == 'system_input',
      );
      final addedTool =
          (sysStep['added_tools'] as List<dynamic>).single
              as Map<String, dynamic>;
      final addedProps =
          (addedTool['parameters'] as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      expect((addedProps['params'] as Map<String, dynamic>)['type'], 'string');
    });

    test('流式响应返回的 JSON 字符串参数自动解码还原为标准 Map 对象', () async {
      final pipeline = RunPipelineTool(registry: ToolRegistry());
      final ssePayload = [
        'event: step.start',
        'data: ${jsonEncode({
          'event_type': 'step.start',
          'index': 0,
          'step': {'type': 'function_call', 'id': 'fc_pipe_1', 'name': 'run_pipeline'},
        })}',
        '',
        'event: step.delta',
        'data: ${jsonEncode({
          'event_type': 'step.delta',
          'index': 0,
          'delta': {
            'type': 'function_call',
            'id': 'fc_pipe_1',
            'name': 'run_pipeline',
            'arguments': {
              'vars': '{"subject":"1girl"}',
              'steps': [
                {'id': 'lib', 'tool': 'prompt_library', 'args': '{"action":"search","category":"角色"}'},
                {'id': 'tags', 'tool': 'danbooru_tags', 'args': '{"action":"local","query":"白丝"}'},
              ],
            },
          },
        })}',
        '',
        'event: step.stop',
        'data: ${jsonEncode({'event_type': 'step.stop', 'index': 0})}',
        '',
        'event: interaction.completed',
        'data: ${jsonEncode({
          'event_type': 'interaction.completed',
          'interaction': {'status': 'completed'},
        })}',
        '',
      ].join('\n');

      final provider = GoogleInteractionsProvider(
        apiKey: 'test-key',
        modelId: 'gemini-4-argon',
        client: MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            Stream.value(utf8.encode(ssePayload)),
            200,
            headers: const {'content-type': 'text/event-stream'},
          );
        }),
      );

      final events = await provider
          .streamChat(
            messages: [
              AgentMessage(id: 'u1', role: AgentRole.user, content: '查词库'),
            ],
            tools: [pipeline],
          )
          .toList();

      final call = events.whereType<ToolCallEvent>().single.toolCall;
      expect(call.name, 'run_pipeline');
      expect(call.arguments['vars'], {'subject': '1girl'});
      final steps = call.arguments['steps'] as List<dynamic>;
      expect((steps[0] as Map<String, dynamic>)['args'], {
        'action': 'search',
        'category': '角色',
      });
      expect((steps[1] as Map<String, dynamic>)['args'], {
        'action': 'local',
        'query': '白丝',
      });
    });
  });

  group('Chat Completions 非 SSE 回退与内联 SSE 错误帧', () {
    test('HTTP 200 非 SSE 纯 JSON 错误体发出 ErrorEvent 并保留瞬态标记', () async {
      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(
              utf8.encode(
                jsonEncode({
                  'error': {
                    'message': 'Rate limit exceeded for requests',
                    'type': 'rate_limit_error',
                    'code': '429',
                  },
                }),
              ),
            ),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      final err = events.whereType<ErrorEvent>().single;
      expect(err.error, contains('Rate limit exceeded'));
      expect(err.transient, isTrue);
    });

    test('HTTP 200 非 SSE 完整 JSON 响应回退到非流式解析并输出正文与用量', () async {
      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(
              utf8.encode(
                jsonEncode({
                  'choices': [
                    {
                      'message': {'role': 'assistant', 'content': '完整回复'},
                      'finish_reason': 'stop',
                    },
                  ],
                  'usage': {'prompt_tokens': 12, 'completion_tokens': 5},
                }),
              ),
            ),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      expect(events.whereType<ErrorEvent>(), isEmpty);
      expect(_contents(events), ['完整回复']);
      expect(events.whereType<UsageEvent>().single.usage.total, 17);
    });

    test('HTTP 200 完全空响应不发出 ErrorEvent（交由空响应重试策略处理）', () async {
      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(const Stream.empty(), 200);
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      expect(events, isEmpty);
    });

    test('首帧 SSE 内联 json error 发出 ErrorEvent 且支持上下文超窗与限流分类', () async {
      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(
              utf8.encode(
                'data: ${jsonEncode({
                  'error': {'message': 'maximum context length exceeded', 'type': 'invalid_request_error', 'code': 'context_length_exceeded'},
                })}\n\n',
              ),
            ),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      final err = events.whereType<ErrorEvent>().single;
      expect(err.error, contains('maximum context length exceeded'));
      expect(err.transient, isFalse);
    });

    test('event: error 顶层 message 帧发出 ErrorEvent 并识别瞬态错误', () async {
      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(
              utf8.encode(
                'event: error\n'
                'data: ${jsonEncode({'message': 'upstream overloaded', 'type': 'overloaded_error', 'code': '503'})}\n\n',
              ),
            ),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      final err = events.whereType<ErrorEvent>().single;
      expect(err.error, 'upstream overloaded');
      expect(err.transient, isTrue);
    });

    test('流中段出现内联 SSE error 时中止收尾（不发射半截工具调用）但仍入账已记录 usage', () async {
      final sseBody = [
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {
                'content': '半截文本',
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'call_mid',
                    'function': {'name': 'echo_protocol', 'arguments': '{"text":"hi"}'},
                  },
                ],
              },
            },
          ],
          'usage': {'prompt_tokens': 30, 'completion_tokens': 10},
        })}',
        'data: ${jsonEncode({
          'error': {'message': 'server overloaded mid-stream', 'type': 'overloaded_error', 'code': '503'},
        })}',
        'data: [DONE]',
      ].join('\n');

      final provider = _provider(
        MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(utf8.encode('$sseBody\n')),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [_ProtocolEchoTool()])
          .toList();
      expect(_contents(events), ['半截文本']);
      expect(events.whereType<ToolCallEvent>(), isEmpty);
      final err = events.whereType<ErrorEvent>().single;
      expect(err.error, 'server overloaded mid-stream');
      expect(err.transient, isTrue);
      expect(events.whereType<UsageEvent>().single.usage.total, 40);
    });
  });

  group('Google Interactions 流截断与非 SSE 容错', () {
    test('缺少 interaction.completed 的中段文本 EOF 发出可重试 ErrorEvent', () async {
      final sse =
          'event: content.delta\n'
          'data: ${jsonEncode({
            'index': 0,
            'delta': {'type': 'text', 'text': '半截回复'},
          })}\n\n';
      final provider = GoogleInteractionsProvider(
        apiKey: 'test-key',
        client: MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(utf8.encode(sse)),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [])
          .toList();
      expect(_contents(events), ['半截回复']);
      final err = events.whereType<ErrorEvent>().single;
      expect(err.transient, isTrue);
    });

    test('缺少 interaction.completed 的半截工具调用 EOF 不发射 ToolCallEvent', () async {
      final sse =
          'event: interaction.start\n'
          'data: {"event_type":"interaction.start","interaction":{"status":"in_progress"}}\n\n'
          'event: content.start\n'
          'data: ${jsonEncode({
            'index': 0,
            'content': {'type': 'function_call', 'id': 'call_1', 'name': 'echo_protocol'},
          })}\n\n'
          'event: content.delta\n'
          'data: ${jsonEncode({
            'index': 0,
            'delta': {
              'type': 'function_call',
              'arguments': {'text': 'hi'},
            },
          })}\n\n';
      final provider = GoogleInteractionsProvider(
        apiKey: 'test-key',
        client: MockClient.streaming((req, body) async {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(utf8.encode(sse)),
            200,
          );
        }),
      );

      final events = await provider
          .streamChat(messages: const [], tools: const [_ProtocolEchoTool()])
          .toList();
      expect(events.whereType<ToolCallEvent>(), isEmpty);
      final err = events.whereType<ErrorEvent>().single;
      expect(err.transient, isTrue);
    });

    test('非 SSE 畸形 JSON 或非对象 JSON 回退发出可重试 ErrorEvent', () async {
      for (final payload in ['{bad json', '[1, 2, 3]']) {
        final provider = GoogleInteractionsProvider(
          apiKey: 'test-key',
          client: MockClient.streaming((req, body) async {
            return http.StreamedResponse(
              http.ByteStream.fromBytes(utf8.encode(payload)),
              200,
            );
          }),
        );
        final events = await provider
            .streamChat(messages: const [], tools: const [])
            .toList();
        final err = events.whereType<ErrorEvent>().single;
        expect(err.transient, isTrue);
      }
    });
  });
}

class _SimpleTestTool extends AgentTool {
  const _SimpleTestTool({
    required super.name,
    required super.description,
    required super.parameters,
  }) : super(label: name);

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(toolCallId: toolCallId, content: 'ok');
}
