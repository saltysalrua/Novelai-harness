import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/prompt_library_sync_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/cloud_sync/cloud_sync_diff_dialog.dart';

CloudSyncPlan _buildLargePlan(int count) {
  final items = <CloudSyncDiffItem>[
    for (var i = 0; i < count; i++)
      CloudSyncDiffItem(
        id: 'item_$i',
        scope: i % 2 == 0
            ? CloudSyncScope.promptLibrary
            : CloudSyncScope.preferences,
        itemKey: 'key_$i',
        title: i == 0 ? 'Conflict Alpha' : 'Entry $i',
        subtitle: 'subtitle_$i',
        action: i == 0
            ? CloudSyncDiffAction.conflict
            : (i % 3 == 0
                  ? CloudSyncDiffAction.download
                  : CloudSyncDiffAction.upload),
        localSummary: 'local_$i',
        remoteSummary: 'remote_$i',
        fieldDiffs: [
          CloudSyncFieldDiff(
            field: 'content',
            localValue: 'local_val_$i',
            remoteValue: 'remote_val_$i',
          ),
        ],
        defaultResolution: i == 0
            ? CloudSyncResolution.keepLocal
            : (i % 3 == 0
                  ? CloudSyncResolution.keepRemote
                  : CloudSyncResolution.keepLocal),
        appliedResolution: i % 3 == 0
            ? CloudSyncResolution.keepRemote
            : CloudSyncResolution.keepLocal,
      ),
  ];

  return CloudSyncPlan(
    mode: PromptLibrarySyncMode.merge,
    items: items,
    workerProtocolVersion: 2,
    httpRequests: 1,
    dailyRequestsUsed: 1,
    dailyRequestBudget: 500,
    generatedAt: DateTime.utc(2026, 1, 1),
  );
}

Widget _wrapWithApp(Widget child) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets(
    'CloudSyncDiffDialog virtualizes 200+ items, defers collapsed panels, searches, filters, and confirms',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final plan = _buildLargePlan(220);
      Map<String, CloudSyncResolution>? result;

      await tester.pumpWidget(
        _wrapWithApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await CloudSyncDiffDialog.show(context, plan: plan);
              },
              child: const Text('Open Diff'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Diff'));
      await tester.pumpAndSettle();

      // Offscreen items should be virtualized and not built eagerly.
      expect(find.text('Conflict Alpha'), findsOneWidget);
      expect(find.text('Entry 210'), findsNothing);

      // Only the 1 initially-expanded conflict item mounts AppPanelReveal.
      expect(find.byType(AppPanelReveal), findsOneWidget);

      // Search narrows directly to offscreen item 210.
      await tester.enterText(find.byType(TextField), 'Entry 210');
      await tester.pumpAndSettle();
      final entry210Card = find.descendant(
        of: find.byType(ListView),
        matching: find.text('Entry 210'),
      );
      expect(entry210Card, findsOneWidget);
      expect(find.text('Conflict Alpha'), findsNothing);
      // Entry 210 is collapsed, so 0 AppPanelReveal instances are mounted.
      expect(find.byType(AppPanelReveal), findsNothing);

      // Expanding Entry 210 lazily mounts AppPanelReveal and field diff table.
      await tester.tap(entry210Card);
      await tester.pumpAndSettle();
      expect(find.byType(AppPanelReveal), findsOneWidget);
      expect(find.text('local_val_210'), findsOneWidget);

      // Collapsing Entry 210 unmounts AppPanelReveal after close animation.
      await tester.tap(entry210Card);
      await tester.pumpAndSettle();
      expect(find.byType(AppPanelReveal), findsNothing);

      // Confirm returns resolutions for all 220 items.
      await tester.tap(find.byKey(const Key('cloud_sync_diff_confirm_button')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.length, 220);
    },
  );

  testWidgets('CloudSyncHistoryDialog virtualizes 200+ history items', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final plan = _buildLargePlan(220);
    final record = CloudSyncHistoryRecord(
      id: 'rec_1',
      syncedAt: DateTime.utc(2026, 1, 1, 12, 0),
      mode: PromptLibrarySyncMode.merge,
      isAuto: false,
      httpRequests: 2,
      uploadedBlobs: 0,
      downloadedBlobs: 0,
      pushedCount: 147,
      pulledCount: 73,
      deletedLocalCount: 0,
      deletedRemoteCount: 0,
      conflictResolvedCount: 1,
      skippedCount: 0,
      items: plan.items,
    );

    await tester.pumpWidget(
      _wrapWithApp(CloudSyncHistoryDialog(history: [record])),
    );
    await tester.pumpAndSettle();

    // Offscreen history item should not be built eagerly.
    expect(find.text('Entry 210'), findsNothing);
    // All history items start collapsed, so 0 AppPanelReveal widgets are mounted.
    expect(find.byType(AppPanelReveal), findsNothing);

    // Expanding a visible card lazily mounts its detail table.
    await tester.tap(find.text('Conflict Alpha'));
    await tester.pumpAndSettle();
    expect(find.byType(AppPanelReveal), findsOneWidget);
    expect(find.text('local_val_0'), findsOneWidget);
  });
}
