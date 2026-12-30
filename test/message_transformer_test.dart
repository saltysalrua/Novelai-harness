import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/providers/anthropic_messages.dart';
import 'package:novelai_harness/core/harness/providers/message_transformer.dart';
import 'package:novelai_harness/core/harness/providers/provider_http_transport.dart';
import 'package:novelai_harness/core/harness/types.dart';

void main() {
  group('transformMessagesForTarget', () {
    test('跨模型/跨供应商切换时剥离异源思维链与加密签名，同源保留', () {
      final msgs = [
        AgentMessage(id: 'u1', role: AgentRole.user, content: 'hi'),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          provider: 'anthropic',
          model: 'claude-sonnet-4-5',
          content: 'let me check',
          thoughts: 'deep thought',
          thoughtSignature: 'sig_claude',
          reasoningRecords: const [
            ReasoningRecord(
              signature: 'sig_claude',
              content: [
                {'type': 'reasoning_text', 'text': 'deep thought'},
              ],
            ),
          ],
          toolCalls: const [
            ToolCall(
              id: 'c1',
              name: 'lookup',
              arguments: {'q': 'a'},
              thoughtSignature: 'tc_sig',
            ),
          ],
        ),
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          toolCallId: 'c1',
          content: 'ok',
        ),
      ];

      final crossModel = transformMessagesForTarget(
        msgs,
        targetProvider: 'openai',
        targetModel: 'gpt-5',
        supportsVision: true,
        allowImagesInErrorToolResult: true,
      );
      final cleaned = crossModel[1];
      expect(cleaned.thoughts, isEmpty);
      expect(cleaned.thoughtSignature, isNull);
      expect(cleaned.reasoningRecords, isEmpty);
      expect(cleaned.toolCalls!.single.thoughtSignature, isNull);
      expect(cleaned.content, 'let me check');

      final sameOrigin = transformMessagesForTarget(
        msgs,
        targetProvider: 'anthropic',
        targetModel: 'claude-sonnet-4-5',
        supportsVision: true,
        allowImagesInErrorToolResult: false,
      );
      expect(sameOrigin[1].thoughts, 'deep thought');
      expect(sameOrigin[1].thoughtSignature, 'sig_claude');
      expect(sameOrigin[1].reasoningRecords, hasLength(1));
      expect(sameOrigin[1].toolCalls!.single.thoughtSignature, 'tc_sig');
    });

    test('!supportsVision 时把 user 与 tool 图片统一降级为固定文本占位符', () {
      const img = AgentMessageImage(base64: 'aGk=');
      final msgs = [
        AgentMessage(
          id: 'u1',
          role: AgentRole.user,
          content: '看图',
          images: const [img],
        ),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          toolCalls: const [ToolCall(id: 'c1', name: 'view', arguments: {})],
        ),
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          toolCallId: 'c1',
          content: '截图完成',
          imageBase64: 'aGk=',
        ),
      ];

      final out = transformMessagesForTarget(
        msgs,
        targetProvider: 'deepseek',
        targetModel: 'deepseek-chat',
        supportsVision: false,
        allowImagesInErrorToolResult: true,
      );
      expect(out[0].hasVisionImages, isFalse);
      expect(out[0].content, contains(kUnsupportedVisionImagePlaceholder));
      expect(out[2].hasVisionImages, isFalse);
      expect(out[2].content, contains(kUnsupportedVisionImagePlaceholder));
    });

    test('!allowImagesInErrorToolResult 时把报错工具图剥离并移入后续 user 消息', () {
      final msgs = [
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          toolCalls: const [
            ToolCall(id: 'c1', name: 'edit', arguments: {}),
            ToolCall(id: 'c2', name: 'info', arguments: {}),
          ],
        ),
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          toolCallId: 'c1',
          toolName: 'edit',
          isError: true,
          content: '编辑失败但附带预览图',
          imageBase64: 'aGk=',
          imageMimeType: 'image/png',
        ),
        AgentMessage(
          id: 't2',
          role: AgentRole.tool,
          toolCallId: 'c2',
          toolName: 'info',
          isError: false,
          content: '附加信息',
        ),
        AgentMessage(id: 'u2', role: AgentRole.user, content: '请重试'),
      ];

      final out = transformMessagesForTarget(
        msgs,
        targetProvider: 'anthropic',
        targetModel: 'claude-sonnet-4-5',
        supportsVision: true,
        allowImagesInErrorToolResult: false,
      );
      // t1 图片已被剥离
      expect(out[1].role, AgentRole.tool);
      expect(out[1].isError, isTrue);
      expect(out[1].hasVisionImages, isFalse);
      expect(out[1].content, contains(kErrorToolImageMovedPlaceholder));
      // t2 仍在工具组内
      expect(out[2].id, 't2');
      // 紧跟在工具组后面的 synthetic user 消息携带了图片
      expect(out[3].role, AgentRole.user);
      expect(out[3].images, hasLength(1));
      expect(out[3].images.single.base64, 'aGk=');
      expect(out[4].id, 'u2');
    });

    test('Pass 2 修复孤儿 tool_call 并将夹在调用与结果间的 system 消息延后到闭合后', () {
      final msgs = [
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          toolCalls: const [
            ToolCall(id: 'c1', name: 'search', arguments: {}),
            ToolCall(id: 'c2', name: 'view', arguments: {}),
          ],
        ),
        AgentMessage(id: 'sys_mid', role: AgentRole.system, content: '中段系统提示'),
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          toolCallId: 'c1',
          content: 'c1 result',
        ),
        // 故意缺少 c2 的结果，直接到了下一条 user 消息
        AgentMessage(id: 'u2', role: AgentRole.user, content: '继续'),
      ];

      final out = transformMessagesForTarget(
        msgs,
        targetProvider: 'openai',
        targetModel: 'gpt-5',
        supportsVision: true,
        allowImagesInErrorToolResult: true,
      );

      expect(
        out.map((m) => '${m.role.value}:${m.toolCallId ?? m.id}').toList(),
        ['assistant:a1', 'tool:c1', 'tool:c2', 'system:sys_mid', 'user:u2'],
      );
      final synthetic = out[2];
      expect(synthetic.isError, isTrue);
      expect(synthetic.content, 'No result provided');
    });
  });

  group('ProviderHttpTransport retry signals', () {
    test(
      '409 被视为瞬态错误，parseRetryHeaders 优先解析 retry-after-ms 与 x-should-retry',
      () {
        expect(ProviderHttpTransport.isTransientStatus(409), isTrue);

        final msParsed = ProviderHttpTransport.parseRetryHeaders({
          'X-Should-Retry': 'true',
          'Retry-After-Ms': '1500',
          'Retry-After': '10',
        });
        expect(msParsed.serverShouldRetry, isTrue);
        expect(msParsed.retryAfter, const Duration(milliseconds: 1500));

        final secParsed = ProviderHttpTransport.parseRetryHeaders({
          'x-should-retry': 'false',
          'retry-after': '12',
        });
        expect(secParsed.serverShouldRetry, isFalse);
        expect(secParsed.retryAfter, const Duration(seconds: 12));

        final now = DateTime.utc(2026, 12, 14, 12, 0, 0);
        final dateParsed = ProviderHttpTransport.parseRetryHeaders({
          'retry-after': 'Mon, 14 Dec 2026 12:00:08 GMT',
        }, now: now);
        expect(dateParsed.retryAfter, const Duration(seconds: 8));
      },
    );
  });

  group('AnthropicMessages 角色交替与首条 assistant 守卫', () {
    test('encodeMessages 合并连续 assistant 并将 thinking 块排在非思考块之前且保留签名', () {
      final msgs = [
        AgentMessage(id: 'u1', role: AgentRole.user, content: 'hello'),
        AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'part 1'),
        AgentMessage(
          id: 'a2',
          role: AgentRole.assistant,
          content: 'part 2',
          thoughts: 'deep reason',
          thoughtSignature: 'sig_123',
        ),
        AgentMessage(id: 'u2', role: AgentRole.user, content: 'next'),
      ];

      final encoded = AnthropicMessages.encodeMessages(msgs);
      expect(encoded.messages.map((m) => m['role']).toList(), [
        'user',
        'assistant',
        'user',
      ]);
      final assistantContent =
          encoded.messages[1]['content'] as List<Map<String, dynamic>>;
      expect(assistantContent.map((b) => b['type']).toList(), [
        'thinking',
        'text',
        'text',
      ]);
      expect(assistantContent[0]['signature'], 'sig_123');
      expect(assistantContent[1]['text'], 'part 1');
      expect(assistantContent[2]['text'], 'part 2');
    });

    test('encodeMessages 遇到首条非 system 消息为 assistant 时前置最小 user 轮次', () {
      final msgs = [
        AgentMessage(id: 'sys', role: AgentRole.system, content: 'System'),
        AgentMessage(id: 'a1', role: AgentRole.assistant, content: 'legacy'),
        AgentMessage(id: 'u1', role: AgentRole.user, content: 'hi'),
      ];

      final encoded = AnthropicMessages.encodeMessages(msgs);
      expect(encoded.system, 'System');
      expect(encoded.messages.map((m) => m['role']).toList(), [
        'user',
        'assistant',
        'user',
      ]);
    });

    test('encodeChatMessages 合并连续 assistant 并守卫首条 assistant', () {
      final encoded = AnthropicMessages.encodeChatMessages([
        {'role': 'system', 'content': 'Sys'},
        {'role': 'assistant', 'content': 'first'},
        {'role': 'assistant', 'content': 'second'},
        {'role': 'user', 'content': 'question'},
      ]);

      expect(encoded.system, 'Sys');
      expect(encoded.messages.map((m) => m['role']).toList(), [
        'user',
        'assistant',
        'user',
      ]);
      final assistantBlocks =
          encoded.messages[1]['content'] as List<Map<String, dynamic>>;
      expect(assistantBlocks.map((b) => b['text']).toList(), [
        'first',
        'second',
      ]);
    });
  });
}
