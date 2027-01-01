import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/studio/widgets/board_annotation_toolbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_tile_surface.dart';

@DevStory(
  id: 'studio.session_board',
  category: DevStoryCategory.studio,
  title: 'SessionTileCard & BoardToolbar',
  subtitle: 'studio/widgets/{session_list,board_annotation_toolbar}',
  icon: Icons.dashboard_customize_outlined,
  width: 448,
  estimatedHeight: 460,
  order: 50,
)
Widget buildStudioSessionBoardStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _StudioSessionBoardStory(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

class _StudioSessionBoardStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _StudioSessionBoardStory({required this.triggerAllEpoch});

  @override
  State<_StudioSessionBoardStory> createState() =>
      _StudioSessionBoardStoryState();
}

class _StudioSessionBoardStoryState extends State<_StudioSessionBoardStory> {
  String _activeSessionId = 'sess_1';
  bool _batchSelecting = false;
  final Set<String> _batchSelected = <String>{'sess_2'};
  AnnotationToolMode _toolMode = AnnotationToolMode.rect;
  bool _boardPanMode = false;

  static final List<SessionInfo> _sessions = <SessionInfo>[
    SessionInfo(
      id: 'sess_1',
      filePath: 'sessions/sess_1.jsonl',
      title: 'Twilight Rooftop Character Sheet',
      createdAt: DateTime(2026, 4, 15, 13, 40),
      lastModified: DateTime(2026, 4, 15, 14, 30),
      messageCount: 14,
      preview: 'Refined rim lighting and checked 1MP Opus free geometry.',
      provider: 'anthropic',
      modelId: 'claude-sonnet-4',
      totalTokens: 18420,
      isActive: true,
    ),
    SessionInfo(
      id: 'sess_2',
      filePath: 'sessions/sess_2.jsonl',
      title: 'Rainy Neon Alley Background Study',
      createdAt: DateTime(2026, 4, 14, 21, 10),
      lastModified: DateTime(2026, 4, 14, 22, 5),
      messageCount: 8,
      preview: 'Wet asphalt reflections with cyan/magenta contrast.',
      provider: 'openai',
      modelId: 'gpt-4o-mini',
      totalTokens: 6410,
    ),
  ];

  @override
  void didUpdateWidget(covariant _StudioSessionBoardStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _activeSessionId = _activeSessionId == 'sess_1' ? 'sess_2' : 'sess_1';
        _toolMode = _toolMode == AnnotationToolMode.rect
            ? AnnotationToolMode.point
            : AnnotationToolMode.rect;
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
        DeveloperSectionLabel(
          title: 'SessionTileCard',
          trailing: AppActionButton(
            label: _batchSelecting ? 'Done' : 'Batch',
            variant: AppActionButtonVariant.ghost,
            onPressed: () => setState(() => _batchSelecting = !_batchSelecting),
          ),
        ),
        for (var i = 0; i < _sessions.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.xsSm),
          SessionTileCard(
            session: _sessions[i],
            compact: false,
            isCurrent: _activeSessionId == _sessions[i].id,
            selecting: _batchSelecting,
            isSelectedInBatch: _batchSelected.contains(_sessions[i].id),
            busy: false,
            onTap: () {
              if (_batchSelecting) {
                setState(() {
                  if (!_batchSelected.add(_sessions[i].id)) {
                    _batchSelected.remove(_sessions[i].id);
                  }
                });
              } else {
                setState(() => _activeSessionId = _sessions[i].id);
              }
            },
            onToggleSelect: () => setState(() {
              if (!_batchSelected.add(_sessions[i].id)) {
                _batchSelected.remove(_sessions[i].id);
              }
            }),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'BoardAnnotationToolbar'),
        Center(
          child: BoardAnnotationToolbar(
            toolMode: _toolMode,
            isPanMode: _boardPanMode,
            onToolModeChanged: (mode) => setState(() {
              _boardPanMode = false;
              _toolMode = mode;
            }),
            onPanModeToggled: () =>
                setState(() => _boardPanMode = !_boardPanMode),
            onResetView: () => _toast('Reset board view'),
            onAddNote: () => _toast('Add note'),
            onImportImage: () => _toast('Import image'),
            onPasteImage: () => _toast('Paste image'),
            onPickHistoryReference: () => _toast('Pick history reference'),
          ),
        ),
      ],
    );
  }
}
