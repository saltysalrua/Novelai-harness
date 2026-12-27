import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/m3_accent_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_color_picker_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/mobile_dock_settings_section.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 外观与界面页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)
class AppearanceSettingsDraft implements NotifiableSettingsDraft {
  AppearanceSettingsDraft(AppConfig config, {this.onChanged})
    : themeMode = config.themeMode,
      accentMode = config.accentMode,
      accentVariant = config.accentVariant,
      accentSeedColor = config.accentSeedColor,
      backgroundMode = config.backgroundMode,
      customLightBackgroundColor = config.customLightBackgroundColor,
      customDarkBackgroundColor = config.customDarkBackgroundColor,
      shadowIntensity = config.shadowIntensity,
      localePreference = config.localePreference,
      uiZoom = config.uiZoom,
      mobileDockConfig = config.mobileDockConfig,
      maxFrameRate = config.maxFrameRate;

  final VoidCallback? onChanged;

  @override
  void notifyChanged() => onChanged?.call();

  AppThemeModePreference themeMode;
  AppAccentMode accentMode;
  AppAccentVariant accentVariant;
  String? accentSeedColor;
  AppBackgroundMode backgroundMode;
  String? customLightBackgroundColor;
  String? customDarkBackgroundColor;
  AppShadowIntensity shadowIntensity;
  AppLocalePreference localePreference;
  double uiZoom;
  MobileDockConfig mobileDockConfig;
  int maxFrameRate;
}

/// 外观与界面设置页：
/// 1. 外观与显示 (主题 -> 强调色 -> 背景色 -> 语言 / 界面缩放 / 帧率上限)
/// 2. 移动端底部栏定制
class AppearanceSettingsTab extends StatefulWidget {
  final AppearanceSettingsDraft draft;

  const AppearanceSettingsTab({super.key, required this.draft});

  @override
  State<AppearanceSettingsTab> createState() => _AppearanceSettingsTabState();
}

