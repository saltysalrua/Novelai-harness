import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_inbox_card.dart';

@DevStory(
  id: 'studio.prompt_inbox_card',
  category: DevStoryCategory.studio,
  title: 'Prompt Inbox Card',
  subtitle: 'studio/widgets/prompt_inbox_card.dart',
  icon: Icons.inbox_outlined,
  width: 400,
  estimatedHeight: 460,
  order: 55,
)
Widget buildPromptInboxCardStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _PromptInboxCardStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _PromptInboxCardStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _PromptInboxCardStory({required this.triggerAllEpoch});

  @override
  State<_PromptInboxCardStory> createState() => _PromptInboxCardStoryState();
}

class _PromptInboxCardStoryState extends State<_PromptInboxCardStory> {
  bool _compact = false;

  static final PromptInboxItem _sampleItem = PromptInboxItem(
    id: 'story_inbox_1',
    prompt:
        '1girl, silver hair, rooftop garden, golden hour lighting, windblown scarf, painterly anime style',
    negativePrompt: 'lowres, bad anatomy, watermark, blurry background',
    characterPrompts: const <PromptInboxCharacter>[
      PromptInboxCharacter(
        prompt: 'girl, warm smile, looking at viewer, pleated skirt',
        negativePrompt: 'closed eyes',
      ),
    ],
    note: 'Captured from afternoon lighting exploration batch',
    createdAt: DateTime(2026, 4, 15, 17, 45),
    updatedAt: DateTime(2026, 4, 15, 17, 45),
  );

  @override
  void didUpdateWidget(covariant _PromptInboxCardStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() => _compact = !_compact);
    }
  }

  void _notify(String message) {
    showAppToast(context, message: message, tone: AppToastTone.info);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: AppSpacing.xsSm,
          children: [
            AppToolChip(
              icon: Icons.view_compact_alt_outlined,
              label: _compact ? 'Compact Mode' : 'Standard Mode',
              isSelected: _compact,
              onTap: () => setState(() => _compact = !_compact),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        PromptInboxCard(
          item: _sampleItem,
          loadImage: false,
          compact: _compact,
          onInspect: () => _notify('Inspect inbox item'),
          onOrganizeWithAgent: () => _notify('Organize with AI Agent'),
          onManualConvert: () => _notify('Convert to library entry'),
          onDelete: () => _notify('Delete inbox item'),
        ),
      ],
    );
  }
}
