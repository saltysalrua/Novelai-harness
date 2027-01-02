import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_drawing_step.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

@DevStory(
  id: 'shared.onboarding_drawing',
  category: DevStoryCategory.shared,
  title: 'Onboarding · Drawing Engine Step',
  subtitle: 'onboarding/widgets/onboarding_drawing_step.dart',
  icon: Icons.brush_outlined,
  width: 560,
  estimatedHeight: 540,
  order: 28,
)
Widget buildOnboardingDrawingStepStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _OnboardingDrawingStepStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _OnboardingDrawingStepStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _OnboardingDrawingStepStory({required this.triggerAllEpoch});

  @override
  State<_OnboardingDrawingStepStory> createState() =>
      _OnboardingDrawingStepStoryState();
}

class _OnboardingDrawingStepStoryState
    extends State<_OnboardingDrawingStepStory> {
  final TextEditingController _novelAiKeyController = TextEditingController(
    text: 'pst-demo-preview-key',
  );
  final TextEditingController _comfyUrlController = TextEditingController(
    text: 'http://127.0.0.1:8188',
  );

  bool _comfyUiEnabled = false;
  bool _opusFreeMode = true;
  String? _statusMessage;
  OnboardingNoticeTone _statusTone = OnboardingNoticeTone.info;

  @override
  void didUpdateWidget(covariant _OnboardingDrawingStepStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() => _comfyUiEnabled = !_comfyUiEnabled);
    }
  }

  @override
  void dispose() {
    _novelAiKeyController.dispose();
    _comfyUrlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingDrawingStep(
      comfyUiEnabled: _comfyUiEnabled,
      hasExistingConfig: true,
      novelAiKeyController: _novelAiKeyController,
      opusFreeMode: _opusFreeMode,
      comfyUiBaseUrlController: _comfyUrlController,
      isVerifying: false,
      statusMessage: _statusMessage,
      statusTone: _statusTone,
      onEngineChanged: (value) => setState(() => _comfyUiEnabled = value),
      onOpusFreeModeChanged: (value) => setState(() => _opusFreeMode = value),
      onVerify: () => setState(() {
        _statusTone = OnboardingNoticeTone.success;
        _statusMessage = _comfyUiEnabled
            ? 'ComfyUI Bridge reachable (demo)'
            : 'NovelAI credentials verified (demo)';
      }),
    );
  }
}
