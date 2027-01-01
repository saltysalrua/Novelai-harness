import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_cost_badge.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_geometry_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_tool_dock.dart';

@DevStory(
  id: 'studio.inpaint',
  category: DevStoryCategory.studio,
  title: 'Inpaint ToolDock, Cost & Geometry',
  subtitle: 'studio/widgets/inpaint/*',
  icon: Icons.brush_outlined,
  width: 448,
  estimatedHeight: 540,
  order: 20,
)
Widget buildStudioInpaintStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return _StudioInpaintStory(triggerAllEpoch: storyContext.triggerAllEpoch);
}

class _StudioInpaintStory extends StatefulWidget {
  final int triggerAllEpoch;

  const _StudioInpaintStory({required this.triggerAllEpoch});

  @override
  State<_StudioInpaintStory> createState() => _StudioInpaintStoryState();
}

class _StudioInpaintStoryState extends State<_StudioInpaintStory> {
  InpaintMode _mode = InpaintMode.focus;
  InpaintTool _activeTool = InpaintTool.brush;
  bool _hasMask = true;
  double _brushRadius = 0.04;
  bool _opusFreeGeometry = true;

  final ValueNotifier<bool> _isPanMode = ValueNotifier<bool>(false);
  final ValueNotifier<double?> _brushPreview = ValueNotifier<double?>(null);

  @override
  void didUpdateWidget(covariant _StudioInpaintStory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      const tools = InpaintTool.values;
      setState(() {
        _activeTool = tools[(_activeTool.index + 1) % tools.length];
        _opusFreeGeometry = !_opusFreeGeometry;
      });
    }
  }

  @override
  void dispose() {
    _isPanMode.dispose();
    _brushPreview.dispose();
    super.dispose();
  }

  InpaintGeometry get _geometry => _opusFreeGeometry
      ? const InpaintGeometry(
          focusBounds: Rect.fromLTWH(210, 140, 320, 360),
          contextCrop: Rect.fromLTWH(120, 64, 512, 512),
          requestWidth: 1024,
          requestHeight: 1024,
          scale: 2.0,
        )
      : const InpaintGeometry(
          focusBounds: Rect.fromLTWH(80, 60, 760, 960),
          contextCrop: Rect.fromLTWH(0, 0, 1024, 1536),
          requestWidth: 1024,
          requestHeight: 1536,
          scale: 1.0,
          wasDynamicallyConstrained: true,
        );

  @override
  Widget build(BuildContext context) {
    final geometry = _geometry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'InpaintToolDock',
          trailing: InpaintCostBadge(isFree: geometry.isOpusFree),
        ),
        AppSegmentedPillBar<InpaintMode>(
          selectedValue: _mode,
          variant: AppPillVariant.soft,
          items: const [
            AppSegmentedItem(value: InpaintMode.focus, label: 'Focus'),
            AppSegmentedItem(value: InpaintMode.standard, label: 'Standard'),
            AppSegmentedItem(value: InpaintMode.aiEdit, label: 'AI Edit'),
          ],
          onValueChanged: (mode) => setState(() => _mode = mode),
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: InpaintToolDock(
              mode: _mode,
              activeTool: _activeTool,
              hasMask: _hasMask,
              isReviewingResult: false,
              brushRadius: _brushRadius,
              minBrushRadius: 0.01,
              maxBrushRadius: 0.14,
              minSide: 1024,
              btnSize: 32,
              isPanModeListenable: _isPanMode,
              brushPreviewListenable: _brushPreview,
              onTogglePanMode: () => _isPanMode.value = !_isPanMode.value,
              onSelectTool: (tool) => setState(() {
                _isPanMode.value = false;
                _activeTool = tool;
                _hasMask = true;
              }),
              onClearMask: () => setState(() => _hasMask = false),
              onBrushPreviewChanged: (v) => _brushPreview.value = v,
              onBrushCommit: (v) {
                _brushPreview.value = null;
                setState(() => _brushRadius = v);
              },
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: 'InpaintGeometryCard',
          trailing: AppSegmentedPillBar<bool>(
            selectedValue: _opusFreeGeometry,
            variant: AppPillVariant.soft,
            items: const [
              AppSegmentedItem(value: true, label: '1MP Free'),
              AppSegmentedItem(value: false, label: '1.5MP Paid'),
            ],
            onValueChanged: (v) => setState(() => _opusFreeGeometry = v),
          ),
        ),
        InpaintGeometryCard(geometry: geometry),
      ],
    );
  }
}
