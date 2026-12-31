import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/canvas_overlays.dart';

/// 画板底部操作浮层：窄屏单一居中毛玻璃融合胶囊，宽屏左下参数胶囊 + 右下保存/快捷生成胶囊
class CanvasBottomOverlays extends StatelessWidget {
  final StudioViewModel viewModel;
  final NaiGeneratedImage? selectedImage;
  final bool compact;
  final double compactBottomSafe;
  final double compactLeftSafe;
  final double compactRightSafe;
  final StudioSidebarTab activeComposerTab;
  final ValueChanged<StudioSidebarTab?>? onOpenComposer;
  final VoidCallback? onSentToInpaint;

  const CanvasBottomOverlays({
    super.key,
    required this.viewModel,
    required this.selectedImage,
    required this.compact,
    required this.compactBottomSafe,
    this.compactLeftSafe = 0.0,
    this.compactRightSafe = 0.0,
    required this.activeComposerTab,
    required this.onOpenComposer,
    required this.onSentToInpaint,
  });

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            bottom: compactBottomSafe + 26,
            left: 12 + compactLeftSafe,
            right: 12 + compactRightSafe,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: MobileStudioFloatingDock(
                  viewModel: viewModel,
                  selectedImage: selectedImage,
                  activeComposerTab: activeComposerTab,
                  onOpenComposer: onOpenComposer,
                  onInpaintPressed: onSentToInpaint,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (selectedImage != null)
          Positioned(
            bottom: 18,
            left: 18,
            child: CanvasParamBadges(
              image: selectedImage!,
              viewModel: viewModel,
            ),
          ),
        Positioned(
          bottom: 18,
          right: 18,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selectedImage != null)
                IgnorePointer(
                  ignoring: !selectedImage!.isUnsaved,
                  child: AppPanelReveal(
                    visible: selectedImage!.isUnsaved,
                    animateSize: false,
                    enableBlur: false,
                    slideOffset: AppMotionDistances.base,
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: viewModel.layout.isLeftSidebarCollapsed ? 8 : 0,
                      ),
                      child: CanvasSaveButton(viewModel: viewModel),
                    ),
                  ),
                ),
              AppPanelReveal(
                visible: viewModel.layout.isLeftSidebarCollapsed,
                axis: Axis.horizontal,
                alignment: Alignment.centerRight,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: 0.0,
                enableBlur: false,
                child: CanvasQuickGenerateButton(viewModel: viewModel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 左上角浮动操作栏 (与画板四角悬浮件同享 inset=18、外高=38px 镜像对齐)
class CanvasCollapsedLeftOverlay extends StatelessWidget {
  final StudioViewModel viewModel;
  final AnimationController collapsedDockController;
  final CurvedAnimation collapsedDockCurve;
  final bool showExpandOnly;

  const CanvasCollapsedLeftOverlay({
    super.key,
    required this.viewModel,
    required this.collapsedDockController,
    required this.collapsedDockCurve,
    required this.showExpandOnly,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: collapsedDockController,
      builder: (context, innerChild) {
        final t = collapsedDockCurve.value.clamp(0.0, 1.0);
        if (t <= 0.001) {
          return const SizedBox.shrink();
        }
        final isCollapsed = viewModel.layout.isLeftSidebarCollapsed;
        final interactive = isCollapsed && collapsedDockController.isCompleted;
        return IgnorePointer(
          ignoring: !isCollapsed,
          child: TooltipVisibility(
            visible: interactive,
            child: FadeTransition(
              opacity: collapsedDockCurve,
              child: Transform.translate(
                offset: Offset(-8.0 * (1.0 - t), 0),
                child: Transform.scale(
                  scale: 0.94 + 0.06 * t,
                  alignment: Alignment.centerLeft,
                  child: innerChild!,
                ),
              ),
            ),
          ),
        );
      },
      child: showExpandOnly
          ? AppIconButton(
              key: const Key('canvas_expand_sidebar_button'),
              icon: Icons.keyboard_double_arrow_right_rounded,
              size: 36,
              iconSize: 19,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.glass,
              tooltip: context.l10n.sidebarExpandTooltip,
              onPressed: () {
                AppTooltipCoordinator.dismissAll();
                viewModel.layout.toggleLeftSidebarCollapsed();
              },
            )
          : CanvasCollapsedQuickDock(viewModel: viewModel),
    );
  }
}

/// 顶部浮动：新图片生成提示气泡
class CanvasUnseenLatestOverlay extends StatelessWidget {
  final bool visible;
  final VoidCallback onViewLatest;
  final VoidCallback onDismiss;

  const CanvasUnseenLatestOverlay({
    super.key,
    required this.visible,
    required this.onViewLatest,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: Center(
        child: AppPanelReveal(
          visible: visible,
          animateSize: false,
          enableBlur: false,
          slideOffset: -AppMotionDistances.base,
          child: UnseenLatestBanner(
            onViewLatest: onViewLatest,
            onDismiss: onDismiss,
          ),
        ),
      ),
    );
  }
}
