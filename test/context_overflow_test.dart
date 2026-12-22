import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/context_overflow.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

import 'helpers/fake_agent_harness.dart' show MockLlmProvider;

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
  });
}
