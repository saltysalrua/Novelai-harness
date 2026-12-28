import 'package:flutter/material.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_advanced_section.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_comfy_sections.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_model_section.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_seed_and_sampler_row.dart';
import 'package:novelai_harness/ui/features/studio/widgets/resolution_pad_picker.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';

/// 侧边栏页面一：参数设置 (模型 / 分辨率 / 采样属性 / 高级选项)
class ParametersPage extends StatefulWidget {
  final StudioViewModel viewModel;
  final double topContentInset;

  const ParametersPage({
    super.key,
    required this.viewModel,
    this.topContentInset = 0,
  });

  @override
  State<ParametersPage> createState() => _ParametersPageState();
}

class _ParametersPageState extends State<ParametersPage> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  late final TextEditingController _seedController;
  late Listenable _pageListenable;

  Listenable _buildPageListenable() => Listenable.merge([
    widget.viewModel.workbench,
    widget.viewModel.comfyUi,
    widget.viewModel.layout,
  ]);

  @override
  void initState() {
    super.initState();
    _pageListenable = _buildPageListenable();
    final seed = widget.viewModel.params.seed;
    _seedController = TextEditingController(text: seed < 0 ? '' : '$seed');
    widget.viewModel.workbench.addListener(_syncSeedFromViewModel);
  }

  void _syncSeedFromViewModel() {
    final seed = widget.viewModel.params.seed;
    final seedStr = seed < 0 ? '' : '$seed';
    if (_seedController.text != seedStr) {
      _seedController.value = TextEditingValue(
        text: seedStr,
        selection: TextSelection.collapsed(offset: seedStr.length),
      );
    }
  }

  @override
  void didUpdateWidget(covariant ParametersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.workbench.removeListener(_syncSeedFromViewModel);
      _pageListenable = _buildPageListenable();
      widget.viewModel.workbench.addListener(_syncSeedFromViewModel);
      _syncSeedFromViewModel();
    }
  }

  @override
  void dispose() {
    widget.viewModel.workbench.removeListener(_syncSeedFromViewModel);
    _seedController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      // 隐藏页暂停表单订阅；重新激活时立即读取最新参数。
      listenable: TickerMode.valuesOf(context).enabled
          ? _pageListenable
          : _emptyListenable,
      builder: (context, _) {
        final viewModel = widget.viewModel;
        final params = viewModel.params;

        return ListView(
          padding: const EdgeInsets.all(
            AppSpacing.lg,
          ).copyWith(top: AppSpacing.lg + widget.topContentInset),
          children: [
            PageHeader(title: l10n.tabParameters),
            const SizedBox(height: AppSpacing.lg),
            AppSegmentedCardBar<String>(
              items: [
                AppSegmentedItem(
                  value: 'novelai',
                  label: l10n.comfyBackendNovelAI,
                ),
                AppSegmentedItem(
                  value: 'comfyui',
                  label: l10n.comfyBackendComfyUI,
                ),
              ],
              selectedValue: viewModel.isComfyUiMode ? 'comfyui' : 'novelai',
              expand: true,
              onValueChanged: (v) => viewModel.comfyUi.setMode(v == 'comfyui'),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (viewModel.isComfyUiMode)
              ParametersComfyConnectionCard(viewModel: viewModel)
            else
              ParametersModelSection(viewModel: viewModel),
            const SizedBox(height: AppSpacing.lg),
            ResolutionPadPicker(
              width: params.width,
              height: params.height,
              isOpusFree: params.isOpusFree,
              showCostBadge: !viewModel.isComfyUiMode,
              defaultOpusFreeLock: viewModel.config.opusFreeMode,
              isRatioMpMode: viewModel.layout.resolutionRatioMpMode,
              onRatioMpModeChanged: viewModel.layout.setResolutionRatioMpMode,
              opusFreeLocked: viewModel.layout.resolutionOpusFreeLocked,
              onOpusFreeLockedChanged:
                  viewModel.layout.setResolutionOpusFreeLocked,
              favoriteResolutions: viewModel.workbench.favoriteResolutions,
              recentResolutions: viewModel.workbench.recentResolutions,
              onChanged: (dims) =>
                  viewModel.workbench.applyResolution(dims.width, dims.height),
              onToggleFavorite: () => viewModel.workbench
                  .toggleFavoriteResolution(params.width, params.height),
              onToggleFavoriteEntry: (w, h) =>
                  viewModel.workbench.toggleFavoriteResolution(w, h),
              onRenameFavoriteEntry: (w, h, label) =>
                  viewModel.workbench.renameFavoriteResolution(w, h, label),
              onRemoveRecentEntry: (w, h) =>
                  viewModel.workbench.removeRecentResolution(w, h),
            ),
            const SizedBox(height: 18),
            AppNumberSlider.integer(
              title: l10n.paramsSteps,
              value: params.effectiveSteps,
              min: 1,
              max: 50,
              enabled: !params.isMediumEffort,
              onChanged: (v) =>
                  viewModel.updateParams(params.copyWith(steps: v)),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppNumberSlider(
              title: l10n.paramsPromptGuidance,
              value: params.scale,
              min: 1.0,
              max: 15.0,
              fractionDigits: 1,
              onChanged: (v) =>
                  viewModel.updateParams(params.copyWith(scale: v)),
            ),
            const SizedBox(height: 18),
            ParametersSeedAndSamplerRow(
              viewModel: viewModel,
              seedController: _seedController,
              showSampler: !viewModel.isComfyUiMode,
            ),
            const SizedBox(height: AppSpacing.mdLg),
            if (viewModel.isComfyUiMode) ...[
              ParametersComfySamplingSection(viewModel: viewModel),
              const SizedBox(height: AppSpacing.mdLg),
            ],
            if (!viewModel.isComfyUiMode)
              ParametersAdvancedSection(viewModel: viewModel),
          ],
        );
      },
    );
  }
}
