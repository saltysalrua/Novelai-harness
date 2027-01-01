import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'motion.curves',
  category: DevStoryCategory.motion,
  title: 'Motion Curves & Durations',
  subtitle: 'ui/core/theme/app_motion.dart',
  icon: Icons.show_chart_rounded,
  estimatedHeight: 520,
  order: 30,
)
Widget buildMotionCurvesStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperMotionCurvesShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 扩展原子节点 3：动效曲线与反向翻转曲线巡检器（仅使用几何位移，避免过冲曲线进入透明/模糊通道）
class DeveloperMotionCurvesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMotionCurvesShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMotionCurvesShowcase> createState() =>
      _DeveloperMotionCurvesShowcaseState();
}

class _DeveloperMotionCurvesShowcaseState
    extends State<DeveloperMotionCurvesShowcase>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotionDurations.verySlow,
  );
  bool _atEnd = false;

  static const List<({String name, Curve curve, String tag})> _curves = [
    (name: 'smoothOut', curve: AppMotionCurves.smoothOut, tag: 'standard'),
    (name: 'decelerate', curve: AppMotionCurves.decelerate, tag: 'standard'),
    (
      name: 'desktopMorph',
      curve: AppMotionCurves.desktopMorph,
      tag: 'standard',
    ),
    (name: 'bounce', curve: AppMotionCurves.bounce, tag: 'overshoot'),
    (
      name: 'tactileBounce',
      curve: AppMotionCurves.tactileBounce,
      tag: 'overshoot',
    ),
    (name: 'segmentSnap', curve: AppMotionCurves.segmentSnap, tag: 'overshoot'),
    (
      name: 'smoothOutReverse',
      curve: AppMotionCurves.smoothOutReverse,
      tag: 'flipped',
    ),
    (
      name: 'closeEaseReverse',
      curve: AppMotionCurves.closeEaseReverse,
      tag: 'flipped',
    ),
    (
      name: 'morphOutReverse',
      curve: AppMotionCurves.morphOutReverse,
      tag: 'flipped',
    ),
  ];

  @override
  void didUpdateWidget(covariant DeveloperMotionCurvesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _replay();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _replay() {
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.verySlow,
    );
    _controller.duration = duration;
    setState(() => _atEnd = !_atEnd);
    if (duration == Duration.zero) {
      _controller.value = _atEnd ? 1.0 : 0.0;
    } else if (_atEnd) {
      _controller.forward(from: 0.0);
    } else {
      _controller.reverse(from: 1.0);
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
          title: 'AppMotionCurves · Geometry-Only Tracks',
          trailing: AppActionButton(
            label: l10n.devBoardActionReplay,
            icon: Icons.replay_rounded,
            variant: AppActionButtonVariant.tonal,
            onPressed: _replay,
          ),
        ),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in _curves)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
                    child: _CurveTrackRow(
                      name: item.name,
                      tag: item.tag,
                      progress: item.curve.transform(_controller.value),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Overshoot curves drive Transform.translate only (never Opacity or blur).',
          style: TextStyle(fontSize: 11, color: colors.textMuted),
        ),
      ],
    );
  }
}

class _CurveTrackRow extends StatelessWidget {
  final String name;
  final String tag;
  final double progress;

  const _CurveTrackRow({
    required this.name,
    required this.tag,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dotColor = switch (tag) {
      'overshoot' => colors.warning,
      'flipped' => colors.info,
      _ => colors.primary,
    };

    return Row(
      children: [
        SizedBox(
          width: 126,
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.monoStyle(fontSize: 11, color: colors.textPrimary),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const dotSize = 10.0;
              final travel = (constraints.maxWidth - dotSize - 24).clamp(
                16.0,
                double.infinity,
              );
              final dx = 12 + progress * travel;
              return Container(
                height: 20,
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: context.surfaceBorder,
                ),
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: Offset(dx, 0),
                  child: Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        AppBadge(
          label: tag,
          variant: tag == 'overshoot'
              ? AppBadgeVariant.warning
              : (tag == 'flipped'
                    ? AppBadgeVariant.neutral
                    : AppBadgeVariant.primary),
          shape: AppBadgeShape.pill,
          animate: false,
        ),
      ],
    );
  }
}
