import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/features/settings/views/settings_dialog_morph_body.dart';
import 'package:novelai_harness/ui/features/studio/views/studio_wide_secondary_transition.dart';

void main() {
  Widget wrapApp(Widget child, {bool disableAnimations = false}) {
    return MediaQuery(
      data: MediaQueryData(
        size: const Size(1280, 800),
        disableAnimations: disableAnimations,
      ),
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: child),
      ),
    );
  }

  group('SettingsDialogMorphBody', () {
    testWidgets(
      'removes Opacity wrappers on backdrop/card and matches open/close curves',
      (tester) async {
        final controller = AnimationController(
          vsync: const TestVSync(),
          duration: const Duration(milliseconds: 300),
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          wrapApp(
            SettingsDialogMorphBody(
              routeAnimation: controller,
              transitionAnimation: controller,
              reduceMotion: false,
              isNarrow: false,
              showCustomTitleBar: false,
              desktopSidebarWidth: 212.0,
              startLeftInset: 68.0,
              narrowBody: null,
              wideSidebar: const SizedBox(
                key: ValueKey('wide_sidebar'),
                width: 212,
                height: 400,
              ),
              wideCardContent: const SizedBox(
                key: ValueKey('wide_card_content'),
                width: 600,
                height: 400,
              ),
            ),
          ),
        );

        // Open state at t = 0.5
        controller.forward();
        controller.value = 0.5;
        await tester.pump();

        expect(
          find.descendant(
            of: find.byType(SettingsDialogMorphBody),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );

        final sidebarFade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('wide_sidebar')),
                matching: find.byType(FadeTransition),
              )
              .first,
        );
        final contentFade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('wide_card_content')),
                matching: find.byType(FadeTransition),
              )
              .first,
        );

        final expectedOpenSidebar = const Interval(
          0.14,
          0.78,
          curve: AppMotionCurves.out,
        ).transform(0.5);
        final expectedOpenCard = const Interval(
          0.0,
          0.24,
          curve: AppMotionCurves.out,
        ).transform(0.5);
        final expectedOpenContent =
            expectedOpenCard *
            const Interval(
              0.26,
              0.88,
              curve: AppMotionCurves.out,
            ).transform(0.5);
        expect(sidebarFade.opacity.value, closeTo(expectedOpenSidebar, 1e-6));
        expect(contentFade.opacity.value, closeTo(expectedOpenContent, 1e-6));

        // Close state (reverse) at t = 0.5
        controller.reverse();
        controller.value = 0.5;
        await tester.pump();

        final expectedCloseSidebar = const Interval(
          0.28,
          0.85,
          curve: AppMotionCurves.out,
        ).transform(0.5);
        final expectedCloseCard = const Interval(
          0.0,
          0.36,
          curve: AppMotionCurves.inEase,
        ).transform(0.5);
        final expectedCloseContent =
            expectedCloseCard *
            const Interval(
              0.52,
              0.96,
              curve: AppMotionCurves.out,
            ).transform(0.5);
        expect(sidebarFade.opacity.value, closeTo(expectedCloseSidebar, 1e-6));
        expect(contentFade.opacity.value, closeTo(expectedCloseContent, 1e-6));
      },
    );

    testWidgets('uses kAlwaysCompleteAnimation when reduceMotion is true', (
      tester,
    ) async {
      final controller = AnimationController(
        vsync: const TestVSync(),
        duration: const Duration(milliseconds: 300),
        value: 0.25,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapApp(
          SettingsDialogMorphBody(
            routeAnimation: controller,
            transitionAnimation: controller,
            reduceMotion: true,
            isNarrow: false,
            showCustomTitleBar: false,
            desktopSidebarWidth: 212.0,
            startLeftInset: 68.0,
            narrowBody: null,
            wideSidebar: const SizedBox(key: ValueKey('wide_sidebar')),
            wideCardContent: const SizedBox(key: ValueKey('wide_card_content')),
          ),
        ),
      );

      final sidebarFade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('wide_sidebar')),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      final contentFade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('wide_card_content')),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(identical(sidebarFade.opacity, kAlwaysCompleteAnimation), isTrue);
      expect(identical(contentFade.opacity, kAlwaysCompleteAnimation), isTrue);
    });
  });

  group('StudioWideSecondaryTransition', () {
    testWidgets(
      'isolates workspace with RepaintBoundary and uses FadeTransition without Opacity',
      (tester) async {
        await tester.pumpWidget(
          wrapApp(
            const StudioWideSecondaryTransition(
              sidebar: SizedBox(
                key: ValueKey('studio_sidebar'),
                width: 60,
                height: 400,
              ),
              workspace: SizedBox(
                key: ValueKey('studio_workspace'),
                width: 800,
                height: 400,
              ),
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(StudioWideSecondaryTransition),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );

        final workspaceBoundary = find.ancestor(
          of: find.byKey(const ValueKey('studio_workspace')),
          matching: find.byType(RepaintBoundary),
        );
        expect(
          find.descendant(
            of: find.byType(StudioWideSecondaryTransition),
            matching: workspaceBoundary,
          ),
          findsOneWidget,
        );

        final sidebarFade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('studio_sidebar')),
                matching: find.byType(FadeTransition),
              )
              .first,
        );
        final workspaceFade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('studio_workspace')),
                matching: find.byType(FadeTransition),
              )
              .first,
        );
        expect(sidebarFade.opacity.value, closeTo(1.0, 1e-6));
        expect(workspaceFade.opacity.value, closeTo(1.0, 1e-6));
      },
    );

    testWidgets('respects reduceMotion by keeping complete opacity', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapApp(
          const StudioWideSecondaryTransition(
            sidebar: SizedBox(key: ValueKey('studio_sidebar'), width: 60),
            workspace: SizedBox(key: ValueKey('studio_workspace'), width: 800),
          ),
          disableAnimations: true,
        ),
      );

      final sidebarFade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('studio_sidebar')),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      final workspaceFade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('studio_workspace')),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(identical(sidebarFade.opacity, kAlwaysCompleteAnimation), isTrue);
      expect(
        identical(workspaceFade.opacity, kAlwaysCompleteAnimation),
        isTrue,
      );
    });
  });
}
