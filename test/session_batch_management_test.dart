import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_session_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late StudioViewModel vm;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = Directory.systemTemp.createTempSync('session_batch_');
    vm = StudioViewModel(sessionLogBaseDir: directory.path);
    await vm.init();
    await vm.chat.createNewSession(title: '目标 A');
    await vm.chat.createNewSession(title: '目标 B');
    await vm.chat.createNewSession(title: '保留 C');
  });

  tearDown(() async {
    vm.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  test('批量删除包含当前会话后切至剩余会话，全部删除后创建空会话', () async {
    final keep = vm.chat.sessions.firstWhere((s) => s.title == '目标 A').id;
    final ids = vm.chat.sessions
        .where((s) => s.id != keep)
        .map((s) => s.id)
        .toList();
    await vm.chat.deleteSessions([...ids, ...ids]);
    expect(vm.chat.currentSessionId, keep);
    expect(vm.chat.sessions.map((s) => s.id), [keep]);
    await vm.chat.deleteSessions([keep]);
    expect(vm.chat.currentSessionId, isNot(keep));
    expect(vm.chat.messages, isEmpty);
  });

  test('切换至较早会话后重启 StudioViewModel，恢复之前选中的会话而非跳回最新会话', () async {
    final older = vm.chat.sessions.firstWhere((s) => s.title == '目标 A').id;
    await vm.chat.switchSession(older);
    expect(vm.chat.currentSessionId, older);
    // 让 SharedPreferences 串行写队列落盘
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final restarted = StudioViewModel(sessionLogBaseDir: directory.path);
    try {
      await restarted.init();
      expect(restarted.chat.currentSessionId, older);
    } finally {
      restarted.dispose();
    }
  });

  testWidgets('搜索结果全选后确认批量删除，不删除未命中会话', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: ListenableBuilder(
              listenable: vm,
              builder: (_, _) =>
                  AgentSessionListView(controller: vm.chat, onBack: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(vm.chat.refreshSessions);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '目标');
    await tester.pumpAndSettle();
    await tester.tap(find.text('批量管理'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppCheckbox).first);
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);
    await tester.tap(find.byTooltip('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除选中的 2 个会话？此操作无法撤销。'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppActionButton, '删除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 目录流与 isolate 是真实异步 IO；逐次让出真实事件循环并 pump，
    // 避免在 fakeAsync 内 pumpAndSettle 把等待磁盘的忙碌动画推进到超时。
    for (var attempt = 0; attempt < 100; attempt++) {
      if (!vm.chat.sessions.any((s) => s.title.startsWith('目标')) &&
          find.byType(AppProgressBar).evaluate().isEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(vm.chat.sessions.where((s) => s.title.startsWith('目标')), isEmpty);
    expect(vm.chat.sessions.any((s) => s.title == '保留 C'), isTrue);
    expect(tester.takeException(), isNull);
  });
}
