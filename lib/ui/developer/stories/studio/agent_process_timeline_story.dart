import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_story_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_process_timeline.dart';

@DevStory(
  id: 'studio.agent_process_timeline',
  category: DevStoryCategory.studio,
  title: 'Agent Process Timeline',
  subtitle: 'studio/widgets/chat/agent_process_timeline.dart',
  icon: Icons.timeline_rounded,
  width: 440,
  estimatedHeight: 540,
  order: 15,
)
Widget buildAgentProcessTimelineStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _AgentProcessTimelineStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _AgentProcessTimelineStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _AgentProcessTimelineStory({required this.triggerAllEpoch});

  @override
  State<_AgentProcessTimelineStory> createState() =>
      _AgentProcessTimelineStoryState();
}

class _AgentProcessTimelineStoryState
    extends State<_AgentProcessTimelineStory> {
  bool _isActiveTurn = false;
  bool _hasBody = true;
  bool _includeError = false;

  @override
  void didUpdateWidget(covariant _AgentProcessTimelineStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _isActiveTurn = !_isActiveTurn;
        _includeError = !_includeError;
      });
    }
  }

  List<AgentProcessStep> _buildSteps() {
    final now = DateTime(2026, 4, 15, 16, 20);
    return <AgentProcessStep>[
      const AgentThoughtStep(
        sourceMessageId: 'story_msg_1',
        text:
            'Checking Danbooru lighting tags and camera framing before assembling the final prompt.',
      ),
      AgentToolStep(
        sourceMessageId: 'story_msg_1',
        callIndex: 0,
        call: const ToolCall(
          id: 'call_danbooru_1',
          name: 'search_danbooru_tags',
          arguments: <String, dynamic>{'query': 'golden_hour', 'limit': 5},
        ),
        result: AgentMessage(
          id: 'tool_res_1',
          role: AgentRole.tool,
          toolCallId: 'call_danbooru_1',
          toolName: 'search_danbooru_tags',
          content: '{"matches":["golden_hour","backlighting","lens_flare"]}',
          createdAt: now,
        ),
      ),
      AgentToolStep(
        sourceMessageId: 'story_msg_2',
        callIndex: 1,
        call: const ToolCall(
          id: 'call_generate_1',
          name: 'generate_image',
          arguments: <String, dynamic>{
            'width': 832,
            'height': 1216,
            'steps': 28,
          },
        ),
        result: _isActiveTurn
            ? null
            : AgentMessage(
                id: 'tool_res_2',
                role: AgentRole.tool,
                toolCallId: 'call_generate_1',
                toolName: 'generate_image',
                isError: _includeError,
                content: _includeError
                    ? 'Error: Rate limit reached while contacting image backend.'
                    : 'Generated 832x1216 preview image (seed 48192011).',
                createdAt: now,
              ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          children: [
            AppToolChip(
              icon: Icons.play_circle_outline_rounded,
              label: _isActiveTurn ? 'Active Turn' : 'Completed Turn',
              isSelected: _isActiveTurn,
              onTap: () => setState(() => _isActiveTurn = !_isActiveTurn),
            ),
            AppToolChip(
              icon: Icons.subject_rounded,
              label: _hasBody ? 'With Body' : 'Tools Only',
              isSelected: _hasBody,
              onTap: () => setState(() => _hasBody = !_hasBody),
            ),
            AppToolChip(
              icon: Icons.error_outline_rounded,
              label: _includeError ? 'Tool Error' : 'All OK',
              isSelected: _includeError,
              onTap: () => setState(() => _includeError = !_includeError),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AgentProcessTimeline(
          anchorMessageId: 'story_anchor_${_isActiveTurn ? 'live' : 'done'}',
          steps: _buildSteps(),
          hasBody: _hasBody,
          isActiveTurn: _isActiveTurn,
          forceExpanded: true,
          liveThoughts: _isActiveTurn
              ? 'Refining character expression weights for the second pass...'
              : '',
        ),
      ],
    );
  }
}
