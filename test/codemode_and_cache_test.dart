import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_client.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_manager.dart';
import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/openai_provider.dart';
import 'package:novelai_harness/core/harness/providers/prompt_cache_policy.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/context_memory_tool.dart';
import 'package:novelai_harness/core/harness/tools/describe_tools_tool.dart';
import 'package:novelai_harness/core/harness/tools/load_skill_tool.dart';
import 'package:novelai_harness/core/harness/tools/pipeline_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_aliases.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/tools/character_prompt_tools.dart';

import 'helpers/fake_agent_harness.dart' show MockLlmProvider;

class _DummyTagSearchTool extends AgentTool {
  _DummyTagSearchTool()
    : super(
        name: 'danbooru_search_tags',
        label: 'Danbooru 语义搜词',
        description: 'search tags',
        parameters: const {
          'type': 'object',
          'properties': {
            'query': {'type': 'string'},
          },
          'required': ['query'],
        },
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    return ToolResult(
      toolCallId: toolCallId,
      content:
          '语义搜词 "${args['query']}" 结果：\n'
          '- silver_hair (银发) [热度: 100k]\n'
          '- moonlit_night (月夜) [热度: 20k]\n'
          '- extra_noise (噪音)',
    );
  }
}

class _DummyCaptureTool extends AgentTool {
  Map<String, dynamic>? lastArgs;
  final String? returnImage;

