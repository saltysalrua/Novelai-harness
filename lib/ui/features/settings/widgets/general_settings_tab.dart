import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/core/diagnostics/diagnostic_logger.dart';
import 'package:novelai_harness/data/models/app_config.dart';
import 'package:novelai_harness/data/models/image_save_path_models.dart';
import 'package:novelai_harness/data/models/media_store_models.dart';
import 'package:novelai_harness/data/models/nai_generation_params.dart';
import 'package:novelai_harness/data/models/prompt_library_vector_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';
import 'package:novelai_harness/data/models/tag_dictionary_models.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/md3_accent.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_color_picker_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_section_header.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_setting_tile.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/smooth_scroll_controller.dart';
import 'package:novelai_harness/ui/features/settings/view_models/settings_controller.dart';
import 'package:novelai_harness/ui/features/settings/widgets/image_save_template_settings.dart';
import 'package:novelai_harness/ui/features/settings/widgets/mobile_dock_settings_section.dart';
import 'package:novelai_harness/ui/features/settings/widgets/semantic_search_settings_section.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

part 'general/general_settings_sections.dart';

/// General 页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)
class GeneralSettingsDraft implements NotifiableSettingsDraft {
  GeneralSettingsDraft(AppConfig config, {this.onChanged})
    : naiKeyController = TextEditingController(text: config.novelAiKey),
      anySearchKeyController = TextEditingController(
        text: config.anySearchApiKey,
      ),
      saveDirController = TextEditingController(text: config.saveDirectory),
      saveTemplateController = TextEditingController(
        text: config.imageSaveTemplate,
      ),
      _savePreviewContext = ImageSaveContext(
        params: NaiGenerationParams(
          prompt: 'sample',
          model: config.defaultModel,
          width: config.customWidth,
          height: config.customHeight,
          steps: config.defaultSteps,
          scale: config.defaultScale,
          sampler: config.defaultSampler,
          noiseSchedule: config.defaultNoiseSchedule,
        ),
        createdAt: DateTime.now(),
        seed: 123456,
      ),
      comfyBaseUrlController = TextEditingController(
        text: config.comfyUiBaseUrl,
      ),
      comfyPromptNodeController = TextEditingController(
        text: config.comfyUiPromptNodeId,
      ),
      comfyResolutionNodeController = TextEditingController(
        text: config.comfyUiResolutionNodeId,
      ),
      comfyParamsNodeController = TextEditingController(
        text: config.comfyUiParamsNodeId,
      ),
      opusFreeMode = config.opusFreeMode,
      themeMode = config.themeMode,
      accentMode = config.accentMode,
      accentVariant = config.accentVariant,
      accentSeedColor = config.accentSeedColor,
      backgroundMode = config.backgroundMode,
      customLightBackgroundColor = config.customLightBackgroundColor,
      customDarkBackgroundColor = config.customDarkBackgroundColor,
      localePreference = config.localePreference,
      uiZoom = config.uiZoom,
      mobileDockConfig = config.mobileDockConfig,
      maxFrameRate = config.maxFrameRate,
      enableStreamPreview = config.enableStreamPreview,
      enableTagAutocomplete = config.enableTagAutocomplete,
      showTagTranslations = config.showTagTranslations,
      showTagCategoryColors = config.showTagCategoryColors,
      enableTagDictionaryAutoUpdate = config.enableTagDictionaryAutoUpdate,
      enableImagePersistence = config.enableImagePersistence,
      maxPersistentImages = config.maxPersistentImages,
      autoSaveImages = config.autoSaveImages,
      androidGalleryExport = config.androidGalleryExport,
      androidExportTreeUri = config.androidExportTreeUri,
      androidExportFolderName = '',
      comfyUiEnabled = config.comfyUiEnabled,
      rtxUpscaleScale = config.rtxUpscaleScale,
      semanticSearch = SemanticSearchDraft(
        config.semanticSearch,
        onChanged: onChanged,
      ) {
    for (final controller in _textControllers) {
      controller.addListener(notifyChanged);
    }
  }

  final VoidCallback? onChanged;

  @override
  void notifyChanged() => onChanged?.call();

