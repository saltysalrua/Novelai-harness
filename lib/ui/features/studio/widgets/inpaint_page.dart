import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_canvas_actions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_ai_edit_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_ai_edit_model_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_geometry_card.dart';
import 'package:novelai_harness/ui/features/studio/widgets/inpaint/inpaint_prompt_sections.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_panel_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/rich_prompt_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 侧边栏页面三：局部修复与焦点特写配置页 (Notion 极简风格)
class InpaintPage extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool showHeader;
  final double topContentInset;

  const InpaintPage({
    super.key,
    required this.viewModel,
    this.showHeader = true,
    this.topContentInset = 0,
  });

  @override
  State<InpaintPage> createState() => _InpaintPageState();
}

class _InpaintPageState extends State<InpaintPage> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  late final RichPromptTextController _promptController;
  late final RichPromptTextController _negativeController;
  late final PromptTokenUsageResolver _tokenResolver =
      PromptTokenUsageResolver();
  late Listenable _pageListenable;
  late Listenable _tokenUsageListenable;

  Listenable _buildPageListenable() => Listenable.merge([
    widget.viewModel,
    widget.viewModel.workbench,
    widget.viewModel.inpaint,
    widget.viewModel.canvas,
  ]);

  Listenable _buildTokenUsageListenable() => Listenable.merge([
    widget.viewModel.inpaint,
    widget.viewModel.workbench,
    widget.viewModel.workbench.promptTextNotifier,
    widget.viewModel.workbench.promptTokenCounterReadyRevision,
    _tokenResolver.tick,
  ]);

  @override
  void initState() {
    super.initState();
    _pageListenable = _buildPageListenable();
    _tokenUsageListenable = _buildTokenUsageListenable();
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
      _tokenUsageListenable = _buildTokenUsageListenable();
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
    _tokenResolver.dispose();
    _promptController.dispose();
    _negativeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          if (!vm.workbench.isPromptTokenCounterReady(inpaintModel)) {
            unawaited(vm.workbench.precachePromptTokenizers(inpaintModel));
          }
        }
        final ucLocked =
            !isAiEdit &&
            inpaintModel == NaiModel.v5Full &&
            vm.params.isMediumEffort;
        _syncPromptControllers(inpaint, isAiEdit);

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            (widget.showHeader ? AppSpacing.lg : AppSpacing.md) +
                widget.topContentInset,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showHeader) _buildHeader(context, vm),
              AppSectionHeader(
                title: l10n.inpaintSectionMode,
                padding: EdgeInsets.zero,
              ),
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
              AppCardResize(
                alignment: Alignment.topLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isFocus) ...[
                      InpaintGeometryCard(geometry: geometry),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (isAiEdit) ...[
                      InpaintAiEditModelCard(viewModel: vm),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                  ],
                ),
              ),
              if (isAiEdit) ...[
                InpaintAiEditControls(viewModel: vm),
                const SizedBox(height: AppSpacing.lg),
              ],
              _buildSliders(vm, inpaint, isFocus: isFocus, isAiEdit: isAiEdit),
              InpaintPromptSections(
                viewModel: vm,
                promptController: _promptController,
                negativeController: _negativeController,
                ucLocked: ucLocked,
                isVisible: isVisible,
                tokenResolver: _tokenResolver,
                tokenUsageListenable: isVisible
                    ? _tokenUsageListenable
                    : _emptyListenable,
              ),
            ],
          ),
        );
      },
    );
  }

  void _syncPromptControllers(InpaintParams inpaint, bool isAiEdit) {
    if (_promptController.text != inpaint.customPrompt) {
      _promptController.text = inpaint.customPrompt;
    }
    if (_negativeController.text != inpaint.customNegativePrompt) {
      _negativeController.text = inpaint.customNegativePrompt;
    }
    final showCategoryColors = widget.viewModel.config.showTagCategoryColors;
    _promptController.setHighlightOptions(
      categoryColors: showCategoryColors,
      highlightEnabled: !isAiEdit,
    );
    _negativeController.setHighlightOptions(categoryColors: showCategoryColors);
  }

  Widget _buildHeader(BuildContext context, StudioViewModel vm) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: PageHeader(title: l10n.inpaintPageTitle)),
            const SizedBox(width: AppSpacing.sm),
            AppActionButton(
              label: l10n.importImageDialogTitle,
              icon: Icons.add_photo_alternate_outlined,
              variant: AppActionButtonVariant.outlined,
              onPressed: () => pickAndImportImageForInpaint(context, vm),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }

  Widget _buildSliders(
    StudioViewModel vm,
    InpaintParams inpaint, {
    required bool isFocus,
    required bool isAiEdit,
  }) {
    final l10n = context.l10n;
    if (isAiEdit) {
      return const SizedBox(height: AppSpacing.xs);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isFocus) ...[
          AppNumberSlider.integer(
            title: l10n.inpaintContextPadding,
            value: inpaint.contextPadding.round(),
            min: 16,
            max: 192,
            onChanged: (v) => vm.inpaint.setContextPadding(v.toDouble()),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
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
      ],
    );
  }
}
