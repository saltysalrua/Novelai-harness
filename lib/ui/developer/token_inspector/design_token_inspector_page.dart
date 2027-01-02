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

    const chromeColors = <({String name, Color color})>[
      (
        name: 'bootFailureBackground',
        color: AppChromeColors.bootFailureBackground,
      ),
      (
        name: 'bootFailureWarningIcon',
        color: AppChromeColors.bootFailureWarningIcon,
      ),
      (
        name: 'bootFailureTitleText',
        color: AppChromeColors.bootFailureTitleText,
      ),
      (name: 'bootFailureHintText', color: AppChromeColors.bootFailureHintText),
      (
        name: 'bootFailureCardBackground',
        color: AppChromeColors.bootFailureCardBackground,
      ),
      (
        name: 'bootFailureCardBorder',
        color: AppChromeColors.bootFailureCardBorder,
      ),
      (
        name: 'bootFailureErrorText',
        color: AppChromeColors.bootFailureErrorText,
      ),
      (name: 'white', color: AppChromeColors.white),
      (name: 'white70', color: AppChromeColors.white70),
      (name: 'white24', color: AppChromeColors.white24),
      (name: 'black', color: AppChromeColors.black),
      (name: 'black26', color: AppChromeColors.black26),
      (name: 'black38', color: AppChromeColors.black38),
      (name: 'black54', color: AppChromeColors.black54),
      (name: 'black87', color: AppChromeColors.black87),
      (name: 'modalBarrier', color: AppChromeColors.modalBarrier),
      (name: 'lightboxBarrier', color: AppChromeColors.lightboxBarrier),
      (
        name: 'overlayBadgeBackdrop',
        color: AppChromeColors.overlayBadgeBackdrop,
      ),
      (name: 'overlayPillBackdrop', color: AppChromeColors.overlayPillBackdrop),
      (
        name: 'overlayGlassHighlight',
        color: AppChromeColors.overlayGlassHighlight,
      ),
      (name: 'overlaySubtleBorder', color: AppChromeColors.overlaySubtleBorder),
      (name: 'overlayGridLine', color: AppChromeColors.overlayGridLine),
      (name: 'overlayGuideLine', color: AppChromeColors.overlayGuideLine),
      (name: 'overlayHudBorder', color: AppChromeColors.overlayHudBorder),
      (name: 'onDarkOverlayMuted', color: AppChromeColors.onDarkOverlayMuted),
      (name: 'overlayScrim', color: AppChromeColors.overlayScrim),
      (
        name: 'overlayHudBackground',
        color: AppChromeColors.overlayHudBackground,
      ),
      (name: 'overlayHandleShadow', color: AppChromeColors.overlayHandleShadow),
      (name: 'genderFemale', color: AppChromeColors.genderFemale),
      (name: 'genderMale', color: AppChromeColors.genderMale),
      (name: 'genderOther', color: AppChromeColors.genderOther),
      (name: 'windowsCloseHover', color: AppChromeColors.windowsCloseHover),
      (name: 'windowsClosePressed', color: AppChromeColors.windowsClosePressed),
      (
        name: 'boardLightReferenceChrome',
        color: AppChromeColors.boardLightReferenceChrome,
      ),
      (name: 'boardImageLink', color: AppChromeColors.boardImageLink),
    ];

    const breakpointTokens = <({String name, double width})>[
      (
        name: 'compactSplitMinWidth',
        width: AppLayoutBreakpoints.compactSplitMinWidth,
      ),
      (
        name: 'onboardingWideMinWidth',
        width: AppLayoutBreakpoints.onboardingWideMinWidth,
      ),
      (
        name: 'studioWideMinWidth',
        width: AppLayoutBreakpoints.studioWideMinWidth,
      ),
    ];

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
      (name: 'medium', value: AppMotionDurations.medium),
      (name: 'tactileRelease', value: AppMotionDurations.tactileRelease),
      (name: 'elasticPillGlide', value: AppMotionDurations.elasticPillGlide),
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
                            final shadowLabel = l10n
                                .tokenInspectorShadowScaleBadge(
                                  colors.shadowScale.toStringAsFixed(2),
                                );
                            return Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: AppSpacing.xs,
                              alignment: isNarrowHeader
                                  ? WrapAlignment.start
                                  : WrapAlignment.end,
                              children: [
                                AppTooltip(
                                  message: l10n.tokenInspectorTapToToggle,
                                  child: AppTactilePressable(
                                    tier: AppTactileTier.row,
                                    focusBorderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                    onTap: _cycleThemeModeOverride,
                                    child: AppBadge(
                                      label: themeLabel,
                                      variant:
                                          debug.themeModeOverride.value != null
                                          ? AppBadgeVariant.primary
                                          : AppBadgeVariant.neutral,
                                      shape: AppBadgeShape.pill,
                                      animate: false,
                                    ),
                                  ),
                                ),
                                AppTooltip(
                                  message: l10n.tokenInspectorTapToToggle,
                                  child: AppTactilePressable(
                                    tier: AppTactileTier.row,
                                    focusBorderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                    onTap: _cycleShadowScaleOverride,
                                    child: AppBadge(
                                      label: shadowLabel,
                                      variant:
                                          debug.shadowScaleOverride.value !=
                                              null
                                          ? AppBadgeVariant.primary
                                          : AppBadgeVariant.neutral,
                                      shape: AppBadgeShape.pill,
                                      animate: false,
                                    ),
                                  ),
                                ),
                                AppTooltip(
                                  message: l10n.tokenInspectorTapToToggle,
                                  child: AppTactilePressable(
                                    tier: AppTactileTier.row,
                                    focusBorderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                    onTap: () =>
                                        _toggleGlassEffectOverride(context),
                                    child: AppBadge(
                                      label: context.isGlassEffectEnabled
                                          ? l10n.tokenInspectorGlassOn
                                          : l10n.tokenInspectorGlassOff,
                                      variant: context.isGlassEffectEnabled
                                          ? AppBadgeVariant.primary
                                          : AppBadgeVariant.neutral,
                                      shape: AppBadgeShape.pill,
                                      animate: false,
                                    ),
                                  ),
                                ),
                                AppTooltip(
                                  message: l10n.tokenInspectorTapToToggle,
                                  child: AppTactilePressable(
                                    tier: AppTactileTier.row,
                                    focusBorderRadius: BorderRadius.circular(
                                      AppRadius.pill,
                                    ),
                                    onTap: () =>
                                        _toggleSurfaceBordersOverride(context),
                                    child: AppBadge(
                                      label: context.showSurfaceBorders
                                          ? l10n.tokenInspectorBordersOn
                                          : l10n.tokenInspectorBordersOff,
                                      variant: context.showSurfaceBorders
                                          ? AppBadgeVariant.primary
                                          : AppBadgeVariant.neutral,
                                      shape: AppBadgeShape.pill,
                                      animate: false,
                                    ),
                                  ),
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

                                // 1b. AppChromeColors static chrome & overlay tokens
                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionChromeColors(
                                    chromeColors.length,
                                  ),
                                  child: Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: [
                                      for (final token in chromeColors)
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
                                          child: AppTactilePressable(
                                            tier: AppTactileTier.row,
                                            focusBorderRadius:
                                                BorderRadius.circular(
                                                  AppRadius.sm,
                                                ),
                                            onTap: () => unawaited(
                                              _copyTokenValue(
                                                'AppSpacing.${step.name} (${_formatDp(step.value)})',
                                              ),
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: AppSpacing.xxs,
                                                  ),
                                              child: Row(
                                                children: [
                                                  SizedBox(
                                                    width: 64,
                                                    child: Text(
                                                      step.name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: AppTheme.monoStyle(
                                                        fontSize: 11.5,
                                                        color:
                                                            colors.textPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: LayoutBuilder(
                                                      builder: (context, barConstraints) {
                                                        final barWidth = math
                                                            .min(
                                                              step.value * 4,
                                                              barConstraints
                                                                  .maxWidth,
                                                            );
                                                        return Align(
                                                          alignment: Alignment
                                                              .centerLeft,
                                                          child: Container(
                                                            width: barWidth,
                                                            height: 12,
                                                            decoration:
                                                                BoxDecoration(
                                                                  color: colors
                                                                      .primary,
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        AppRadius
                                                                            .xs,
                                                                      ),
                                                                ),
                                                          ),
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                  const SizedBox(
                                                    width: AppSpacing.sm,
                                                  ),
                                                  Text(
                                                    '${step.value.toStringAsFixed(0)} dp',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AppTheme.monoStyle(
                                                      fontSize: 11,
                                                      color: colors.textMuted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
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
                                        AppTactilePressable(
                                          tier: AppTactileTier.row,
                                          focusBorderRadius:
                                              BorderRadius.circular(step.value),
                                          onTap: () => unawaited(
                                            _copyTokenValue(
                                              'AppRadius.${step.name} (${_formatDp(step.value)})',
                                            ),
                                          ),
                                          child: Container(
                                            width: 84,
                                            padding: const EdgeInsets.all(
                                              AppSpacing.sm,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.elevatedBackground,
                                              borderRadius:
                                                  BorderRadius.circular(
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
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppTheme.monoStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.textPrimary,
                                                  ),
                                                ),
                                                Text(
                                                  _formatDp(step.value),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: AppTheme.monoStyle(
                                                    fontSize: 10,
                                                    color: colors.textMuted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),

                                _InspectorSection(
                                  title: l10n.tokenInspectorSectionBreakpoints(
                                    breakpointTokens.length,
                                  ),
                                  child: Builder(
                                    builder: (context) {
                                      final viewportWidth = MediaQuery.sizeOf(
                                        context,
                                      ).width;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            l10n.tokenInspectorCurrentViewport(
                                              viewportWidth.toStringAsFixed(0),
                                            ),
                                            style: AppTheme.monoStyle(
                                              fontSize: 11,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                          const SizedBox(height: AppSpacing.sm),
                                          Wrap(
                                            spacing: AppSpacing.sm,
                                            runSpacing: AppSpacing.sm,
                                            children: [
                                              for (final bp in breakpointTokens)
                                                _TokenChipTile(
                                                  name: bp.name,
                                                  value:
                                                      '${_formatDp(bp.width)}${viewportWidth >= bp.width ? ' ✓' : ''}',
                                                  highlightWarning:
                                                      viewportWidth >= bp.width,
                                                  onTap: () => unawaited(
                                                    _copyTokenValue(
                                                      'AppLayoutBreakpoints.${bp.name} (${_formatDp(bp.width)})',
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      );
                                    },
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
