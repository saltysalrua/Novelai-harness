import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/harness_retry_policy.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/cache_stats.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/session_recorder.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/describe_tools_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

import 'helpers/fake_agent_harness.dart';

void main() {
  test('tool execution rejects calls outside the preset whitelist', () async {
    final tool = TestEchoTool();
    final registry = ToolRegistry()..register(tool);
    final provider = MockLlmProvider((messages, tools) {
      if (messages.any((m) => m.role == AgentRole.tool)) {
        return [ContentDeltaEvent('done')];
      }
      expect(tools, isEmpty);
      return [
        ToolCallEvent(
          ToolCall(
            id: 'blocked',
            name: 'echo_test',
            arguments: {'text': 'must not execute'},
          ),
        ),
      ];
    });
    final harness = AgentHarness(
      tools: registry,
      provider: provider,
      initialPreset: const AgentPreset(
        id: 'restricted',
        name: 'Restricted',
        description: '',
        systemPrompt: '',
        enabledToolNames: [],
        allowedModifiableParams: [],
      ),
    );
    await harness.send('test').toList();
    expect(tool.executionCount, 0);
    final result = harness.messages.singleWhere(
      (m) => m.toolCallId == 'blocked',
    );
    expect(result.isError, isTrue);
  });

  for (final enabledAtStart in [false, true]) {
    test(
      'tool permission cannot be changed by switching presets mid-turn: $enabledAtStart',
      () async {
        final tool = TestEchoTool();
        final registry = ToolRegistry()..register(tool);
        AgentPreset preset(bool enabled) => AgentPreset(
          id: enabled ? 'enabled' : 'restricted',
          name: 'Test',
          description: '',
          systemPrompt: '',
          enabledToolNames: enabled ? ['echo_test'] : [],
          allowedModifiableParams: [],
        );
        late AgentHarness harness;
        final provider = MockLlmProvider((messages, tools) {
          if (messages.any((message) => message.role == AgentRole.tool)) {
            return [ContentDeltaEvent('done')];
          }
          expect(tools.any((tool) => tool.name == 'echo_test'), enabledAtStart);
          harness.setPreset(preset(!enabledAtStart));
          return [
            ToolCallEvent(
              const ToolCall(
                id: 'changed',
                name: 'echo_test',
                arguments: {'text': 'blocked'},
              ),
            ),
          ];
        });
        harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: preset(enabledAtStart),
        );
        await harness.send('test').toList();
        expect(tool.executionCount, 0);
        expect(
          harness.messages
              .singleWhere((message) => message.toolCallId == 'changed')
              .isError,
          isTrue,
        );
      },
    );
  }

  group('AgentHarness Loop Tests', () {
    late ToolRegistry tools;
    late AgentHarness harness;

    setUp(() {
      tools = ToolRegistry();
      tools.register(TestEchoTool());
    });

    test('AgentHarness simple chat response without tools', () async {
      final provider = MockLlmProvider((messages, tools) {
        return [
          ThoughtDeltaEvent('Thinking about response...'),
          ContentDeltaEvent('Hello! How can I help you?'),
        ];
      });

      harness = AgentHarness(tools: tools, provider: provider);
      final events = await harness.send('Hi').toList();

      expect(events.any((e) => e is ThoughtDeltaEvent), isTrue);
      expect(events.any((e) => e is ContentDeltaEvent), isTrue);
      expect(events.any((e) => e is TurnEndEvent), isTrue);
      expect(harness.messages.length, equals(2)); // user + assistant
      expect(
        harness.messages.last.content,
        equals('Hello! How can I help you?'),
      );
      expect(
        harness.messages.last.thoughts,
        equals('Thinking about response...'),
      );
    });

    test('AgentHarness executes tool call and completes loop', () async {
      int turn = 0;
      final provider = MockLlmProvider((messages, tools) {
        turn++;
        if (turn == 1) {
          // 第一轮返回工具调用
          return [
            ToolCallEvent(
              const ToolCall(
                id: 'call_1',
                name: 'echo_test',
                arguments: {'text': 'world'},
              ),
            ),
          ];
        } else {
          // 第二轮根据工具结果返回总结
          return [ContentDeltaEvent('Tool execution completed.')];
        }
      });

      harness = AgentHarness(tools: tools, provider: provider);
      final events = await harness.send('Echo test').toList();

      expect(events.any((e) => e is ToolCallEvent), isTrue);
      expect(events.any((e) => e is ToolResultEvent), isTrue);
      expect(events.any((e) => e is TurnEndEvent), isTrue);
      // messages: 1. UserMsg, 2. AsstMsg (with toolCalls), 3. ToolMsg (Echo: world), 4. AsstMsg (Tool execution completed.)
      expect(harness.messages.length, equals(4));
    });

    test('每轮工具循环均以 TurnStartEvent 开场 (流式缓冲复位契约)', () async {
      int turn = 0;
      final provider = MockLlmProvider((messages, tools) {
        turn++;
        if (turn == 1) {
          return [
            ContentDeltaEvent('第一轮正文'),
            ToolCallEvent(
              const ToolCall(
                id: 'call_round',
                name: 'echo_test',
                arguments: {'text': 'x'},
              ),
            ),
          ];
        }
        return [ContentDeltaEvent('第二轮正文')];
      });

      harness = AgentHarness(tools: tools, provider: provider);
      final events = await harness.send('multi').toList();

      // 模拟 ViewModel 消费行为：TurnStartEvent 时复位流式缓冲
      String buffer = '';
      for (final e in events) {
        if (e is TurnStartEvent) {
          buffer = '';
        } else if (e is ContentDeltaEvent) {
          buffer += e.delta;
        }
      }

      // 两轮各自发出 TurnStartEvent，缓冲里只留最近一轮的正文，
      // 不会把第一轮文本残留拼接成“重复语句”
      expect(events.whereType<TurnStartEvent>().length, equals(2));
      expect(buffer, equals('第二轮正文'));
      expect(harness.messages.last.content, equals('第二轮正文'));
      // 两轮分别落盘为独立 assistant 消息，内容不重复
      final round1 = harness.messages.where(
        (m) => m.role == AgentRole.assistant && m.content == '第一轮正文',
      );
      expect(round1, isNotEmpty);
    });

    test(
      'buildSystemPrompt injects preset prompt and available_skills XML',
      () {
        final harness = AgentHarness(tools: tools);
        final prompt = harness.buildSystemPrompt(BuiltinPresets.v5Architect);

        expect(prompt, startsWith('你是 NovelAI 绘图助手'));
        expect(prompt, contains('<available_skills>'));
        expect(prompt, contains('<name>v5-architect</name>'));
        expect(prompt, contains('load_skill'));
      },
    );

    test(
      'AgentHarness passes recorder sessionId as prompt cache key',
      () async {
        final provider = MockLlmProvider((messages, tools) {
          return [ContentDeltaEvent('OK')];
        });
        final recorder = MockSessionRecorder('session-uuid-1234');

        harness = AgentHarness(
          tools: tools,
          provider: provider,
          recorder: recorder,
        );
        await harness.send('Hi').toList();

        expect(provider.lastPromptCacheKey, equals('session-uuid-1234'));
      },
    );

    test(
      'AgentHarness injects available_skills XML and filters tools',
      () async {
        List<AgentMessage>? capturedMessages;
        List<AgentTool>? capturedTools;

        final provider = MockLlmProvider((messages, tools) {
          capturedMessages = messages;
          capturedTools = tools;
          return [ContentDeltaEvent('Done')];
        });

        final testPreset = AgentPreset(
          id: 'test_preset',
          name: 'Test Preset',
          description: '',
          systemPrompt: 'System Instruction',
          enabledSkillIds: ['v5-architect'],
          enabledToolNames: ['echo_test'],
          allowedModifiableParams: [],
        );

        harness = AgentHarness(
          tools: tools,
          provider: provider,
          initialPreset: testPreset,
        );
        await harness.send('Hi').toList();

        expect(capturedMessages, isNotNull);
        final sysMsg = capturedMessages!.firstWhere(
          (m) => m.role == AgentRole.system,
        );
        expect(sysMsg.content, contains('<available_skills>'));
        expect(sysMsg.content, contains('v5-architect'));

        expect(capturedTools, isNotNull);
        expect(capturedTools!.any((t) => t.name == 'echo_test'), isTrue);
      },
    );

    test(
      'AgentHarness.send injects llmContext into LLM request without mutating user message',
      () async {
        List<AgentMessage>? capturedMessages;
        final provider = MockLlmProvider((messages, tools) {
          capturedMessages = messages;
          return [ContentDeltaEvent('Done')];
        });

        harness = AgentHarness(tools: tools, provider: provider);
        await harness
            .send(
              '让 @[初音未来] 站在樱花树下',
              llmContext:
                  '<library_characters>\n- 标题: 初音未来\n</library_characters>',
            )
            .toList();

        // 对话流中保留干净的用户原文
        final storedUser = harness.messages.firstWhere(
          (m) => m.role == AgentRole.user,
        );
        expect(storedUser.content, '让 @[初音未来] 站在樱花树下');
        expect(storedUser.llmContext, contains('<library_characters>'));

        // 发送给 LLM 的用户消息携带关联角色上下文
        final sentUser = capturedMessages!.firstWhere(
          (m) => m.role == AgentRole.user,
        );
        expect(sentUser.content, contains('让 @[初音未来] 站在樱花树下'));
        expect(sentUser.content, contains('<library_characters>'));
      },
    );

    test(
      'rewindToMessage truncates in-memory messages list accurately',
      () async {
        harness = AgentHarness(tools: tools);
        harness.restoreMessages([
          AgentMessage(id: 'm1', role: AgentRole.user, content: 'Q1'),
          AgentMessage(id: 'm2', role: AgentRole.assistant, content: 'A1'),
          AgentMessage(id: 'm3', role: AgentRole.user, content: 'Q2'),
          AgentMessage(id: 'm4', role: AgentRole.assistant, content: 'A2'),
        ]);

        expect(harness.messages.length, equals(4));

        // 回溯至 m2 (保留 m1, m2)
        final success = harness.rewindToMessage('m2');
        expect(success, isTrue);
        expect(harness.messages.length, equals(2));
        expect(harness.messages.map((m) => m.id), equals(['m1', 'm2']));

        // 不存在的 ID 返回 false
        expect(harness.rewindToMessage('non_existent'), isFalse);
      },
    );

    test('rewindBeforeMessage drops the target and everything after it', () {
      harness = AgentHarness(tools: tools);
      const image = AgentMessageImage(base64: 'abc', mimeType: 'image/png');
      harness.restoreMessages([
        AgentMessage(id: 'm1', role: AgentRole.user, content: 'Q1'),
        AgentMessage(id: 'm2', role: AgentRole.assistant, content: 'A1'),
        AgentMessage(
          id: 'm3',
          role: AgentRole.user,
          content: 'Q2',
          images: [image],
        ),
        AgentMessage(id: 'm4', role: AgentRole.assistant, content: 'A2'),
      ]);

      final removed = harness.rewindBeforeMessage('m3');
      expect(removed?.content, 'Q2');
      expect(removed?.images.single.base64, 'abc');
      expect(harness.messages.map((m) => m.id), ['m1', 'm2']);
      expect(harness.rewindBeforeMessage('missing'), isNull);

      final first = harness.rewindBeforeMessage('m1');
      expect(first?.content, 'Q1');
      expect(harness.messages, isEmpty);
    });

    test('setMessages replaces all messages', () {
      harness = AgentHarness(tools: tools);
      harness.restoreMessages([
        AgentMessage(id: 'old', role: AgentRole.user, content: 'Old'),
      ]);
      expect(harness.messages.length, equals(1));

      harness.setMessages([
        AgentMessage(id: 'new_1', role: AgentRole.user, content: 'New 1'),
        AgentMessage(id: 'new_2', role: AgentRole.assistant, content: 'New 2'),
      ]);
      expect(harness.messages.length, equals(2));
      expect(harness.messages.first.content, equals('New 1'));
    });
  });

  group('Agent 长程轮数与自动重试', () {
    late ToolRegistry tools;

    setUp(() {
      tools = ToolRegistry();
      tools.register(TestEchoTool());
    });

    /// 构建零退避的测试 harness
    AgentHarness buildHarness(
      MockLlmProvider provider, {
      int? maxTurns,
      AgentPreset? preset,
    }) {
      return AgentHarness(
        tools: tools,
        provider: provider,
        maxTurns: maxTurns,
        retryBaseDelay: Duration.zero,
        initialPreset: preset,
      );
    }

    test('瞬态错误自动指数退避重试并最终成功', () async {
      int calls = 0;
      final provider = MockLlmProvider((messages, toolList) {
        calls++;
        if (calls == 1) {
          return [const ErrorEvent('HTTP 429', transient: true)];
        }
        return [ContentDeltaEvent('重试后成功')];
      });
      final harness = buildHarness(provider);
      final events = await harness.send('Hi').toList();

      // 首次失败后发出 RetryEvent，第二次尝试成功
      expect(provider.callCount, equals(2));
      final retries = events.whereType<RetryEvent>().toList();
      expect(retries.length, equals(1));
      expect(retries.first.attempt, equals(2));
      expect(retries.first.reason, contains('429'));
      // 重试前 TurnStartEvent 重发，流式气泡复位
      expect(events.whereType<TurnStartEvent>().length, equals(2));
      // 无 ErrorEvent (可重试错误不直接透传)
      expect(events.whereType<ErrorEvent>(), isEmpty);
      expect(events.any((e) => e is TurnEndEvent), isTrue);
      expect(harness.messages.last.content, equals('重试后成功'));
    });

    test('非瞬态错误不重试，直接终止并保留用户消息', () async {
      final provider = MockLlmProvider((messages, toolList) {
        return [const ErrorEvent('HTTP 401 未授权')];
      });
      final harness = buildHarness(provider);
      final events = await harness.send('Hi').toList();

      expect(provider.callCount, equals(1));
      expect(events.whereType<RetryEvent>(), isEmpty);
      final errors = events.whereType<ErrorEvent>().toList();
      expect(errors.length, equals(1));
      expect(errors.first.error, contains('401'));
      expect(errors.first.code, isNull);
      // 半截内容不落盘：仅保留用户消息
      expect(
        harness.messages.where((m) => m.role == AgentRole.assistant),
        isEmpty,
      );
    });

    test('服务端 x-should-retry: false 直接放弃重试；retryAfter 超过上限直接报错', () async {
      final noRetryProvider = MockLlmProvider((messages, toolList) {
        return const [
          ErrorEvent('HTTP 429', transient: true, serverShouldRetry: false),
        ];
      });
      final h1 = buildHarness(noRetryProvider);
      final e1 = await h1.send('Hi').toList();
      expect(noRetryProvider.callCount, 1);
      expect(e1.whereType<RetryEvent>(), isEmpty);
      expect(e1.whereType<ErrorEvent>(), hasLength(1));

      final tooLongProvider = MockLlmProvider((messages, toolList) {
        return const [
          ErrorEvent(
            'HTTP 429',
            transient: true,
            retryAfter: Duration(seconds: 120),
          ),
        ];
      });
      final h2 = buildHarness(tooLongProvider);
      final e2 = await h2.send('Hi').toList();
      expect(tooLongProvider.callCount, 1);
      expect(e2.whereType<RetryEvent>(), isEmpty);
      expect(e2.whereType<ErrorEvent>().single.error, contains('超过上限'));

      var attempt = 0;
      final exactDelayProvider = MockLlmProvider((messages, toolList) {
        attempt++;
        if (attempt == 1) {
          return const [
            ErrorEvent(
              'HTTP 429',
              transient: true,
              retryAfter: Duration(milliseconds: 5),
            ),
          ];
        }
        return [ContentDeltaEvent('ok')];
      });
      final h3 = buildHarness(exactDelayProvider);
      final e3 = await h3.send('Hi').toList();
      expect(
        e3.whereType<RetryEvent>().single.delay,
        const Duration(milliseconds: 5),
      );
      expect(e3.whereType<TurnEndEvent>(), hasLength(1));
    });

    test('429 文本错误按配置重试次数退避；retryLastTurn 支持快速重试、持续重试与跳过等待', () async {
      // 1. 即使网关把 429 藏在普通错误体（transient: false），也会按 maxRetryAttempts 重试
      var rateLimitCalls = 0;
      final sse429Provider = MockLlmProvider((messages, toolList) {
        rateLimitCalls++;
        if (rateLimitCalls < 4) {
          return const [
            ErrorEvent('HTTP 429 Too Many Requests', transient: false),
          ];
        }
        return [ContentDeltaEvent('429 恢复成功')];
      });
      final h1 = AgentHarness(
        tools: tools,
        provider: sse429Provider,
        maxRetryAttempts: 4,
        retryBaseDelay: Duration.zero,
      );
      final e1 = await h1.send('Hi').toList();
      expect(rateLimitCalls, equals(4));
      expect(e1.whereType<RetryEvent>(), hasLength(3));
      expect(e1.whereType<ErrorEvent>(), isEmpty);
      expect(
        e1.whereType<TurnEndEvent>().single.finalMessage.content,
        '429 恢复成功',
      );

      // 2. 失败后调用 retryLastTurn 不重复追加用户消息；retryUntilSuccess 超越上限直到成功
      var calls = 0;
      final flakyProvider = MockLlmProvider((messages, toolList) {
        calls++;
        if (calls <= 4) {
          return const [ErrorEvent('HTTP 429 rate_limit', transient: true)];
        }
        return [ContentDeltaEvent('最终成功')];
      });
      final h2 = AgentHarness(
        tools: tools,
        provider: flakyProvider,
        maxRetryAttempts: 1,
        retryBaseDelay: Duration.zero,
      );
      final failed = await h2.send('只发一次').toList();
      expect(failed.whereType<ErrorEvent>(), hasLength(1));
      expect(h2.messages.where((m) => m.role == AgentRole.user), hasLength(1));

      final retried = await h2.retryLastTurn(retryUntilSuccess: true).toList();
      expect(h2.messages.where((m) => m.role == AgentRole.user), hasLength(1));
      final unlimitedRetries = retried.whereType<RetryEvent>().toList();
      expect(unlimitedRetries, hasLength(3));
      expect(unlimitedRetries.every((r) => r.unlimited), isTrue);
      expect(retried.whereType<ErrorEvent>(), isEmpty);
      expect(
        retried.whereType<TurnEndEvent>().single.finalMessage.content,
        '最终成功',
      );

      // 3. skipRetryDelay 立即跳过长退避等待
      var wakeCalls = 0;
      final delayedProvider = MockLlmProvider((messages, toolList) {
        wakeCalls++;
        if (wakeCalls == 1) {
          return const [
            ErrorEvent(
              'HTTP 429',
              transient: true,
              retryAfter: Duration(seconds: 30),
            ),
          ];
        }
        return [ContentDeltaEvent('跳过等待成功')];
      });
      final h3 = AgentHarness(
        tools: tools,
        provider: delayedProvider,
        maxRetryAttempts: 2,
        retryBaseDelay: const Duration(seconds: 10),
      );
      final sw = Stopwatch()..start();
      final collected = <HarnessEvent>[];
      await for (final evt in h3.send('快速跳过')) {
        collected.add(evt);
        if (evt is RetryEvent) {
          h3.skipRetryDelay();
        }
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(2000));
      expect(
        collected.whereType<TurnEndEvent>().single.finalMessage.content,
        '跳过等待成功',
      );
    });

    test('持续重试采用低上限指数退避（默认封顶 10s），普通重试仍沿用 maxRetryDelay', () {
      final unlimitedConfig = HarnessRetryConfig(
        maxRetryAttempts: 3,
        retryBaseDelay: const Duration(seconds: 1),
        maxRetryDelay: const Duration(seconds: 60),
        random: math.Random(0),
        compactionEnabled: false,
        contextWindowTokens: 128000,
        retryUntilSuccess: true,
      );

      final transientError = HarnessTurnStreamResult()
        ..errorMessage = 'HTTP 429 rate_limit'
        ..errorTransient = true;

      final d1 = HarnessRetryPolicy.evaluate(
        attempt: 1,
        config: unlimitedConfig,
        overflowRecoveryAttempted: false,
        result: transientError,
      );
      final d4 = HarnessRetryPolicy.evaluate(
        attempt: 4,
        config: unlimitedConfig,
        overflowRecoveryAttempted: false,
        result: transientError,
      );
      final d6 = HarnessRetryPolicy.evaluate(
        attempt: 6,
        config: unlimitedConfig,
        overflowRecoveryAttempted: false,
        result: transientError,
      );
      expect(d1, isA<HarnessRetryWithDelay>());
      expect(d4, isA<HarnessRetryWithDelay>());
      expect(d6, isA<HarnessRetryWithDelay>());
      expect(
        (d1 as HarnessRetryWithDelay).delay,
        lessThanOrEqualTo(const Duration(seconds: 1)),
      );
      expect(
        (d4 as HarnessRetryWithDelay).delay,
        lessThanOrEqualTo(const Duration(seconds: 8)),
      );
      expect(
        (d6 as HarnessRetryWithDelay).delay,
        equals(HarnessRetryConfig.defaultUnlimitedMaxRetryDelay),
      );

      // 持续重试下服务端过长 retryAfter 与空响应也受低上限约束
      final longServerWait = HarnessTurnStreamResult()
        ..errorMessage = 'HTTP 429'
        ..errorTransient = true
        ..errorRetryAfter = const Duration(seconds: 45);
      final serverDecision = HarnessRetryPolicy.evaluate(
        attempt: 1,
        config: unlimitedConfig,
        overflowRecoveryAttempted: false,
        result: longServerWait,
      );
      expect(
        (serverDecision as HarnessRetryWithDelay).delay,
        equals(HarnessRetryConfig.defaultUnlimitedMaxRetryDelay),
      );

      final emptyDecision = HarnessRetryPolicy.evaluate(
        attempt: 6,
        config: unlimitedConfig,
        overflowRecoveryAttempted: false,
        result: HarnessTurnStreamResult(),
      );
      expect(
        (emptyDecision as HarnessRetryWithDelay).delay,
        equals(HarnessRetryConfig.defaultUnlimitedMaxRetryDelay),
      );

      // 普通模式不截断到 10s，仍按 maxRetryDelay 生效
      final normalConfig = HarnessRetryConfig(
        maxRetryAttempts: 8,
        retryBaseDelay: const Duration(seconds: 1),
        maxRetryDelay: const Duration(seconds: 60),
        random: math.Random(0),
        compactionEnabled: false,
        contextWindowTokens: 128000,
      );
      final normalLong = HarnessRetryPolicy.evaluate(
        attempt: 6,
        config: normalConfig,
        overflowRecoveryAttempted: false,
        result: transientError,
      );
      expect(
        (normalLong as HarnessRetryWithDelay).delay,
        greaterThan(HarnessRetryConfig.defaultUnlimitedMaxRetryDelay),
      );
    });

    test('应用内置错误代码穿过 Harness 且不丢失', () async {
      final provider = MockLlmProvider((messages, toolList) {
        return const [
          ErrorEvent(
            '未配置 LLM API Key，请先在右上角设置中填写。',
            code: HarnessErrorCode.apiKeyMissing,
          ),
        ];
      });
      final harness = buildHarness(provider);

      final events = await harness.send('Hi').toList();

      final error = events.whereType<ErrorEvent>().single;
      expect(error.code, HarnessErrorCode.apiKeyMissing);
    });

    test('模型连续返回空响应时使用可本地化的兜底代码', () async {
      final provider = MockLlmProvider((messages, toolList) => const []);
      final harness = AgentHarness(
        tools: tools,
        provider: provider,
        maxRetryAttempts: 1,
        retryBaseDelay: Duration.zero,
      );

      final events = await harness.send('Hi').toList();

      final error = events.whereType<ErrorEvent>().single;
      expect(error.code, HarnessErrorCode.modelRequestFailed);
    });

    test('瞬态错误重试预算耗尽后报错终止', () async {
      final provider = MockLlmProvider((messages, toolList) {
        return [const ErrorEvent('网络请求异常: connection reset', transient: true)];
      });
      final harness = buildHarness(provider);
      final events = await harness.send('Hi').toList();

      // 默认 3 次尝试预算全部用完
      expect(provider.callCount, equals(3));
      expect(events.whereType<RetryEvent>().length, equals(2));
      final errors = events.whereType<ErrorEvent>().toList();
      expect(errors.length, equals(1));
      expect(errors.first.error, contains('连续 3 次'));
    });

    test('空响应占用重试预算，再次尝试成功', () async {
      int calls = 0;
      final provider = MockLlmProvider((messages, toolList) {
        calls++;
        if (calls == 1) return const [];
        return [ContentDeltaEvent('有内容了')];
      });
      final harness = buildHarness(provider);
      final events = await harness.send('Hi').toList();

      expect(provider.callCount, equals(2));
      final retries = events.whereType<RetryEvent>().toList();
      expect(retries.length, equals(1));
      expect(retries.first.reason, contains('空响应'));
      expect(events.any((e) => e is TurnEndEvent), isTrue);
      expect(harness.messages.last.content, equals('有内容了'));
    });

    test('工具轮数达到上限后注入收尾提示并强制无工具总结', () async {
      // 预设需显式开放 echo_test，否则工具白名单为空，首轮即无工具可用
      final testPreset = AgentPreset(
        id: 'loop_test_preset',
        name: 'Loop Test',
        description: '',
        systemPrompt: 'System',
        enabledToolNames: ['echo_test'],
      );
      final provider = MockLlmProvider((messages, toolList) {
        // 前两轮持续请求工具；收尾轮 (无工具可用) 给出最终回答
        if (toolList.isEmpty) {
          return [ContentDeltaEvent('这是最终总结。')];
        }
        return [
          ToolCallEvent(
            const ToolCall(
              id: 'call_loop',
              name: 'echo_test',
              arguments: {'text': 'x'},
            ),
          ),
        ];
      });
      final harness = buildHarness(provider, maxTurns: 2, preset: testPreset);
      final events = await harness.send('loop').toList();

      // 两轮工具 + 一轮收尾总结
      expect(provider.callCount, equals(3));
      // 前两轮工具可用，收尾轮工具列表必须为空 (强制总结)
      expect(provider.receivedToolSets.first, isNotEmpty);
      expect(provider.receivedToolSets[1], isNotEmpty);
      expect(provider.receivedToolSets.last, isEmpty);
      // 注入了轮数上限收尾提示 (user 角色)
      final nudge = harness.messages.firstWhere(
        (m) => m.role == AgentRole.user && m.content.contains('最大工具调用轮数上限'),
      );
      expect(nudge.content, contains('不要再调用任何工具'));
      // 对话以收尾回答结束，而不是悬挂的工具结果
      expect(harness.messages.last.role, equals(AgentRole.assistant));
      expect(harness.messages.last.content, equals('这是最终总结。'));
      expect(events.any((e) => e is TurnEndEvent), isTrue);
      // 收尾提示位于最后一个工具结果之后
      final nudgeIdx = harness.messages.indexOf(nudge);
      final lastToolResultIdx = harness.messages.lastIndexWhere(
        (m) => m.role == AgentRole.tool,
      );
      expect(nudgeIdx, greaterThan(lastToolResultIdx));
    });

    test('默认不限制最大轮数且可通过配置覆盖', () async {
      const testPreset = AgentPreset(
        id: 'unlimited_loop_test',
        name: 'Unlimited Loop Test',
        description: '',
        systemPrompt: 'System',
        enabledToolNames: ['echo_test'],
      );
      var calls = 0;
      final provider = MockLlmProvider((m, t) {
        calls++;
        if (calls <= 35) {
          return [
            ToolCallEvent(
              ToolCall(
                id: 'call_$calls',
                name: 'echo_test',
                arguments: {'text': 'turn_$calls'},
              ),
            ),
          ];
        }
        return [ContentDeltaEvent('35 轮后正常完成')];
      });
      final harness = buildHarness(provider, preset: testPreset);
      expect(harness.maxTurns, isNull);
      expect(harness.maxRetryAttempts, equals(3));

      await harness.send('连续调用 35 轮').toList();
      expect(calls, equals(36));
      expect(harness.messages.last.content, equals('35 轮后正常完成'));

      harness.maxTurns = 50;
      expect(harness.maxTurns, equals(50));
    });
  });

  group('图片一次性展示与占位符', () {
    late ToolRegistry tools;

    setUp(() {
      tools = ToolRegistry();
      tools.register(TestEchoTool());
    });

    test('用户图片只在本轮请求可见，后续轮次折叠为固定占位符', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        return [ContentDeltaEvent('OK')];
      });
      final harness = AgentHarness(tools: tools, provider: provider);

      const img = AgentMessageImage(base64: 'aGk=');
      await harness.send('看这张图', images: [img]).toList();

      // 本轮请求：用户消息携带原图
      final firstUser = receivedBatches.first.firstWhere(
        (m) => m.role == AgentRole.user && m.content == '看这张图',
      );
      expect(firstUser.images.length, equals(1));
      expect(firstUser.images.first.base64, equals('aGk='));

      // 下一轮：旧图片折叠为固定占位符，不再发送图片数据
      await harness.send('再来一张').toList();
      final oldUser = receivedBatches.last.firstWhere(
        (m) => m.content.contains('看这张图'),
      );
      expect(oldUser.images, isEmpty);
      expect(oldUser.content, contains('图片附件已折叠'));

      // 占位文本必须逐字稳定 (保证提示缓存前缀不被击穿)
      await harness.send('第三张').toList();
      final again = receivedBatches.last.firstWhere(
        (m) => m.content.contains('看这张图'),
      );
      expect(again.content, equals(oldUser.content));

      // 会话消息流仍保留原图 (仅请求折叠)
      final storedUser = harness.messages.firstWhere(
        (m) => m.content == '看这张图',
      );
      expect(storedUser.images.length, equals(1));
    });

    test('工具结果图片同轮各次请求均可见，跨轮后折叠', () async {
      final receivedBatches = <List<AgentMessage>>[];
      int turn = 0;
      final provider = MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(
                id: 'call_img',
                name: 'echo_test',
                arguments: {'text': 'x'},
              ),
            ),
          ];
        }
        return [ContentDeltaEvent('看完图片了')];
      });
      // 本测试需要返回图片的工具，单独构建注册表
      final imageTools = ToolRegistry()..register(TestImageEchoTool());
      final harness = AgentHarness(
        tools: imageTools,
        provider: provider,
        retryBaseDelay: Duration.zero,
        initialPreset: AgentPreset(
          id: 'p',
          name: 'P',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['echo_test'],
        ),
      );

      await harness.send('看看结果').toList();

      // 同一轮的第二轮请求：工具结果携带图片 (本轮内可见)
      final toolMsg = receivedBatches[1].firstWhere(
        (m) => m.role == AgentRole.tool,
      );
      expect(toolMsg.imageBase64, isNotNull);

      // 下一轮发送：工具结果图片折叠为占位符
      await harness.send('继续').toList();
      final oldTool = receivedBatches.last.firstWhere(
        (m) => m.role == AgentRole.tool,
      );
      expect(oldTool.imageBase64, isNull);
      expect(oldTool.content, contains('图片附件已折叠'));

      // 会话消息流仍保留工具图片
      final storedTool = harness.messages.firstWhere(
        (m) => m.role == AgentRole.tool,
      );
      expect(storedTool.imageBase64, isNotNull);
    });

    test('恢复的历史消息图片不会重新发送 (启动续接场景)', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        return [ContentDeltaEvent('OK')];
      });
      final harness = AgentHarness(tools: tools, provider: provider);
      harness.restoreMessages([
        AgentMessage(
          id: 'old_user',
          role: AgentRole.user,
          content: '昨天的图',
          images: const [AgentMessageImage(base64: 'b2xk')],
        ),
      ]);

      await harness.send('新问题').toList();

      final oldUser = receivedBatches.first.firstWhere(
        (m) => m.content.contains('昨天的图'),
      );
      expect(oldUser.images, isEmpty);
      expect(oldUser.content, contains('图片附件已折叠'));
    });

    test('persistentImages 开启时历史图片不折叠、每轮原样重发', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        return [ContentDeltaEvent('OK')];
      });
      final harness = AgentHarness(tools: tools, provider: provider)
        ..persistentImages = true;

      const img = AgentMessageImage(base64: 'aGk=');
      await harness.send('看这张图', images: [img]).toList();
      await harness.send('再看一次').toList();
      await harness.send('还没完').toList();

      // 每一轮请求中旧图片都携带原图 bytes，不再替换为占位符
      for (final batch in receivedBatches) {
        final oldUser = batch.firstWhere((m) => m.content == '看这张图');
        expect(oldUser.images.length, equals(1));
        expect(oldUser.images.first.base64, equals('aGk='));
        expect(oldUser.content.contains('图片附件已折叠'), isFalse);
      }

      // 会话消息流同样保留原图
      final storedUser = harness.messages.firstWhere(
        (m) => m.content == '看这张图',
      );
      expect(storedUser.images.length, equals(1));
    });

    test('persistentImages 关闭时回到默认折叠行为', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        return [ContentDeltaEvent('OK')];
      });
      final harness = AgentHarness(tools: tools, provider: provider);
      expect(harness.persistentImages, isFalse);

      const img = AgentMessageImage(base64: 'aGk=');
      await harness.send('看这张图', images: [img]).toList();
      await harness.send('再看一次').toList();

      final oldUser = receivedBatches.last.firstWhere(
        (m) => m.content.contains('看这张图'),
      );
      expect(oldUser.images, isEmpty);
      expect(oldUser.content, contains('图片附件已折叠'));
    });

    test('retainedHistoryImages 采用滞后批次折叠维持前缀稳定，高水位触发批量折叠且重启旧图仍折叠', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        return [ContentDeltaEvent('OK')];
      });
      // keepTarget = 2, highWatermark = 4
      final harness = AgentHarness(tools: tools, provider: provider)
        ..retainedHistoryImages = 2;

      const img = AgentMessageImage(base64: 'aGk=');
      // 模拟重启恢复的旧图 (imageEpoch == 0)：不参与近期缓存保活，直接折叠
      harness.restoreMessages([
        AgentMessage(
          id: 'restored_img',
          role: AgentRole.user,
          content: '重启前旧图',
          images: const [img],
        ),
      ]);

      await harness.send('图1', images: [img]).toList();
      await harness.send('图2', images: [img]).toList();
      await harness.send('图3', images: [img]).toList();
      await harness.send('图4', images: [img]).toList();
      // 活跃图共 4 张（<= highWatermark 4）：一张也不折叠，前缀保持 100% 稳定；重启旧图仍折叠
      var batch = receivedBatches.last;
      expect(
        batch.firstWhere((m) => m.content.contains('重启前旧图')).images,
        isEmpty,
      );
      for (final label in ['图1', '图2', '图3', '图4']) {
        expect(batch.firstWhere((m) => m.content == label).images.length, 1);
      }

      // 第 5 张图进入，突破高水位 4：一次性批量折叠最旧的 图1、图2、图3，保留 图4、图5 (keepTarget = 2)
      await harness.send('图5', images: [img]).toList();
      batch = receivedBatches.last;
      for (final label in ['图1', '图2', '图3']) {
        final msg = batch.firstWhere((m) => m.content.contains(label));
        expect(msg.images, isEmpty);
        expect(msg.content, contains('图片附件已折叠'));
      }
      expect(batch.firstWhere((m) => m.content == '图4').images.length, 1);
      expect(batch.firstWhere((m) => m.content == '图5').images.length, 1);

      // 第 6 张图进入时未折叠总数 = 3 <= highWatermark 4：不触发折叠，图4 与 图5 保持稳定
      await harness.send('图6', images: [img]).toList();
      batch = receivedBatches.last;
      for (final label in ['图4', '图5', '图6']) {
        expect(batch.firstWhere((m) => m.content == label).images.length, 1);
      }
    });

    test('pinnedSkillIds 直接内联进静态系统前缀且不重复出现在 available_skills', () {
      const preset = AgentPreset(
        id: 'pinned-test',
        name: 'Pinned Test',
        description: '',
        systemPrompt: 'Base prompt',
        enabledSkillIds: ['v5-architect', 'inpaint-specialist'],
        pinnedSkillIds: ['v5-architect'],
      );
      final harness = AgentHarness(tools: tools, initialPreset: preset);
      final prompt = harness.buildSystemPrompt(preset);

      expect(prompt, contains('<pinned_skills>'));
      expect(prompt, contains('<skill name="v5-architect">'));
      expect(prompt, contains('<available_skills>'));
      expect(prompt, contains('<name>inpaint-specialist</name>'));
      expect(prompt, isNot(contains('<name>v5-architect</name>')));

      // 关闭对应技能时，copyWith 自动同步清理 pinnedSkillIds
      final disabled = preset.copyWith(enabledSkillIds: ['inpaint-specialist']);
      expect(disabled.pinnedSkillIds, isEmpty);
    });

    test('SessionCacheHealth 准确计算活跃连续命中率与短间隔漂移归零次数', () {
      final t0 = DateTime.utc(2026, 11, 26, 8, 30, 0);
      final health = SessionCacheHealth.analyze([
        // 第 1 轮冷启动：不计入活跃连续轮
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          provider: 'Yuukarin',
          model: 'google/gemini-4-carbon',
          usage: const TokenUsage(
            input: 4726,
            cacheRead: 0,
            cacheReadReported: true,
          ),
          createdAt: t0,
        ),
        // 第 2 轮 (+15s)：正常命中
        AgentMessage(
          id: 'a2',
          role: AgentRole.assistant,
          provider: 'Yuukarin',
          model: 'google/gemini-4-carbon',
          usage: const TokenUsage(
            input: 4697,
            cacheRead: 4727,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(seconds: 15)),
        ),
        // 第 3 轮 (+30s)：短间隔漂移归零
        AgentMessage(
          id: 'a3',
          role: AgentRole.assistant,
          provider: 'Yuukarin',
          model: 'google/gemini-4-carbon',
          usage: const TokenUsage(
            input: 14256,
            cacheRead: 0,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(seconds: 45)),
        ),
        // 第 4 轮 (+2h)：闲置超时过期，不计入短间隔归零
        AgentMessage(
          id: 'a4',
          role: AgentRole.assistant,
          provider: 'Yuukarin',
          model: 'google/gemini-4-carbon',
          usage: const TokenUsage(
            input: 20589,
            cacheRead: 0,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(hours: 2)),
        ),
        // 第 5 轮 (+2h 20s)：切模型冷启动，不计入漂移归零
        AgentMessage(
          id: 'a5',
          role: AgentRole.assistant,
          provider: 'AIStudio',
          model: 'gemini-4-hydrogen',
          usage: const TokenUsage(
            input: 21000,
            cacheRead: 0,
            cacheReadReported: true,
          ),
          createdAt: t0.add(const Duration(hours: 2, seconds: 20)),
        ),
      ]);

      expect(health.activeTurns, 2);
      expect(health.midSessionResets, 1);
      expect(health.activeTotalInput, 9424 + 14256);
      expect(health.activeCacheRead, 4727);
      expect(health.activeHitRate, closeTo(4727 / (9424 + 14256), 1e-6));
    });
  });

  group('上下文自动压缩', () {
    late ToolRegistry tools;

    setUp(() {
      tools = ToolRegistry();
      tools.register(TestEchoTool());
    });

    /// 生成指定长度的填充文本
    String pad(int len) => 'x' * len;

    MockLlmProvider buildCompactionProvider(
      List<List<AgentMessage>> receivedBatches,
    ) {
      return MockLlmProvider((messages, toolList) {
        receivedBatches.add(messages);
        // 摘要请求 (包含 <conversation> 标签) 返回结构化摘要
        if (messages.any((m) => m.content.contains('<conversation>'))) {
          return [ContentDeltaEvent('## 目标\n生成一张插画\n## 关键上下文\n- 提示词: 1girl')];
        }
        return [ContentDeltaEvent('好的，继续')];
      });
    }

    test('上下文超过窗口阈值时自动压缩并注入摘要替身', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = buildCompactionProvider(receivedBatches);
      final harness =
          AgentHarness(
              tools: tools,
              provider: provider,
              initialPreset: AgentPreset(
                id: 'p',
                name: 'P',
                description: '',
                systemPrompt: 'S',
              ),
            )
            ..contextWindowTokens = 3000
            ..compactionReserveTokens = 1000
            ..compactionKeepRecentTokens = 100;

      // 不再虚加 2048 系统开销：以真实长历史触发硬阈值。
      harness.restoreMessages([
        AgentMessage(id: 'm1', role: AgentRole.user, content: pad(4000)),
        AgentMessage(id: 'm2', role: AgentRole.assistant, content: pad(4000)),
        AgentMessage(id: 'm3', role: AgentRole.user, content: pad(4000)),
        AgentMessage(id: 'm4', role: AgentRole.assistant, content: pad(4000)),
      ]);

      final events = await harness.send('新问题').toList();

      // 自动压缩已触发并发出事件
      final compaction = events.whereType<CompactionEvent>().toList();
      expect(compaction, isNotEmpty);
      expect(compaction.first.summary, contains('生成一张插画'));
      expect(harness.isCompacted, isTrue);

      // 主请求携带摘要替身与近期窗口，且不再携带被压缩的旧消息
      final mainRequest = receivedBatches.firstWhere(
        (b) => b.any((m) => m.content.contains('新问题')),
      );
      expect(mainRequest.any((m) => m.content.contains('更早内容的压缩摘要')), isTrue);
      // m1 (被压缩) 不应出现在请求里；m4 (保留窗口) 与新问题应在
      expect(mainRequest.any((m) => m.id == 'm1'), isFalse);
      expect(mainRequest.any((m) => m.id == 'm4'), isTrue);
      expect(
        mainRequest.any((m) => m.role == AgentRole.user && m.content == '新问题'),
        isTrue,
      );

      // 原始消息仍完整保留在消息流中
      expect(harness.messages.any((m) => m.id == 'm1'), isTrue);
      expect(harness.messages.length, equals(6)); // 4 历史 + user + assistant
    });

    test('强制压缩保留最后一轮 user 对话，后续请求携带摘要', () async {
      final receivedBatches = <List<AgentMessage>>[];
      final provider = buildCompactionProvider(receivedBatches);
      final harness = AgentHarness(
        tools: tools,
        provider: provider,
        initialPreset: AgentPreset(
          id: 'p',
          name: 'P',
          description: '',
          systemPrompt: 'S',
        ),
      );
      harness.restoreMessages([
        AgentMessage(id: 'm1', role: AgentRole.user, content: '第一问${pad(400)}'),
        AgentMessage(
          id: 'm2',
          role: AgentRole.assistant,
          content: '第一答${pad(400)}',
        ),
        AgentMessage(id: 'm3', role: AgentRole.user, content: '第二问'),
        AgentMessage(id: 'm4', role: AgentRole.assistant, content: '第二答'),
      ]);

      final evt = await harness.compactContext(force: true);
      expect(evt, isNotNull);
      expect(harness.isCompacted, isTrue);
      expect(harness.messages.length, equals(4));

      final events = await harness.send('第三问').toList();
      expect(events.whereType<CompactionEvent>(), isEmpty);
      // 第三问轮次：请求里应有 m3/m4 + 摘要替身，无 m1/m2
      final mainRequest = receivedBatches.firstWhere(
        (b) => b.any((m) => m.content.contains('第三问')),
      );
      expect(mainRequest.any((m) => m.id == 'm1'), isFalse);
      expect(mainRequest.any((m) => m.id == 'm2'), isFalse);
      expect(mainRequest.any((m) => m.id == 'm3'), isTrue);
      expect(mainRequest.any((m) => m.id == 'm4'), isTrue);
      expect(mainRequest.any((m) => m.content.contains('更早内容的压缩摘要')), isTrue);
    });

    test('摘要生成失败时放弃压缩，不破坏现有上下文', () async {
      final provider = MockLlmProvider((messages, toolList) {
        if (messages.any((m) => m.content.contains('<conversation>'))) {
          return [const ErrorEvent('摘要接口异常')];
        }
        return [ContentDeltaEvent('回答')];
      });
      final harness = AgentHarness(tools: tools, provider: provider)
        ..contextWindowTokens = 1000
        ..compactionReserveTokens = 500
        ..compactionKeepRecentTokens = 50;
      harness.restoreMessages([
        AgentMessage(id: 'm1', role: AgentRole.user, content: pad(400)),
        AgentMessage(id: 'm2', role: AgentRole.assistant, content: pad(400)),
        AgentMessage(id: 'm3', role: AgentRole.user, content: pad(400)),
        AgentMessage(id: 'm4', role: AgentRole.assistant, content: pad(400)),
      ]);

      final evt = await harness.compactContext(force: true);
      expect(evt, isNull);
      expect(harness.isCompacted, isFalse);
      expect(harness.messages.length, equals(4));
    });

    test('回溯到压缩窗口之外时重置压缩状态', () async {
      final provider = buildCompactionProvider([]);
      final harness = AgentHarness(tools: tools, provider: provider);
      harness.restoreMessages([
        AgentMessage(id: 'm1', role: AgentRole.user, content: '第一问${pad(400)}'),
        AgentMessage(
          id: 'm2',
          role: AgentRole.assistant,
          content: '第一答${pad(400)}',
        ),
        AgentMessage(id: 'm3', role: AgentRole.user, content: '第二问'),
        AgentMessage(id: 'm4', role: AgentRole.assistant, content: '第二答'),
      ]);

      final evt = await harness.compactContext(force: true);
      expect(evt, isNotNull);
      expect(harness.isCompacted, isTrue);

      // 回溯到 m2 (保留前两条，落在压缩窗口之外) → 压缩状态重置
      expect(harness.rewindToMessage('m2'), isTrue);
      expect(harness.isCompacted, isFalse);
      expect(harness.messages.length, equals(2));
    });

    test('单一轮次对话无法压缩 (无更早内容)', () async {
      final provider = buildCompactionProvider([]);
      final harness = AgentHarness(tools: tools, provider: provider);
      harness.restoreMessages([
        AgentMessage(id: 'm1', role: AgentRole.user, content: '唯一一问'),
      ]);
      final evt = await harness.compactContext(force: true);
      expect(evt, isNull);
      expect(harness.isCompacted, isFalse);
    });
  });

  group('中段 system_input、前缀锚定与动态工具挂载', () {
    test('切换预设与 /sys 保持首轮顶层系统提示与工具前缀不变并注入差量', () async {
      final registry = ToolRegistry()
        ..register(_NamedTestTool(name: 'tool_a', description: 'Tool A'))
        ..register(_NamedTestTool(name: 'tool_b', description: 'Tool B'));
      final provider = _MidConversationCapableMockProvider(
        modelId: 'gemini-4-hydrogen',
        onRequest: (messages, tools, disableToolCalling) => [
          ContentDeltaEvent('ok'),
        ],
      );
      final presetA = AgentPreset(
        id: 'preset_a',
        name: 'A',
        description: '',
        systemPrompt: 'Prompt A',
        enabledToolNames: const ['tool_a'],
      );
      final presetB = AgentPreset(
        id: 'preset_b',
        name: 'B',
        description: '',
        systemPrompt: 'Prompt B',
        enabledToolNames: const ['tool_b'],
      );
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: presetA,
      );

      // 首轮：锚定 Prompt A 与 [tool_a]
      await harness.send('第一问').toList();
      expect(provider.capturedRequests, hasLength(1));
      final firstReq = provider.capturedRequests.first;
      expect(firstReq.messages.first.content, contains('Prompt A'));
      expect(firstReq.tools.map((t) => t.name), ['tool_a']);

      // 中途切预设 + 注入 /sys
      harness.setPreset(presetB);
      harness.addSystemInstruction('请使用英文回答');

      await harness.send('第二问').toList();
      expect(provider.capturedRequests, hasLength(2));
      final secondReq = provider.capturedRequests[1];

      // 顶层前缀与顶层工具列表保持与首轮 byte-identical
      expect(secondReq.messages.first.content, firstReq.messages.first.content);
      expect(secondReq.tools.map((t) => t.name), ['tool_a']);

      // /sys 与预设差量均出现在第二问 user 消息之前
      final sysUserIdx = secondReq.messages.indexWhere(
        (m) => m.isUserSystemInstruction && m.content == '请使用英文回答',
      );
      final deltaIdx = secondReq.messages.indexWhere(
        (m) => m.id.startsWith('sys_delta_'),
      );
      final secondUserIdx = secondReq.messages.indexWhere(
        (m) => m.role == AgentRole.user && m.content == '第二问',
      );
      expect(sysUserIdx, greaterThan(0));
      expect(deltaIdx, greaterThan(sysUserIdx));
      expect(secondUserIdx, equals(deltaIdx + 1));

      final deltaMsg = secondReq.messages[deltaIdx];
      expect(deltaMsg.content, contains('Prompt B'));
      expect(deltaMsg.removedToolNames, ['tool_a']);
      expect(deltaMsg.addedTools.map((t) => t.name), ['tool_b']);
    });

    test(
      'compactToolSurface 下 mountSecondaryTools 在下一轮通过 addedTools 动态挂载且保缓存',
      () async {
        final registry = ToolRegistry()
          ..register(
            _NamedTestTool(
              name: 'describe_tools',
              description: 'Describe tools',
            ),
          )
          ..register(
            _NamedTestTool(
              name: 'secondary_tool',
              description: 'Secondary tool',
            ),
          );
        final provider = _MidConversationCapableMockProvider(
          modelId: 'gemini-4-neon',
          onRequest: (messages, tools, disableToolCalling) => [
            ContentDeltaEvent('done'),
          ],
        );
        final preset = AgentPreset(
          id: 'compact',
          name: 'Compact',
          description: '',
          systemPrompt: 'Compact prompt',
          enabledToolNames: const ['describe_tools', 'secondary_tool'],
        );
        final harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: preset,
        )..compactToolSurface = true;

        await harness.send('第一轮').toList();
        expect(provider.capturedRequests.first.tools.map((t) => t.name), [
          'describe_tools',
        ]);

        final mounted = harness.mountSecondaryTools(['secondary_tool']);
        expect(mounted, ['secondary_tool']);

        await harness.send('第二轮').toList();
        final secondReq = provider.capturedRequests[1];
        // 顶层工具前缀不变
        expect(secondReq.tools.map((t) => t.name), ['describe_tools']);
        // 仅发送 addedTools 差量，无需重复整段系统提示
        final deltaMsg = secondReq.messages.firstWhere(
          (m) => m.id.startsWith('sys_delta_'),
        );
        expect(deltaMsg.content, isEmpty);
        expect(deltaMsg.removedToolNames, isEmpty);
        expect(deltaMsg.addedTools.map((t) => t.name), ['secondary_tool']);
      },
    );

    test(
      '同回合 describe_tools 挂载二级工具后在下一轮立即可见且不插入非法 system_input 或重复增量',
      () async {
        final registry = ToolRegistry()
          ..register(
            _NamedTestTool(
              name: 'secondary_tool',
              description: 'Secondary tool',
            ),
          );
        var callCount = 0;
        final provider = _MidConversationCapableMockProvider(
          modelId: 'gemini-4-neon',
          onRequest: (messages, tools, disableToolCalling) {
            callCount++;
            if (callCount == 1) {
              return [
                ToolCallEvent(
                  const ToolCall(
                    id: 'call_desc',
                    name: 'describe_tools',
                    arguments: {
                      'names': ['secondary_tool'],
                    },
                  ),
                ),
              ];
            }
            if (callCount == 2) {
              return [
                ToolCallEvent(
                  const ToolCall(
                    id: 'call_sec',
                    name: 'secondary_tool',
                    arguments: {},
                  ),
                ),
              ];
            }
            return [ContentDeltaEvent('all done')];
          },
        );
        final preset = AgentPreset(
          id: 'compact-mid-loop',
          name: 'Compact Mid Loop',
          description: '',
          systemPrompt: 'Compact prompt',
          enabledToolNames: const ['describe_tools', 'secondary_tool'],
        );
        final harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: preset,
        )..compactToolSurface = true;
        registry.register(
          DescribeToolsTool(
            registry: registry,
            isToolAllowed: harness.isToolExecutionAllowed,
            onToolsDescribed: (described) {
              harness.mountSecondaryTools(described.map((t) => t.name));
            },
          ),
        );

        await harness.send('请调用二级工具').toList();
        expect(provider.capturedRequests, hasLength(3));
        // Round 1 仅含主工具
        expect(provider.capturedRequests[0].tools.map((t) => t.name), [
          'describe_tools',
        ]);
        // Round 2 同一回合内直接提升至 activeTools，且不在 tool 结果后插入 sys_delta_
        expect(provider.capturedRequests[1].tools.map((t) => t.name), [
          'describe_tools',
          'secondary_tool',
        ]);
        expect(
          provider.capturedRequests[1].messages.where(
            (m) => m.id.startsWith('sys_delta_'),
          ),
          isEmpty,
        );

        // 下一轮用户消息不应为已提升的 secondary_tool 重复注入 addedTools
        await harness.send('继续下一轮').toList();
        expect(provider.capturedRequests, hasLength(4));
        expect(
          provider.capturedRequests[3].messages.where(
            (m) => m.id.startsWith('sys_delta_'),
          ),
          isEmpty,
        );
      },
    );

    test('队列中的 steering 与 follow-up 用户消息正确重锚 addedTools 并位于 user 边界', () async {
      final registry = ToolRegistry()
        ..register(
          _NamedTestTool(name: 'secondary_tool', description: 'Secondary tool'),
        )
        ..register(
          _NamedTestTool(name: 'third_tool', description: 'Third tool'),
        );
      late AgentHarness harness;
      var callCount = 0;
      final provider = _MidConversationCapableMockProvider(
        modelId: 'gemini-4-neon',
        onRequest: (messages, tools, disableToolCalling) {
          callCount++;
          if (callCount == 1) {
            // 在工具执行期间挂载二级工具并排队一条 steering
            return [
              ToolCallEvent(
                const ToolCall(
                  id: 'call_desc_steer',
                  name: 'describe_tools',
                  arguments: {
                    'names': ['secondary_tool'],
                  },
                ),
              ),
            ];
          }
          if (callCount == 2) {
            // 本轮回复结束前挂载 third_tool 并排队 follow-up
            harness.mountSecondaryTools(['third_tool']);
            harness.enqueueFollowUp('跟进消息');
            return [ContentDeltaEvent('steer handled')];
          }
          return [ContentDeltaEvent('follow-up handled')];
        },
      );
      final preset = AgentPreset(
        id: 'compact-queue',
        name: 'Compact Queue',
        description: '',
        systemPrompt: 'Compact prompt',
        enabledToolNames: const [
          'describe_tools',
          'secondary_tool',
          'third_tool',
        ],
      );
      harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: preset,
      )..compactToolSurface = true;
      registry.register(
        DescribeToolsTool(
          registry: registry,
          isToolAllowed: harness.isToolExecutionAllowed,
          onToolsDescribed: (described) {
            harness.mountSecondaryTools(described.map((t) => t.name));
            harness.enqueueSteering('中途插话');
          },
        ),
      );

      await harness.send('首轮请求').toList();
      expect(provider.capturedRequests, hasLength(3));

      // Round 2 (steering 边界): sys_delta_ 紧贴在 steering user 消息之前，包含 secondary_tool
      final req2 = provider.capturedRequests[1];
      expect(req2.tools.map((t) => t.name), ['describe_tools']);
      final delta2Idx = req2.messages.indexWhere(
        (m) => m.id.startsWith('sys_delta_'),
      );
      expect(delta2Idx, greaterThan(0));
      expect(req2.messages[delta2Idx].addedTools.map((t) => t.name), [
        'secondary_tool',
      ]);
      expect(req2.messages[delta2Idx + 1].role, AgentRole.user);
      expect(req2.messages[delta2Idx + 1].content, '中途插话');

      // Round 3 (follow-up 边界): 新的 sys_delta_ 紧贴在 follow-up user 消息之前，包含 third_tool
      final req3 = provider.capturedRequests[2];
      final deltas3 = [
        for (var i = 0; i < req3.messages.length; i++)
          if (req3.messages[i].id.startsWith('sys_delta_')) i,
      ];
      expect(deltas3, hasLength(2));
      final lastDeltaIdx = deltas3.last;
      expect(req3.messages[lastDeltaIdx].addedTools.map((t) => t.name), [
        'third_tool',
      ]);
      expect(req3.messages[lastDeltaIdx + 1].role, AgentRole.user);
      expect(req3.messages[lastDeltaIdx + 1].content, '跟进消息');
    });

    test('达到 maxTurns 收尾轮通过 disableToolCalling 保留顶层 tools 前缀', () async {
      final registry = ToolRegistry()
        ..register(_NamedTestTool(name: 'tool_a', description: 'Tool A'));
      var turn = 0;
      final provider = _MidConversationCapableMockProvider(
        modelId: 'gemini-4-hydrogen',
        onRequest: (messages, tools, disableToolCalling) {
          turn++;
          if (turn == 1) {
            return [
              ToolCallEvent(
                const ToolCall(id: 'c1', name: 'tool_a', arguments: {}),
              ),
            ];
          }
          return [ContentDeltaEvent('最终总结')];
        },
      );
      final preset = AgentPreset(
        id: 'wrap',
        name: 'Wrap',
        description: '',
        systemPrompt: 'S',
        enabledToolNames: const ['tool_a'],
      );
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: preset,
        maxTurns: 1,
      );

      await harness.send('开始').toList();
      expect(provider.capturedRequests, hasLength(2));
      expect(provider.capturedRequests[0].disableToolCalling, isFalse);
      expect(provider.capturedRequests[1].disableToolCalling, isTrue);
      // 顶层 tools 在收尾轮仍保持与首轮一致
      expect(provider.capturedRequests[1].tools.map((t) => t.name), ['tool_a']);
    });
  });

  group('Phase 3 并发调度、截断熔断与双队列', () {
    test('并行安全工具使用 Future.wait 并发执行并严格按原始顺序写回 _messages', () async {
      final registry = ToolRegistry();
      final startedOrder = <String>[];
      final finishA = Completer<void>();
      final finishB = Completer<void>();
      final toolA = _DelayedTestTool(
        name: 'read_a',
        mode: ToolExecutionMode.parallel,
        onExecute: () async {
          startedOrder.add('a');
          await finishA.future;
          return 'res_a';
        },
      );
      final toolB = _DelayedTestTool(
        name: 'read_b',
        mode: ToolExecutionMode.parallel,
        onExecute: () async {
          startedOrder.add('b');
          // B 先完成，但最终顺序必须仍然是 A 在 B 之前
          await finishB.future;
          return 'res_b';
        },
      );
      registry.registerAll([toolA, toolB]);

      var turn = 0;
      final provider = MockLlmProvider((messages, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'read_a', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c2', name: 'read_b', arguments: {}),
            ),
          ];
        }
        return [ContentDeltaEvent('done')];
      });
      const preset = AgentPreset(
        id: 'par',
        name: 'Parallel',
        description: '',
        systemPrompt: 'S',
        enabledToolNames: ['read_a', 'read_b'],
      );
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: preset,
        retryBaseDelay: Duration.zero,
      );

      final eventsFuture = harness.send('go').toList();
      await Future<void>.delayed(Duration.zero);
      // 两个工具均已同时启动（未阻塞等待 A 完成才启动 B）
      expect(startedOrder, ['a', 'b']);

      // 先完成 B，再完成 A
      finishB.complete();
      await Future<void>.delayed(Duration.zero);
      finishA.complete();

      final events = await eventsFuture;
      expect(events.whereType<TurnEndEvent>(), hasLength(1));
      final toolMsgs = harness.messages
          .where((m) => m.role == AgentRole.tool)
          .toList();
      expect(toolMsgs.map((m) => m.content).toList(), ['res_a', 'res_b']);
      expect(toolMsgs.map((m) => m.toolCallId).toList(), ['c1', 'c2']);
    });

    test('含 sequential 工具时整批串行按序执行', () async {
      final registry = ToolRegistry();
      final log = <String>[];
      registry.registerAll([
        _DelayedTestTool(
          name: 'seq_a',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            log.add('start_a');
            await Future<void>.delayed(const Duration(milliseconds: 5));
            log.add('end_a');
            return 'a';
          },
        ),
        _DelayedTestTool(
          name: 'par_b',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            log.add('start_b');
            log.add('end_b');
            return 'b';
          },
        ),
      ]);

      var turn = 0;
      final provider = MockLlmProvider((_, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'seq_a', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c2', name: 'par_b', arguments: {}),
            ),
          ];
        }
        return [ContentDeltaEvent('done')];
      });
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'seq',
          name: 'Seq',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['seq_a', 'par_b'],
        ),
        retryBaseDelay: Duration.zero,
      );
      await harness.send('go').toList();
      expect(log, ['start_a', 'end_a', 'start_b', 'end_b']);
    });

    test('混合批次 [par_a, par_b, seq_c] 先并发执行前段并行工具再执行串行屏障', () async {
      final registry = ToolRegistry();
      final eventsLog = <String>[];
      final finishA = Completer<void>();
      final finishB = Completer<void>();
      registry.registerAll([
        _DelayedTestTool(
          name: 'par_a',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            eventsLog.add('start_a');
            await finishA.future;
            eventsLog.add('end_a');
            return 'res_a';
          },
        ),
        _DelayedTestTool(
          name: 'par_b',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            eventsLog.add('start_b');
            await finishB.future;
            eventsLog.add('end_b');
            return 'res_b';
          },
        ),
        _DelayedTestTool(
          name: 'seq_c',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            eventsLog.add('start_c');
            eventsLog.add('end_c');
            return 'res_c';
          },
        ),
      ]);

      var turn = 0;
      final provider = MockLlmProvider((_, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'par_a', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c2', name: 'par_b', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c3', name: 'seq_c', arguments: {}),
            ),
          ];
        }
        return [ContentDeltaEvent('done')];
      });
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'mixed_front_par',
          name: 'MixedFrontPar',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['par_a', 'par_b', 'seq_c'],
        ),
        retryBaseDelay: Duration.zero,
      );

      final runFuture = harness.send('go').toList();
      await Future<void>.delayed(Duration.zero);
      // par_a 和 par_b 并发启动，且 seq_c 尚未启动
      expect(eventsLog, ['start_a', 'start_b']);

      // B 先于 A 完成，仍需等整段并行完成后才启动 seq_c
      finishB.complete();
      await Future<void>.delayed(Duration.zero);
      expect(eventsLog, ['start_a', 'start_b', 'end_b']);

      finishA.complete();
      await runFuture;
      expect(eventsLog, [
        'start_a',
        'start_b',
        'end_b',
        'end_a',
        'start_c',
        'end_c',
      ]);

      final toolMsgs = harness.messages
          .where((m) => m.role == AgentRole.tool)
          .toList();
      expect(toolMsgs.map((m) => m.toolCallId).toList(), ['c1', 'c2', 'c3']);
      expect(toolMsgs.map((m) => m.content).toList(), [
        'res_a',
        'res_b',
        'res_c',
      ]);
    });

    test('混合批次 [seq_a, par_b, par_c] 等待串行屏障后再并发执行后段并行工具', () async {
      final registry = ToolRegistry();
      final eventsLog = <String>[];
      final finishA = Completer<void>();
      final finishB = Completer<void>();
      final finishC = Completer<void>();
      registry.registerAll([
        _DelayedTestTool(
          name: 'seq_a',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            eventsLog.add('start_a');
            await finishA.future;
            eventsLog.add('end_a');
            return 'res_a';
          },
        ),
        _DelayedTestTool(
          name: 'par_b',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            eventsLog.add('start_b');
            await finishB.future;
            eventsLog.add('end_b');
            return 'res_b';
          },
        ),
        _DelayedTestTool(
          name: 'par_c',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            eventsLog.add('start_c');
            await finishC.future;
            eventsLog.add('end_c');
            return 'res_c';
          },
        ),
      ]);

      var turn = 0;
      final provider = MockLlmProvider((_, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'seq_a', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c2', name: 'par_b', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c3', name: 'par_c', arguments: {}),
            ),
          ];
        }
        return [ContentDeltaEvent('done')];
      });
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'mixed_back_par',
          name: 'MixedBackPar',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['seq_a', 'par_b', 'par_c'],
        ),
        retryBaseDelay: Duration.zero,
      );

      final runFuture = harness.send('go').toList();
      await Future<void>.delayed(Duration.zero);
      expect(eventsLog, ['start_a']);

      finishA.complete();
      await Future<void>.delayed(Duration.zero);
      // seq_a 完成后 par_b 和 par_c 同时启动
      expect(eventsLog, ['start_a', 'end_a', 'start_b', 'start_c']);

      finishC.complete();
      await Future<void>.delayed(Duration.zero);
      finishB.complete();
      await runFuture;

      final toolMsgs = harness.messages
          .where((m) => m.role == AgentRole.tool)
          .toList();
      expect(toolMsgs.map((m) => m.toolCallId).toList(), ['c1', 'c2', 'c3']);
      expect(toolMsgs.map((m) => m.content).toList(), [
        'res_a',
        'res_b',
        'res_c',
      ]);
    });

    test('旧 Danbooru 别名工具与串行工具混排时按目标并行模式并发调度', () async {
      final registry = ToolRegistry();
      final started = <String>[];
      final finishFirst = Completer<void>();
      final finishSecond = Completer<void>();
      var danbooruCalls = 0;
      registry.registerAll([
        _DelayedTestTool(
          name: 'danbooru_tags',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            final idx = ++danbooruCalls;
            started.add('danbooru_$idx');
            if (idx == 1) {
              await finishFirst.future;
              return 'search_ok';
            }
            await finishSecond.future;
            return 'related_ok';
          },
        ),
        _DelayedTestTool(
          name: 'seq_update',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            started.add('seq_update');
            return 'updated';
          },
        ),
      ]);

      var turn = 0;
      final provider = MockLlmProvider((_, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(
                id: 'c1',
                name: 'danbooru_search_tags',
                arguments: {'query': 'maid'},
              ),
            ),
            ToolCallEvent(
              const ToolCall(
                id: 'c2',
                name: 'danbooru_related_tags',
                arguments: {
                  'tags': ['maid'],
                },
              ),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c3', name: 'seq_update', arguments: {}),
            ),
          ];
        }
        return [ContentDeltaEvent('done')];
      });
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'alias_par',
          name: 'AliasPar',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['danbooru_tags', 'seq_update'],
        ),
        retryBaseDelay: Duration.zero,
      );

      final runFuture = harness.send('go').toList();
      await Future<void>.delayed(Duration.zero);
      // 两个旧别名解析到并行工具 danbooru_tags 后同时启动，seq_update 尚未开始
      expect(started, ['danbooru_1', 'danbooru_2']);

      finishFirst.complete();
      finishSecond.complete();
      await runFuture;
      expect(started, ['danbooru_1', 'danbooru_2', 'seq_update']);
    });

    test('前段执行期间取消运行会跳过后续分段并记录中断结果', () async {
      final registry = ToolRegistry();
      final started = <String>[];
      final finishFirst = Completer<void>();
      registry.registerAll([
        _DelayedTestTool(
          name: 'seq_first',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            started.add('first');
            await finishFirst.future;
            return 'first_done';
          },
        ),
        _DelayedTestTool(
          name: 'par_later',
          mode: ToolExecutionMode.parallel,
          onExecute: () async {
            started.add('later');
            return 'later_done';
          },
        ),
      ]);

      var turn = 0;
      final provider = MockLlmProvider((_, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'seq_first', arguments: {}),
            ),
            ToolCallEvent(
              const ToolCall(id: 'c2', name: 'par_later', arguments: {}),
            ),
          ];
        }
        return [ContentDeltaEvent('done')];
      });
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'cancel_seg',
          name: 'CancelSeg',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['seq_first', 'par_later'],
        ),
        retryBaseDelay: Duration.zero,
      );

      final runFuture = harness.send('go').toList();
      await Future<void>.delayed(Duration.zero);
      expect(started, ['first']);

      harness.abort();
      finishFirst.complete();
      await runFuture;

      expect(started, ['first']);
      final toolMsgs = harness.messages
          .where((m) => m.role == AgentRole.tool)
          .toList();
      expect(toolMsgs, hasLength(2));
      expect(toolMsgs[1].isError, isTrue);
      expect(toolMsgs[1].content, contains('中断'));
    });

    test('ResponseTruncatedEvent 熔断工具执行并回写错误提示让模型自愈重试', () async {
      final registry = ToolRegistry();
      var executed = 0;
      registry.register(
        _DelayedTestTool(
          name: 'danger',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            executed++;
            return 'ok';
          },
        ),
      );
      var turn = 0;
      final provider = MockLlmProvider((_, _) {
        turn++;
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'danger', arguments: {}),
            ),
            const ResponseTruncatedEvent('length'),
          ];
        }
        return [ContentDeltaEvent('已修正重新生成')];
      });
      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'trunc',
          name: 'Trunc',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['danger'],
        ),
        retryBaseDelay: Duration.zero,
      );

      final events = await harness.send('go').toList();
      expect(executed, 0);
      final toolResult = events.whereType<ToolResultEvent>().single.result;
      expect(toolResult.isError, isTrue);
      expect(toolResult.content, contains('参数可能被截断'));
      expect(
        events.whereType<TurnEndEvent>().single.finalMessage.content,
        '已修正重新生成',
      );
    });

    test('运行中双队列：steering 在工具轮后立即插话纠偏，followUp 在任务完成后顺延执行', () async {
      final registry = ToolRegistry();
      final toolStarted = Completer<void>();
      final allowToolFinish = Completer<void>();
      registry.register(
        _DelayedTestTool(
          name: 'step_tool',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            if (!toolStarted.isCompleted) toolStarted.complete();
            await allowToolFinish.future;
            return 'tool_done';
          },
        ),
      );

      var turn = 0;
      final seenUserMessages = <List<String>>[];
      final provider = MockLlmProvider((messages, _) {
        turn++;
        seenUserMessages.add([
          for (final m in messages)
            if (m.role == AgentRole.user) m.content,
        ]);
        if (turn == 1) {
          return [
            ToolCallEvent(
              const ToolCall(id: 'c1', name: 'step_tool', arguments: {}),
            ),
          ];
        }
        if (turn == 2) {
          return [ContentDeltaEvent('收到纠偏，完成第一段')];
        }
        return [ContentDeltaEvent('顺延任务完成')];
      });

      final harness = AgentHarness(
        tools: registry,
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'queue',
          name: 'Queue',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: ['step_tool'],
        ),
        retryBaseDelay: Duration.zero,
      );

      final eventsFuture = harness.send('初始任务').toList();
      await toolStarted.future;
      expect(harness.isRunning, isTrue);

      harness.enqueueSteering('中途纠偏指令');
      harness.enqueueFollowUp('顺延追问');
      expect(harness.steeringQueueLength, 1);
      expect(harness.followUpQueueLength, 1);

      allowToolFinish.complete();
      final events = await eventsFuture;

      expect(turn, 3);
      expect(seenUserMessages[1], ['初始任务', '中途纠偏指令']);
      expect(seenUserMessages[2], ['初始任务', '中途纠偏指令', '顺延追问']);
      expect(events.whereType<TurnEndEvent>(), hasLength(2));
      expect(harness.isRunning, isFalse);
      expect(harness.steeringQueueLength, 0);
      expect(harness.followUpQueueLength, 0);
    });

    test(
      'promoteFollowUpToSteering 将顺延消息提前至下轮工具结束后发送，removeQueuedInput 可取消排队',
      () async {
        final toolStarted = Completer<void>();
        final allowToolFinish = Completer<void>();
        final registry = ToolRegistry()
          ..register(
            _DelayedTestTool(
              name: 'step_tool',
              mode: ToolExecutionMode.parallel,
              onExecute: () async {
                toolStarted.complete();
                await allowToolFinish.future;
                return 'tool-done';
              },
            ),
          );

        var turn = 0;
        final seenUserMessages = <List<String>>[];
        final provider = MockLlmProvider((messages, _) {
          turn++;
          seenUserMessages.add([
            for (final m in messages)
              if (m.role == AgentRole.user) m.content,
          ]);
          if (turn == 1) {
            return [
              ToolCallEvent(
                const ToolCall(id: 'c1', name: 'step_tool', arguments: {}),
              ),
            ];
          }
          return [ContentDeltaEvent('完成回复 $turn')];
        });

        final harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: const AgentPreset(
            id: 'queue_promote',
            name: 'QueuePromote',
            description: '',
            systemPrompt: 'S',
            enabledToolNames: ['step_tool'],
          ),
          retryBaseDelay: Duration.zero,
        );

        final eventsFuture = harness.send('初始任务').toList();
        await toolStarted.future;

        harness.enqueueFollowUp('提升插队消息');
        harness.enqueueFollowUp('取消掉的消息');
        harness.enqueueFollowUp('保留顺延消息');
        expect(harness.queuedFollowUpInputs.length, 3);

        final promoteId = harness.queuedFollowUpInputs[0].id;
        final removeId = harness.queuedFollowUpInputs[1].id;
        expect(harness.promoteFollowUpToSteering(promoteId), isTrue);
        expect(harness.removeQueuedInput(removeId), isTrue);
        expect(harness.queuedSteeringInputs.map((e) => e.text), ['提升插队消息']);
        expect(harness.queuedFollowUpInputs.map((e) => e.text), ['保留顺延消息']);

        allowToolFinish.complete();
        await eventsFuture;

        expect(turn, 3);
        expect(seenUserMessages[1], ['初始任务', '提升插队消息']);
        expect(seenUserMessages[2], ['初始任务', '提升插队消息', '保留顺延消息']);
      },
    );

    test('addInfoMessage 本地斜杠提示保留在历史中但不发送给 LLM 提供商', () async {
      final capturedRequests = <List<AgentMessage>>[];
      final provider = MockLlmProvider((messages, _) {
        capturedRequests.add(List<AgentMessage>.from(messages));
        return [ContentDeltaEvent('收到')];
      });
      final harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        initialPreset: const AgentPreset(
          id: 'info_filter',
          name: 'InfoFilter',
          description: '',
          systemPrompt: 'S',
          enabledToolNames: [],
        ),
        retryBaseDelay: Duration.zero,
      );

      harness.addInfoMessage('/help 输出说明');
      await harness.send('你好').toList();
      harness.addInfoMessage('/params 输出参数');
      await harness.send('继续').toList();

      expect(harness.messages.where((m) => m.isLocalInfoMessage), hasLength(2));
      for (final req in capturedRequests) {
        expect(req.where((m) => m.isLocalInfoMessage), isEmpty);
        expect(
          req.where(
            (m) => m.content.contains('/help') || m.content.contains('/params'),
          ),
          isEmpty,
        );
      }
      harness.dispose();
    });
  });

  group('Steering turn-budget reset and attachment sourceFilePath preservation', () {
    test(
      'steering during maxTurns wrap-up turn resets budget and re-enables tools',
      () async {
        var toolExecutions = 0;
        final tool = _DelayedTestTool(
          name: 'ping',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            toolExecutions++;
            return 'pong-$toolExecutions';
          },
        );
        final registry = ToolRegistry()..register(tool);
        late AgentHarness harness;
        var callCount = 0;
        final seenToolCounts = <int>[];

        final provider = _MidConversationCapableMockProvider(
          modelId: 'mock',
          onRequest: (messages, tools, disableToolCalling) {
            callCount++;
            seenToolCounts.add(disableToolCalling ? 0 : tools.length);
            if (callCount == 1) {
              // First turn: call tool (hits maxTurns = 1).
              return [
                ToolCallEvent(
                  const ToolCall(id: 'c1', name: 'ping', arguments: {}),
                ),
              ];
            }
            if (callCount == 2) {
              // Wrap-up turn (no tools). User steers during this wrap-up turn!
              harness.enqueueSteering('请再调用一次 ping');
              return [ContentDeltaEvent('收尾回复')];
            }
            if (callCount == 3) {
              // Steered turn must have tools re-enabled and can invoke tool again.
              return [
                ToolCallEvent(
                  const ToolCall(id: 'c2', name: 'ping', arguments: {}),
                ),
              ];
            }
            return [ContentDeltaEvent('新轮次完成')];
          },
        );

        harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: const AgentPreset(
            id: 'test',
            name: 'Test',
            description: '',
            systemPrompt: '',
            enabledToolNames: ['ping'],
          ),
        )..maxTurns = 1;

        final events = await harness.send('开始').toList();
        expect(events.whereType<ErrorEvent>(), isEmpty);
        expect(toolExecutions, 2);
        // Call 1: tools enabled; Call 2: wrap-up (disabled); Call 3: steered (re-enabled); Call 4: wrap-up (disabled)
        expect(seenToolCounts, [1, 0, 1, 0]);
        expect(provider.capturedRequests[1].disableToolCalling, isTrue);
        expect(provider.capturedRequests[2].disableToolCalling, isFalse);
        expect(provider.capturedRequests[2].tools, hasLength(1));
        harness.dispose();
      },
    );

    test(
      'steering queued during maxTurns-th tool batch skips wrap-up nudge and runs with tools',
      () async {
        late AgentHarness harness;
        var toolExecutions = 0;
        final tool = _DelayedTestTool(
          name: 'ping',
          mode: ToolExecutionMode.sequential,
          onExecute: () async {
            toolExecutions++;
            if (toolExecutions == 1) {
              // Steer arrives while the maxTurns-th tool batch is executing.
              harness.enqueueSteering('改用新参数再查一次');
            }
            return 'pong-$toolExecutions';
          },
        );
        final registry = ToolRegistry()..register(tool);
        var callCount = 0;
        final seenToolCounts = <int>[];

        final provider = _MidConversationCapableMockProvider(
          modelId: 'mock',
          onRequest: (messages, tools, disableToolCalling) {
            callCount++;
            seenToolCounts.add(disableToolCalling ? 0 : tools.length);
            if (callCount == 1) {
              return [
                ToolCallEvent(
                  const ToolCall(id: 'c1', name: 'ping', arguments: {}),
                ),
              ];
            }
            if (callCount == 2) {
              // Should NOT be in wrap-up mode; tools must remain enabled.
              return [
                ToolCallEvent(
                  const ToolCall(id: 'c2', name: 'ping', arguments: {}),
                ),
              ];
            }
            return [ContentDeltaEvent('完成')];
          },
        );

        harness = AgentHarness(
          tools: registry,
          provider: provider,
          initialPreset: const AgentPreset(
            id: 'test',
            name: 'Test',
            description: '',
            systemPrompt: '',
            enabledToolNames: ['ping'],
          ),
        )..maxTurns = 1;

        await harness.send('开始').toList();
        expect(toolExecutions, 2);
        expect(seenToolCounts, [1, 1, 0]);
        expect(provider.capturedRequests[1].disableToolCalling, isFalse);
        harness.dispose();
      },
    );

    test(
      'AgentMessageImage.copyWith and onAttachmentsExternalized preserve sourceFilePath',
      () async {
        const original = AgentMessageImage(
          base64: 'QUJD',
          mimeType: 'image/png',
          fileName: 'clip.gif',
          caption: 'preview',
          mediaKind: 'image',
          sourceFilePath: '/workspace/output/clip.gif',
        );
        final copied = original.copyWith(base64: '', filePath: '/cache/1.png');
        expect(copied.base64, '');
        expect(copied.filePath, '/cache/1.png');
        expect(copied.sourceFilePath, '/workspace/output/clip.gif');
        expect(copied.fileName, 'clip.gif');
        expect(copied.caption, 'preview');

        final mediaTool = _ImageEmittingTestTool(
          name: 'emit_img',
          image: original,
        );
        final registry = ToolRegistry()..register(mediaTool);
        var call = 0;
        final recorder = _ExternalizingSessionRecorder();
        final harness = AgentHarness(
          tools: registry,
          recorder: recorder,
          initialPreset: const AgentPreset(
            id: 'test',
            name: 'Test',
            description: '',
            systemPrompt: '',
            enabledToolNames: ['emit_img'],
          ),
          provider: _MidConversationCapableMockProvider(
            modelId: 'mock',
            onRequest: (_, _, _) {
              call++;
              if (call == 1) {
                return [
                  ToolCallEvent(
                    const ToolCall(id: 'c1', name: 'emit_img', arguments: {}),
                  ),
                ];
              }
              return [ContentDeltaEvent('done')];
            },
          ),
        );

        await harness.send('user img', images: const [original]).toList();

        final userMsg = harness.messages.firstWhere(
          (m) => m.role == AgentRole.user,
        );
        expect(userMsg.images.single.base64, '');
        expect(userMsg.images.single.filePath, '/cache/${userMsg.id}_0.png');
        expect(
          userMsg.images.single.sourceFilePath,
          '/workspace/output/clip.gif',
        );

        final toolMsg = harness.messages.firstWhere(
          (m) => m.role == AgentRole.tool,
        );
        expect(toolMsg.images.single.base64, '');
        expect(toolMsg.images.single.filePath, '/cache/${toolMsg.id}_0.png');
        expect(
          toolMsg.images.single.sourceFilePath,
          '/workspace/output/clip.gif',
        );
        harness.dispose();
      },
    );
  });
}

