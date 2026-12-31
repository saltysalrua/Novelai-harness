import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 局部修复桌面端底部控制栏（缩放坞 + 历史/蒙版显隐坞 + 右下操作坞，纯参数驱动）
class InpaintBottomControlsBar extends StatelessWidget {
  final double canvasWidth;
  final double edge;
  final double btnSize;
  final bool compact;
  final bool isAiEdit;
  final bool isExecuting;
  final bool isGenerating;
  final bool hasResults;
  final bool showStartAction;
  final bool canUndoMask;
  final bool canRedoMask;
  final double minZoom;
  final double maxZoom;
  final ValueListenable<Matrix4> transformListenable;
  final ValueListenable<bool> maskVisibleListenable;
  final Widget? resultReviewPill;
  final ValueChanged<double> onZoomBy;
  final VoidCallback onResetViewport;
  final VoidCallback onUndoMask;
  final VoidCallback onRedoMask;
  final VoidCallback onToggleMaskVisibility;
  final VoidCallback onExit;
  final VoidCallback onExecute;

  const InpaintBottomControlsBar({
    super.key,
    required this.canvasWidth,
    required this.edge,
    required this.btnSize,
    required this.compact,
    required this.isAiEdit,
    required this.isExecuting,
    required this.isGenerating,
    required this.hasResults,
    required this.showStartAction,
    required this.canUndoMask,
    required this.canRedoMask,
    required this.minZoom,
    required this.maxZoom,
    required this.transformListenable,
    required this.maskVisibleListenable,
    this.resultReviewPill,
    required this.onZoomBy,
    required this.onResetViewport,
    required this.onUndoMask,
    required this.onRedoMask,
    required this.onToggleMaskVisibility,
    required this.onExit,
    required this.onExecute,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final btnRadius = btnSize / 2;
    final dockRadius = (btnSize + 8.0) / 2;
    // 仅在真正放不下右侧操作坞的极窄宽度下才折两行；360px 手机屏默认保持单行不阶梯错位
    final isTightBottom = canvasWidth < (showStartAction ? 430.0 : 300.0);

    final statusPill = isExecuting
        ? AppFloatingDock(
            key: const ValueKey('inpaint-status'),
            radius: dockRadius,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xsSm,
            ),
            enableBlur: false,
            child: AppIconLabel(
              leading: SizedBox(
                width: 13,
                height: 13,
                child: Center(
                  child: AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.orbit,
                    rounded: true,
                    dotSize: 2.0,
                    gap: 1.5,
                    baseColor: context.colors.primary.withValues(
                      alpha: AppOpacity.borderSubtle,
                    ),
                    activeColor: context.colors.primary,
                  ),
                ),
              ),
              label: l10n.inpaintOverlayInProgress,
              gap: 8,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
              ),
            ),
          )
        : null;

    final leftControls = _buildBottomLeftCluster(
      context,
      btnRadius: btnRadius,
      dockRadius: dockRadius,
    );
    final rightDock = InpaintBottomActionCard(
      isAiEdit: isAiEdit,
      isExecuting: isExecuting,
      isGenerating: isGenerating,
      hasResults: hasResults,
      showStartAction: showStartAction,
      btnSize: btnSize,
      onExit: onExit,
      onExecute: onExecute,
    );

    return Positioned(
      bottom: edge,
      left: edge,
      right: edge,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPanelReveal(
            visible: statusPill != null,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            enableBlur: false,
            alignment: Alignment.bottomLeft,
            child: statusPill == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xsSm),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: statusPill,
                    ),
                  ),
          ),
          AppPanelReveal(
            visible: statusPill == null && resultReviewPill != null,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            slideOffset: AppMotionDistances.micro,
            enableBlur: false,
            alignment: Alignment.bottomCenter,
            child: resultReviewPill == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Center(child: resultReviewPill),
                  ),
          ),
          if (isTightBottom) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: leftControls,
              ),
            ),
            const SizedBox(height: AppSpacing.xsSm),
            Align(alignment: Alignment.centerRight, child: rightDock),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: leftControls,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                rightDock,
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildBottomLeftCluster(
    BuildContext context, {
    required double btnRadius,
    required double dockRadius,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Row(
      key: const ValueKey('inpaint-zoom-dock'),
      mainAxisSize: MainAxisSize.min,
      children: [
        AppFloatingDock(
          surface: AppFloatingDockSurface.glassPill,
          radius: dockRadius,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: 3,
          ),
          child: ValueListenableBuilder<Matrix4>(
            valueListenable: transformListenable,
            builder: (context, matrix, _) {
              final scale = readPlanarMatrixScale(matrix);
              final percentText = '${(scale * 100).round()}%';
              final isDefaultView =
                  (scale - 1.0).abs() < 0.01 &&
                  matrix.storage[12].abs() < 0.5 &&
                  matrix.storage[13].abs() < 0.5;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    key: const Key('inpaint_zoom_out_button'),
                    icon: Icons.remove_rounded,
                    tooltip: l10n.inpaintZoomOut,
                    size: btnSize,
                    iconSize: 15,
                    radius: btnRadius,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: scale > minZoom + 0.01
                        ? () => onZoomBy(1 / 1.25)
                        : null,
                  ),
                  AppTooltip(
                    triggerMode: TooltipTriggerMode.longPress,
                    message: l10n.inpaintZoomReset,
                    child: AppTactileSurface(
                      key: const Key('inpaint_zoom_reset_text'),
                      tier: AppTactileTier.button,
                      borderRadius: BorderRadius.circular(AppRadius.mdLg),
                      focusBorderRadius: BorderRadius.circular(AppRadius.mdLg),
                      semanticButton: true,
                      onTap: isDefaultView ? null : onResetViewport,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: 5,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 38),
                          child: Text(
                            percentText,
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: isDefaultView
                                  ? colors.textSecondary
                                  : colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  AppIconButton(
                    key: const Key('inpaint_zoom_in_button'),
                    icon: Icons.add_rounded,
                    tooltip: l10n.inpaintZoomIn,
                    size: btnSize,
                    iconSize: 15,
                    radius: btnRadius,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: scale < maxZoom - 0.01
                        ? () => onZoomBy(1.25)
                        : null,
                  ),
                  AppPanelReveal(
                    visible: !isDefaultView,
                    axis: Axis.horizontal,
                    alignment: Alignment.centerRight,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: 0.0,
                    enableBlur: false,
                    child: AppIconButton(
                      key: const Key('inpaint_fit_view_button'),
                      icon: Icons.fit_screen_rounded,
                      tooltip: l10n.inpaintZoomReset,
                      size: btnSize,
                      iconSize: 14,
                      radius: btnRadius,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onResetViewport,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (!isAiEdit) ...[
          SizedBox(width: compact ? 6 : 8),
          AppFloatingDock(
            key: const ValueKey('inpaint-history-dock'),
            surface: AppFloatingDockSurface.glassPill,
            radius: dockRadius,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: 3,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  key: const Key('inpaint_undo_button'),
                  icon: Icons.undo_rounded,
                  tooltip: l10n.inpaintUndoMask,
                  size: btnSize,
                  iconSize: 15,
                  radius: btnRadius,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: canUndoMask ? onUndoMask : null,
                ),
                AppIconButton(
                  key: const Key('inpaint_redo_button'),
                  icon: Icons.redo_rounded,
                  tooltip: l10n.inpaintRedoMask,
                  size: btnSize,
                  iconSize: 15,
                  radius: btnRadius,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: canRedoMask ? onRedoMask : null,
                ),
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
                    size: btnSize,
                    iconSize: 15,
                    radius: btnRadius,
                    variant: visible
                        ? AppIconButtonVariant.ghost
                        : AppIconButtonVariant.primary,
                    onPressed: onToggleMaskVisibility,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// 局部修复右下角操作坞（退出 + 开始修复/AI编辑，纯参数驱动）
class InpaintBottomActionCard extends StatelessWidget {
  final bool isAiEdit;
  final bool isExecuting;
  final bool isGenerating;
  final bool hasResults;
  final bool showStartAction;
  final double btnSize;
  final VoidCallback onExit;
  final VoidCallback onExecute;

  const InpaintBottomActionCard({
    super.key,
    required this.isAiEdit,
    required this.isExecuting,
    required this.isGenerating,
    required this.hasResults,
    required this.showStartAction,
    required this.btnSize,
    required this.onExit,
    required this.onExecute,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final btnRadius = btnSize / 2;
    final dockRadius = (btnSize + 8.0) / 2;

    return AppFloatingDock(
      surface: AppFloatingDockSurface.glassDock,
      radius: dockRadius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 3,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppActionButton(
              key: const Key('inpaint_exit_button'),
              icon: Icons.close_rounded,
              label: l10n.inpaintExit,
              variant: AppActionButtonVariant.ghost,
              iconSize: 14,
              height: btnSize,
              radius: btnRadius,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
              onPressed: isExecuting ? null : onExit,
            ),
            if (showStartAction) ...[
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                key: const Key('inpaint_canvas_start_button'),
                icon: isAiEdit
                    ? Icons.edit_outlined
                    : (hasResults
                          ? Icons.refresh_rounded
                          : Icons.auto_fix_high_outlined),
                label: isExecuting
                    ? (isAiEdit ? l10n.dockAiEditing : l10n.dockInpainting)
                    : (isAiEdit
                          ? l10n.startAiEdit
                          : (hasResults
                                ? l10n.inpaintRetry
                                : l10n.startInpaint)),
                stableLabels: isAiEdit
                    ? <String>[l10n.startAiEdit, l10n.dockAiEditing]
                    : <String>[
                        l10n.startInpaint,
                        l10n.dockInpainting,
                        l10n.inpaintRetry,
                      ],
                variant: AppActionButtonVariant.primary,
                isLoading: isExecuting,
                iconSize: 14,
                height: btnSize,
                radius: btnRadius,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: (isExecuting || isGenerating) ? null : onExecute,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
