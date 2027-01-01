import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';
import 'package:novelai_harness/ui/developer/stories/motion/motion_story_helpers.dart';

@DevStory(
  id: 'motion.states',
  category: DevStoryCategory.motion,
  title: 'Motion Lab · State Transitions',
  subtitle: 'ui/core/widgets/app_transitions.dart',
  icon: Icons.animation_rounded,
  estimatedHeight: 620,
  order: 10,
)
Widget buildMotionStatesStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperMotionStatesShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 节点 6：动效实验室 A（图标切换 / 文本切换 / 数字弹出 / 成功勾选 / 错误晃动 / 流光 / 思考状态 / 点阵加载器）
class DeveloperMotionStatesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMotionStatesShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMotionStatesShowcase> createState() =>
      _DeveloperMotionStatesShowcaseState();
}

class _DeveloperMotionStatesShowcaseState
    extends State<DeveloperMotionStatesShowcase> {
  static const List<IconData> _swapIcons = [
    Icons.play_arrow_rounded,
    Icons.pause_rounded,
    Icons.check_rounded,
    Icons.tune_rounded,
  ];
  static const int _swapTextCount = 4;
  static const int _thinkingStageCount = 4;

  final AppErrorShakeController _shakeController = AppErrorShakeController();
  final math.Random _random = math.Random();
  int _iconIndex = 0;
  int _textIndex = 0;
  int _numberValue = 1280;
  int _checkReplayKey = 0;
  int _thinkingIndex = 0;
  bool _shimmerEnabled = true;

  @override
  void didUpdateWidget(covariant DeveloperMotionStatesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _replayAll();
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  void _replayAll() {
    setState(() {
      _iconIndex = (_iconIndex + 1) % _swapIcons.length;
      _textIndex = (_textIndex + 1) % _swapTextCount;
      _numberValue = 1000 + _random.nextInt(8999);
      _checkReplayKey++;
      _thinkingIndex = (_thinkingIndex + 1) % _thinkingStageCount;
    });
    _shakeController.shake();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final swapTexts = <String>[
      l10n.devBoardSwapIdle,
      l10n.devBoardSwapQueued,
      l10n.devBoardSwapRendered,
      l10n.devBoardSwapSaved,
    ];
    final thinkingStages = <String>[
      l10n.devBoardThinkingComposition,
      l10n.devBoardThinkingTags,
      l10n.devBoardThinkingLighting,
      l10n.devBoardThinkingEngine,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 图标切换 + 文本切换
        Row(
          children: [
            Expanded(
              child: DeveloperMotionTile(
                title: 'AppIconSwap',
                actionLabel: l10n.devBoardActionToggle,
                onAction: () => setState(
                  () => _iconIndex = (_iconIndex + 1) % _swapIcons.length,
                ),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppIconSwap(
                      swapKey: _iconIndex,
                      child: Icon(
                        _swapIcons[_iconIndex],
                        size: 24,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: DeveloperMotionTile(
                title: 'AppTextSwap',
                actionLabel: l10n.devBoardActionToggle,
                onAction: () => setState(
                  () => _textIndex = (_textIndex + 1) % _swapTextCount,
                ),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppTextSwap(
                      text: swapTexts[_textIndex],
                      alignment: Alignment.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // 数字跳入 + 成功勾选
        Row(
          children: [
            Expanded(
              child: DeveloperMotionTile(
                title: 'AppNumberPopIn',
                actionLabel: l10n.devBoardActionTrigger,
                onAction: () =>
                    setState(() => _numberValue = 1000 + _random.nextInt(8999)),
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: AppNumberPopIn(
                      value: '$_numberValue',
                      staggerTrailingOnly: false,
                      style: AppTheme.monoStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: DeveloperMotionTile(
                title: 'AppSuccessCheck',
                actionLabel: l10n.devBoardActionReplay,
                onAction: () => setState(() => _checkReplayKey++),
                child: SizedBox(
                  height: 36,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppSuccessCheck(replayKey: _checkReplayKey, size: 24),
                      const SizedBox(width: AppSpacing.md),
                      AppSuccessCheck(
                        replayKey: _checkReplayKey,
                        size: 26,
                        showCircle: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // 错误晃动
        DeveloperMotionTile(
          title: 'AppErrorShake (12-error-state-shake)',
          actionLabel: l10n.devBoardActionTrigger,
          onAction: _shakeController.shake,
          child: AppErrorShake(
            controller: _shakeController,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.errorSurface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: colors.error.withValues(
                    alpha: AppOpacity.borderActive,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: colors.error,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.devBoardErrorApiKeyInvalid,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 流光文本 + 思考状态
        DeveloperMotionTile(
          title: 'AppShimmerText & AppThinkingStatus',
          actionLabel: l10n.devBoardActionToggle,
          onAction: () => setState(() {
            _thinkingIndex = (_thinkingIndex + 1) % _thinkingStageCount;
          }),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AppShimmerText(
                      text: l10n.devBoardShimmerText,
                      enabled: _shimmerEnabled,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AppInlineLink(
                    label: _shimmerEnabled ? 'Pause' : 'Play',
                    onTap: () =>
                        setState(() => _shimmerEnabled = !_shimmerEnabled),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),
              AppThinkingStatus(
                status: thinkingStages[_thinkingIndex],
                shimmering: _shimmerEnabled,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // 4x4 点阵加载器全 4 模式
        const DeveloperSectionLabel(title: 'AppMatrixDotLoader (4 Variants)'),
        Row(
          children: [
            for (final (variant, label) in const [
              (AppMatrixDotVariant.scan, 'scan'),
              (AppMatrixDotVariant.twinkle, 'twinkle'),
              (AppMatrixDotVariant.orbit, 'orbit'),
              (AppMatrixDotVariant.pulse, 'pulse'),
            ]) ...[
              if (variant != AppMatrixDotVariant.scan)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.smMd,
                    horizontal: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: context.surfaceBorder,
                  ),
                  child: Column(
                    children: [
                      AppMatrixDotLoader(
                        variant: variant,
                        dotSize: 3.0,
                        gap: 2.5,
                        rounded: variant == AppMatrixDotVariant.orbit,
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
