import 'dart:async' show Timer, unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/core/network/http_proxy_resolver.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/network/app_network_proxy_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/app_ui_zoom_controller.dart';
import 'package:novelai_harness/ui/core/theme/m3_accent_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_color_picker_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/mobile_dock_settings_section.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 外观与界面设置页内子分段
enum AppearanceSettingsSegment { general, mobileDock }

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
      showSurfaceBorders = config.showSurfaceBorders,
      enableGlassEffect = config.enableGlassEffect,
      localePreference = config.localePreference,
      uiZoom = config.uiZoom,
      mobileDockConfig = config.mobileDockConfig,
      maxFrameRate = config.maxFrameRate,
      reduceMotion = config.reduceMotion,
      disableHaptics = config.disableHaptics,
      proxyMode = config.proxyMode,
      customProxyController = TextEditingController(
        text: config.customProxyUrl,
      ) {
    customProxyController.addListener(notifyChanged);
  }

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
  bool showSurfaceBorders;
  bool enableGlassEffect;
  AppLocalePreference localePreference;
  double uiZoom;
  MobileDockConfig mobileDockConfig;
  int maxFrameRate;
  bool reduceMotion;
  bool disableHaptics;
  AppProxyMode proxyMode;
  final TextEditingController customProxyController;

  ProxyEndpointError? get customProxyError {
    if (proxyMode != AppProxyMode.custom) return null;
    final parsed = parseHttpProxyEndpoint(customProxyController.text);
    return parsed.error;
  }

  void dispose() {
    customProxyController.removeListener(notifyChanged);
    customProxyController.dispose();
  }

  static String? proxyErrorTextOf(
    BuildContext context,
    ProxyEndpointError? error,
  ) {
    if (error == null) return null;
    final l10n = context.l10n;
    return switch (error) {
      ProxyEndpointError.empty => l10n.settingsProxyErrorEmpty,
      ProxyEndpointError.unsupportedScheme =>
        l10n.settingsProxyErrorUnsupportedScheme,
      ProxyEndpointError.invalidPort => l10n.settingsProxyErrorInvalidPort,
      ProxyEndpointError.invalidFormat => l10n.settingsProxyErrorInvalidFormat,
    };
  }
}

/// 外观与界面设置页：
/// - 外观与显示：拆分为「外观」「显示与语言」「配色与背景」三张精巧小分组
/// - 移动端底部栏：独立子分段，拆分为「行为与预览」「图标排序」
class AppearanceSettingsTab extends StatefulWidget {
  final AppearanceSettingsDraft draft;
  final AppearanceSettingsSegment initialSegment;
  final ValueNotifier<AppearanceSettingsSegment>? segmentNotifier;
  final bool showSegmentBar;

  const AppearanceSettingsTab({
    super.key,
    required this.draft,
    this.initialSegment = AppearanceSettingsSegment.general,
    this.segmentNotifier,
    this.showSegmentBar = true,
  });

  static List<AppSegmentedItem<AppearanceSettingsSegment>> buildSegmentItems(
    AppLocalizations l10n,
  ) => [
    AppSegmentedItem(
      value: AppearanceSettingsSegment.general,
      icon: Icons.palette_outlined,
      label: l10n.settingsSectionAppearanceOverview,
    ),
    AppSegmentedItem(
      value: AppearanceSettingsSegment.mobileDock,
      icon: Icons.dock_outlined,
      label: l10n.settingsSectionMobileDock,
    ),
  ];

  @override
  State<AppearanceSettingsTab> createState() => _AppearanceSettingsTabState();
}

