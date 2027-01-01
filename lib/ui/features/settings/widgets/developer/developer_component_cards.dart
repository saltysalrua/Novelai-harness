import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_copyable_box.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_key_value_row.dart';
import 'package:novelai_harness/ui/core/widgets/app_logo.dart';
import 'package:novelai_harness/ui/core/widgets/app_nav_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_page_stack.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';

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

/// 节点 3：表单输入框、搜索溶散框、下拉选择、双向滑块与开关勾选
class DeveloperFormsShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperFormsShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperFormsShowcase> createState() => _DeveloperFormsShowcaseState();
}

class _DeveloperFormsShowcaseState extends State<DeveloperFormsShowcase> {
  final TextEditingController _textController = TextEditingController(
    text: '1girl, white_stockings, masterpiece',
  );
  final TextEditingController _keyController = TextEditingController(
    text: 'sk-demo-token-placeholder',
  );
  final TextEditingController _searchController = TextEditingController(
    text: 'click clear icon',
  );
  final TextEditingController _actionRowController = TextEditingController(
    text: 'https://api.example.com/v1',
  );
  String _dropdownValue = 'k_euler_ancestral';
  int _intSliderValue = 28;
  double _floatSliderValue = 5.5;
  bool _switchA = true;
  bool _switchB = false;
  bool _checkA = true;
  bool _checkB = false;
  int _contextMenuCount = 0;