class _AppearanceSettingsTabState extends State<AppearanceSettingsTab> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth > 984
            ? (constraints.maxWidth - 920) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        return SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(hPad, AppSpacing.lg, hPad, 76),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AppearanceSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              MobileDockSettingsSection(
                config: draft.mobileDockConfig,
                onChanged: (next) {
                  setState(() => draft.mobileDockConfig = next);
                  draft.notifyChanged();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 1. 外观与显示区块
class _AppearanceSection extends StatefulWidget {
  final AppearanceSettingsDraft draft;

  const _AppearanceSection({required this.draft});

  @override
  State<_AppearanceSection> createState() => _AppearanceSectionState();
}

class _AppearanceSectionState extends State<_AppearanceSection>
    with SettingsDraftMutateMixin<_AppearanceSection> {
  AppearanceSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.settingsSectionAppearance,
      children: [
        AppSettingTile(
          title: l10n.settingsThemeMode,
          control: AppFormSegmentedControl<AppThemeModePreference>(
            selectedValue: _draft.themeMode,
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
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.themeMode = mode),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsAccentSource,
          control: AppFormSegmentedControl<AppAccentMode>(
            selectedValue: _draft.accentMode,
            items: [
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
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.accentMode = mode),
          ),
        ),
        AppPanelReveal(
          visible: _draft.accentMode != AppAccentMode.defaultBlue,
          enableBlur: false,
          child: AppNestedGroup(
            child: Column(
              children: [
                AppPanelReveal(
                  visible: _draft.accentMode == AppAccentMode.manual,
                  enableBlur: false,
                  child: AppSettingTile(
                    title: l10n.settingsAccentSeed,
                    control: _AccentSeedSwatch(
                      color:
                          _seedColorOf(_draft.accentSeedColor) ??
                          context.colors.primary,
                      onTap: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          initialColor:
                              _seedColorOf(_draft.accentSeedColor) ??
                              context.colors.primary,
                        );
                        if (picked == null) return;
                        mutateDraft(() {
                          _draft.accentSeedColor = seedColorText(
                            picked.toARGB32(),
                          );
                          _draft.accentMode = AppAccentMode.manual;
                        });
                      },
                    ),
                  ),
                ),
                AppSettingTile(
                  title: l10n.settingsAccentVariant,
                  control: AppDropdown.simple(
                    value: _draft.accentVariant,
                    items: AppAccentVariant.values,
                    labelOf: (variant) => switch (variant) {
                      AppAccentVariant.tonalSpot => l10n.accentVariantTonalSpot,
                      AppAccentVariant.vibrant => l10n.accentVariantVibrant,
                      AppAccentVariant.expressive =>
                        l10n.accentVariantExpressive,
                      AppAccentVariant.content => l10n.accentVariantContent,
                      AppAccentVariant.neutral => l10n.accentVariantNeutral,
                      AppAccentVariant.monochrome =>
                        l10n.accentVariantMonochrome,
                      AppAccentVariant.rainbow => l10n.accentVariantRainbow,
                      AppAccentVariant.fruitSalad =>
                        l10n.accentVariantFruitSalad,
                    },
                    width: AppFormMetrics.dropdownWidth,
                    height: AppFormMetrics.controlHeight,
                    onChanged: (variant) =>
                        mutateDraft(() => _draft.accentVariant = variant),
                  ),
                ),
              ],
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsBackgroundMode,
          control: AppFormSegmentedControl<AppBackgroundMode>(
            selectedValue: _draft.backgroundMode,
            items: [
              AppSegmentedItem(
                value: AppBackgroundMode.defaultNotion,
                label: l10n.commonDefault,
              ),
              AppSegmentedItem(
                value: AppBackgroundMode.followAccent,
                label: l10n.backgroundModeFollowAccent,
              ),
              AppSegmentedItem(
                value: AppBackgroundMode.custom,
                label: l10n.commonCustom,
              ),
            ],
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.backgroundMode = mode),
          ),
        ),
        AppPanelReveal(
          visible: _draft.backgroundMode == AppBackgroundMode.custom,
          enableBlur: false,
          child: AppNestedGroup(
            child: Column(
              children: [
                AppPanelReveal(
                  visible: _draft.themeMode != AppThemeModePreference.dark,
                  enableBlur: false,
                  child: AppSettingTile(
                    title: _draft.themeMode == AppThemeModePreference.system
                        ? l10n.settingsBackgroundLightColor
                        : l10n.settingsBackgroundColor,
                    control: _BackgroundColorRow(
                      currentColor:
                          _seedColorOf(_draft.customLightBackgroundColor) ??
                          kLightBackgroundPresets.first,
                      defaultColor: kLightBackgroundPresets.first,
                      presets: kLightBackgroundPresets,
                      hasCustomValue: _draft.customLightBackgroundColor != null,
                      tooltip: l10n.settingsBackgroundLightColor,
                      resetTooltip: l10n.commonReset,
                      onSelectPreset: (color) => mutateDraft(() {
                        _draft.customLightBackgroundColor =
                            color.toARGB32() ==
                                kLightBackgroundPresets.first.toARGB32()
                            ? null
                            : seedColorText(color.toARGB32());
                      }),
                      onPickCustom: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          title: l10n.settingsBackgroundLightColor,
                          initialColor:
                              _seedColorOf(_draft.customLightBackgroundColor) ??
                              kLightBackgroundPresets.first,
                          presets: kLightBackgroundPresets,
                        );
                        if (picked == null) return;
                        mutateDraft(() {
                          _draft.customLightBackgroundColor = seedColorText(
                            picked.toARGB32(),
                          );
                        });
                      },
                      onReset: () => mutateDraft(
                        () => _draft.customLightBackgroundColor = null,
                      ),
                    ),
                  ),
                ),
                AppPanelReveal(
                  visible: _draft.themeMode != AppThemeModePreference.light,
                  enableBlur: false,
                  child: AppSettingTile(
                    title: _draft.themeMode == AppThemeModePreference.system
                        ? l10n.settingsBackgroundDarkColor
                        : l10n.settingsBackgroundColor,
                    control: _BackgroundColorRow(
                      currentColor:
                          _seedColorOf(_draft.customDarkBackgroundColor) ??
                          kDarkBackgroundPresets.first,
                      defaultColor: kDarkBackgroundPresets.first,
                      presets: kDarkBackgroundPresets,
                      hasCustomValue: _draft.customDarkBackgroundColor != null,
                      tooltip: l10n.settingsBackgroundDarkColor,
                      resetTooltip: l10n.commonReset,
                      onSelectPreset: (color) => mutateDraft(() {
                        _draft.customDarkBackgroundColor =
                            color.toARGB32() ==
                                kDarkBackgroundPresets.first.toARGB32()
                            ? null
                            : seedColorText(color.toARGB32());
                      }),
                      onPickCustom: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          title: l10n.settingsBackgroundDarkColor,
                          initialColor:
                              _seedColorOf(_draft.customDarkBackgroundColor) ??
                              kDarkBackgroundPresets.first,
                          presets: kDarkBackgroundPresets,
                        );
                        if (picked == null) return;
                        mutateDraft(() {
                          _draft.customDarkBackgroundColor = seedColorText(
                            picked.toARGB32(),
                          );
                        });
                      },
                      onReset: () => mutateDraft(
                        () => _draft.customDarkBackgroundColor = null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsShadowIntensity,
          control: AppFormSegmentedControl<AppShadowIntensity>(
            selectedValue: _draft.shadowIntensity,
            items: [
              AppSegmentedItem(
                value: AppShadowIntensity.off,
                label: l10n.commonOff,
              ),
              AppSegmentedItem(
                value: AppShadowIntensity.subtle,
                label: l10n.shadowIntensitySubtle,
              ),
              AppSegmentedItem(
                value: AppShadowIntensity.elevated,
                label: l10n.shadowIntensityElevated,
              ),
            ],
            onValueChanged: (intensity) =>
                mutateDraft(() => _draft.shadowIntensity = intensity),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLanguage,
          control: AppDropdown.simple(
            value: _draft.localePreference,
            items: AppLocalePreference.values,
            labelOf: (locale) => switch (locale) {
              AppLocalePreference.system => l10n.themeModeSystem,
              AppLocalePreference.zh => l10n.localeChinese,
              AppLocalePreference.en => l10n.localeEnglish,
            },
            width: AppFormMetrics.dropdownWidth,
            height: AppFormMetrics.controlHeight,
            onChanged: (locale) =>
                mutateDraft(() => _draft.localePreference = locale),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsUiZoom,
          control: AppDropdown<double>.simple(
            value: _draft.uiZoom,
            items: const [0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75],
            labelOf: (zoom) => '${(zoom * 100).round()}%',
            width: AppFormMetrics.dropdownWidth,
            height: AppFormMetrics.controlHeight,
            onChanged: (zoom) => mutateDraft(() => _draft.uiZoom = zoom),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsFrameRateLimit,
          control: AppDropdown<int>.simple(
            value: kSupportedMaxFrameRates.contains(_draft.maxFrameRate)
                ? _draft.maxFrameRate
                : 0,
            items: kSupportedMaxFrameRates,
            labelOf: (fps) => fps <= 0
                ? l10n.frameRateUnlimited
                : l10n.frameRateFpsOption(fps),
            width: AppFormMetrics.dropdownWidth,
            height: AppFormMetrics.controlHeight,
            onChanged: (fps) => mutateDraft(() => _draft.maxFrameRate = fps),
          ),
        ),
      ],
    );
  }
}

/// 存储文本 (#RRGGBB) → Color；null/非法返回 null
Color? _seedColorOf(String? text) {
  final argb = parseSeedColorText(text);
  return argb == null ? null : Color(argb);
}

/// 种子色色块控件 (点击打开取色器)
class _AccentSeedSwatch extends StatelessWidget {
  final Color color;
  final VoidCallback onTap;
  final String? tooltip;

  const _AccentSeedSwatch({
    required this.color,
    required this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: tooltip ?? context.l10n.settingsAccentSeed,
      child: AppHoverLift(
        lift: -1.5,
        cursor: SystemMouseCursors.click,
        child: AppTactilePressable(
          tier: AppTactileTier.micro,
          onTap: onTap,
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          semanticButton: true,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            width: AppFormMetrics.controlHeight,
            height: AppFormMetrics.controlHeight,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.borderDefault),
            ),
            child: Align(
              alignment: Alignment.bottomRight,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: colors.borderDefault),
                ),
                child: Icon(
                  Icons.colorize,
                  size: 10,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义背景色行控件：精选预设小色块 + 自定义取色器色块 + 恢复默认按钮
class _BackgroundColorRow extends StatelessWidget {
  final Color currentColor;
  final Color defaultColor;
  final List<Color> presets;
  final bool hasCustomValue;
  final String tooltip;
  final String resetTooltip;
  final ValueChanged<Color> onSelectPreset;
  final VoidCallback onPickCustom;
  final VoidCallback onReset;

  const _BackgroundColorRow({
    required this.currentColor,
    required this.defaultColor,
    required this.presets,
    required this.hasCustomValue,
    required this.tooltip,
    required this.resetTooltip,
    required this.onSelectPreset,
    required this.onPickCustom,
    required this.onReset,
  });

  Widget _buildPresetSwatch(BuildContext context, Color preset) {
    final colors = context.colors;
    final hex = seedColorText(preset.toARGB32());
    final isSelected = currentColor.toARGB32() == preset.toARGB32();
    return Tooltip(
      message: hex,
      child: AppHoverLift(
        lift: -1.5,
        cursor: SystemMouseCursors.click,
        child: AppTactilePressable(
          tier: AppTactileTier.micro,
          onTap: () => onSelectPreset(preset),
          focusBorderRadius: BorderRadius.circular(AppRadius.sm),
          semanticLabel: '$tooltip $hex',
          semanticButton: true,
          semanticSelected: isSelected,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: preset,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(
                color: isSelected ? colors.primary : colors.borderDefault,
                width: isSelected ? 2.0 : 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        for (final preset in presets) _buildPresetSwatch(context, preset),
        const SizedBox(width: 2),
        _AccentSeedSwatch(
          color: currentColor,
          tooltip: tooltip,
          onTap: onPickCustom,
        ),
        if (hasCustomValue &&
            currentColor.toARGB32() != defaultColor.toARGB32())
          AppIconButton(
            icon: Icons.refresh_rounded,
            size: AppFormMetrics.controlHeight,
            iconSize: 16,
            radius: AppRadius.md,
            variant: AppIconButtonVariant.ghost,
            tooltip: resetTooltip,
            onPressed: onReset,
          ),
      ],
    );
  }
}
