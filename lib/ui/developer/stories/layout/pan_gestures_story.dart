import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'layout.pan_gestures',
  category: DevStoryCategory.layout,
  title: 'Pan Gesture Region',
  subtitle: 'ui/core/widgets/app_pan_gesture_region.dart',
  icon: Icons.open_with_rounded,
  estimatedHeight: 300,
  order: 50,
)
Widget buildLayoutPanGesturesStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperPanGesturesShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 扩展原子节点 5：AppPanGestureRegion 二维拖拽手势实验室
class DeveloperPanGesturesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperPanGesturesShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperPanGesturesShowcase> createState() =>
      _DeveloperPanGesturesShowcaseState();
}

class _DeveloperPanGesturesShowcaseState
    extends State<DeveloperPanGesturesShowcase> {
  static const double _padHeight = 148.0;

  final ValueNotifier<({Offset norm, String phase, int events})> _state =
      ValueNotifier<({Offset norm, String phase, int events})>((
        norm: const Offset(0.5, 0.5),
        phase: 'idle',
        events: 0,
      ));

  @override
  void didUpdateWidget(covariant DeveloperPanGesturesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      final step = widget.triggerAllEpoch % 4;
      final preset = switch (step) {
        0 => const Offset(0.5, 0.5),
        1 => const Offset(0.25, 0.3),
        2 => const Offset(0.75, 0.35),
        _ => const Offset(0.65, 0.72),
      };
      _state.value = (
        norm: preset,
        phase: 'replay',
        events: _state.value.events + 1,
      );
    }
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  void _updateFromLocal(Offset local, double width, String phase) {
    final safeW = width <= 0 ? 1.0 : width;
    final nx = (local.dx / safeW).clamp(0.0, 1.0);
    final ny = (local.dy / _padHeight).clamp(0.0, 1.0);
    _state.value = (
      norm: Offset(nx, ny),
      phase: phase,
      events: _state.value.events + 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder<({Offset norm, String phase, int events})>(
          valueListenable: _state,
          builder: (context, s, _) => DeveloperSectionLabel(
            title: 'AppPanGestureRegion (2D Pad)',
            trailing: AppBadge(
              label: s.phase,
              variant: s.phase == 'cancel'
                  ? AppBadgeVariant.warning
                  : (s.phase == 'update' || s.phase == 'start'
                        ? AppBadgeVariant.primary
                        : AppBadgeVariant.neutral),
              shape: AppBadgeShape.pill,
              animate: false,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final padWidth = constraints.maxWidth;
            return AppPanGestureRegion(
              onTapUp: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'tapUp'),
              onPanDown: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'panDown'),
              onPanStart: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'start'),
              onPanUpdate: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'update'),
              onPanEnd: (_) => _state.value = (
                norm: _state.value.norm,
                phase: 'end',
                events: _state.value.events + 1,
              ),
              onPanCancel: () => _state.value = (
                norm: _state.value.norm,
                phase: 'cancel',
                events: _state.value.events + 1,
              ),
              child: Container(
                height: _padHeight,
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: context.surfaceBorder,
                ),
                clipBehavior: Clip.antiAlias,
                child:
                    ValueListenableBuilder<
                      ({Offset norm, String phase, int events})
                    >(
                      valueListenable: _state,
                      builder: (context, s, _) {
                        final dotX = s.norm.dx * padWidth;
                        final dotY = s.norm.dy * _padHeight;
                        return Stack(
                          children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: dotY,
                              child: Container(
                                height: 1,
                                color: colors.borderSubtle,
                              ),
                            ),
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: dotX,
                              child: Container(
                                width: 1,
                                color: colors.borderSubtle,
                              ),
                            ),
                            Positioned(
                              left: dotX - 8,
                              top: dotY - 8,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: colors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.cardBackground,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: AppSpacing.sm,
                              bottom: AppSpacing.xsSm,
                              child: Text(
                                '(${s.norm.dx.toStringAsFixed(2)}, ${s.norm.dy.toStringAsFixed(2)}) · #${s.events}',
                                style: AppTheme.monoStyle(
                                  fontSize: 10.5,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
              ),
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Handles onTapUp, onPanDown/Start/Update/End/Cancel with scroll-equal touch slop.',
          style: TextStyle(fontSize: 11, color: colors.textMuted),
        ),
      ],
    );
  }
}
