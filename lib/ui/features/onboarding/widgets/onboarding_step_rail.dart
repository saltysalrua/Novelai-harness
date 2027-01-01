import 'package:flutter/material.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_logo.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';

/// 首次使用引导的四个有序步骤。
enum OnboardingStep {
  welcome,
  cloudSync,
  drawing,
  llm;

  IconData get icon => switch (this) {
    OnboardingStep.welcome => Icons.palette_outlined,
    OnboardingStep.cloudSync => Icons.cloud_download_outlined,
    OnboardingStep.drawing => Icons.auto_awesome_outlined,
    OnboardingStep.llm => Icons.smart_toy_outlined,
  };

  String labelOf(AppLocalizations l10n) => switch (this) {
    OnboardingStep.welcome => l10n.onboardingStepWelcome,
    OnboardingStep.cloudSync => l10n.onboardingStepCloudSync,
    OnboardingStep.drawing => l10n.onboardingStepDrawing,
    OnboardingStep.llm => l10n.onboardingStepLlm,
  };
}

/// 宽屏左侧步骤导航轨：融入 `canvasBackground` 无硬分隔线，
/// 直接复用 [AppNavTile] 保持与设置页侧边栏一致的瞬时零闪烁 Hover 质感。
class OnboardingStepRail extends StatelessWidget {
  final OnboardingStep currentStep;
  final Set<OnboardingStep> completedSteps;
  final ValueChanged<OnboardingStep> onStepSelected;
  final VoidCallback onSkipAll;
  final bool busy;

  const OnboardingStepRail({
    super.key,
    required this.currentStep,
    required this.completedSteps,
    required this.onStepSelected,
    required this.onSkipAll,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final progress = (currentStep.index + 1) / OnboardingStep.values.length;

    return SizedBox(
      width: 236,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AppLogo(size: 30),
                    const SizedBox(width: AppSpacing.smMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SaltToast',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            l10n.onboardingStepProgress(
                              currentStep.index + 1,
                              OnboardingStep.values.length,
                            ),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppProgressBar(value: progress, height: 3),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.xs,
              ),
              children: [
                for (final step in OnboardingStep.values)
                  _buildNavItem(context, step),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.lg,
            ),
            child: AppActionButton(
              key: const ValueKey('onboarding_rail_skip_all'),
              label: l10n.onboardingSkipAll,
              icon: Icons.double_arrow_rounded,
              variant: AppActionButtonVariant.ghost,
              onPressed: busy ? null : onSkipAll,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem(BuildContext context, OnboardingStep step) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isSelected = step == currentStep;
    final isCompleted = completedSteps.contains(step);

    return AppNavTile(
      key: ValueKey('onboarding_step_rail_${step.name}'),
      title: step.labelOf(l10n),
      icon: step.icon,
      isSelected: isSelected,
      radius: AppRadius.lg,
      activeBackgroundColor: colors.primaryTint,
      activeBorderColor: Colors.transparent,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.smMd,
      ),
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      trailing: isCompleted
          ? Icon(
              Icons.check_circle_rounded,
              size: 15,
              color: isSelected ? colors.primary : colors.success,
            )
          : null,
      onTap: busy ? null : () => onStepSelected(step),
    );
  }
}

/// 窄屏/移动端顶部紧凑进度栏：展示品牌、步骤计数、进度条与复用 [AppNavTile] 的步骤条。
class OnboardingTopProgressBar extends StatelessWidget {
  final OnboardingStep currentStep;
  final Set<OnboardingStep> completedSteps;
  final ValueChanged<OnboardingStep> onStepSelected;
  final VoidCallback onSkipAll;
  final bool busy;

  const OnboardingTopProgressBar({
    super.key,
    required this.currentStep,
    required this.completedSteps,
    required this.onStepSelected,
    required this.onSkipAll,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final progress = (currentStep.index + 1) / OnboardingStep.values.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const AppLogo(size: 24),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '${currentStep.labelOf(l10n)} · ${l10n.onboardingStepProgress(currentStep.index + 1, OnboardingStep.values.length)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              AppActionButton(
                key: const ValueKey('onboarding_top_skip_all'),
                label: l10n.onboardingSkipAll,
                variant: AppActionButtonVariant.ghost,
                onPressed: busy ? null : onSkipAll,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppProgressBar(value: progress, height: 3),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              for (var i = 0; i < OnboardingStep.values.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: AppNavTile(
                    key: ValueKey(
                      'onboarding_top_step_${OnboardingStep.values[i].name}',
                    ),
                    axis: Axis.vertical,
                    title: OnboardingStep.values[i].labelOf(l10n),
                    icon: OnboardingStep.values[i].icon,
                    isSelected: OnboardingStep.values[i] == currentStep,
                    badgeText: completedSteps.contains(OnboardingStep.values[i])
                        ? ''
                        : null,
                    badgeColor: colors.success,
                    radius: AppRadius.md,
                    activeBackgroundColor: colors.primaryTint,
                    activeBorderColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.xsSm,
                    ),
                    margin: EdgeInsets.zero,
                    onTap: busy
                        ? null
                        : () => onStepSelected(OnboardingStep.values[i]),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 统一步骤页面页头：标题 + 简明一行副标题 + 可选状态徽章。
class OnboardingStepHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const OnboardingStepHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xsSm),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: colors.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// 统一语义反馈条（成功 / 信息 / 错误），用于测试连接、验证点数、拉取模型反馈。
enum OnboardingNoticeTone { info, success, error }

class OnboardingStatusNotice extends StatelessWidget {
  final String message;
  final OnboardingNoticeTone tone;
  final Widget? trailing;

  const OnboardingStatusNotice({
    super.key,
    required this.message,
    required this.tone,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (IconData icon, Color fg, Color bg, Color border) = switch (tone) {
      OnboardingNoticeTone.success => (
        Icons.check_circle_outline_rounded,
        colors.success,
        colors.success.withValues(alpha: AppOpacity.tintSubtle),
        colors.success.withValues(alpha: AppOpacity.borderSubtle),
      ),
      OnboardingNoticeTone.error => (
        Icons.error_outline_rounded,
        colors.error,
        colors.errorSurface,
        colors.error.withValues(alpha: AppOpacity.borderSubtle),
      ),
      OnboardingNoticeTone.info => (
        Icons.info_outline_rounded,
        colors.primary,
        colors.primaryTint,
        colors.primary.withValues(alpha: AppOpacity.borderSubtle),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.smMd,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: SelectableText(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}
