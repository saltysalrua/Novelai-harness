import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_preferences.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_color_picker_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_logo.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/onboarding/widgets/onboarding_step_rail.dart';

/// 第 1 步：欢迎与外观/语言实时预览（纯展示组件，回调驱动）。
class OnboardingWelcomeStep extends StatelessWidget {
  final AppLocalePreference localePreference;
  final AppThemeModePreference themeMode;
  final AppAccentMode accentMode;
  final String? accentSeedColor;
  final ValueChanged<AppLocalePreference> onLocaleChanged;
  final ValueChanged<AppThemeModePreference> onThemeModeChanged;
  final ValueChanged<AppAccentMode> onAccentModeChanged;
  final ValueChanged<String> onAccentSeedColorChanged;

  const OnboardingWelcomeStep({
    super.key,
    required this.localePreference,
    required this.themeMode,
    required this.accentMode,
    required this.accentSeedColor,
    required this.onLocaleChanged,
    required this.onThemeModeChanged,
    required this.onAccentModeChanged,
    required this.onAccentSeedColorChanged,
  });

  Color _resolvedSeedColor(BuildContext context) {
    final argb = parseSeedColorText(accentSeedColor);
    if (argb != null) return Color(argb);
    return context.colors.primary;
  }

  Future<void> _pickSeedColor(BuildContext context) async {
    final picked = await AppColorPickerDialog.show(
      context,
      initialColor: _resolvedSeedColor(context),
      title: context.l10n.settingsAccentSeed,
    );
    if (picked == null) return;
    final text = seedColorText(picked.toARGB32());
    if (text != null) {
      onAccentSeedColorChanged(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OnboardingStepHeader(
          title: l10n.onboardingWelcomeTitle,
          subtitle: l10n.onboardingWelcomeSubtitle,
        ),
        const SizedBox(height: AppSpacing.xl),
        AppSettingGroup(
          children: [
            AppSettingTile(
              title: l10n.settingsLanguage,
              control: AppFormSegmentedControl<AppLocalePreference>(
                selectedValue: localePreference,
                items: [
                  AppSegmentedItem(
                    value: AppLocalePreference.system,
                    label: l10n.themeModeSystem,
                  ),
                  AppSegmentedItem(
                    value: AppLocalePreference.zh,
                    label: l10n.localeChinese,
                  ),
                  AppSegmentedItem(
                    value: AppLocalePreference.en,
                    label: l10n.localeEnglish,
                  ),
                ],
                onValueChanged: onLocaleChanged,
              ),
            ),
            AppSettingTile(
              title: l10n.settingsThemeMode,
              control: AppFormSegmentedControl<AppThemeModePreference>(
                selectedValue: themeMode,
                items: [
                  AppSegmentedItem(
                    value: AppThemeModePreference.system,
                    label: l10n.themeModeSystem,
                  ),
                  AppSegmentedItem(
                    value: AppThemeModePreference.light,
                    label: l10n.themeModeLight,
                  ),
                  AppSegmentedItem(
                    value: AppThemeModePreference.dark,
                    label: l10n.themeModeDark,
                  ),
                ],
                onValueChanged: onThemeModeChanged,
              ),
            ),
            AppSettingTile(
              title: l10n.settingsAccentSource,
              control: Builder(
                builder: (tileContext) {
                  final stacked = AppFormStackedScope.isStacked(tileContext);
                  return AppFormSegmentedControl<AppAccentMode>(
                    selectedValue: accentMode,
                    expand: stacked,
                    itemPadding: stacked
                        ? const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                            vertical: AppSpacing.xs,
                          )
                        : null,
                    items: [
                      AppSegmentedItem(
                        value: AppAccentMode.system,
                        label: l10n.accentModeSystem,
                      ),
                      AppSegmentedItem(
                        value: AppAccentMode.defaultBlue,
                        label: l10n.accentModeDefault,
                      ),
                      AppSegmentedItem(
                        value: AppAccentMode.adaptive,
                        label: l10n.accentModeAdaptive,
                      ),
                      AppSegmentedItem(
                        value: AppAccentMode.manual,
                        label: l10n.accentModeManual,
                      ),
                    ],
                    onValueChanged: onAccentModeChanged,
                  );
                },
              ),
            ),
            AppPanelReveal(
              visible: accentMode == AppAccentMode.manual,
              enableBlur: false,
              child: AppSettingTile(
                title: l10n.settingsAccentSeed,
                keepInline: true,
                control: _SeedColorTrigger(
                  color: _resolvedSeedColor(context),
                  hexLabel:
                      accentSeedColor ??
                      seedColorText(colors.primary.toARGB32()) ??
                      '',
                  onTap: () => _pickSeedColor(context),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const _ThemeLivePreviewCard(),
      ],
    );
  }
}

/// 可互动的主题实时预览沙盒：
/// 集中展示色阶层级、分段胶囊、数值滑块、弹簧开关、进度条、标签语义色、对话气泡与按钮体系。
class _ThemeLivePreviewCard extends StatefulWidget {
  const _ThemeLivePreviewCard();

  @override
  State<_ThemeLivePreviewCard> createState() => _ThemeLivePreviewCardState();
}

class _ThemeLivePreviewCardState extends State<_ThemeLivePreviewCard> {
  int _selectedMode = 0;
  int _previewSteps = 28;
  bool _previewToggle = true;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    final paletteSwatches = <Color>[
      colors.primary,
      colors.primaryTint,
      colors.canvasBackground,
      colors.elevatedBackground,
      colors.mutedBackground,
    ];

    final controlsPanel = AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: colors.cardBackground,
      elevation: AppSurfaceElevation.control,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSegmentedPillBar<int>(
            selectedValue: _selectedMode,
            variant: AppPillVariant.solid,
            expand: true,
            items: [
              AppSegmentedItem(value: 0, label: l10n.inpaintModeFocus),
              AppSegmentedItem(value: 1, label: l10n.inpaintModeStandard),
              AppSegmentedItem(value: 2, label: l10n.inpaintModeAiEdit),
            ],
            onValueChanged: (v) => setState(() => _selectedMode = v),
          ),
          const SizedBox(height: AppSpacing.md),
          AppNumberSlider.integer(
            title: l10n.paramsSteps,
            value: _previewSteps,
            min: 1,
            max: 50,
            onChanged: (v) => setState(() => _previewSteps = v),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppProgressBar(value: _previewSteps / 50.0, height: 5),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.settingsStreamPreviewTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppSwitch(
                value: _previewToggle,
                onChanged: (v) => setState(() => _previewToggle = v),
              ),
            ],
          ),
        ],
      ),
    );

