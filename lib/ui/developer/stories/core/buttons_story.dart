import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/developer/dev_story.dart';
import 'package:novelai_harness/ui/developer/developer_board_canvas.dart';

@DevStory(
  id: 'core.buttons',
  category: DevStoryCategory.core,
  title: 'Buttons & Tactile Semantics',
  subtitle: 'ui/core/widgets/app_{action,icon,tool,tactile}*',
  icon: Icons.touch_app_outlined,
  estimatedHeight: 580,
  order: 10,
)
Widget buildCoreButtonsStory(
  BuildContext context,
  DevStoryContext storyContext,
) {
  return DeveloperButtonsShowcase(
    triggerAllEpoch: storyContext.triggerAllEpoch,
  );
}

/// 节点 1：按钮、工具胶囊、触感按压层级与图标语义微动
class DeveloperButtonsShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperButtonsShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperButtonsShowcase> createState() =>
      _DeveloperButtonsShowcaseState();
}

class _DeveloperButtonsShowcaseState extends State<DeveloperButtonsShowcase> {
  bool _buttonLoading = false;
  bool _asyncLoading = false;
  bool _asyncSuccess = false;
  int _selectedFilledChipIndex = 0;
  int _selectedTintedChipIndex = 0;
  final Map<AppTactileIconSemantic, int> _iconTriggers = {
    AppTactileIconSemantic.settings: 0,
    AppTactileIconSemantic.refresh: 0,
    AppTactileIconSemantic.favorite: 0,
    AppTactileIconSemantic.download: 0,
    AppTactileIconSemantic.star: 0,
    AppTactileIconSemantic.chevronRight: 0,
  };
  Timer? _buttonLoadTimer;
  Timer? _asyncTimer;
  Timer? _successTimer;

