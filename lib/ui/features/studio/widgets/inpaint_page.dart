import 'dart:async' show unawaited;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/prompt_token_counter_service.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_key_value_row.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_editor_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rich_prompt_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

const _aiEditAspectRatios = [
  '',
  '1:1',
  '2:3',
  '3:2',
  '3:4',
  '4:3',
  '4:5',
  '5:4',
  '9:16',
  '16:9',
  '21:9',
  '1:4',
  '4:1',
  '1:8',
  '8:1',
];

const _aiEditResolutions = ['', '1K', '1.5K', '2K', '4K', '8K'];
const _aiEditUpscaleResolutions = ['2K', '4K', '8K'];
const _aiEditThinkingLevels = ['', 'minimal', 'medium', 'high'];

/// 侧边栏页面三：局部修复与焦点特写配置页 (Notion 极简风格)
class InpaintPage extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool showHeader;

  const InpaintPage({
    super.key,
    required this.viewModel,
    this.showHeader = true,
  });

  @override
  State<InpaintPage> createState() => _InpaintPageState();
}

class _InpaintPageState extends State<InpaintPage> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  late final RichPromptTextController _promptController;
  late final RichPromptTextController _negativeController;
  late Listenable _pageListenable;

  Listenable _buildPageListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.inpaint,
    widget.viewModel.canvas,
    PromptTokenCounterService.instance.readyRevision,
  ]);

  @override
  void initState() {
    super.initState();
    _pageListenable = _buildPageListenable();
    _promptController = RichPromptTextController(
      text: widget.viewModel.inpaint.params.customPrompt,
    );
    _negativeController = RichPromptTextController(
      text: widget.viewModel.inpaint.params.customNegativePrompt,
    );
  }

  @override
  void didUpdateWidget(InpaintPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      _pageListenable = _buildPageListenable();
    }
    if (widget.viewModel.inpaint.params.customPrompt !=
        _promptController.text) {
      _promptController.text = widget.viewModel.inpaint.params.customPrompt;
    }
    if (widget.viewModel.inpaint.params.customNegativePrompt !=
        _negativeController.text) {
      _negativeController.text =
          widget.viewModel.inpaint.params.customNegativePrompt;
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    _negativeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isVisible = TickerMode.valuesOf(context).enabled;
    return ListenableBuilder(
      // 保活隐藏页暂停表单订阅，避免在后台重复计算修复几何与提示词布局。
      listenable: isVisible ? _pageListenable : _emptyListenable,
      builder: (context, _) {
        final vm = widget.viewModel;
        final inpaint = vm.inpaint.params;
        final geometry = vm.inpaint.geometry;
        final isFocus = inpaint.mode == InpaintMode.focus;
        final isAiEdit = inpaint.mode == InpaintMode.aiEdit;
        final inpaintModel = inpaint.customModel ?? vm.params.model;
        if (isVisible &&
            !isAiEdit &&
            !vm.isComfyUiMode &&
            (!inpaint.useMainPrompt || !inpaint.useMainNegative)) {
          if (!PromptTokenCounterService.instance.isReady(inpaintModel)) {
            unawaited(vm.workbench.precachePromptTokenizers(inpaintModel));
          }
        }
        final isAiUpscale =
            isAiEdit && inpaint.aiEditTask == AiImageEditTask.upscale;
        final isAiDecompose =
            isAiEdit && inpaint.aiEditTask == AiImageEditTask.decompose;
        final isAiSvgLayering =
            isAiEdit && inpaint.aiEditTask == AiImageEditTask.svgLayering;
        final ucLocked =
            !isAiEdit &&
            inpaintModel == NaiModel.v5Full &&
            vm.params.isMediumEffort;

        if (_promptController.text != inpaint.customPrompt) {
          _promptController.text = inpaint.customPrompt;
        }
        if (_negativeController.text != inpaint.customNegativePrompt) {
          _negativeController.text = inpaint.customNegativePrompt;
        }

        final showCategoryColors = vm.config.showTagCategoryColors;
        _promptController.setHighlightOptions(
          categoryColors: showCategoryColors,
          highlightEnabled: !isAiEdit,
        );
        _negativeController.setHighlightOptions(
          categoryColors: showCategoryColors,
        );

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            widget.showHeader ? AppSpacing.lg : AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showHeader) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: PageHeader(title: l10n.inpaintPageTitle)),
                    const SizedBox(width: 8),
                    AppActionButton(
                      label: l10n.inpaintImportImage,
                      icon: Icons.add_photo_alternate_outlined,
                      variant: AppActionButtonVariant.outlined,
                      onPressed: () =>
                          pickAndImportImageForInpaint(context, vm),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // 1. 修复模式切换 (AppSegmentedCardBar 选项)
              SectionHeader(l10n.inpaintSectionMode),
              const SizedBox(height: AppSpacing.sm),
              AppSegmentedCardBar<InpaintMode>(
                items: [
                  AppSegmentedItem(
                    value: InpaintMode.focus,
                    label: l10n.inpaintModeFocus,
                  ),
                  AppSegmentedItem(
                    value: InpaintMode.standard,
                    label: l10n.inpaintModeStandard,
                  ),
                  AppSegmentedItem(
                    value: InpaintMode.aiEdit,
                    label: l10n.inpaintModeAiEdit,
                  ),
                ],
                selectedValue: inpaint.mode,
                expand: true,
                onValueChanged: vm.inpaint.setMode,
              ),
              const SizedBox(height: AppSpacing.lg),

              // 2. 焦点几何信息卡 (AppCollapsibleSection + AppBadge + AppKeyValueRow)
              AppCardResize(
                alignment: Alignment.topLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isFocus) ...[
                      _buildGeometryCard(context, geometry),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (isAiEdit) ...[
                      _buildAiEditCard(context, vm),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                  ],
                ),
              ),

              // 2c. AI 整图编辑生成设置 (支持 Nano Banana 3 任务模式、8K、扩展比例、透明背景、思考强度与多轮会话)
              if (isAiEdit) ...[
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHeader(l10n.inpaintAiEditTask),
                          const SizedBox(height: AppSpacing.sm),
                          AppDropdown<AiImageEditTask>.simple(
                            value: inpaint.aiEditTask,
                            items: AiImageEditTask.values,
                            labelOf: (t) => switch (t) {
                              AiImageEditTask.edit =>
                                l10n.inpaintAiEditTaskEdit,
                              AiImageEditTask.upscale =>
                                l10n.inpaintAiEditTaskUpscale,
                              AiImageEditTask.decompose =>
                                l10n.inpaintAiEditTaskDecompose,
                              AiImageEditTask.svgLayering =>
                                l10n.inpaintAiEditTaskSvgLayering,
                            },
                            iconOf: (t) => switch (t) {
                              AiImageEditTask.edit =>
                                Icons.auto_fix_high_rounded,
                              AiImageEditTask.upscale => Icons.hd_outlined,
                              AiImageEditTask.decompose =>
                                Icons.layers_outlined,
                              AiImageEditTask.svgLayering =>
                                Icons.polyline_outlined,
                            },
                            onChanged: vm.inpaint.setAiEditTask,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHeader(
                            isAiUpscale
                                ? l10n.inpaintAiEditResolution
                                : l10n.inpaintAiEditThinkingLevel,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          if (isAiUpscale)
                            AppDropdown<String>.simple(
                              value:
                                  _aiEditUpscaleResolutions.contains(
                                    inpaint.aiEditResolution,
                                  )
                                  ? inpaint.aiEditResolution
                                  : '2K',
                              items: _aiEditUpscaleResolutions,
                              labelOf: (v) => v,
                              iconOf: (_) =>
                                  Icons.photo_size_select_actual_outlined,
                              onChanged: vm.inpaint.setAiEditResolution,
                            )
                          else
                            AppDropdown<String>.simple(
                              value:
                                  _aiEditThinkingLevels.contains(
                                    inpaint.aiEditThinkingLevel,
                                  )
                                  ? inpaint.aiEditThinkingLevel
                                  : '',
                              items: _aiEditThinkingLevels,
                              labelOf: (v) => switch (v) {
                                'minimal' => l10n.inpaintAiEditThinkingMinimal,
                                'medium' => l10n.inpaintAiEditThinkingMedium,
                                'high' => l10n.inpaintAiEditThinkingHigh,
                                _ => l10n.inpaintAiEditThinkingDefault,
                              },
                              iconOf: (_) => Icons.psychology_outlined,
                              onChanged: vm.inpaint.setAiEditThinkingLevel,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (!isAiUpscale) ...[
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionHeader(l10n.inpaintAiEditAspectRatio),
                            const SizedBox(height: AppSpacing.sm),
                            AppDropdown<String>.simple(
                              key: const ValueKey(
                                'inpaint_ai_edit_aspect_ratio_dropdown',
                              ),
                              value:
                                  _aiEditAspectRatios.contains(
                                    inpaint.aiEditAspectRatio,
                                  )
                                  ? inpaint.aiEditAspectRatio
                                  : '',
                              items: _aiEditAspectRatios,
                              labelOf: (v) => v.isEmpty
                                  ? l10n.inpaintAiEditFollowSource
                                  : v,
                              iconOf: (_) => Icons.aspect_ratio_rounded,
                              onChanged: vm.inpaint.setAiEditAspectRatio,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SectionHeader(l10n.inpaintAiEditResolution),
                            const SizedBox(height: AppSpacing.sm),
                            AppDropdown<String>.simple(
                              key: const ValueKey(
                                'inpaint_ai_edit_resolution_dropdown',
                              ),
                              value:
                                  _aiEditResolutions.contains(
                                    inpaint.aiEditResolution,
                                  )
                                  ? inpaint.aiEditResolution
                                  : '',
                              items: _aiEditResolutions,
                              labelOf: (v) => v.isEmpty
                                  ? l10n.inpaintAiEditDefaultResolution
                                  : v,
                              iconOf: (_) =>
                                  Icons.photo_size_select_actual_outlined,
                              onChanged: vm.inpaint.setAiEditResolution,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                if (!isAiUpscale && !isAiDecompose) ...[
                  const SizedBox(height: AppSpacing.md),
                  _buildToggleRow(
                    context: context,
                    label: l10n.inpaintAiEditTransparentBackground,
                    value: inpaint.aiEditTransparentBackground,
                    onChanged: vm.inpaint.setAiEditTransparentBackground,
                  ),
                ],
                if (vm.inpaint.isInteractionsImageEditProvider &&
                    inpaint.aiEditTask == AiImageEditTask.edit) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _buildToggleRow(
                    context: context,
                    label: l10n.inpaintAiEditMultiTurn,
                    value: inpaint.aiEditMultiTurn,
                    onChanged: vm.inpaint.setAiEditMultiTurn,
                  ),
                  if (vm.inpaint.hasActiveAiEditSession) ...[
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
                          onPressed: vm.inpaint.resetAiEditSession,
                        ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: AppSpacing.lg),
              ],

              // 3. 数值滑块调节 (NovelAI 重绘专属，AI 整图编辑不需要)
              if (isFocus && !isAiEdit) ...[
                AppNumberSlider.integer(
                  title: l10n.inpaintContextPadding,
                  value: inpaint.contextPadding.round(),
                  min: 16,
                  max: 192,
                  onChanged: (v) => vm.inpaint.setContextPadding(v.toDouble()),
                ),
                const SizedBox(height: AppSpacing.md),
              ],

              if (!isAiEdit) ...[
                AppNumberSlider(
                  title: l10n.inpaintStrength,
                  value: inpaint.strength,
                  min: 0.0,
                  max: 1.0,
                  fractionDigits: 2,
                  onChanged: vm.inpaint.setStrength,
                ),
                const SizedBox(height: AppSpacing.md),

                AppNumberSlider(
                  title: l10n.inpaintNoise,
                  value: inpaint.noise,
                  min: 0.0,
                  max: 1.0,
                  fractionDigits: 2,
                  onChanged: vm.inpaint.setNoise,
                ),
                const SizedBox(height: AppSpacing.lg),
              ] else
                const SizedBox(height: AppSpacing.xs),

              // 4. 提示词与指令选项 (直接超分模式不接受文本指令，隐藏该区)
              if (!isAiUpscale) ...[
                SectionHeader(
                  isAiEdit
                      ? l10n.inpaintSectionInstruction
                      : l10n.inpaintSectionPrompt,
                ),
                const SizedBox(height: AppSpacing.sm),

                _buildToggleRow(
                  context: context,
                  label: isAiEdit
                      ? l10n.inpaintReuseMainPromptAsInstruction
                      : l10n.inpaintReuseMainPrompt,
                  value: inpaint.useMainPrompt,
                  onChanged: vm.inpaint.setUseMainPrompt,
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
                      if (_promptController.text.trim().isNotEmpty)
                        ClearTextLink(
                          onTap: () {
                            _promptController.clear();
                            vm.inpaint.setCustomPrompt('');
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  PromptEditorCard(
                    controller: _promptController,
                    onChanged: vm.inpaint.setCustomPrompt,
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
                        !isAiEdit && vm.config.enableTagAutocomplete,
                    showTranslation: vm.config.showTagTranslations,
                    // AI 整图编辑走外部绘图模型，不适用 NAI 分词器计数
                    tokenUsage: isAiEdit
                        ? null
                        : PromptTokenCounterService.instance.countPositive(
                            vm.params.copyWith(prompt: inpaint.customPrompt),
                          ),
                  ),
                ] else ...[
                  _buildReusedPromptPreview(
                    context: context,
                    label: l10n.inpaintMainPrompt,
                    text: vm.params.prompt,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
              ],

              if (!isAiEdit) ...[
                _buildToggleRow(
                  context: context,
                  label: l10n.inpaintReuseMainNegative,
                  value: inpaint.useMainNegative,
                  onChanged: vm.inpaint.setUseMainNegative,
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
                      if (!ucLocked &&
                          _negativeController.text.trim().isNotEmpty)
                        ClearTextLink(
                          onTap: () {
                            _negativeController.clear();
                            vm.inpaint.setCustomNegativePrompt('');
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  PromptEditorCard(
                    controller: _negativeController,
                    onChanged: vm.inpaint.setCustomNegativePrompt,
                    readOnly: ucLocked,
                    hintText: ucLocked
                        ? l10n.promptsMediumUcLocked
                        : l10n.inpaintNegativePromptHint,
                    minLines: 3,
                    maxLines: 8,
                    minHeight: 80.0,
                    showQuickActions: !ucLocked,
                    enableAutocomplete:
                        !ucLocked && vm.config.enableTagAutocomplete,
                    showTranslation: vm.config.showTagTranslations,
                    tokenUsage: PromptTokenCounterService.instance
                        .countNegative(
                          vm.params.copyWith(
                            negativePrompt: inpaint.customNegativePrompt,
                          ),
                        ),
                  ),
                ] else ...[
                  _buildReusedPromptPreview(
                    context: context,
                    label: l10n.inpaintMainNegativePrompt,
                    text: vm.params.negativePrompt,
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
              ] else
                const SizedBox(height: AppSpacing.sm),
            ],
          ),
        );
      },
    );
  }

  /// AI 整图编辑绘图模型配置卡 (支持在修复页直接切换供应商与绘图模型)
  Widget _buildAiEditCard(BuildContext context, StudioViewModel vm) {
    final colors = context.colors;
    final l10n = context.l10n;
    final inpaintCtrl = vm.inpaint;
    final providers = inpaintCtrl.availableImageEditProviders;
    final selectedProviderId = inpaintCtrl.imageEditProviderId;
    final selectedModelId = inpaintCtrl.imageEditModelId;
    final imageModels = inpaintCtrl.imageEditProviderModels;
    final selectedProvider = providers
        .where((p) => p.id == selectedProviderId)
        .firstOrNull;
    final missingApiKey =
        selectedProvider != null && selectedProvider.apiKey.trim().isEmpty;

    final nameCounts = <String, int>{};
    for (final m in imageModels) {
      nameCounts[m.name] = (nameCounts[m.name] ?? 0) + 1;
    }

    return AppCollapsibleSection(
      initiallyExpanded: true,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      headerWidget: Row(
        children: [
          Icon(Icons.auto_awesome, size: 14, color: colors.textSecondary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.inpaintImageModel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      trailing: AppBadge(
        label: l10n.inpaintConsumeQuota,
        variant: AppBadgeVariant.warning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.inpaintProvider,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          AppDropdown<String>(
            value: selectedProviderId,
            variant: AppDropdownVariant.compact,
            items: [
              AppDropdownItem(
                value: '',
                label: l10n.settingsDropdownNotConfigured,
              ),
              ...providers.map(
                (p) => AppDropdownItem(value: p.id, label: p.name),
              ),
            ],
            onChanged: inpaintCtrl.setImageEditProvider,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            l10n.inpaintModel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          AppDropdown<String>(
            value: selectedModelId,
            enabled: selectedProviderId.isNotEmpty,
            variant: AppDropdownVariant.compact,
            items: [
              AppDropdownItem(
                value: '',
                label: l10n.settingsDropdownNoModelSelected,
              ),
              ...imageModels.map(
                (m) => AppDropdownItem(
                  value: m.id,
                  label: (nameCounts[m.name] ?? 0) > 1
                      ? '${m.name} (${m.id})'
                      : m.name,
                  tooltip: m.id,
                ),
              ),
              if (selectedModelId.isNotEmpty &&
                  !imageModels.any((m) => m.id == selectedModelId))
                AppDropdownItem(
                  value: selectedModelId,
                  label: l10n.settingsImageEditUnrecognizedModel(
                    selectedModelId,
                  ),
                ),
            ],
            onChanged: inpaintCtrl.setImageEditModel,
          ),
          if (selectedModelId.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                selectedModelId,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: colors.textSecondary,
                ),
              ),
            ),
          if (missingApiKey)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                l10n.vmAiEditNoKey(selectedProvider.name),
                style: TextStyle(fontSize: 11, color: colors.warning),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGeometryCard(BuildContext context, InpaintGeometry geometry) {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppCollapsibleSection(
      initiallyExpanded: true,
      headerPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      headerWidget: Row(
        children: [
          Icon(
            Icons.aspect_ratio_outlined,
            size: 14,
            color: colors.textSecondary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              l10n.inpaintLatentFocusGeometry,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      trailing: AppBadge(
        label: geometry.isOpusFree ? l10n.opusFree : l10n.inpaintRequiresPoints,
        variant: geometry.isOpusFree
            ? AppBadgeVariant.success
            : AppBadgeVariant.warning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppKeyValueRow(
            label: l10n.inpaintTargetSelection,
            value:
                '${geometry.focusBounds.width.round()} × ${geometry.focusBounds.height.round()} px',
          ),
          AppKeyValueRow(
            label: l10n.inpaintContextCrop,
            value:
                '${geometry.contextCrop.width.round()} × ${geometry.contextCrop.height.round()} px',
          ),
          AppKeyValueRow(
            label: l10n.inpaintRequestResolution,
            value:
                '${geometry.requestWidth} × ${geometry.requestHeight} (${l10n.inpaintSupersample(geometry.scale.toStringAsFixed(2))})',
          ),
        ],
      ),
    );
  }

  Widget _buildToggleRow({
    required BuildContext context,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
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
            AppSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }

  Widget _buildReusedPromptPreview({
    required BuildContext context,
    required String label,
    required String text,
  }) {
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
        color: colors.mutedBackground.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.link_rounded, size: 14, color: colors.primary),
          const SizedBox(width: 6),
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
                const SizedBox(height: 2),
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
