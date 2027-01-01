import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_combo_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/resolution_pad_picker.dart';

@DevStory(
  id: 'studio.controls_library',
  category: DevStoryCategory.studio,
  title: 'ResolutionPadPicker & PromptComboCard',
  subtitle: 'studio/widgets/{resolution_pad_picker,prompt_combo_card}',
  icon: Icons.aspect_ratio_rounded,
  width: 448,
  estimatedHeight: 820,
  order: 40,
)
Widget buildStudioControlsLibraryStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _StudioControlsLibraryStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _StudioControlsLibraryStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _StudioControlsLibraryStory({required this.triggerAllEpoch});

  @override
  State<_StudioControlsLibraryStory> createState() =>
      _StudioControlsLibraryStoryState();
}

class _StudioControlsLibraryStoryState
    extends State<_StudioControlsLibraryStory> {
  int _width = 832;
  int _height = 1216;
  bool _ratioMpMode = false;
  bool _opusFreeLocked = false;

  static final List<ResolutionEntry> _favorites = <ResolutionEntry>[
    const ResolutionEntry(width: 832, height: 1216, label: 'Portrait'),
    const ResolutionEntry(width: 1216, height: 832, label: 'Landscape'),
    const ResolutionEntry(width: 1024, height: 1024, label: 'Square'),
  ];

  static final PromptComboEntry _demoStyleCombo = PromptComboEntry(
    id: 'demo_combo_style',
    title: 'Golden Hour Rim Light',
    category: PromptComboCategories.style,
    series: 'Lighting Studies',
    prefixPrompt: 'cinematic lighting, golden hour, volumetric rays',
    suffixPrompt: 'depth of field, atmospheric haze',
    negativePrompt: 'flat lighting, washed out',
    tags: const <String>['lighting', 'sunset', 'rim_light'],
    isFavorite: true,
    createdAt: DateTime(2026, 4, 15, 10, 0),
    updatedAt: DateTime(2026, 4, 15, 14, 0),
  );

  bool get _isOpusFree => NaiGenerationParams(
    prompt: '',
    width: _width,
    height: _height,
  ).isOpusFree;

  @override
  void didUpdateWidget(covariant _StudioControlsLibraryStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        final next = _width == 832 ? (1216, 832) : (832, 1216);
        _width = next.$1;
        _height = next.$2;
      });
    }
  }

  void _toast(String msg) {
    showAppToast(context, message: msg, tone: AppToastTone.info);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'ResolutionPadPicker'),
        ResolutionPadPicker(
          width: _width,
          height: _height,
          isOpusFree: _isOpusFree,
          isRatioMpMode: _ratioMpMode,
          onRatioMpModeChanged: (v) => setState(() => _ratioMpMode = v),
          opusFreeLocked: _opusFreeLocked,
          onOpusFreeLockedChanged: (v) => setState(() => _opusFreeLocked = v),
          favoriteResolutions: _favorites,
          recentResolutions: const <ResolutionEntry>[
            ResolutionEntry(width: 896, height: 1152),
          ],
          onChanged: (next) => setState(() {
            _width = next.width;
            _height = next.height;
          }),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'PromptComboCard'),
        PromptComboCard(
          combo: _demoStyleCombo,
          compact: true,
          onApply: (replace, asChar) =>
              _toast('Apply (replace=$replace, asChar=$asChar)'),
          onApplyStyle: (replace) => _toast('Apply style (replace=$replace)'),
          onEdit: () => _toast('Edit combo'),
          onDelete: () => _toast('Delete combo'),
        ),
      ],
    );
  }
}