  @override
  void didUpdateWidget(covariant DeveloperButtonsShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _triggerAllIconMotions();
      _runButtonLoadDemo();
      _runAsyncButtonDemo();
    }
  }

  @override
  void dispose() {
    _buttonLoadTimer?.cancel();
    _asyncTimer?.cancel();
    _successTimer?.cancel();
    super.dispose();
  }

  void _runButtonLoadDemo() {
    _buttonLoadTimer?.cancel();
    setState(() => _buttonLoading = true);
    _buttonLoadTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _buttonLoading = false);
    });
  }

  void _triggerAllIconMotions() {
    setState(() {
      for (final key in _iconTriggers.keys) {
        _iconTriggers[key] = (_iconTriggers[key] ?? 0) + 1;
      }
    });
  }

  void _runAsyncButtonDemo() {
    _asyncTimer?.cancel();
    _successTimer?.cancel();
    setState(() {
      _asyncLoading = true;
      _asyncSuccess = false;
    });
    _asyncTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _asyncLoading = false;
        _asyncSuccess = true;
      });
      _successTimer = Timer(const Duration(milliseconds: 1100), () {
        if (!mounted) return;
        setState(() => _asyncSuccess = false);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'AppActionButton'),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppActionButton(
              label: 'Primary',
              icon: Icons.play_arrow_rounded,
              variant: AppActionButtonVariant.primary,
              onPressed: () {},
            ),
            AppActionButton(
              label: 'Tonal',
              icon: Icons.add_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () {},
            ),
            AppActionButton(
              label: 'Outlined',
              icon: Icons.tune_rounded,
              variant: AppActionButtonVariant.outlined,
              onPressed: () {},
            ),
            AppActionButton(
              label: 'Ghost',
              icon: Icons.close_rounded,
              variant: AppActionButtonVariant.ghost,
              onPressed: () {},
            ),
            AppActionButton(
              label: 'Danger',
              icon: Icons.delete_outline_rounded,
              variant: AppActionButtonVariant.danger,
              onPressed: () {},
            ),
            AppActionButton(
              label: _buttonLoading ? 'Loading' : 'Toggle Load',
              stableLabels: const <String>['Toggle Load', 'Loading'],
              icon: Icons.cloud_upload_outlined,
              variant: AppActionButtonVariant.primary,
              isLoading: _buttonLoading,
              onPressed: _runButtonLoadDemo,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(
          title: 'AppIconButton & AppAsyncIconButton',
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppIconButton(
              icon: Icons.send_rounded,
              tooltip: 'primary',
              variant: AppIconButtonVariant.primary,
              size: 34,
              onPressed: () {},
            ),
            AppIconButton(
              icon: Icons.add_rounded,
              tooltip: 'tonal',
              variant: AppIconButtonVariant.tonal,
              size: 34,
              onPressed: () {},
            ),
            AppIconButton(
              icon: Icons.tune_rounded,
              tooltip: 'outlined',
              variant: AppIconButtonVariant.outlined,
              size: 34,
              onPressed: () {},
            ),
            AppIconButton(
              icon: Icons.more_horiz_rounded,
              tooltip: 'ghost',
              variant: AppIconButtonVariant.ghost,
              size: 34,
              onPressed: () {},
            ),
            AppAsyncIconButton(
              isLoading: _asyncLoading,
              isSuccess: _asyncSuccess,
              icon: Icons.sync_rounded,
              tooltip: 'AppAsyncIconButton',
              size: 34,
              onPressed: _runAsyncButtonDemo,
            ),
            SizedBox(
              height: 20,
              child: VerticalDivider(
                width: AppSpacing.sm,
                thickness: 1,
                color: colors.borderDefault,
              ),
            ),
            AppIconButton(
              icon: Icons.history_rounded,
              tooltip: 'floating',
              variant: AppIconButtonVariant.floating,
              radius: AppRadius.pill,
              size: 34,
              onPressed: () {},
            ),
            AppIconButton(
              icon: Icons.center_focus_strong_rounded,
              tooltip: 'glass',
              variant: AppIconButtonVariant.glass,
              radius: AppRadius.pill,
              size: 34,
              onPressed: () {},
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'AppToolChip'),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppToolChip(
              icon: Icons.crop_square_rounded,
              label: 'Filled A',
              isSelected: _selectedFilledChipIndex == 0,
              onTap: () => setState(() => _selectedFilledChipIndex = 0),
            ),
            AppToolChip(
              icon: Icons.push_pin_outlined,
              label: 'Filled B',
              isSelected: _selectedFilledChipIndex == 1,
              onTap: () => setState(() => _selectedFilledChipIndex = 1),
            ),
            SizedBox(
              height: 20,
              child: VerticalDivider(
                width: AppSpacing.sm,
                thickness: 1,
                color: colors.borderDefault,
              ),
            ),
            AppToolChip(
              icon: Icons.brush_outlined,
              label: 'Tinted A',
              variant: AppToolChipVariant.tinted,
              isSelected: _selectedTintedChipIndex == 0,
              onTap: () => setState(() => _selectedTintedChipIndex = 0),
            ),
            AppToolChip(
              icon: Icons.auto_fix_high_rounded,
              label: 'Tinted B',
              variant: AppToolChipVariant.tinted,
              isSelected: _selectedTintedChipIndex == 1,
              onTap: () => setState(() => _selectedTintedChipIndex = 1),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(title: 'AppTactilePressable (L1 – L4)'),
        Row(
          children: [
            for (final (tier, label) in const [
              (AppTactileTier.micro, 'L1 Micro'),
              (AppTactileTier.button, 'L2 Button'),
              (AppTactileTier.card, 'L3 Card'),
              (AppTactileTier.row, 'L4 Row'),
            ]) ...[
              if (tier != AppTactileTier.micro)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppTactilePressable(
                  tier: tier,
                  focusBorderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () {},
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.smMd,
                    ),
                    decoration: BoxDecoration(
                      color: colors.mutedBackground,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: context.surfaceBorder,
                    ),
                    child: Center(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        DeveloperSectionLabel(
          title: 'AppTactileIconMotion',
          trailing: AppInlineLink(
            label: l10n.devBoardActionTrigger,
            icon: Icons.play_arrow_rounded,
            onTap: _triggerAllIconMotions,
          ),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final (semantic, icon, name) in const [
              (
                AppTactileIconSemantic.settings,
                Icons.settings_outlined,
                'Spin',
              ),
              (AppTactileIconSemantic.refresh, Icons.refresh_rounded, '360°'),
              (AppTactileIconSemantic.favorite, Icons.favorite_rounded, 'Pop'),
              (AppTactileIconSemantic.download, Icons.download_rounded, 'Drop'),
              (AppTactileIconSemantic.star, Icons.star_rounded, 'Star'),
              (
                AppTactileIconSemantic.chevronRight,
                Icons.chevron_right_rounded,
                'Nudge',
              ),
            ])
              AppTactilePressable(
                tier: AppTactileTier.micro,
                focusBorderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => setState(() {
                  _iconTriggers[semantic] = (_iconTriggers[semantic] ?? 0) + 1;
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.xsSm,
                  ),
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: context.surfaceBorder,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppTactileIconMotion(
                        semantic: semantic,
                        triggerCount: _iconTriggers[semantic] ?? 0,
                        child: Icon(icon, size: 16, color: colors.primary),
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