    final surfacePanel = AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.md),
      backgroundColor: colors.cardBackground,
      elevation: AppSurfaceElevation.control,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.xsSm,
            runSpacing: AppSpacing.xsSm,
            children: [
              _TagSemanticPill(
                label: l10n.tagCatArtist,
                color: colors.tagArtist,
              ),
              _TagSemanticPill(
                label: l10n.tagCatCharacter,
                color: colors.tagCharacter,
              ),
              _TagSemanticPill(
                label: l10n.tagCatCopyright,
                color: colors.tagCopyright,
              ),
              _TagSemanticPill(label: l10n.tagCatMeta, color: colors.tagMeta),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.primaryTint,
                borderRadius: BorderRadius.circular(AppRadius.bubble),
              ),
              child: Text(
                '1girl, sunlit_atelier, soft_shading',
                style: AppTheme.monoStyle(
                  fontSize: 11.5,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.borderSubtle, width: 1),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  size: 14,
                  color: colors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    '832 × 1216 · $_previewSteps · ${l10n.opusFree}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xsSm,
            runSpacing: AppSpacing.xsSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppActionButton(
                label: l10n.onboardingPreviewAction,
                icon: Icons.auto_awesome_rounded,
                variant: AppActionButtonVariant.primary,
                onPressed: () {},
              ),
              AppActionButton(
                label: l10n.generateImage,
                icon: Icons.brush_outlined,
                variant: AppActionButtonVariant.tonal,
                onPressed: () {},
              ),
              AppActionButton(
                label: l10n.onboardingStepLlm,
                icon: Icons.smart_toy_outlined,
                variant: AppActionButtonVariant.outlined,
                onPressed: () {},
              ),
            ],
          ),
        ],
      ),
    );

    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.lg),
      elevation: AppSurfaceElevation.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xsSm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppLogo(size: 24),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    l10n.onboardingPreviewTitle,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < paletteSwatches.length; i++) ...[
                    if (i > 0) const SizedBox(width: AppSpacing.xs),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: paletteSwatches[i],
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        border: Border.all(
                          color: colors.borderDefault,
                          width: 1,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: AppSpacing.sm),
                  AppBadge.pill(
                    label: l10n.onboardingPreviewBadge,
                    variant: AppBadgeVariant.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppBadge.pill(
                    label: l10n.opusFree,
                    variant: AppBadgeVariant.success,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 560) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: controlsPanel),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: surfacePanel),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  controlsPanel,
                  const SizedBox(height: AppSpacing.md),
                  surfacePanel,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TagSemanticPill extends StatelessWidget {
  final String label;
  final Color color;

  const _TagSemanticPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return AppBadge(
      label: label,
      animate: false,
      customForegroundColor: color,
      customBackgroundColor: color.withValues(alpha: AppOpacity.tintMedium),
      customBorderColor: color.withValues(alpha: AppOpacity.borderSubtle),
    );
  }
}

class _SeedColorTrigger extends StatelessWidget {
  final Color color;
  final String hexLabel;
  final VoidCallback onTap;

  const _SeedColorTrigger({
    required this.color,
    required this.hexLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactilePressable(
      onTap: onTap,
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.smMd,
          vertical: AppSpacing.xsSm,
        ),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderDefault, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: colors.borderDefault, width: 1),
              ),
            ),
            if (hexLabel.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Text(
                hexLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