  List<TextEditingController> get _textControllers => [
    naiKeyController,
    anySearchKeyController,
    saveDirController,
    saveTemplateController,
    comfyBaseUrlController,
    comfyPromptNodeController,
    comfyResolutionNodeController,
    comfyParamsNodeController,
  ];

  final TextEditingController naiKeyController;

  /// AnySearch 网络搜索 API Key (可选，空 = 匿名访问)
  final TextEditingController anySearchKeyController;
  final TextEditingController saveDirController;
  final TextEditingController saveTemplateController;
  final ImageSaveContext _savePreviewContext;

  ImageSaveTemplateError? get saveTemplateError =>
      ImageSavePathService.validate(saveTemplateController.text);

  String get saveTemplatePreview => ImageSavePathService.resolve(
    saveTemplateController.text,
    _savePreviewContext,
  );

  void insertSaveMacro(String macro) {
    if (macro.isEmpty) return;
    final value = saveTemplateController.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    saveTemplateController.value = TextEditingValue(
      text: value.text.replaceRange(start, end, '{$macro}'),
      selection: TextSelection.collapsed(offset: start + macro.length + 2),
    );
  }

  bool opusFreeMode;

  /// ComfyUI 模式：服务地址与目标节点 ID (保存时由 SettingsDialog 聚合)
  final TextEditingController comfyBaseUrlController;
  final TextEditingController comfyPromptNodeController;
  final TextEditingController comfyResolutionNodeController;
  final TextEditingController comfyParamsNodeController;
  bool comfyUiEnabled;
  int rtxUpscaleScale;
  final SemanticSearchDraft semanticSearch;

  /// 主题模式偏好 (跟随系统/亮色/深色)，保存时由 SettingsDialog 聚合进 AppConfig
  AppThemeModePreference themeMode;

  /// 主题强调色来源 (默认蓝/跟随图片/手动种子)，保存时聚合进 AppConfig
  AppAccentMode accentMode;

  /// MD3 取色方案 (强调色非默认时生效)，保存时聚合进 AppConfig
  AppAccentVariant accentVariant;

  /// 手动模式种子色 (#RRGGBB 文本，null = 未指定)，保存时聚合进 AppConfig
  String? accentSeedColor;

  /// 背景色来源 (默认 Notion / 跟随强调色 / 自定义)，保存时聚合进 AppConfig
  AppBackgroundMode backgroundMode;

  /// 自定义亮色模式背景色 (#RRGGBB，null = 默认暖纸)
  String? customLightBackgroundColor;

  /// 自定义深色模式背景色 (#RRGGBB，null = 默认暗灰)
  String? customDarkBackgroundColor;

  /// 语言偏好 (跟随系统/中文/English)，保存时由 SettingsDialog 聚合进 AppConfig
  AppLocalePreference localePreference;

  /// 全局 UI 缩放 (浏览器式整体缩放)，保存时聚合进 AppConfig
  double uiZoom;

  /// 移动端底部悬浮栏自定义配置（创作入口行为、图标位置与显隐）
  MobileDockConfig mobileDockConfig;

  /// 最大渲染帧率上限 (`0` = 不限制)，保存时聚合进 AppConfig
  int maxFrameRate;
  bool enableStreamPreview;
  bool enableTagAutocomplete;
  bool showTagTranslations;
  bool showTagCategoryColors;
  bool enableTagDictionaryAutoUpdate;
  bool enableImagePersistence;
  int maxPersistentImages;
  bool autoSaveImages;

  /// 安卓专用：自动保存的成品同步写入公共图片库 (MediaStore Pictures/NovelAI)
  bool androidGalleryExport;

  /// 安卓自选导出目录 SAF 树 URI (空 = 未选择，默认 Pictures/NovelAI)
  String androidExportTreeUri;

  /// 自选目录显示名 (选择器返回后填充，不入库、不持久化)
  String androidExportFolderName;

  void dispose() {
    semanticSearch.dispose();
    for (final controller in _textControllers) {
      controller.removeListener(notifyChanged);
      controller.dispose();
    }
  }
}

