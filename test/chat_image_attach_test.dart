import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_messages.dart';

import 'helpers/fake_agent_harness.dart';
import 'helpers/localized_test_app.dart';
import 'helpers/test_png_fixtures.dart';

Widget _buildTestApp(Widget child) => buildLocalizedTestApp(
  locale: const Locale('zh'),
  home: Scaffold(body: child),
);

MockLlmProvider _createMockProvider() =>
    MockLlmProvider((_, _) => [ContentDeltaEvent('收到图片')]);

void main() {
  group('AgentMessage 用户图片多模态序列化', () {
    test('toOpenAiJson 携带图片时 content 为 text + image_url 块数组', () {
      final msg = AgentMessage(
        id: 'u1',
        role: AgentRole.user,
        content: '看这张图',
        images: [
          const AgentMessageImage(base64: kTinyPngBase64),
          const AgentMessageImage(base64: 'AAAA', mimeType: 'image/jpeg'),
        ],
      );

      final json = msg.toOpenAiJson();
      final content = json['content'];
      expect(content, isA<List<dynamic>>());
      final blocks = content as List<dynamic>;
      expect(blocks.length, 3);
      expect(blocks[0], {'type': 'text', 'text': '看这张图'});
      expect(blocks[1], {
        'type': 'image_url',
        'image_url': {'url': 'data:image/png;base64,$kTinyPngBase64'},
      });
      expect(blocks[2], {
        'type': 'image_url',
        'image_url': {'url': 'data:image/jpeg;base64,AAAA'},
      });
    });

    test('空文本纯图片消息只发送 image_url 块', () {
      final msg = AgentMessage(
        id: 'u2',
        role: AgentRole.user,
        content: '',
        images: [const AgentMessageImage(base64: kTinyPngBase64)],
      );

      final blocks = msg.toOpenAiJson()['content'] as List<dynamic>;
      expect(blocks.length, 1);
      expect(blocks.first['type'], 'image_url');
    });

    test('无图片用户消息保持纯字符串 content', () {
      final msg = AgentMessage(id: 'u3', role: AgentRole.user, content: '你好');
      expect(msg.toOpenAiJson()['content'], '你好');
    });

    test('空 base64 / 丢失外置文件的用户图片被过滤，全空时回退为纯字符串 content', () {
      final mixed = AgentMessage(
        id: 'u_mixed',
        role: AgentRole.user,
        content: '检查图片',
        images: const [
          AgentMessageImage(base64: '', filePath: '/nonexistent/missing.png'),
          AgentMessageImage(base64: kTinyPngBase64, mimeType: 'image/png'),
        ],
      );
      final mixedBlocks = mixed.toOpenAiJson()['content'] as List<dynamic>;
      expect(mixedBlocks, hasLength(2));
      expect(mixedBlocks[0], {'type': 'text', 'text': '检查图片'});
      expect(mixedBlocks[1], {
        'type': 'image_url',
        'image_url': {'url': 'data:image/png;base64,$kTinyPngBase64'},
      });

      final allEmpty = AgentMessage(
        id: 'u_all_empty',
        role: AgentRole.user,
        content: '只有文字',
        images: const [
          AgentMessageImage(base64: '', filePath: '/nonexistent/missing.png'),
          AgentMessageImage(base64: ''),
        ],
      );
      expect(allEmpty.userImagePayloads(), isEmpty);
      expect(allEmpty.toOpenAiJson()['content'], '只有文字');

      final emptyBoth = AgentMessage(
        id: 'u_empty_both',
        role: AgentRole.user,
        content: '',
        images: const [AgentMessageImage(base64: '')],
      );
      expect(emptyBoth.toOpenAiJson()['content'], '');

      // Preloaded map supplies base64 for externalized image when present,
      // and skips entries absent from the map.
      const extImg = AgentMessageImage(
        base64: '',
        filePath: '/nonexistent/ext.png',
        mimeType: 'image/jpeg',
      );
      const missingImg = AgentMessageImage(
        base64: '',
        filePath: '/nonexistent/missing2.png',
      );
      final withPreload = AgentMessage(
        id: 'u_preload',
        role: AgentRole.user,
        content: '预加载图',
        images: const [extImg, missingImg],
      );
      final payloads = withPreload.userImagePayloads(
        preloadedBase64: {extImg: 'PRELOADED_B64'},
      );
      expect(payloads, hasLength(1));
      expect(payloads.single.base64, 'PRELOADED_B64');
      expect(payloads.single.mimeType, 'image/jpeg');
    });

    test('copyWith 透传 images', () {
      const img = AgentMessageImage(base64: 'AAAA');
      final msg = AgentMessage(
        id: 'u4',
        role: AgentRole.user,
        content: '',
        images: [img],
      ).copyWith(content: '补充文字');
      expect(msg.images.length, 1);
      expect(msg.content, '补充文字');
    });
  });

  group('AgentHarness 图片附件发送', () {
    test('send 携带图片进入用户消息并透传给 Provider', () async {
      final provider = _createMockProvider();
      final recorder = MockSessionRecorder();
      final harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        recorder: recorder,
        initialPreset: AgentPreset(
          id: 'p',
          name: 'p',
          description: 'p',
          systemPrompt: 'You are a test.',
        ),
      );

      final events = await harness
          .send(
            '看这张图',
            images: [const AgentMessageImage(base64: kTinyPngBase64)],
          )
          .toList();

      expect(events.whereType<ContentDeltaEvent>(), isNotEmpty);

      // 用户消息被记录且带图片
      final userMsg = recorder.recorded.firstWhere(
        (m) => m.role == AgentRole.user,
      );
      expect(userMsg.images.length, 1);
      expect(userMsg.images.first.mimeType, 'image/png');

      // Provider 收到的上下文里用户消息是多模态数组
      final providerUserMsg = provider.lastMessages!.firstWhere(
        (m) => m.role == AgentRole.user,
      );
      final blocks = providerUserMsg.toOpenAiJson()['content'] as List<dynamic>;
      expect(blocks.any((b) => b['type'] == 'image_url'), isTrue);
    });

    test('纯图片空文本消息允许发送', () async {
      final provider = _createMockProvider();
      final recorder = MockSessionRecorder();
      final harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        recorder: recorder,
        initialPreset: AgentPreset(
          id: 'p',
          name: 'p',
          description: 'p',
          systemPrompt: 'You are a test.',
        ),
      );

      await harness
          .send('', images: [const AgentMessageImage(base64: kTinyPngBase64)])
          .toList();

      final userMsg = recorder.recorded.firstWhere(
        (m) => m.role == AgentRole.user,
      );
      expect(userMsg.content, '');
      expect(userMsg.images.length, 1);
    });

    test('空文本且无图片时不发送', () async {
      final provider = _createMockProvider();
      final harness = AgentHarness(
        tools: ToolRegistry(),
        provider: provider,
        initialPreset: AgentPreset(
          id: 'p',
          name: 'p',
          description: 'p',
          systemPrompt: 'You are a test.',
        ),
      );

      final events = await harness.send('   ').toList();
      expect(events, isEmpty);
      expect(provider.lastMessages, isNull);
    });
  });

  group('SessionLogService 图片附件落盘与恢复', () {
    late Directory tempDir;
    late SessionLogService service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('nai_img_session_test');
      service = SessionLogService();
      await service.init(baseDir: tempDir.path);
    });

    tearDown(() async {
      await service.flush();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    test('用户图片消息 JSONL 往返恢复', () async {
      service.recordMessage(
        AgentMessage(
          id: 'u1',
          role: AgentRole.user,
          content: '按这张图画',
          images: [
            const AgentMessageImage(base64: kTinyPngBase64),
            const AgentMessageImage(base64: 'AAAA', mimeType: 'image/jpeg'),
          ],
        ),
      );
      service.recordMessage(
        AgentMessage(id: 'a1', role: AgentRole.assistant, content: '好的'),
      );
      await service.flush();

      final snapshot = service.loadLatestSession();
      expect(snapshot, isNotNull);
      final restored = snapshot!.messages;
      expect(restored.length, 2);

      final restoredUser = restored.first;
      expect(restoredUser.role, AgentRole.user);
      expect(restoredUser.content, '按这张图画');
      expect(restoredUser.images.length, 2);
      expect(restoredUser.images.first.base64, kTinyPngBase64);
      expect(restoredUser.images.first.mimeType, 'image/png');
      expect(restoredUser.images[1].mimeType, 'image/jpeg');

      // 落盘行确实是 image 内容块形态
      final lines = await File(service.currentSessionFile!.path).readAsLines();
      final userLine = lines
          .skip(1)
          .map((l) => jsonDecode(l) as Map<String, dynamic>)
          .firstWhere((e) => e['type'] == 'message');
      final content = (userLine['message'] as Map)['content'] as List<dynamic>;
      expect(content.first['type'], 'text');
      expect(content[1]['type'], 'image');
      expect(content[1]['data'], kTinyPngBase64);
    });

    test('无图片用户消息落盘格式不变', () async {
      service.recordMessage(
        AgentMessage(id: 'u1', role: AgentRole.user, content: '纯文本'),
      );
      await service.flush();

      final snapshot = service.loadLatestSession();
      expect(snapshot!.messages.single.content, '纯文本');
      expect(snapshot.messages.single.images, isEmpty);
    });

    test('工具结果附带图片 JSONL 往返恢复', () async {
      service.recordMessage(
        AgentMessage(
          id: 'a1',
          role: AgentRole.assistant,
          content: '查看画板',
          toolCalls: [
            ToolCall(id: 'c1', name: 'view_canvas_image', arguments: {}),
          ],
        ),
      );
      service.recordMessage(
        AgentMessage(
          id: 't1',
          role: AgentRole.tool,
          content: '画板截图已返回',
          toolCallId: 'c1',
          toolName: 'view_canvas_image',
          imageBase64: kTinyPngBase64,
        ),
      );
      await service.flush();

      final snapshot = service.loadLatestSession();
      expect(snapshot, isNotNull);
      final restoredTool = snapshot!.messages.firstWhere(
        (m) => m.role == AgentRole.tool,
      );
      expect(restoredTool.content, '画板截图已返回');
      expect(restoredTool.imageBase64, kTinyPngBase64);
      expect(restoredTool.imageMimeType, 'image/png');

      // 落盘行确实是 text + image 内容块形态
      final lines = await File(service.currentSessionFile!.path).readAsLines();
      final toolLine = lines
          .map((l) => jsonDecode(l) as Map<String, dynamic>)
          .firstWhere(
            (e) =>
                e['type'] == 'message' && e['message']['role'] == 'toolResult',
          );
      final content = (toolLine['message'] as Map)['content'] as List<dynamic>;
      expect(content.first['type'], 'text');
      expect(content[1]['type'], 'image');
      expect(content[1]['data'], kTinyPngBase64);
    });
  });

  group('用户消息图片渲染', () {
    testWidgets('UserMessageRow 渲染文本与图片缩略图', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          AgentChatMessageItem(
            message: AgentMessage(
              id: 'u1',
              role: AgentRole.user,
              content: '看这张图',
              images: const [AgentMessageImage(base64: kTinyPngBase64)],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('看这张图'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });
  });

  group('probeImageHeaderSize 文件头同步解析', () {
    test('PNG IHDR 宽高 (大端)', () {
      final bytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // 签名
        0x00, 0x00, 0x00, 0x0D, // IHDR 长度
        0x49, 0x48, 0x44, 0x52, // 'IHDR'
        0x00, 0x00, 0x03, 0x40, // width = 832
        0x00, 0x00, 0x04, 0xC0, // height = 1216
        0x08, 0x06, 0x00, 0x00, 0x00, // 位深/颜色类型等
      ]);
      final size = probeImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 832);
      expect(size.height, 1216);
    });

    test('真实 base64 PNG (1x1 透明图) 解析', () {
      final size = probeImageHeaderSize(base64Decode(kTinyPngBase64));
      expect(size, isNotNull);
      expect(size!.width, 1);
      expect(size.height, 1);
    });

    test('JPEG SOF 段宽高 (跳过前置段)', () {
      final bytes = Uint8List.fromList([
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, 0x00, 0x10, // APP0 段，长度 16
        ...List.filled(14, 0x00), // APP0 载荷
        0xFF, 0xC0, 0x00, 0x0B, // SOF0 段
        0x08, // 精度
        0x02, 0x58, // height = 600
        0x03, 0x20, // width = 800
        0x03, // 通道数
        0x01, 0x11, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, // 采样
      ]);
      final size = probeImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 800);
      expect(size.height, 600);
    });

    test('GIF 逻辑屏幕宽高 (小端)', () {
      final bytes = Uint8List.fromList([
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, // 'GIF89a'
        0x20, 0x03, // width = 800
        0x58, 0x02, // height = 600
        0x00, 0x00,
      ]);
      final size = probeImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 800);
      expect(size.height, 600);
    });

    test('WebP VP8X 画布宽高 (24 位小端减一)', () {
      final bytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, // 'RIFF' + 长度
        0x57, 0x45, 0x42, 0x50, // 'WEBP'
        0x56, 0x50, 0x38, 0x58, // 'VP8X'
        0x0A, 0x00, 0x00, 0x00, // 块长度 10
        0x00, // flags
        0x00, 0x00, 0x00, // reserved
        0x3F, 0x03, 0x00, // width - 1 = 831
        0xBF, 0x04, 0x00, // height - 1 = 1215
      ]);
      final size = probeImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 832);
      expect(size.height, 1216);
    });

    test('非图片字节与空数据返回 null', () {
      expect(probeImageHeaderSize(Uint8List(0)), isNull);
      expect(probeImageHeaderSize(Uint8List.fromList([1, 2, 3, 4, 5])), isNull);
    });
  });

  group('工具结果图片渲染', () {
    testWidgets('ToolResultBlock 以 AspectRatio 预留图片高度', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          SingleChildScrollView(
            child: AgentChatMessageItem(
              message: AgentMessage(
                id: 't1',
                role: AgentRole.tool,
                toolName: 'view_canvas_image',
                content: '已查看画板图片',
                imageBase64: kTinyPngBase64,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 文件头解析成功 → 存在 AspectRatio 预留布局，滚动不跳动
      expect(find.byType(AspectRatio), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });
  });

  group('processImageAttachment fallback decode-time downsampling', () {
    test(
      'BMP (unsupported by probeImageHeaderSize) downsamples via decodeResizedImage fallback',
      () async {
        final largeBmpImg = img.Image(width: 2048, height: 1024);
        img.fill(largeBmpImg, color: img.ColorRgb8(90, 160, 210));
        final bmpBytes = Uint8List.fromList(img.encodeBmp(largeBmpImg));

        // Confirm it takes the fallback branch (probeImageHeaderSize returns null for BMP).
        expect(probeImageHeaderSize(bmpBytes), isNull);

        final processed = await processImageAttachment(bmpBytes);
        expect(processed, isNotNull);
        final outSize = probeImageHeaderSize(processed!.bytes);
        expect(outSize, isNotNull);
        expect(outSize!.width, equals(kChatImageMaxSide));
        expect(outSize.height, equals(512));
      },
    );

    test('invalid or empty bytes return null', () async {
      expect(await processImageAttachment(Uint8List(0)), isNull);
      expect(
        await processImageAttachment(Uint8List.fromList([1, 2, 3, 4, 5])),
        isNull,
      );
    });
  });

  group('文本文件附件与聊天直出工具媒体序列化', () {
    test('processTextFileAttachment 正常解析 UTF-8 文本并拒绝二进制 NUL 载荷', () {
      final jsonBytes = Uint8List.fromList(utf8.encode('{"a": 1}\n'));
      final parsed = processTextFileAttachment(
        fileName: 'workflow.json',
        rawBytes: jsonBytes,
      );
      expect(parsed, isNotNull);
      expect(parsed!.name, equals('workflow.json'));
      expect(parsed.mimeType, equals('application/json'));
      expect(parsed.truncated, isFalse);
      expect(
        parsed.toLlmBlock(),
        contains('<attached_file name="workflow.json"'),
      );

      final binaryBytes = Uint8List.fromList([0x00, 0x01, 0x02, 0x03]);
      expect(
        processTextFileAttachment(fileName: 'bin.dat', rawBytes: binaryBytes),
        isNull,
      );
    });

    test(
      'displayInChat=true 且 sendImageToLlm=false 的工具媒体不发给 LLM 且可往返落盘',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'nai_chat_media_',
        );
        final service = SessionLogService();
        await service.init(baseDir: tempDir.path);
        try {
          final userMsg = AgentMessage(
            id: 'u_file',
            role: AgentRole.user,
            content: '帮我看看这个脚本',
            files: const [
              AgentMessageFile(
                name: 'main.py',
                content: 'print("ok")',
                sizeBytes: 11,
                mimeType: 'text/x-python',
              ),
            ],
          );
          final toolMsg = AgentMessage(
            id: 't_chat_img',
            role: AgentRole.tool,
            toolCallId: 'c_send',
            toolName: 'send_chat_image',
            content: '已发送 1 项媒体到聊天区',
            displayInChat: true,
            sendImageToLlm: false,
            images: const [
              AgentMessageImage(
                base64: kTinyPngBase64,
                mimeType: 'image/png',
                fileName: 'out.png',
                caption: '成品预览',
                mediaKind: 'image',
              ),
            ],
          );

          expect(toolMsg.hasChatDisplayImages, isTrue);
          expect(toolMsg.hasVisionImages, isFalse);
          expect(toolMsg.visionToolImagePayloads(), isEmpty);

          service.recordMessage(userMsg);
          service.recordMessage(toolMsg);
          await service.flush();

          final snapshot = service.loadLatestSession();
          expect(snapshot, isNotNull);
          final restoredUser = snapshot!.messages.first;
          expect(restoredUser.files.length, equals(1));
          expect(restoredUser.files.first.name, equals('main.py'));
          expect(restoredUser.files.first.content, equals('print("ok")'));

          final restoredTool = snapshot.messages[1];
          expect(restoredTool.displayInChat, isTrue);
          expect(restoredTool.sendImageToLlm, isFalse);
          expect(restoredTool.hasChatDisplayImages, isTrue);
          expect(restoredTool.hasVisionImages, isFalse);
          expect(restoredTool.resolvedToolImages.length, equals(1));
          expect(
            restoredTool.resolvedToolImages.first.fileName,
            equals('out.png'),
          );
          expect(restoredTool.resolvedToolImages.first.caption, equals('成品预览'));
        } finally {
          await service.flush();
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        }
      },
    );
  });
}
