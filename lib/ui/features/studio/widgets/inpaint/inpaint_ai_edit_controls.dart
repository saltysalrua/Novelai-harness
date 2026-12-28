import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';

/// 局部修复页通用开关行
class InpaintToggleRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const InpaintToggleRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      focusBorderRadius: BorderRadius.circular(AppRadius.sm),
      semanticLabel: label,
      semanticToggled: value,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: colors.textPrimary),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          ExcludeSemantics(
            child: AppSwitch(
              value: value,
              onChanged: onChanged,
              canRequestFocus: false,
            ),
          ),
        ],
      ),
    );
  }
}

/// AI 整图编辑生成设置区 (任务模式、分辨率/思考强度、比例、透明背景与多轮会话)
class InpaintAiEditControls extends StatelessWidget {
  final StudioViewModel viewModel;

  const InpaintAiEditControls({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final inpaint = viewModel.inpaint.params;
    final isAiUpscale = inpaint.aiEditTask == AiImageEditTask.upscale;
    final isAiDecompose = inpaint.aiEditTask == AiImageEditTask.decompose;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTaskAndPrimaryRow(context, inpaint, isAiUpscale),
        if (!isAiUpscale) ...[
          const SizedBox(height: AppSpacing.md),
          _buildAspectAndResolutionRow(context, inpaint),
        ],
        if (!isAiUpscale && !isAiDecompose) ...[
          const SizedBox(height: AppSpacing.md),
          InpaintToggleRow(
            label: l10n.inpaintAiEditTransparentBackground,
            value: inpaint.aiEditTransparentBackground,
            onChanged: viewModel.inpaint.setAiEditTransparentBackground,
          ),
        ],
        if (viewModel.inpaint.isInteractionsImageEditProvider &&
            inpaint.aiEditTask == AiImageEditTask.edit) ...[
          const SizedBox(height: AppSpacing.sm),
          InpaintToggleRow(
            label: l10n.inpaintAiEditMultiTurn,
            value: inpaint.aiEditMultiTurn,
            onChanged: viewModel.inpaint.setAiEditMultiTurn,
          ),
          if (viewModel.inpaint.hasActiveAiEditSession) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                AppBadge(
                  label: l10n.inpaintAiEditSessionActive,
                  variant: AppBadgeVariant.success,
                ),
                const Spacer(),
                AppActionButton(
                  label: l10n.inpaintAiEditResetSession,
                  icon: Icons.refresh_rounded,
                  variant: AppActionButtonVariant.outlined,
                  onPressed: viewModel.inpaint.resetAiEditSession,
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildTaskAndPrimaryRow(
    BuildContext context,
    InpaintParams inpaint,
    bool isAiUpscale,
  ) {
    final l10n = context.l10n;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionHeader(
                title: l10n.inpaintAiEditTask,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppDropdown<AiImageEditTask>.simple(
                value: inpaint.aiEditTask,
                items: AiImageEditTask.values,
                labelOf: (t) => switch (t) {
                  AiImageEditTask.edit => l10n.inpaintAiEditTaskEdit,
                  AiImageEditTask.upscale => l10n.inpaintAiEditTaskUpscale,
                  AiImageEditTask.decompose => l10n.inpaintAiEditTaskDecompose,
                  AiImageEditTask.svgLayering =>
                    l10n.inpaintAiEditTaskSvgLayering,
                },
                iconOf: (t) => switch (t) {
                  AiImageEditTask.edit => Icons.auto_fix_high_rounded,
                  AiImageEditTask.upscale => Icons.hd_outlined,
                  AiImageEditTask.decompose => Icons.layers_outlined,
                  AiImageEditTask.svgLayering => Icons.polyline_outlined,
                },
                onChanged: viewModel.inpaint.setAiEditTask,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.smMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionHeader(
                title: isAiUpscale
                    ? l10n.inpaintAiEditResolution
                    : l10n.inpaintAiEditThinkingLevel,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (isAiUpscale)
                AppDropdown<String>.simple(
                  value:
                      AiEditOptions.upscaleResolutions.contains(
                        inpaint.aiEditResolution,
                      )
                      ? inpaint.aiEditResolution
                      : '2K',
                  items: AiEditOptions.upscaleResolutions,
                  labelOf: (v) => v,
                  iconOf: (_) => Icons.photo_size_select_actual_outlined,
                  onChanged: viewModel.inpaint.setAiEditResolution,
                )
              else
                AppDropdown<String>.simple(
                  value:
                      AiEditOptions.uiThinkingLevels.contains(
                        inpaint.aiEditThinkingLevel,
                      )
                      ? inpaint.aiEditThinkingLevel
                      : '',
                  items: AiEditOptions.uiThinkingLevels,
                  labelOf: (v) => switch (v) {
                    'minimal' => l10n.inpaintAiEditThinkingMinimal,
                    'medium' => l10n.inpaintAiEditThinkingMedium,
                    'high' => l10n.inpaintAiEditThinkingHigh,
                    _ => l10n.commonDefault,
                  },
                  iconOf: (_) => Icons.psychology_outlined,
                  onChanged: viewModel.inpaint.setAiEditThinkingLevel,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAspectAndResolutionRow(
    BuildContext context,
    InpaintParams inpaint,
  ) {
    final l10n = context.l10n;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionHeader(
                title: l10n.inpaintAiEditAspectRatio,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppDropdown<String>.simple(
                key: const ValueKey('inpaint_ai_edit_aspect_ratio_dropdown'),
                value:
                    AiEditOptions.uiAspectRatios.contains(
                      inpaint.aiEditAspectRatio,
                    )
                    ? inpaint.aiEditAspectRatio
                    : '',
                items: AiEditOptions.uiAspectRatios,
                labelOf: (v) => v.isEmpty ? l10n.inpaintAiEditFollowSource : v,
                iconOf: (_) => Icons.aspect_ratio_rounded,
                onChanged: viewModel.inpaint.setAiEditAspectRatio,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.smMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSectionHeader(
                title: l10n.inpaintAiEditResolution,
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: AppSpacing.sm),
              AppDropdown<String>.simple(
                key: const ValueKey('inpaint_ai_edit_resolution_dropdown'),
                value:
                    AiEditOptions.uiResolutions.contains(
                      inpaint.aiEditResolution,
                    )
                    ? inpaint.aiEditResolution
                    : '',
                items: AiEditOptions.uiResolutions,
                labelOf: (v) => v.isEmpty ? l10n.commonDefault : v,
                iconOf: (_) => Icons.photo_size_select_actual_outlined,
                onChanged: viewModel.inpaint.setAiEditResolution,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
