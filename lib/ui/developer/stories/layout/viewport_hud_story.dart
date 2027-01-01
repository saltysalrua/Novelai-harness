import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_viewport_hud.dart';
import 'package:novelai_harness/ui/core/widgets/zoom_safe_scrollable_selection.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'layout.viewport_hud',
  category: DevStoryCategory.layout,
  title: 'Viewport & Rendering HUD',
  subtitle: 'ui/core/widgets/app_viewport_hud.dart',
  icon: Icons.monitor_heart_outlined,
  estimatedHeight: 460,
  order: 60,
)
Widget buildLayoutViewportHudStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperViewportHudShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 扩展原子节点 6：AppViewportHud 嵌入式实时预览（支持四角轮换、折叠药丸与缩放预设）
class DeveloperViewportHudShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperViewportHudShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperViewportHudShowcase> createState() =>
      _DeveloperViewportHudShowcaseState();
}

class _DeveloperViewportHudShowcaseState
    extends State<DeveloperViewportHudShowcase> {
  final ScrollController _zoomSelectionScrollController = ScrollController();
  AppViewportHudCorner _corner = AppViewportHudCorner.bottomLeft;
  bool _collapsed = false;
  double _zoom = 1.0;

  @override
  void dispose() {
    _zoomSelectionScrollController.dispose();
    super.dispose();
  }

  void _cycleCorner() {
    const values = AppViewportHudCorner.values;
    setState(() {
      _corner = values[(_corner.index + 1) % values.length];
    });
  }

  @override
  void didUpdateWidget(covariant DeveloperViewportHudShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      const values = AppViewportHudCorner.values;
      setState(() {
        _corner = values[(_corner.index + 1) % values.length];
        _collapsed = !_collapsed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'AppViewportHud (Embedded Preview)',
          trailing: AppBadge(
            label: _corner.name,
            variant: AppBadgeVariant.primary,
            shape: AppBadgeShape.pill,
            animate: false,
          ),
        ),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppActionButton(
              label: l10n.hudCycleCorner,
              icon: Icons.open_with_rounded,
              variant: AppActionButtonVariant.outlined,
              onPressed: _cycleCorner,
            ),
            AppActionButton(
              label: _collapsed ? l10n.hudExpand : l10n.hudCollapse,
              stableLabels: <String>[l10n.hudExpand, l10n.hudCollapse],
              icon: _collapsed
                  ? Icons.unfold_more_rounded
                  : Icons.unfold_less_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => setState(() => _collapsed = !_collapsed),
            ),
            AppSegmentedPillBar<double>(
              selectedValue: _zoom,
              variant: AppPillVariant.soft,
              items: const [
                AppSegmentedItem(value: 0.85, label: '85%'),
                AppSegmentedItem(value: 1.0, label: '100%'),
                AppSegmentedItem(value: 1.25, label: '125%'),
              ],
              onValueChanged: (v) => setState(() => _zoom = v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          height: 268,
          decoration: BoxDecoration(
            color: colors.canvasBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: AppViewportHud(
            zoom: _zoom,
            wideLayoutMinWidth: 900,
            embedded: true,
            corner: _corner,
            collapsed: _collapsed,
            onCycleCorner: _cycleCorner,
            onToggleCollapsed: () => setState(() => _collapsed = !_collapsed),
            onClose: () => setState(() => _collapsed = true),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(title: l10n.devBoardZoomSelectionDemo),
        Container(
          height: 84,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: ZoomSafeScrollableSelection(
            controller: _zoomSelectionScrollController,
            child: ListView(
              controller: _zoomSelectionScrollController,
              padding: const EdgeInsets.all(AppSpacing.smMd),
              children: [
                ZoomSafeSelectableItem(
                  child: Text(
                    l10n.devBoardZoomSelectionSample1,
                    style: TextStyle(fontSize: 11.5, color: colors.textPrimary),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                ZoomSafeSelectableItem(
                  child: Text(
                    l10n.devBoardZoomSelectionSample2,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
