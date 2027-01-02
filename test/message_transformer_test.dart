import 'dart:convert';
import 'dart:io';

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

    test(
      '!allowImagesInErrorToolResult 仅迁移可发给模型的附件（含主图与外置文件），Anthropic 最终请求不含仅聊天图',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'msg_transformer_err_img_',
        );
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final primaryBlockedFile = File('${tempDir.path}/primary_blocked.png');
        final extraVisionFile = File('${tempDir.path}/extra_vision.png');
        final extraChatOnlyFile = File('${tempDir.path}/extra_chat_only.png');
        final primaryVisionFile = File('${tempDir.path}/primary_vision.png');

        final primaryBlockedBytes = utf8.encode('PRIMARY_BLOCKED');
        final extraVisionBytes = utf8.encode('EXTRA_VISION_FILE');
        final extraChatOnlyBytes = utf8.encode('EXTRA_CHAT_ONLY_FILE');
        final primaryVisionBytes = utf8.encode('PRIMARY_VISION_FILE');

        await primaryBlockedFile.writeAsBytes(primaryBlockedBytes);
        await extraVisionFile.writeAsBytes(extraVisionBytes);
        await extraChatOnlyFile.writeAsBytes(extraChatOnlyBytes);
        await primaryVisionFile.writeAsBytes(primaryVisionBytes);

        final inlineVisionB64 = base64Encode(utf8.encode('INLINE_VISION'));
        final inlineChatOnlyB64 = base64Encode(utf8.encode('INLINE_CHAT_ONLY'));
        final extraVisionB64 = base64Encode(extraVisionBytes);
        final primaryVisionB64 = base64Encode(primaryVisionBytes);

        final tMixedPipeline = AgentMessage(
          id: 't_mixed',
          role: AgentRole.tool,
          toolCallId: 'c1',
          toolName: 'run_pipeline',
          isError: true,
          content: 'step3 failed',
          displayInChat: true,
          sendImageToLlm: true,
          images: [
            AgentMessageImage(
              base64: inlineVisionB64,
              mimeType: 'image/png',
              displayInChat: false,
              sendImageToLlm: true,
            ),
            AgentMessageImage(
              base64: inlineChatOnlyB64,
              mimeType: 'image/png',
              displayInChat: true,
              sendImageToLlm: false,
            ),
          ],
        );

        final tExternalPrimaryBlocked = AgentMessage(
          id: 't_ext_blocked_primary',
          role: AgentRole.tool,
          toolCallId: 'c2',
          toolName: 'run_pipeline',
          isError: true,
          content: 'failed with external files',
          imageFilePath: primaryBlockedFile.path,
          imageMimeType: 'image/png',
          displayInChat: true,
          sendImageToLlm: false,
          images: [
            AgentMessageImage(
              base64: '',
              mimeType: 'image/png',
              filePath: extraVisionFile.path,
              displayInChat: false,
              sendImageToLlm: true,
            ),
            AgentMessageImage(
              base64: '',
              mimeType: 'image/png',
              filePath: extraChatOnlyFile.path,
              displayInChat: true,
              sendImageToLlm: false,
            ),
          ],
        );

        final tExternalPrimaryAllowed = AgentMessage(
          id: 't_ext_allowed_primary',
          role: AgentRole.tool,
          toolCallId: 'c3',
          toolName: 'run_pipeline',
          isError: true,
          content: 'failed with allowed primary',
          imageFilePath: primaryVisionFile.path,
          imageMimeType: 'image/png',
          displayInChat: false,
          sendImageToLlm: true,
          images: [
            AgentMessageImage(
              base64: inlineChatOnlyB64,
              mimeType: 'image/png',
              displayInChat: true,
              sendImageToLlm: false,
            ),
          ],
        );

        final msgs = [
          AgentMessage(id: 'u1', role: AgentRole.user, content: 'run'),
          AgentMessage(
            id: 'a1',
            role: AgentRole.assistant,
            toolCalls: const [
              ToolCall(id: 'c1', name: 'run_pipeline', arguments: {}),
              ToolCall(id: 'c2', name: 'run_pipeline', arguments: {}),
              ToolCall(id: 'c3', name: 'run_pipeline', arguments: {}),
            ],
          ),
          tMixedPipeline,
          tExternalPrimaryBlocked,
          tExternalPrimaryAllowed,
        ];

        final transformed = transformMessagesForTarget(
          msgs,
          targetProvider: 'anthropic',
          targetModel: 'claude-sonnet-4-5',
          supportsVision: true,
          allowImagesInErrorToolResult: false,
        );
        final preloaded = await preloadMessageImagesBase64(transformed);
        final encoded = AnthropicMessages.encodeMessages(
          transformed,
          preloadedBase64: preloaded,
        );

        final encodedImageData = <String>[];
        void collectImageBlocks(Object? content) {
          if (content is! List) return;
          for (final block in content) {
            if (block is! Map) continue;
            if (block['type'] == 'image') {
              final source = block['source'] as Map<Object?, Object?>?;
              final data = source?['data'];
              if (data is String) encodedImageData.add(data);
            } else if (block['type'] == 'tool_result') {
              collectImageBlocks(block['content']);
            }
          }
        }

        for (final msg in encoded.messages) {
          collectImageBlocks(msg['content']);
        }

        expect(encodedImageData, [
          inlineVisionB64,
          extraVisionB64,
          primaryVisionB64,
        ]);

        // 原始消息的 UI 展示与持久化原图保持不变
        expect(tMixedPipeline.resolvedToolImages, hasLength(2));
        expect(tMixedPipeline.chatDisplayImages, hasLength(1));
        expect(tMixedPipeline.visionToolImages, hasLength(1));
        expect(tExternalPrimaryBlocked.resolvedToolImages, hasLength(3));
        expect(tExternalPrimaryBlocked.chatDisplayImages, hasLength(2));
        expect(tExternalPrimaryAllowed.resolvedToolImages, hasLength(2));
        expect(tExternalPrimaryAllowed.chatDisplayImages, hasLength(1));
      },
    );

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

  group('MessageTransformer 尾部孤儿工具调用收尾', () {
    test('尾部存在未补齐 tool_result 及挂起 system 消息时，先补合成结果再刷新 system', () {
      final msgs = [
        AgentMessage(id: 'u1', role: AgentRole.user, content: 'run tools'),
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          toolCalls: const [
            ToolCall(id: 'c1', name: 'tool_a', arguments: {}),
            ToolCall(id: 'c2', name: 'tool_b', arguments: {}),
          ],
        ),
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          toolCallId: 'c1',
          toolName: 'tool_a',
          content: 'ok',
        ),
        AgentMessage(
          id: 'sys_tail',
          role: AgentRole.system,
          content: 'tail system note',
        ),
      ];

      final transformed = transformMessagesForTarget(
        msgs,
        targetProvider: 'openai',
        targetModel: 'gpt-5',
        supportsVision: false,
        allowImagesInErrorToolResult: false,
      );
      expect(transformed.map((m) => m.role).toList(), [
        AgentRole.user,
        AgentRole.assistant,
        AgentRole.tool,
        AgentRole.tool,
        AgentRole.system,
      ]);
      expect(transformed[2].toolCallId, 'c1');
      expect(transformed[3].toolCallId, 'c2');
      expect(transformed[3].isError, isTrue);
      expect(transformed[4].id, 'sys_tail');
    });
  });
}
