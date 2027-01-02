import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_story_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/settings/widgets/skill_card.dart';

@DevStory(
  id: 'settings.skill_card',
  category: DevStoryCategory.settings,
  title: 'Settings · Skill Card',
  subtitle: 'settings/widgets/skill_card.dart',
  icon: Icons.extension_outlined,
  width: 600,
  estimatedHeight: 420,
  order: 25,
)
Widget buildSkillCardStory(BuildContext context, DevStoryContext storyContext) {
  return _SkillCardStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _SkillCardStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _SkillCardStory({required this.triggerAllEpoch});

  @override
  State<_SkillCardStory> createState() => _SkillCardStoryState();
}

class _SkillCardStoryState extends State<_SkillCardStory> {
  static const Skill _builtinSkill = Skill(
    id: 'lighting_director',
    name: 'Lighting Director',
    description:
        'Guides atmospheric lighting, rim highlights, and cinematic contrast tags.',
    category: 'Visual',
    systemPrompt: 'Focus on natural lighting balance and volumetric depth.',
    isBuiltin: true,
    resourcePaths: <String>['presets/golden_hour.md', 'presets/studio.md'],
  );

  static const Skill _customSkill = Skill(
    id: 'custom_character_bible',
    name: 'Character Sheet Helper',
    description:
        'Keeps multi-turn character hair, eyes, and outfit tags consistent.',
    category: 'Workflow',
    systemPrompt: 'Preserve core character descriptors across iterations.',
    isBuiltin: false,
  );

  bool _builtinEnabled = true;
  bool _builtinPinned = true;
  bool _customEnabled = false;

  @override
  void didUpdateWidget(covariant _SkillCardStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _builtinPinned = !_builtinPinned;
        _customEnabled = !_customEnabled;
      });
    }
  }

  void _toast(String message) {
    showAppToast(context, message: message, tone: AppToastTone.info);
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        SkillCard(
          skill: _builtinSkill,
          isEnabled: _builtinEnabled,
          isPinned: _builtinPinned,
          isOverridden: true,
          onToggle: (value) => setState(() => _builtinEnabled = value),
          onTogglePin: (value) => setState(() => _builtinPinned = value),
          onEdit: (skill) => _toast('Edit skill: ${skill.name}'),
          onExport: (skill) => _toast('Export skill: ${skill.id}'),
          onResetDefault: () => _toast('Reset builtin skill to default'),
        ),
        SkillCard(
          skill: _customSkill,
          isEnabled: _customEnabled,
          onToggle: (value) => setState(() => _customEnabled = value),
          onEdit: (skill) => _toast('Edit skill: ${skill.name}'),
          onExport: (skill) => _toast('Export skill: ${skill.id}'),
          onDelete: () => _toast('Delete custom skill'),
        ),
      ],
    );
  }
}
