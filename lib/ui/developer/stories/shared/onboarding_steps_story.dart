import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_preferences.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_welcome_step.dart';

@DevStory(
  id: 'shared.onboarding_steps',
  category: DevStoryCategory.shared,
  title: 'Onboarding Progress & Welcome',
  subtitle: 'onboarding/widgets/*',
  icon: Icons.waving_hand_outlined,
  width: 460,
  estimatedHeight: 560,
  order: 25,
)
Widget buildOnboardingStepsStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _OnboardingStepsStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _OnboardingStepsStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _OnboardingStepsStory({required this.triggerAllEpoch});

  @override
  State<_OnboardingStepsStory> createState() => _OnboardingStepsStoryState();
}

class _OnboardingStepsStoryState extends State<_OnboardingStepsStory> {
  OnboardingStep _step = OnboardingStep.welcome;
  AppLocalePreference _locale = AppLocalePreference.system;
  AppThemeModePreference _themeMode = AppThemeModePreference.system;
  AppAccentMode _accentMode = AppAccentMode.system;
  String? _seedColor;

  @override
  void didUpdateWidget(covariant _OnboardingStepsStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _step = OnboardingStep
            .values[(_step.index + 1) % OnboardingStep.values.length];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final completed = <OnboardingStep>{
      for (var i = 0; i < _step.index; i++) OnboardingStep.values[i],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'OnboardingTopProgressBar'),
        OnboardingTopProgressBar(
          currentStep: _step,
          completedSteps: completed,
          onStepSelected: (next) => setState(() => _step = next),
          onSkipAll: () => setState(() => _step = OnboardingStep.welcome),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'OnboardingStatusNotice'),
        const OnboardingStatusNotice(
          message: 'Opus · 10000 Anlas',
          tone: OnboardingNoticeTone.success,
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'OnboardingWelcomeStep'),
        OnboardingWelcomeStep(
          localePreference: _locale,
          themeMode: _themeMode,
          accentMode: _accentMode,
          accentSeedColor: _seedColor,
          onLocaleChanged: (v) => setState(() => _locale = v),
          onThemeModeChanged: (v) => setState(() => _themeMode = v),
          onAccentModeChanged: (v) => setState(() => _accentMode = v),
          onAccentSeedColorChanged: (hex) => setState(() => _seedColor = hex),
        ),
      ],
    );
  }
}
