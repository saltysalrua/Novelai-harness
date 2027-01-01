import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/data/models/tag_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_continuation_branch_banner.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_model_error_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/message_branch_switcher.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tag_suggestion_tile.dart';

@DevStory(
  id: 'studio.chat_surfaces',
  category: DevStoryCategory.studio,
  title: 'Chat Branch, Error & Actions',
  subtitle: 'studio/widgets/chat/*',
  icon: Icons.chat_bubble_outline_rounded,
  estimatedHeight: 680,
  order: 10,
)
Widget buildStudioChatStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _StudioChatStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _StudioChatStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _StudioChatStory({required this.triggerAllEpoch});

  @override
  State<_StudioChatStory> createState() => _StudioChatStoryState();
}

class _StudioChatStoryState extends State<_StudioChatStory> {
  static const List<String> _siblingIds = <String>[
    'msg_v1',
    'msg_v2',
    'msg_v3',
  ];
  static const List<String> _siblingPreviews = <String>[
    'Warm sunset rooftop lighting with rim highlights',
    'Rainy neon street with shallow depth of field',
    'Soft pastel morning studio portrait',
  ];

  int _branchIndex = 0;
  bool _showErrorCard = true;

  static final List<SessionBranchOption> _continuationBranches =
      <SessionBranchOption>[
        SessionBranchOption(
          entryId: 'branch_a',
          leafEntryId: 'leaf_a',
          turnCount: 3,
          messageCount: 6,
          role: 'user',
          preview: 'Shift lighting to dusk magenta & add lens flare',
          latestPreview: 'Updated prompt with atmospheric lighting tags',
          timestamp: DateTime(2026, 4, 15, 14, 30),
        ),
        SessionBranchOption(
          entryId: 'branch_b',
          leafEntryId: 'leaf_b',
          turnCount: 2,
          messageCount: 4,
          role: 'user',
          preview: 'Keep monochrome sketch aesthetic with ink crosshatching',
          latestPreview: 'Generated ink lineart variation',
          timestamp: DateTime(2026, 4, 15, 14, 12),
        ),
      ];

  @override
  void didUpdateWidget(covariant _StudioChatStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _branchIndex = (_branchIndex + 1) % _siblingIds.length;
        _showErrorCard = true;
      });
    }
  }

  void _toast(String msg) {
    showAppToast(context, message: msg, tone: AppToastTone.info);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final branchInfo = SessionBranchInfo(
      entryId: _siblingIds[_branchIndex],
      siblingEntryIds: _siblingIds,
      siblingPreviews: _siblingPreviews,
      index: _branchIndex,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'MessageBranchSwitcher & MessageActionBar',
        ),
        HoverableMessageActionScope(
          builder: (context, hoveredListenable) => AppSoftContainer(
            padding: const EdgeInsets.all(AppSpacing.smMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _siblingPreviews[_branchIndex],
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.textPrimary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    MessageBranchSwitcher(
                      branch: branchInfo,
                      onSwitchTo: (id) {
                        final idx = _siblingIds.indexOf(id);
                        if (idx >= 0) setState(() => _branchIndex = idx);
                      },
                    ),
                    const Spacer(),
                    MessageActionBar(
                      hoveredListenable: hoveredListenable,
                      copyText: _siblingPreviews[_branchIndex],
                      copyTooltip: 'Copy',
                      copiedTooltip: 'Copied',
                      rewindIcon: Icons.history_rounded,
                      rewindTooltip: 'Rewind',
                      onRewind: () => _toast('Rewind triggered'),
                      forkTooltip: 'Fork session',
                      onFork: () => _toast('Fork triggered'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'ChatContinuationBranchBanner'),
        ChatContinuationBranchBanner(
          branches: _continuationBranches,
          onSwitchBranch: (id) => _toast('Switch branch: $id'),
          onOpenRewind: () => _toast('Open rewind graph'),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'ChatModelErrorCard'),
        if (_showErrorCard)
          ChatModelErrorCard(
            modelLabel: 'anthropic/claude-sonnet-4',
            message: 'HTTP 429 Too Many Requests · Rate limit exceeded.',
            attemptReasons: const <String>[
              'Attempt #1: 429 rate_limit_error (retry after 2s)',
              'Attempt #2: 529 overloaded_error (retry after 4s)',
            ],
            onDismiss: () => setState(() => _showErrorCard = false),
            onQuickRetry: () => _toast('Quick retry'),
            onRetryUntilSuccess: () => _toast('Retry until success'),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _showErrorCard = true),
              child: const Text('Restore ChatModelErrorCard'),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'TagCategoryPill (All Categories)'),
        const Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          children: [
            TagCategoryPill(category: DanbooruTagCategory.general),
            TagCategoryPill(category: DanbooruTagCategory.artist),
            TagCategoryPill(category: DanbooruTagCategory.copyright),
            TagCategoryPill(category: DanbooruTagCategory.character),
            TagCategoryPill(category: DanbooruTagCategory.meta),
            TagCategoryPill(
              category: DanbooruTagCategory.general,
              customLabel: 'NAI·画质',
            ),
          ],
        ),
      ],
    );
  }
}
