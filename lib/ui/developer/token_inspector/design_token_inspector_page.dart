import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';

part 'token_inspector_catalogs.dart';
part 'token_inspector_color_shadow_sections.dart';
part 'token_inspector_scale_motion_sections.dart';
part 'token_inspector_widgets.dart';

/// Live Design Token & Theme Inspector page showing all 27 `AppColorsExtension`
/// tokens, WCAG 2.1 contrast ratios, live `shadowScale` / `surfaceBorder`
/// previews, typography samples, and visual `AppSpacing` / `AppRadius` /
/// `AppOpacity` rulers.
class DesignTokenInspectorPage extends StatefulWidget {
  final Future<void> Function()? onCloseWindow;

  const DesignTokenInspectorPage({super.key, this.onCloseWindow});

  static Future<void> show(
    BuildContext context, {
    Future<void> Function()? onCloseWindow,
  }) {
    return showAppModalPage<void>(
      context: context,
      builder: (_) => DesignTokenInspectorPage(onCloseWindow: onCloseWindow),
    );
  }

  @override
  State<DesignTokenInspectorPage> createState() =>
      _DesignTokenInspectorPageState();
}

enum _InspectorTab { all, colors, shadowsGlass, typographyScales, motion }

class _DesignTokenInspectorPageState extends State<DesignTokenInspectorPage> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();
  _InspectorTab _activeTab = _InspectorTab.all;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _scrollController.dispose();
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
      return true;
    }
    return false;
  }

  void _onCopyToken(String value) => unawaited(_copyTokenValue(value));

  Future<void> _copyTokenValue(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (!mounted) return;
      AppHaptics.light();
      showAppToast(
        context,
        message: context.l10n.aboutTokenCopied(value),
        tone: AppToastTone.success,
      );
    } catch (error, stackTrace) {
      DiagnosticLogger.logError(
        scope: 'DesignTokenInspectorPage',
        operation: 'copyTokenValue',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _cycleThemeModeOverride() {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.themeModeOverride;
    notifier.value = switch (notifier.value) {
      null => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => null,
      ThemeMode.system => null,
    };
  }

  void _cycleShadowScaleOverride() {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.shadowScaleOverride;
    final current = notifier.value;
    notifier.value = switch (current) {
      null => 0.0,
      <= 0.0 => 1.0,
      < 1.5 => 1.75,
      _ => null,
    };
  }

  void _toggleGlassEffectOverride(BuildContext context) {
    AppHaptics.selection();
    final notifier = AppDeveloperDebugController.instance.glassEffectOverride;
    notifier.value = !context.isGlassEffectEnabled;
  }

  void _toggleSurfaceBordersOverride(BuildContext context) {
    AppHaptics.selection();
    final notifier =
        AppDeveloperDebugController.instance.surfaceBordersOverride;
    notifier.value = !context.showSurfaceBorders;
  }

  Widget _buildHeader(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrowHeader = constraints.maxWidth < 640;
          final debug = AppDeveloperDebugController.instance;
          final statusBadges = ListenableBuilder(
            listenable: debug.listenable,
            builder: (context, _) {
              final themeLabel = context.isDarkMode
                  ? l10n.themeModeDark
                  : l10n.themeModeLight;
              final shadowLabel = l10n.tokenInspectorShadowScaleBadge(
                colors.shadowScale.toStringAsFixed(2),
              );
              return Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                alignment: isNarrowHeader
                    ? WrapAlignment.start
                    : WrapAlignment.end,
                children: [
                  _InspectorToggleBadge(
                    tooltip: l10n.tokenInspectorTapToToggle,
                    label: themeLabel,
                    isActive: debug.themeModeOverride.value != null,
                    onTap: _cycleThemeModeOverride,
                  ),
                  _InspectorToggleBadge(
                    tooltip: l10n.tokenInspectorTapToToggle,
                    label: shadowLabel,
                    isActive: debug.shadowScaleOverride.value != null,
                    onTap: _cycleShadowScaleOverride,
                  ),
                  _InspectorToggleBadge(
                    tooltip: l10n.tokenInspectorTapToToggle,
                    label: context.isGlassEffectEnabled
                        ? l10n.tokenInspectorGlassOn
                        : l10n.tokenInspectorGlassOff,
                    isActive: context.isGlassEffectEnabled,
                    onTap: () => _toggleGlassEffectOverride(context),
                  ),
                  _InspectorToggleBadge(
                    tooltip: l10n.tokenInspectorTapToToggle,
                    label: context.showSurfaceBorders
                        ? l10n.tokenInspectorBordersOn
                        : l10n.tokenInspectorBordersOff,
                    isActive: context.showSurfaceBorders,
                    onTap: () => _toggleSurfaceBordersOverride(context),
                  ),
                ],
              );
            },
          );

          final titleRow = Row(
            children: [
              AppIconButton(
                icon: Icons.arrow_back_rounded,
                size: 32,
                iconSize: 18,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: AppSpacing.smMd),
              Expanded(
                child: Text(
                  l10n.aboutDesignTokenInspectorTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (!isNarrowHeader) ...[
                const SizedBox(width: AppSpacing.smMd),
                Flexible(child: statusBadges),
              ],
            ],
          );

          if (!isNarrowHeader) return titleRow;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleRow,
              const SizedBox(height: AppSpacing.sm),
              statusBadges,
            ],
          );
        },
      ),
    );
  }

  Widget _buildTabBar(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppSegmentedPillBar<_InspectorTab>(
          selectedValue: _activeTab,
          variant: AppPillVariant.soft,
          scrollable: true,
          items: [
            AppSegmentedItem(
              value: _InspectorTab.all,
              label: l10n.tokenInspectorTabAll,
            ),
            AppSegmentedItem(
              value: _InspectorTab.colors,
              label: l10n.tokenInspectorTabColors,
            ),
            AppSegmentedItem(
              value: _InspectorTab.shadowsGlass,
              label: l10n.tokenInspectorTabShadowsGlass,
            ),
            AppSegmentedItem(
              value: _InspectorTab.typographyScales,
              label: l10n.tokenInspectorTabTypographyScales,
            ),
            AppSegmentedItem(
              value: _InspectorTab.motion,
              label: l10n.tokenInspectorTabMotion,
            ),
          ],
          onValueChanged: (tab) => setState(() => _activeTab = tab),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    final showColors =
        _activeTab == _InspectorTab.all || _activeTab == _InspectorTab.colors;
    final showShadowsGlass =
        _activeTab == _InspectorTab.all ||
        _activeTab == _InspectorTab.shadowsGlass;
    final showTypographyScales =
        _activeTab == _InspectorTab.all ||
        _activeTab == _InspectorTab.typographyScales;
    final showMotion =
        _activeTab == _InspectorTab.all || _activeTab == _InspectorTab.motion;

    return Scaffold(
      backgroundColor: colors.canvasBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showCustomTitleBar)
            CustomTitleBar(onCloseWindow: widget.onCloseWindow),
          Expanded(
            child: SafeArea(
              top: !showCustomTitleBar,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context),
                  _buildTabBar(context),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.xxl,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 960),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showColors)
                                _InspectorColorsSection(
                                  onCopyToken: _onCopyToken,
                                ),
                              if (showShadowsGlass)
                                const _InspectorShadowsGlassSection(),
                              if (showTypographyScales)
                                _InspectorTypographyScalesSection(
                                  onCopyToken: _onCopyToken,
                                ),
                              if (showMotion)
                                _InspectorMotionSection(
                                  onCopyToken: _onCopyToken,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectorToggleBadge extends StatelessWidget {
  final String tooltip;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _InspectorToggleBadge({
    required this.tooltip,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppTooltip(
      message: tooltip,
      child: AppTactilePressable(
        tier: AppTactileTier.row,
        focusBorderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: onTap,
        child: AppBadge(
          label: label,
          variant: isActive ? AppBadgeVariant.primary : AppBadgeVariant.neutral,
          shape: AppBadgeShape.pill,
          animate: false,
        ),
      ),
    );
  }
}
