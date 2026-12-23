import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/core/harness/providers/anthropic_messages.dart';
import 'package:novelai_harness/core/harness/providers/google_interactions_provider.dart';
import 'package:novelai_harness/core/harness/providers/openai_responses.dart';
import 'package:novelai_harness/core/harness/types.dart';

void main() {
  group('AgentMessageImage memoize cache', () {
    test('同一 AgentMessageImage 实例二次访问解码结果 identical 且字节数与输入一致', () {
      final sampleString = 'Hello NovelAI Harness Performance Test';
      final rawBytes = Uint8List.fromList(utf8.encode(sampleString));
      final base64Str = base64Encode(rawBytes);

      final img = AgentMessageImage(base64: base64Str);

      final firstAccess = img.bytes;
      final secondAccess = img.bytes;

      // 验证引用同一性 (memoize 单次解码)
      expect(identical(firstAccess, secondAccess), isTrue);

      // 验证解码字节数与输入一致
      expect(firstAccess.length, equals(rawBytes.length));
      expect(firstAccess, equals(rawBytes));
    });

    test('const 构造的 AgentMessageImage 实例二次访问解码结果 identical', () {
      const sampleBase64 = 'aGVsbG8gd29ybGQ='; // 'hello world'
      const constImg = AgentMessageImage(base64: sampleBase64);

      final firstAccess = constImg.bytes;
      final secondAccess = constImg.bytes;

      expect(identical(firstAccess, secondAccess), isTrue);
      expect(firstAccess.length, equals(11));
      expect(utf8.decode(firstAccess), equals('hello world'));
    });

    test('空 base64 返回空 Uint8List 且多次访问 identical', () {
      const emptyImg = AgentMessageImage(base64: '');

      final firstAccess = emptyImg.bytes;
      final secondAccess = emptyImg.bytes;

      expect(identical(firstAccess, secondAccess), isTrue);
      expect(firstAccess.isEmpty, isTrue);
    });

    test('AgentMessageImage.fromBytes 预热缓存，访问时不重复解码', () {
      final rawBytes = Uint8List.fromList([10, 20, 30, 40, 50]);
      final img = AgentMessageImage.fromBytes(bytes: rawBytes);

      expect(identical(img.bytes, rawBytes), isTrue);
      expect(img.base64, equals(base64Encode(rawBytes)));
    });

    test('AgentMessageImage.fromBytesAsync 异步编码大字节并预热缓存', () async {
      final largeBytes = Uint8List.fromList(
        List<int>.generate(80 * 1024, (i) => i % 256),
      );
      final img = await AgentMessageImage.fromBytesAsync(
        bytes: largeBytes,
        mimeType: 'image/png',
      );

      expect(identical(img.bytes, largeBytes), isTrue);
      expect(img.base64, equals(base64Encode(largeBytes)));
    });

    test('attachBytes 手动注入缓存后 bytes 直接复用该实例', () {
      final rawBytes = Uint8List.fromList([1, 2, 3]);
      final img = AgentMessageImage(base64: 'AAAA');
      img.attachBytes(rawBytes);

      expect(identical(img.bytes, rawBytes), isTrue);
    });
  });

  group('AgentMessage imageBytes memoize cache', () {
    test('同一 AgentMessage 实例多次访问 imageBytes 返回 identical 解码结果', () {
      final rawBytes = Uint8List.fromList([42, 43, 44, 45]);
      final base64Str = base64Encode(rawBytes);

      final message = AgentMessage(
        id: 'msg-1',
        role: AgentRole.tool,
        toolCallId: 'call-1',
        content: 'image preview',
        imageBase64: base64Str,
      );

      final firstAccess = message.imageBytes;
      final secondAccess = message.imageBytes;

      expect(firstAccess, isNotNull);
      expect(identical(firstAccess, secondAccess), isTrue);
      expect(firstAccess!.length, equals(rawBytes.length));
      expect(firstAccess, equals(rawBytes));
    });

    test('未包含 imageBase64 或为空时 imageBytes 返回 null', () {
      final msgNoImage = AgentMessage(
        id: 'msg-2',
        role: AgentRole.assistant,
        content: 'text only',
      );
      expect(msgNoImage.imageBytes, isNull);

      final msgEmptyImage = AgentMessage(
        id: 'msg-3',
        role: AgentRole.tool,
        content: 'empty image',
        imageBase64: '',
      );
      expect(msgEmptyImage.imageBytes, isNull);
    });

    test('copyWith 未修改 imageBase64 时复用已有的解码字节缓存', () {
      final rawBytes = Uint8List.fromList([99, 100, 101]);
      final message = AgentMessage(
        id: 'msg-4',
        role: AgentRole.tool,
        imageBase64: base64Encode(rawBytes),
      );

      final originalBytes = message.imageBytes;
      final copied = message.copyWith(content: 'updated text');

      expect(identical(copied.imageBytes, originalBytes), isTrue);
    });
  });

  group(
    'Async memoized image loaders & single-encode provider serialization',
    () {
      test('loadBytes 与 loadImageBytes 异步加载外置文件并合并并发请求', () async {
        final dir = await Directory.systemTemp.createTemp('nai_img_loader_');
        addTearDown(() => dir.deleteSync(recursive: true));

        final rawBytes = Uint8List.fromList(
          List<int>.generate(16 * 1024, (i) => (i * 17) & 0xFF),
        );
        final file = File('${dir.path}/ext.png')..writeAsBytesSync(rawBytes);

        final img = AgentMessageImage(base64: '', filePath: file.path);
        expect(img.cachedBytes, isNull);

        final f1 = img.loadBytes();
        final f2 = img.loadBytes();
        // 并发调用共享同一 in-flight Future
        expect(identical(f1, f2), isTrue);
        final results = await Future.wait([f1, f2]);
        expect(identical(results[0], results[1]), isTrue);
        expect(results[0], equals(rawBytes));
        expect(identical(img.cachedBytes, results[0]), isTrue);

        final toolMsg = AgentMessage(
          id: 't_ext_1',
          role: AgentRole.tool,
          toolCallId: 'c1',
          imageFilePath: file.path,
        );
        expect(toolMsg.cachedImageBytes, isNull);
        final tf1 = toolMsg.loadImageBytes();
        final tf2 = toolMsg.loadImageBytes();
        expect(identical(tf1, tf2), isTrue);
        final tRes = await Future.wait([tf1, tf2]);
        expect(identical(tRes[0], tRes[1]), isTrue);
        expect(tRes[0], equals(rawBytes));
      });

      test('loadBytes 外置文件缺失时不缓存空字节，文件补齐后可恢复读取', () async {
        final dir = await Directory.systemTemp.createTemp('nai_img_missing_');
        addTearDown(() => dir.deleteSync(recursive: true));

        final missingFile = File('${dir.path}/delayed.png');
        final img = AgentMessageImage(base64: '', filePath: missingFile.path);

        final first = await img.loadBytes();
        expect(first.isEmpty, isTrue);
        // 读盘失败不应将空字节永久写入缓存
        expect(img.cachedBytes, isNull);

        final rawBytes = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
        missingFile.writeAsBytesSync(rawBytes);

        final recovered = await img.loadBytes();
        expect(recovered, equals(rawBytes));
        expect(identical(img.cachedBytes, recovered), isTrue);
      });

      test('preloadMessageImagesBase64 后台编码外置附件且不将字节常驻 RAM', () async {
        final dir = await Directory.systemTemp.createTemp('nai_img_preload_');
        addTearDown(() => dir.deleteSync(recursive: true));

        final rawBytes = Uint8List.fromList(
          List<int>.generate(12 * 1024, (i) => (i * 13) & 0xFF),
        );
        final expectedB64 = base64Encode(rawBytes);
        final file = File('${dir.path}/ext2.png')..writeAsBytesSync(rawBytes);

        final userImg = AgentMessageImage(base64: '', filePath: file.path);
        final userMsg = AgentMessage(
          id: 'u_ext',
          role: AgentRole.user,
          content: 'look',
          images: [userImg],
        );
        final toolMsg = AgentMessage(
          id: 't_ext',
          role: AgentRole.tool,
          toolCallId: 'call_ext',
          toolName: 'view_canvas_image',
          content: 'done',
          imageFilePath: file.path,
        );

        final preloaded = await preloadMessageImagesBase64([userMsg, toolMsg]);
        expect(preloaded[userImg], equals(expectedB64));
        expect(preloaded[toolMsg], equals(expectedB64));
        // 预加载不应把外置图片永久钉在内存缓存中
        expect(userImg.cachedBytes, isNull);
        expect(toolMsg.cachedImageBytes, isNull);

        // 传给各 Provider 构建请求体时直接使用预加载结果，无需重复读盘或二次编码
        final googleBody = GoogleInteractionsProvider.buildRequestBody(
          messages: [userMsg, toolMsg],
          tools: const [],
          modelId: 'gemini-3-flash-preview',
          reasoning: false,
          thinkingEffort: 'low',
          promptToolUse: false,
          preloadedBase64: preloaded,
        );
        expect(jsonEncode(googleBody), contains(expectedB64));

        final anthropicBody = AnthropicMessages.buildRequestBody(
          model: 'claude-sonnet-4-5',
          messages: [userMsg, toolMsg],
          tools: const [],
          preloadedBase64: preloaded,
        );
        expect(jsonEncode(anthropicBody), contains(expectedB64));

        final responsesBody = OpenAiResponses.buildRequestBody(
          model: 'gpt-5',
          messages: [userMsg, toolMsg],
          tools: const [],
          preloadedBase64: preloaded,
        );
        expect(jsonEncode(responsesBody), contains(expectedB64));
        expect(userImg.cachedBytes, isNull);
        expect(toolMsg.cachedImageBytes, isNull);
      });
    },
  );

  group('DiagnosticLogger fallback logging for externalized image errors', () {
    test(
      'AgentMessageImage and AgentMessage log all 6 read failure paths and preserve fallbacks',
      () async {
        final logged = <({String scope, String operation})>[];
        DiagnosticLogger.setSink((
          message, {
          required scope,
          required operation,
          required sanitizedError,
          stackTrace,
        }) {
          logged.add((scope: scope, operation: operation));
        });
        addTearDown(() => DiagnosticLogger.setSink(null));

        const failingPath = '/virtual/unreadable.png';

        await IOOverrides.runZoned(() async {
          final imgLoadBytes = AgentMessageImage(
            base64: '',
            filePath: failingPath,
          );
          expect((await imgLoadBytes.loadBytes()).isEmpty, isTrue);
          expect(imgLoadBytes.cachedBytes, isNull);

          final imgLoadBase64 = AgentMessageImage(
            base64: '',
            filePath: failingPath,
          );
          expect(await imgLoadBase64.loadBase64(), '');

          final imgSync = AgentMessageImage(base64: '', filePath: failingPath);
          expect(imgSync.bytes.isEmpty, isTrue);
          expect(imgSync.cachedBytes, isNull);

          final msgLoadBytes = AgentMessage(
            id: 'm_load_bytes',
            role: AgentRole.tool,
            imageFilePath: failingPath,
          );
          expect(await msgLoadBytes.loadImageBytes(), isNull);
          expect(msgLoadBytes.cachedImageBytes, isNull);

          final msgLoadBase64 = AgentMessage(
            id: 'm_load_b64',
            role: AgentRole.tool,
            imageFilePath: failingPath,
          );
          expect(await msgLoadBase64.loadImageBase64(), isNull);

          final msgSync = AgentMessage(
            id: 'm_sync',
            role: AgentRole.tool,
            imageFilePath: failingPath,
          );
          expect(msgSync.imageBytes, isNull);
        }, createFile: _FailingReadFile.new);

        expect(
          logged,
          containsAll(<({String scope, String operation})>[
            (scope: 'AgentMessageImage', operation: 'loadBytes'),
            (scope: 'AgentMessageImage', operation: 'loadBase64'),
            (scope: 'AgentMessageImage', operation: 'readBytesSync'),
            (scope: 'AgentMessage', operation: 'loadImageBytes'),
            (scope: 'AgentMessage', operation: 'loadImageBase64'),
            (scope: 'AgentMessage', operation: 'readImageBytesSync'),
          ]),
        );
      },
    );
  });
}

class _FailingReadFile implements File {
  _FailingReadFile(this.path);

  @override
  final String path;

  @override
  Future<bool> exists() async => true;

  @override
  bool existsSync() => true;

  @override
  Future<Uint8List> readAsBytes() async =>
      throw FileSystemException('simulated async read error', path);

  @override
  Uint8List readAsBytesSync() =>
      throw FileSystemException('simulated sync read error', path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
