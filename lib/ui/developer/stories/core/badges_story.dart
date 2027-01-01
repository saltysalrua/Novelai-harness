import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_logo.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'core.badges',
  category: DevStoryCategory.core,
  title: 'Badges, Status & Logo',
  subtitle: 'ui/core/widgets/app_{badge,logo,copyable_box}*',
  icon: Icons.verified_outlined,
  estimatedHeight: 480,
  order: 20,
)
Widget buildCoreBadgesStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperBadgesShowcase(triggerAllEpoch: storyContext.triggerAllEpoch);
}

/// 节点 2：徽章、光学对齐标签、Tooltip、状态条与导航项
class DeveloperBadgesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperBadgesShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperBadgesShowcase> createState() =>
      _DeveloperBadgesShowcaseState();
}

class _DeveloperBadgesShowcaseState extends State<DeveloperBadgesShowcase> {
  int _badgeCount = 7;
  int _selectedNavIndex = 0;
  int _logoTapCount = 0;

  @override
  void didUpdateWidget(covariant DeveloperBadgesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _badgeCount++;
        _selectedNavIndex = (_selectedNavIndex + 1) % 2;
        _logoTapCount++;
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
          title: 'AppBadge (Variants & Bounce)',
          trailing: AppInlineLink(
            label: '${l10n.devBoardActionTrigger} +1',
            icon: Icons.add_circle_outline_rounded,
            onTap: () => setState(() => _badgeCount++),
          ),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppBadge(
              label: 'Primary $_badgeCount',
              icon: Icons.bolt_rounded,
              variant: AppBadgeVariant.primary,
            ),
            const AppBadge(
              label: 'Success',
              icon: Icons.check_rounded,
              variant: AppBadgeVariant.success,
            ),
            const AppBadge(
              label: 'Warning',
              icon: Icons.warning_amber_rounded,
              variant: AppBadgeVariant.warning,
            ),
            const AppBadge(
              label: 'Error',
              icon: Icons.error_outline_rounded,
              variant: AppBadgeVariant.error,
            ),
            const AppBadge(label: 'Neutral', variant: AppBadgeVariant.neutral),
            const AppBadge(label: 'Dark', variant: AppBadgeVariant.dark),
            AppBadge.pill(
              label: 'Pill #$_badgeCount',
              icon: Icons.label_outline_rounded,
              variant: AppBadgeVariant.primary,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(
          title: 'AppLogo (TitleBar & About Identity)',
        ),
        AppSoftContainer(
          padding: const EdgeInsets.all(AppSpacing.md),
          elevation: AppSurfaceElevation.surface,
          child: Row(
            children: [
              AppTactilePressable(
                tier: AppTactileTier.button,
                focusBorderRadius: BorderRadius.circular(AppRadius.xl),
                onTap: () => setState(() => _logoTapCount++),
                child: SizedBox.square(
                  dimension: 56,
                  child: Center(
                    child: AppTactileIconMotion(
                      semantic: AppTactileIconSemantic.star,
                      triggerCount: _logoTapCount,
                      child: const AppLogo(size: 56),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const AppLogo(size: 24),
                        const SizedBox(width: AppSpacing.xsSm),
                        Text(
                          'SaltToast',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '24px TitleBar · 56px About',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'AppIconLabel & AppTooltip'),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.mutedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: AppIconLabel(
                  leading: Icon(
                    Icons.layers_outlined,
                    size: 15,
                    color: colors.primary,
                  ),
                  label: context.l10n.devBoardOpticalAlignLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppTooltip(
              message: context.l10n.devBoardTooltipSample,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.primaryTint,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  'Hover Tooltip',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'AppStatusBanner'),
        AppStatusBanner(
          isSuccess: true,
          message: context.l10n.devBoardBannerConnected,
        ),
        const SizedBox(height: AppSpacing.xsSm),
        AppStatusBanner(
          isSuccess: false,
          message: context.l10n.devBoardBannerAuthFailed,
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'AppNavTile'),
        for (final (idx, icon, title) in [
          (0, Icons.brush_outlined, context.l10n.devBoardChipDrawParams),
          (1, Icons.palette_outlined, context.l10n.devBoardChipAppearance),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: AppNavTile(
              title: title,
              icon: icon,
              isSelected: _selectedNavIndex == idx,
              radius: AppRadius.lg,
              activeBackgroundColor: colors.primaryTint,
              activeBorderColor: Colors.transparent,
              onTap: () => setState(() => _selectedNavIndex = idx),
            ),
          ),
      ],
    );
  }
}