  @override
  void didUpdateWidget(covariant DeveloperFormsShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _switchA = !_switchA;
        _switchB = !_switchB;
        _checkA = !_checkA;
        _checkB = !_checkB;
      });
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _keyController.dispose();
    _searchController.dispose();
    _actionRowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'AppTextField & AppKeyField'),
        const AppFieldLabel(label: 'AppFieldLabel · Prompt'),
        const SizedBox(height: AppSpacing.xs),
        AppTextField(controller: _textController, hintText: 'AppTextField'),
        const SizedBox(height: AppSpacing.sm),
        AppKeyField(controller: _keyController, hintText: 'AppKeyField'),
        const SizedBox(height: AppSpacing.sm),
        AppInputActionRow(
          controller: _actionRowController,
          hintText: 'AppInputActionRow',
          monospace: true,
          actionLabel: 'Ping',
          actionIcon: Icons.bolt_rounded,
          onActionPressed: () {},
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppSearchField (13-clear-dissolve)',
        ),
        AppSearchField(
          controller: _searchController,
          hintText: context.l10n.devBoardSearchClearHint,
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppDropdown'),
        AppDropdown<String>(
          value: _dropdownValue,
          items: const [
            AppDropdownItem(
              value: 'k_euler_ancestral',
              label: 'Euler Ancestral',
            ),
            AppDropdownItem(value: 'k_dpmpp_2s_ancestral', label: 'DPM++ 2S a'),
            AppDropdownItem(value: 'k_dpmpp_sde', label: 'DPM++ SDE'),
          ],
          onChanged: (next) => setState(() => _dropdownValue = next),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppNumberSlider'),
        AppNumberSlider.integer(
          title: 'Steps',
          value: _intSliderValue,
          min: 1,
          max: 50,
          onChanged: (v) => setState(() => _intSliderValue = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppNumberSlider(
          title: 'CFG Scale',
          value: _floatSliderValue,
          min: 1.0,
          max: 12.0,
          fractionDigits: 1,
          step: 0.5,
          onChanged: (v) => setState(() => _floatSliderValue = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppSwitch & AppCheckbox'),
        Wrap(
          spacing: AppSpacing.lg,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppSwitch(
              value: _switchA,
              onChanged: (v) => setState(() => _switchA = v),
            ),
            AppSwitch(
              value: _switchB,
              onChanged: (v) => setState(() => _switchB = v),
            ),
            AppCheckbox(
              value: _checkA,
              label: 'Check A',
              onChanged: (v) => setState(() => _checkA = v),
            ),
            AppCheckbox(
              value: _checkB,
              label: 'Check B',
              onChanged: (v) => setState(() => _checkB = v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppContextMenuRegion'),
        AppContextMenuRegion(
          onShow: (_) => setState(() => _contextMenuCount++),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: context.colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.surfaceBorder,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.mouse_outlined,
                  size: 15,
                  color: context.colors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Right-click / long-press (${_contextMenuCount}x)',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.textSecondary,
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

/// 节点 4：分段控制器、滑块轨道与切页堆栈动效
class DeveloperNavigationShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperNavigationShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperNavigationShowcase> createState() =>
      _DeveloperNavigationShowcaseState();
}

class _DeveloperNavigationShowcaseState
    extends State<DeveloperNavigationShowcase> {
  int _pillSolid = 0;
  int _pillSoft = 1;
  int _pillUnderline = 0;
  int _cardSeg = 0;
  int _formSeg = 1;
  int _optionCard = 0;
  int _slidingIndex = 0;
  int _stackIndex = 0;

  @override
  void didUpdateWidget(covariant DeveloperNavigationShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _pillSolid = (_pillSolid + 1) % 3;
        _pillSoft = (_pillSoft + 1) % 3;
        _pillUnderline = (_pillUnderline + 1) % 3;
        _cardSeg = (_cardSeg + 1) % 3;
        _formSeg = (_formSeg + 1) % 3;
        _optionCard = (_optionCard + 1) % 2;
        _slidingIndex = (_slidingIndex + 1) % 3;
        _stackIndex = (_stackIndex + 1) % 3;
      });
    }
  }

  static const List<AppSegmentedItem<int>> _demoItems = [
    AppSegmentedItem(value: 0, label: 'Alpha', icon: Icons.layers_outlined),
    AppSegmentedItem(value: 1, label: 'Beta', icon: Icons.palette_outlined),
    AppSegmentedItem(value: 2, label: 'Gamma', icon: Icons.tune_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'AppSegmentedPillBar (Solid / Soft / Underline)',
        ),
        AppSegmentedPillBar<int>(
          items: _demoItems,
          selectedValue: _pillSolid,
          variant: AppPillVariant.solid,
          onValueChanged: (v) => setState(() => _pillSolid = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSegmentedPillBar<int>(
          items: _demoItems,
          selectedValue: _pillSoft,
          variant: AppPillVariant.soft,
          onValueChanged: (v) => setState(() => _pillSoft = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppSegmentedPillBar<int>(
          items: _demoItems,
          selectedValue: _pillUnderline,
          variant: AppPillVariant.underline,
          onValueChanged: (v) => setState(() => _pillUnderline = v),
        ),
        const SizedBox(height: AppSpacing.lg),
        const DeveloperSectionLabel(
          title: 'AppSegmentedCardBar & AppFormSegmentedControl',
        ),
        AppSegmentedCardBar<int>(
          items: _demoItems,
          selectedValue: _cardSeg,
          highlightSelectedIcon: true,
          expand: true,
          onValueChanged: (v) => setState(() => _cardSeg = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppFormSegmentedControl<int>(
          selectedValue: _formSeg,
          items: [
            AppSegmentedItem(
              value: 0,
              label: context.l10n.devBoardSegmentSystem,
            ),
            AppSegmentedItem(
              value: 1,
              label: context.l10n.devBoardSegmentLight,
            ),
            AppSegmentedItem(value: 2, label: context.l10n.devBoardSegmentDark),
          ],
          onValueChanged: (v) => setState(() => _formSeg = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppOptionCard & AppSlidingSelectionBar',
        ),
        Row(
          children: [
            Expanded(
              child: AppOptionCard<int>(
                value: 0,
                isSelected: _optionCard == 0,
                title: 'Standard',
                subtitle: 'Balanced speed',
                icon: Icons.bolt_outlined,
                onSelected: (v) => setState(() => _optionCard = v),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppOptionCard<int>(
                value: 1,
                isSelected: _optionCard == 1,
                title: 'Quality',
                subtitle: 'Higher detail',
                icon: Icons.high_quality_outlined,
                onSelected: (v) => setState(() => _optionCard = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          padding: const EdgeInsets.all(AppSpacing.xxs),
          decoration: BoxDecoration(
            color: colors.mutedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
            boxShadow: context.shadowControl,
          ),
          child: AppSlidingSelectionBar(
            selectedIndex: _slidingIndex,
            expand: true,
            indicatorDecorationBuilder: (ctx, _) => BoxDecoration(
              color: ctx.colors.primary,
              borderRadius: BorderRadius.circular(AppRadius.smMd),
            ),
            children: [
              for (var i = 0; i < 3; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _slidingIndex = i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xsSm,
                    ),
                    child: Center(
                      child: Text(
                        'Tab ${i + 1}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: _slidingIndex == i
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: _slidingIndex == i
                              ? colors.onPrimary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        DeveloperSectionLabel(
          title: 'AppPageStack & AppPageSideBySide',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconButton(
                icon: Icons.chevron_left_rounded,
                tooltip: context.l10n.devBoardPrevPage,
                size: 24,
                variant: AppIconButtonVariant.outlined,
                onPressed: () =>
                    setState(() => _stackIndex = (_stackIndex + 2) % 3),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.chevron_right_rounded,
                tooltip: context.l10n.devBoardNextPage,
                size: 24,
                variant: AppIconButtonVariant.outlined,
                onPressed: () =>
                    setState(() => _stackIndex = (_stackIndex + 1) % 3),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 76,
          child: AppPageStack(
            index: _stackIndex,
            itemCount: 3,
            itemBuilder: (context, index) {
              final accent = switch (index) {
                0 => colors.primary,
                1 => colors.success,
                _ => colors.warning,
              };
              return Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: context.tintSurface(
                    accent,
                    alpha: AppOpacity.tintSubtle,
                    surface: colors.cardBackground,
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: context.showSurfaceBorders
                      ? Border.all(
                          color: accent.withValues(
                            alpha: AppOpacity.borderSubtle,
                          ),
                        )
                      : null,
                ),
                child: Row(
                  children: [
                    AppBadge(
                      label: 'Page ${index + 1}',
                      shape: AppBadgeShape.pill,
                      customBackgroundColor: accent.withValues(
                        alpha: AppOpacity.tintMedium,
                      ),
                      customForegroundColor: accent,
                      animate: false,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: AppPageSideBySide(
                        index: _stackIndex,
                        child: Text(
                          context.l10n.devBoardDirectionalSlideItem(index + 1),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 节点 5：卡片、阴影容器、折叠区、设置行、键值行、复制块与空状态
class DeveloperContainersShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperContainersShowcase({super.key, required this.triggerAllEpoch});

  @override
  State<DeveloperContainersShowcase> createState() =>
      _DeveloperContainersShowcaseState();
}

class _DeveloperContainersShowcaseState
    extends State<DeveloperContainersShowcase> {
  bool _selectedCard = true;
  bool _expanded = false;
  bool _settingSwitch = true;
  bool _selectableItem = true;

  @override
  void didUpdateWidget(covariant DeveloperContainersShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _selectedCard = !_selectedCard;
        _expanded = !_expanded;
        _settingSwitch = !_settingSwitch;
        _selectableItem = !_selectableItem;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(title: 'AppCard & AppSoftContainer'),
        Row(
          children: [
            Expanded(
              child: AppCard(
                isSelected: _selectedCard,
                padding: const EdgeInsets.all(AppSpacing.md),
                onTap: () => setState(() => _selectedCard = !_selectedCard),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AppCard',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _selectedCard
                            ? colors.primary
                            : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      _selectedCard ? 'Selected' : 'Default',
                      style: TextStyle(
                        fontSize: 11,
                        color: _selectedCard
                            ? colors.primary
                            : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppSoftContainer(
                padding: const EdgeInsets.all(AppSpacing.md),
                elevation: AppSurfaceElevation.surface,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AppSoftContainer',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'Elevation.surface',
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppCollapsibleSection (21-accordion)',
        ),
        AppCollapsibleSection(
          title: context.l10n.devBoardCollapsibleTitle,
          isExpanded: _expanded,
          onExpansionChanged: (v) => setState(() => _expanded = v),
          child: const Column(
            children: [
              AppKeyValueRow(
                label: 'Seed',
                value: '1844674407',
                isMonospace: true,
                copyable: true,
              ),
              AppKeyValueRow(
                label: 'Resolution',
                value: '832 × 1216',
                isMonospace: true,
                isPrimaryHighlight: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppSettingGroup, AppSettingTile & AppNestedGroup',
        ),
        AppSettingGroup(
          padding: const EdgeInsets.all(AppSpacing.xs),
          children: [
            AppGroupedRowTile(
              title: context.l10n.devBoardGroupedSettingTitle,
              leadingIcon: Icons.tune_rounded,
              showChevron: false,
              trailing: const AppBadge(
                label: 'v2',
                variant: AppBadgeVariant.neutral,
                shape: AppBadgeShape.pill,
                animate: false,
              ),
              onTap: () {},
            ),
            AppNestedGroup(
              child: AppSettingTile.switchTile(
                title: 'AppSettingTile',
                subtitle: 'Grouped switch tile',
                value: _settingSwitch,
                onChanged: (v) => setState(() => _settingSwitch = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppResponsiveGrid & AppSelectableItemCard',
        ),
        AppResponsiveGrid(
          itemCount: 2,
          minCardWidth: 160,
          maxColumns: 2,
          spacing: AppSpacing.sm,
          itemBuilder: (index, cardWidth) => AppSelectableItemCard(
            width: cardWidth,
            title: index == 0 ? 'Selectable A' : 'Selectable B',
            subtitle: index == 0 ? 'preset.core' : 'preset.extra',
            description: 'Compact selectable item card.',
            isSelected: index == 0 ? _selectableItem : !_selectableItem,
            onTap: () => setState(() => _selectableItem = !_selectableItem),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppCopyableBox'),
        const AppCopyableBox(
          title: 'Prompt Snippet',
          icon: Icons.code_rounded,
          prefixBadge: 'UC',
          content: 'lowres, bad anatomy, worst quality',
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(title: 'AppEmptyState'),
        AppSoftContainer(
          elevation: AppSurfaceElevation.surface,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: AppEmptyState(
            icon: Icons.inbox_outlined,
            title: context.l10n.devBoardEmptyStateTitle,
            isCompact: true,
          ),
        ),
      ],
    );
  }
}
