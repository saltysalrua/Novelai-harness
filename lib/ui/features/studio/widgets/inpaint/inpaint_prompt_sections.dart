import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_ai_edit_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_editor_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_panel_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rich_prompt_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 局部修复页正/负向提示词与 AI 编辑指令区
class InpaintPromptSections extends StatelessWidget {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  final StudioViewModel viewModel;
  final RichPromptTextController promptController;
  final RichPromptTextController negativeController;
  final bool ucLocked;
  final bool isVisible;
  final PromptTokenUsageResolver tokenResolver;
  final Listenable tokenUsageListenable;

  const InpaintPromptSections({
    super.key,
    required this.viewModel,
    required this.promptController,
    required this.negativeController,
    required this.ucLocked,
    required this.isVisible,
    required this.tokenResolver,
    required this.tokenUsageListenable,
  });

  @override
  Widget build(BuildContext context) {
    final inpaint = viewModel.inpaint.params;
    final isAiEdit = inpaint.mode == InpaintMode.aiEdit;
    final isAiUpscale =
        isAiEdit && inpaint.aiEditTask == AiImageEditTask.upscale;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isAiUpscale) ...[
          _buildPositiveSection(context, inpaint, isAiEdit),
          const SizedBox(height: AppSpacing.md),
        ],
        if (!isAiEdit) ...[
          _buildNegativeSection(context, inpaint),
          const SizedBox(height: AppSpacing.xl),
        ] else
          const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  Widget _buildPositiveSection(
    BuildContext context,
    InpaintParams inpaint,
    bool isAiEdit,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isAiDecompose =
        isAiEdit && inpaint.aiEditTask == AiImageEditTask.decompose;
    final isAiSvgLayering =
        isAiEdit && inpaint.aiEditTask == AiImageEditTask.svgLayering;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: isAiEdit
              ? l10n.inpaintSectionInstruction
              : l10n.inpaintSectionPrompt,
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: AppSpacing.sm),
        InpaintToggleRow(
          label: isAiEdit
              ? l10n.inpaintReuseMainPromptAsInstruction
              : l10n.inpaintReuseMainPrompt,
          value: inpaint.useMainPrompt,
          onChanged: viewModel.inpaint.setUseMainPrompt,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (!inpaint.useMainPrompt) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  isAiEdit
                      ? l10n.inpaintCustomInstruction
                      : l10n.inpaintCustomPrompt,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              if (promptController.text.trim().isNotEmpty)
                ClearTextLink(
                  onTap: () {
                    promptController.clear();
                    viewModel.inpaint.setCustomPrompt('');
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xsSm),
          PromptEditorCard(
            controller: promptController,
            onChanged: viewModel.inpaint.setCustomPrompt,
            hintText: isAiDecompose
                ? l10n.inpaintDecomposeInstructionHint
                : isAiSvgLayering
                ? l10n.inpaintSvgInstructionHint
                : isAiEdit
                ? l10n.inpaintInstructionHint
                : l10n.inpaintPromptHint,
            minLines: 3,
            maxLines: 8,
            minHeight: 80.0,
            showQuickActions: !isAiEdit,
            enableAutocomplete:
                !isAiEdit && viewModel.config.enableTagAutocomplete,
            showTranslation: viewModel.config.showTagTranslations,
            // AI 整图编辑走外部绘图模型，不适用 NAI 分词器计数
            tokenUsageListenable: isAiEdit ? null : tokenUsageListenable,
            tokenUsageBuilder: isAiEdit
                ? null
                : () {
                    final latestInpaint = viewModel.inpaint.params;
                    return tokenResolver.resolvePositive(
                      viewModel,
                      viewModel.params.copyWith(
                        prompt: latestInpaint.customPrompt,
                      ),
                    );
                  },
          ),
        ] else
          ListenableBuilder(
            listenable: isVisible
                ? viewModel.workbench.promptTextNotifier
                : _emptyListenable,
            builder: (context, _) => _ReusedPromptPreview(
              label: l10n.inpaintMainPrompt,
              text: viewModel.params.prompt,
            ),
          ),
      ],
    );
  }

  Widget _buildNegativeSection(BuildContext context, InpaintParams inpaint) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InpaintToggleRow(
          label: l10n.inpaintReuseMainNegative,
          value: inpaint.useMainNegative,
          onChanged: viewModel.inpaint.setUseMainNegative,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (!inpaint.useMainNegative) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  l10n.inpaintCustomNegative,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              if (!ucLocked && negativeController.text.trim().isNotEmpty)
                ClearTextLink(
                  onTap: () {
                    negativeController.clear();
                    viewModel.inpaint.setCustomNegativePrompt('');
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xsSm),
          PromptEditorCard(
            controller: negativeController,
            onChanged: viewModel.inpaint.setCustomNegativePrompt,
            readOnly: ucLocked,
            hintText: ucLocked
                ? l10n.promptsMediumUcLocked
                : l10n.inpaintNegativePromptHint,
            minLines: 3,
            maxLines: 8,
            minHeight: 80.0,
            showQuickActions: !ucLocked,
            enableAutocomplete:
                !ucLocked && viewModel.config.enableTagAutocomplete,
            showTranslation: viewModel.config.showTagTranslations,
            tokenUsageListenable: tokenUsageListenable,
            tokenUsageBuilder: () {
              final latestInpaint = viewModel.inpaint.params;
              return tokenResolver.resolveNegative(
                viewModel,
                viewModel.params.copyWith(
                  negativePrompt: latestInpaint.customNegativePrompt,
                ),
              );
            },
          ),
        ] else
          ListenableBuilder(
            listenable: isVisible
                ? viewModel.workbench.promptTextNotifier
                : _emptyListenable,
            builder: (context, _) => _ReusedPromptPreview(
              label: l10n.inpaintMainNegativePrompt,
              text: viewModel.params.negativePrompt,
            ),
          ),
      ],
    );
  }
}

class _ReusedPromptPreview extends StatelessWidget {
  final String label;
  final String text;

  const _ReusedPromptPreview({required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isEmpty = text.trim().isEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.mutedBackground.withValues(alpha: AppOpacity.half),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.link_rounded, size: 14, color: colors.primary),
          const SizedBox(width: AppSpacing.xsSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.inpaintReusedLabel(label),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  isEmpty ? l10n.inpaintReusedPromptEmpty : text.trim(),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isEmpty ? colors.textMuted : colors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
