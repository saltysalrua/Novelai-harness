import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_story_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/settings/widgets/tool_card.dart';

@DevStory(
  id: 'settings.tool_card',
  category: DevStoryCategory.settings,
  title: 'Settings · Tool Card',
  subtitle: 'settings/widgets/tool_card.dart',
  icon: Icons.build_outlined,
  width: 600,
  estimatedHeight: 400,
  order: 28,
)
Widget buildToolCardStory(BuildContext context, DevStoryContext storyContext) {
  return _ToolCardStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _DemoBuiltinTool extends AgentTool {
  const _DemoBuiltinTool()
    : super(
        name: 'generate_image',
        label: 'Generate Image',
        description:
            'Generates a NovelAI or ComfyUI image using the active canvas parameters.',
        parameters: const <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        isBuiltin: true,
      );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    return ToolResult(toolCallId: toolCallId, content: 'ok');
  }
}

class _ToolCardStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _ToolCardStory({required this.triggerAllEpoch});

  @override
  State<_ToolCardStory> createState() => _ToolCardStoryState();
}

class _ToolCardStoryState extends State<_ToolCardStory> {
  static const AgentTool _builtinTool = _DemoBuiltinTool();
  static final CustomAgentTool _customTool = CustomAgentTool(
    name: 'format_palette_tags',
    label: 'Palette Tag Formatter',
    description:
        'Expands a mood keyword into curated color harmony and lighting tags.',
    parameters: const <String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'mood': <String, dynamic>{'type': 'string'},
      },
    },
    outputTemplate: 'palette: {{mood}}, balanced contrast',
  );

  bool _builtinEnabled = true;
  bool _customEnabled = false;

  @override
  void didUpdateWidget(covariant _ToolCardStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _builtinEnabled = !_builtinEnabled;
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
        ToolCard(
          tool: _builtinTool,
          isEnabled: _builtinEnabled,
          onToggle: (value) => setState(() => _builtinEnabled = value),
          onInspectSchema: (tool) => _toast('Inspect schema: ${tool.name}'),
        ),
        ToolCard(
          tool: _customTool,
          isEnabled: _customEnabled,
          onToggle: (value) => setState(() => _customEnabled = value),
          onInspectSchema: (tool) => _toast('Inspect schema: ${tool.name}'),
          onEditCustomTool: (tool) => _toast('Edit custom tool: ${tool.label}'),
          onDelete: () => _toast('Delete custom tool'),
        ),
      ],
    );
  }
}