class _AppearanceSettingsTabState extends State<AppearanceSettingsTab>
    with
        SettingsSegmentStateMixin<
          AppearanceSettingsTab,
          AppearanceSettingsSegment
        > {
  late final SmoothWheelScrollController _generalScrollController =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _dockScrollController =
      SmoothWheelScrollController();
  late final ValueNotifier<AppThemeModePreference> _themeModeNotifier =
      ValueNotifier<AppThemeModePreference>(widget.draft.themeMode);

  @override
  AppearanceSettingsSegment get initialSegment => widget.initialSegment;

  @override
  ValueNotifier<AppearanceSettingsSegment>? get segmentNotifier =>
      widget.segmentNotifier;

  @override
  void didUpdateWidget(covariant AppearanceSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.draft, widget.draft) ||
        _themeModeNotifier.value != widget.draft.themeMode) {
      _themeModeNotifier.value = widget.draft.themeMode;
    }
  }

  @override
  void dispose() {
    _themeModeNotifier.dispose();
    _generalScrollController.dispose();
    _dockScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final draft = widget.draft;
    return SettingsSegmentedTabScaffold<AppearanceSettingsSegment>(
      showSegmentBar: widget.showSegmentBar,
      items: AppearanceSettingsTab.buildSegmentItems(l10n),
      selectedValue: activeSegment,
      onValueChanged: selectSegment,
      itemCount: AppearanceSettingsSegment.values.length,
      itemBuilder: (context, index, hPad, topPad) =>
          switch (AppearanceSettingsSegment.values[index]) {
            AppearanceSettingsSegment.general => SingleChildScrollView(
              controller: _generalScrollController,
              padding: EdgeInsets.fromLTRB(
                hPad,
                topPad,
                hPad,
                SettingsPageMetrics.bottomScrollPadding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsResponsiveTwoColumn(
                    left: _ThemeAndSurfaceSection(
                      draft: draft,
                      onThemeModeChanged: (mode) =>
                          _themeModeNotifier.value = mode,
                    ),
                    right: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DisplayAndLanguageSection(draft: draft),
                        const SizedBox(height: AppSpacing.lg),
                        _NetworkProxySection(draft: draft),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _ColorAndBackgroundSection(
                    draft: draft,
                    themeModeListenable: _themeModeNotifier,
                  ),
                ],
              ),
            ),
            AppearanceSettingsSegment.mobileDock => SingleChildScrollView(
              controller: _dockScrollController,
              padding: EdgeInsets.fromLTRB(
                hPad,
                topPad,
                hPad,
                SettingsPageMetrics.bottomScrollPadding,
              ),
              child: MobileDockSettingsSection(
                config: draft.mobileDockConfig,
                onChanged: (next) {
                  setState(() => draft.mobileDockConfig = next);
                  draft.notifyChanged();
                },
              ),
            ),
          },
    );
  }
}

/// 1A. 外观基础分组（主题模式 + 界面阴影，宽屏与显示语言双列对称）
class _ThemeAndSurfaceSection extends StatefulWidget {
  final AppearanceSettingsDraft draft;
  final ValueChanged<AppThemeModePreference> onThemeModeChanged;

  const _ThemeAndSurfaceSection({
    required this.draft,
    required this.onThemeModeChanged,
  });

  @override
  State<_ThemeAndSurfaceSection> createState() =>
      _ThemeAndSurfaceSectionState();
}

class _ThemeAndSurfaceSectionState extends State<_ThemeAndSurfaceSection>
    with SettingsDraftMutateMixin<_ThemeAndSurfaceSection> {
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
            onValueChanged: (mode) {
              mutateDraft(() => _draft.themeMode = mode);
              widget.onThemeModeChanged(mode);
            },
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
        AppSettingTile.switchTile(
          title: l10n.settingsSurfaceBorders,
          value: _draft.showSurfaceBorders,
          onChanged: (value) =>
              mutateDraft(() => _draft.showSurfaceBorders = value),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsGlassEffect,
          value: _draft.enableGlassEffect,
          onChanged: (value) =>
              mutateDraft(() => _draft.enableGlassEffect = value),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsReduceMotion,
          value: _draft.reduceMotion,
          onChanged: (value) => mutateDraft(() => _draft.reduceMotion = value),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsDisableHaptics,
          value: _draft.disableHaptics,
          onChanged: (value) =>
              mutateDraft(() => _draft.disableHaptics = value),
        ),
      ],
    );
  }
}

/// 2. 配色与背景分组（强调色 + 背景色及其按需展开子项）
class _ColorAndBackgroundSection extends StatefulWidget {
  final AppearanceSettingsDraft draft;
  final ValueListenable<AppThemeModePreference> themeModeListenable;

  const _ColorAndBackgroundSection({
    required this.draft,
    required this.themeModeListenable,
  });