/// General 页：按逻辑域拆分为独立状态子区块，既梳理选项因果顺序又隔离局部重建：
/// 1. 外观 (主题 -> 强调色及其子项 -> 背景色及其子项 -> 语言/缩放/帧率)
/// 2. NovelAI 服务与保护 (凭证 / 流式预览 / Opus 免点保护)
/// 3. 图片存储与导出 (目录 / 命名模板 / 自动保存 / 持久化上限 / Windows RTX 倍率)
/// 4. Danbooru 标签补全 (补全开关及其在线语义子项 / 显示偏好 / 词库更新)
/// 5. 语义检索与重排 (Embedding / Rerank)
/// 6. 外部服务与同步 (ComfyUI 模式 / 词库云同步 / 网络搜索)
class GeneralSettingsTab extends StatefulWidget {
  final GeneralSettingsDraft draft;
  final SettingsController? controller;
  final Future<PromptLibraryVectorStats> Function(SemanticSearchConfig config)?
  loadLibraryVectorStats;
  final Future<PromptLibraryVectorSyncResult> Function(
    SemanticSearchConfig config,
    void Function(int completed, int total) onProgress,
  )?
  syncLibraryVectors;

  const GeneralSettingsTab({
    super.key,
    required this.draft,
    this.controller,
    this.loadLibraryVectorStats,
    this.syncLibraryVectors,
  });

  @override
  State<GeneralSettingsTab> createState() => _GeneralSettingsTabState();
}

class _GeneralSettingsTabState extends State<GeneralSettingsTab> {
  late final SettingsController _controller;
  late final bool _ownsController;
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SettingsController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth > 984
            ? (constraints.maxWidth - 920) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        return SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 76),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _AppearanceSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              MobileDockSettingsSection(
                config: draft.mobileDockConfig,
                onChanged: (next) {
                  setState(() => draft.mobileDockConfig = next);
                  draft.notifyChanged();
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              _NovelAiSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              _ImageStorageSection(draft: draft, controller: _controller),
              const SizedBox(height: AppSpacing.lg),
              _TagAutocompleteSection(draft: draft, controller: _controller),
              const SizedBox(height: AppSpacing.lg),
              SemanticSearchSettingsSection(
                draft: draft.semanticSearch,
                controller: _controller,
                loadVectorStats: widget.loadLibraryVectorStats,
                syncLibraryVectors: widget.syncLibraryVectors,
              ),
              const SizedBox(height: AppSpacing.lg),
              _ComfyUiSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              _WebSearchSection(draft: draft),
            ],
          ),
        );
      },
    );
  }
}

/// 1. 外观与显示区块：先主题 -> 再强调色(含种子色/方案) -> 再背景色(含跟随强调色/自定义)，
/// 最后排列语言、界面缩放与帧率上限。
class _AppearanceSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _AppearanceSection({required this.draft});

  @override
  State<_AppearanceSection> createState() => _AppearanceSectionState();
}

