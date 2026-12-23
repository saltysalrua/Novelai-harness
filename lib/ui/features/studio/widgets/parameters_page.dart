import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/comfyui_models.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_async_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_collapsible_section.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/view_models/studio_view_model.dart';
import 'package:novelai_harness/ui/features/studio/widgets/resolution_pad_picker.dart';
import 'package:novelai_harness/ui/features/studio/widgets/studio_shared.dart';
import 'package:novelai_harness/ui/features/studio/widgets/watermark_pad_picker.dart';

String _seedModeShortLabel(AppLocalizations l10n, NaiSeedMode mode) =>
    switch (mode) {
      NaiSeedMode.random => l10n.paramsSeedModeRandomShort,
      NaiSeedMode.increase => l10n.paramsSeedModeIncreaseShort,
      NaiSeedMode.fixed => l10n.paramsSeedModeFixedShort,
    };

String _seedTimingLabel(AppLocalizations l10n, NaiSeedTiming timing) =>
    switch (timing) {
      NaiSeedTiming.before => l10n.paramsSeedTimingBefore,
      NaiSeedTiming.after => l10n.paramsSeedTimingAfter,
    };

/// 侧边栏页面一：参数设置 (模型 / 分辨率 / 采样属性 / 高级选项)
class ParametersPage extends StatefulWidget {
  final StudioViewModel viewModel;

  const ParametersPage({super.key, required this.viewModel});

  @override
  State<ParametersPage> createState() => _ParametersPageState();
}

class _ParametersPageState extends State<ParametersPage> {
  static final Listenable _emptyListenable = Listenable.merge(const []);

  late final TextEditingController _seedController;
  late Listenable _pageListenable;

  Listenable _buildPageListenable() =>
      Listenable.merge([widget.viewModel.workbench, widget.viewModel.comfyUi]);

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
          padding: const EdgeInsets.all(16),
          children: [
            PageHeader(title: l10n.paramsPageTitle),
            const SizedBox(height: 16),

            // 0. 生成后端切换 (NovelAI 官方接口 ↔ ComfyUI AI Bridge)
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
            const SizedBox(height: 16),

            // 1. 模型选择 (NovelAI 模式) / ComfyUI 连接状态卡 (ComfyUI 模式)
            if (viewModel.isComfyUiMode)
              _ComfyConnectionCard(viewModel: viewModel)
            else ...[
              SectionHeader(l10n.paramsSectionModel),
              const SizedBox(height: 8),
              AppDropdown<NaiModel>.simple(
                value: params.model,
                items: NaiModel.values,
                labelOf: (m) => m.label,
                iconOf: (m) => Icons.auto_awesome_outlined,
                trailingOf: (m, _) =>
                    m.isV5 ? AppBadge.pill(label: 'V5', fontSize: 10) : null,
                onChanged: viewModel.selectModel,
              ),
              if (params.supportsEffort) ...[
                const SizedBox(height: 12),
                SectionHeader(l10n.paramsEffort),
                const SizedBox(height: 8),
                AppSegmentedCardBar<NaiEffort>(
                  items: [
                    AppSegmentedItem(
                      value: NaiEffort.high,
                      label: l10n.paramsEffortHigh,
                    ),
                    AppSegmentedItem(
                      value: NaiEffort.medium,
                      label: l10n.paramsEffortMedium,
                    ),
                  ],
                  selectedValue: params.effectiveEffort,
                  expand: true,
                  enabled: !params.isEffortForcedByPreciseReference,
                  onValueChanged: params.isEffortForcedByPreciseReference
                      ? null
                      : viewModel.setEffort,
                ),
                AppPanelReveal(
                  visible: params.isEffortForcedByPreciseReference,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.base,
                  enableBlur: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.warning.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        border: Border.all(
                          color: context.colors.warning.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: context.colors.warning,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              l10n.paramsEffortForcedByReferenceHint,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.4,
                                color: context.colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                AppPanelReveal(
                  visible: params.isMediumEffort,
                  openDuration: AppMotionDurations.fast,
                  closeDuration: AppMotionDurations.quick,
                  slideOffset: AppMotionDistances.base,
                  enableBlur: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      l10n.paramsEffortMediumHint,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 16),

            // 2. 官方标准分辨率预设与 2D 可视化画板
            ResolutionPadPicker(
              width: params.width,
              height: params.height,
              isOpusFree: params.isOpusFree,
              onChanged: (dims) => viewModel.updateParams(
                params.copyWith(width: dims.width, height: dims.height),
              ),
            ),
            const SizedBox(height: 18),

            // 3. Steps
            AppNumberSlider.integer(
              title: l10n.paramsSteps,
              value: params.effectiveSteps,
              min: 1,
              max: 50,
              enabled: !params.isMediumEffort,
              onChanged: (v) =>
                  viewModel.updateParams(params.copyWith(steps: v)),
            ),
            const SizedBox(height: 16),

            // 4. Prompt Guidance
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

            // 5. Seed & Sampler 两栏 (ComfyUI 模式下采样器由下方 ComfyUI 采样区块接管)
            _SeedAndSamplerRow(
              viewModel: viewModel,
              seedController: _seedController,
              showSampler: !viewModel.isComfyUiMode,
            ),
            const SizedBox(height: 14),

            // 5.5 ComfyUI 采样区块：采样器与调度器 (选项实时来自服务器 /object_info)
            if (viewModel.isComfyUiMode) ...[
              _ComfySamplingSection(viewModel: viewModel),
              const SizedBox(height: 14),
            ],

            // 6. Advanced Settings 折叠面板 (NovelAI 专属高级选项)
            if (!viewModel.isComfyUiMode)
              _AdvancedSettingsSection(viewModel: viewModel),
          ],
        );
      },
    );
  }
}

