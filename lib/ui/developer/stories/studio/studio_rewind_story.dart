import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_docks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rewind/rewind_timeline_row.dart';

@DevStory(
  id: 'studio.rewind_graph',
  category: DevStoryCategory.studio,
  title: 'Rewind Git Graph & ActionBar',
  subtitle: 'studio/widgets/rewind/*',
  icon: Icons.account_tree_outlined,
  width: 448,
  estimatedHeight: 540,
  order: 30,
)
Widget buildStudioRewindStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _StudioRewindStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _StudioRewindStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _StudioRewindStory({required this.triggerAllEpoch});

  @override
  State<_StudioRewindStory> createState() => _StudioRewindStoryState();
}

class _StudioRewindStoryState extends State<_StudioRewindStory> {
  static final List<SessionGraphRow> _demoRows = <SessionGraphRow>[
    SessionGraphRow(
      rowIndex: 0,
      lane: 0,
      hasBottomEdge: true,
      bottomEdgeActive: true,
      node: SessionTurnNode(
        id: 'turn_1',
        userEntryId: 'e1_u',
        tailEntryId: 'e1_a',
        turnNumber: 1,
        userPreview:
            'Draft a twilight rooftop illustration with warm rim light',
        assistantPreview:
            'Generated base composition (832×1216) with warm sunset sky.',
        toolCount: 2,
        imageCount: 1,
        timestamp: DateTime(2026, 4, 15, 14, 10),
        isOnActivePath: true,
        hasResponse: true,
      ),
    ),
    SessionGraphRow(
      rowIndex: 1,
      lane: 1,
      parentLane: 0,
      parentEdgeActive: false,
      passThroughLanes: const <SessionGraphLanePass>[
        SessionGraphLanePass(lane: 0, isActive: true),
      ],
      node: SessionTurnNode(
        id: 'turn_2_alt',
        parentNodeId: 'turn_1',
        userEntryId: 'e2b_u',
        tailEntryId: 'e2b_a',
        turnNumber: 2,
        userPreview: 'Alternative branch: switch weather to rainy neon night',
        assistantPreview:
            'Switched palette to cool cyan reflections and wet asphalt.',
        toolCount: 1,
        imageCount: 1,
        timestamp: DateTime(2026, 4, 15, 14, 18),
        isOnActivePath: false,
        hasResponse: true,
      ),
    ),
    SessionGraphRow(
      rowIndex: 2,
      lane: 0,
      parentLane: 0,
      parentEdgeActive: true,
      node: SessionTurnNode(
        id: 'turn_2_head',
        parentNodeId: 'turn_1',
        userEntryId: 'e2a_u',
        tailEntryId: 'e2a_a',
        turnNumber: 2,
        userPreview: 'Refine hair highlights and deepen dusk contrast',
        assistantPreview:
            'Applied focus inpaint on portrait highlights (Opus free).',
        toolCount: 3,
        imageCount: 2,
        timestamp: DateTime(2026, 4, 15, 14, 24),
        isOnActivePath: true,
        isHead: true,
        hasResponse: true,
      ),
    ),
  ];

  int _selectedIndex = 1;

  @override
  void didUpdateWidget(covariant _StudioRewindStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() => _selectedIndex = (_selectedIndex + 1) % _demoRows.length);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedNode = _demoRows[_selectedIndex].node;
    final plan = RewindNodeActionPlan(
      node: selectedNode,
      paramsSnapshotTimeLabel: _selectedIndex == 0 ? '14:10' : null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'RewindGraphRowTile (Multi-Lane Git Graph)',
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: context.surfaceBorder,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _demoRows.length; i++)
                  RewindGraphRowTile(
                    row: _demoRows[i],
                    laneCount: 2,
                    isSelected: _selectedIndex == i,
                    compact: true,
                    formattedTime: '14:${10 + i * 7}',
                    onTap: () => setState(() => _selectedIndex = i),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'RewindDesktopActionBar'),
        RewindDesktopActionBar(
          plan: plan,
          busy: false,
          onCancel: () =>
              showAppToast(context, message: 'Cancel', tone: AppToastTone.info),
          onCheckoutHere: () => showAppToast(
            context,
            message: 'Checkout ${selectedNode.id}',
            tone: AppToastTone.success,
          ),
          onEditPrompt: () => showAppToast(
            context,
            message: 'Edit prompt ${selectedNode.id}',
            tone: AppToastTone.info,
          ),
        ),
      ],
    );
  }
}
