import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/app_developer_debug_controller.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_frame_rate_controller.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';

/// Floating developer Viewport & Render Metrics HUD mounted inside
/// `MaterialApp.builder` when [AppDeveloperDebugController.showViewportHud] is
/// enabled. Also supports embedded preview mode on the Developer Showcase Board.
class AppViewportHud extends StatefulWidget {
  final double zoom;
  final double wideLayoutMinWidth;
  final Size? viewportSize;
  final double? devicePixelRatio;
  final double? textScaleFactor;
  final bool embedded;
  final AppViewportHudCorner? corner;
  final bool? collapsed;
  final VoidCallback? onCycleCorner;
  final VoidCallback? onToggleCollapsed;
  final VoidCallback? onClose;

  const AppViewportHud({
    super.key,
    required this.zoom,
    required this.wideLayoutMinWidth,
    this.viewportSize,
    this.devicePixelRatio,
    this.textScaleFactor,
    this.embedded = false,
    this.corner,
    this.collapsed,
    this.onCycleCorner,
    this.onToggleCollapsed,
    this.onClose,
  });

  @override
  State<AppViewportHud> createState() => _AppViewportHudState();
}

class _AppViewportHudState extends State<AppViewportHud> {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _clearImageCache() {
    AppHaptics.light();
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    setState(() {});
  }

  Alignment _alignmentFor(AppViewportHudCorner corner) => switch (corner) {
    AppViewportHudCorner.topLeft => Alignment.topLeft,
    AppViewportHudCorner.topRight => Alignment.topRight,
    AppViewportHudCorner.bottomRight => Alignment.bottomRight,
    AppViewportHudCorner.bottomLeft => Alignment.bottomLeft,
  };

  static const double _desktopTitleBarHeight = 38.0;
  static const double _mobileBottomDockClearance = 64.0;

  @override
  Widget build(BuildContext context) {
    final debug = AppDeveloperDebugController.instance;
    if (widget.embedded) {
      return _buildHud(context, debug);
    }
    return ListenableBuilder(
      listenable: debug.viewportHudListenable,
      builder: (context, _) => _buildHud(context, debug),
    );
  }