/// Seed 输入框与 Sampler 下拉并排 (官方两栏排版，高度 40)
class _SeedAndSamplerRow extends StatefulWidget {
  final StudioViewModel viewModel;
  final TextEditingController seedController;
  final bool showSampler;

  const _SeedAndSamplerRow({
    required this.viewModel,
    required this.seedController,
    this.showSampler = true,
  });

  @override
  State<_SeedAndSamplerRow> createState() => _SeedAndSamplerRowState();
}

class _SeedAndSamplerRowState extends State<_SeedAndSamplerRow> {
  final GlobalKey _buttonKey = GlobalKey();
  late final FocusNode _seedFocusNode;
  bool _seedFocused = false;

  @override
  void initState() {
    super.initState();
    _seedFocusNode = FocusNode();
    _seedFocusNode.addListener(_handleSeedFocusChange);
  }

  void _handleSeedFocusChange() {
    if (!mounted) return;
    final hasFocus = _seedFocusNode.hasFocus;
    if (_seedFocused != hasFocus) {
      setState(() => _seedFocused = hasFocus);
    }
  }

  @override
  void dispose() {
    _seedFocusNode.removeListener(_handleSeedFocusChange);
    _seedFocusNode.dispose();
    super.dispose();
  }

  IconData _modeIcon(NaiSeedMode mode) {
    return switch (mode) {
      NaiSeedMode.random => Icons.eco_rounded,
      NaiSeedMode.increase => Icons.trending_up_rounded,
      NaiSeedMode.fixed => Icons.lock_outline_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = widget.viewModel.params;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(l10n.paramsSectionSeed),
              const SizedBox(height: 8),
              AppNumericInputFrame(
                height: 38,
                padding: const EdgeInsets.only(left: 10, right: 4),
                isFocused: _seedFocused,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: widget.seedController,
                        focusNode: _seedFocusNode,
                        keyboardType: TextInputType.number,
                        style: TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: l10n.paramsSeedHint,
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: colors.textMuted,
                            fontWeight: FontWeight.normal,
                          ),
                          contentPadding: EdgeInsets.zero,
                          isDense: true,
                          filled: false,
                          hoverColor: Colors.transparent,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                        ),
                        onChanged: (val) {
                          final trimmed = val.trim();
                          if (trimmed.isEmpty) {
                            if (params.seed != -1) {
                              widget.viewModel.updateParams(
                                params.copyWith(seed: -1),
                              );
                            }
                          } else {
                            final parsed = int.tryParse(trimmed);
                            if (parsed != null && parsed != params.seed) {
                              widget.viewModel.updateParams(
                                params.copyWith(seed: parsed),
                              );
                            }
                          }
                        },
                        onSubmitted: (val) {
                          final parsed = int.tryParse(val.trim());
                          widget.viewModel.updateParams(
                            params.copyWith(seed: parsed ?? -1),
                          );
                        },
                      ),
                    ),
                    // 种子模式与生成控制按钮 (弹出小选择框)
                    Tooltip(
                      message: l10n.paramsSeedTooltip(
                        _seedModeShortLabel(l10n, params.seedMode),
                        _seedTimingLabel(l10n, params.seedTiming),
                      ),
                      child: AppTactileSurface(
                        key: _buttonKey,
                        tier: AppTactileTier.micro,
                        onTap: () => _showSeedSettingsMenu(
                          context,
                          widget.viewModel,
                          _buttonKey,
                        ),
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        focusBorderRadius: BorderRadius.circular(AppRadius.sm),
                        backgroundColor: params.seedMode == NaiSeedMode.fixed
                            ? colors.mutedBackground
                            : colors.primaryTint,
                        hoverColor: params.seedMode == NaiSeedMode.fixed
                            ? Color.alphaBlend(
                                colors.borderSubtle,
                                colors.mutedBackground,
                              )
                            : colors.primaryTint.withValues(alpha: 0.85),
                        semanticButton: true,
                        child: AppIconSwap(
                          swapKey: params.seedMode,
                          enableBlur: false,
                          child: Icon(
                            _modeIcon(params.seedMode),
                            size: 16,
                            color: params.seedMode == NaiSeedMode.fixed
                                ? colors.textSecondary
                                : colors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (widget.showSampler)
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(l10n.paramsSectionSampler),
                const SizedBox(height: 8),
                AppDropdown<NaiSampler>.simple(
                  value: params.effectiveSampler,
                  items: NaiSampler.values,
                  labelOf: (s) => s.label,
                  iconOf: (s) => Icons.tune_rounded,
                  enabled: !params.isMediumEffort,
                  onChanged: (s) => widget.viewModel.updateParams(
                    params.copyWith(sampler: s),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 在 Seed 按钮下方弹出种子模式与生成控制小选择框
void _showSeedSettingsMenu(
  BuildContext context,
  StudioViewModel viewModel,
  GlobalKey buttonKey,
) {
  final anchorContext = buttonKey.currentContext ?? context;
  showAnchoredPopover<void>(
    context: anchorContext,
    preferAbove: false,
    gap: 4,
    minWidth: 248,
    maxWidth: 248,
    maxHeight: 380,
    builder: (_) => _SeedSettingsOverlay(viewModel: viewModel),
  );
}

class _SeedSettingsOverlay extends StatelessWidget {
  final StudioViewModel viewModel;

  const _SeedSettingsOverlay({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: ListenableBuilder(
        listenable: viewModel.workbench,
        builder: (context, _) {
          final params = viewModel.params;
          final l10n = context.l10n;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. 种子模式
              _overlayGroupLabel(context, l10n.paramsSeedModeGroup),
              AppSegmentedCardBar<NaiSeedMode>(
                items: [
                  AppSegmentedItem(
                    value: NaiSeedMode.random,
                    label: l10n.paramsSeedModeRandomShort,
                  ),
                  AppSegmentedItem(
                    value: NaiSeedMode.increase,
                    label: l10n.paramsSeedModeIncreaseShort,
                  ),
                  AppSegmentedItem(
                    value: NaiSeedMode.fixed,
                    label: l10n.paramsSeedModeFixedShort,
                  ),
                ],
                selectedValue: params.seedMode,
                expand: true,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 5,
                ),
                onValueChanged: viewModel.setSeedMode,
              ),

              _overlayDivider(context),

              // 2. 生成控制
              _overlayGroupLabel(context, l10n.paramsSeedTimingGroup),
              AppSegmentedCardBar<NaiSeedTiming>(
                items: [
                  AppSegmentedItem(
                    value: NaiSeedTiming.before,
                    label: l10n.paramsSeedTimingBefore,
                  ),
                  AppSegmentedItem(
                    value: NaiSeedTiming.after,
                    label: l10n.paramsSeedTimingAfter,
                  ),
                ],
                selectedValue: params.seedTiming,
                expand: true,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 5,
                ),
                onValueChanged: viewModel.setSeedTiming,
              ),

              _overlayDivider(context),

              // 3. 原功能与快捷操作
              _buildActionRow(
                context: context,
                icon: Icons.casino_outlined,
                title: l10n.paramsSeedRandomizeNow,
                onTap: () {
                  final newSeed = generateRandomSeed();
                  viewModel.updateParams(params.copyWith(seed: newSeed));
                },
              ),

              if (params.seed >= 0) ...[
                const SizedBox(height: 2),
                _buildActionRow(
                  context: context,
                  icon: Icons.restart_alt_rounded,
                  title: l10n.paramsSeedResetRandom,
                  onTap: () {
                    viewModel.updateParams(params.copyWith(seed: -1));
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _overlayGroupLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: context.colors.textMuted,
        ),
      ),
    );
  }

  Widget _overlayDivider(BuildContext context) {
    return Container(
      height: 1,
      color: context.colors.borderSubtle,
      margin: const EdgeInsets.symmetric(vertical: 6),
    );
  }

  Widget _buildActionRow({
    required BuildContext context,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      semanticButton: true,
      child: Row(
        children: [
          Icon(icon, size: 15, color: colors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Advanced Settings 折叠面板 (CFG Rescale + Noise Schedule + 元数据/水印)
class _AdvancedSettingsSection extends StatelessWidget {
  final StudioViewModel viewModel;

  const _AdvancedSettingsSection({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final params = viewModel.params;

    return AppCollapsibleSection(
      title: l10n.paramsSectionAdvanced,
      isCard: false,
      headerPadding: const EdgeInsets.symmetric(vertical: 10),
      contentPadding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppNumberSlider(
            title: l10n.paramsPromptGuidanceRescale,
            value: params.effectiveCfgRescale,
            min: 0.0,
            max: 1.0,
            fractionDigits: 2,
            enabled: !params.isMediumEffort,
            onChanged: (v) =>
                viewModel.updateParams(params.copyWith(cfgRescale: v)),
          ),
          const SizedBox(height: 12),
          SectionHeader(l10n.paramsSectionNoiseSchedule),
          const SizedBox(height: 8),
          AppDropdown<NoiseSchedule>.simple(
            value: params.noiseSchedule,
            items: NoiseSchedule.values,
            labelOf: (n) => n.label,
            iconOf: (n) => Icons.waves_rounded,
            onChanged: (n) =>
                viewModel.updateParams(params.copyWith(noiseSchedule: n)),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colors.borderSubtle),
          const SizedBox(height: 12),

          ListenableBuilder(
            listenable: TickerMode.valuesOf(context).enabled
                ? viewModel.canvas
                : _ParametersPageState._emptyListenable,
            builder: (context, _) {
              final showKeepOriginal =
                  viewModel.canvas.stripMetadata ||
                  viewModel.canvas.enableWatermark;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. 删除元数据开关
                  AppSettingTile.switchTile(
                    title: l10n.paramsStripMetadata,
                    value: viewModel.canvas.stripMetadata,
                    onChanged: (val) => viewModel.canvas.setStripMetadata(val),
                  ),
                  const SizedBox(height: 10),

                  // 2. 添加水印开关
                  AppSettingTile.switchTile(
                    title: l10n.paramsAddWatermark,
                    value: viewModel.canvas.enableWatermark,
                    onChanged: (val) =>
                        viewModel.canvas.setEnableWatermark(val),
                  ),

                  // 水印 2D 调节面板 (开启时展开)
                  AppPanelReveal(
                    visible: viewModel.canvas.enableWatermark,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.base,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: ValueListenableBuilder<WatermarkConfig>(
                        valueListenable: viewModel.canvas.watermarkNotifier,
                        builder: (context, wmConfig, _) => WatermarkPadPicker(
                          config: wmConfig,
                          onChanged: (newCfg) =>
                              viewModel.canvas.updateWatermarkConfig(newCfg),
                          viewModel: viewModel,
                        ),
                      ),
                    ),
                  ),

                  // 3. 保持原图像开关 (当开启删除元数据或添加水印之一时展示)
                  AppPanelReveal(
                    visible: showKeepOriginal,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.base,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AppSettingTile.switchTile(
                        title: l10n.paramsKeepOriginalImage,
                        value: viewModel.canvas.keepOriginalImage,
                        onChanged: (val) =>
                            viewModel.canvas.setKeepOriginalImage(val),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// ComfyUI 模式连接状态卡：Bridge 连接状态 / 服务地址 / 节点注册概览 / 刷新
///
/// ComfyUI 模式下取代模型选择区：模型与采样器由 ComfyUI 工作流决定，
/// 工作台只负责经 AI Bridge 推送提示词与参数。
class _ComfyConnectionCard extends StatelessWidget {
  final StudioViewModel viewModel;

  const _ComfyConnectionCard({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final status = viewModel.comfyUi.connectionStatus;
    final state = viewModel.comfyUi.bridgeState;

    final statusColor = switch (status) {
      ComfyUiConnectionStatus.connected => colors.success,
      ComfyUiConnectionStatus.connecting => colors.warning,
      ComfyUiConnectionStatus.disconnected => colors.error,
    };
    final statusText = switch (status) {
      ComfyUiConnectionStatus.connected => l10n.comfyStatusConnected,
      ComfyUiConnectionStatus.connecting => l10n.comfyStatusConnecting,
      ComfyUiConnectionStatus.disconnected => l10n.comfyStatusDisconnected,
    };

    return AppCardResize(
      alignment: Alignment.topLeft,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderDefault),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AnimatedContainer(
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.quick,
                  ),
                  curve: AppMotionCurves.smoothOut,
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppTextSwap(
                    text: statusText,
                    enableBlur: false,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                AppAsyncIconButton(
                  isLoading: status == ComfyUiConnectionStatus.connecting,
                  icon: Icons.refresh_rounded,
                  size: 26,
                  iconSize: 16,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: l10n.dockRefreshTooltip,
                  onPressed: viewModel.comfyUi.refreshStatus,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              viewModel.config.comfyUiBaseUrl,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            if (status == ComfyUiConnectionStatus.connected && state != null)
              Text(
                state.canDrive
                    ? l10n.comfyBridgeNodeSummary(
                        state.promptNodeIds.length,
                        state.resolutionNodeIds.length,
                        state.paramsNodeIds.length,
                      )
                    : l10n.comfyBridgeNoPanelHint,
                style: TextStyle(
                  fontSize: 12,
                  color: state.canDrive ? colors.textSecondary : colors.warning,
                ),
              )
            else if (viewModel.comfyUi.lastError != null)
              Text(
                viewModel.comfyUi.lastError!,
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
          ],
        ),
      ),
    );
  }
}

/// ComfyUI 模式采样区块：采样器与调度器两栏下拉。
///
/// 可选项实时来自服务器 `/object_info` (连接成功后自动拉取)；
/// 首项「跟随工作流」表示不下发该字段，保留画布节点自身的设置。
class _ComfySamplingSection extends StatelessWidget {
  final StudioViewModel viewModel;

  const _ComfySamplingSection({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final catalog = viewModel.comfyUi.optionCatalog;

    if (catalog == null || catalog.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.borderDefault),
        ),
        child: Row(
          children: [
            Icon(Icons.tune_rounded, size: 14, color: colors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.comfyOptionsPendingHint,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(l10n.comfySamplerLabel),
              const SizedBox(height: 8),
              AppDropdown<String>.simple(
                value: viewModel.comfyUi.sampler,
                items: ['', ...catalog.samplers],
                labelOf: (v) => v.isEmpty ? l10n.comfyFollowWorkflow : v,
                iconOf: (_) => Icons.auto_awesome_outlined,
                onChanged: viewModel.comfyUi.setSampler,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(l10n.comfySchedulerLabel),
              const SizedBox(height: 8),
              AppDropdown<String>.simple(
                value: viewModel.comfyUi.scheduler,
                items: ['', ...catalog.schedulers],
                labelOf: (v) => v.isEmpty ? l10n.comfyFollowWorkflow : v,
                iconOf: (_) => Icons.graphic_eq_rounded,
                onChanged: viewModel.comfyUi.setScheduler,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
