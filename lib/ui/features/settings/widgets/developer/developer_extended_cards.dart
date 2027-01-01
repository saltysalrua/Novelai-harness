import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_autocomplete_panel.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_bounded_image.dart';
import 'package:novelai_harness/ui/core/widgets/app_control_flow.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_drop_target_overlay.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';
import 'package:novelai_harness/ui/core/widgets/app_overlay_transition_shell.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_resize_divider.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_split_preview_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_tone_scope.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_thumbnail_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/app_viewport_hud.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/core/widgets/resizable_three_split_view.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/core/widgets/zoom_safe_scrollable_selection.dart';
import 'package:novelai_harness/ui/features/settings/widgets/developer/developer_board_canvas.dart';

/// 1x1 像素演示用 PNG（纯内存字节，无磁盘或网络依赖）
final Uint8List _kDemoPngBytes = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG signature
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
  0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, // IDAT
  0x54, 0x08, 0xD7, 0x63, 0x60, 0x80, 0x98, 0x01,
  0x00, 0x01, 0x29, 0x00, 0x9D, 0x89, 0x49, 0x2F,
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, // IEND
  0xAE, 0x42, 0x60, 0x82,
]);

/// 扩展原子节点 1：布局分栏、边缘渐隐、稳定滚动条与全部 5 种浮动坞表面预设
class DeveloperLayoutChromeShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperLayoutChromeShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperLayoutChromeShowcase> createState() =>
      _DeveloperLayoutChromeShowcaseState();
}

