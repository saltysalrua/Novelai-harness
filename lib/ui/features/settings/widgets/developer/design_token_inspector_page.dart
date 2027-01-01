import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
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
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/custom_title_bar.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_wheel_scroll_controller.dart';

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

  static String _formatDp(double value) => value == value.roundToDouble()
      ? '${value.toStringAsFixed(0)}dp'
      : '${value.toStringAsFixed(1)}dp';

  static String _hexOf(Color color) {
    final argb = color
        .toARGB32()
        .toRadixString(16)
        .padLeft(8, '0')
        .toUpperCase();
    return '#$argb';
  }

  static double _contrastRatio(Color fg, Color bg) {
    final compositedFg = fg.a < 1.0 ? Color.alphaBlend(fg, bg) : fg;
    final l1 = compositedFg.computeLuminance();
    final l2 = bg.computeLuminance();
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final typography = context.typography;
    final showCustomTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);

    final colorGroups = <String, List<({String name, Color color})>>{
      '${l10n.tokenInspectorColorGroupSurface} (4)': [
        (name: 'canvasBackground', color: colors.canvasBackground),
        (name: 'cardBackground', color: colors.cardBackground),
        (name: 'elevatedBackground', color: colors.elevatedBackground),
        (name: 'mutedBackground', color: colors.mutedBackground),
      ],
      '${l10n.tokenInspectorColorGroupBorder} (4)': [
        (name: 'borderSubtle', color: colors.borderSubtle),
        (name: 'borderDefault', color: colors.borderDefault),
        (name: 'borderHover', color: colors.borderHover),
        (name: 'borderFocus', color: colors.borderFocus),
      ],
      '${l10n.tokenInspectorColorGroupText} (3)': [
        (name: 'textPrimary', color: colors.textPrimary),
        (name: 'textSecondary', color: colors.textSecondary),
        (name: 'textMuted', color: colors.textMuted),
      ],
      '${l10n.tokenInspectorColorGroupAccent} (6)': [
        (name: 'primary', color: colors.primary),
        (name: 'onPrimary', color: colors.onPrimary),
        (name: 'primaryLight', color: colors.primaryLight),
        (name: 'primaryDark', color: colors.primaryDark),
        (name: 'primaryTint', color: colors.primaryTint),
        (name: 'accent', color: colors.accent),
      ],
      '${l10n.tokenInspectorColorGroupStatus} (6)': [
        (name: 'success', color: colors.success),
        (name: 'warning', color: colors.warning),
        (name: 'error', color: colors.error),
        (name: 'errorSurface', color: colors.errorSurface),
        (name: 'info', color: colors.info),
        (name: 'coral', color: colors.coral),
      ],
      '${l10n.tokenInspectorColorGroupDanbooruTags} (4)': [
        (name: 'tagArtist', color: colors.tagArtist),
        (name: 'tagCharacter', color: colors.tagCharacter),
        (name: 'tagCopyright', color: colors.tagCopyright),
        (name: 'tagMeta', color: colors.tagMeta),
      ],
    };

    final contrastPairs = <({String label, Color fg, Color bg})>[
      (
        label: 'textPrimary / cardBackground',
        fg: colors.textPrimary,
        bg: colors.cardBackground,
      ),
      (
        label: 'textSecondary / cardBackground',
        fg: colors.textSecondary,
        bg: colors.cardBackground,
      ),
      (
        label: 'textMuted / cardBackground',
        fg: colors.textMuted,
        bg: colors.cardBackground,
      ),
      (
        label: 'textPrimary / canvasBackground',
        fg: colors.textPrimary,
        bg: colors.canvasBackground,
      ),
      (
        label: 'textSecondary / canvasBackground',
        fg: colors.textSecondary,
        bg: colors.canvasBackground,
      ),
      (
        label: 'textMuted / canvasBackground',
        fg: colors.textMuted,
        bg: colors.canvasBackground,
      ),
      (label: 'onPrimary / primary', fg: colors.onPrimary, bg: colors.primary),
    ];

    const spacingSteps = <({String name, double value})>[
      (name: 'xxs', value: AppSpacing.xxs),
      (name: 'xs', value: AppSpacing.xs),
      (name: 'xsSm', value: AppSpacing.xsSm),
      (name: 'sm', value: AppSpacing.sm),
      (name: 'smMd', value: AppSpacing.smMd),
      (name: 'md', value: AppSpacing.md),
      (name: 'mdLg', value: AppSpacing.mdLg),
      (name: 'lg', value: AppSpacing.lg),
      (name: 'xl', value: AppSpacing.xl),
      (name: 'xxl', value: AppSpacing.xxl),
    ];

    const radiusSteps = <({String name, double value})>[
      (name: 'xxs', value: AppRadius.xxs),
      (name: 'xs', value: AppRadius.xs),
      (name: 'xsHalf', value: AppRadius.xsHalf),
      (name: 'sm', value: AppRadius.sm),
      (name: 'smMd', value: AppRadius.smMd),
      (name: 'md', value: AppRadius.md),
      (name: 'mdLg', value: AppRadius.mdLg),
      (name: 'lg', value: AppRadius.lg),
      (name: 'xl', value: AppRadius.xl),
      (name: 'bubble', value: AppRadius.bubble),
      (name: 'pill', value: AppRadius.pill),
    ];

    const opacityTokens = <({String name, double value})>[
      (name: 'hoverSubtleLight', value: AppOpacity.hoverSubtleLight),
      (name: 'hoverLight', value: AppOpacity.hoverLight),
      (name: 'hoverSubtleDark', value: AppOpacity.hoverSubtleDark),
      (name: 'hoverDark', value: AppOpacity.hoverDark),
      (name: 'groupedRowHoverDark', value: AppOpacity.groupedRowHoverDark),
      (name: 'tintSubtle', value: AppOpacity.tintSubtle),
      (name: 'selectedTint', value: AppOpacity.selectedTint),
      (name: 'tintMedium', value: AppOpacity.tintMedium),
      (name: 'selectedHoverTint', value: AppOpacity.selectedHoverTint),
      (name: 'tintStrong', value: AppOpacity.tintStrong),
      (name: 'borderSubtle', value: AppOpacity.borderSubtle),
      (name: 'borderActive', value: AppOpacity.borderActive),
      (name: 'disabled', value: AppOpacity.disabled),
      (name: 'half', value: AppOpacity.half),
      (name: 'mutedSoft', value: AppOpacity.mutedSoft),
      (name: 'mutedHover', value: AppOpacity.mutedHover),
      (name: 'mutedFill', value: AppOpacity.mutedFill),
      (name: 'mutedHoverStrong', value: AppOpacity.mutedHoverStrong),
    ];

    const motionDurationTokens = <({String name, Duration value})>[
      (name: 'stagger', value: AppMotionDurations.stagger),
      (name: 'tactilePress', value: AppMotionDurations.tactilePress),
      (name: 'gap', value: AppMotionDurations.gap),
      (name: 'shakeLegB', value: AppMotionDurations.shakeLegB),
      (name: 'numberStagger', value: AppMotionDurations.numberStagger),
      (name: 'micro', value: AppMotionDurations.micro),
      (name: 'compactButtonHide', value: AppMotionDurations.compactButtonHide),
      (
        name: 'mobileDockPressScale',
        value: AppMotionDurations.mobileDockPressScale,
      ),
      (name: 'compactState', value: AppMotionDurations.compactState),
      (name: 'quick', value: AppMotionDurations.quick),
      (name: 'scrollGlide', value: AppMotionDurations.scrollGlide),
      (
        name: 'questionAutoAdvance',
        value: AppMotionDurations.questionAutoAdvance,
      ),
      (name: 'staggerExit', value: AppMotionDurations.staggerExit),
      (
        name: 'scrollbarTrackJump',
        value: AppMotionDurations.scrollbarTrackJump,
      ),
      (name: 'checkboxDraw', value: AppMotionDurations.checkboxDraw),
      (name: 'fast', value: AppMotionDurations.fast),
      (name: 'morphVisibility', value: AppMotionDurations.morphVisibility),
      (name: 'cardResize', value: AppMotionDurations.cardResize),
      (name: 'avatarHover', value: AppMotionDurations.avatarHover),
      (name: 'iconMicro', value: AppMotionDurations.iconMicro),
      (name: 'segmentGlide', value: AppMotionDurations.segmentGlide),
      (name: 'elasticPillGlide', value: AppMotionDurations.elasticPillGlide),
      (name: 'medium', value: AppMotionDurations.medium),
      (name: 'tactileRelease', value: AppMotionDurations.tactileRelease),
      (name: 'slow', value: AppMotionDurations.slow),
      (
        name: 'iconSemanticRefresh',
        value: AppMotionDurations.iconSemanticRefresh,
      ),
      (name: 'verySlow', value: AppMotionDurations.verySlow),
      (
        name: 'tooltipChromeDelay',
        value: AppMotionDurations.tooltipChromeDelay,
      ),
      (
        name: 'searchClearDissolve',
        value: AppMotionDurations.searchClearDissolve,
      ),
      (name: 'hoverTiltReturn', value: AppMotionDurations.hoverTiltReturn),
      (name: 'matrixCycle', value: AppMotionDurations.matrixCycle),
      (name: 'shimmer', value: AppMotionDurations.shimmer),
    ];

    const motionCurveTokens = <({String name, bool overshoot})>[
      (name: 'smoothOut', overshoot: false),
      (name: 'inOut', overshoot: false),
      (name: 'out', overshoot: false),
      (name: 'inEase', overshoot: false),
      (name: 'decelerate', overshoot: false),
      (name: 'linear', overshoot: false),
      (name: 'bounce', overshoot: true),
      (name: 'bounceStrong', overshoot: true),
      (name: 'digitPop', overshoot: true),
      (name: 'toggleBounce', overshoot: true),
      (name: 'closeEase', overshoot: false),
      (name: 'tactilePress', overshoot: false),
      (name: 'tactileBounce', overshoot: true),
      (name: 'segmentSnap', overshoot: true),
      (name: 'morphOut', overshoot: false),
      (name: 'desktopMorph', overshoot: false),
      (name: 'routeMorph', overshoot: false),
      (name: 'smoothOutReverse', overshoot: false),
      (name: 'closeEaseReverse', overshoot: false),
      (name: 'morphOutReverse', overshoot: false),
      (name: 'desktopMorphReverse', overshoot: false),
      (name: 'routeMorphReverse', overshoot: false),
    ];

    const motionGeometryTokens = <({String family, String name, String value})>[
      (
        family: 'Distances',
        name: 'micro',
        value: '${AppMotionDistances.micro}dp',
      ),
      (
        family: 'Distances',
        name: 'small',
        value: '${AppMotionDistances.small}dp',
      ),
      (
        family: 'Distances',
        name: 'base',
        value: '${AppMotionDistances.base}dp',
      ),
      (
        family: 'Distances',
        name: 'medium',
        value: '${AppMotionDistances.medium}dp',
      ),
      (
        family: 'Distances',
        name: 'toast',
        value: '${AppMotionDistances.toast}dp',
      ),
      (
        family: 'Distances',
        name: 'narrowSlide',
        value: '${AppMotionDistances.narrowSlide}dp',
      ),
      (
        family: 'Distances',
        name: 'large',
        value: '${AppMotionDistances.large}dp',
      ),
      (
        family: 'Distances',
        name: 'panel',
        value: '${AppMotionDistances.panel}dp',
      ),
      (
        family: 'Distances',
        name: 'shakeOvershoot',
        value: '${AppMotionDistances.shakeOvershoot}dp',
      ),
      (
        family: 'Distances',
        name: 'avatarLift',
        value: '${AppMotionDistances.avatarLift}dp',
      ),
      (family: 'Scales', name: 'modal', value: '${AppMotionScales.modal}×'),
      (
        family: 'Scales',
        name: 'dropdown',
        value: '${AppMotionScales.dropdown}×',
      ),
      (family: 'Scales', name: 'tooltip', value: '${AppMotionScales.tooltip}×'),
      (
        family: 'Scales',
        name: 'dropdownClose',
        value: '${AppMotionScales.dropdownClose}×',
      ),
      (
        family: 'Scales',
        name: 'pillDragCompress',
        value: '${AppMotionScales.pillDragCompress}×',
      ),
      (
        family: 'Scales',
        name: 'iconSwapStart',
        value: '${AppMotionScales.iconSwapStart}×',
      ),
      (
        family: 'Scales',
        name: 'avatarHover',
        value: '${AppMotionScales.avatarHover}×',
      ),
      (
        family: 'Scales',
        name: 'tactileL1',
        value: '${AppMotionScales.tactileL1}×',
      ),
      (
        family: 'Scales',
        name: 'tactileL2',
        value: '${AppMotionScales.tactileL2}×',
      ),
      (
        family: 'Scales',
        name: 'tactileL3',
        value: '${AppMotionScales.tactileL3}×',
      ),
      (
        family: 'Scales',
        name: 'tactileL4',
        value: '${AppMotionScales.tactileL4}×',
      ),
      (
        family: 'Tilts',
        name: 'perspective',
        value: '${AppMotionTilts.perspective}',
      ),
      (family: 'Tilts', name: 'l1', value: '${AppMotionTilts.l1}°'),
      (family: 'Tilts', name: 'l2', value: '${AppMotionTilts.l2}°'),
      (family: 'Tilts', name: 'l3', value: '${AppMotionTilts.l3}°'),
      (family: 'Tilts', name: 'l4', value: '${AppMotionTilts.l4}°'),
      (family: 'Blurs', name: 'small', value: 'σ ${AppMotionBlurs.small}'),
      (family: 'Blurs', name: 'medium', value: 'σ ${AppMotionBlurs.medium}'),
      (family: 'Blurs', name: 'large', value: 'σ ${AppMotionBlurs.large}'),
    ];

    final motionSpringTokens = <({String name, String value, String copy})>[
      (
        name: 'pressReleaseThreshold',
        value: '${AppExpressiveSprings.pressReleaseThreshold}',
        copy:
            'AppExpressiveSprings.pressReleaseThreshold (${AppExpressiveSprings.pressReleaseThreshold})',
      ),
      (
        name: 'pillLeading',
        value:
            'k=${AppExpressiveSprings.pillLeading.stiffness.toStringAsFixed(0)} · d=${AppExpressiveSprings.pillLeading.damping.toStringAsFixed(1)}',
        copy:
            'AppExpressiveSprings.pillLeading (mass=${AppExpressiveSprings.pillLeading.mass}, stiffness=${AppExpressiveSprings.pillLeading.stiffness}, damping=${AppExpressiveSprings.pillLeading.damping.toStringAsFixed(2)})',
      ),
      (
        name: 'pillTrailing',
        value:
            'k=${AppExpressiveSprings.pillTrailing.stiffness.toStringAsFixed(0)} · d=${AppExpressiveSprings.pillTrailing.damping.toStringAsFixed(1)}',
        copy:
            'AppExpressiveSprings.pillTrailing (mass=${AppExpressiveSprings.pillTrailing.mass}, stiffness=${AppExpressiveSprings.pillTrailing.stiffness}, damping=${AppExpressiveSprings.pillTrailing.damping.toStringAsFixed(2)})',
      ),
    ];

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
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Row(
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
                        const SizedBox(width: AppSpacing.smMd),
                        Flexible(
                          child: Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            alignment: WrapAlignment.end,
                            children: [
                              AppBadge(
                                label:
                                    '${context.isDarkMode ? l10n.themeModeDark : l10n.themeModeLight} · shadowScale=${colors.shadowScale.toStringAsFixed(2)}',
                                variant: AppBadgeVariant.primary,
                                shape: AppBadgeShape.pill,
                                animate: false,
                              ),
                              AppBadge(
                                label: context.isGlassEffectEnabled
                                    ? l10n.tokenInspectorGlassOn
                                    : l10n.tokenInspectorGlassOff,
                                variant: context.isGlassEffectEnabled
                                    ? AppBadgeVariant.primary
                                    : AppBadgeVariant.neutral,
                                shape: AppBadgeShape.pill,
                                animate: false,
                              ),
                              AppBadge(
                                label: context.showSurfaceBorders
                                    ? l10n.tokenInspectorBordersOn
                                    : l10n.tokenInspectorBordersOff,
                                variant: context.showSurfaceBorders
                                    ? AppBadgeVariant.primary
                                    : AppBadgeVariant.neutral,
                                shape: AppBadgeShape.pill,
                                animate: false,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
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
                        onValueChanged: (tab) =>
                            setState(() => _activeTab = tab),
                      ),
                    ),
                  ),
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
                              if (showColors) ...[
                                // 1. All 27 AppColorsExtension tokens
                                for (final group in colorGroups.entries) ...[
                                  _InspectorSection(
                                    title: group.key,
                                    child: Wrap(
                                      spacing: AppSpacing.sm,
                                      runSpacing: AppSpacing.sm,
                                      children: [
                                        for (final token in group.value)
                                          _ColorSwatchTile(
                                            name: token.name,
                                            color: token.color,
                                            hex: _hexOf(token.color),
                                            onTap: () => unawaited(
                                              _copyTokenValue(
                                                _hexOf(token.color),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.lg),
                                ],

                                // 2. Live WCAG 2.1 Contrast Ratios
                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionWcag,
                                  child: Column(
                                    children: [
                                      for (final pair in contrastPairs) ...[
                                        _ContrastRow(
                                          label: pair.label,
                                          fg: pair.fg,
                                          bg: pair.bg,
                                          ratio: _contrastRatio(
                                            pair.fg,
                                            pair.bg,
                                          ),
                                        ),
                                        const SizedBox(height: AppSpacing.xsSm),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ],

                              if (showShadowsGlass) ...[
                                // 3. Live shadowScale & surfaceBorder previews (all 10 ThemeContextX tiers)
                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionShadowScale,
                                  child: Wrap(
                                    spacing: AppSpacing.md,
                                    runSpacing: AppSpacing.md,
                                    children: [
                                      _ShadowScalePreviewColumn(
                                        label: l10n.tokenInspectorShadowFlat,
                                        scale: 0.0,
                                      ),
                                      _ShadowScalePreviewColumn(
                                        label:
                                            '${l10n.shadowIntensitySubtle} (1.0)',
                                        scale: 1.0,
                                      ),
                                      _ShadowScalePreviewColumn(
                                        label:
                                            '${l10n.shadowIntensityElevated} (1.75)',
                                        scale: 1.75,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                // 3b. Live AppGlass frosted previews
                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionGlass,
                                  child: const _GlassPreviewRow(),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                // 3c. 2x2 Glass x Surface Border Matrix
                                _InspectorSection(
                                  title:
                                      l10n.tokenInspectorSectionSurfaceMatrix,
                                  child: const _SurfaceGlassBorderMatrix(),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ],

                              if (showTypographyScales) ...[
                                // 4. Typography samples
                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionTypography,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _TypographySample(
                                        label: 'headlineMedium',
                                        style: typography.headlineMedium,
                                      ),
                                      _TypographySample(
                                        label: 'titleMedium',
                                        style: typography.titleMedium,
                                      ),
                                      _TypographySample(
                                        label: 'bodyMedium',
                                        style: typography.bodyMedium,
                                      ),
                                      _TypographySample(
                                        label: 'bodySmall',
                                        style: typography.bodySmall,
                                      ),
                                      _TypographySample(
                                        label: 'AppTheme.monoStyle',
                                        style: AppTheme.monoStyle(
                                          fontSize: 12.5,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                // 5. AppSpacing, AppRadius & AppOpacity
                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionSpacing(
                                    spacingSteps.length,
                                  ),
                                  child: Column(
                                    children: [
                                      for (final step in spacingSteps)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: AppSpacing.xsSm,
                                          ),
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 64,
                                                child: Text(
                                                  step.name,
                                                  style: AppTheme.monoStyle(
                                                    fontSize: 11.5,
                                                    color: colors.textPrimary,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                width: step.value * 4,
                                                height: 12,
                                                decoration: BoxDecoration(
                                                  color: colors.primary,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppRadius.xs,
                                                      ),
                                                ),
                                              ),
                                              const SizedBox(
                                                width: AppSpacing.sm,
                                              ),
                                              Text(
                                                '${step.value.toStringAsFixed(0)} dp',
                                                style: AppTheme.monoStyle(
                                                  fontSize: 11,
                                                  color: colors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionRadius(
                                    radiusSteps.length,
                                  ),
                                  child: Wrap(
                                    spacing: AppSpacing.smMd,
                                    runSpacing: AppSpacing.smMd,
                                    children: [
                                      for (final step in radiusSteps)
                                        Container(
                                          width: 84,
                                          padding: const EdgeInsets.all(
                                            AppSpacing.sm,
                                          ),
                                          decoration: BoxDecoration(
                                            color: colors.elevatedBackground,
                                            borderRadius: BorderRadius.circular(
                                              step.value,
                                            ),
                                            border: Border.all(
                                              color: colors.borderDefault,
                                            ),
                                          ),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                step.name,
                                                style: AppTheme.monoStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.textPrimary,
                                                ),
                                              ),
                                              Text(
                                                _formatDp(step.value),
                                                style: AppTheme.monoStyle(
                                                  fontSize: 10,
                                                  color: colors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionOpacity(
                                    opacityTokens.length,
                                  ),
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final token in opacityTokens)
                                        _OpacitySwatchTile(
                                          name: token.name,
                                          value: token.value,
                                          onTap: () => unawaited(
                                            _copyTokenValue(
                                              'AppOpacity.${token.name} (${token.value.toStringAsFixed(2)})',
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ],

                              if (showMotion) ...[
                                _InspectorSection(
                                  title: l10n
                                      .tokenInspectorSectionMotionDurations(
                                        motionDurationTokens.length,
                                      ),
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final item in motionDurationTokens)
                                        _TokenChipTile(
                                          name: item.name,
                                          value:
                                              '${item.value.inMilliseconds}ms',
                                          onTap: () => unawaited(
                                            _copyTokenValue(
                                              'AppMotionDurations.${item.name} (${item.value.inMilliseconds}ms)',
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionMotionCurves(
                                    motionCurveTokens.length,
                                  ),
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final item in motionCurveTokens)
                                        _TokenChipTile(
                                          name: item.name,
                                          value: item.overshoot
                                              ? l10n.tokenInspectorCurveOvershootTag
                                              : l10n.tokenInspectorCurveStandardTag,
                                          highlightWarning: item.overshoot,
                                          onTap: () => unawaited(
                                            _copyTokenValue(
                                              'AppMotionCurves.${item.name}',
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                _InspectorSection(
                                  title:
                                      l10n.tokenInspectorSectionMotionGeometry,
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final item in motionGeometryTokens)
                                        _TokenChipTile(
                                          name: '${item.family}.${item.name}',
                                          value: item.value,
                                          onTap: () => unawaited(
                                            _copyTokenValue(
                                              'AppMotion${item.family}.${item.name} (${item.value})',
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                _InspectorSection(
                                  title: l10n
                                      .tokenInspectorSectionMotionSprings(
                                        motionSpringTokens.length,
                                      ),
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final item in motionSpringTokens)
                                        _TokenChipTile(
                                          name: item.name,
                                          value: item.value,
                                          onTap: () => unawaited(
                                            _copyTokenValue(item.copy),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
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

class _InspectorSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _InspectorSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppSoftContainer(
      padding: const EdgeInsets.all(AppSpacing.lg),
      elevation: AppSurfaceElevation.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }
}

class _ColorSwatchTile extends StatelessWidget {
  final String name;
  final Color color;
  final String hex;
  final VoidCallback onTap;

  const _ColorSwatchTile({
    required this.name,
    required this.color,
    required this.hex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactilePressable(
      tier: AppTactileTier.row,
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        width: 176,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: colors.borderDefault),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    hex,
                    style: AppTheme.monoStyle(
                      fontSize: 10.5,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ContrastRow extends StatelessWidget {
  final String label;
  final Color fg;
  final Color bg;
  final double ratio;

  const _ContrastRow({
    required this.label,
    required this.fg,
    required this.bg,
    required this.ratio,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final passAa = ratio >= 4.5;
    final passAaa = ratio >= 7.0;
    return Row(
      children: [
        Container(
          width: 44,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: colors.borderDefault),
          ),
          child: Text(
            'Aa',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.smMd),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
          ),
        ),
        Text(
          '${ratio.toStringAsFixed(2)}:1',
          style: AppTheme.monoStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppBadge(
          label: passAaa ? 'AAA' : (passAa ? 'AA' : 'FAIL'),
          variant: passAaa
              ? AppBadgeVariant.success
              : (passAa ? AppBadgeVariant.primary : AppBadgeVariant.error),
          shape: AppBadgeShape.pill,
          fontSize: 10,
          animate: false,
        ),
      ],
    );
  }
}

class _ShadowScalePreviewColumn extends StatelessWidget {
  final String label;
  final double scale;

  const _ShadowScalePreviewColumn({required this.label, required this.scale});

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final baseColors = context.colors;
    final overriddenTheme = baseTheme.copyWith(
      extensions: [baseColors.copyWith(shadowScale: scale)],
    );

    return Theme(
      data: overriddenTheme,
      child: Builder(
        builder: (scopedContext) {
          final c = scopedContext.colors;
          final items = <({String name, List<BoxShadow> shadow})>[
            (name: 'shadowSubtle', shadow: scopedContext.shadowSubtle),
            (name: 'shadowControl', shadow: scopedContext.shadowControl),
            (
              name: 'shadowSegmentedThumb',
              shadow: scopedContext.shadowSegmentedThumb,
            ),
            (name: 'shadowSurface', shadow: scopedContext.shadowSurface),
            (
              name: 'shadowSurfaceHover',
              shadow: scopedContext.shadowSurfaceHover,
            ),
            (name: 'shadowPanel', shadow: scopedContext.shadowPanel),
            (name: 'shadowComposer', shadow: scopedContext.shadowComposer),
            (
              name: 'shadowComposerFocused',
              shadow: scopedContext.shadowComposerFocused,
            ),
            (name: 'shadowElevated', shadow: scopedContext.shadowElevated),
            (
              name: scopedContext.l10n.tokenInspectorShadowDialogUnscaled,
              shadow: scopedContext.shadowDialog,
            ),
          ];
          return SizedBox(
            width: 268,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final item in items) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: c.cardBackground,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: scopedContext.surfaceBorder,
                      boxShadow: item.shadow,
                    ),
                    child: Text(
                      item.name,
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TypographySample extends StatelessWidget {
  final String label;
  final TextStyle? style;

  const _TypographySample({required this.label, required this.style});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · ${style?.fontSize?.toStringAsFixed(1) ?? '--'}px',
            style: AppTheme.monoStyle(fontSize: 10.5, color: colors.textMuted),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('SaltToast — 0123456789 AaBbCc', style: style),
        ],
      ),
    );
  }
}

class _OpacitySwatchTile extends StatelessWidget {
  final String name;
  final double value;
  final VoidCallback onTap;

  const _OpacitySwatchTile({
    required this.name,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactilePressable(
      tier: AppTactileTier.row,
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        width: 176,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(color: colors.borderDefault),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: value),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    value.toStringAsFixed(2),
                    style: AppTheme.monoStyle(
                      fontSize: 10.5,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassPreviewRow extends StatelessWidget {
  const _GlassPreviewRow();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget buildCard({
      required String title,
      required String spec,
      required AppFloatingDockSurface surface,
    }) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          width: 280,
          height: 100,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: context.surfaceBorder,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _InspectorBackdropPainter(
                  primaryColor: colors.accent,
                  secondaryColor: colors.primaryTint,
                  surfaceColor: colors.elevatedBackground,
                ),
              ),
              Center(
                child: AppFloatingDock(
                  surface: surface,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppTheme.monoStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        spec,
                        style: AppTheme.monoStyle(
                          fontSize: 10,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        buildCard(
          title: 'AppGlass.pill',
          spec: 'σ=${AppGlass.pillBlurSigma} · glassPill',
          surface: AppFloatingDockSurface.glassPill,
        ),
        buildCard(
          title: 'AppGlass.dock',
          spec: 'σ=${AppGlass.dockBlurSigma} · glassDock',
          surface: AppFloatingDockSurface.glassDock,
        ),
      ],
    );
  }
}

class _SurfaceGlassBorderMatrix extends StatelessWidget {
  const _SurfaceGlassBorderMatrix();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final baseTheme = Theme.of(context);
    final baseColors = context.colors;

    final combinations = <({bool glass, bool borders, String label})>[
      (
        glass: true,
        borders: true,
        label:
            '${l10n.tokenInspectorGlassOn} · ${l10n.tokenInspectorBordersOn}',
      ),
      (
        glass: true,
        borders: false,
        label:
            '${l10n.tokenInspectorGlassOn} · ${l10n.tokenInspectorBordersOff}',
      ),
      (
        glass: false,
        borders: true,
        label:
            '${l10n.tokenInspectorGlassOff} · ${l10n.tokenInspectorBordersOn}',
      ),
      (
        glass: false,
        borders: false,
        label:
            '${l10n.tokenInspectorGlassOff} · ${l10n.tokenInspectorBordersOff}',
      ),
    ];

    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        for (final combo in combinations)
          Theme(
            data: baseTheme.copyWith(
              extensions: [
                baseColors.copyWith(
                  enableGlassEffect: combo.glass,
                  showSurfaceBorders: combo.borders,
                ),
              ],
            ),
            child: Builder(
              builder: (scopedContext) {
                final scopedColors = scopedContext.colors;
                return SizedBox(
                  width: 248,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        combo.label,
                        style: AppTheme.monoStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: scopedColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: SizedBox(
                          height: 80,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CustomPaint(
                                painter: _InspectorBackdropPainter(
                                  primaryColor: scopedColors.accent,
                                  secondaryColor: scopedColors.primaryTint,
                                  surfaceColor: scopedColors.elevatedBackground,
                                ),
                              ),
                              Center(
                                child: AppFloatingDock(
                                  surface: AppFloatingDockSurface.glassPill,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.xsSm,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        combo.glass
                                            ? Icons.blur_on_rounded
                                            : Icons.blur_off_rounded,
                                        size: 14,
                                        color: scopedColors.accent,
                                      ),
                                      const SizedBox(width: AppSpacing.xsSm),
                                      Text(
                                        'AppFloatingDock',
                                        style: AppTheme.monoStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: scopedColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      AppCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                          vertical: AppSpacing.xsSm,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              combo.borders
                                  ? Icons.border_outer_rounded
                                  : Icons.border_clear_rounded,
                              size: 14,
                              color: scopedColors.textSecondary,
                            ),
                            const SizedBox(width: AppSpacing.xsSm),
                            Text(
                              'AppCard',
                              style: AppTheme.monoStyle(
                                fontSize: 11,
                                color: scopedColors.textPrimary,
                              ),
                            ),
                          ],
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

class _InspectorBackdropPainter extends CustomPainter {
  final Color primaryColor;
  final Color secondaryColor;
  final Color surfaceColor;

  const _InspectorBackdropPainter({
    required this.primaryColor,
    required this.secondaryColor,
    required this.surfaceColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = surfaceColor;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final stripePaint = Paint()
      ..color = primaryColor.withValues(alpha: AppOpacity.tintStrong)
      ..strokeWidth = 10;
    for (double x = -size.height; x < size.width + size.height; x += 24) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stripePaint,
      );
    }

    final dotPaint = Paint()
      ..color = secondaryColor.withValues(alpha: AppOpacity.mutedHoverStrong);
    canvas.drawCircle(
      Offset(size.width * 0.22, size.height * 0.35),
      20,
      dotPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.78, size.height * 0.68),
      24,
      dotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _InspectorBackdropPainter oldDelegate) =>
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor ||
      oldDelegate.surfaceColor != surfaceColor;
}

class _TokenChipTile extends StatelessWidget {
  final String name;
  final String value;
  final bool highlightWarning;
  final VoidCallback onTap;

  const _TokenChipTile({
    required this.name,
    required this.value,
    this.highlightWarning = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactilePressable(
      tier: AppTactileTier.row,
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.smMd,
          vertical: AppSpacing.xsSm,
        ),
        decoration: BoxDecoration(
          color: colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: highlightWarning
                ? colors.warning.withValues(alpha: AppOpacity.borderActive)
                : colors.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              style: AppTheme.monoStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (highlightWarning)
              AppBadge(
                label: value,
                variant: AppBadgeVariant.warning,
                shape: AppBadgeShape.pill,
                fontSize: 10,
                animate: false,
              )
            else
              Text(
                value,
                style: AppTheme.monoStyle(
                  fontSize: 10.5,
                  color: colors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
