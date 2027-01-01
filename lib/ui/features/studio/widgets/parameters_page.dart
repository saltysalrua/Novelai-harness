import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_advanced_section.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_comfy_sections.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_model_section.dart';
import 'package:novelai_harness/ui/features/studio/widgets/parameters/parameters_seed_and_sampler_row.dart';
import 'package:novelai_harness/ui/features/studio/widgets/resolution_pad_picker.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/tour/studio_tour_anchor.dart';

typedef _ParametersSnapshot = ({
  bool isComfyUi,
  NaiModel model,
  NaiEffort effort,
  bool forcedByRef,
  bool isMedium,
  int steps,
  double scale,
  int seed,
  NaiSeedMode seedMode,
  NaiSeedTiming seedTiming,
  NaiSampler sampler,
  double cfgRescale,
  NoiseSchedule noiseSchedule,
});

class _ResolutionSnapshot {
  final int width;
  final int height;
  final bool isOpusFree;
  final bool isComfyUi;
  final bool defaultOpusFreeLock;
  final bool? isRatioMpMode;
  final bool? opusFreeLocked;
  final List<ResolutionEntry> favoriteResolutions;
  final List<ResolutionEntry> recentResolutions;

  const _ResolutionSnapshot({
    required this.width,
    required this.height,
    required this.isOpusFree,
    required this.isComfyUi,
    required this.defaultOpusFreeLock,
    required this.isRatioMpMode,
    required this.opusFreeLocked,
    required this.favoriteResolutions,
    required this.recentResolutions,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ResolutionSnapshot &&
          width == other.width &&
          height == other.height &&
          isOpusFree == other.isOpusFree &&
          isComfyUi == other.isComfyUi &&
          defaultOpusFreeLock == other.defaultOpusFreeLock &&
          isRatioMpMode == other.isRatioMpMode &&
          opusFreeLocked == other.opusFreeLocked &&
          listEquals(favoriteResolutions, other.favoriteResolutions) &&
          listEquals(recentResolutions, other.recentResolutions);

  @override
  int get hashCode => Object.hash(
    width,
    height,
    isOpusFree,
    isComfyUi,
    defaultOpusFreeLock,
    isRatioMpMode,
    opusFreeLocked,
    favoriteResolutions.length,
    recentResolutions.length,
  );
}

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

  bool _listening = false;
  late final TextEditingController _seedController;
  late final ValueNotifier<_ParametersSnapshot> _paramsNotifier;
  late final ValueNotifier<_ResolutionSnapshot> _resolutionNotifier;

  static _ParametersSnapshot _readParams(StudioViewModel vm) {
    final p = vm.params;
    return (
      isComfyUi: vm.isComfyUiMode,
      model: p.model,
      effort: p.effectiveEffort,
      forcedByRef: p.isEffortForcedByPreciseReference,
      isMedium: p.isMediumEffort,
      steps: p.effectiveSteps,
      scale: p.scale,
      seed: p.seed,
      seedMode: p.seedMode,
      seedTiming: p.seedTiming,
      sampler: p.effectiveSampler,
      cfgRescale: p.effectiveCfgRescale,
      noiseSchedule: p.noiseSchedule,
    );
  }

  static _ResolutionSnapshot _readResolution(StudioViewModel vm) {
    final p = vm.params;
    return _ResolutionSnapshot(
      width: p.width,
      height: p.height,
      isOpusFree: p.isOpusFree,
      isComfyUi: vm.isComfyUiMode,
      defaultOpusFreeLock: vm.config.opusFreeMode,
      isRatioMpMode: vm.layout.resolutionRatioMpMode,
      opusFreeLocked: vm.layout.resolutionOpusFreeLocked,
      // 收藏与近期记录按写时复制更新，复用配置中的列表，避免每次通知都分配副本。
      favoriteResolutions: vm.workbench.favoriteResolutions,
      recentResolutions: vm.workbench.recentResolutions,
    );
  }

  void _attachListeners(StudioViewModel vm) {
    vm.workbench.addListener(_onWorkbenchChanged);
    vm.comfyUi.addListener(_onComfyUiChanged);
    vm.layout.addListener(_onLayoutChanged);
  }

  void _detachListeners(StudioViewModel vm) {
    vm.workbench.removeListener(_onWorkbenchChanged);
    vm.comfyUi.removeListener(_onComfyUiChanged);
    vm.layout.removeListener(_onLayoutChanged);
  }

  void _onWorkbenchChanged() {
    final vm = widget.viewModel;
    _syncSeedFromViewModel();
    _paramsNotifier.value = _readParams(vm);
    _resolutionNotifier.value = _readResolution(vm);
  }

  void _onComfyUiChanged() {
    final vm = widget.viewModel;
    _paramsNotifier.value = _readParams(vm);
    _resolutionNotifier.value = _readResolution(vm);
  }

  void _onLayoutChanged() {
    _resolutionNotifier.value = _readResolution(widget.viewModel);
  }

  @override
  void initState() {
    super.initState();
    final vm = widget.viewModel;
    final seed = vm.params.seed;
    _seedController = TextEditingController(text: seed < 0 ? '' : '$seed');
    _paramsNotifier = ValueNotifier<_ParametersSnapshot>(_readParams(vm));
    _resolutionNotifier = ValueNotifier<_ResolutionSnapshot>(
      _readResolution(vm),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_listening == enabled) return;
    _listening = enabled;
    if (enabled) {
      _attachListeners(widget.viewModel);
      _onWorkbenchChanged();
    } else {
      _detachListeners(widget.viewModel);
    }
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
    if (_listening && oldWidget.viewModel != widget.viewModel) {
      _detachListeners(oldWidget.viewModel);
      _attachListeners(widget.viewModel);
      _onWorkbenchChanged();
    }
  }

  @override
  void dispose() {
    if (_listening) _detachListeners(widget.viewModel);
    _seedController.dispose();
    _paramsNotifier.dispose();
    _resolutionNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final viewModel = widget.viewModel;
    Listenable gate(Listenable source) =>
        _listening ? source : _emptyListenable;

    final resolutionPicker = StudioTourAnchor(
      id: StudioTourAnchorId.resolutionPicker,
      child: ListenableBuilder(
        listenable: gate(_resolutionNotifier),
        builder: (context, _) {
          final params = viewModel.params;
          return ResolutionPadPicker(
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
          );
        },
      ),
    );

    return ListenableBuilder(
      listenable: gate(_paramsNotifier),
      child: resolutionPicker,
      builder: (context, cachedResolutionPicker) {
        final params = viewModel.params;
        final isComfyUi = viewModel.isComfyUiMode;

        return ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(1500),
          padding: const EdgeInsets.all(
            AppSpacing.lg,
          ).copyWith(top: AppSpacing.lg + widget.topContentInset),
          children: [
            PageHeader(title: l10n.tabParameters),
            const SizedBox(height: AppSpacing.lg),
            StudioTourAnchor(
              id: StudioTourAnchorId.engineSwitcher,
              child: AppSegmentedCardBar<String>(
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
                selectedValue: isComfyUi ? 'comfyui' : 'novelai',
                expand: true,
                onValueChanged: (v) =>
                    viewModel.comfyUi.setMode(v == 'comfyui'),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppPanelReveal(
              visible: isComfyUi,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: ListenableBuilder(
                listenable: gate(viewModel.comfyUi),
                builder: (context, _) =>
                    ParametersComfyConnectionCard(viewModel: viewModel),
              ),
            ),
            AppPanelReveal(
              visible: !isComfyUi,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: StudioTourAnchor(
                id: StudioTourAnchorId.modelSection,
                child: ParametersModelSection(viewModel: viewModel),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            ?cachedResolutionPicker,
            const SizedBox(height: 18),
            AppNumberSlider.integer(
              title: l10n.paramsSteps,
              value: params.effectiveSteps,
              min: 1,
              max: 50,
              enabled: !params.isMediumEffort,
              onChanged: viewModel.workbench.setSteps,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppNumberSlider(
              title: l10n.paramsPromptGuidance,
              value: params.scale,
              min: 1.0,
              max: 15.0,
              fractionDigits: 1,
              onChanged: viewModel.workbench.setScale,
            ),
            const SizedBox(height: 18),
            StudioTourAnchor(
              id: StudioTourAnchorId.seedSection,
              child: ParametersSeedAndSamplerRow(
                viewModel: viewModel,
                seedController: _seedController,
                showSampler: !isComfyUi,
              ),
            ),
            const SizedBox(height: AppSpacing.mdLg),
            AppPanelReveal(
              visible: isComfyUi,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.mdLg),
                child: ListenableBuilder(
                  listenable: gate(viewModel.comfyUi),
                  builder: (context, _) =>
                      ParametersComfySamplingSection(viewModel: viewModel),
                ),
              ),
            ),
            AppPanelReveal(
              visible: !isComfyUi,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              child: ParametersAdvancedSection(viewModel: viewModel),
            ),
          ],
        );
      },
    );
  }
}
