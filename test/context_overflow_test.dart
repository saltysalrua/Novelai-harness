import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/context_overflow.dart';
import 'package:novelai_harness/core/harness/providers/llm_provider.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

import 'helpers/fake_agent_harness.dart' show MockLlmProvider;

class _ControllableSummaryProvider extends LlmProvider {
  final List<Completer<List<HarnessEvent>>> gates = [];
  int activeCalls = 0;
  int maxConcurrentCalls = 0;

  @override
  String get modelId => 'mock-summary';

  @override
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    bool disableToolCalling = false,
    String? promptCacheKey,
  }) async* {
    activeCalls++;
    if (activeCalls > maxConcurrentCalls) {
      maxConcurrentCalls = activeCalls;
    }
    final gate = Completer<List<HarnessEvent>>();
    gates.add(gate);
    try {
      final events = await gate.future;
      for (final evt in events) {
        yield evt;
      }
    } finally {
      activeCalls--;
    }
  }
}

void main() {
  group('context_overflow patterns', () {
    test('识别主流供应商上下文溢出报错并排除限流误报', () {
      const positives = [
        'prompt is too long: 205000 tokens > 200000 maximum',
        'request_too_large: input exceeded limit',
        'This request exceeds the context window of this model.',
        'This model\'s maximum context length is 128000 tokens.',
        'context_length_exceeded',
        'Input token count (150000) exceeds the maximum number of tokens allowed',
        'Range of input length should be [1, 32768]',
        'HTTP 413: Payload too large',
        'num_ctx exceeded limit',
      ];
      for (final msg in positives) {
        expect(isExplicitContextOverflow(msg), isTrue, reason: msg);
      }

      const negatives = [
        'Rate limit exceeded: please retry after 10s',
        'HTTP 429 Too Many Requests: tokens per minute exceeded',
        'ThrottlingException: TPM limit reached',
        'Quota exceeded for billing period',
        'Invalid API key provided',
      ];
      for (final msg in negatives) {
        expect(isExplicitContextOverflow(msg), isFalse, reason: msg);
      }
    });

    test('静默上下文溢出检测', () {
      expect(
        isSilentContextOverflow(
          const TokenUsage(input: 130000, output: 10),
          128000,
          truncatedByLength: false,
        ),
        isTrue,
      );
      expect(
        isSilentContextOverflow(
          const TokenUsage(input: 127000, output: 0),
          128000,
          truncatedByLength: true,
        ),
        isTrue,
      );
      expect(
        isSilentContextOverflow(
          const TokenUsage(input: 10000, output: 0),
          128000,
          truncatedByLength: true,
        ),
        isFalse,
      );
    });
  });

  group('AgentHarness overflow recovery', () {
    const preset = AgentPreset(
      id: 'overflow',
      name: 'Overflow',
      description: '',
      systemPrompt: 'S',
      enabledToolNames: [],
    );

    test('显式上下文溢出时执行单次强制压缩并重试成功，二次仍溢出则终止报错', () async {
      var calls = 0;
      final mainProvider = MockLlmProvider((messages, _) {
        if (messages.first.id == 'summarization_system') {
          return [ContentDeltaEvent('精简摘要')];
        }
        calls++;
        if (calls == 1) {
          return [const ErrorEvent('HTTP 400: prompt is too long')];
        }
        return [ContentDeltaEvent('压缩后重试成功')];
      });

      final h = AgentHarness(
        tools: ToolRegistry(),
        provider: mainProvider,
        initialPreset: preset,
        retryBaseDelay: Duration.zero,
      );
      h.restoreMessages([
        AgentMessage(id: 'u1', role: AgentRole.user, content: '旧消息 ' * 200),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          content: '旧回复 ' * 200,
        ),
      ]);

      final events = await h.send('新问题').toList();
      expect(events.whereType<CompactionEvent>(), hasLength(1));
      expect(events.whereType<ErrorEvent>(), isEmpty);
      expect(
        events.whereType<TurnEndEvent>().single.finalMessage.content,
        '压缩后重试成功',
      );
      expect(calls, 2);

      // 二次溢出不再无限循环压缩
      var overflowCalls = 0;
      final alwaysOverflow = MockLlmProvider((messages, _) {
        if (messages.first.id == 'summarization_system') {
          return [ContentDeltaEvent('精简摘要')];
        }
        overflowCalls++;
        return [const ErrorEvent('HTTP 413 Payload too large')];
      });
      final h2 = AgentHarness(
        tools: ToolRegistry(),
        provider: alwaysOverflow,
        initialPreset: preset,
        retryBaseDelay: Duration.zero,
      );
      h2.restoreMessages([
        AgentMessage(id: 'u1', role: AgentRole.user, content: '旧消息 ' * 200),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          content: '旧回复 ' * 200,
        ),
      ]);
      final e2 = await h2.send('还是溢出').toList();
      expect(overflowCalls, 2);
      expect(e2.whereType<CompactionEvent>(), hasLength(1));
      expect(
        e2.whereType<ErrorEvent>().single.code,
        HarnessErrorCode.contextWindowInsufficient,
      );
      h.dispose();
      h2.dispose();
    });

    test('软压缩运行中收到强制压缩请求时，保持单飞并在软压缩不足/失败后升级执行强制压缩', () async {
      final summaryProvider = _ControllableSummaryProvider();
      final mainProvider = MockLlmProvider((messages, _) {
        return [ContentDeltaEvent('ok')];
      });
      final h =
          AgentHarness(
              tools: ToolRegistry(),
              provider: mainProvider,
              initialPreset: preset,
            )
            ..compactionProvider = summaryProvider
            ..contextWindowTokens = 600
            ..compactionReserveTokens = 100
            ..compactionKeepRecentTokens = 200;

      h.restoreMessages([
        AgentMessage(id: 'u1', role: AgentRole.user, content: 'A ' * 180),
        AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'B ' * 180),
        AgentMessage(id: 'u2', role: AgentRole.user, content: 'C ' * 180),
        AgentMessage(id: 'a2', role: AgentRole.assistant, content: 'D ' * 180),
      ]);

      // 启动软压缩（挂起在第一个摘要请求）
      final softFuture = h.compactContext();
      await Future<void>.delayed(Duration.zero);
      expect(summaryProvider.gates, hasLength(1));

      // 软压缩在途期间并发发起两个强制压缩请求：应排队等待软压缩，不产生并行摘要请求
      final forcedFuture1 = h.compactContext(force: true);
      final forcedFuture2 = h.compactContext(force: true);
      await Future<void>.delayed(Duration.zero);
      expect(summaryProvider.gates, hasLength(1));
      expect(summaryProvider.maxConcurrentCalls, 1);

      // 让软压缩失败（返回 null），触发强制压缩升级
      summaryProvider.gates[0].complete([
        const ErrorEvent('temporary summary failure'),
      ]);
      final softEvt = await softFuture;
      expect(softEvt, isNull);

      await Future<void>.delayed(Duration.zero);
      expect(summaryProvider.gates, hasLength(2));
      expect(summaryProvider.maxConcurrentCalls, 1);

      // 完成强制压缩，两个 forcedFuture 合并共享同一结果
      summaryProvider.gates[1].complete([ContentDeltaEvent('极简摘要')]);
      final forcedEvt1 = await forcedFuture1;
      final forcedEvt2 = await forcedFuture2;
      expect(forcedEvt1, isNotNull);
      expect(forcedEvt1!.summary, '极简摘要');
      expect(forcedEvt2?.summary, '极简摘要');
      expect(summaryProvider.maxConcurrentCalls, 1);
      h.dispose();
    });

    test('软压缩在途期间发生上下文版本变更时，等待中的强制压缩不会执行过期升级', () async {
      final summaryProvider = _ControllableSummaryProvider();
      final mainProvider = MockLlmProvider((messages, _) {
        return [ContentDeltaEvent('ok')];
      });
      final h =
          AgentHarness(
              tools: ToolRegistry(),
              provider: mainProvider,
              initialPreset: preset,
            )
            ..compactionProvider = summaryProvider
            ..contextWindowTokens = 600
            ..compactionReserveTokens = 100
            ..compactionKeepRecentTokens = 200;

      h.restoreMessages([
        AgentMessage(id: 'u1', role: AgentRole.user, content: 'A ' * 180),
        AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'B ' * 180),
        AgentMessage(id: 'u2', role: AgentRole.user, content: 'C ' * 180),
        AgentMessage(id: 'a2', role: AgentRole.assistant, content: 'D ' * 180),
      ]);

      final softFuture = h.compactContext();
      await Future<void>.delayed(Duration.zero);
      expect(summaryProvider.gates, hasLength(1));

      final forcedFuture = h.compactContext(force: true);
      // 触发上下文版本失效
      h.memoryChanged();
      summaryProvider.gates[0].complete([const ErrorEvent('cancelled soft')]);

      expect(await softFuture, isNull);
      expect(await forcedFuture, isNull);
      // 不应发起第二次强制摘要请求
      expect(summaryProvider.gates, hasLength(1));
      h.dispose();
    });

    test('发送前超硬阈值且软压缩因保护最近消息无法切分时，升级强制压缩使本轮成功发送', () async {
      var chatCalls = 0;
      final mainProvider = MockLlmProvider((messages, _) {
        if (messages.first.id == 'summarization_system') {
          return [ContentDeltaEvent('简短摘要')];
        }
        chatCalls++;
        return [ContentDeltaEvent('升级强制压缩后发送成功')];
      });

      final h =
          AgentHarness(
              tools: ToolRegistry(),
              provider: mainProvider,
              initialPreset: preset,
              retryBaseDelay: Duration.zero,
            )
            ..contextWindowTokens = 500
            ..compactionReserveTokens = 100
            // 大于总消息 token，导致软压缩 _findCutIndex(force: false) 返回 0
            ..compactionKeepRecentTokens = 10000;

      h.restoreMessages([
        AgentMessage(id: 'u1', role: AgentRole.user, content: '旧问题 ' * 120),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          content: '旧回答 ' * 120,
        ),
      ]);

      final events = await h.send('新问题').toList();
      expect(events.whereType<ErrorEvent>(), isEmpty);
      expect(events.whereType<CompactionEvent>(), hasLength(1));
      expect(chatCalls, 1);
      expect(
        events.whereType<TurnEndEvent>().single.finalMessage.content,
        '升级强制压缩后发送成功',
      );
      h.dispose();
    });
  });
}
