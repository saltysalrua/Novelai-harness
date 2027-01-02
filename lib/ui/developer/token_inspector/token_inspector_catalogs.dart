part of 'design_token_inspector_page.dart';

String _formatDp(double value) => value == value.roundToDouble()
    ? '${value.toStringAsFixed(0)}dp'
    : '${value.toStringAsFixed(1)}dp';

String _hexOf(Color color) {
  final argb = color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();
  return '#$argb';
}

double _contrastRatio(Color fg, Color bg) {
  final compositedFg = fg.a < 1.0 ? Color.alphaBlend(fg, bg) : fg;
  final l1 = compositedFg.computeLuminance();
  final l2 = bg.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

Map<String, List<({String name, Color color})>> _buildColorGroups(
  BuildContext context,
) {
  final l10n = context.l10n;
  final colors = context.colors;
  return <String, List<({String name, Color color})>>{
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
}

List<({String label, Color fg, Color bg})> _buildContrastPairs(
  BuildContext context,
) {
  final colors = context.colors;
  return <({String label, Color fg, Color bg})>[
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
}

List<({String name, String value, String copy})> _buildMotionSpringTokens() {
  return <({String name, String value, String copy})>[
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
}

const _chromeColors = <({String name, Color color})>[
  (name: 'bootFailureBackground', color: AppChromeColors.bootFailureBackground),
  (
    name: 'bootFailureWarningIcon',
    color: AppChromeColors.bootFailureWarningIcon,
  ),
  (name: 'bootFailureTitleText', color: AppChromeColors.bootFailureTitleText),
  (name: 'bootFailureHintText', color: AppChromeColors.bootFailureHintText),
  (
    name: 'bootFailureCardBackground',
    color: AppChromeColors.bootFailureCardBackground,
  ),
  (name: 'bootFailureCardBorder', color: AppChromeColors.bootFailureCardBorder),
  (name: 'bootFailureErrorText', color: AppChromeColors.bootFailureErrorText),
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
  (name: 'overlayBadgeBackdrop', color: AppChromeColors.overlayBadgeBackdrop),
  (name: 'overlayPillBackdrop', color: AppChromeColors.overlayPillBackdrop),
  (name: 'overlayGlassHighlight', color: AppChromeColors.overlayGlassHighlight),
  (name: 'overlaySubtleBorder', color: AppChromeColors.overlaySubtleBorder),
  (name: 'overlayGridLine', color: AppChromeColors.overlayGridLine),
  (name: 'overlayGuideLine', color: AppChromeColors.overlayGuideLine),
  (name: 'overlayHudBorder', color: AppChromeColors.overlayHudBorder),
  (name: 'onDarkOverlayMuted', color: AppChromeColors.onDarkOverlayMuted),
  (name: 'overlayScrim', color: AppChromeColors.overlayScrim),
  (name: 'overlayHudBackground', color: AppChromeColors.overlayHudBackground),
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

const _breakpointTokens = <({String name, double width})>[
  (
    name: 'compactSplitMinWidth',
    width: AppLayoutBreakpoints.compactSplitMinWidth,
  ),
  (
    name: 'onboardingWideMinWidth',
    width: AppLayoutBreakpoints.onboardingWideMinWidth,
  ),
  (name: 'studioWideMinWidth', width: AppLayoutBreakpoints.studioWideMinWidth),
];

const _spacingSteps = <({String name, double value})>[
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

const _radiusSteps = <({String name, double value})>[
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

const _opacityTokens = <({String name, double value})>[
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

const _motionDurationTokens = <({String name, Duration value})>[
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
  (name: 'questionAutoAdvance', value: AppMotionDurations.questionAutoAdvance),
  (name: 'staggerExit', value: AppMotionDurations.staggerExit),
  (name: 'scrollbarTrackJump', value: AppMotionDurations.scrollbarTrackJump),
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
  (name: 'iconSemanticRefresh', value: AppMotionDurations.iconSemanticRefresh),
  (name: 'verySlow', value: AppMotionDurations.verySlow),
  (name: 'tooltipChromeDelay', value: AppMotionDurations.tooltipChromeDelay),
  (name: 'searchClearDissolve', value: AppMotionDurations.searchClearDissolve),
  (name: 'hoverTiltReturn', value: AppMotionDurations.hoverTiltReturn),
  (name: 'matrixCycle', value: AppMotionDurations.matrixCycle),
  (name: 'shimmer', value: AppMotionDurations.shimmer),
];

const _motionCurveTokens = <({String name, bool overshoot})>[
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

const _motionGeometryTokens = <({String family, String name, String value})>[
  (family: 'Distances', name: 'micro', value: '${AppMotionDistances.micro}dp'),
  (family: 'Distances', name: 'small', value: '${AppMotionDistances.small}dp'),
  (family: 'Distances', name: 'base', value: '${AppMotionDistances.base}dp'),
  (
    family: 'Distances',
    name: 'medium',
    value: '${AppMotionDistances.medium}dp',
  ),
  (family: 'Distances', name: 'toast', value: '${AppMotionDistances.toast}dp'),
  (
    family: 'Distances',
    name: 'narrowSlide',
    value: '${AppMotionDistances.narrowSlide}dp',
  ),
  (family: 'Distances', name: 'large', value: '${AppMotionDistances.large}dp'),
  (family: 'Distances', name: 'panel', value: '${AppMotionDistances.panel}dp'),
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
  (family: 'Scales', name: 'dropdown', value: '${AppMotionScales.dropdown}×'),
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
  (family: 'Scales', name: 'tactileL1', value: '${AppMotionScales.tactileL1}×'),
  (family: 'Scales', name: 'tactileL2', value: '${AppMotionScales.tactileL2}×'),
  (family: 'Scales', name: 'tactileL3', value: '${AppMotionScales.tactileL3}×'),
  (family: 'Scales', name: 'tactileL4', value: '${AppMotionScales.tactileL4}×'),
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