class _ImageEmittingTestTool extends AgentTool {
  final AgentMessageImage image;

  const _ImageEmittingTestTool({required super.name, required this.image})
    : super(
        label: name,
        description: name,
        parameters: const {'type': 'object', 'properties': <String, Object?>{}},
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(
    toolCallId: toolCallId,
    toolName: name,
    content: 'ok',
    displayInChat: true,
    sendImageToLlm: false,
    images: [image],
  );
}

class _ExternalizingSessionRecorder extends SessionRecorder {
  @override
  void recordMessage(
    AgentMessage message, {
    String? provider,
    String? model,
    void Function(ExternalizedMessageAttachments)? onAttachmentsExternalized,
  }) {
    if (onAttachmentsExternalized != null && message.images.isNotEmpty) {
      onAttachmentsExternalized(
        ExternalizedMessageAttachments(
          userImagePaths: {0: '/cache/${message.id}_0.png'},
        ),
      );
    }
  }

  @override
  void recordModelChange(String provider, String modelId) {}

  @override
  void recordThinkingLevelChange(String level) {}

  @override
  void startNewSession() {}

  @override
  void rewindToMessageCount(int keepCount) {}
}

class _DelayedTestTool extends AgentTool {
  final Future<String> Function() onExecute;

  const _DelayedTestTool({
    required super.name,
    required ToolExecutionMode mode,
    required this.onExecute,
  }) : super(
         label: name,
         description: name,
         parameters: const {
           'type': 'object',
           'properties': <String, Object?>{},
         },
         executionMode: mode,
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(
    toolCallId: toolCallId,
    toolName: name,
    content: await onExecute(),
  );
}

class _NamedTestTool extends AgentTool {
  const _NamedTestTool({required super.name, required super.description})
    : super(
        label: name,
        parameters: const {'type': 'object', 'properties': <String, Object?>{}},
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async => ToolResult(toolCallId: toolCallId, content: 'ok');
}

class _CapturedMidConvRequest {
  final List<AgentMessage> messages;
  final List<AgentTool> tools;
  final bool disableToolCalling;

  const _CapturedMidConvRequest({
    required this.messages,
    required this.tools,
    required this.disableToolCalling,
  });
}

class _MidConversationCapableMockProvider extends LlmProvider
    implements LlmMidConversationCapable {
  @override
  final String modelId;
  final List<HarnessEvent> Function(
    List<AgentMessage> messages,
    List<AgentTool> tools,
    bool disableToolCalling,
  )
  onRequest;
  final List<_CapturedMidConvRequest> capturedRequests = [];

  _MidConversationCapableMockProvider({
    required this.modelId,
    required this.onRequest,
  });

  @override
  bool get supportsMidConversationSystemInput => true;

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  }) => streamChatWithOptions(
    messages: messages,
    tools: tools,
    temperature: temperature,
    promptCacheKey: promptCacheKey,
  );

  @override
  Stream<HarnessEvent> streamChatWithOptions({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
    bool disableToolCalling = false,
  }) async* {
    capturedRequests.add(
      _CapturedMidConvRequest(
        messages: List<AgentMessage>.from(messages),
        tools: List<AgentTool>.from(tools),
        disableToolCalling: disableToolCalling,
      ),
    );
    for (final evt in onRequest(messages, tools, disableToolCalling)) {
      yield evt;
    }
  }
}
