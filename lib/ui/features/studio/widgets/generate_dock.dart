import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_status_strip.dart';

/// 左侧面板底部常驻操作坞：可选状态条与主操作按钮
///
/// 桌面宽屏下账号/点数/V5 体力与 ComfyUI 状态条已移至顶部标题栏，
/// 此处仅保留主操作按钮；修复页签下为「开始修复」(执行局部修复)，
/// 其余页签为「生成图片」(结合预计点数 / 生成中可点击终止)。
class GenerateDock extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool compact;

  /// 独立渲染时可显示状态条，工作台已有顶部状态入口。
  final bool showStatusStrip;

  const GenerateDock({
    super.key,
    required this.viewModel,
    this.compact = false,
    this.showStatusStrip = true,
  });

  @override
  State<GenerateDock> createState() => _GenerateDockState();
}

class _GenerateDockState extends State<GenerateDock> {
  late Listenable _dockListenable;

  Listenable _buildDockListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.inpaint,
    widget.viewModel.comfyUi,
  ]);

  @override
  void initState() {
    super.initState();
    _dockListenable = _buildDockListenable();
  }

  @override
  void didUpdateWidget(covariant GenerateDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _dockListenable = _buildDockListenable();
    }
  }

  String _buildButtonLabel(
    BuildContext context,
    int cost, {
    bool forSemantics = false,
  }) => resolveGenerateActionLabel(
    context,
    isGenerating: widget.viewModel.isGenerating,
    currentStep: widget.viewModel.liveCurrentStep,
    totalSteps: widget.viewModel.liveTotalSteps,
    estimatedCost: cost,
    forSemantics: forSemantics,
  );

  Color _buildButtonColor(BuildContext context, int cost) =>
      resolveGenerateActionColor(
        context,
        isGenerating: widget.viewModel.isGenerating,
        estimatedCost: cost,
      );

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final compact = widget.compact;
    final showStatusStrip = widget.showStatusStrip;
    return ListenableBuilder(
      listenable: _dockListenable,
      builder: (context, _) {
        final colors = context.colors;
        final estimatedCost = viewModel.estimatedGenerationCost;
        // 修复页签下主按钮切换为「开始修复」(AI 整图编辑模式下为「开始 AI 编辑」)，
        // 其余页签为「生成图片」
        final isInpaintTab =
            viewModel.layout.activeSidebarTab == StudioSidebarTab.inpaint;
        final isAiEditMode =
            isInpaintTab && viewModel.inpaint.params.mode == InpaintMode.aiEdit;
        final isRepairing =
            viewModel.inpaint.isExecutingInpaint ||
            viewModel.inpaint.isExecutingAiEdit;

        final labelStyle = TextStyle(
          fontSize: compact ? 14 : 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        );

        final bottomPadding = compact
            ? (MediaQuery.viewInsetsOf(context).bottom > 0
                  ? AppSpacing.sm
                  : MediaQuery.paddingOf(context).bottom + AppSpacing.lg)
            : AppSpacing.md;

        return Container(
          padding: EdgeInsets.fromLTRB(
            compact ? AppSpacing.md : AppSpacing.md,
            compact
                ? AppSpacing.sm
                : (showStatusStrip ? AppSpacing.xsSm : AppSpacing.sm),
            compact ? AppSpacing.md : AppSpacing.md,
            bottomPadding,
          ),
          color: compact ? colors.canvasBackground : colors.cardBackground,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showStatusStrip) ...[
                // 独立渲染时展示 ComfyUI Bridge 状态或账号信息
                StudioStatusStrip(
                  viewModel: viewModel,
                  variant: StudioStatusStripVariant.dock,
                  compact: compact,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],

              // 主操作按钮 (修复页签 = 开始修复；其余 = 生成图片)
              Builder(
                builder: (context) {
                  final buttonBg = isInpaintTab
                      ? colors.primary
                      : _buildButtonColor(context, estimatedCost);
                  final buttonFg =
                      (isInpaintTab ||
                          (!viewModel.isGenerating && estimatedCost == 0))
                      ? colors.onPrimary
                      : AppChromeColors.white;
                  final VoidCallback? onTap = isInpaintTab
                      ? (isRepairing || viewModel.isGenerating
                            ? null
                            : () => viewModel.inpaint.executeInpaint())
                      : (viewModel.isGenerating
                            ? viewModel.abortGeneration
                            : viewModel.generateImage);
                  final isEnabled = onTap != null;
                  final effectiveBg = isEnabled
                      ? buttonBg
                      : colors.mutedBackground;
                  final effectiveFg = isEnabled ? buttonFg : colors.textMuted;

                  final iconWidget = AppIconSwap(
                    swapKey: (
                      isInpaintTab,
                      isAiEditMode,
                      viewModel.isGenerating,
                    ),
                    enableBlur: false,
                    child: Icon(
                      isInpaintTab
                          ? (isAiEditMode
                                ? Icons.edit_outlined
                                : Icons.auto_fix_high_outlined)
                          : (viewModel.isGenerating
                                ? Icons.stop_circle_outlined
                                : Icons.play_arrow_rounded),
                      size: 16,
                      color: effectiveFg,
                    ),
                  );

                  final labelWidget = isInpaintTab
                      ? (isRepairing
                            ? AppShimmerText(
                                text: isAiEditMode
                                    ? context.l10n.dockAiEditing
                                    : context.l10n.dockInpainting,
                                style: labelStyle.copyWith(color: effectiveFg),
                                baseColor: colors.textMuted,
                                highlightColor: colors.textPrimary,
                                textAlign: TextAlign.center,
                              )
                            : AppTextSwap(
                                text: isAiEditMode
                                    ? context.l10n.startAiEdit
                                    : (viewModel.inpaint.hasResults
                                          ? context.l10n.inpaintRetry
                                          : context.l10n.startInpaint),
                                style: labelStyle.copyWith(color: effectiveFg),
                                textAlign: TextAlign.center,
                                alignment: Alignment.center,
                                enableBlur: false,
                              ))
                      : ListenableBuilder(
                          // 生成中的步数文案仅随实时进度控制器局部刷新
                          listenable: viewModel.liveProgressController,
                          builder: (context, _) {
                            final label = _buildButtonLabel(
                              context,
                              estimatedCost,
                            );
                            if (viewModel.isGenerating) {
                              return AppShimmerText(
                                text: label,
                                style: labelStyle.copyWith(color: effectiveFg),
                                baseColor: effectiveFg.withValues(
                                  alpha: AppOpacity.mutedHoverStrong,
                                ),
                                highlightColor: effectiveFg,
                                textAlign: TextAlign.center,
                              );
                            }
                            return Semantics(
                              label: _buildButtonLabel(
                                context,
                                estimatedCost,
                                forSemantics: true,
                              ),
                              excludeSemantics: true,
                              child: AppTextSwap(
                                text: label,
                                style: labelStyle.copyWith(color: effectiveFg),
                                textAlign: TextAlign.center,
                                alignment: Alignment.center,
                                enableBlur: false,
                              ),
                            );
                          },
                        );

                  return Semantics(
                    container: true,
                    button: true,
                    enabled: isEnabled,
                    child: AppTactilePressable(
                      tier: AppTactileTier.button,
                      maxTiltDeg: 0.0,
                      hapticTier: AppHapticTier.medium,
                      focusBorderRadius: BorderRadius.circular(AppRadius.pill),
                      enabled: isEnabled,
                      onTap: onTap,
                      child: AnimatedContainer(
                        duration: AppMotion.resolveDuration(
                          context,
                          AppMotionDurations.quick,
                        ),
                        curve: AppMotionCurves.smoothOut,
                        width: double.infinity,
                        constraints: BoxConstraints(
                          minHeight: compact ? 44 : 38,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: compact ? AppSpacing.smMd : AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: effectiveBg,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          border: Border.all(
                            color: effectiveFg.withValues(
                              alpha: AppOpacity.selectedHoverTint,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.max,
                          children: [
                            iconWidget,
                            const SizedBox(width: AppSpacing.sm),
                            Flexible(child: labelWidget),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
