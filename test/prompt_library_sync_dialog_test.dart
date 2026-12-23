import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/prompt_library_service.dart';
import 'package:novelai_harness/data/services/prompt_library_sync_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_sync_dialog.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_prompt_library_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PromptLibraryView & PromptLibrarySyncDialog Widget Tests', () {
    late Directory tempDir;
    late FakeCloudflareSyncServer server;
    late StudioViewModel vm;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('sync_ui_test_');
      PromptLibraryService.instance.setCustomStorageDirectory(tempDir.path);
      server = FakeCloudflareSyncServer(expectedToken: 'ui-token');
      server.entriesByNs['default'] = {
        'remote_1': {
          'id': 'remote_1',
          'title': '云端同步测试词条',
          'category': '风格',
          'prompt': 'masterpiece, oil painting',
          'negativePrompt': '',
          'tags': ['cloud'],
          'isFavorite': false,
          'isBuiltin': false,
          'previewHash': null,
          'previewExt': null,
          'createdAt': '2026-11-18T10:00:00.000Z',
          'updatedAt': '2026-11-18T10:00:00.000Z',
          'deletedAt': null,
          'revision': 1,
        },
      };
      server.revision = 1;

      final syncService = PromptLibrarySyncService(
        libraryService: PromptLibraryService.instance,
        httpClient: server.client,
      );
      vm = StudioViewModel(
        configService: ConfigService(),
        promptLibraryService: PromptLibraryService.instance,
        promptLibrarySyncService: syncService,
        sessionLogBaseDir: tempDir.path,
      );
      await vm.init();
    });

    tearDown(() {
      vm.dispose();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets(
      'Clicking Cloud Sync button opens sync dialog when unconfigured and syncs after configuring',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData.light(),
            home: Scaffold(body: PromptLibraryView(viewModel: vm)),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Cloud Sync button while unconfigured -> opens PromptLibrarySyncDialog
        final syncBtn = find.byKey(const Key('library_cloud_sync_button'));
        expect(syncBtn, findsOneWidget);
        await tester.tap(syncBtn);
        await tester.pumpAndSettle();

        expect(find.byType(PromptLibrarySyncDialog), findsOneWidget);

        // Fill endpoint and token
        final fields = find.descendant(
          of: find.byType(PromptLibrarySyncDialog),
          matching: find.byType(TextField),
        );
        expect(fields, findsNWidgets(3));
        await tester.enterText(fields.at(0), 'https://sync.example.com');
        await tester.enterText(fields.at(1), 'ui-token');
        await tester.pump();

        // Trigger merge sync inside dialog (runAsync lets SharedPreferences + File I/O complete)
        await tester.runAsync(() async {
          await tester.tap(find.text('立即云同步 (双向合并)'));
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (vm.library.entries.isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));

        expect(vm.library.entries.length, 1);
        expect(vm.library.entries.first.title, '云端同步测试词条');

        // Close dialog and verify card is visible in gallery
        await tester.tap(find.text('关闭'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('云端同步测试词条'), findsOneWidget);
      },
    );

    testWidgets(
      'Manage menu opens Notion context menu and sync dialog supports inline overwrite confirmation',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.runAsync(
          () => vm.library.saveSyncConfig(
            const PromptLibrarySyncConfig(
              endpoint: 'https://sync.example.com',
              token: 'ui-token',
              namespace: 'default',
            ),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData.light(),
            home: Scaffold(body: PromptLibraryView(viewModel: vm)),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Tap Manage button -> opens Notion-style context menu
        final manageBtn = find.byKey(const Key('library_manage_menu_button'));
        expect(manageBtn, findsOneWidget);
        await tester.tap(manageBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('云同步设置...'), findsOneWidget);
        expect(find.text('导出词库 (JSON)'), findsOneWidget);
        expect(find.text('导入词库 (JSON)'), findsOneWidget);

        // Open sync dialog from Manage menu
        await tester.tap(find.text('云同步设置...'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(PromptLibrarySyncDialog), findsOneWidget);

        // Already configured -> connection settings collapsed, overwrite section collapsed
        expect(find.text('连接配置'), findsOneWidget);
        expect(find.text('强制覆盖与恢复'), findsOneWidget);
        expect(find.text('确认覆盖'), findsNothing);

        // Expand Force Overwrite & Recovery section
        await tester.tap(find.text('强制覆盖与恢复'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        // Tap Force Pull -> shows inline confirmation bar (no second stacked modal)
        final forcePullBtn = find.text('强制拉取覆盖本地').last;
        await tester.ensureVisible(forcePullBtn);
        await tester.tap(forcePullBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        final confirmBtn = find.text('确认覆盖');
        expect(confirmBtn, findsOneWidget);
        await tester.ensureVisible(confirmBtn);
        await tester.runAsync(() async {
          await tester.tap(confirmBtn);
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (vm.library.entries.isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        });
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));

        expect(vm.library.entries.length, 1);
        expect(vm.library.entries.first.title, '云端同步测试词条');

        await tester.tap(find.text('关闭'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  });
}
