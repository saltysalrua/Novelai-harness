import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_resize_divider.dart';
import 'package:novelai_harness/ui/core/widgets/resizable_three_split_view.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'layout.chrome',
  category: DevStoryCategory.layout,
  title: 'Split Panes, Scrims & Floating Docks',
  subtitle: 'ui/core/widgets/{resizable_three_split_view,app_floating_dock}*',
  icon: Icons.view_column_outlined,
  estimatedHeight: 860,
  order: 20,
)
Widget buildLayoutChromeStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperLayoutChromeShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 扩展原子节点 1：布局分栏、边缘渐隐、稳定滚动条与全部 5 种浮动坞表面预设
class DeveloperLayoutChromeShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperLayoutChromeShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperLayoutChromeShowcase> createState() =>
      _DeveloperLayoutChromeShowcaseState();
}

class _DeveloperLayoutChromeShowcaseState
    extends State<DeveloperLayoutChromeShowcase> {
  final ScrollController _stableScrollController = ScrollController();
  bool _leftCollapsed = false;
  double _resizeTrackWidth = 140;
  double _dockGlassStrength = 1.0;
  double _dockRevealOpacity = 1.0;

  @override
  void didUpdateWidget(covariant DeveloperLayoutChromeShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() => _leftCollapsed = !_leftCollapsed);
    }
  }

  @override
  void dispose() {
    _stableScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'ResizableThreeSplitView & AppResizeDivider',
          trailing: AppActionButton(
            label: _leftCollapsed ? 'Expand L' : 'Collapse L',
            stableLabels: const <String>['Expand L', 'Collapse L'],
            variant: AppActionButtonVariant.ghost,
            onPressed: () => setState(() => _leftCollapsed = !_leftCollapsed),
          ),
        ),
        Container(
          height: 108,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: ResizableThreeSplitView(
            initialLeftWidth: 96,
            minLeftWidth: 72,
            maxLeftWidth: 132,
            minCenterWidth: 110,
            initialRightWidth: 96,
            minRightWidth: 72,
            maxRightWidth: 132,
            leftCollapsed: _leftCollapsed,
            leftChild: _SplitPaneBox(label: 'Left', color: colors.primaryTint),
            centerChild: _SplitPaneBox(
              label: 'Center',
              color: colors.cardBackground,
            ),
            rightChild: _SplitPaneBox(
              label: 'Right',
              color: colors.mutedBackground,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          height: 36,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          child: Row(
            children: [
              SizedBox(
                width: _resizeTrackWidth,
                child: Center(
                  child: Text(
                    '${_resizeTrackWidth.round()}px',
                    style: AppTheme.monoStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
              AppResizeDivider(
                axis: Axis.horizontal,
                tooltip: 'Drag to resize',
                onDelta: (delta) => setState(() {
                  _resizeTrackWidth = (_resizeTrackWidth + delta).clamp(
                    80.0,
                    260.0,
                  );
                }),
                onReset: () => setState(() => _resizeTrackWidth = 140),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    'AppResizeDivider',
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'Scrims, AppScrollFadeEdge & StableScrollbar',
        ),
        Container(
          height: 136,
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              AppFloatingHeaderScrimShell(
                scrimHeight: 38,
                fit: StackFit.expand,
                header: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.xsSm,
                  ),
                  child: Text(
                    'Floating Header Scrim',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                child: AppScrollFadeEdge(
                  height: AppEdgeScrim.heightXs,
                  child: StableScrollbar(
                    controller: _stableScrollController,
                    child: ListView.builder(
                      controller: _stableScrollController,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.smMd,
                        AppSpacing.xxl + AppSpacing.sm,
                        AppSpacing.smMd,
                        AppSpacing.xxl + AppSpacing.sm,
                      ),
                      itemCount: 8,
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Text(
                          'Scrollable Row #${index + 1}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: AppFloatingFooterScrim(
                  scrimHeight: 34,
                  useSafeArea: false,
                  footer: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xs,
                    ),
                    child: Text(
                      'Floating Footer Scrim',
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppFloatingDockSurface (5 presets)',
        ),
        AppNumberSlider(
          title: context.l10n.devBoardDockGlassStrength,
          value: _dockGlassStrength,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          fractionDigits: 2,
          onChanged: (v) => setState(() => _dockGlassStrength = v),
        ),
        const SizedBox(height: AppSpacing.xs),
        AppNumberSlider(
          title: context.l10n.devBoardDockRevealOpacity,
          value: _dockRevealOpacity,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          fractionDigits: 2,
          onChanged: (v) => setState(() => _dockRevealOpacity = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.surfaceBorder,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DockBackdropPainter(
                      accentColor: colors.accent,
                      tintColor: colors.primaryTint,
                      surfaceColor: colors.elevatedBackground,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final surface in AppFloatingDockSurface.values)
                        AppFloatingDock(
                          surface: surface,
                          glassStrength: _dockGlassStrength,
                          revealOpacity: AlwaysStoppedAnimation<double>(
                            _dockRevealOpacity,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.smMd,
                            vertical: AppSpacing.xsSm,
                          ),
                          child: Text(
                            surface.name,
                            style: AppTheme.monoStyle(
                              fontSize: 11,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                    ],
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

class _SplitPaneBox extends StatelessWidget {
  final String label;
  final Color color;

  const _SplitPaneBox({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: context.colors.textSecondary,
        ),
      ),
    );
  }
}

class _DockBackdropPainter extends CustomPainter {
  final Color accentColor;
  final Color tintColor;
  final Color surfaceColor;

  const _DockBackdropPainter({
    required this.accentColor,
    required this.tintColor,
    required this.surfaceColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = surfaceColor);
    final stripePaint = Paint()
      ..color = accentColor.withValues(alpha: AppOpacity.tintStrong)
      ..strokeWidth = 10;
    for (double x = -size.height; x < size.width + size.height; x += 22) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stripePaint,
      );
    }
    final orbPaint = Paint()
      ..color = tintColor.withValues(alpha: AppOpacity.mutedHoverStrong);
    canvas.drawCircle(
      Offset(size.width * 0.2, size.height * 0.4),
      22,
      orbPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.8, size.height * 0.65),
      26,
      orbPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DockBackdropPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor ||
      oldDelegate.tintColor != tintColor ||
      oldDelegate.surfaceColor != surfaceColor;
}
