import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('输入框拖出下边缘后匀速续选到全文，视口不来回跳', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final text = List.generate(
      30,
      (i) => 'line ${i.toString().padLeft(2, '0')} chat draft',
    ).join('\n');
    final tail = 'TAIL_TOKEN_END';
    final full = '$text\n$tail';
    final controller = TextEditingController(text: full);
    final scroll = ScrollController();
    final deltas = <double>[];
    scroll.addListener(() {
      final offset = scroll.offset;
      deltas.add(offset);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              height: 96,
              child: StableEdgeSelection(
                controller: scroll,
                child: TextField(
                  controller: controller,
                  scrollController: scroll,
                  scrollPhysics: const StableSelectionScrollPhysics(),
                  scrollPadding: EdgeInsets.zero,
                  maxLines: null,
                  expands: true,
                  decoration: const InputDecoration(border: InputBorder.none),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(TextField));
    final gesture = await tester.startGesture(
      box.topLeft + const Offset(12, 8),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset(box.left + 12, box.bottom + 24));
    for (var i = 0; i < 360 && controller.selection.end < full.length; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    debugDefaultTargetPlatformOverride = null;

    expect(controller.selection.end, full.length);
    expect(full.substring(controller.selection.start), contains(tail));
    expect(deltas, isNotEmpty);
    for (var i = 1; i < deltas.length; i++) {
      final step = deltas[i] - deltas[i - 1];
      expect(step, greaterThanOrEqualTo(-0.5));
      expect(step, lessThanOrEqualTo(8.5));
    }
  });

  testWidgets('触控按住输入框下边缘同样能选到末尾', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final text =
        '${List.filled(24, 'touch line of the draft').join('\n')}\nEND';
    final controller = TextEditingController(text: text);
    final scroll = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              height: 80,
              child: StableEdgeSelection(
                controller: scroll,
                child: TextField(
                  controller: controller,
                  scrollController: scroll,
                  scrollPhysics: const StableSelectionScrollPhysics(),
                  scrollPadding: EdgeInsets.zero,
                  maxLines: null,
                  expands: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(TextField));
    final gesture = await tester.startGesture(
      box.topLeft + const Offset(10, 8),
      kind: PointerDeviceKind.touch,
    );
    await gesture.moveTo(Offset(box.left + 10, box.bottom + 20));
    for (var i = 0; i < 360 && controller.selection.end < text.length; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    expect(controller.selection.end, text.length);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('限高文本框拖出边缘时只滚自己，外层列表不动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final text = List.generate(
      40,
      (i) => 'tool line $i ${'x' * 12}',
    ).join('\n');
    final tail = 'TOOL_TAIL';
    final full = '$text\n$tail';
    final parent = ScrollController();
    final deltas = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 360,
            child: ListView(
              controller: parent,
              children: [
                const SizedBox(height: 48, child: Text('above')),
                BoundedSelectableText(
                  text: full,
                  maxHeight: 100,
                  style: const TextStyle(fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 480, child: Text('below')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(BoundedSelectableText));
    final inner = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(BoundedSelectableText),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    inner.addListener(() => deltas.add(inner.pixels));
    int selectionEnd() {
      final selection = tester
          .state<EditableTextState>(find.byType(EditableText))
          .textEditingValue
          .selection;
      return selection.isValid ? selection.end : -1;
    }

    final gesture = await tester.startGesture(
      box.topLeft + const Offset(8, 8),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset(box.left + 8, box.bottom + 16));
    for (var i = 0; i < 400 && selectionEnd() < full.length; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();

    final selection = tester
        .state<EditableTextState>(find.byType(EditableText))
        .textEditingValue
        .selection;
    expect(selection.end, full.length);
    expect(parent.offset, 0);
    expect(deltas, isNotEmpty);
    for (var i = 1; i < deltas.length; i++) {
      final step = deltas[i] - deltas[i - 1];
      expect(step, greaterThanOrEqualTo(-0.5));
      expect(step, lessThanOrEqualTo(8.5));
    }
    debugDefaultTargetPlatformOverride = null;
    parent.dispose();
  });

  testWidgets('Markdown 拖出列表下边缘会平稳滚出全文并选中末尾', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final data = [
      ...List.generate(10, (i) => 'Paragraph $i. ${'word ' * 12}'),
      'TAIL_TOKEN_END is the last paragraph of this message.',
    ].join('\n\n');
    final parent = ScrollController();
    final offsets = <double>[];
    parent.addListener(() => offsets.add(parent.offset));
    String selected = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SizedBox(
            height: 160,
            child: SelectionArea(
              onSelectionChanged: (content) {
                selected = content?.plainText ?? '';
              },
              child: ListView(
                controller: parent,
                children: [AgentMarkdownBody(data: data)],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<MarkdownBody>(find.byType(MarkdownBody)).selectable,
      isFalse,
    );
    final viewport = tester.getRect(find.byType(ListView));
    final gesture = await tester.startGesture(
      viewport.topLeft + const Offset(16, 12),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset(viewport.left + 16, viewport.bottom + 28));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();

    expect(offsets, isNotEmpty);
    expect(parent.offset, greaterThan(40));
    for (var i = 1; i < offsets.length; i++) {
      expect(offsets[i], greaterThanOrEqualTo(offsets[i - 1] - 0.5));
    }
    expect(selected, contains('TAIL_TOKEN_END'));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('代码块拖出右边缘时横向滚动不来回跳，并能选到行尾', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final line = '${'abcdefghij' * 8}CODE_TAIL';
    final data = 'intro\n\n```\n$line\n```\n';
    final samples = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SizedBox(
            width: 180,
            child: SelectionArea(child: AgentMarkdownBody(data: data)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.right,
      ),
    );
    scrollable.position.addListener(
      () => samples.add(scrollable.position.pixels),
    );
    final box = tester.getRect(find.byType(SingleChildScrollView));
    final gesture = await tester.startGesture(
      box.centerLeft + const Offset(8, 0),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset(box.right + 30, box.center.dy));
    String selectedText() {
      final value = tester
          .state<EditableTextState>(find.byType(EditableText))
          .textEditingValue;
      final selection = value.selection;
      if (!selection.isValid) return '';
      return selection.textInside(value.text);
    }

    for (var i = 0; i < 500 && !selectedText().contains('CODE_TAIL'); i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pump();
    expect(samples, isNotEmpty);
    for (var i = 1; i < samples.length; i++) {
      final step = samples[i] - samples[i - 1];
      expect(step, greaterThanOrEqualTo(-0.5));
      expect(step, lessThanOrEqualTo(8.5));
    }
    expect(selectedText(), contains('CODE_TAIL'));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'TextField inside StableEdgeSelection auto-scrolls on input while keeping drag speed capped',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final scrollController = ScrollController();
      final textController = TextEditingController();
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        scrollController.dispose();
        textController.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: StableEdgeSelection(
                  controller: scrollController,
                  child: TextField(
                    controller: textController,
                    scrollController: scrollController,
                    maxLines: 3,
                    minLines: 1,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(TextField));
      await tester.pump();

      // 输入超过 3 行可见高度的文本，未传递自定义 scrollPhysics 时仍应自动滚到底部
      final lines = List.generate(
        12,
        (i) => 'prompt line $i HEAD_TAG',
      ).join('\n');
      await tester.enterText(find.byType(TextField), '$lines\nTAIL_TOKEN');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 150));

      expect(scrollController.position.maxScrollExtent, greaterThan(0));
      expect(scrollController.offset, greaterThan(0));
      expect(
        (scrollController.position.maxScrollExtent - scrollController.offset)
            .abs(),
        lessThan(24.0),
      );

      // 拖选超出上边缘时，抑制隐式滚动且仍保持每帧步长上限 (<= 8.5 px)
      final startOffset = scrollController.offset;
      final box = tester.getRect(find.byType(TextField));
      final gesture = await tester.startGesture(
        Offset(box.center.dx, box.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();

      final samples = <double>[];
      scrollController.addListener(() => samples.add(scrollController.offset));
      await gesture.moveTo(Offset(box.center.dx, box.top - 40));
      for (var i = 0; i < 60 && scrollController.offset > 0; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();

      expect(samples, isNotEmpty);
      expect(scrollController.offset, lessThan(startOffset));
      for (var i = 1; i < samples.length; i++) {
        final delta = samples[i] - samples[i - 1];
        expect(delta, lessThanOrEqualTo(0.5));
        expect(delta.abs(), lessThanOrEqualTo(8.5));
      }
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('UI 缩放下列表滚动后拖动多选命中光标所在行，不向下偏移且不误触发自动滚动', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    String selected = '';

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: AppUiZoomScope(
          zoom: 1.25,
          child: Scaffold(
            body: SizedBox(
              width: 360,
              height: 240,
              child: ZoomSafeScrollableSelection(
                controller: scroll,
                onSelectionChanged: (content) {
                  selected = content?.plainText ?? '';
                },
                child: ListView.builder(
                  controller: scroll,
                  itemCount: 30,
                  itemBuilder: (context, index) => ZoomSafeSelectableItem(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        'ROW_MARKER_${index.toString().padLeft(2, '0')}_END',
                        maxLines: 1,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 先向下滚动一段大距离（原生 _ScrollableSelectionContainerDelegate 在 zoom=1.25 下
    // 会产生 +scrollOffset * 0.25 ≈ +110px 的致命向下偏移并误触发边缘自动滚动）
    scroll.jumpTo(440);
    await tester.pumpAndSettle();
    final offsetBeforeDrag = scroll.offset;
    final listRect = tester.getRect(find.byType(ListView));

    // 动态定位当前视口中部偏下的一行，检验拖动多选是否精准命中该行且不误触发自动滚动
    String? targetMarker;
    Rect? targetRect;
    for (var i = 0; i < 30; i++) {
      final marker = 'ROW_MARKER_${i.toString().padLeft(2, '0')}';
      final finder = find.textContaining(marker);
      if (finder.evaluate().isEmpty) continue;
      final r = tester.getRect(finder);
      if (r.top >= listRect.top + 40 && r.bottom <= listRect.bottom - 30) {
        targetMarker = marker;
        targetRect = r;
      }
    }
    expect(targetMarker, isNotNull);
    expect(targetRect, isNotNull);

    final gesture = await tester.startGesture(
      Offset(targetRect!.left + 2, targetRect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(Offset(targetRect.right - 2, targetRect.center.dy));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    final targetIndex = int.parse(targetMarker!.split('_').last);
    final lowerMarker =
        'ROW_MARKER_${(targetIndex + 2).toString().padLeft(2, '0')}';
    expect(selected, contains(targetMarker));
    expect(selected, isNot(contains(lowerMarker)));
    expect((scroll.offset - offsetBeforeDrag).abs(), lessThan(1.0));
    debugDefaultTargetPlatformOverride = null;
  });
}
