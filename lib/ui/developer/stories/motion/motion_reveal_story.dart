import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_morph_visibility.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_skeleton.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/developer/stories/motion/motion_story_helpers.dart';

@DevStory(
  id: 'motion.reveal',
  category: DevStoryCategory.motion,
  title: 'Motion Lab · Reveals & Progress',
  subtitle:
      'ui/core/widgets/app_{morph_visibility,skeleton,progress_bar,banner_stack}*',
  icon: Icons.auto_awesome_motion_rounded,
  estimatedHeight: 820,
  order: 20,
)
Widget buildMotionRevealStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperMotionRevealShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 节点 7：动效实验室 B（卡片自适应 / 面板揭示 / 宽缩显隐 / 交错揭示 / 悬停抬升 / 骨架揭示 / 进度条）
class DeveloperMotionRevealShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMotionRevealShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMotionRevealShowcase> createState() =>
      _DeveloperMotionRevealShowcaseState();
}

class _DeveloperMotionRevealShowcaseState
    extends State<DeveloperMotionRevealShowcase> {
  bool _cardExpanded = false;
  bool _panelVisible = true;
  bool _panelBlur = false;
  Alignment _panelAlignment = Alignment.topLeft;
  bool _morphVisible = true;
  bool _staggerVisible = true;
  int _staggerKey = 0;
  bool _skeletonLoaded = false;
  double _progress = 0.68;

  @override
  void didUpdateWidget(covariant DeveloperMotionRevealShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _cardExpanded = !_cardExpanded;
        _panelVisible = !_panelVisible;
        _morphVisible = !_morphVisible;
        _staggerVisible = true;
        _staggerKey++;
        _skeletonLoaded = !_skeletonLoaded;
        _progress = _progress >= 0.9
            ? 0.25
            : (_progress + 0.25).clamp(0.1, 1.0);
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
        // 卡片尺寸自适应
        DeveloperMotionTile(
          title: 'AppCardResize (01-card-resize)',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _cardExpanded = !_cardExpanded),
          child: AppCardResize(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.smMd),
              decoration: BoxDecoration(
                color: colors.primaryTint,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _cardExpanded
                        ? l10n.devBoardCardExpandedTitle
                        : l10n.devBoardCardCompactTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                  if (_cardExpanded) ...[
                    const SizedBox(height: AppSpacing.xsSm),
                    Text(
                      l10n.devBoardCardExpandedDesc,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 条件面板滑动揭示
        DeveloperMotionTile(
          title: 'AppPanelReveal (07-panel-reveal)',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _panelVisible = !_panelVisible),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: AppSpacing.xsSm,
                runSpacing: AppSpacing.xs,
                children: [
                  AppInlineLink(
                    label:
                        '${l10n.devBoardPanelRevealBlurToggle}: ${_panelBlur ? 'ON' : 'OFF'}',
                    onTap: () => setState(() => _panelBlur = !_panelBlur),
                  ),
                  AppInlineLink(
                    label: _panelAlignment == Alignment.topLeft
                        ? l10n.devBoardPanelRevealAlignTopLeft
                        : l10n.devBoardPanelRevealAlignTopCenter,
                    onTap: () => setState(() {
                      _panelAlignment = _panelAlignment == Alignment.topLeft
                          ? Alignment.topCenter
                          : Alignment.topLeft;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              AppPanelReveal(
                visible: _panelVisible,
                enableBlur: _panelBlur,
                alignment: _panelAlignment,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.smMd),
                  decoration: BoxDecoration(
                    color: colors.mutedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text(
                    l10n.devBoardPanelRevealBody,
                    style: TextStyle(fontSize: 12, color: colors.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 水平动态宽缩显隐
        DeveloperMotionTile(
          title: 'AppMorphVisibility',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _morphVisible = !_morphVisible),
          child: Row(
            children: [
              AppActionButton(
                label: 'Fixed',
                variant: AppActionButtonVariant.outlined,
                onPressed: () {},
              ),
              AppMorphVisibility(
                visible: _morphVisible,
                leadingGap: AppSpacing.sm,
                child: AppActionButton(
                  label: 'Morphing',
                  icon: Icons.download_rounded,
                  variant: AppActionButtonVariant.primary,
                  onPressed: () {},
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppActionButton(
                label: 'Sibling',
                variant: AppActionButtonVariant.tonal,
                onPressed: () {},
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 交错上升揭示
        DeveloperMotionTile(
          title: 'AppStaggerReveal (18-texts-reveal)',
          actionLabel: l10n.devBoardActionReplay,
          onAction: () => setState(() {
            _staggerVisible = true;
            _staggerKey++;
          }),
          child: Column(
            key: ValueKey<int>(_staggerKey),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.xs),
                  child: AppStaggerReveal(
                    index: i,
                    visible: _staggerVisible,
                    enableBlur: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.xsSm,
                      ),
                      decoration: BoxDecoration(
                        color: colors.elevatedBackground,
                        borderRadius: BorderRadius.circular(AppRadius.smMd),
                        border: context.surfaceBorder,
                      ),
                      child: Text(
                        'Stagger Item #${i + 1} · +${i * 40}ms',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 悬停抬升与回弹
        const DeveloperSectionLabel(
          title: 'AppHoverLift (11-avatar-group-hover)',
        ),
        Row(
          children: [
            for (final (icon, label) in const [
              (Icons.brush_rounded, 'Brush'),
              (Icons.auto_fix_high_rounded, 'Inpaint'),
              (Icons.hd_rounded, 'VSR'),
              (Icons.cloud_done_outlined, 'Sync'),
            ]) ...[
              if (icon != Icons.brush_rounded)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppHoverLift(
                  onTap: () {},
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.smMd,
                    ),
                    decoration: BoxDecoration(
                      color: colors.mutedBackground,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: context.surfaceBorder,
                    ),
                    child: Column(
                      children: [
                        Icon(icon, size: 16, color: colors.primary),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // 骨架屏揭示
        DeveloperMotionTile(
          title: 'AppSkeletonReveal (14-skeleton-reveal)',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() => _skeletonLoaded = !_skeletonLoaded),
          child: AppSkeletonReveal(
            isLoaded: _skeletonLoaded,
            skeleton: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonBox(width: 140, height: 12),
                SizedBox(height: AppSpacing.xsSm),
                AppSkeletonBox(height: 10),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.devBoardSkeletonReadyTitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  l10n.devBoardSkeletonReadyDesc,
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 进度条（阈值确定态 + 不定态流光）
        DeveloperSectionLabel(
          title: 'AppProgressBar (${(_progress * 100).round()}%)',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconButton(
                icon: Icons.remove_rounded,
                tooltip: l10n.devBoardProgressDecrease,
                size: 22,
                variant: AppIconButtonVariant.outlined,
                onPressed: () => setState(
                  () => _progress = (_progress - 0.25).clamp(0.05, 1.0),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: l10n.devBoardProgressIncrease,
                size: 22,
                variant: AppIconButtonVariant.outlined,
                onPressed: () => setState(
                  () => _progress = (_progress + 0.25).clamp(0.05, 1.0),
                ),
              ),
            ],
          ),
        ),
        AppProgressBar(value: _progress, height: 6, useThresholdColors: true),
        const SizedBox(height: AppSpacing.sm),
        const AppProgressBar(height: 4),
      ],
    );
  }
}