class _DeveloperLayoutChromeShowcaseState
    extends State<DeveloperLayoutChromeShowcase> {
  final ScrollController _stableScrollController = ScrollController();
  bool _leftCollapsed = false;
  double _resizeTrackWidth = 140;
  double _dockGlassStrength = 1.0;
  double _dockRevealOpacity = 1.0;

  @override
  void didUpdateWidget(covariant DeveloperLayoutChromeShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() => _leftCollapsed = !_leftCollapsed);
    }
  }

  @override
  void dispose() {
    _stableScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeveloperSectionLabel(
          title: 'ResizableThreeSplitView & AppResizeDivider',
          trailing: AppActionButton(
            label: _leftCollapsed ? 'Expand L' : 'Collapse L',
            stableLabels: const <String>['Expand L', 'Collapse L'],
            variant: AppActionButtonVariant.ghost,
            onPressed: () => setState(() => _leftCollapsed = !_leftCollapsed),
          ),
        ),
        Container(
          height: 108,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: ResizableThreeSplitView(
            initialLeftWidth: 96,
            minLeftWidth: 72,
            maxLeftWidth: 132,
            minCenterWidth: 110,
            initialRightWidth: 96,
            minRightWidth: 72,
            maxRightWidth: 132,
            leftCollapsed: _leftCollapsed,
            leftChild: _SplitPaneBox(label: 'Left', color: colors.primaryTint),
            centerChild: _SplitPaneBox(
              label: 'Center',
              color: colors.cardBackground,
            ),
            rightChild: _SplitPaneBox(
              label: 'Right',
              color: colors.mutedBackground,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          height: 36,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          child: Row(
            children: [
              SizedBox(
                width: _resizeTrackWidth,
                child: Center(
                  child: Text(
                    '${_resizeTrackWidth.round()}px',
                    style: AppTheme.monoStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
              AppResizeDivider(
                axis: Axis.horizontal,
                tooltip: 'Drag to resize',
                onDelta: (delta) => setState(() {
                  _resizeTrackWidth = (_resizeTrackWidth + delta).clamp(
                    80.0,
                    260.0,
                  );
                }),
                onReset: () => setState(() => _resizeTrackWidth = 140),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    'AppResizeDivider',
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'Scrims, AppScrollFadeEdge & StableScrollbar',
        ),
        Container(
          height: 136,
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              AppFloatingHeaderScrimShell(
                scrimHeight: 38,
                fit: StackFit.expand,
                header: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.xsSm,
                  ),
                  child: Text(
                    'Floating Header Scrim',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                child: AppScrollFadeEdge(
                  height: AppEdgeScrim.heightXs,
                  child: StableScrollbar(
                    controller: _stableScrollController,
                    child: ListView.builder(
                      controller: _stableScrollController,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.smMd,
                        AppSpacing.xxl + AppSpacing.sm,
                        AppSpacing.smMd,
                        AppSpacing.xxl + AppSpacing.sm,
                      ),
                      itemCount: 8,
                      itemBuilder: (context, index) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Text(
                          'Scrollable Row #${index + 1}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: AppFloatingFooterScrim(
                  scrimHeight: 34,
                  useSafeArea: false,
                  footer: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xs,
                    ),
                    child: Text(
                      'Floating Footer Scrim',
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppFloatingDockSurface (5 presets)',
        ),
        AppNumberSlider(
          title: context.l10n.devBoardDockGlassStrength,
          value: _dockGlassStrength,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          fractionDigits: 2,
          onChanged: (v) => setState(() => _dockGlassStrength = v),
        ),
        const SizedBox(height: AppSpacing.xs),
        AppNumberSlider(
          title: context.l10n.devBoardDockRevealOpacity,
          value: _dockRevealOpacity,
          min: 0.0,
          max: 1.0,
          step: 0.05,
          fractionDigits: 2,
          onChanged: (v) => setState(() => _dockRevealOpacity = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.surfaceBorder,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _DockBackdropPainter(
                      accentColor: colors.accent,
                      tintColor: colors.primaryTint,
                      surfaceColor: colors.elevatedBackground,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final surface in AppFloatingDockSurface.values)
                        AppFloatingDock(
                          surface: surface,
                          glassStrength: _dockGlassStrength,
                          revealOpacity: AlwaysStoppedAnimation<double>(
                            _dockRevealOpacity,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.smMd,
                            vertical: AppSpacing.xsSm,
                          ),
                          child: Text(
                            surface.name,
                            style: AppTheme.monoStyle(
                              fontSize: 11,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                    ],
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

class _SplitPaneBox extends StatelessWidget {
  final String label;
  final Color color;

  const _SplitPaneBox({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: context.colors.textSecondary,
        ),
      ),
    );
  }
}

/// 扩展原子节点 2：媒体缩略图、拖拽覆盖层、弹窗外壳、自动补全与基础排版表面
class DeveloperMediaDialogsShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMediaDialogsShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMediaDialogsShowcase> createState() =>
      _DeveloperMediaDialogsShowcaseState();
}

class _DeveloperMediaDialogsShowcaseState
    extends State<DeveloperMediaDialogsShowcase> {
  bool _isDraggingDrop = false;
  bool _overlayVisible = true;
  bool _thumbSelected = true;
  bool _numericFocused = true;
  int _autocompleteIndex = 0;

  static const List<String> _suggestions = <String>[
    'masterpiece, best quality',
    'cinematic lighting, depth of field',
    'soft pastel palette, painterly',
  ];

  @override
  void didUpdateWidget(covariant DeveloperMediaDialogsShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _isDraggingDrop = !_isDraggingDrop;
        _overlayVisible = !_overlayVisible;
        _thumbSelected = !_thumbSelected;
        _numericFocused = !_numericFocused;
        _autocompleteIndex = (_autocompleteIndex + 1) % _suggestions.length;
      });
    }
  }

  Future<void> _openDialogScaffoldDemo() {
    return showAppModalDialog<void>(
      context: context,
      builder: (ctx) => AppDialogScaffold(
        title: 'AppDialogScaffold',
        subtitle: 'minimalChrome: true',
        width: 440,
        minimalChrome: true,
        onClose: () => Navigator.of(ctx).pop(),
        body: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'Unified modal dialog scaffold with two-stage Escape guard and minimal chrome.',
            style: TextStyle(fontSize: 13, color: ctx.colors.textSecondary),
          ),
        ),
        actions: [
          AppActionButton(
            label: 'Close',
            variant: AppActionButtonVariant.primary,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _openSplitPreviewDemo() {
    return showAppModalDialog<void>(
      context: context,
      builder: (ctx) => AppSplitPreviewDialog(
        width: 680,
        height: 420,
        onClose: () => Navigator.of(ctx).pop(),
        previewPane: Container(
          color: ctx.colors.elevatedBackground,
          alignment: Alignment.center,
          child: const Icon(Icons.image_outlined, size: 40),
        ),
        detailPane: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppSectionHeader(
                title: 'AppSplitPreviewDialog',
                subtitle: '9:11 desktop split with <720px narrow fallback',
              ),
              const Spacer(),
              Align(
                alignment: Alignment.centerRight,
                child: AppActionButton(
                  label: 'Close',
                  variant: AppActionButtonVariant.primary,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
        narrowBuilder: (ctx, _) => Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.image_outlined, size: 32),
              const SizedBox(height: AppSpacing.md),
              AppActionButton(
                label: 'Close',
                variant: AppActionButtonVariant.primary,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHeader(
          title: 'AppSectionHeader & Media',
          subtitle: 'AppThumbnailCard, AppBoundedImage & AppDropTargetOverlay',
        ),
        Row(
          children: [
            SizedBox(
              width: 84,
              child: AppThumbnailCard(
                imageBytes: _kDemoPngBytes,
                isSelected: _thumbSelected,
                badgeLabel: 'PNG',
                onTap: () => setState(() => _thumbSelected = !_thumbSelected),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: context.surfaceBorder,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppBoundedImage(
                    bytes: _kDemoPngBytes,
                    cacheWidth: 64,
                    fit: BoxFit.cover,
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      color: colors.cardBackground.withValues(
                        alpha: AppOpacity.mutedHoverStrong,
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xxs,
                      ),
                      child: Text(
                        'Bounded',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _isDraggingDrop = !_isDraggingDrop),
                child: Container(
                  height: 84,
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: context.surfaceBorder,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: Text(
                          'Tap to toggle DropOverlay',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                      AppDropTargetOverlay(
                        isDragging: _isDraggingDrop,
                        title: 'Drop Image',
                        subtitle: 'Import metadata',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppDialogScaffold & AppSplitPreviewDialog',
        ),
        AppControlFlow(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppActionButton(
              label: 'DialogScaffold',
              icon: Icons.web_asset_outlined,
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openDialogScaffoldDemo()),
            ),
            AppActionButton(
              label: 'SplitPreview',
              icon: Icons.vertical_split_outlined,
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openSplitPreviewDemo()),
            ),
            AppActionButton(
              label: _overlayVisible ? 'Hide Shell' : 'Show Shell',
              stableLabels: const <String>['Show Shell', 'Hide Shell'],
              variant: AppActionButtonVariant.tonal,
              onPressed: () =>
                  setState(() => _overlayVisible = !_overlayVisible),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AppOverlayTransitionShell(
          visible: _overlayVisible,
          child: AppAutocompletePanel<String>(
            items: _suggestions,
            selectedIndex: _autocompleteIndex,
            maxHeight: 116,
            onSelect: (item) {
              final idx = _suggestions.indexOf(item);
              if (idx >= 0) setState(() => _autocompleteIndex = idx);
            },
            onHover: (idx) => setState(() => _autocompleteIndex = idx),
            itemBuilder: (ctx, item, idx, selected) => Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.xsSm,
              ),
              color: selected ? ctx.colors.primaryTint : Colors.transparent,
              child: Text(
                item,
                style: TextStyle(
                  fontSize: 11.5,
                  color: selected ? ctx.colors.primary : ctx.colors.textPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppTactileSurface & AppNumericInputFrame',
        ),
        Row(
          children: [
            Expanded(
              child: AppTactileSurface(
                tier: AppTactileTier.row,
                borderRadius: BorderRadius.circular(AppRadius.md),
                backgroundColor: colors.elevatedBackground,
                borderColor: context.surfaceBorderColor,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smMd,
                  vertical: AppSpacing.sm,
                ),
                onTap: () => setState(() => _numericFocused = !_numericFocused),
                child: Text(
                  'AppTactileSurface (tap)',
                  style: TextStyle(fontSize: 11.5, color: colors.textPrimary),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppNumericInputFrame(
              width: 92,
              height: 34,
              isFocused: _numericFocused,
              alignment: Alignment.center,
              child: Text(
                '1024',
                style: AppTheme.monoStyle(
                  fontSize: 12,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 扩展原子节点 3：动效曲线与反向翻转曲线巡检器（仅使用几何位移，避免过冲曲线进入透明/模糊通道）
class DeveloperMotionCurvesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperMotionCurvesShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperMotionCurvesShowcase> createState() =>
      _DeveloperMotionCurvesShowcaseState();
}

class _DeveloperMotionCurvesShowcaseState
    extends State<DeveloperMotionCurvesShowcase>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotionDurations.verySlow,
  );
  bool _atEnd = false;

  static const List<({String name, Curve curve, String tag})> _curves = [
    (name: 'smoothOut', curve: AppMotionCurves.smoothOut, tag: 'standard'),
    (name: 'decelerate', curve: AppMotionCurves.decelerate, tag: 'standard'),
    (
      name: 'desktopMorph',
      curve: AppMotionCurves.desktopMorph,
      tag: 'standard',
    ),
    (name: 'bounce', curve: AppMotionCurves.bounce, tag: 'overshoot'),
    (
      name: 'tactileBounce',
      curve: AppMotionCurves.tactileBounce,
      tag: 'overshoot',
    ),
    (name: 'segmentSnap', curve: AppMotionCurves.segmentSnap, tag: 'overshoot'),
    (
      name: 'smoothOutReverse',
      curve: AppMotionCurves.smoothOutReverse,
      tag: 'flipped',
    ),
    (
      name: 'closeEaseReverse',
      curve: AppMotionCurves.closeEaseReverse,
      tag: 'flipped',
    ),
    (
      name: 'morphOutReverse',
      curve: AppMotionCurves.morphOutReverse,
      tag: 'flipped',
    ),
  ];

  @override
  void didUpdateWidget(covariant DeveloperMotionCurvesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      _replay();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _replay() {
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.verySlow,
    );
    _controller.duration = duration;
    setState(() => _atEnd = !_atEnd);
    if (duration == Duration.zero) {
      _controller.value = _atEnd ? 1.0 : 0.0;
    } else if (_atEnd) {
      _controller.forward(from: 0.0);
    } else {
      _controller.reverse(from: 1.0);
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
          title: 'AppMotionCurves · Geometry-Only Tracks',
          trailing: AppActionButton(
            label: l10n.devBoardActionReplay,
            icon: Icons.replay_rounded,
            variant: AppActionButtonVariant.tonal,
            onPressed: _replay,
          ),
        ),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in _curves)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
                    child: _CurveTrackRow(
                      name: item.name,
                      tag: item.tag,
                      progress: item.curve.transform(_controller.value),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Overshoot curves drive Transform.translate only (never Opacity or blur).',
          style: TextStyle(fontSize: 11, color: colors.textMuted),
        ),
      ],
    );
  }
}

class _CurveTrackRow extends StatelessWidget {
  final String name;
  final String tag;
  final double progress;

  const _CurveTrackRow({
    required this.name,
    required this.tag,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dotColor = switch (tag) {
      'overshoot' => colors.warning,
      'flipped' => colors.info,
      _ => colors.primary,
    };

    return Row(
      children: [
        SizedBox(
          width: 126,
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.monoStyle(fontSize: 11, color: colors.textPrimary),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const dotSize = 10.0;
              final travel = (constraints.maxWidth - dotSize - 24).clamp(
                16.0,
                double.infinity,
              );
              final dx = 12 + progress * travel;
              return Container(
                height: 20,
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: context.surfaceBorder,
                ),
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: Offset(dx, 0),
                  child: Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        AppBadge(
          label: tag,
          variant: tag == 'overshoot'
              ? AppBadgeVariant.warning
              : (tag == 'flipped'
                    ? AppBadgeVariant.neutral
                    : AppBadgeVariant.primary),
          shape: AppBadgeShape.pill,
          animate: false,
        ),
      ],
    );
  }
}

/// 扩展原子节点 4：AppSurfaceToneScope 对比矩阵、全部 6 种 AppDropdownVariant 与 AppPopoverListView
class DeveloperSurfaceDropdownsShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperSurfaceDropdownsShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperSurfaceDropdownsShowcase> createState() =>
      _DeveloperSurfaceDropdownsShowcaseState();
}

class _DeveloperSurfaceDropdownsShowcaseState
    extends State<DeveloperSurfaceDropdownsShowcase> {
  final TextEditingController _cardSearch = TextEditingController();
  final TextEditingController _elevatedSearch = TextEditingController();
  String _toneCardValue = 'euler';
  String _toneElevatedValue = 'euler';
  String _variantValue = 'euler';
  String _searchableValue = 'k_euler_ancestral';
  int _popoverMode = 0;

  static const List<AppDropdownItem<String>> _shortItems = [
    AppDropdownItem(value: 'euler', label: 'Euler'),
    AppDropdownItem(value: 'dpmpp', label: 'DPM++'),
    AppDropdownItem(value: 'ddim', label: 'DDIM'),
  ];

  static const List<AppDropdownItem<String>> _searchableItems = [
    AppDropdownItem(value: 'k_euler_ancestral', label: 'Euler Ancestral'),
    AppDropdownItem(value: 'k_euler', label: 'Euler'),
    AppDropdownItem(value: 'k_dpmpp_2s_ancestral', label: 'DPM++ 2S Ancestral'),
    AppDropdownItem(value: 'k_dpmpp_2m', label: 'DPM++ 2M'),
    AppDropdownItem(value: 'k_dpmpp_2m_sde', label: 'DPM++ 2M SDE'),
    AppDropdownItem(value: 'k_dpmpp_sde', label: 'DPM++ SDE'),
    AppDropdownItem(value: 'ddim_v3', label: 'DDIM v3'),
    AppDropdownItem(value: 'uni_pc', label: 'UniPC'),
    AppDropdownItem(value: 'lcm', label: 'LCM'),
  ];

  @override
  void didUpdateWidget(covariant DeveloperSurfaceDropdownsShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      setState(() {
        _variantValue = _variantValue == 'euler'
            ? 'dpmpp'
            : (_variantValue == 'dpmpp' ? 'ddim' : 'euler');
        _popoverMode = (_popoverMode + 1) % 3;
      });
    }
  }

  @override
  void dispose() {
    _cardSearch.dispose();
    _elevatedSearch.dispose();
    super.dispose();
  }

  Future<void> _openAnchoredPopoverDemo(BuildContext anchorContext) async {
    final l10n = context.l10n;
    final options = <({IconData icon, String label})>[
      (
        icon: Icons.analytics_outlined,
        label: l10n.devBoardAnchoredPopoverOptionInspect,
      ),
      (
        icon: Icons.copy_all_rounded,
        label: l10n.devBoardAnchoredPopoverOptionDuplicate,
      ),
      (
        icon: Icons.restart_alt_rounded,
        label: l10n.devBoardAnchoredPopoverOptionReset,
      ),
    ];
    final picked = await showAnchoredPopover<String>(
      context: anchorContext,
      preferAbove: false,
      minWidth: 210,
      maxWidth: 256,
      maxHeight: 220,
      builder: (popoverCtx) {
        final popoverColors = popoverCtx.colors;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Text(
                  l10n.devBoardAnchoredPopoverHeader,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: popoverColors.textMuted,
                  ),
                ),
              ),
              for (final opt in options)
                InkWell(
                  onTap: () => Navigator.of(popoverCtx).pop(opt.label),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xsSm,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          opt.icon,
                          size: 14,
                          color: popoverColors.textSecondary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 12,
                              color: popoverColors.textPrimary,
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
      },
    );
    if (!mounted || picked == null) return;
    showAppToast(context, message: picked, tone: AppToastTone.info);
  }

  Widget _buildToneColumn({
    required BuildContext context,
    required AppSurfaceTone tone,
    required String title,
    required TextEditingController searchController,
    required String dropdownValue,
    required ValueChanged<String> onDropdownChanged,
  }) {
    final colors = context.colors;
    return Expanded(
      child: AppSurfaceToneScope(
        tone: tone,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: tone == AppSurfaceTone.elevated
                ? colors.elevatedBackground
                : colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: AppTheme.monoStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: AppActionButton(
                      label: 'Tonal',
                      variant: AppActionButtonVariant.tonal,
                      onPressed: () {},
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.tune_rounded,
                    size: 30,
                    variant: AppIconButtonVariant.outlined,
                    tooltip: title,
                    onPressed: () {},
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              AppSearchField(controller: searchController, hintText: 'Filter…'),
              const SizedBox(height: AppSpacing.xs),
              AppDropdown<String>(
                value: dropdownValue,
                variant: AppDropdownVariant.compact,
                items: _shortItems,
                onChanged: onDropdownChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final useFixedExtent = _popoverMode == 0;
    final itemCount = _popoverMode == 1 ? 3 : 8;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DeveloperSectionLabel(
          title: 'AppSurfaceToneScope (card vs elevated)',
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildToneColumn(
              context: context,
              tone: AppSurfaceTone.card,
              title: 'tone: card',
              searchController: _cardSearch,
              dropdownValue: _toneCardValue,
              onDropdownChanged: (v) => setState(() => _toneCardValue = v),
            ),
            const SizedBox(width: AppSpacing.sm),
            _buildToneColumn(
              context: context,
              tone: AppSurfaceTone.elevated,
              title: 'tone: elevated',
              searchController: _elevatedSearch,
              dropdownValue: _toneElevatedValue,
              onDropdownChanged: (v) => setState(() => _toneElevatedValue = v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppDropdownVariant (all 6) & Searchable',
        ),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final variant in AppDropdownVariant.values)
              AppDropdown<String>(
                value: _variantValue,
                variant: variant,
                width: 118,
                items: [
                  for (final item in _shortItems)
                    AppDropdownItem(
                      value: item.value,
                      label: '${variant.name}:${item.label}',
                    ),
                ],
                onChanged: (v) => setState(() => _variantValue = v),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AppDropdown<String>(
          value: _searchableValue,
          variant: AppDropdownVariant.standard,
          items: _searchableItems,
          onChanged: (v) => setState(() => _searchableValue = v),
        ),
        const SizedBox(height: AppSpacing.md),
        const DeveloperSectionLabel(
          title: 'AppPopoverListView (fixed vs shrinkWrapThreshold)',
        ),
        AppSegmentedPillBar<int>(
          selectedValue: _popoverMode,
          variant: AppPillVariant.soft,
          scrollable: true,
          items: const [
            AppSegmentedItem(value: 0, label: 'Fixed 32px'),
            AppSegmentedItem(value: 1, label: 'Var (3≤4)'),
            AppSegmentedItem(value: 2, label: 'Var (8>4)'),
          ],
          onValueChanged: (v) => setState(() => _popoverMode = v),
        ),
        const SizedBox(height: AppSpacing.xsSm),
        Container(
          constraints: const BoxConstraints(maxHeight: 112),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: AppPopoverListView(
            itemCount: itemCount,
            itemExtent: useFixedExtent ? 32.0 : null,
            shrinkWrapThreshold: 4,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      useFixedExtent
                          ? 'Fixed Row #${index + 1}'
                          : 'Variable Row #${index + 1}${index.isOdd ? "\nSecond line preview" : ""}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    useFixedExtent ? '32px' : 'auto',
                    style: AppTheme.monoStyle(
                      fontSize: 10,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(
          title: context.l10n.devBoardAnchoredPopoverDemo,
          trailing: Builder(
            builder: (anchorCtx) => AppActionButton(
              label: context.l10n.devBoardAnchoredPopoverTrigger,
              icon: Icons.open_in_new_rounded,
              variant: AppActionButtonVariant.outlined,
              onPressed: () => unawaited(_openAnchoredPopoverDemo(anchorCtx)),
            ),
          ),
        ),
      ],
    );
  }
}

/// 扩展原子节点 5：AppPanGestureRegion 二维拖拽手势实验室
class DeveloperPanGesturesShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperPanGesturesShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperPanGesturesShowcase> createState() =>
      _DeveloperPanGesturesShowcaseState();
}

class _DeveloperPanGesturesShowcaseState
    extends State<DeveloperPanGesturesShowcase> {
  static const double _padHeight = 148.0;

  final ValueNotifier<({Offset norm, String phase, int events})> _state =
      ValueNotifier<({Offset norm, String phase, int events})>((
        norm: const Offset(0.5, 0.5),
        phase: 'idle',
        events: 0,
      ));

  @override
  void didUpdateWidget(covariant DeveloperPanGesturesShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      final step = widget.triggerAllEpoch % 4;
      final preset = switch (step) {
        0 => const Offset(0.5, 0.5),
        1 => const Offset(0.25, 0.3),
        2 => const Offset(0.75, 0.35),
        _ => const Offset(0.65, 0.72),
      };
      _state.value = (
        norm: preset,
        phase: 'replay',
        events: _state.value.events + 1,
      );
    }
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  void _updateFromLocal(Offset local, double width, String phase) {
    final safeW = width <= 0 ? 1.0 : width;
    final nx = (local.dx / safeW).clamp(0.0, 1.0);
    final ny = (local.dy / _padHeight).clamp(0.0, 1.0);
    _state.value = (
      norm: Offset(nx, ny),
      phase: phase,
      events: _state.value.events + 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder<({Offset norm, String phase, int events})>(
          valueListenable: _state,
          builder: (context, s, _) => DeveloperSectionLabel(
            title: 'AppPanGestureRegion (2D Pad)',
            trailing: AppBadge(
              label: s.phase,
              variant: s.phase == 'cancel'
                  ? AppBadgeVariant.warning
                  : (s.phase == 'update' || s.phase == 'start'
                        ? AppBadgeVariant.primary
                        : AppBadgeVariant.neutral),
              shape: AppBadgeShape.pill,
              animate: false,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final padWidth = constraints.maxWidth;
            return AppPanGestureRegion(
              onTapUp: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'tapUp'),
              onPanDown: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'panDown'),
              onPanStart: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'start'),
              onPanUpdate: (d) =>
                  _updateFromLocal(d.localPosition, padWidth, 'update'),
              onPanEnd: (_) => _state.value = (
                norm: _state.value.norm,
                phase: 'end',
                events: _state.value.events + 1,
              ),
              onPanCancel: () => _state.value = (
                norm: _state.value.norm,
                phase: 'cancel',
                events: _state.value.events + 1,
              ),
              child: Container(
                height: _padHeight,
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: context.surfaceBorder,
                ),
                clipBehavior: Clip.antiAlias,
                child:
                    ValueListenableBuilder<
                      ({Offset norm, String phase, int events})
                    >(
                      valueListenable: _state,
                      builder: (context, s, _) {
                        final dotX = s.norm.dx * padWidth;
                        final dotY = s.norm.dy * _padHeight;
                        return Stack(
                          children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: dotY,
                              child: Container(
                                height: 1,
                                color: colors.borderSubtle,
                              ),
                            ),
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: dotX,
                              child: Container(
                                width: 1,
                                color: colors.borderSubtle,
                              ),
                            ),
                            Positioned(
                              left: dotX - 8,
                              top: dotY - 8,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: colors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.cardBackground,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: AppSpacing.sm,
                              bottom: AppSpacing.xsSm,
                              child: Text(
                                '(${s.norm.dx.toStringAsFixed(2)}, ${s.norm.dy.toStringAsFixed(2)}) · #${s.events}',
                                style: AppTheme.monoStyle(
                                  fontSize: 10.5,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
              ),
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Handles onTapUp, onPanDown/Start/Update/End/Cancel with scroll-equal touch slop.',
          style: TextStyle(fontSize: 11, color: colors.textMuted),
        ),
      ],
    );
  }
}

/// 扩展原子节点 6：AppViewportHud 嵌入式实时预览（支持四角轮换、折叠药丸与缩放预设）
class DeveloperViewportHudShowcase extends StatefulWidget {
  final int triggerAllEpoch;

  const DeveloperViewportHudShowcase({
    super.key,
    required this.triggerAllEpoch,
  });

  @override
  State<DeveloperViewportHudShowcase> createState() =>
      _DeveloperViewportHudShowcaseState();
}

class _DeveloperViewportHudShowcaseState
    extends State<DeveloperViewportHudShowcase> {
  final ScrollController _zoomSelectionScrollController = ScrollController();
  AppViewportHudCorner _corner = AppViewportHudCorner.bottomLeft;
  bool _collapsed = false;
  double _zoom = 1.0;

  @override
  void dispose() {
    _zoomSelectionScrollController.dispose();
    super.dispose();
  }

  void _cycleCorner() {
    const values = AppViewportHudCorner.values;
    setState(() {
      _corner = values[(_corner.index + 1) % values.length];
    });
  }

  @override
  void didUpdateWidget(covariant DeveloperViewportHudShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerAllEpoch != oldWidget.triggerAllEpoch) {
      const values = AppViewportHudCorner.values;
      setState(() {
        _corner = values[(_corner.index + 1) % values.length];
        _collapsed = !_collapsed;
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
          title: 'AppViewportHud (Embedded Preview)',
          trailing: AppBadge(
            label: _corner.name,
            variant: AppBadgeVariant.primary,
            shape: AppBadgeShape.pill,
            animate: false,
          ),
        ),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppActionButton(
              label: l10n.hudCycleCorner,
              icon: Icons.open_with_rounded,
              variant: AppActionButtonVariant.outlined,
              onPressed: _cycleCorner,
            ),
            AppActionButton(
              label: _collapsed ? l10n.hudExpand : l10n.hudCollapse,
              stableLabels: <String>[l10n.hudExpand, l10n.hudCollapse],
              icon: _collapsed
                  ? Icons.unfold_more_rounded
                  : Icons.unfold_less_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => setState(() => _collapsed = !_collapsed),
            ),
            AppSegmentedPillBar<double>(
              selectedValue: _zoom,
              variant: AppPillVariant.soft,
              items: const [
                AppSegmentedItem(value: 0.85, label: '85%'),
                AppSegmentedItem(value: 1.0, label: '100%'),
                AppSegmentedItem(value: 1.25, label: '125%'),
              ],
              onValueChanged: (v) => setState(() => _zoom = v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          height: 268,
          decoration: BoxDecoration(
            color: colors.canvasBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: AppViewportHud(
            zoom: _zoom,
            wideLayoutMinWidth: 900,
            embedded: true,
            corner: _corner,
            collapsed: _collapsed,
            onCycleCorner: _cycleCorner,
            onToggleCollapsed: () => setState(() => _collapsed = !_collapsed),
            onClose: () => setState(() => _collapsed = true),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DeveloperSectionLabel(title: l10n.devBoardZoomSelectionDemo),
        Container(
          height: 84,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: context.surfaceBorder,
          ),
          clipBehavior: Clip.antiAlias,
          child: ZoomSafeScrollableSelection(
            controller: _zoomSelectionScrollController,
            child: ListView(
              controller: _zoomSelectionScrollController,
              padding: const EdgeInsets.all(AppSpacing.smMd),
              children: [
                ZoomSafeSelectableItem(
                  child: Text(
                    l10n.devBoardZoomSelectionSample1,
                    style: TextStyle(fontSize: 11.5, color: colors.textPrimary),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                ZoomSafeSelectableItem(
                  child: Text(
                    l10n.devBoardZoomSelectionSample2,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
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

class _DockBackdropPainter extends CustomPainter {
  final Color accentColor;
  final Color tintColor;
  final Color surfaceColor;

  const _DockBackdropPainter({
    required this.accentColor,
    required this.tintColor,
    required this.surfaceColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = surfaceColor);
    final stripePaint = Paint()
      ..color = accentColor.withValues(alpha: AppOpacity.tintStrong)
      ..strokeWidth = 10;
    for (double x = -size.height; x < size.width + size.height; x += 22) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stripePaint,
      );
    }
    final orbPaint = Paint()
      ..color = tintColor.withValues(alpha: AppOpacity.mutedHoverStrong);
    canvas.drawCircle(
      Offset(size.width * 0.2, size.height * 0.4),
      22,
      orbPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.8, size.height * 0.65),
      26,
      orbPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _DockBackdropPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor ||
      oldDelegate.tintColor != tintColor ||
      oldDelegate.surfaceColor != surfaceColor;
}
