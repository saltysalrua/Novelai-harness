import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tool_chip.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/compact_prompt_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/notification_center_popover.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/shared/contracts/settings_launcher.dart';

/// 画板快捷生成 / 终止按钮 (窄屏融合底栏 CTA 与宽屏收起左卡片时复用，统一 L1 药丸主 CTA)
class CanvasQuickGenerateButton extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;
  final bool iconOnly;
  final bool pillEmbedded;

  const CanvasQuickGenerateButton({
    super.key,
    required this.viewModel,
    this.compact = false,
    this.iconOnly = false,
    this.pillEmbedded = false,
  });

  @override
  State<CanvasQuickGenerateButton> createState() =>
      _CanvasQuickGenerateButtonState();
}

class _CanvasQuickGenerateButtonState extends State<CanvasQuickGenerateButton> {
  late Listenable _listenable;

  Listenable _buildListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.liveProgressController,
  ]);

  @override
  void initState() {
    super.initState();
    _listenable = _buildListenable();
  }

  @override
  void didUpdateWidget(covariant CanvasQuickGenerateButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _listenable = _buildListenable();
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final compact = widget.compact;
    final iconOnly = widget.iconOnly;
    final pillEmbedded = widget.pillEmbedded;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final isGenerating = viewModel.isGenerating;
        final estimatedCost = viewModel.estimatedGenerationCost;
        final bgColor = resolveGenerateActionColor(
          context,
          isGenerating: isGenerating,
          estimatedCost: estimatedCost,
        );
        final fullTooltip = resolveGenerateActionLabel(
          context,
          isGenerating: isGenerating,
          currentStep: viewModel.liveCurrentStep,
          totalSteps: viewModel.liveTotalSteps,
          estimatedCost: estimatedCost,
          forSemantics: true,
        );
        final label = resolveGenerateActionLabel(
          context,
          isGenerating: isGenerating,
          currentStep: viewModel.liveCurrentStep,
          totalSteps: viewModel.liveTotalSteps,
          estimatedCost: estimatedCost,
          compact: compact,
        );
        final height = pillEmbedded ? 40.0 : (compact ? 40.0 : 38.0);
        const radius = AppRadius.pill;
        final fgColor = (!isGenerating && estimatedCost == 0)
            ? context.colors.onPrimary
            : AppChromeColors.white;
        final labelStyle = TextStyle(
          fontSize: compact ? 12.5 : 13,
          fontWeight: FontWeight.w600,
          color: fgColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
        final l10n = context.l10n;
        final stableTotalSteps = viewModel.liveTotalSteps > 0
            ? viewModel.liveTotalSteps
            : 28;
        final double? lockedLabelWidth = iconOnly
            ? null
            : AppIconLabel.measureMaxTextWidth(
                context,
                labels: compact
                    ? <String>[
                        label,
                        l10n.canvasQuickGenerate,
                        l10n.canvasQuickAbort,
                        '$stableTotalSteps/$stableTotalSteps',
                      ]
                    : <String>[
                        label,
                        l10n.generateImage,
                        l10n.abortGeneration,
                        l10n.dockAbortWithSteps(
                          stableTotalSteps,
                          stableTotalSteps,
                        ),
                      ],
                style: labelStyle,
              );

        return AppTooltip(
          triggerMode: TooltipTriggerMode.longPress,
          message: fullTooltip,
          excludeFromSemantics: true,
          child: Semantics(
            container: true,
            button: true,
            label: fullTooltip,
            child: AppTactilePressable(
              key: const Key('canvas_quick_generate_button'),
              tier: iconOnly ? AppTactileTier.micro : AppTactileTier.button,
              hapticTier: AppHapticTier.medium,
              focusBorderRadius: BorderRadius.circular(AppRadius.pill),
              onTap: isGenerating
                  ? viewModel.abortGeneration
                  : viewModel.generateImage,
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                width: iconOnly ? height : null,
                height: height,
                padding: iconOnly
                    ? EdgeInsets.zero
                    : (AppPillMetrics.isPillRadius(radius)
                          ? AppPillMetrics.padding(
                              height: height,
                              normalHorizontal: pillEmbedded
                                  ? AppSpacing.smMd
                                  : (compact ? AppSpacing.sm : AppSpacing.smMd),
                              leadingIconSize: 15.5,
                            )
                          : EdgeInsets.symmetric(
                              horizontal: pillEmbedded
                                  ? 14
                                  : (compact ? 13 : 15),
                            )),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(radius),
                  border: pillEmbedded
                      ? null
                      : Border.all(
                          color: fgColor.withValues(
                            alpha: AppOpacity.selectedHoverTint,
                          ),
                        ),
                  boxShadow: pillEmbedded ? null : context.shadowSubtle,
                ),
                child: iconOnly
                    ? AppIconSwap(
                        swapKey: isGenerating,
                        enableBlur: false,
                        child: Icon(
                          isGenerating
                              ? Icons.stop_circle_outlined
                              : Icons.play_arrow_rounded,
                          key: ValueKey<bool>(isGenerating),
                          size: 18,
                          color: fgColor,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconSwap(
                            swapKey: isGenerating,
                            enableBlur: false,
                            child: Icon(
                              isGenerating
                                  ? Icons.stop_circle_outlined
                                  : Icons.play_arrow_rounded,
                              key: ValueKey<bool>(isGenerating),
                              size: 15.5,
                              color: fgColor,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.smMd / 2),
                          ExcludeSemantics(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: lockedLabelWidth ?? 0.0,
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                style: labelStyle,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 宽屏收起左侧栏与左卡片时，画板左上角的轻量快捷悬浮条 (L1 毛玻璃药丸胶囊)：
/// 展开左侧栏 + 弹出精简提示词浮窗 + 不拉出左卡片直达「词库」「设置」。
class CanvasCollapsedQuickDock extends StatefulWidget {
  final StudioViewModel viewModel;

  const CanvasCollapsedQuickDock({super.key, required this.viewModel});

  @override
  State<CanvasCollapsedQuickDock> createState() =>
      _CanvasCollapsedQuickDockState();
}

class _CanvasCollapsedQuickDockState extends State<CanvasCollapsedQuickDock> {
  bool _isPromptPopoverOpen = false;

  Future<void> _openCompactPromptPopover(BuildContext anchorContext) async {
    if (_isPromptPopoverOpen) return;
    setState(() => _isPromptPopoverOpen = true);
    try {
      await CompactPromptPopover.show(
        anchorContext,
        viewModel: widget.viewModel,
      );
    } finally {
      if (mounted) {
        setState(() => _isPromptPopoverOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final viewModel = widget.viewModel;

    return AppFloatingDock(
      key: const Key('canvas_collapsed_quick_dock'),
      surface: AppFloatingDockSurface.glassPill,
      radius: AppRadius.pill,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xsSm,
        vertical: AppSpacing.xsSm / 2,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            key: const Key('canvas_expand_sidebar_button'),
            icon: Icons.keyboard_double_arrow_right_rounded,
            size: 30,
            iconSize: 17,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.sidebarExpandTooltip,
            onPressed: () {
              AppTooltipCoordinator.dismissAll();
              viewModel.layout.toggleLeftSidebarCollapsed();
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd / 2,
            ),
            child: Container(width: 1, height: 18, color: colors.borderSubtle),
          ),
          AppToolChip(
            key: const Key('canvas_collapsed_library_button'),
            icon: Icons.collections_bookmark_outlined,
            label: l10n.tabLibrary,
            tooltip: l10n.tabLibrary,
            variant: AppToolChipVariant.tinted,
            fontSize: 12,
            iconSize: 14,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
            radius: AppRadius.pill,
            onTap: () => viewModel.layout.setActiveSidebarTab(
              StudioSidebarTab.library,
              expandSidebar: false,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Builder(
            builder: (buttonContext) => AppIconButton(
              key: const Key('canvas_collapsed_prompts_button'),
              icon: Icons.edit_note_outlined,
              size: 30,
              iconSize: 17,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.ghost,
              backgroundColor: _isPromptPopoverOpen ? colors.primaryTint : null,
              iconColor: _isPromptPopoverOpen ? colors.primary : null,
              tooltip: l10n.canvasQuickPromptTooltip,
              onPressed: () => _openCompactPromptPopover(buttonContext),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          NotificationBellButton(
            key: const Key('canvas_collapsed_notifications_button'),
            viewModel: viewModel,
            size: 30,
            iconSize: 16,
          ),
          const SizedBox(width: AppSpacing.xs),
          AppIconButton(
            key: const Key('canvas_collapsed_settings_button'),
            icon: Icons.settings_outlined,
            size: 30,
            iconSize: 16,
            radius: AppRadius.pill,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.settings,
            onPressed: () => SettingsLauncher.instance.show(context, viewModel),
          ),
        ],
      ),
    );
  }
}