  @override
  State<_ColorAndBackgroundSection> createState() =>
      _ColorAndBackgroundSectionState();
}

class _ColorAndBackgroundSectionState extends State<_ColorAndBackgroundSection>
    with SettingsDraftMutateMixin<_ColorAndBackgroundSection> {
  AppearanceSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.settingsSectionColorsAndBackground,
      children: [
        AppSettingTile(
          title: l10n.settingsAccentSource,
          control: AppFormSegmentedControl<AppAccentMode>(
            selectedValue: _draft.accentMode,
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
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.accentMode = mode),
          ),
        ),
        AppPanelReveal(
          visible: _draft.accentMode != AppAccentMode.defaultBlue,
          enableBlur: false,
          child: AppNestedGroup(
            child: Column(
              spacing: AppSpacing.xs,
              children: [
                AppPanelReveal(
                  visible: _draft.accentMode == AppAccentMode.manual,
                  enableBlur: false,
                  child: AppSettingTile(
                    title: l10n.settingsAccentSeed,
                    keepInline: true,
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
                AppDropdownRowTile.simple(
                  title: l10n.settingsAccentVariant,
                  value: _draft.accentVariant,
                  valueMonospace: false,
                  items: AppAccentVariant.values,
                  labelOf: (variant) => switch (variant) {
                    AppAccentVariant.tonalSpot => l10n.accentVariantTonalSpot,
                    AppAccentVariant.vibrant => l10n.accentVariantVibrant,
                    AppAccentVariant.expressive => l10n.accentVariantExpressive,
                    AppAccentVariant.content => l10n.accentVariantContent,
                    AppAccentVariant.neutral => l10n.accentVariantNeutral,
                    AppAccentVariant.monochrome => l10n.accentVariantMonochrome,
                    AppAccentVariant.rainbow => l10n.accentVariantRainbow,
                    AppAccentVariant.fruitSalad => l10n.accentVariantFruitSalad,
                  },
                  onChanged: (variant) =>
                      mutateDraft(() => _draft.accentVariant = variant),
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
                value: AppBackgroundMode.followAccent,
                label: l10n.backgroundModeFollowAccent,
              ),
              AppSegmentedItem(
                value: AppBackgroundMode.defaultNotion,
                label: l10n.backgroundModeClassic,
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
            child: ValueListenableBuilder<AppThemeModePreference>(
              valueListenable: widget.themeModeListenable,
              builder: (context, themeMode, _) => Column(
                spacing: AppSpacing.xs,
                children: [
                  AppPanelReveal(
                    visible: themeMode != AppThemeModePreference.dark,
                    enableBlur: false,
                    child: AppSettingTile(
                      title: themeMode == AppThemeModePreference.system
                          ? l10n.settingsBackgroundLightColor
                          : l10n.settingsBackgroundColor,
                      control: _BackgroundColorRow(
                        currentColor:
                            _seedColorOf(_draft.customLightBackgroundColor) ??
                            kLightBackgroundPresets.first,
                        defaultColor: kLightBackgroundPresets.first,
                        presets: kLightBackgroundPresets,
                        hasCustomValue:
                            _draft.customLightBackgroundColor != null,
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
                                _seedColorOf(
                                  _draft.customLightBackgroundColor,
                                ) ??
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
                    visible: themeMode != AppThemeModePreference.light,
                    enableBlur: false,
                    child: AppSettingTile(
                      title: themeMode == AppThemeModePreference.system
                          ? l10n.settingsBackgroundDarkColor
                          : l10n.settingsBackgroundColor,
                      control: _BackgroundColorRow(
                        currentColor:
                            _seedColorOf(_draft.customDarkBackgroundColor) ??
                            kDarkBackgroundPresets.first,
                        defaultColor: kDarkBackgroundPresets.first,
                        presets: kDarkBackgroundPresets,
                        hasCustomValue:
                            _draft.customDarkBackgroundColor != null,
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
                                _seedColorOf(
                                  _draft.customDarkBackgroundColor,
                                ) ??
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
        ),
      ],
    );
  }
}

/// 2. 显示与语言区块（整行无框下拉选择器，与绘画页「模型与采样器」同款）
class _DisplayAndLanguageSection extends StatefulWidget {
  final AppearanceSettingsDraft draft;

  const _DisplayAndLanguageSection({required this.draft});

  @override
  State<_DisplayAndLanguageSection> createState() =>
      _DisplayAndLanguageSectionState();
}

class _DisplayAndLanguageSectionState extends State<_DisplayAndLanguageSection>
    with SettingsDraftMutateMixin<_DisplayAndLanguageSection> {
  AppearanceSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isDesktop = context.isDesktopPlatform;
    final isMac = context.isMacPlatform;
    const presetZooms = <double>[0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75];
    final uiZoomRow = ValueListenableBuilder<double>(
      valueListenable: AppUiZoomController.instance.zoom,
      builder: (context, _, _) {
        final currentZoom = _draft.uiZoom;
        double? matchedPreset;
        for (final preset in presetZooms) {
          if ((preset - currentZoom).abs() < 0.001) {
            matchedPreset = preset;
            break;
          }
        }
        final effectiveZoom = matchedPreset ?? currentZoom;
        final zoomItems = matchedPreset != null
            ? presetZooms
            : (<double>[...presetZooms, effectiveZoom]..sort());
        final tile = AppDropdownRowTile<double>.simple(
          title: l10n.settingsUiZoom,
          value: effectiveZoom,
          items: zoomItems,
          labelOf: (zoom) => '${(zoom * 100).round()}%',
          onChanged: (zoom) => mutateDraft(() => _draft.uiZoom = zoom),
        );
        if (!isDesktop) return tile;
        return AppTooltip(
          message: l10n.settingsUiZoomShortcutTooltip(
            isMac ? '⌘=' : 'Ctrl+=',
            isMac ? '⌘-' : 'Ctrl+-',
            isMac ? '⌘0' : 'Ctrl+0',
          ),
          child: tile,
        );
      },
    );
    return AppSettingGroup(
      title: l10n.settingsSectionDisplay,
      children: [
        AppDropdownRowTile<AppLocalePreference>.simple(
          title: l10n.settingsLanguage,
          value: _draft.localePreference,
          valueMonospace: false,
          items: AppLocalePreference.values,
          labelOf: (locale) => switch (locale) {
            AppLocalePreference.system => l10n.themeModeSystem,
            AppLocalePreference.zh => l10n.localeChinese,
            AppLocalePreference.en => l10n.localeEnglish,
          },
          onChanged: (locale) =>
              mutateDraft(() => _draft.localePreference = locale),
        ),
        uiZoomRow,
        AppDropdownRowTile<int>.simple(
          title: l10n.settingsFrameRateLimit,
          value: kSupportedMaxFrameRates.contains(_draft.maxFrameRate)
              ? _draft.maxFrameRate
              : 0,
          items: kSupportedMaxFrameRates,
          labelOf: (fps) =>
              fps <= 0 ? l10n.frameRateUnlimited : l10n.frameRateFpsOption(fps),
          onChanged: (fps) => mutateDraft(() => _draft.maxFrameRate = fps),
        ),
      ],
    );
  }
}

/// 3. 网络代理分组（默认跟随系统代理，兼容 Clash / Mihomo / v2rayN 等系统代理模式）
class _NetworkProxySection extends StatefulWidget {
  final AppearanceSettingsDraft draft;

  const _NetworkProxySection({required this.draft});

  @override
  State<_NetworkProxySection> createState() => _NetworkProxySectionState();
}

class _NetworkProxySectionState extends State<_NetworkProxySection>
    with SettingsDraftMutateMixin<_NetworkProxySection> {
  AppearanceSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  bool _refreshing = false;
  bool _refreshSucceeded = false;
  Timer? _refreshSuccessTimer;

  @override
  void initState() {
    super.initState();
    unawaited(AppNetworkProxyController.instance.refreshSystemProxy());
  }

  @override
  void dispose() {
    _refreshSuccessTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleRefreshSystemProxy() async {
    if (_refreshing) return;
    _refreshSuccessTimer?.cancel();
    setState(() {
      _refreshing = true;
      _refreshSucceeded = false;
    });
    var succeeded = false;
    try {
      await AppNetworkProxyController.instance.refreshSystemProxy(force: true);
      succeeded = true;
    } finally {
      if (mounted) {
        setState(() {
          _refreshing = false;
          _refreshSucceeded = succeeded;
        });
        if (succeeded) {
          _refreshSuccessTimer = Timer(const Duration(milliseconds: 1200), () {
            if (mounted) {
              setState(() => _refreshSucceeded = false);
            }
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return AppSettingGroup(
      title: l10n.settingsSectionNetworkProxy,
      children: [
        AppSettingTile(
          title: l10n.settingsProxyMode,
          control: AppFormSegmentedControl<AppProxyMode>(
            selectedValue: _draft.proxyMode,
            items: [
              AppSegmentedItem(
                value: AppProxyMode.system,
                label: l10n.themeModeSystem,
              ),
              AppSegmentedItem(
                value: AppProxyMode.direct,
                label: l10n.proxyModeDirect,
              ),
              AppSegmentedItem(
                value: AppProxyMode.custom,
                label: l10n.commonCustom,
              ),
            ],
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.proxyMode = mode),
          ),
        ),
        AppPanelReveal(
          visible: _draft.proxyMode == AppProxyMode.system,
          enableBlur: false,
          child: AppNestedGroup(
            child: ValueListenableBuilder<NetworkProxyStatus>(
              valueListenable: AppNetworkProxyController.instance.status,
              builder: (context, proxyStatus, _) {
                final activeAddress = proxyStatus.activeSystemAddress;
                final socksOnlyAddress = proxyStatus.socksOnlyAddress;
                final String statusText;
                final Color statusColor;
                final bool useMonospace;
                if (activeAddress != null) {
                  statusText = activeAddress;
                  statusColor = colors.textPrimary;
                  useMonospace = true;
                } else if (proxyStatus.hasOnlySocksProxy &&
                    socksOnlyAddress != null) {
                  statusText = l10n.settingsProxySystemSocksOnly(
                    socksOnlyAddress,
                  );
                  statusColor = colors.warning;
                  useMonospace = false;
                } else {
                  statusText = l10n.settingsProxySystemNotDetected;
                  statusColor = colors.textMuted;
                  useMonospace = false;
                }
                return AppSettingTile(
                  title: l10n.settingsProxySystemStatus,
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: AppTooltip(
                          message: statusText,
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: useMonospace
                                  ? AppTheme.monoFontFamily
                                  : null,
                              fontFamilyFallback: useMonospace
                                  ? AppTheme.monoFontFamilyFallback
                                  : null,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      AppAsyncIconButton(
                        icon: Icons.refresh_rounded,
                        size: AppFormMetrics.controlHeight,
                        iconSize: 16,
                        radius: AppRadius.md,
                        variant: AppIconButtonVariant.ghost,
                        tooltip: l10n.settingsProxyRefreshTooltip,
                        isLoading: _refreshing,
                        isSuccess: _refreshSucceeded,
                        onPressed: _refreshing
                            ? null
                            : _handleRefreshSystemProxy,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        AppPanelReveal(
          visible: _draft.proxyMode == AppProxyMode.custom,
          enableBlur: false,
          child: AppNestedGroup(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _draft.customProxyController,
              builder: (context, value, _) {
                final rawText = value.text.trim();
                final inlineError = rawText.isEmpty
                    ? null
                    : AppearanceSettingsDraft.proxyErrorTextOf(
                        context,
                        parseHttpProxyEndpoint(rawText).error,
                      );
                return AppSettingTile(
                  title: l10n.settingsProxyCustomAddress,
                  control: AppTextField(
                    controller: _draft.customProxyController,
                    hintText: 'http://127.0.0.1:7897',
                    monospace: true,
                    width: AppFormMetrics.fieldWidth,
                    errorText: inlineError,
                    errorMaxLines: 2,
                  ),
                );
              },
            ),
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
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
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
                padding: const EdgeInsets.all(AppSpacing.xxs),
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
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: hex ?? '',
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
    final stacked = AppFormStackedScope.isStacked(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: stacked ? WrapAlignment.start : WrapAlignment.end,
      children: [
        for (final preset in presets) _buildPresetSwatch(context, preset),
        const SizedBox(width: AppSpacing.xxs),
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