  Widget _buildHud(BuildContext context, AppDeveloperDebugController debug) {
    final colors = context.colors;
    final mq = MediaQuery.of(context);
    final logical = widget.viewportSize ?? mq.size;
    final dpr = widget.devicePixelRatio ?? mq.devicePixelRatio;
    final physW = (logical.width * dpr).round();
    final physH = (logical.height * dpr).round();
    final l10n = context.l10n;
    final isNarrow = logical.width < widget.wideLayoutMinWidth;
    final tier = isNarrow ? l10n.hudNarrow : l10n.hudWide;
    final zoomPct = (widget.zoom * 100).round();
    final maxFps = AppFrameRateController.instance.maxFps.value;
    final fpsCapLabel = maxFps <= 0 ? l10n.hudAuto : '$maxFps FPS';
    final displayHz =
        View.maybeOf(context)?.display.refreshRate ??
        WidgetsBinding
            .instance
            .platformDispatcher
            .displays
            .firstOrNull
            ?.refreshRate ??
        0.0;
    final refreshLabel = displayHz > 0 ? '${displayHz.round()} Hz' : '--';
    final imageCache = PaintingBinding.instance.imageCache;
    final cacheCount = imageCache.currentSize;
    final cacheMaxCount = imageCache.maximumSize;
    final cacheMb = (imageCache.currentSizeBytes / (1024 * 1024))
        .toStringAsFixed(1);
    final cacheMaxMb = (imageCache.maximumSizeBytes / (1024 * 1024))
        .toStringAsFixed(0);
    final shadowScaleLabel = '${colors.shadowScale.toStringAsFixed(2)}×';
    final surfaceBordersLabel = context.showSurfaceBorders
        ? l10n.aboutDebugOn
        : l10n.commonOff;
    final glassEffectLabel = context.isGlassEffectEnabled
        ? l10n.aboutDebugOn
        : l10n.commonOff;
    final effectiveTextScale =
        widget.textScaleFactor ?? MediaQuery.textScalerOf(context).scale(1.0);
    final textScaleLabel = '${effectiveTextScale.toStringAsFixed(2)}×';
    final reduceMotionLabel = AppMotion.shouldReduceMotion(context)
        ? l10n.aboutDebugOn
        : l10n.commonOff;

    final mono = AppTheme.monoStyle(fontSize: 11, color: colors.textPrimary);
    final labelStyle = TextStyle(
      fontSize: 10.5,
      color: colors.textMuted,
      fontWeight: FontWeight.w500,
    );

    final activeCorner = widget.corner ?? debug.viewportHudCorner.value;
    final isCollapsed = widget.collapsed ?? debug.viewportHudCollapsed.value;
    final handleCycleCorner =
        widget.onCycleCorner ??
        () {
          AppHaptics.selection();
          debug.cycleViewportHudCorner();
        };
    final handleToggleCollapsed =
        widget.onToggleCollapsed ??
        () {
          AppHaptics.selection();
          debug.toggleViewportHudCollapsed();
        };
    final handleClose =
        widget.onClose ??
        () {
          debug.showViewportHud.value = false;
        };

    final Widget dockContent = isCollapsed
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.monitor_heart_outlined,
                size: 14,
                color: colors.primary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  '${logical.width.toStringAsFixed(0)}×${logical.height.toStringAsFixed(0)} · $zoomPct% · $refreshLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.open_with_rounded,
                tooltip: l10n.hudCycleCorner,
                size: 22,
                iconSize: 13,
                variant: AppIconButtonVariant.ghost,
                onPressed: handleCycleCorner,
              ),
              AppIconButton(
                icon: Icons.unfold_more_rounded,
                tooltip: l10n.hudExpand,
                size: 22,
                iconSize: 14,
                variant: AppIconButtonVariant.ghost,
                onPressed: handleToggleCollapsed,
              ),
              AppIconButton(
                icon: Icons.close_rounded,
                semanticsLabel: l10n.close,
                size: 22,
                iconSize: 14,
                variant: AppIconButtonVariant.ghost,
                onPressed: handleClose,
              ),
            ],
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 276),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.monitor_heart_outlined,
                      size: 14,
                      color: colors.primary,
                    ),
                    const SizedBox(width: AppSpacing.xsSm),
                    Expanded(
                      child: Text(
                        l10n.hudTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    AppIconButton(
                      icon: Icons.open_with_rounded,
                      tooltip: l10n.hudCycleCorner,
                      size: 22,
                      iconSize: 13,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: handleCycleCorner,
                    ),
                    AppIconButton(
                      icon: Icons.unfold_less_rounded,
                      tooltip: l10n.hudCollapse,
                      size: 22,
                      iconSize: 14,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: handleToggleCollapsed,
                    ),
                    AppIconButton(
                      icon: Icons.close_rounded,
                      semanticsLabel: l10n.close,
                      size: 22,
                      iconSize: 14,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: handleClose,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                _HudRow(
                  label: l10n.hudLogical,
                  value:
                      '${logical.width.toStringAsFixed(0)} × ${logical.height.toStringAsFixed(0)} dp',
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudPhysical,
                  value: '$physW × $physH px (${dpr.toStringAsFixed(2)}x)',
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudTier,
                  value: tier,
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.settingsUiZoom,
                  value: '$zoomPct%',
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudFps,
                  value: '$fpsCapLabel · $refreshLabel',
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudImages,
                  value:
                      '$cacheCount/$cacheMaxCount · ${cacheMb}MB/${cacheMaxMb}MB',
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudShadowScale,
                  value: shadowScaleLabel,
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudSurfaceBorders,
                  value: surfaceBordersLabel,
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudGlassEffect,
                  value: glassEffectLabel,
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudTextScale,
                  value: textScaleLabel,
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                _HudRow(
                  label: l10n.hudReduceMotion,
                  value: reduceMotionLabel,
                  labelStyle: labelStyle,
                  valueStyle: mono,
                ),
                const SizedBox(height: AppSpacing.xsSm),
                AppActionButton(
                  label: l10n.hudClearImages,
                  icon: Icons.cleaning_services_outlined,
                  variant: AppActionButtonVariant.tonal,
                  onPressed: _clearImageCache,
                ),
              ],
            ),
          );

    final hudSurface = Material(
      type: MaterialType.transparency,
      child: AppFloatingDock(
        surface: AppFloatingDockSurface.glassDock,
        padding: isCollapsed
            ? const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              )
            : const EdgeInsets.all(AppSpacing.smMd),
        child: isCollapsed
            ? dockContent
            : SingleChildScrollView(primary: false, child: dockContent),
      ),
    );

    if (widget.embedded) {
      return Align(
        alignment: _alignmentFor(activeCorner),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: hudSurface,
        ),
      );
    }

    final hasDesktopTitleBar =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);
    final isTopCorner =
        activeCorner == AppViewportHudCorner.topLeft ||
        activeCorner == AppViewportHudCorner.topRight;
    final isBottomCorner =
        activeCorner == AppViewportHudCorner.bottomLeft ||
        activeCorner == AppViewportHudCorner.bottomRight;
    final topInset = hasDesktopTitleBar && isTopCorner
        ? AppSpacing.md + _desktopTitleBarHeight * widget.zoom
        : AppSpacing.md;
    final bottomInset = isNarrow && isBottomCorner
        ? AppSpacing.md + _mobileBottomDockClearance * widget.zoom
        : AppSpacing.md;

    return SafeArea(
      child: Align(
        alignment: _alignmentFor(activeCorner),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            topInset,
            AppSpacing.md,
            bottomInset,
          ),
          child: hudSurface,
        ),
      ),
    );
  }
}

class _HudRow extends StatelessWidget {
  final String label;
  final String value;
  final TextStyle labelStyle;
  final TextStyle valueStyle;

  const _HudRow({
    required this.label,
    required this.value,
    required this.labelStyle,
    required this.valueStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        children: [
          Text(label, style: labelStyle),
          Text(value, textAlign: TextAlign.end, style: valueStyle),
        ],
      ),
    );
  }
}
