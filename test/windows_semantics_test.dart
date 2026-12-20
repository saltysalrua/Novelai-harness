import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/main.dart';
import 'package:novelai_harness/ui/core/locale/app_locale_controller.dart';
import 'package:novelai_harness/ui/core/theme/ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _WindowsSemanticsTreeRecorder {
  final nodes = <int, List<int>>{};
  final violations = <String>[];

  void accept(Map<int, ({String label, List<int> children})> updates) {
    if (updates.isEmpty) return;
    if (nodes.isEmpty && !updates.containsKey(0)) {
      violations.add('Initial update is missing root 0');
    }
    for (final entry in updates.entries) {
      nodes[entry.key] = entry.value.children;
    }
    if (!nodes.containsKey(0)) return;
    final reachable = <int>{};
    void visit(int id) {
      if (!reachable.add(id)) return;
      final children = nodes[id];
      if (children == null) {
        violations.add('Missing referenced node $id');
        return;
      }
      for (final child in children) {
        visit(child);
      }
    }

    visit(0);
    for (final entry in updates.entries) {
      if (!reachable.contains(entry.key)) {
        violations.add('${entry.key}: ${entry.value.label}');
      }
    }
    nodes.removeWhere((id, _) => !reachable.contains(id));
  }
}

class _WindowsRecordingBinding extends AutomatedTestWidgetsFlutterBinding {
  final recorder = _WindowsSemanticsTreeRecorder();

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      _WindowsRecordingBuilder(recorder);
}

class _WindowsRecordingBuilder extends Fake
    implements ui.SemanticsUpdateBuilder {
  _WindowsRecordingBuilder(this.recorder);
  final _WindowsSemanticsTreeRecorder recorder;
  final updates = <int, ({String label, List<int> children})>{};

  @override
  Object? noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #updateNode) {
      final args = invocation.namedArguments;
      updates[args[#id]! as int] = (
        label: args[#label]! as String,
        children: List<int>.of(args[#childrenInTraversalOrder]! as List<int>),
      );
      return null;
    }
    if (invocation.memberName == #updateCustomAction) return null;
    return super.noSuchMethod(invocation);
  }

  @override
  ui.SemanticsUpdate build() {
    recorder.accept(updates);
    return ui.SemanticsUpdateBuilder().build();
  }
}

void main() {
  final binding = _WindowsRecordingBinding();
  WidgetController.hitTestWarningShouldBeFatal = true;

  setUp(() {
    binding.recorder.nodes.clear();
    binding.recorder.violations.clear();
  });

  testWidgets(
    'late Windows semantics activation, tooltips, and settings stay connected',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key': '',
        'novelai_enable_tag_dictionary_auto_update': false,
        'novelai_enable_image_persistence': false,
      });
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      AppLocaleController.instance.syncFromConfig(
        const AppConfig(localePreference: AppLocalePreference.zh),
      );
      addTearDown(AppLocaleController.instance.resetForTest);
      addTearDown(AppUiZoomController.instance.resetForTest);

      await tester.pumpWidget(const NovelAiHarnessApp());
      await tester.pumpAndSettle();
      expect(binding.recorder.nodes, isEmpty);

      final handle = tester.ensureSemantics();
      try {
        await tester.pumpAndSettle();
        expect(binding.recorder.nodes.length, greaterThan(10));
        expect(binding.recorder.violations, isEmpty);

        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: const Offset(1, 1));
        addTearDown(mouse.removePointer);

        for (final label in ['参数', '提示词', '修复', '词库']) {
          final target = find.text(label).first;
          await mouse.moveTo(tester.getCenter(target));
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
          expect(binding.recorder.violations, isEmpty, reason: 'hover $label');
        }

        final settingsButton = find.byKey(const Key('sidebar_settings_button'));
        await tester.tap(settingsButton);
        await tester.pumpAndSettle();

        final language = find.byType(AppDropdown<AppLocalePreference>);
        await tester.ensureVisible(language);
        await tester.tap(language);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byWidgetPredicate(
            (widget) =>
                widget is DropdownMenuItem<AppLocalePreference> &&
                widget.value == AppLocalePreference.en,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('保存设置'));
        await tester.pumpAndSettle();

        expect(AppLocaleController.instance.locale.value, const Locale('en'));
        expect(binding.recorder.violations, isEmpty);
        expect(binding.recorder.nodes.length, greaterThan(10));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      } finally {
        handle.dispose();
      }
    },
    semanticsEnabled: false,
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    'Windows root app shell exposes interactive semantics tree',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key': '',
        'novelai_enable_tag_dictionary_auto_update': false,
        'novelai_enable_image_persistence': false,
      });
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      AppLocaleController.instance.syncFromConfig(
        const AppConfig(localePreference: AppLocalePreference.zh),
      );
      addTearDown(AppLocaleController.instance.resetForTest);
      addTearDown(AppUiZoomController.instance.resetForTest);

      await tester.pumpWidget(const NovelAiHarnessApp());
      await tester.pumpAndSettle();

      // Verify root app does not wrap Windows subtree in ExcludeSemantics.
      expect(binding.recorder.nodes.length, greaterThan(10));

      // Verify interactive controls are discoverable in the semantics tree.
      expect(find.bySemanticsLabel(RegExp('设置')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('参数设置')), findsWidgets);
      expect(
        tester.getSemantics(find.byKey(const Key('sidebar_settings_button'))),
        matchesSemantics(
          label: '设置',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      final parameters = tester.getSemantics(find.text('参数'));
      expect(parameters.label, '参数');
      expect(parameters.flagsCollection.isButton, isTrue);
      expect(
        parameters.flagsCollection.isSelected == ui.Tristate.isTrue,
        isTrue,
      );
      final prompts = tester.getSemantics(find.text('提示词'));
      expect(prompts.label, '提示词');
      expect(prompts.flagsCollection.isButton, isTrue);

      // Activate a semantic tap action on Windows to switch Studio views.
      tester.platformDispatcher.onSemanticsActionEvent!(
        ui.SemanticsActionEvent(
          type: ui.SemanticsAction.tap,
          viewId: tester.view.viewId,
          nodeId: tester.getSemantics(find.text('提示词')).id,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('提示词管理')), findsWidgets);
      expect(
        tester.getSemantics(find.text('提示词')).flagsCollection.isSelected ==
            ui.Tristate.isTrue,
        isTrue,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
