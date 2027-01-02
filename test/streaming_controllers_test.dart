import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_messages.dart';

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

    test('setCountdownNotice 按剩余秒数实时递减并在 reset/setNotice 时取消计时', () async {
      final controller = StreamingTextController();
      final seen = <String?>[];
      controller.addListener(() => seen.add(controller.notice));

      controller.setCountdownNotice(
        const Duration(milliseconds: 1120),
        (s) => s > 0 ? '$s 秒后重试' : '即将重试',
      );
      expect(controller.notice, '2 秒后重试');

      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(controller.notice, '1 秒后重试');

      await Future<void>.delayed(const Duration(milliseconds: 1050));
      expect(controller.notice, '即将重试');
      expect(seen, containsAllInOrder(['2 秒后重试', '1 秒后重试', '即将重试']));

      // 新倒计时在半途被 reset 取消后不再继续触发通知
      controller.setCountdownNotice(
        const Duration(seconds: 5),
        (s) => '$s 秒后重试',
      );
      expect(controller.notice, '5 秒后重试');
      final countBeforeReset = seen.length;
      controller.reset();
      expect(controller.notice, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(seen.length, countBeforeReset + 1);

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

    test('帧完成背压在上一帧提交前暂缓下一轮通知，高吞吐时自适应拉宽窗口', () async {
      final controller = StreamingTextController();
      final pendingFrames = <void Function()>[];
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);
      controller.attachFramePacer(pendingFrames.add);

      // 高吞吐突发增量（>= 240 字符）触发自适应窗口拉宽
      controller.appendContent('x' * 260);
      expect(controller.currentFlushDelay.inMilliseconds, greaterThan(40));

      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(notifyCount, 1);
      expect(pendingFrames.length, 1);

      // 上一帧尚未完成时持续涌入的新增 token 不会触发第二轮通知（防背压雪崩）
      controller.appendContent('y' * 120);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(notifyCount, 1);

      // 模拟帧提交完成后恢复下一轮节拍
      pendingFrames.removeAt(0)();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(notifyCount, 2);
      expect(controller.content.endsWith('y' * 120), isTrue);

      controller.dispose();
    });

    test('帧背压回调丢失时经兜底超时自动解除等待，避免离屏或无帧场景永久锁死', () async {
      final controller = StreamingTextController(
        framePacerTimeout: const Duration(milliseconds: 80),
      );
      var notifyCount = 0;
      controller.addListener(() => notifyCount++);
      // 模拟永远不回调的 pacer（例如保活离屏或无新帧调度）
      controller.attachFramePacer((_) {});

      controller.appendContent('first');
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(notifyCount, 1);

      controller.appendContent(' second');
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(notifyCount, 2);
      expect(controller.content, 'first second');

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
        raw.substring(
          tail.currentLineStart,
          tail.currentLineStart + tail.currentLine.length,
        ),
        '第三行最新内容',
      );
    });

    test('500 行推理长文逐行流式提取与 split 参考结果完全一致', () {
      final buf = StringBuffer();
      final sw = Stopwatch()..start();
      for (var i = 0; i < 500; i++) {
        buf.writeln(
          '  Step $i: analyzing prompt composition and lighting tags  ',
        );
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

  group('StreamingMarkdownBlockScanner', () {
    test('增量段落仅在空行且后继到达时提交，同一尾段追加不重复切块', () {
      final scanner = StreamingMarkdownBlockScanner();

      expect(scanner.advance('Paragraph one'), isFalse);
      expect(scanner.committedBlocks, isEmpty);
      expect(scanner.tailOf('Paragraph one'), 'Paragraph one');

      const twoParas = 'Paragraph one\n\nParagraph two';
      expect(scanner.advance(twoParas), isFalse);
      expect(scanner.committedBlocks, ['Paragraph one\n']);
      expect(scanner.tailOf(twoParas), 'Paragraph two');

      // 同一尾段继续逐 token 追加，已提交块不变
      const twoParasMore = 'Paragraph one\n\nParagraph two with more tokens!';
      expect(scanner.advance(twoParasMore), isFalse);
      expect(scanner.committedBlocks.length, 1);
      expect(scanner.tailOf(twoParasMore), 'Paragraph two with more tokens!');

      // 第三段到达，仅新增提交第二段
      const threeParas = '$twoParasMore\n\nParagraph three';
      expect(scanner.advance(threeParas), isFalse);
      expect(scanner.committedBlocks, [
        'Paragraph one\n',
        'Paragraph two with more tokens!\n',
      ]);
      expect(scanner.tailOf(threeParas), 'Paragraph three');
    });

    test('围栏代码块 (``` 与 ~~~) 内部空行不会被误拆块，闭合后整块提交', () {
      final scanner = StreamingMarkdownBlockScanner();

      const step1 = 'Intro paragraph\n\n```dart\nfinal a = 1;\n\nfinal b = 2;';
      scanner.advance(step1);
      expect(scanner.committedBlocks, ['Intro paragraph\n']);

      const step2 = '$step1\n```\n\nMiddle';
      scanner.advance(step2);
      expect(scanner.committedBlocks.length, 2);
      expect(
        scanner.committedBlocks[1],
        contains('final a = 1;\n\nfinal b = 2;'),
      );
      expect(scanner.tailOf(step2), 'Middle');

      const step3 = '$step2\n\n~~~\nline A\n\nline B';
      scanner.advance(step3);
      expect(scanner.committedBlocks.length, 3);

      const step4 = '$step3\n~~~\n\nEnding';
      scanner.advance(step4);
      expect(scanner.committedBlocks.length, 4);
      expect(scanner.committedBlocks[3], contains('line A\n\nline B'));
      expect(scanner.tailOf(step4), 'Ending');
    });

    test('流式收尾复用普通文档缓存，但对引用式链接与宽松有序列表回退整篇渲染', () {
      final normalScanner = StreamingMarkdownBlockScanner();
      const normalText = 'Block A\n\nBlock B\n\nBlock C';
      normalScanner.advance(normalText);
      expect(normalScanner.committedBlocks.length, 2);
      expect(normalScanner.canReuseOnFinish('$normalText.'), isTrue);

      // 跨段落引用式链接定义
      final refScanner = StreamingMarkdownBlockScanner();
      const refText = 'See [docs][1] for details.\n\n[1]: https://example.com';
      refScanner.advance(refText);
      expect(refScanner.committedBlocks.length, 1);
      expect(
        StreamingMarkdownBlockScanner.needsFullDocumentRender(refText),
        isTrue,
      );
      expect(refScanner.canReuseOnFinish(refText), isFalse);

      // 代码围栏内的 [1]: 不应误判为引用式链接定义
      const fencedRefText =
          'Intro\n\n```\n[1]: https://example.com\n```\n\nOutro';
      expect(
        StreamingMarkdownBlockScanner.needsFullDocumentRender(fencedRefText),
        isFalse,
      );

      // 宽松有序列表（项之间带空行）
      final listScanner = StreamingMarkdownBlockScanner();
      const looseListText = '1. First item\n\n2. Second item\n\n3. Third item';
      listScanner.advance(looseListText);
      expect(
        StreamingMarkdownBlockScanner.needsFullDocumentRender(looseListText),
        isTrue,
      );
      expect(listScanner.canReuseOnFinish(looseListText), isFalse);

      // 紧凑有序列表（无空行分隔）可继续复用分块缓存
      const tightListText = 'Summary\n\n1. First\n2. Second\n3. Third';
      expect(
        StreamingMarkdownBlockScanner.needsFullDocumentRender(tightListText),
        isFalse,
      );
    });

    test('前缀发生非追加变化时安全重置缓存并返回 didReset = true', () {
      final scanner = StreamingMarkdownBlockScanner();
      expect(scanner.advance('Old Para 1\n\nOld Para 2'), isFalse);
      expect(scanner.committedBlocks, ['Old Para 1\n']);

      expect(scanner.advance('Fresh Para X\n\nFresh Para Y'), isTrue);
      expect(scanner.committedBlocks, ['Fresh Para X\n']);
      expect(scanner.tailOf('Fresh Para X\n\nFresh Para Y'), 'Fresh Para Y');
    });

    test('200 段落流式长文基准：累计扫描字符数与提交块数严格线性 O(N)', () {
      final scanner = StreamingMarkdownBlockScanner();
      final buf = StringBuffer();
      final sw = Stopwatch()..start();
      const totalParagraphs = 200;

      for (var i = 0; i < totalParagraphs; i++) {
        if (i > 0) buf.write('\n\n');
        buf.write('Paragraph #$i with **bold** and `inline_code_$i` content.');
        scanner.advance(buf.toString());
      }
      sw.stop();

      final fullText = buf.toString();
      expect(scanner.committedBlocks.length, totalParagraphs - 1);
      // 每行最多被扫描一次，累计扫描字符数 <= 全文长度
      expect(scanner.totalScannedChars, lessThanOrEqualTo(fullText.length));
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('相邻无空行闭合代码块后紧跟未闭合围栏时，splitOpenFenceTail 仅拆分最后一个未闭合围栏', () {
      final scanner = StreamingMarkdownBlockScanner();
      const text =
          '```dart\nfinal first = 1;\n```\n```python\ndef second():\n    return 2';
      scanner.advance(text);

      expect(scanner.hasOpenFence, isTrue);
      final split = scanner.splitOpenFenceTail(scanner.tailOf(text));
      expect(split, isNotNull);
      expect(split!.prefixMarkdown, '```dart\nfinal first = 1;\n```');
      expect(split.codeBody, 'def second():\n    return 2');
    });
  });

  group(
    'StreamingTextController stripped snapshots & ReplyMarker fast path',
    () {
      test(
        'strippedThoughts 与 strippedContent 与 ReplyMarker.strip 结果完全一致',
        () async {
          final controller = StreamingTextController();
          addTearDown(controller.dispose);

          // 无标记文本走快速路径
          controller.appendThoughts('分析构图与光线');
          controller.appendContent('这是一段普通正文');
          await _flushWindow();
          expect(
            controller.strippedThoughts,
            ReplyMarker.strip(controller.thoughts),
          );
          expect(
            controller.strippedContent,
            ReplyMarker.strip(controller.content),
          );

          // 追加 [回复 #7] 标记与残留括号碎片
          controller.appendContent(' [回复 #7] 正式回答内容');
          controller.appendThoughts('\n思考完成 ]');
          await _flushWindow();
          expect(
            controller.strippedThoughts,
            ReplyMarker.strip(controller.thoughts),
          );
          expect(
            controller.strippedContent,
            ReplyMarker.strip(controller.content),
          );
          expect(controller.strippedContent, '这是一段普通正文正式回答内容');

          // reset 后清空
          controller.reset();
          expect(controller.strippedThoughts, isEmpty);
          expect(controller.strippedContent, isEmpty);
        },
      );
    },
  );

  group('IncrementalThoughtSanitizer', () {
    String joinSanitizerBlocks(
      IncrementalThoughtSanitizer sanitizer,
      String fullText,
    ) {
      final out = StringBuffer();
      final tail = sanitizer.tailText(fullText);
      for (var i = 0; i < sanitizer.committedBlocks.length; i++) {
        final b = sanitizer.committedBlocks[i];
        out.write(b.text);
        final hasMore =
            i < sanitizer.committedBlocks.length - 1 || tail.isNotEmpty;
        if (hasMore) {
          out.write(b.hasBlankGapAfter ? '\n\n' : '\n');
        }
      }
      if (tail.isNotEmpty) {
        out.write(tail);
      }
      return out.toString();
    }

    test('逐 token 流式推进与 sanitizeThoughtParagraphs 全量清理结果等价', () {
      const fullThought =
          '### **Step 1**: Analyze scene\n'
          '- Check *lighting* and `color`\n'
          '> Keep **composition** balanced\n\n'
          '1. Line one\n'
          '2. Line two\n'
          '3. Line three\n'
          '4. Line four\n'
          '5. Line five\n'
          '6. Line six\n'
          '7. Line seven\n'
          '8. Line eight\n'
          '9. Line nine\n\n'
          'Final summary with __bold__ text.';

      final sanitizer = IncrementalThoughtSanitizer();
      for (var end = 1; end <= fullThought.length; end += 7) {
        final prefix = fullThought.substring(
          0,
          end > fullThought.length ? fullThought.length : end,
        );
        sanitizer.advance(prefix);
      }
      sanitizer.advance(fullThought);

      expect(
        joinSanitizerBlocks(sanitizer, fullThought),
        sanitizeThoughtParagraphs(fullThought),
      );
      expect(sanitizer.firstCleanLine(fullThought), 'Step 1: Analyze scene');
    });

    test('500 行流式思考基准：累计扫描字符数严格线性 O(L)', () {
      final sanitizer = IncrementalThoughtSanitizer();
      final buf = StringBuffer();
      final sw = Stopwatch()..start();
      for (var i = 0; i < 500; i++) {
        buf.writeln('**Thought $i**: evaluating *prompt* `tag_$i` details');
        if (i % 10 == 9) {
          buf.writeln();
        }
        sanitizer.advance(buf.toString());
      }
      sw.stop();

      final fullText = buf.toString();
      expect(sanitizer.committedBlocks, isNotEmpty);
      expect(sanitizer.totalScannedChars, lessThanOrEqualTo(fullText.length));
      expect(sw.elapsedMilliseconds, lessThan(200));
    });
  });

  group('DebouncedAction', () {
    test('schedule 尾沿防抖取消前序计时并只执行最后一次回调', () async {
      final fired = <String>[];
      final done = Completer<void>();
      final debounced = DebouncedAction(
        delay: const Duration(milliseconds: 40),
      );

      debounced.schedule(() => fired.add('first'));
      expect(debounced.isActive, isTrue);
      debounced.schedule(() {
        fired.add('second');
        done.complete();
      });

      await done.future.timeout(const Duration(seconds: 2));
      expect(debounced.isActive, isFalse);
      expect(fired, ['second']);
      debounced.dispose();
    });

    test('coalesce 保持既有窗口不重置且仅触发一次', () async {
      var count = 0;
      final done = Completer<void>();
      final coalesced = DebouncedAction(
        delay: const Duration(milliseconds: 40),
        onFire: () {
          count++;
          if (!done.isCompleted) {
            done.complete();
          }
        },
      );

      coalesced.coalesce();
      expect(coalesced.isActive, isTrue);
      coalesced.coalesce();
      coalesced.coalesce();

      await done.future.timeout(const Duration(seconds: 2));
      expect(coalesced.isActive, isFalse);
      expect(count, 1);
      coalesced.dispose();
    });

    test('isAlive 返回 false 时定时器到期自动跳过执行', () async {
      var alive = true;
      var count = 0;
      final debounced = DebouncedAction(
        delay: const Duration(milliseconds: 30),
        isAlive: () => alive,
        onFire: () => count++,
      );

      debounced.schedule();
      alive = false;
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(debounced.isActive, isFalse);
      expect(count, 0);
      debounced.dispose();
    });

    test('flush 立即冲刷挂起任务，cancel 与默认 dispose 仅取消不执行', () async {
      var count = 0;
      final debounced = DebouncedAction(
        delay: const Duration(milliseconds: 200),
        onFire: () => count++,
      );

      expect(debounced.flush(), isFalse);
      debounced.schedule();
      expect(debounced.flush(), isTrue);
      expect(debounced.isActive, isFalse);
      expect(count, 1);

      debounced.schedule();
      debounced.cancel();
      expect(debounced.isActive, isFalse);
      expect(debounced.flush(), isFalse);

      debounced.schedule();
      debounced.dispose();
      expect(debounced.isActive, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(count, 1);
    });

    test('dispose(flushPending: true) 在释放时同步冲刷一次挂起任务', () {
      var alive = true;
      var count = 0;
      final debounced = DebouncedAction(
        delay: const Duration(milliseconds: 200),
        isAlive: () => alive,
        onFire: () => count++,
      );

      debounced.schedule();
      // 模拟 BoardController.dispose 先 markDisposed() 再冲刷的顺序
      alive = false;
      debounced.dispose(flushPending: true);

      expect(debounced.isActive, isFalse);
      expect(count, 1);

      // 再次 dispose 或 schedule 均为安全空操作
      debounced.schedule();
      debounced.dispose(flushPending: true);
      expect(count, 1);
    });
  });
}
