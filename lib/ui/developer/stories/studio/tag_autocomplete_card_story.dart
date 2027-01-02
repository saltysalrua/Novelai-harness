import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_autocomplete_card.dart';

@DevStory(
  id: 'studio.tag_autocomplete_card',
  category: DevStoryCategory.studio,
  title: 'Tag Autocomplete Card',
  subtitle: 'studio/widgets/tag_autocomplete_card.dart',
  icon: Icons.auto_awesome_outlined,
  width: 400,
  estimatedHeight: 420,
  order: 58,
)
Widget buildTagAutocompleteCardStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _TagAutocompleteCardStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _TagAutocompleteCardStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _TagAutocompleteCardStory({required this.triggerAllEpoch});

  @override
  State<_TagAutocompleteCardStory> createState() =>
      _TagAutocompleteCardStoryState();
}

class _TagAutocompleteCardStoryState extends State<_TagAutocompleteCardStory> {
  static const List<TagSuggestion> _suggestions = <TagSuggestion>[
    TagSuggestion(
      tag: 'golden_hour',
      category: DanbooruTagCategory.general,
      postCount: 184200,
      translation: '黄金时刻 / 日落暖光',
      score: 0.98,
    ),
    TagSuggestion(
      tag: 'backlighting',
      category: DanbooruTagCategory.general,
      postCount: 642500,
      translation: '逆光轮廓光',
      score: 0.92,
    ),
    TagSuggestion(
      tag: 'hoshino_ai',
      category: DanbooruTagCategory.character,
      postCount: 54300,
      translation: '星野爱',
      score: 0.86,
    ),
    TagSuggestion(
      tag: 'wlop',
      category: DanbooruTagCategory.artist,
      postCount: 28900,
      translation: '画师风格',
      score: 0.81,
    ),
    TagSuggestion(
      tag: 'highres',
      category: DanbooruTagCategory.meta,
      postCount: 4200000,
      translation: '高分辨率',
      score: 0.77,
    ),
  ];

  int _selectedIndex = 0;
  bool _showTranslation = true;
  bool _isKeyboardNavigated = false;

  @override
  void didUpdateWidget(covariant _TagAutocompleteCardStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _isKeyboardNavigated = true;
        _selectedIndex = (_selectedIndex + 1) % _suggestions.length;
      });
    }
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
              icon: Icons.translate_rounded,
              label: _showTranslation ? 'Translations On' : 'Translations Off',
              isSelected: _showTranslation,
              onTap: () => setState(() => _showTranslation = !_showTranslation),
            ),
            AppToolChip(
              icon: Icons.keyboard_arrow_down_rounded,
              label: 'Next Item',
              isSelected: false,
              onTap: () => setState(() {
                _isKeyboardNavigated = true;
                _selectedIndex = (_selectedIndex + 1) % _suggestions.length;
              }),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TagAutocompleteCard(
          suggestions: _suggestions,
          selectedIndex: _selectedIndex,
          query: 'gold',
          showTranslation: _showTranslation,
          isKeyboardNavigated: _isKeyboardNavigated,
          maxHeight: 280,
          onHover: (index) => setState(() {
            _isKeyboardNavigated = false;
            _selectedIndex = index;
          }),
          onSelect: (suggestion) {
            showAppToast(
              context,
              message: 'Selected: ${suggestion.tag}',
              tone: AppToastTone.success,
            );
          },
        ),
      ],
    );
  }
}
