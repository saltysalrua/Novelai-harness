import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_overlay.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_steps.dart';

@DevStory(
  id: 'studio.tour_coach_card',
  category: DevStoryCategory.studio,
  title: 'Studio Tour Coach Card',
  subtitle: 'studio/widgets/tour/studio_tour_overlay.dart',
  icon: Icons.explore_outlined,
  width: 400,
  estimatedHeight: 360,
  order: 55,
)
Widget buildStudioTourCoachCardStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _StudioTourCoachCardStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _StudioTourCoachCardStory extends StatefulWidget {
  const _StudioTourCoachCardStory({required this.triggerAllEpoch});

  final int triggerAllEpoch;

  @override
  State<_StudioTourCoachCardStory> createState() =>
      _StudioTourCoachCardStoryState();
}

class _StudioTourCoachCardStoryState extends State<_StudioTourCoachCardStory> {
  StudioTourStep _step = StudioTourStep.account;
  bool _previewOpened = false;

  @override
  void didUpdateWidget(covariant _StudioTourCoachCardStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _advance(1);
    }
  }

  void _advance(int delta) {
    final total = StudioTourStep.values.length;
    final nextIdx = (_step.index + delta) % total;
    setState(() {
      _step = StudioTourStep.values[nextIdx < 0 ? nextIdx + total : nextIdx];
      _previewOpened = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return StudioTourCoachCard(
      step: _step,
      previewOpened: _previewOpened,
      onPreviewOpenedChanged: (v) => setState(() => _previewOpened = v),
      onPrevious: () => _advance(-1),
      onNext: () => _advance(1),
      onSkip: () => setState(() {
        _step = StudioTourStep.account;
        _previewOpened = false;
      }),
    );
  }
}