class _AppearanceSectionState extends State<_AppearanceSection>
    with SettingsDraftMutateMixin<_AppearanceSection> {
  GeneralSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionAppearance),
        AppSettingTile(
          title: l10n.settingsThemeMode,
          control: SettingsSegmentedControl<AppThemeModePreference>(
            selectedValue: _draft.themeMode,
            items: [
              AppSegmentedItem(
                value: AppThemeModePreference.system,
                label: l10n.themeModeSystem,
              ),
              AppSegmentedItem(
                value: AppThemeModePreference.light,
                label: l10n.themeModeLight,
              ),
              AppSegmentedItem(
                value: AppThemeModePreference.dark,
                label: l10n.themeModeDark,
              ),
            ],
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.themeMode = mode),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsAccentSource,
          control: SettingsSegmentedControl<AppAccentMode>(
            selectedValue: _draft.accentMode,
            items: [
              AppSegmentedItem(
                value: AppAccentMode.defaultBlue,
                label: l10n.accentModeDefault,
              ),
              AppSegmentedItem(
                value: AppAccentMode.adaptive,
                label: l10n.accentModeAdaptive,
              ),
              AppSegmentedItem(
                value: AppAccentMode.manual,
                label: l10n.accentModeManual,
              ),
            ],
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.accentMode = mode),
          ),
        ),
        AppPanelReveal(
          visible: _draft.accentMode != AppAccentMode.defaultBlue,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: Column(
              children: [
                AppPanelReveal(
                  visible: _draft.accentMode == AppAccentMode.manual,
                  enableBlur: false,
                  child: AppSettingTile(
                    title: l10n.settingsAccentSeed,
                    control: _AccentSeedSwatch(
                      color:
                          _seedColorOf(_draft.accentSeedColor) ??
                          AppTheme.notionBlue,
                      onTap: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          initialColor:
                              _seedColorOf(_draft.accentSeedColor) ??
                              AppTheme.notionBlue,
                        );
                        if (picked == null) return;
                        mutateDraft(() {
                          _draft.accentSeedColor = seedColorText(
                            picked.toARGB32(),
                          );
                          _draft.accentMode = AppAccentMode.manual;
                        });
                      },
                    ),
                  ),
                ),
                AppSettingTile(
                  title: l10n.settingsAccentVariant,
                  control: AppDropdown.simple(
                    value: _draft.accentVariant,
                    items: AppAccentVariant.values,
                    labelOf: (variant) => switch (variant) {
                      AppAccentVariant.tonalSpot => l10n.accentVariantTonalSpot,
                      AppAccentVariant.vibrant => l10n.accentVariantVibrant,
                      AppAccentVariant.expressive =>
                        l10n.accentVariantExpressive,
                      AppAccentVariant.content => l10n.accentVariantContent,
                      AppAccentVariant.neutral => l10n.accentVariantNeutral,
                      AppAccentVariant.monochrome =>
                        l10n.accentVariantMonochrome,
                      AppAccentVariant.rainbow => l10n.accentVariantRainbow,
                      AppAccentVariant.fruitSalad =>
                        l10n.accentVariantFruitSalad,
                    },
                    width: SettingsMetrics.dropdownWidth,
                    height: SettingsMetrics.controlHeight,
                    onChanged: (variant) =>
                        mutateDraft(() => _draft.accentVariant = variant),
                  ),
                ),
              ],
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsBackgroundMode,
          control: SettingsSegmentedControl<AppBackgroundMode>(
            selectedValue: _draft.backgroundMode,
            items: [
              AppSegmentedItem(
                value: AppBackgroundMode.defaultNotion,
                label: l10n.backgroundModeDefault,
              ),
              AppSegmentedItem(
                value: AppBackgroundMode.followAccent,
                label: l10n.backgroundModeFollowAccent,
              ),
              AppSegmentedItem(
                value: AppBackgroundMode.custom,
                label: l10n.backgroundModeCustom,
              ),
            ],
            onValueChanged: (mode) =>
                mutateDraft(() => _draft.backgroundMode = mode),
          ),
        ),
        AppPanelReveal(
          visible: _draft.backgroundMode == AppBackgroundMode.custom,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: Column(
              children: [
                if (_draft.themeMode != AppThemeModePreference.dark)
                  AppSettingTile(
                    title: _draft.themeMode == AppThemeModePreference.system
                        ? l10n.settingsBackgroundLightColor
                        : l10n.settingsBackgroundColor,
                    control: _BackgroundColorRow(
                      currentColor:
                          _seedColorOf(_draft.customLightBackgroundColor) ??
                          kLightBackgroundPresets.first,
                      defaultColor: kLightBackgroundPresets.first,
                      presets: kLightBackgroundPresets,
                      hasCustomValue: _draft.customLightBackgroundColor != null,
                      tooltip: l10n.settingsBackgroundLightColor,
                      resetTooltip: l10n.settingsBackgroundReset,
                      onSelectPreset: (color) => mutateDraft(() {
                        _draft.customLightBackgroundColor =
                            color.toARGB32() ==
                                kLightBackgroundPresets.first.toARGB32()
                            ? null
                            : seedColorText(color.toARGB32());
                      }),
                      onPickCustom: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          title: l10n.settingsBackgroundLightColor,
                          initialColor:
                              _seedColorOf(_draft.customLightBackgroundColor) ??
                              kLightBackgroundPresets.first,
                          presets: kLightBackgroundPresets,
                        );
                        if (picked == null) return;
                        mutateDraft(() {
                          _draft.customLightBackgroundColor = seedColorText(
                            picked.toARGB32(),
                          );
                        });
                      },
                      onReset: () => mutateDraft(
                        () => _draft.customLightBackgroundColor = null,
                      ),
                    ),
                  ),
                if (_draft.themeMode != AppThemeModePreference.light)
                  AppSettingTile(
                    title: _draft.themeMode == AppThemeModePreference.system
                        ? l10n.settingsBackgroundDarkColor
                        : l10n.settingsBackgroundColor,
                    control: _BackgroundColorRow(
                      currentColor:
                          _seedColorOf(_draft.customDarkBackgroundColor) ??
                          kDarkBackgroundPresets.first,
                      defaultColor: kDarkBackgroundPresets.first,
                      presets: kDarkBackgroundPresets,
                      hasCustomValue: _draft.customDarkBackgroundColor != null,
                      tooltip: l10n.settingsBackgroundDarkColor,
                      resetTooltip: l10n.settingsBackgroundReset,
                      onSelectPreset: (color) => mutateDraft(() {
                        _draft.customDarkBackgroundColor =
                            color.toARGB32() ==
                                kDarkBackgroundPresets.first.toARGB32()
                            ? null
                            : seedColorText(color.toARGB32());
                      }),
                      onPickCustom: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          title: l10n.settingsBackgroundDarkColor,
                          initialColor:
                              _seedColorOf(_draft.customDarkBackgroundColor) ??
                              kDarkBackgroundPresets.first,
                          presets: kDarkBackgroundPresets,
                        );
                        if (picked == null) return;
                        mutateDraft(() {
                          _draft.customDarkBackgroundColor = seedColorText(
                            picked.toARGB32(),
                          );
                        });
                      },
                      onReset: () => mutateDraft(
                        () => _draft.customDarkBackgroundColor = null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLanguage,
          control: AppDropdown.simple(
            value: _draft.localePreference,
            items: AppLocalePreference.values,
            labelOf: (locale) => switch (locale) {
              AppLocalePreference.system => l10n.localeSystem,
              AppLocalePreference.zh => l10n.localeChinese,
              AppLocalePreference.en => l10n.localeEnglish,
            },
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (locale) =>
                mutateDraft(() => _draft.localePreference = locale),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsUiZoom,
          control: AppDropdown<double>.simple(
            value: _draft.uiZoom,
            items: const [0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75],
            labelOf: (zoom) => '${(zoom * 100).round()}%',
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (zoom) => mutateDraft(() => _draft.uiZoom = zoom),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsFrameRateLimit,
          control: AppDropdown<int>.simple(
            value: kSupportedMaxFrameRates.contains(_draft.maxFrameRate)
                ? _draft.maxFrameRate
                : 0,
            items: kSupportedMaxFrameRates,
            labelOf: (fps) => fps <= 0
                ? l10n.frameRateUnlimited
                : l10n.frameRateFpsOption(fps),
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (fps) => mutateDraft(() => _draft.maxFrameRate = fps),
          ),
        ),
      ],
    );
  }
}

/// 2. NovelAI 服务与保护区块：凭证、流式预览与 Opus 免点数保护就近聚合
class _NovelAiSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _NovelAiSection({required this.draft});

  @override
  State<_NovelAiSection> createState() => _NovelAiSectionState();
}

class _NovelAiSectionState extends State<_NovelAiSection>
    with SettingsDraftMutateMixin<_NovelAiSection> {
  GeneralSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionNovelaiService),
        AppSettingTile(
          title: l10n.settingsApiKeyTitle,
          control: SettingsKeyField(
            controller: _draft.naiKeyController,
            hintText: 'pst-...',
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsStreamPreviewTitle,
          value: _draft.enableStreamPreview,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableStreamPreview = val),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionHeader(title: l10n.settingsSectionProtection),
        AppSettingTile.switchTile(
          title: l10n.settingsOpusTitle,
          value: _draft.opusFreeMode,
          onChanged: (val) => mutateDraft(() => _draft.opusFreeMode = val),
        ),
      ],
    );
  }
}
