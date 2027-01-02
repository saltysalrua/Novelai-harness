import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_brush_slider.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 移动端 (compact == true) 3-Shape 悬浮毛玻璃顶栏（纯参数驱动）
class InpaintCompactTopBar extends StatelessWidget {
  final double topSafeInset;
  final double leftSafeInset;
  final double rightSafeInset;
  final InpaintMode mode;
  final bool isAiEdit;
  final bool isFree;
  final bool isExecuting;
  final bool hasImage;
  final bool isReviewingResult;
  final bool canSaveActiveResult;
  final bool isSavingActiveResult;
  final bool hasMask;
  final bool canUndoMask;
  final bool canRedoMask;
  final ValueListenable<bool> maskVisibleListenable;
  final VoidCallback onExit;
  final VoidCallback? onToggleParams;
  final VoidCallback onUndoMask;
  final VoidCallback onRedoMask;
  final VoidCallback onToggleMaskVisibility;
  final VoidCallback onClearMask;
  final VoidCallback? onSaveActiveResult;

  const InpaintCompactTopBar({
    super.key,
    required this.topSafeInset,
    this.leftSafeInset = 0.0,
    this.rightSafeInset = 0.0,
    required this.mode,
    required this.isAiEdit,
    required this.isFree,
    required this.isExecuting,
    required this.hasImage,
    required this.isReviewingResult,
    required this.canSaveActiveResult,
    required this.isSavingActiveResult,
    required this.hasMask,
    required this.canUndoMask,
    required this.canRedoMask,
    required this.maskVisibleListenable,
    required this.onExit,
    this.onToggleParams,
    required this.onUndoMask,
    required this.onRedoMask,
    required this.onToggleMaskVisibility,
    required this.onClearMask,
    this.onSaveActiveResult,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final modeLabel = switch (mode) {
      InpaintMode.focus => l10n.inpaintModeFocus,
      InpaintMode.standard => l10n.inpaintModeStandard,
      InpaintMode.aiEdit => l10n.inpaintModeAiEdit,
    };

    final Color dotColor;
    final String? costShort;
    final Color costColor;
    if (isAiEdit) {
      dotColor = colors.primary;
      costShort = null;
      costColor = colors.textSecondary;
    } else {
      dotColor = isFree ? colors.success : colors.warning;
      costShort = isFree ? l10n.inpaintFreeShort : l10n.inpaintPointsShort;
      costColor = isFree ? colors.success : colors.warning;
    }

    return Positioned(
      top: topSafeInset + 8,
      left: 12 + leftSafeInset,
      right: 12 + rightSafeInset,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // 左：融合毛玻璃胶囊 [ 返回 | ● 模式 · 免费 ] (30px 控件 + 3px 边距 + 1px 描边 = 38px，与右侧胶囊像素级等高同心)
          Flexible(
            child: AppFloatingDock(
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('inpaint_exit_button'),
                    icon: Icons.arrow_back_rounded,
                    size: 30,
                    iconSize: 17,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.inpaintExit,
                    onPressed: isExecuting ? null : onExit,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xsSm,
                    ),
                    child: Container(
                      width: 1,
                      height: 15,
                      color: colors.borderSubtle,
                    ),
                  ),
                  Flexible(
                    child: AppTactilePressable(
                      tier: AppTactileTier.micro,
                      hapticTier: AppHapticTier.light,
                      focusBorderRadius: BorderRadius.circular(AppRadius.pill),
                      onTap: onToggleParams,
                      child: SizedBox(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xsSm),
                            Flexible(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: modeLabel,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    if (costShort != null) ...[
                                      TextSpan(
                                        text: ' · ',
                                        style: TextStyle(
                                          color: colors.textMuted,
                                        ),
                                      ),
                                      TextSpan(
                                        text: costShort,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: costColor,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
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
          ),

          const SizedBox(width: AppSpacing.sm),

          // 右：合并毛玻璃动作胶囊 (全 3px 同心内边距，与左胶囊 38px 严格等高齐平)
          if (hasImage && !isAiEdit && !isReviewingResult)
            AppFloatingDock(
              key: const ValueKey('inpaint-history-dock'),
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('inpaint_undo_button'),
                    icon: Icons.undo_rounded,
                    tooltip: l10n.inpaintUndoMask,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: canUndoMask ? onUndoMask : null,
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  AppIconButton(
                    key: const Key('inpaint_redo_button'),
                    icon: Icons.redo_rounded,
                    tooltip: l10n.inpaintRedoMask,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: canRedoMask ? onRedoMask : null,
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  ValueListenableBuilder<bool>(
                    valueListenable: maskVisibleListenable,
                    builder: (context, visible, _) => AppIconButton(
                      key: const Key('inpaint_mask_visibility_button'),
                      icon: visible
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      tooltip: visible
                          ? l10n.inpaintToggleMaskVisibility
                          : l10n.inpaintShowMask,
                      size: 30,
                      iconSize: 16,
                      radius: AppRadius.pill,
                      variant: visible
                          ? AppIconButtonVariant.ghost
                          : AppIconButtonVariant.primary,
                      onPressed: onToggleMaskVisibility,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  AppIconButton(
                    key: const Key('inpaint_clear_mask_button'),
                    icon: Icons.delete_sweep_outlined,
                    tooltip: l10n.inpaintClearMask,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    iconColor: hasMask ? colors.error : null,
                    backgroundColor: hasMask ? colors.errorSurface : null,
                    onPressed: hasMask ? onClearMask : null,
                  ),
                ],
              ),
            )
          else if (hasImage && isReviewingResult && canSaveActiveResult)
            AppFloatingDock(
              surface: AppFloatingDockSurface.glassPill,
              radius: AppRadius.pill,
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: AppAsyncIconButton(
                key: const Key('inpaint_save_result_button'),
                isLoading: isSavingActiveResult,
                icon: Icons.download_rounded,
                tooltip: l10n.save,
                size: 30,
                iconSize: 17,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.ghost,
                iconColor: colors.primary,
                onPressed: onSaveActiveResult,
              ),
            ),
        ],
      ),
    );
  }
}

/// 移动端缩放复位胶囊：仅在双指缩放或明显平移偏离默认视图时居中轻盈浮现，默认态零占位
class InpaintCompactZoomResetPill extends StatelessWidget {
  final double topSafeInset;
  final double leftSafeInset;
  final double rightSafeInset;
  final ValueListenable<Matrix4> transformListenable;
  final VoidCallback onResetViewport;

  const InpaintCompactZoomResetPill({
    super.key,
    required this.topSafeInset,
    this.leftSafeInset = 0.0,
    this.rightSafeInset = 0.0,
    required this.transformListenable,
    required this.onResetViewport,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Positioned(
      top: topSafeInset + 54,
      left: leftSafeInset,
      right: rightSafeInset,
      child: ValueListenableBuilder<Matrix4>(
        valueListenable: transformListenable,
        builder: (context, matrix, _) {
          final scale = readPlanarMatrixScale(matrix);
          final isDefaultView =
              (scale - 1.0).abs() < 0.02 &&
              matrix.storage[12].abs() < 8.0 &&
              matrix.storage[13].abs() < 8.0;
          return AppPanelReveal(
            visible: !isDefaultView,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            animateSize: false,
            enableBlur: false,
            child: Center(
              child: AppTooltip(
                triggerMode: TooltipTriggerMode.longPress,
                message: l10n.inpaintZoomReset,
                child: AppTactilePressable(
                  key: const Key('inpaint_zoom_reset_text'),
                  tier: AppTactileTier.button,
                  hapticTier: AppHapticTier.light,
                  focusBorderRadius: BorderRadius.circular(AppRadius.pill),
                  onTap: onResetViewport,
                  child: AppFloatingDock(
                    surface: AppFloatingDockSurface.glassPill,
                    radius: AppRadius.pill,
                    padding: AppPillMetrics.paddingForContent(
                      fontSize: 11.0,
                      vertical: 5.0,
                      normalHorizontal: AppSpacing.sm,
                      leadingIconSize: 13.5,
                    ),
                    child: AppIconLabel(
                      gap: AppSpacing.xs,
                      leading: Icon(
                        Icons.fit_screen_rounded,
                        size: 13.5,
                        color: colors.primary,
                      ),
                      label: '${(scale * 100).round()}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 移动端底部融合悬浮操作区：上方条件浮现状态/对比/笔刷条 + 底部单一毛玻璃主坞（纯参数驱动）
class InpaintCompactBottomStack extends StatelessWidget {
  final double bottomSafeInset;
  final double leftSafeInset;
  final double rightSafeInset;
  final InpaintTool activeTool;
  final double brushRadius;
  final double minBrushRadius;
  final double maxBrushRadius;
  final int minSide;
  final bool isAiEdit;
  final bool isExecuting;
  final bool isGenerating;
  final bool hasImage;
  final bool hasResults;
  final bool isReviewingResult;
  final bool paramsExpanded;
  final ValueListenable<bool> isPanModeListenable;
  final ValueListenable<double?> brushPreviewListenable;
  final Widget? resultReviewPill;
  final VoidCallback onTogglePanMode;
  final ValueChanged<InpaintTool> onSelectTool;
  final VoidCallback onImportImage;
  final VoidCallback? onToggleParams;
  final VoidCallback onExecute;
  final ValueChanged<double?> onBrushPreviewChanged;
  final ValueChanged<double> onBrushCommit;

  const InpaintCompactBottomStack({
    super.key,
    required this.bottomSafeInset,
    this.leftSafeInset = 0.0,
    this.rightSafeInset = 0.0,
    required this.activeTool,
    required this.brushRadius,
    required this.minBrushRadius,
    required this.maxBrushRadius,
    required this.minSide,
    required this.isAiEdit,
    required this.isExecuting,
    required this.isGenerating,
    required this.hasImage,
    required this.hasResults,
    required this.isReviewingResult,
    required this.paramsExpanded,
    required this.isPanModeListenable,
    required this.brushPreviewListenable,
    this.resultReviewPill,
    required this.onTogglePanMode,
    required this.onSelectTool,
    required this.onImportImage,
    this.onToggleParams,
    required this.onExecute,
    required this.onBrushPreviewChanged,
    required this.onBrushCommit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showBrushSize =
        hasImage &&
        !isAiEdit &&
        !isExecuting &&
        !isReviewingResult &&
        (activeTool == InpaintTool.brush || activeTool == InpaintTool.eraser);

    final ctaLabel = isExecuting
        ? (isAiEdit ? l10n.dockAiEditing : l10n.dockInpainting)
        : (isAiEdit
              ? l10n.startAiEdit
              : (hasResults ? l10n.inpaintRetry : l10n.startInpaint));
    final ctaEnabled = hasImage && !isExecuting && !isGenerating;
    final ctaBg = ctaEnabled ? colors.primary : colors.mutedBackground;
    final ctaFg = ctaEnabled ? colors.onPrimary : colors.textMuted;
    final ctaTextStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: ctaFg,
    );
    final ctaLockedLabelWidth = AppIconLabel.measureMaxTextWidth(
      context,
      labels: isAiEdit
          ? <String>[l10n.startAiEdit, l10n.dockAiEditing]
          : <String>[l10n.startInpaint, l10n.dockInpainting, l10n.inpaintRetry],
      style: ctaTextStyle,
    );

    return Positioned(
      bottom: bottomSafeInset + 12,
      left: 12 + leftSafeInset,
      right: 12 + rightSafeInset,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 1. 条件浮现二级胶囊 (修复对比应用 / 笔刷尺寸，二者互斥永不堆叠；执行中由底部主按钮承载进度，不重复显示状态条)
          if (!isExecuting && hasImage && resultReviewPill != null) ...[
            resultReviewPill!,
            const SizedBox(height: AppSpacing.sm),
          ] else if (showBrushSize)
            ValueListenableBuilder<bool>(
              valueListenable: isPanModeListenable,
              builder: (context, isPanMode, _) => AppPanelReveal(
                visible: !isPanMode,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.micro,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: InpaintBrushSizePill(
                    isEraser: activeTool == InpaintTool.eraser,
                    brushRadius: brushRadius,
                    minRadius: minBrushRadius,
                    maxRadius: maxBrushRadius,
                    minSide: minSide,
                    glass: true,
                    previewListenable: brushPreviewListenable,
                    onPreviewChanged: onBrushPreviewChanged,
                    onCommit: onBrushCommit,
                  ),
                ),
              ),
            ),

          // 2. 底部单一融合毛玻璃操作坞 (对齐 Stage A MobileStudioFloatingDock 视觉标尺)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ValueListenableBuilder<bool>(
              valueListenable: isPanModeListenable,
              builder: (context, isPanMode, _) {
                Widget toolIcon({
                  required Key key,
                  required InpaintTool tool,
                  required IconData icon,
                  required String tooltip,
                }) {
                  final selected =
                      !isPanMode && !isReviewingResult && activeTool == tool;
                  return AppIconButton(
                    key: key,
                    icon: icon,
                    tooltip: tooltip,
                    size: 36,
                    iconSize: 18.5,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    iconColor: selected ? colors.primary : null,
                    backgroundColor: selected ? colors.primaryTint : null,
                    onPressed: hasImage ? () => onSelectTool(tool) : null,
                  );
                }

                return AppFloatingDock(
                  key: const Key('mobile_inpaint_floating_dock'),
                  surface: AppFloatingDockSurface.glassDock,
                  radius: AppRadius.pill,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xsSm,
                    AppSpacing.xs,
                    AppSpacing.xs,
                    AppSpacing.xs,
                  ),
                  child: SizedBox(
                    height: 40,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isAiEdit) ...[
                          AppIconButton(
                            key: const Key('inpaint_pan_toggle_button'),
                            icon: Icons.pan_tool_outlined,
                            tooltip: l10n.inpaintToolPan,
                            size: 36,
                            iconSize: 18,
                            radius: AppRadius.pill,
                            variant: AppIconButtonVariant.ghost,
                            iconColor: isPanMode ? colors.primary : null,
                            backgroundColor: isPanMode
                                ? colors.primaryTint
                                : null,
                            onPressed: hasImage ? onTogglePanMode : null,
                          ),
                          const SizedBox(width: AppSpacing.xxs / 2),
                          toolIcon(
                            key: const Key('inpaint_tool_rect_button'),
                            tool: InpaintTool.rect,
                            icon: Icons.crop_free_rounded,
                            tooltip: l10n.inpaintToolRect,
                          ),
                          const SizedBox(width: AppSpacing.xxs / 2),
                          toolIcon(
                            key: const Key('inpaint_tool_brush_button'),
                            tool: InpaintTool.brush,
                            icon: Icons.brush_rounded,
                            tooltip: l10n.inpaintToolBrush,
                          ),
                          const SizedBox(width: AppSpacing.xxs / 2),
                          toolIcon(
                            key: const Key('inpaint_tool_eraser_button'),
                            tool: InpaintTool.eraser,
                            icon: Icons.layers_clear_rounded,
                            tooltip: l10n.inpaintToolEraser,
                          ),
                        ] else ...[
                          AppIconButton(
                            key: const Key('inpaint_mobile_import_button'),
                            icon: Icons.add_photo_alternate_outlined,
                            tooltip: l10n.importImageDialogTitle,
                            size: 36,
                            iconSize: 18.5,
                            radius: AppRadius.pill,
                            variant: AppIconButtonVariant.ghost,
                            onPressed: onImportImage,
                          ),
                        ],
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          child: Container(
                            width: 1,
                            height: 18,
                            color: colors.borderDefault,
                          ),
                        ),
                        AppIconButton(
                          key: const Key('mobile_inpaint_params_toggle'),
                          icon: Icons.tune_rounded,
                          tooltip: l10n.inpaintPageTitle,
                          size: 36,
                          iconSize: 18.5,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.ghost,
                          iconColor: paramsExpanded ? colors.primary : null,
                          backgroundColor: paramsExpanded
                              ? colors.primaryTint
                              : null,
                          onPressed: onToggleParams,
                        ),
                        const SizedBox(width: AppSpacing.xsSm),
                        Semantics(
                          container: true,
                          button: true,
                          enabled: ctaEnabled,
                          child: AppTactilePressable(
                            key: const Key('inpaint_canvas_start_button'),
                            tier: AppTactileTier.button,
                            hapticTier: AppHapticTier.medium,
                            focusBorderRadius: BorderRadius.circular(
                              AppRadius.pill,
                            ),
                            enabled: ctaEnabled,
                            onTap: ctaEnabled ? onExecute : null,
                            child: AnimatedContainer(
                              duration: AppMotion.resolveDuration(
                                context,
                                AppMotionDurations.quick,
                              ),
                              curve: AppMotionCurves.smoothOut,
                              height: 40,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.mdLg,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: ctaBg,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.pill,
                                ),
                                border: Border.all(
                                  color: ctaFg.withValues(
                                    alpha: AppOpacity.selectedHoverTint,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox.square(
                                    dimension: 15.5,
                                    child: Center(
                                      child: isExecuting
                                          ? AppMatrixDotLoader(
                                              variant:
                                                  AppMatrixDotVariant.orbit,
                                              rounded: true,
                                              dotSize: 2.0,
                                              gap: 1.5,
                                              baseColor: ctaFg.withValues(
                                                alpha: AppOpacity.borderSubtle,
                                              ),
                                              activeColor: ctaFg,
                                            )
                                          : Icon(
                                              isAiEdit
                                                  ? Icons.edit_outlined
                                                  : (hasResults
                                                        ? Icons.refresh_rounded
                                                        : Icons
                                                              .auto_fix_high_outlined),
                                              size: 15.5,
                                              color: ctaFg,
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xsSm),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minWidth: ctaLockedLabelWidth,
                                    ),
                                    child: Text(
                                      ctaLabel,
                                      maxLines: 1,
                                      textAlign: TextAlign.center,
                                      style: ctaTextStyle,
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
