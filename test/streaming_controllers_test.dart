import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_messages.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';

/// 等待一个真实 40ms 批量窗口过期 (真实计时器，普通 test() 环境可用)
Future<void> _flushWindow() =>
    Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  group('StreamingTextController', () {
    test('连续增量合并进同一 40ms 批量窗口，只通知一次', () async {
      final controller = StreamingTextController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.appendThoughts('思');
      controller.appendThoughts('考');
      controller.appendContent('正');
      controller.appendContent('文');

      // 窗口内不立即通知
      expect(notifyCount, 0);
      await _flushWindow();

      expect(notifyCount, 1);
      expect(controller.thoughts, '思考');
      expect(controller.content, '正文');

      controller.dispose();
    });

    test('批量窗口结束后新增量再次调度刷新', () async {
      final controller = StreamingTextController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.appendContent('a');
      await _flushWindow();
      expect(notifyCount, 1);

      controller.appendContent('b');
      await _flushWindow();
      expect(notifyCount, 2);
      expect(controller.content, 'ab');

      controller.dispose();
    });

    test('setNotice 立即通知且无需等待批量窗口', () {
      final controller = StreamingTextController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.setNotice('请求失败自动重试 (1/3)');
      expect(notifyCount, 1);
      expect(controller.notice, '请求失败自动重试 (1/3)');
      expect(controller.hasNotice, isTrue);

      controller.dispose();
    });

    test('reset 清空全部文本并立即通知，挂起批次被取消', () async {
      final controller = StreamingTextController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.appendThoughts('残留');
      controller.setNotice('提示');
      expect(notifyCount, 1);

      controller.reset();
      expect(notifyCount, 2);
      expect(controller.thoughts, isEmpty);
      expect(controller.content, isEmpty);
      expect(controller.notice, isNull);
      expect(controller.hasNotice, isFalse);

      // 原挂起的批量刷新已被取消，不再产生额外通知
      await _flushWindow();
      expect(notifyCount, 2);

      controller.dispose();
    });

    test('空字符串增量不触发调度', () async {
      final controller = StreamingTextController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.appendThoughts('');
      controller.appendContent('');
      await _flushWindow();
      expect(notifyCount, 0);

      controller.dispose();
    });
  });

  group('LiveProgressController', () {
    test('begin 重置进度并通知', () {
      final controller = LiveProgressController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      final start = DateTime(2026, 1, 1);
      controller.begin(28, start);
      expect(notifyCount, 1);
      expect(controller.totalSteps, 28);
      expect(controller.currentStep, 0);
      expect(controller.progress, 0.0);
      expect(controller.previewBytes, isNull);
      expect(controller.startTime, start);

      controller.dispose();
    });

    test('updateFrame 更新帧数据并通知，progress 缺省按步数推算', () {
      final controller = LiveProgressController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.updateFrame(
        previewBytes: null,
        currentStep: 7,
        totalSteps: 28,
      );
      expect(notifyCount, 1);
      expect(controller.currentStep, 7);
      expect(controller.previewBytes, isNull);
      expect(controller.progress, closeTo(7 / 28, 1e-9));

      controller.updateFrame(currentStep: 8, totalSteps: 28, progress: 0.5);
      expect(notifyCount, 2);
      expect(controller.progress, 0.5);

      controller.dispose();
    });

    test('complete 置满进度并清空预览，clear 归零', () {
      final controller = LiveProgressController();
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);

      controller.begin(23, DateTime.now());
      controller.updateFrame(currentStep: 10, totalSteps: 23);
      controller.complete();
      expect(notifyCount, 3);
      expect(controller.previewBytes, isNull);
      expect(controller.progress, 1.0);

      controller.clear();
      expect(notifyCount, 4);
      expect(controller.currentStep, 0);
      expect(controller.progress, 0.0);

      controller.dispose();
    });
  });

  group('extractReasoningTailForTest', () {
    test('空文本、纯空白与单行返回 hasTwoLines = false', () {
      expect(extractReasoningTailForTest('').hasTwoLines, isFalse);
      expect(extractReasoningTailForTest('   \n\t\n  ').hasTwoLines, isFalse);
      expect(extractReasoningTailForTest('仅有一行思考').hasTwoLines, isFalse);
      expect(
        extractReasoningTailForTest('\n  仅有一行思考  \n\n').hasTwoLines,
        isFalse,
      );
    });

    test('多行与尾部空行能反向提取最后两条非空行及起点偏移', () {
      const raw = '第一行\n\n  第二行思考  \n\n\t第三行最新内容  \n\n   ';
      final tail = extractReasoningTailForTest(raw);
      expect(tail.hasTwoLines, isTrue);
      expect(tail.previousLine, '第二行思考');
      expect(tail.currentLine, '第三行最新内容');
      expect(
        raw.substring(tail.currentLineStart, tail.currentLineStart + tail.currentLine.length),
        '第三行最新内容',
      );
    });

    test('500 行推理长文逐行流式提取与 split 参考结果完全一致', () {
      final buf = StringBuffer();
      final sw = Stopwatch()..start();
      for (var i = 0; i < 500; i++) {
        buf.writeln('  Step $i: analyzing prompt composition and lighting tags  ');
        if (i.isEven) {
          buf.writeln('   ');
        }
        final text = buf.toString();
        final tail = extractReasoningTailForTest(text);
        if (i == 0) {
          expect(tail.hasTwoLines, isFalse);
        } else {
          expect(tail.hasTwoLines, isTrue);
          expect(
            tail.previousLine,
            'Step ${i - 1}: analyzing prompt composition and lighting tags',
          );
          expect(
            tail.currentLine,
            'Step $i: analyzing prompt composition and lighting tags',
          );
        }
      }
      sw.stop();
      // 反向扫描只需检查末尾 2 行，500 次调用应在毫秒级完成
      expect(sw.elapsedMilliseconds, lessThan(200));
    });
  });

  group('AgentMarkdownBody 流式增量块缓存', () {
    Widget buildHarness(String data, {required bool isStreaming}) {
      return MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AgentMarkdownBody(data: data, isStreaming: isStreaming),
          ),
        ),
      );
    }

    testWidgets('增量段落只构建一次并缓存为 RepaintBoundary，不重复解析旧段落', (
      tester,
    ) async {
      AgentMarkdownBody.debugMarkdownBuildCount = 0;
      AgentMarkdownBody.debugCommittedBlockBuildCount = 0;

      await tester.pumpWidget(buildHarness('Paragraph one', isStreaming: true));
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 0);
      expect(find.text('Paragraph one'), findsOneWidget);

      await tester.pumpWidget(
        buildHarness('Paragraph one\n\nParagraph two', isStreaming: true),
      );
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 1);
      expect(find.text('Paragraph one'), findsOneWidget);
      expect(find.text('Paragraph two'), findsOneWidget);

      // 同一尾段继续逐 token 追加，已提交块计数不应增加
      await tester.pumpWidget(
        buildHarness(
          'Paragraph one\n\nParagraph two with more tokens',
          isStreaming: true,
        ),
      );
      await tester.pumpWidget(
        buildHarness(
          'Paragraph one\n\nParagraph two with more tokens!',
          isStreaming: true,
        ),
      );
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 1);

      // 第三段到达，仅新增提交第二段
      await tester.pumpWidget(
        buildHarness(
          'Paragraph one\n\nParagraph two with more tokens!\n\nParagraph three',
          isStreaming: true,
        ),
      );
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 2);
      expect(find.byType(RepaintBoundary), findsAtLeastNWidgets(2));
      expect(find.text('Paragraph three'), findsOneWidget);
    });

    testWidgets('围栏代码块 (``` 与 ~~~) 内部空行不会被误拆块，闭合后整块提交', (
      tester,
    ) async {
      AgentMarkdownBody.debugMarkdownBuildCount = 0;
      AgentMarkdownBody.debugCommittedBlockBuildCount = 0;

      // 打开 ``` 围栏且内部包含空行
      await tester.pumpWidget(
        buildHarness(
          'Intro paragraph\n\n```dart\nfinal a = 1;\n\nfinal b = 2;',
          isStreaming: true,
        ),
      );
      // 只有 Intro paragraph 已提交，未闭合代码块仍在尾段
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 1);

      // 闭合 ``` 围栏并出现后继段落 -> 代码块整块提交
      await tester.pumpWidget(
        buildHarness(
          'Intro paragraph\n\n```dart\nfinal a = 1;\n\nfinal b = 2;\n```\n\nMiddle',
          isStreaming: true,
        ),
      );
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 2);

      // 再测试 ~~~ 围栏内部空行
      await tester.pumpWidget(
        buildHarness(
          'Intro paragraph\n\n```dart\nfinal a = 1;\n\nfinal b = 2;\n```\n\nMiddle\n\n~~~\nline A\n\nline B',
          isStreaming: true,
        ),
      );
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 3);

      await tester.pumpWidget(
        buildHarness(
          'Intro paragraph\n\n```dart\nfinal a = 1;\n\nfinal b = 2;\n```\n\nMiddle\n\n~~~\nline A\n\nline B\n~~~\n\nEnding',
          isStreaming: true,
        ),
      );
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 4);
      expect(find.text('Ending'), findsOneWidget);
    });

    testWidgets('流式结束 (isStreaming: true -> false) 复用已缓存块，不重建前缀', (
      tester,
    ) async {
      AgentMarkdownBody.debugMarkdownBuildCount = 0;
      AgentMarkdownBody.debugCommittedBlockBuildCount = 0;

      const text = 'Block A\n\nBlock B\n\nBlock C';
      await tester.pumpWidget(buildHarness(text, isStreaming: true));
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 2);
      final markdownBuildsBeforeFinish =
          AgentMarkdownBody.debugMarkdownBuildCount;

      // 结束流式，内容保持不变（或仅尾部微调）
      await tester.pumpWidget(buildHarness('$text.', isStreaming: false));
      expect(AgentMarkdownBody.debugCommittedBlockBuildCount, 2);
      // 只需构建终态尾块 1 次，不会重解析 Block A / Block B
      expect(
        AgentMarkdownBody.debugMarkdownBuildCount - markdownBuildsBeforeFinish,
        1,
      );
      expect(find.text('Block A'), findsOneWidget);
      expect(find.text('Block B'), findsOneWidget);
      expect(find.text('Block C.'), findsOneWidget);
    });

    testWidgets('前缀发生非追加变化时安全重置缓存', (tester) async {
      AgentMarkdownBody.debugMarkdownBuildCount = 0;
      AgentMarkdownBody.debugCommittedBlockBuildCount = 0;

      await tester.pumpWidget(
        buildHarness('Old Para 1\n\nOld Para 2', isStreaming: true),
      );
      expect(find.text('Old Para 1'), findsOneWidget);

      await tester.pumpWidget(
        buildHarness('Fresh Para X\n\nFresh Para Y', isStreaming: true),
      );
      expect(find.text('Old Para 1'), findsNothing);
      expect(find.text('Fresh Para X'), findsOneWidget);
      expect(find.text('Fresh Para Y'), findsOneWidget);
    });

    testWidgets('200 段落流式长文基准：已提交块构建次数严格线性 O(P)', (tester) async {
      AgentMarkdownBody.debugMarkdownBuildCount = 0;
      AgentMarkdownBody.debugCommittedBlockBuildCount = 0;

      final buf = StringBuffer();
      final sw = Stopwatch()..start();
      const totalParagraphs = 200;

      for (var i = 0; i < totalParagraphs; i++) {
        if (i > 0) buf.write('\n\n');
        buf.write('Paragraph #$i with **bold** and `inline_code_$i` content.');
        await tester.pumpWidget(
          buildHarness(buf.toString(), isStreaming: true),
        );
      }
      sw.stop();

      // 200 个段落恰好提交 199 个前置块，每个块仅构建 1 次
      expect(
        AgentMarkdownBody.debugCommittedBlockBuildCount,
        totalParagraphs - 1,
      );
      // ignore: avoid_print
      print(
        '[Benchmark] AgentMarkdownBody 200-paragraph streaming: '
        '${sw.elapsedMilliseconds}ms, '
        'committedBlocks=${AgentMarkdownBody.debugCommittedBlockBuildCount}, '
        'totalMarkdownBuilds=${AgentMarkdownBody.debugMarkdownBuildCount}',
      );
    });
  });
}
