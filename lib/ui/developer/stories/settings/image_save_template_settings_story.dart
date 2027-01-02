import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/image_save_path_models.dart';
import 'package:novelai_harness/data/models/nai_generation_params.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/settings/widgets/image_save_template_settings.dart';

@DevStory(
  id: 'settings.image_save_template',
  category: DevStoryCategory.settings,
  title: 'Settings · Image Save Template',
  subtitle: 'settings/widgets/image_save_template_settings.dart',
  icon: Icons.folder_copy_outlined,
  width: 560,
  estimatedHeight: 420,
  order: 32,
)
Widget buildImageSaveTemplateSettingsStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _ImageSaveTemplateSettingsStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _ImageSaveTemplateSettingsStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _ImageSaveTemplateSettingsStory({required this.triggerAllEpoch});

  @override
  State<_ImageSaveTemplateSettingsStory> createState() =>
      _ImageSaveTemplateSettingsStoryState();
}

class _ImageSaveTemplateSettingsStoryState
    extends State<_ImageSaveTemplateSettingsStory> {
  static const List<String> _demoTemplates = <String>[
    '{date:yyyy-MM-dd}/{prefix}_{time}_{seed}',
    '{date:yyyy-MM}/{model}/{seed}_{time}',
    '{invalid_macro}/{seed}',
  ];

  static final ImageSaveContext _previewContext = ImageSaveContext(
    params: const NaiGenerationParams(
      prompt: '1girl, golden hour, rooftop garden',
      width: 832,
      height: 1216,
      steps: 28,
      scale: 5.5,
    ),
    createdAt: DateTime(2026, 4, 15, 18, 30, 12),
    seed: 48192011,
  );

  late final TextEditingController _controller;
  int _templateIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _demoTemplates.first)
      ..addListener(_handleChanged);
  }

  @override
  void didUpdateWidget(covariant _ImageSaveTemplateSettingsStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _templateIndex = (_templateIndex + 1) % _demoTemplates.length;
      _controller.text = _demoTemplates[_templateIndex];
    }
  }

  void _handleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_handleChanged)
      ..dispose();
    super.dispose();
  }

  void _insertMacro(String macro) {
    final selection = _controller.selection;
    final text = _controller.text;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final nextText = text.replaceRange(start, end, macro);
    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + macro.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final template = _controller.text;
    final error = ImageSavePathService.validate(template);
    final preview = ImageSavePathService.resolve(template, _previewContext);
    return ImageSaveTemplateSettings(
      controller: _controller,
      preview: preview,
      error: error,
      onInsertMacro: _insertMacro,
    );
  }
}