  _DummyCaptureTool({
    required super.name,
    required super.label,
    this.returnImage,
  }) : super(
         description: 'capture args',
         parameters: const {
           'type': 'object',
           'properties': {
             'prompt': {'type': 'string'},
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    lastArgs = args;
    return ToolResult(
      toolCallId: toolCallId,
      content: 'captured: ${args['prompt'] ?? 'ok'}',
      imageBase64: returnImage,
    );
  }
}

void main() {
  group('RunPipelineTool & DescribeToolsTool', () {
    test(
      'pipeline chains vars.join, @step.tags, filters, and enforces whitelist',
      () async {
        final searchTool = _DummyTagSearchTool();
        final updateTool = _DummyCaptureTool(
          name: 'update_studio_parameters',
          label: '修改参数',
        );
        final blockedTool = _DummyCaptureTool(
          name: 'novelai_upscale',
          label: '图像放大',
        );
        final registry = ToolRegistry()
          ..registerAll([searchTool, updateTool, blockedTool]);
        final pipeline = RunPipelineTool(
          registry: registry,
          isToolAllowed: (name) => name != 'novelai_upscale',
        );
        registry.register(pipeline);

        // 1. 合法编排：搜词 -> silent 过滤 -> vars.join 拼装 -> 写入工作台
        final result = await pipeline.execute('call_1', {
          'vars': {
            'subject': ['1girl', 'solo'],
          },
          'steps': [
            {
              'id': 'search',
              'tool': 'danbooru_search_tags',
              'args': {'query': 'silver hair'},
              'filter': {'max_lines': 3, 'silent': true},
            },
            {
              'id': 'skipped',
              'tool': 'update_studio_parameters',
              'when': false,
              'args': {'prompt': 'should_not_run'},
            },
            {
              'id': 'apply',
              'tool': 'update_studio_parameters',
              'args': {
                'prompt': {
                  'join': [', ', '@vars.subject', '@search.tags'],
                },
              },
            },
          ],
          'return_steps': ['last'],
        });

        expect(result.isError, isFalse);
        expect(
          updateTool.lastArgs?['prompt'],
          '1girl, solo, silver_hair, moonlit_night',
        );
        expect(result.content, contains('[apply] update_studio_parameters:'));
        expect(result.content, isNot(contains('extra_noise')));

        // 2. 越权拒绝
        final denied = await pipeline.execute('call_2', {
          'steps': [
            {'tool': 'novelai_upscale', 'args': <String, dynamic>{}},
          ],
        });
        expect(denied.isError, isTrue);
        expect(denied.content, contains('未在当前预设中启用'));

        // 3. 禁止递归调用 run_pipeline
        final recursive = await pipeline.execute('call_3', {
          'steps': [
            {
              'tool': 'run_pipeline',
              'args': {'steps': <Map<String, dynamic>>[]},
            },
          ],
        });
        expect(recursive.isError, isTrue);
        expect(recursive.content, contains('不允许递归'));
      },
    );

    test('pipeline preserves returned image from inner step', () async {
      final imgTool = _DummyCaptureTool(
        name: 'view_canvas_image',
        label: '查看画板图片',
        returnImage: 'base64_img_data',
      );
      final registry = ToolRegistry()..register(imgTool);
      final pipeline = RunPipelineTool(registry: registry);

      final result = await pipeline.execute('img_call', {
        'steps': [
          {
            'id': 'view',
            'tool': 'view_canvas_image',
            'args': <String, dynamic>{},
          },
        ],
      });
      expect(result.isError, isFalse);
      expect(result.imageBase64, 'base64_img_data');
    });

    test('pipeline accepts JSON-encoded string vars and step args', () async {
      final searchTool = _DummyTagSearchTool();
      final updateTool = _DummyCaptureTool(
        name: 'update_studio_parameters',
        label: '修改参数',
      );
      final registry = ToolRegistry()..registerAll([searchTool, updateTool]);
      final pipeline = RunPipelineTool(registry: registry);

      final result = await pipeline.execute('json_str_call', {
        'vars': '{"subject":"1girl"}',
        'steps': [
          {
            'id': 'search',
            'tool': 'danbooru_search_tags',
            'args': '{"query":"silver hair"}',
          },
          {
            'id': 'apply',
            'tool': 'update_studio_parameters',
            'args': '{"prompt":{"join":[", ","@vars.subject","@search.tags"]}}',
          },
        ],
      });

      expect(result.isError, isFalse);
      expect(
        updateTool.lastArgs?['prompt'],
        '1girl, silver_hair, moonlit_night, extra_noise',
      );

      final invalid = await pipeline.execute('bad_json_call', {
        'steps': [
          {'id': 'bad', 'tool': 'danbooru_search_tags', 'args': '{invalid'},
        ],
      });
      expect(invalid.isError, isTrue);
      expect(invalid.content, contains('JSON 对象字符串'));
    });

    test('describe_tools returns only allowed tool schemas', () async {
      final registry = ToolRegistry()
        ..registerAll([
          _DummyTagSearchTool(),
          _DummyCaptureTool(name: 'novelai_upscale', label: '图像放大'),
        ]);
      final describe = DescribeToolsTool(
        registry: registry,
        isToolAllowed: (name) => name == 'danbooru_search_tags',
      );

      final res = await describe.execute('d1', {
        'names': ['danbooru_search_tags', 'novelai_upscale'],
      });
      expect(res.isError, isFalse);
      expect(res.content, contains('danbooru_search_tags'));
      expect(res.content, contains('未找到或未启用的工具：novelai_upscale'));

      // 纯匹配时返回 JSON 对象而非裸数组，避免网关映射到 Gemini Struct 时报 cannot start list
      final pure = await describe.execute('d2', {
        'names': ['danbooru_search_tags'],
      });
      final decoded = jsonDecode(pure.content);
      expect(decoded, isA<Map<String, dynamic>>());
      expect((decoded as Map<String, dynamic>)['tools'], isA<List<Object?>>());
    });
  });

  group('AgentHarness Dual-Track Compact Surface & Cache Stability', () {
    test(
      'compactToolSurface sends only primary tools while secondary tools stay indexed and runnable via run_pipeline',
      () async {
        final registry = ToolRegistry();
        final updateTool = _DummyCaptureTool(
          name: 'update_studio_parameters',
          label: '修改参数',
        );
        final searchTool = _DummyTagSearchTool();
        registry.registerAll([updateTool, searchTool]);

        late AgentHarness harness;
        final sentToolNames = <List<String>>[];
        String? capturedSystem;
        var turn = 0;
        final provider = MockLlmProvider((messages, tools) {
          turn++;
          capturedSystem = messages.first.content;
          sentToolNames.add(tools.map((t) => t.name).toList());
          if (turn == 1) {
            return [
              ToolCallEvent(
                const ToolCall(
                  id: 'p1',
                  name: 'run_pipeline',
                  arguments: {
                    'steps': [
                      {
                        'id': 's',
                        'tool': 'danbooru_search_tags',
                        'args': {'query': 'silver hair'},
                      },
                      {
                        'id': 'u',
                        'tool': 'update_studio_parameters',
                        'args': {'prompt': '@s.tags'},
                      },
                    ],
                  },
                ),
              ),
            ];
          }
          return [ContentDeltaEvent('已完成同步。')];
        });

        harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: const AgentPreset(
            id: 'compact-test',
            name: 'Compact',
            description: '',
            systemPrompt: 'base system',
            enabledToolNames: [
              'update_studio_parameters',
              'danbooru_search_tags',
              'run_pipeline',
              'describe_tools',
            ],
          ),
        )..compactToolSurface = true;

        registry.register(
          RunPipelineTool(
            registry: registry,
            isToolAllowed: harness.isToolExecutionAllowed,
          ),
        );
        registry.register(
          DescribeToolsTool(
            registry: registry,
            isToolAllowed: harness.isToolExecutionAllowed,
          ),
        );

        await harness.send('画银发少女').toList();

        expect(sentToolNames, hasLength(2));
        expect(
          sentToolNames[0],
          unorderedEquals([
            'update_studio_parameters',
            'run_pipeline',
            'describe_tools',
          ]),
        );
        expect(sentToolNames[1], equals(sentToolNames[0]));
        expect(capturedSystem, contains('<secondary_tools>'));
        expect(
          capturedSystem,
          contains('danbooru_search_tags(query): Danbooru 语义搜词'),
        );
        expect(
          updateTool.lastArgs?['prompt'],
          'silver_hair, moonlit_night, extra_noise',
        );
        harness.dispose();
      },
    );

    test(
      'context_memory notes stay in-place in active window and freeze into compaction_summary after compaction',
      () async {
        final capturedBatches = <List<AgentMessage>>[];
        var turn = 0;
        final h = AgentHarness(
          tools: ToolRegistry(),
          provider: MockLlmProvider((messages, _) {
            turn++;
            capturedBatches.add(messages);
            if (messages.first.id == 'summarization_system') {
              return [ContentDeltaEvent('摘要内容')];
            }
            if (turn == 1) {
              return [
                ToolCallEvent(
                  const ToolCall(
                    id: 'cm_1',
                    name: 'context_memory',
                    arguments: {'action': 'add_note', 'text': '角色保持短发'},
                  ),
                ),
              ];
            }
            return [ContentDeltaEvent('ok ' * 20)];
          }),
        );
        h.tools.register(ContextMemoryTool(h));
        h.restoreMessages([
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'first user'),
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            content: 'first assistant',
          ),
        ]);

        await h.send('second user').toList();
        // 未压缩阶段：绝不向末尾追加会跨轮瞬移的 context_notes 消息，笔记随 ToolResult 原位保留
        final lastUncompacted = capturedBatches.last;
        expect(lastUncompacted.any((m) => m.id == 'context_notes'), isFalse);
        expect(
          lastUncompacted.any(
            (m) => m.role == AgentRole.tool && m.content.contains('角色保持短发'),
          ),
          isTrue,
        );

        await h.send('third user').toList();
        final nextTurn = capturedBatches.last;
        expect(nextTurn.any((m) => m.id == 'context_notes'), isFalse);
        // 历史前缀（含 ToolResult）位置保持字节级稳定
        for (var i = 0; i < lastUncompacted.length; i++) {
          expect(nextTurn[i].id, lastUncompacted[i].id);
          expect(nextTurn[i].content, lastUncompacted[i].content);
        }

        // 压缩后：活跃笔记被固化入头部 compaction_summary，不因压缩丢失
        await h.compactContext(force: true);
        await h.send('fourth user').toList();
        final compactedBatch = capturedBatches.last;
        final summaryMsg = compactedBatch.firstWhere(
          (m) => m.id == 'compaction_summary',
        );
        expect(summaryMsg.content, contains('角色保持短发'));
        expect(compactedBatch.any((m) => m.id == 'context_notes'), isFalse);
        h.dispose();
      },
    );
  });

  group('Provider Cache & Safety Filter Improvements', () {
    test(
      'PromptCachePolicy auto enables anthropic mode for api.anthropic.com',
      () {
        final policy = PromptCachePolicy(
          config: const LlmCacheConfig(),
          endpoint: Uri.parse('https://api.anthropic.com/v1/messages'),
          model: 'claude-sonnet-4',
        );
        expect(policy.mode, LlmCacheMode.anthropic);
      },
    );

    test(
      'OpenAiCompatibleProvider applies cache hints when streaming is false and detects content_filter without 3x retry',
      () async {
        late Map<String, dynamic> capturedBody;
        var calls = 0;
        final provider = OpenAiCompatibleProvider(
          baseUrl: 'https://api.openai.com/v1',
          apiKey: 'test-key',
          model: 'gpt-test',
          streaming: false,
          client: MockClient.streaming((req, stream) async {
            calls++;
            capturedBody =
                jsonDecode(utf8.decode(await stream.toBytes()))
                    as Map<String, dynamic>;
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  jsonEncode({
                    'choices': [
                      {
                        'finish_reason': 'content_filter',
                        'message': {'role': 'assistant', 'content': ''},
                      },
                    ],
                  }),
                ),
              ),
              200,
            );
          }),
        );

        final h = AgentHarness(
          tools: ToolRegistry(),
          provider: provider,
          retryBaseDelay: Duration.zero,
        );
        final events = await h.send('hello').toList();
        expect(capturedBody['prompt_cache_key'], isNull); // no recorder -> null
        expect(capturedBody.containsKey('stream_options'), isFalse);
        expect(calls, 1);
        expect(
          events.whereType<ErrorEvent>().single.error,
          contains('content_filter'),
        );
        h.dispose();

        // Also verify prompt_cache_key is sent on non-streaming when provided
        final eventsDirect = await provider
            .streamChat(messages: [], tools: [], promptCacheKey: 'sess-1')
            .toList();
        expect(capturedBody['prompt_cache_key'], 'sess-1');
        expect(eventsDirect.whereType<ErrorEvent>(), hasLength(1));
      },
    );

    test(
      'OpenAiCompatibleProvider streaming content_filter emits non-transient error',
      () async {
        var calls = 0;
        final provider = OpenAiCompatibleProvider(
          baseUrl: 'https://proxy.example/v1',
          apiKey: 'test-key',
          model: 'gemini-test',
          client: MockClient.streaming((req, stream) async {
            calls++;
            final sse =
                'data: ${jsonEncode({
                  'choices': [
                    {'delta': <String, dynamic>{}, 'finish_reason': 'content_filter'},
                  ],
                  'usage': {'prompt_tokens': 50, 'completion_tokens': 0},
                })}\n\n'
                'data: [DONE]\n\n';
            return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
          }),
        );
        final h = AgentHarness(
          tools: ToolRegistry(),
          provider: provider,
          retryBaseDelay: Duration.zero,
        );
        final events = await h.send('test').toList();
        expect(calls, 1);
        expect(
          events.whereType<ErrorEvent>().single.error,
          contains('content_filter'),
        );
        expect(events.whereType<UsageEvent>().single.usage.input, 50);
        h.dispose();
      },
    );

    test(
      'GoogleInteractionsProvider passes temperature, drops foreign affinity headers on official host, and surfaces incomplete SSE status',
      () async {
        late Map<String, dynamic> capturedBody;
        late Map<String, String> capturedHeaders;
        var calls = 0;

        final provider = GoogleInteractionsProvider(
          apiKey: 'goog-key',
          modelId: 'gemini-4-hydrogen',
          cacheConfig: const LlmCacheConfig(affinity: LlmCacheAffinity.openai),
          client: MockClient.streaming((req, stream) async {
            calls++;
            capturedHeaders = req.headers;
            capturedBody =
                jsonDecode(utf8.decode(await stream.toBytes()))
                    as Map<String, dynamic>;
            final sse =
                'event: interaction.completed\n'
                'data: ${jsonEncode({
                  'interaction': {
                    'status': 'incomplete',
                    'incomplete_reason': 'SAFETY',
                    'usage': {'total_input_tokens': 80, 'total_output_tokens': 0},
                  },
                })}\n\n';
            return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
          }),
        );

        final h = AgentHarness(
          tools: ToolRegistry(),
          provider: provider,
          retryBaseDelay: Duration.zero,
        );
        final events = await h.send('test', temperature: 0.9).toList();
        expect(capturedBody['generation_config']['temperature'], 0.9);
        expect(capturedHeaders.containsKey('session_id'), isFalse);
        expect(calls, 1);
        expect(events.whereType<ErrorEvent>().single.error, contains('SAFETY'));
        expect(events.whereType<UsageEvent>().single.usage.input, 80);
        h.dispose();
      },
    );

    test(
      'character prompt tools notify onCustomPositionUsed when coordinates are passed',
      () async {
        var characters = <NaiCharacterPrompt>[];
        var customCoordsTriggered = 0;
        final add = NovelAiAddCharacterPromptTool(
          getCharacterPrompts: () => characters,
          updateCharacterPrompts: (value) => characters = value,
          onCustomPositionUsed: () => customCoordsTriggered++,
        );
        final res = await add.execute('c1', {
          'prompt': 'girl, blue hair',
          'position_x': 0.3,
          'position_y': 0.5,
        });
        expect(res.isError, isFalse);
        expect(customCoordsTriggered, 1);
        expect(res.content, contains('自定义定位'));
      },
    );

    test(
      'proxied Gemini model IDs attach thought_signature, clamp effort, and detect SAFETY/refusal across protocols',
      () async {
        // 1. OpenAI chat proxy with google/gemini-3-pro: clamps xhigh->high and replays dummy thought_signature
        late Map<String, dynamic> chatBody;
        var chatCalls = 0;
        final chatProxy = OpenAiCompatibleProvider(
          baseUrl: 'https://proxy.example/v1/chat/completions',
          apiKey: 'proxy-key',
          model: 'google/gemini-3-pro',
          reasoning: true,
          thinkingEffort: 'xhigh',
          client: MockClient.streaming((req, stream) async {
            chatCalls++;
            chatBody =
                jsonDecode(utf8.decode(await stream.toBytes()))
                    as Map<String, dynamic>;
            final sse =
                'data: ${jsonEncode({
                  'choices': [
                    {'delta': <String, dynamic>{}, 'finish_reason': 'SAFETY'},
                  ],
                })}\n\n'
                'data: [DONE]\n\n';
            return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
          }),
        );
        final chatEvents = await chatProxy
            .streamChat(
              messages: [
                AgentMessage(id: 'u1', role: AgentRole.user, content: 'hi'),
                AgentMessage(
                  id: 'a1',
                  role: AgentRole.assistant,
                  toolCalls: const [
                    ToolCall(id: 'call_1', name: 't', arguments: {}),
                  ],
                ),
                AgentMessage(
                  id: 't1',
                  role: AgentRole.tool,
                  toolCallId: 'call_1',
                  toolName: 't',
                  content: 'ok',
                ),
              ],
              tools: [],
            )
            .toList();
        expect(chatCalls, 1);
        expect(chatBody['reasoning_effort'], 'high');
        final replayedTc =
            (chatBody['messages'] as List)[1]['tool_calls'][0] as Map;
        expect(
          replayedTc['extra_content']['google']['thought_signature'],
          'skip_thought_signature_validator',
        );
        expect(
          chatEvents.whereType<ErrorEvent>().single.error,
          contains('SAFETY'),
        );

        // 2. OpenAI chat streaming delta.refusal is surfaced as non-transient error
        final refusalProxy = OpenAiCompatibleProvider(
          baseUrl: 'https://proxy.example/v1/chat/completions',
          apiKey: 'proxy-key',
          model: '[渠道]gemini-2.5-pro',
          client: MockClient.streaming((req, stream) async {
            final sse =
                'data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {'refusal': 'policy blocked'},
                      'finish_reason': 'stop',
                    },
                  ],
                })}\n\n'
                'data: [DONE]\n\n';
            return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
          }),
        );
        final hRefusal = AgentHarness(
          tools: ToolRegistry(),
          provider: refusalProxy,
          retryBaseDelay: Duration.zero,
        );
        final refusalEvents = await hRefusal.send('hi').toList();
        expect(
          refusalEvents.whereType<ErrorEvent>().single.error,
          contains('policy blocked'),
        );
        hRefusal.dispose();

        // 3. Anthropic /messages proxy surfaces message_delta stop_reason refusal without retries
        var anthropicCalls = 0;
        final anthropicProxy = OpenAiCompatibleProvider(
          baseUrl: 'https://proxy.example/v1/messages',
          apiKey: 'proxy-key',
          model: 'google/gemini-3-pro',
          client: MockClient.streaming((req, stream) async {
            anthropicCalls++;
            final sse =
                'event: message_start\n'
                'data: ${jsonEncode({'type': 'message_start', 'message': <String, dynamic>{}})}\n\n'
                'event: message_delta\n'
                'data: ${jsonEncode({
                  'type': 'message_delta',
                  'delta': {'stop_reason': 'refusal'},
                  'usage': {'input_tokens': 20, 'output_tokens': 0},
                })}\n\n'
                'event: message_stop\n'
                'data: ${jsonEncode({'type': 'message_stop'})}\n\n';
            return http.StreamedResponse(Stream.value(utf8.encode(sse)), 200);
          }),
        );
        final hAnthropic = AgentHarness(
          tools: ToolRegistry(),
          provider: anthropicProxy,
          retryBaseDelay: Duration.zero,
        );
        final anthropicEvents = await hAnthropic.send('hi').toList();
        expect(anthropicCalls, 1);
        expect(
          anthropicEvents.whereType<ErrorEvent>().single.error,
          contains('拒绝'),
        );
        hAnthropic.dispose();
      },
    );
  });

  group('MCP protocol and CodeMode integration', () {
    test(
      'parseMcpServersJson parses standard mcpServers format and round-trips',
      () {
        const raw = '''
      {
        "mcpServers": {
          "context7": {
            "url": "https://mcp.context7.com/mcp",
            "headers": {"Authorization": "Bearer secret"}
          },
          "local-fs": {
            "command": "npx",
            "args": ["-y", "@modelcontextprotocol/server-filesystem", "D:/Work"],
            "env": {"NODE_ENV": "production"}
          }
        }
      }
      ''';
        final servers = McpServerConfig.parseMcpServersJson(raw);
        expect(servers, hasLength(2));
        expect(servers[0].id, 'context7');
        expect(servers[0].transport, McpTransportType.http);
        expect(servers[0].headers['Authorization'], 'Bearer secret');
        expect(servers[1].id, 'local-fs');
        expect(servers[1].transport, McpTransportType.stdio);
        expect(servers[1].args, hasLength(3));

        final encoded = McpServerConfig.encodeMcpServersJson(servers);
        final reparsed = McpServerConfig.parseMcpServersJson(encoded);
        expect(reparsed.map((s) => s.id), ['context7', 'local-fs']);
      },
    );

    test(
      'HttpMcpClient handles Streamable HTTP JSON, SSE and Mcp-Session-Id',
      () async {
        String? capturedSessionHeader;
        final mockClient = MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final method = body['method'] as String;
          final id = body['id'];
          if (method == 'initialize') {
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': {'protocolVersion': '2025-03-26'},
              }),
              200,
              headers: {
                'content-type': 'application/json',
                'mcp-session-id': 'sess_123',
              },
            );
          }
          if (method == 'notifications/initialized') {
            return http.Response('', 202);
          }
          capturedSessionHeader = req.headers['Mcp-Session-Id'];
          if (method == 'tools/list') {
            // 模拟 text/event-stream SSE 响应
            final sse =
                'event: message\n'
                'data: ${jsonEncode({
                  'jsonrpc': '2.0',
                  'id': id,
                  'result': {
                    'tools': [
                      {
                        'name': 'search_docs',
                        'description': 'Search documentation',
                        'inputSchema': {
                          'type': 'object',
                          'properties': {
                            'q': {'type': 'string'},
                          },
                          'required': ['q'],
                        },
                      },
                    ],
                  },
                })}\n\n';
            return http.Response(
              sse,
              200,
              headers: {'content-type': 'text/event-stream'},
            );
          }
          if (method == 'tools/call') {
            return http.Response(
              jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': {
                  'content': [
                    {'type': 'text', 'text': 'doc result: flutter'},
                  ],
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('not found', 404);
        });

        final client = HttpMcpClient(
          config: const McpServerConfig(
            id: 'docs',
            name: 'Docs MCP',
            transport: McpTransportType.http,
            url: 'https://example.com/mcp',
          ),
          client: mockClient,
        );

        final tools = await client.listTools();
        expect(capturedSessionHeader, 'sess_123');
        expect(tools, hasLength(1));
        expect(tools.single.exposedName, 'mcp_docs_search_docs');

        final callResult = await client.callTool('search_docs', {
          'q': 'flutter',
        });
        expect(callResult.isError, isFalse);
        expect(callResult.text, 'doc result: flutter');
        await client.close();
      },
    );

    test(
      'MCP tools stay in CodeMode secondary surface and execute via run_pipeline',
      () async {
        final registry = ToolRegistry();
        final mcpTool = McpAgentTool(
          descriptor: const McpToolDescriptor(
            serverId: 'docs',
            serverName: 'Docs',
            originalName: 'lookup',
            exposedName: 'mcp_docs_lookup',
            description: 'Lookup reference docs',
            inputSchema: {
              'type': 'object',
              'properties': {
                'topic': {'type': 'string'},
              },
              'required': ['topic'],
            },
          ),
          invoke: (args) async =>
              McpCallResult(text: 'found: ${args['topic']}'),
        );
        registry.register(mcpTool);

        final sentTopLevelTools = <List<String>>[];
        String? capturedSystem;
        var turn = 0;
        final provider = MockLlmProvider((messages, tools) {
          turn++;
          capturedSystem = messages.first.content;
          sentTopLevelTools.add(tools.map((t) => t.name).toList());
          if (turn == 1) {
            return [
              ToolCallEvent(
                const ToolCall(
                  id: 'mcp_pipe',
                  name: 'run_pipeline',
                  arguments: {
                    'steps': [
                      {
                        'id': 'doc',
                        'tool': 'mcp_docs_lookup',
                        'args': {'topic': 'lighting'},
                      },
                    ],
                  },
                ),
              ),
            ];
          }
          return [ContentDeltaEvent('done')];
        });

        final harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: const AgentPreset(
            id: 'mcp-preset',
            name: 'MCP Test',
            description: '',
            systemPrompt: 'sys',
            enabledToolNames: ['run_pipeline', 'describe_tools'],
            allowMcpTools: true,
          ),
        )..compactToolSurface = true;

        registry.register(
          RunPipelineTool(
            registry: registry,
            isToolAllowed: harness.isToolExecutionAllowed,
          ),
        );
        registry.register(
          DescribeToolsTool(
            registry: registry,
            isToolAllowed: harness.isToolExecutionAllowed,
          ),
        );

        final events = await harness.send('查光照文档').toList();
        expect(sentTopLevelTools.first, isNot(contains('mcp_docs_lookup')));
        expect(capturedSystem, contains('<secondary_tools>'));
        expect(capturedSystem, contains('mcp_docs_lookup(topic)'));
        final toolResult = events.whereType<ToolResultEvent>().single;
        expect(toolResult.result.isError, isFalse);
        expect(toolResult.result.content, contains('found: lighting'));

        // 关闭 allowMcpTools 时拒绝调用
        harness.setPreset(harness.currentPreset.copyWith(allowMcpTools: false));
        expect(harness.isToolExecutionAllowed('mcp_docs_lookup'), isFalse);
        harness.dispose();
      },
    );
  });

  group('Pipeline 每图路由、条件控制流与异常继续', () {
    test('多步 send_chat_image 与 view_canvas_image 保留各自路由并支持会话序列化往返', () async {
      final registry = ToolRegistry()
        ..register(
          _PipelineMediaTestTool(
            name: 'view_canvas_image',
            onExec: (id, args) async => ToolResult(
              toolCallId: id,
              content: 'canvas inspected',
              imageBase64: 'Y2FudmFz',
              imageMimeType: 'image/png',
              displayInChat: false,
              sendImageToLlm: true,
            ),
          ),
        )
        ..register(
          _PipelineMediaTestTool(
            name: 'send_chat_image',
            onExec: (id, args) async => ToolResult(
              toolCallId: id,
              content: 'sent ${args['label']}',
              images: [
                AgentMessageImage(
                  base64: args['b64'] as String,
                  mimeType: 'image/png',
                  caption: args['label'] as String,
                ),
              ],
              displayInChat: true,
              sendImageToLlm: false,
            ),
          ),
        );

      final pipeline = RunPipelineTool(registry: registry);

      // 1) 两次 send_chat_image 按顺序保留两张图，均 displayInChat=true, sendImageToLlm=false
      final twoChatRes = await pipeline.execute('p_two', {
        'steps': [
          {
            'id': 'c1',
            'tool': 'send_chat_image',
            'args': {'label': 'first', 'b64': 'Zmlyc3Q='},
          },
          {
            'id': 'c2',
            'tool': 'send_chat_image',
            'args': {'label': 'second', 'b64': 'c2Vjb25k'},
          },
        ],
      });
      expect(twoChatRes.isError, isFalse);
      expect(twoChatRes.images, hasLength(2));
      expect(twoChatRes.images[0].base64, 'Zmlyc3Q=');
      expect(twoChatRes.images[0].displayInChat, isTrue);
      expect(twoChatRes.images[0].sendImageToLlm, isFalse);
      expect(twoChatRes.images[1].base64, 'c2Vjb25k');
      expect(twoChatRes.images[1].displayInChat, isTrue);
      expect(twoChatRes.images[1].sendImageToLlm, isFalse);

      // 2) 混合 view_canvas_image + send_chat_image 各自独立路由
      final mixedRes = await pipeline.execute('p_mix', {
        'steps': [
          {
            'id': 'v1',
            'tool': 'view_canvas_image',
            'args': <String, dynamic>{},
          },
          {
            'id': 's1',
            'tool': 'send_chat_image',
            'args': {'label': 'final', 'b64': 'ZmluYWw='},
          },
        ],
      });
      expect(mixedRes.isError, isFalse);
      expect(mixedRes.images, hasLength(2));

      final msg = AgentMessage(
        id: 'tool_mix_1',
        role: AgentRole.tool,
        toolCallId: 'p_mix',
        toolName: 'run_pipeline',
        content: mixedRes.content,
        imageBase64: mixedRes.imageBase64,
        imageMimeType: mixedRes.imageMimeType,
        images: mixedRes.images,
        displayInChat: mixedRes.displayInChat,
        sendImageToLlm: mixedRes.sendImageToLlm,
      );
      expect(msg.hasChatDisplayImages, isTrue);
      expect(msg.chatDisplayImages.map((i) => i.base64), ['ZmluYWw=']);
      expect(msg.toolDetailImages.map((i) => i.base64), ['Y2FudmFz']);
      expect(msg.hasVisionImages, isTrue);
      expect(msg.visionToolImagePayloads().map((p) => p.base64), ['Y2FudmFz']);

      // 3) 会话序列化与反序列化往返保持每图路由标记（含旧版无每图字段日志兼容）
      final tempDir = await Directory.systemTemp.createTemp(
        'pipeline_media_routing_',
      );
      final service = SessionLogService();
      await service.init(baseDir: tempDir.path);
      try {
        service.recordMessage(msg);
        await service.flush();

        final snapshot = service.loadLatestSession();
        expect(snapshot, isNotNull);
        final restored = snapshot!.messages.single;
        expect(restored.chatDisplayImages.map((i) => i.base64), ['ZmluYWw=']);
        expect(restored.toolDetailImages.map((i) => i.base64), ['Y2FudmFz']);
        expect(restored.visionToolImagePayloads().map((p) => p.base64), [
          'Y2FudmFz',
        ]);

        // 4) 旧版无每图字段日志仍兼容回退到消息级标记
        final legacyDir = await Directory.systemTemp.createTemp(
          'pipeline_legacy_routing_',
        );
        try {
          final legacyFile = File(
            '${legacyDir.path}/2026-01-01T00-00-00-000Z_legacy_session.jsonl',
          );
          final legacyHeader = jsonEncode({
            'type': 'session',
            'version': 3,
            'id': 'legacy_session',
            'timestamp': DateTime.now().toIso8601String(),
          });
          final legacyEntry = jsonEncode({
            'type': 'message',
            'id': 'legacy_id',
            'parentId': null,
            'timestamp': DateTime.now().toIso8601String(),
            'message': {
              'role': 'toolResult',
              'toolCallId': 'legacy_1',
              'toolName': 'send_chat_image',
              'content': [
                {'type': 'text', 'text': 'legacy'},
                {'type': 'image', 'mimeType': 'image/png', 'data': 'bGVnYWN5'},
              ],
              'displayInChat': true,
              'sendImageToLlm': false,
              'isError': false,
            },
          });
          await legacyFile.writeAsString('$legacyHeader\n$legacyEntry\n');

          final legacyService = SessionLogService();
          await legacyService.init(baseDir: legacyDir.path);
          final snapshotWithLegacy = legacyService.loadLatestSession();
          expect(snapshotWithLegacy, isNotNull);
          final legacyRestored = snapshotWithLegacy!.messages.single;
          expect(legacyRestored.toolCallId, 'legacy_1');
          expect(legacyRestored.chatDisplayImages, hasLength(1));
          expect(legacyRestored.toolDetailImages, isEmpty);
          expect(legacyRestored.visionToolImagePayloads(), isEmpty);
          await legacyService.flush();
        } finally {
          if (legacyDir.existsSync()) {
            await legacyDir.delete(recursive: true);
          }
        }
      } finally {
        await service.flush();
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test(
      'when 表达式对未定义 @var 与 @missing.tags 判为 false，!@missing 判为 true',
      () async {
        final executed = <String>[];
        final registry = ToolRegistry()
          ..register(
            _PipelineMediaTestTool(
              name: 'record_step',
              onExec: (id, args) async {
                executed.add(args['name'] as String);
                return ToolResult(
                  toolCallId: id,
                  content: 'ok ${args['name']}',
                );
              },
            ),
          );
        final pipeline = RunPipelineTool(registry: registry);

        final res = await pipeline.execute('p_when', {
          'steps': [
            {
              'id': 's1',
              'tool': 'record_step',
              'when': '@missing',
              'args': {'name': 'should_skip_1'},
            },
            {
              'id': 's2',
              'tool': 'record_step',
              'when': '@missing.tags',
              'args': {'name': 'should_skip_2'},
            },
            {
              'id': 's3',
              'tool': 'record_step',
              'when': '!@missing',
              'args': {'name': 'should_run'},
            },
          ],
        });
        expect(res.isError, isFalse);
        expect(executed, ['should_run']);
      },
    );

    test('步骤抛出异常时遵守 continue_on_error，中止时保留前置步骤报告与已收集媒体', () async {
      final registry = ToolRegistry()
        ..register(
          _PipelineMediaTestTool(
            name: 'ok_media',
            onExec: (id, args) async => ToolResult(
              toolCallId: id,
              content: 'before boom',
              imageBase64: 'cHJpb3I=',
              displayInChat: true,
              sendImageToLlm: false,
            ),
          ),
        )
        ..register(
          _PipelineMediaTestTool(
            name: 'boom_tool',
            onExec: (id, args) async => throw StateError('exploded'),
          ),
        )
        ..register(
          _PipelineMediaTestTool(
            name: 'after_tool',
            onExec: (id, args) async =>
                ToolResult(toolCallId: id, content: 'after boom ok'),
          ),
        );
      final pipeline = RunPipelineTool(registry: registry);

      // continue_on_error: true -> 记录错误并继续后续步骤
      final contRes = await pipeline.execute('p_cont', {
        'steps': [
          {'id': 's1', 'tool': 'ok_media', 'args': <String, dynamic>{}},
          {
            'id': 's2',
            'tool': 'boom_tool',
            'continue_on_error': true,
            'args': <String, dynamic>{},
          },
          {'id': 's3', 'tool': 'after_tool', 'args': <String, dynamic>{}},
        ],
      });
      expect(contRes.isError, isFalse);
      expect(contRes.content, contains('before boom'));
      expect(contRes.content, contains('exploded'));
      expect(contRes.content, contains('after boom ok'));

      // continue_on_error: false -> 返回 isError: true，但保留前置步骤报告与媒体
      final stopRes = await pipeline.execute('p_stop', {
        'steps': [
          {'id': 's1', 'tool': 'ok_media', 'args': <String, dynamic>{}},
          {
            'id': 's2',
            'tool': 'boom_tool',
            'continue_on_error': false,
            'args': <String, dynamic>{},
          },
          {'id': 's3', 'tool': 'after_tool', 'args': <String, dynamic>{}},
        ],
      });
      expect(stopRes.isError, isTrue);
      expect(stopRes.content, contains('before boom'));
      expect(stopRes.content, contains('exploded'));
      expect(stopRes.content, isNot(contains('after boom ok')));
      expect(stopRes.imageBase64, 'cHJpb3I=');
      expect(stopRes.displayInChat, isTrue);
      expect(stopRes.sendImageToLlm, isFalse);
    });

    test('聚合图片附件时保留 sourceFilePath 等所有元数据', () async {
      final registry = ToolRegistry()
        ..register(
          _PipelineMediaTestTool(
            name: 'emit_media',
            onExec: (id, args) async => ToolResult(
              toolCallId: id,
              content: 'ok',
              displayInChat: true,
              sendImageToLlm: false,
              images: const [
                AgentMessageImage(
                  base64: 'cHJpb3I=',
                  mimeType: 'image/png',
                  fileName: 'frame.png',
                  caption: 'demo',
                  mediaKind: 'image',
                  sourceFilePath: '/workspace/output/demo.gif',
                ),
              ],
            ),
          ),
        );
      final pipeline = RunPipelineTool(registry: registry);
      final res = await pipeline.execute('p_media_path', {
        'steps': [
          {'id': 's1', 'tool': 'emit_media', 'args': <String, dynamic>{}},
        ],
      });
      expect(res.isError, isFalse);
      expect(res.images, hasLength(1));
      expect(res.images.single.sourceFilePath, '/workspace/output/demo.gif');
      expect(res.images.single.fileName, 'frame.png');
    });

    test('未定义的 {{...}} 与 NovelAI 强调语法 {{{...}}} 原样保留，已定义变量正常插值', () async {
      Map<String, dynamic>? capturedArgs;
      final registry = ToolRegistry()
        ..register(
          _PipelineMediaTestTool(
            name: 'search_step',
            onExec: (id, args) async =>
                ToolResult(toolCallId: id, content: '1girl, silver hair'),
          ),
        )
        ..register(
          _PipelineMediaTestTool(
            name: 'sink',
            onExec: (id, args) async {
              capturedArgs = Map<String, dynamic>.from(args);
              return ToolResult(toolCallId: id, content: 'ok');
            },
          ),
        );
      final pipeline = RunPipelineTool(registry: registry);
      final res = await pipeline.execute('p_interp', {
        'vars': {'subject': 'cyberpunk_girl'},
        'steps': [
          {'id': 'search', 'tool': 'search_step', 'args': <String, dynamic>{}},
          {
            'id': 's2',
            'tool': 'sink',
            'args': {
              'prompt':
                  '{{masterpiece}}, {{{best_quality}}}, {{{subject}}}, {{subject}}, {{vars.subject}}, {{search.tags}}, {{name}}, {{item.id}}, {{ unknown }}',
              'rawRef': '@unknown',
            },
          },
        ],
      });

      expect(res.isError, isFalse);
      expect(capturedArgs, isNotNull);
      expect(
        capturedArgs!['prompt'],
        '{{masterpiece}}, {{{best_quality}}}, {{{subject}}}, cyberpunk_girl, cyberpunk_girl, 1girl, silver hair, {{name}}, {{item.id}}, {{ unknown }}',
      );
      expect(capturedArgs!['rawRef'], '@unknown');
    });

    test(
      'unified legacy aliases resolve prompt_library and web_research across alias resolver, pipeline, and describe_tools',
      () async {
        expect(resolveLegacyToolAlias('set_prompt_library_preview'), (
          toolName: 'prompt_library',
          action: 'set_preview',
        ));
        expect(resolveLegacyToolAlias('web_search'), (
          toolName: 'web_research',
          action: 'search',
        ));
        expect(resolveLegacyToolAlias('get_search_domains'), (
          toolName: 'web_research',
          action: 'domains',
        ));
        expect(resolveLegacyToolAlias('web_extract'), (
          toolName: 'web_research',
          action: 'extract',
        ));

        final capturedActions = <String>[];
        final registry = ToolRegistry()
          ..register(
            _PipelineMediaTestTool(
              name: 'prompt_library',
              onExec: (id, args) async {
                capturedActions.add('prompt_library:${args['action']}');
                return ToolResult(toolCallId: id, content: 'ok');
              },
            ),
          )
          ..register(
            _PipelineMediaTestTool(
              name: 'web_research',
              onExec: (id, args) async {
                capturedActions.add('web_research:${args['action']}');
                return ToolResult(toolCallId: id, content: 'ok');
              },
            ),
          );

        final pipeline = RunPipelineTool(registry: registry);
        final pipeRes = await pipeline.execute('p_alias', {
          'steps': [
            {
              'id': 's1',
              'tool': 'set_prompt_library_preview',
              'args': <String, dynamic>{},
            },
            {
              'id': 's2',
              'tool': 'get_search_domains',
              'args': <String, dynamic>{},
            },
          ],
        });
        expect(pipeRes.isError, isFalse);
        expect(capturedActions, [
          'prompt_library:set_preview',
          'web_research:domains',
        ]);

        final describe = DescribeToolsTool(registry: registry);
        final descRes = await describe.execute('d_alias', {
          'names': ['search_prompt_library', 'web_extract'],
        });
        expect(descRes.isError, isFalse);
        expect(descRes.content, contains('prompt_library'));
        expect(descRes.content, contains('web_research'));
      },
    );

    test(
      'LoadSkillTool supports list_skills=true without skill_name',
      () async {
        final skill = Skill(
          id: 'test_skill',
          name: 'Test Skill',
          description: 'Sample skill for MCP discovery',
          systemPrompt: 'Do X',
        );
        final tool = LoadSkillTool(
          skillResolver: (id) => id == 'test_skill' ? skill : null,
          availableSkillIds: () => const ['test_skill'],
        );
        final res = await tool.execute('ls_1', const {'list_skills': true});
        expect(res.isError, isFalse);
        expect(res.content, contains('test_skill'));
        expect(res.content, contains('Sample skill for MCP discovery'));
      },
    );
  });
}

class _PipelineMediaTestTool extends AgentTool {
  final Future<ToolResult> Function(String id, Map<String, dynamic> args)
  onExec;

  const _PipelineMediaTestTool({required super.name, required this.onExec})
    : super(
        label: name,
        description: 'test tool',
        parameters: const {'type': 'object', 'properties': <String, dynamic>{}},
      );

  @override
  Future<ToolResult> execute(String toolCallId, Map<String, dynamic> args) =>
      onExec(toolCallId, args);
}
