import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_brush_slider.dart';

/// 局部修复顶部工具坞（纯参数驱动，通过 ValueListenable 隔离抓手模式与笔刷预览）
class InpaintToolDock extends StatelessWidget {
  final InpaintMode mode;
  final InpaintTool activeTool;
  final bool hasMask;
  final bool isReviewingResult;
  final double brushRadius;
  final double minBrushRadius;
  final double maxBrushRadius;
  final int minSide;
  final double btnSize;
  final ValueListenable<bool> isPanModeListenable;
  final ValueListenable<double?> brushPreviewListenable;
  final VoidCallback onTogglePanMode;
  final ValueChanged<InpaintTool> onSelectTool;
  final VoidCallback onClearMask;
  final ValueChanged<double?> onBrushPreviewChanged;
  final ValueChanged<double> onBrushCommit;

  const InpaintToolDock({
    super.key,
    required this.mode,
    required this.activeTool,
    required this.hasMask,
    required this.isReviewingResult,
    required this.brushRadius,
    required this.minBrushRadius,
    required this.maxBrushRadius,
    required this.minSide,
    required this.btnSize,
    required this.isPanModeListenable,
    required this.brushPreviewListenable,
    required this.onTogglePanMode,
    required this.onSelectTool,
    required this.onClearMask,
    required this.onBrushPreviewChanged,
    required this.onBrushCommit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isDesktop = context.isDesktopPlatform;
    final dockRadius = (btnSize + 8.0) / 2;
    final iconBtnRadius = btnSize / 2;

    if (mode == InpaintMode.aiEdit) {
      return AppFloatingDock(
        radius: dockRadius,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xsSm,
        ),
        enableBlur: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: AppIconLabel(
            leading: Icon(
              Icons.image_outlined,
              size: 13,
              color: colors.primary,
            ),
            label: l10n.inpaintOverlayAiEditHint,
            gap: 5,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
        ),
      );
    }

    final showBrushSize =
        activeTool == InpaintTool.brush || activeTool == InpaintTool.eraser;

    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Container(width: 1, height: 15, color: colors.borderDefault),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: isPanModeListenable,
      builder: (context, isPanMode, _) {
        Widget toolChip(
          InpaintTool tool,
          IconData icon,
          String label, {
          String? tooltip,
        }) {
          final selected =
              !isPanMode && !isReviewingResult && activeTool == tool;
          return AppToolChip(
            icon: icon,
            label: label,
            tooltip: tooltip,
            isSelected: selected,
            variant: AppToolChipVariant.tinted,
            fontSize: 11.5,
            iconSize: 13.5,
            height: btnSize,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
            radius: iconBtnRadius,
            onTap: () => onSelectTool(tool),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppFloatingDock(
              radius: dockRadius,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xs,
              ),
              enableBlur: false,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIconButton(
                      key: const Key('inpaint_pan_toggle_button'),
                      icon: Icons.pan_tool_outlined,
                      tooltip: isDesktop ? l10n.inpaintToolPan : null,
                      semanticsLabel: isDesktop
                          ? l10n.inpaintToolPan
                          : l10n.inpaintToolPanLabel,
                      size: btnSize,
                      iconSize: 15,
                      radius: iconBtnRadius,
                      variant: isPanMode
                          ? AppIconButtonVariant.primary
                          : AppIconButtonVariant.ghost,
                      onPressed: onTogglePanMode,
                    ),
                    divider(),
                    toolChip(
                      InpaintTool.rect,
                      Icons.crop_free_rounded,
                      l10n.inpaintToolRect,
                      tooltip: isDesktop ? l10n.inpaintToolRectTooltip : null,
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    toolChip(
                      InpaintTool.brush,
                      Icons.brush_rounded,
                      l10n.inpaintToolBrush,
                      tooltip: isDesktop ? l10n.inpaintToolBrushTooltip : null,
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    toolChip(
                      InpaintTool.eraser,
                      Icons.layers_clear_rounded,
                      l10n.inpaintToolEraser,
                      tooltip: isDesktop ? l10n.inpaintToolEraserTooltip : null,
                    ),
                    divider(),
                    AppToolChip(
                      key: const Key('inpaint_clear_mask_button'),
                      icon: Icons.delete_sweep_outlined,
                      label: l10n.inpaintClearMask,
                      variant: AppToolChipVariant.tinted,
                      unselectedBackgroundColor: hasMask
                          ? colors.errorSurface
                          : Colors.transparent,
                      unselectedForegroundColor: colors.error,
                      fontSize: 11.5,
                      iconSize: 13.5,
                      height: btnSize,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                      ),
                      radius: iconBtnRadius,
                      onTap: hasMask ? onClearMask : null,
                    ),
                  ],
                ),
              ),
            ),
            AppPanelReveal(
              visible: showBrushSize && !isPanMode && !isReviewingResult,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.micro,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xsSm),
                child: InpaintBrushSizePill(
                  isEraser: activeTool == InpaintTool.eraser,
                  brushRadius: brushRadius,
                  minRadius: minBrushRadius,
                  maxRadius: maxBrushRadius,
                  minSide: minSide,
                  glass: false,
                  previewListenable: brushPreviewListenable,
                  onPreviewChanged: onBrushPreviewChanged,
                  onCommit: onBrushCommit,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
