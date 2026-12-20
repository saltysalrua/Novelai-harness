import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_autocomplete_panel.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_resize_divider.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_thumbnail_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/resizable_split_view.dart';

Widget _wrapApp(
  Widget child, {
  ThemeData? theme,
  Locale? locale,
  bool includeLocalizations = true,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.lightTheme,
    locale: locale,
    localizationsDelegates: includeLocalizations
        ? AppLocalizations.localizationsDelegates
        : null,
    supportedLocales: includeLocalizations
        ? AppLocalizations.supportedLocales
        : const <Locale>[Locale('en')],
    home: Scaffold(body: Center(child: child)),
  );
}

bool _hasFocusRingWithColor(WidgetTester tester, Finder scope, Color expected) {
  final boxes = tester.widgetList<DecoratedBox>(
    find.descendant(of: scope, matching: find.byType(DecoratedBox)),
  );
  for (final box in boxes) {
    if (box.position != DecorationPosition.foreground) continue;
    final decoration = box.decoration;
    if (decoration is BoxDecoration) {
      final border = decoration.border;
      if (border is Border &&
          border.top.color == expected &&
          border.top.width == 2.0) {
        return true;
      }
    }
  }
  return false;
}

void main() {
  group('Keyboard focus, activation, and focus rings', () {
    testWidgets('AppTheme restores visible focusColor while keeping NoSplash', (
      tester,
    ) async {
      for (final (theme, expectedBase) in [
        (AppTheme.lightTheme, AppColorsExtension.light.borderFocus),
        (AppTheme.darkTheme, AppColorsExtension.dark.borderFocus),
      ]) {
        expect(theme.focusColor, isNot(Colors.transparent));
        expect(theme.focusColor.a, greaterThan(0.0));
        expect(theme.focusColor.r, closeTo(expectedBase.r, 0.01));
        expect(theme.focusColor.g, closeTo(expectedBase.g, 0.01));
        expect(theme.focusColor.b, closeTo(expectedBase.b, 0.01));
        expect(theme.splashFactory, NoSplash.splashFactory);
      }
    });

    testWidgets(
      'Tab skips disabled controls and Enter/Space activate enabled AppTactilePressable controls',
      (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(() {
          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic;
        });

        var actionTapped = 0;
        var iconTapped = 0;
        var navTapped = 0;
        var switchVal = false;
        var checkboxVal = false;
        var pillVal = 'a';
        var cardBarVal = 'x';
        var cardTapped = 0;
        var thumbTapped = 0;

        await tester.pumpWidget(
          _wrapApp(
            SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppActionButton(
                    label: 'Run',
                    onPressed: () => actionTapped++,
                  ),
                  const AppActionButton(label: 'Disabled', onPressed: null),
                  AppIconButton(
                    icon: Icons.add,
                    tooltip: 'Add item',
                    onPressed: () => iconTapped++,
                  ),
                  AppNavTile(title: 'Gallery', onTap: () => navTapped++),
                  AppSwitch(
                    value: switchVal,
                    onChanged: (v) => switchVal = v,
                    semanticLabel: 'Auto save',
                  ),
                  AppCheckbox(
                    value: checkboxVal,
                    onChanged: (v) => checkboxVal = v,
                    label: 'Include metadata',
                  ),
                  AppSegmentedPillBar<String>(
                    items: const [
                      AppSegmentedItem(value: 'a', label: 'A'),
                      AppSegmentedItem(value: 'b', label: 'B'),
                    ],
                    selectedValue: pillVal,
                    onValueChanged: (v) => pillVal = v,
                  ),
                  AppSegmentedCardBar<String>(
                    items: const [
                      AppSegmentedItem(value: 'x', label: 'X'),
                      AppSegmentedItem(value: 'y', label: 'Y'),
                    ],
                    selectedValue: cardBarVal,
                    onValueChanged: (v) => cardBarVal = v,
                  ),
                  AppCard(
                    onTap: () => cardTapped++,
                    child: const Text('Card body'),
                  ),
                  SizedBox(
                    width: 60,
                    child: AppThumbnailCard(
                      imageWidget: const ColoredBox(color: Colors.blue),
                      onTap: () => thumbTapped++,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tab to AppActionButton ('Run') and press Enter
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(actionTapped, 1);

        // Next Tab should skip disabled AppActionButton and land on AppIconButton
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(iconTapped, 1);

        // Tab -> AppNavTile
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(navTapped, 1);

        // Tab -> AppSwitch
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(switchVal, isTrue);

        // Tab -> AppCheckbox
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(checkboxVal, isTrue);

        // Tab -> Pill 'A', Tab -> Pill 'B'
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(pillVal, 'b');

        // Tab -> CardBar 'X', Tab -> CardBar 'Y'
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(cardBarVal, 'y');

        // Tab -> AppCard
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(cardTapped, 1);

        // Tab -> AppThumbnailCard
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(thumbTapped, 1);
      },
    );

    testWidgets(
      'Nested AppTactilePressable does not double-trigger parent on Enter',
      (tester) async {
        var cardTaps = 0;
        var buttonTaps = 0;
        final innerFocus = FocusNode();
        addTearDown(innerFocus.dispose);

        await tester.pumpWidget(
          _wrapApp(
            AppCard(
              onTap: () => cardTaps++,
              child: AppTactilePressable(
                focusNode: innerFocus,
                onTap: () => buttonTaps++,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Inner Action'),
                ),
              ),
            ),
          ),
        );

        innerFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(buttonTaps, 1);
        expect(cardTaps, 0);
      },
    );

    testWidgets(
      'Focus ring uses borderFocus in light and dark themes only in traditional mode',
      (tester) async {
        for (final (theme, expectedColor) in [
          (AppTheme.lightTheme, AppColorsExtension.light.borderFocus),
          (AppTheme.darkTheme, AppColorsExtension.dark.borderFocus),
        ]) {
          final focusNode = FocusNode();
          addTearDown(focusNode.dispose);

          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.alwaysTraditional;
          await tester.pumpWidget(
            _wrapApp(
              AppTactilePressable(
                key: ValueKey(theme.brightness),
                focusNode: focusNode,
                onTap: () {},
                child: const SizedBox(width: 80, height: 32),
              ),
              theme: theme,
            ),
          );
          await tester.pumpAndSettle();

          focusNode.requestFocus();
          await tester.pump();
          await tester.pump();
          expect(
            _hasFocusRingWithColor(
              tester,
              find.byType(AppTactilePressable),
              expectedColor,
            ),
            isTrue,
          );

          // In touch highlight mode, the keyboard focus ring must not render.
          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.alwaysTouch;
          await tester.pump();
          await tester.pump();
          expect(
            _hasFocusRingWithColor(
              tester,
              find.byType(AppTactilePressable),
              expectedColor,
            ),
            isFalse,
          );
        }
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic;
      },
    );

    testWidgets(
      'Direct GestureDetector core widgets (AppAutocompletePanel, AppWindowButton) support keyboard focus and activation',
      (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(() {
          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic;
        });

        String? selectedSuggestion;
        var windowPressed = 0;

        await tester.pumpWidget(
          _wrapApp(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppWindowButton(
                  icon: Icons.remove,
                  iconSize: 14,
                  tooltip: 'Minimize',
                  onPressed: () => windowPressed++,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: 240,
                  child: AppAutocompletePanel<String>(
                    items: const ['masterpiece', 'best_quality'],
                    selectedIndex: 0,
                    onSelect: (value) => selectedSuggestion = value,
                    itemBuilder: (_, item, _, _) => Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(item),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tab -> AppWindowButton
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          _hasFocusRingWithColor(
            tester,
            find.byType(AppWindowButton),
            AppColorsExtension.light.borderFocus,
          ),
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(windowPressed, 1);

        // Tab -> first autocomplete item
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(selectedSuggestion, 'masterpiece');
      },
    );
  });

  group('Core widget Semantics roles, labels, and state transitions', () {
    testWidgets(
      'AppDropdown exposes button, value, expanded state, and option selected semantics',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var current = 'v4';
          await tester.pumpWidget(
            _wrapApp(
              StatefulBuilder(
                builder: (context, setState) => SizedBox(
                  width: 200,
                  child: AppDropdown<String>(
                    value: current,
                    items: const [
                      AppDropdownItem(value: 'v4', label: 'Model V4'),
                      AppDropdownItem(value: 'v5', label: 'Model V5'),
                    ],
                    onChanged: (v) => setState(() => current = v),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final triggerSemantics = tester.getSemantics(
            find.byType(AppDropdown<String>),
          );
          expect(triggerSemantics.flagsCollection.isButton, isTrue);
          expect(triggerSemantics.value, 'Model V4');
          expect(
            triggerSemantics.flagsCollection.isExpanded,
            ui.Tristate.isFalse,
          );

          await tester.tap(find.byType(AppDropdown<String>));
          await tester.pumpAndSettle();

          final expandedTrigger = tester.getSemantics(
            find.byType(AppDropdown<String>),
          );
          expect(
            expandedTrigger.flagsCollection.isExpanded,
            ui.Tristate.isTrue,
          );

          final v4Option = tester.getSemantics(
            find.ancestor(
              of: find.byWidgetPredicate(
                (w) => w is DropdownMenuItem<String> && w.value == 'v4',
              ),
              matching: find.byType(AppTactilePressable),
            ),
          );
          expect(v4Option.flagsCollection.isButton, isTrue);
          expect(v4Option.flagsCollection.isSelected, ui.Tristate.isTrue);

          final v5Option = tester.getSemantics(
            find.ancestor(
              of: find.byWidgetPredicate(
                (w) => w is DropdownMenuItem<String> && w.value == 'v5',
              ),
              matching: find.byType(AppTactilePressable),
            ),
          );
          expect(v5Option.flagsCollection.isButton, isTrue);
          expect(v5Option.flagsCollection.isSelected, ui.Tristate.isFalse);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'AppNavTile, interactive AppCard, AppSettingTile.switchTile, and AppWindowButton expose accessible roles and states',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var switched = false;
          await tester.pumpWidget(
            _wrapApp(
              StatefulBuilder(
                builder: (context, setState) => SizedBox(
                  width: 360,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppNavTile(
                        title: 'Prompts',
                        isSelected: true,
                        onTap: () {},
                      ),
                      AppCard(
                        isSelected: true,
                        onTap: () {},
                        child: const Text('Preset Card'),
                      ),
                      AppSettingTile.switchTile(
                        title: 'High Contrast',
                        subtitle: 'Increase focus contrast',
                        value: switched,
                        onChanged: (v) => setState(() => switched = v),
                      ),
                      AppWindowButton(
                        icon: Icons.close_rounded,
                        iconSize: 15,
                        tooltip: 'Close window',
                        isClose: true,
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final navSemantics = tester.getSemantics(
            find.descendant(
              of: find.byType(AppNavTile),
              matching: find.byType(AppTactilePressable),
            ),
          );
          expect(navSemantics.flagsCollection.isButton, isTrue);
          expect(navSemantics.flagsCollection.isSelected, ui.Tristate.isTrue);
          expect(navSemantics.label, contains('Prompts'));

          final cardSemantics = tester.getSemantics(
            find.descendant(
              of: find.byType(AppCard),
              matching: find.byType(AppTactilePressable),
            ),
          );
          expect(cardSemantics.flagsCollection.isButton, isTrue);
          expect(cardSemantics.flagsCollection.isSelected, ui.Tristate.isTrue);

          final switchTileSemantics = tester.getSemantics(
            find.byType(AppSettingTile),
          );
          expect(switchTileSemantics.label, contains('High Contrast'));
          expect(
            switchTileSemantics.flagsCollection.isToggled,
            ui.Tristate.isFalse,
          );

          await tester.tap(find.byType(AppSettingTile));
          await tester.pumpAndSettle();
          expect(switched, isTrue);
          expect(
            tester
                .getSemantics(find.byType(AppSettingTile))
                .flagsCollection
                .isToggled,
            ui.Tristate.isTrue,
          );

          final windowBtnSemantics = tester.getSemantics(
            find.byType(AppWindowButton),
          );
          expect(windowBtnSemantics.flagsCollection.isButton, isTrue);
          expect(windowBtnSemantics.label, 'Close window');
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'AppIconButton triggers debug assertion when tooltip and semanticsLabel are both missing',
      (tester) async {
        expect(
          () => AppIconButton(icon: Icons.more_horiz_rounded, onPressed: () {}),
          throwsAssertionError,
        );
        expect(
          () => AppIconButton(
            icon: Icons.more_horiz_rounded,
            tooltip: '',
            semanticsLabel: '',
            onPressed: () {},
          ),
          throwsAssertionError,
        );
      },
    );
  });

  group('AppToastCard live regions, announcements, and dismiss button', () {
    testWidgets(
      'AppToastCard exposes liveRegion, action button semantics, and localized dismiss button in en and zh',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          for (final (locale, expectedClose) in [
            (const Locale('en'), 'Close'),
            (const Locale('zh'), '关闭'),
          ]) {
            var dismissed = 0;
            var acted = 0;
            await tester.pumpWidget(
              _wrapApp(
                AppToastCard(
                  title: 'Saved',
                  message: 'Settings updated',
                  actionLabel: 'Undo',
                  onAction: () => acted++,
                  onDismiss: () => dismissed++,
                ),
                locale: locale,
              ),
            );
            await tester.pumpAndSettle();

            final toastSemantics = tester.getSemantics(
              find.byType(AppToastCard),
            );
            expect(toastSemantics.flagsCollection.isLiveRegion, isTrue);

            final actionSemantics = tester.getSemantics(find.text('Undo'));
            expect(actionSemantics.flagsCollection.isButton, isTrue);

            final dismissButton = find.byType(AppIconButton);
            final dismissSemantics = tester.getSemantics(dismissButton);
            expect(dismissSemantics.flagsCollection.isButton, isTrue);
            expect(dismissSemantics.label, expectedClose);

            await tester.tap(dismissButton);
            await tester.pump();
            expect(dismissed, 1);

            await tester.tap(find.text('Undo'));
            await tester.pump();
            expect(acted, 1);
          }

          // Fallback when AppLocalizations delegates are absent.
          await tester.pumpWidget(
            _wrapApp(
              AppToastCard(message: 'Standalone', onDismiss: () {}),
              includeLocalizations: false,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.getSemantics(find.byType(AppIconButton)).label,
            'Close',
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'showAppToast dispatches accessibility announcement without stealing focus',
      (tester) async {
        final announcements = <Map<dynamic, dynamic>>[];
        tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              (dynamic message) async {
                if (message is Map && message['type'] == 'announce') {
                  announcements.add(message);
                }
                return null;
              },
            );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger
              .setMockDecodedMessageHandler<dynamic>(
                SystemChannels.accessibility,
                null,
              );
        });

        final inputFocus = FocusNode();
        addTearDown(inputFocus.dispose);
        late BuildContext hostContext;

        await tester.pumpWidget(
          _wrapApp(
            Builder(
              builder: (context) {
                hostContext = context;
                return TextField(focusNode: inputFocus);
              },
            ),
          ),
        );

        inputFocus.requestFocus();
        await tester.pump();
        expect(inputFocus.hasFocus, isTrue);

        final dismiss = showAppToast(
          hostContext,
          title: 'Copied',
          message: 'Prompt copied to clipboard',
          duration: const Duration(seconds: 5),
        );
        await tester.pump();

        expect(inputFocus.hasFocus, isTrue);
        expect(announcements, isNotEmpty);
        final payload = announcements.last['data'] as Map<dynamic, dynamic>;
        expect(payload['message'], 'Copied: Prompt copied to clipboard');
        expect(payload['textDirection'], TextDirection.ltr.index);

        dismiss();
        await tester.pumpAndSettle();
      },
    );
  });

  group('Accessible splitters (AppResizeDivider & ResizableThreeSplitView)', () {
    testWidgets(
      'AppResizeDivider supports arrow keys, Shift+arrow, Enter/Home reset, slider semantics, and single-pointer step bar',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var totalDelta = 0.0;
          var resetCount = 0;
          var commitCount = 0;
          final dividerFocus = FocusNode();
          addTearDown(dividerFocus.dispose);

          await tester.pumpWidget(
            _wrapApp(
              SizedBox(
                width: 300,
                height: 200,
                child: AppResizeDivider(
                  axis: Axis.vertical,
                  focusNode: dividerFocus,
                  semanticLabel: 'Prompt height divider',
                  onDelta: (d) => totalDelta += d,
                  onReset: () => resetCount++,
                  onDragEnd: () => commitCount++,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final dividerSemantics = tester.getSemantics(
            find.byType(AppResizeDivider),
          );
          expect(dividerSemantics.flagsCollection.isSlider, isTrue);
          expect(dividerSemantics.label, 'Prompt height divider');

          dividerFocus.requestFocus();
          await tester.pumpAndSettle();

          // Arrow Down -> +24px
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
          expect(totalDelta, 24.0);
          expect(commitCount, 1);

          // Shift + Arrow Up -> -72px
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(totalDelta, -48.0);
          expect(commitCount, 2);

          // Home & Enter -> reset
          await tester.sendKeyEvent(LogicalKeyboardKey.home);
          await tester.pump();
          expect(resetCount, 1);

          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          expect(resetCount, 2);

          // Floating single-pointer step bar is visible while focused.
          final increaseBtn = find.byKey(const Key('resize_step_increase'));
          final decreaseBtn = find.byKey(const Key('resize_step_decrease'));
          final resetBtn = find.byKey(const Key('resize_step_reset'));
          expect(increaseBtn, findsOneWidget);
          expect(decreaseBtn, findsOneWidget);
          expect(resetBtn, findsOneWidget);

          expect(tester.getSize(increaseBtn).width, greaterThanOrEqualTo(24));
          expect(tester.getSize(increaseBtn).height, greaterThanOrEqualTo(24));

          await tester.tap(increaseBtn);
          await tester.pump();
          expect(totalDelta, -24.0);

          await tester.tap(resetBtn);
          await tester.pump();
          expect(resetCount, 3);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'ResizableThreeSplitView uses AppResizeDivider for keyboard stepping, reset, clamp limits, and collapsed exclusion',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        double? lastLeft;
        double? lastRight;

        await tester.pumpWidget(
          _wrapApp(
            ResizableThreeSplitView(
              initialLeftWidth: 320,
              initialRightWidth: 360,
              minLeftWidth: 300,
              maxLeftWidth: 420,
              minCenterWidth: 300,
              minRightWidth: 280,
              maxRightWidth: 500,
              leftChild: const SizedBox.expand(),
              centerChild: const SizedBox.expand(),
              rightChild: const SizedBox.expand(),
              onWidthsChanged: (l, r) {
                lastLeft = l;
                lastRight = r;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppResizeDivider), findsNWidgets(2));

        // Tab to left divider -> ArrowRight (+24) -> Shift+ArrowRight (+72) -> clamp at 420 -> Home resets to 320
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(lastLeft, 344.0);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(lastLeft, 420.0);

        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.pump();
        expect(lastLeft, 320.0);

        // Collapse left pane: left divider must be excluded from keyboard focus traversal.
        await tester.pumpWidget(
          _wrapApp(
            ResizableThreeSplitView(
              initialLeftWidth: 320,
              initialRightWidth: 360,
              leftCollapsed: true,
              leftChild: const SizedBox.expand(),
              centerChild: const SizedBox.expand(),
              rightChild: const SizedBox.expand(),
              onWidthsChanged: (l, r) {
                lastLeft = l;
                lastRight = r;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();

        // First Tab should skip collapsed left divider and focus right divider.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        // Moving right divider left increases right pane width by 24px.
        expect(lastRight, 384.0);
      },
    );
  });

  group('Minimum 24x24px target sizes', () {
    testWidgets(
      'AppIconButton(size: 20), AppSwitch, label-less AppCheckbox, and AppToastCard dismiss button meet 24x24px floor and respond near edges',
      (tester) async {
        var iconTaps = 0;
        var switchVal = false;
        var checkVal = false;
        var toastDismissed = 0;

        await tester.pumpWidget(
          _wrapApp(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  key: const Key('small_icon_btn'),
                  icon: Icons.close_rounded,
                  tooltip: 'Close',
                  size: 20,
                  iconSize: 14,
                  onPressed: () => iconTaps++,
                ),
                const SizedBox(height: 12),
                AppSwitch(
                  key: const Key('default_switch'),
                  value: switchVal,
                  onChanged: (v) => switchVal = v,
                ),
                const SizedBox(height: 12),
                AppCheckbox(
                  key: const Key('labelless_checkbox'),
                  value: checkVal,
                  onChanged: (v) => checkVal = v,
                ),
                const SizedBox(height: 12),
                AppToastCard(
                  message: 'Target size test',
                  onDismiss: () => toastDismissed++,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final iconFinder = find.byKey(const Key('small_icon_btn'));
        final switchFinder = find.byKey(const Key('default_switch'));
        final checkboxFinder = find.byKey(const Key('labelless_checkbox'));
        final toastDismissFinder = find.descendant(
          of: find.byType(AppToastCard),
          matching: find.byType(AppIconButton),
        );

        for (final finder in [
          iconFinder,
          switchFinder,
          checkboxFinder,
          toastDismissFinder,
        ]) {
          final size = tester.getSize(finder);
          expect(size.width, greaterThanOrEqualTo(24.0));
          expect(size.height, greaterThanOrEqualTo(24.0));
        }

        // Verify taps register near the target edges (1px inside top-left corner).
        await tester.tapAt(tester.getTopLeft(iconFinder) + const Offset(1, 1));
        await tester.pump();
        expect(iconTaps, 1);

        await tester.tapAt(
          tester.getTopLeft(switchFinder) + const Offset(1, 1),
        );
        await tester.pump();
        expect(switchVal, isTrue);

        await tester.tapAt(
          tester.getTopLeft(checkboxFinder) + const Offset(1, 1),
        );
        await tester.pump();
        expect(checkVal, isTrue);

        await tester.tapAt(
          tester.getTopLeft(toastDismissFinder) + const Offset(1, 1),
        );
        await tester.pump();
        expect(toastDismissed, 1);
      },
    );
  });
}
