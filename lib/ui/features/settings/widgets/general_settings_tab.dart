import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/nai_generation_params.dart';
import '../../../../data/models/prompt_library_sync_models.dart';
import '../../../../data/services/config_service.dart';
import '../../../../data/services/image_save_path_service.dart';
import '../../../../data/services/media_store_service.dart';
import '../../../../data/services/prompt_library_sync_service.dart';
import '../../../../data/services/prompt_library_vector_service.dart';
import '../../../../data/services/tag_dictionary_service.dart';
import '../../../../data/services/tag_dictionary_update_service.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/md3_accent.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_color_picker_dialog.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_section_header.dart';
import '../../../core/widgets/app_segmented_controls.dart';
import '../../../core/widgets/app_setting_tile.dart';
import '../../../core/widgets/app_transitions.dart';
import '../../../core/widgets/smooth_scroll_controller.dart';
import 'image_save_template_settings.dart';
import 'semantic_search_settings_section.dart';
import 'settings_shared.dart';

/// General 页草稿状态 (父级 SettingsDialog 持有，保存时统一聚合)
class GeneralSettingsDraft {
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
      promptSyncEndpointController = TextEditingController(
        text: config.promptSyncEndpoint,
      ),
      promptSyncTokenController = TextEditingController(
        text: config.promptSyncToken,
      ),
      promptSyncNamespaceController = TextEditingController(
        text: config.promptSyncNamespace,
      ),
      promptSyncAutoEnabled = config.promptSyncAutoEnabled,
      promptSyncAutoIntervalMinutes = PromptLibrarySyncConfig(
        autoSyncIntervalMinutes: config.promptSyncAutoIntervalMinutes,
      ).normalizedAutoSyncIntervalMinutes,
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
    promptSyncEndpointController,
    promptSyncTokenController,
    promptSyncNamespaceController,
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
  final TextEditingController promptSyncEndpointController;
  final TextEditingController promptSyncTokenController;
  final TextEditingController promptSyncNamespaceController;
  bool promptSyncAutoEnabled;
  int promptSyncAutoIntervalMinutes;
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
    this.loadLibraryVectorStats,
    this.syncLibraryVectors,
  });

  @override
  State<GeneralSettingsTab> createState() => _GeneralSettingsTabState();
}

class _GeneralSettingsTabState extends State<GeneralSettingsTab> {
  late final SmoothWheelScrollController _scrollController =
      SmoothWheelScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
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
              _NovelAiSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              _ImageStorageSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              _TagAutocompleteSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              SemanticSearchSettingsSection(
                draft: draft.semanticSearch,
                loadVectorStats: widget.loadLibraryVectorStats,
                syncLibraryVectors: widget.syncLibraryVectors,
              ),
              const SizedBox(height: AppSpacing.lg),
              _ComfyUiSection(draft: draft),
              const SizedBox(height: AppSpacing.lg),
              _LibrarySyncSection(draft: draft),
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

class _AppearanceSectionState extends State<_AppearanceSection> {
  GeneralSettingsDraft get _draft => widget.draft;

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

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
            onValueChanged: (mode) => _mutate(() => _draft.themeMode = mode),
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
            onValueChanged: (mode) => _mutate(() => _draft.accentMode = mode),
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
                          const Color(0xFF0075DE),
                      onTap: () async {
                        final picked = await AppColorPickerDialog.show(
                          context,
                          initialColor:
                              _seedColorOf(_draft.accentSeedColor) ??
                              const Color(0xFF0075DE),
                        );
                        if (picked == null) return;
                        _mutate(() {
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
                        _mutate(() => _draft.accentVariant = variant),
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
                _mutate(() => _draft.backgroundMode = mode),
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
                      onSelectPreset: (color) => _mutate(() {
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
                        _mutate(() {
                          _draft.customLightBackgroundColor = seedColorText(
                            picked.toARGB32(),
                          );
                        });
                      },
                      onReset: () => _mutate(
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
                      onSelectPreset: (color) => _mutate(() {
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
                        _mutate(() {
                          _draft.customDarkBackgroundColor = seedColorText(
                            picked.toARGB32(),
                          );
                        });
                      },
                      onReset: () => _mutate(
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
                _mutate(() => _draft.localePreference = locale),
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
            onChanged: (zoom) => _mutate(() => _draft.uiZoom = zoom),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsFrameRateLimit,
          control: AppDropdown<int>.simple(
            value:
                ConfigService.supportedMaxFrameRates.contains(
                  _draft.maxFrameRate,
                )
                ? _draft.maxFrameRate
                : 0,
            items: ConfigService.supportedMaxFrameRates,
            labelOf: (fps) => fps <= 0
                ? l10n.frameRateUnlimited
                : l10n.frameRateFpsOption(fps),
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (fps) => _mutate(() => _draft.maxFrameRate = fps),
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

class _NovelAiSectionState extends State<_NovelAiSection> {
  GeneralSettingsDraft get _draft => widget.draft;

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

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
          onChanged: (val) => _mutate(() => _draft.enableStreamPreview = val),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionHeader(title: l10n.settingsSectionProtection),
        AppSettingTile.switchTile(
          title: l10n.settingsOpusTitle,
          value: _draft.opusFreeMode,
          onChanged: (val) => _mutate(() => _draft.opusFreeMode = val),
        ),
      ],
    );
  }
}

/// 3. 图片存储、导出与本地放大区块 (独立于具体生图后端)
class _ImageStorageSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _ImageStorageSection({required this.draft});

  @override
  State<_ImageStorageSection> createState() => _ImageStorageSectionState();
}

class _ImageStorageSectionState extends State<_ImageStorageSection> {
  GeneralSettingsDraft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    _refreshExportFolderName();
  }

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

  Future<void> _refreshExportFolderName() async {
    final mediaStore = MediaStoreService.instance;
    if (!mediaStore.isSupported || _draft.androidExportTreeUri.isEmpty) {
      return;
    }
    try {
      final info = await mediaStore.verifyExportDirectory(
        _draft.androidExportTreeUri,
      );
      if (!mounted) return;
      setState(() {
        _draft.androidExportFolderName = info?.name ?? '';
        if (info == null) _draft.androidExportTreeUri = '';
      });
    } catch (_) {}
  }

  Future<void> _pickDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath();
    if (selected != null && selected.isNotEmpty && mounted) {
      setState(() => _draft.saveDirController.text = selected);
    }
  }

  Future<void> _pickExportFolder() async {
    final mediaStore = MediaStoreService.instance;
    if (!mediaStore.isSupported) return;
    try {
      final info = await mediaStore.pickExportDirectory();
      if (!mounted || info == null) return;
      _mutate(() {
        _draft.androidExportTreeUri = info.uri;
        _draft.androidExportFolderName = info.name;
      });
    } on MediaStoreException {
      if (mounted) {
        setState(() => _draft.androidExportFolderName = '');
      }
    }
  }

  Future<void> _clearExportFolder() async {
    _mutate(() {
      _draft.androidExportTreeUri = '';
      _draft.androidExportFolderName = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionImageStorage),
        AppSettingTile(
          title: l10n.settingsSaveDirTitle,
          subtitle: isAndroid ? l10n.settingsAndroidSaveDirSubtitle : null,
          control: SettingsInputActionRow(
            controller: _draft.saveDirController,
            hintText: l10n.settingsSaveDirHint,
            readOnly: isAndroid,
            fillColor: isAndroid ? null : colors.cardBackground,
            showAction: !isAndroid,
            actionIcon: Icons.folder_open_rounded,
            actionLabel: l10n.settingsChooseButton,
            onActionPressed: _pickDirectory,
          ),
        ),
        if (isAndroid)
          AppSettingTile(
            title: l10n.settingsExportFolderTitle,
            subtitle: _draft.androidExportTreeUri.isEmpty
                ? l10n.settingsExportFolderNone
                : l10n.settingsExportFolderSelected(
                    _draft.androidExportFolderName,
                  ),
            control: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppActionButton(
                  icon: Icons.folder_open_rounded,
                  label: l10n.settingsChooseButton,
                  height: SettingsMetrics.controlHeight,
                  onPressed: _pickExportFolder,
                ),
                if (_draft.androidExportTreeUri.isNotEmpty) ...[
                  const SizedBox(width: AppSpacing.sm),
                  AppActionButton(
                    icon: Icons.close_rounded,
                    label: l10n.settingsExportFolderClear,
                    height: SettingsMetrics.controlHeight,
                    onPressed: _clearExportFolder,
                  ),
                ],
              ],
            ),
          ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _draft.saveTemplateController,
          builder: (context, value, child) => ImageSaveTemplateSettings(
            controller: _draft.saveTemplateController,
            preview: _draft.saveTemplatePreview,
            error: _draft.saveTemplateError,
            onInsertMacro: _draft.insertSaveMacro,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsAutoSaveTitle,
          value: _draft.autoSaveImages,
          onChanged: (val) => _mutate(() => _draft.autoSaveImages = val),
        ),
        if (isAndroid)
          AppSettingTile.switchTile(
            title: l10n.settingsGalleryExportTitle,
            value: _draft.androidGalleryExport,
            onChanged: (val) =>
                _mutate(() => _draft.androidGalleryExport = val),
          ),
        AppSettingTile.switchTile(
          title: l10n.settingsImagePersistenceTitle,
          value: _draft.enableImagePersistence,
          onChanged: (val) =>
              _mutate(() => _draft.enableImagePersistence = val),
        ),
        AppPanelReveal(
          visible: _draft.enableImagePersistence,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: AppSettingTile(
              title: l10n.settingsMaxImagesTitle,
              control: AppDropdown.simple(
                value:
                    const [
                      20,
                      50,
                      100,
                      200,
                      500,
                    ].contains(_draft.maxPersistentImages)
                    ? _draft.maxPersistentImages
                    : 50,
                items: const [20, 50, 100, 200, 500],
                labelOf: (count) => l10n.settingsImageCount(count),
                width: SettingsMetrics.dropdownWidth,
                height: SettingsMetrics.controlHeight,
                onChanged: (count) =>
                    _mutate(() => _draft.maxPersistentImages = count),
              ),
            ),
          ),
        ),
        if (isWindows) ...[
          const SizedBox(height: AppSpacing.md),
          AppSectionHeader(title: l10n.canvasActionRtxUpscale),
          AppSettingTile(
            title: l10n.settingsRtxScaleTitle,
            control: SettingsSegmentedControl<int>(
              selectedValue: _draft.rtxUpscaleScale == 4 ? 4 : 2,
              items: const [
                AppSegmentedItem(value: 2, label: '2×'),
                AppSegmentedItem(value: 4, label: '4×'),
              ],
              onValueChanged: (scale) =>
                  _mutate(() => _draft.rtxUpscaleScale = scale),
            ),
          ),
        ],
      ],
    );
  }
}

/// 4. Danbooru 标签补全与离线词库区块
class _TagAutocompleteSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _TagAutocompleteSection({required this.draft});

  @override
  State<_TagAutocompleteSection> createState() =>
      _TagAutocompleteSectionState();
}

class _TagAutocompleteSectionState extends State<_TagAutocompleteSection> {
  GeneralSettingsDraft get _draft => widget.draft;
  TagDictMeta? _dictMeta;
  bool _dictUpdating = false;
  String _dictStatus = '';

  @override
  void initState() {
    super.initState();
    _refreshDictInfo();
  }

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

  Future<void> _refreshDictInfo() async {
    final meta = await TagDictionaryUpdateService.instance.loadMeta();
    if (!mounted) return;
    setState(() => _dictMeta = meta);
  }

  Future<void> _updateDictionary() async {
    if (_dictUpdating) return;
    setState(() {
      _dictUpdating = true;
      _dictStatus = '';
    });
    try {
      final result = await TagDictionaryUpdateService.instance.updateNow(
        onStatus: (stage) {
          if (mounted) setState(() => _dictStatus = stage);
        },
      );
      if (!mounted) return;
      setState(() => _dictStatus = result.message);
      await _refreshDictInfo();
    } catch (e) {
      if (mounted) {
        setState(
          () => _dictStatus = AppLocalizations.of(
            context,
          ).dictUpdateFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _dictUpdating = false);
    }
  }

  String _dictInfoText(AppLocalizations l10n) {
    final count = TagDictionaryService.instance.count;
    final meta = _dictMeta;
    if (meta != null) {
      final date = DateFormat('yyyy-MM-dd HH:mm').format(meta.installedAt);
      return l10n.dictOnlineInfo(meta.entryCount, date);
    }
    return count > 0 ? l10n.dictBuiltinInfo(count) : l10n.dictBuiltinLoading;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionTagAutocomplete),
        AppSettingTile.switchTile(
          title: l10n.settingsTagAutocompleteTitle,
          value: _draft.enableTagAutocomplete,
          onChanged: (val) =>
              _mutate(() => _draft.enableTagAutocomplete = val),
        ),
        AppPanelReveal(
          visible: _draft.enableTagAutocomplete,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: ValueListenableBuilder<int>(
              valueListenable: _draft.semanticSearch.routeStateVersion,
              builder: (context, _, _) {
                final semanticOn =
                    _draft.semanticSearch.enableAutocompleteOnlineSemantic;
                final usesLocal =
                    _draft.semanticSearch.usesLocalDanbooruVectorRoute;
                return AppSettingTile.switchTile(
                  title: l10n.settingsTagAutocompleteOnlineTitle,
                  subtitle: semanticOn
                      ? (usesLocal
                            ? l10n.settingsTagAutocompleteSemanticRouteLocal
                            : l10n.settingsTagAutocompleteSemanticRouteRemote)
                      : null,
                  value: semanticOn,
                  onChanged: (val) => _mutate(
                    () =>
                        _draft.semanticSearch.enableAutocompleteOnlineSemantic =
                            val,
                  ),
                );
              },
            ),
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsTagTranslationsTitle,
          value: _draft.showTagTranslations,
          onChanged: (val) => _mutate(() => _draft.showTagTranslations = val),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsTagColorsTitle,
          value: _draft.showTagCategoryColors,
          onChanged: (val) =>
              _mutate(() => _draft.showTagCategoryColors = val),
        ),
        AppSettingTile(
          title: l10n.settingsDictUpdateTitle,
          subtitle: _dictUpdating
              ? (_dictStatus.isNotEmpty ? _dictStatus : _dictInfoText(l10n))
              : (_dictStatus.isNotEmpty ? _dictStatus : _dictInfoText(l10n)),
          control: AppActionButton(
            icon: Icons.cloud_download_rounded,
            label: l10n.settingsDictUpdateNowButton,
            height: SettingsMetrics.controlHeight,
            isLoading: _dictUpdating,
            onPressed: _dictUpdating ? null : _updateDictionary,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsDictAutoCheckTitle,
          value: _draft.enableTagDictionaryAutoUpdate,
          onChanged: (val) =>
              _mutate(() => _draft.enableTagDictionaryAutoUpdate = val),
        ),
      ],
    );
  }
}

/// 5. ComfyUI 本地/局域网桥接区块
class _ComfyUiSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _ComfyUiSection({required this.draft});

  @override
  State<_ComfyUiSection> createState() => _ComfyUiSectionState();
}

class _ComfyUiSectionState extends State<_ComfyUiSection> {
  GeneralSettingsDraft get _draft => widget.draft;

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionComfy),
        AppSettingTile.switchTile(
          title: l10n.settingsComfyEnabledTitle,
          value: _draft.comfyUiEnabled,
          onChanged: (val) => _mutate(() => _draft.comfyUiEnabled = val),
        ),
        AppPanelReveal(
          visible: _draft.comfyUiEnabled,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: Column(
              children: [
                AppSettingTile(
                  title: l10n.settingsComfyBaseUrlTitle,
                  control: SettingsTextField(
                    controller: _draft.comfyBaseUrlController,
                    hintText: l10n.settingsComfyBaseUrlHint,
                    maxWidth: SettingsMetrics.fieldWidth,
                    fillColor: colors.cardBackground,
                  ),
                ),
                AppSettingTile(
                  title: l10n.settingsComfyNodeIdsTitle,
                  control: const SizedBox.shrink(),
                  bottomChild: Row(
                    children: [
                      Expanded(
                        child: SettingsTextField(
                          controller: _draft.comfyPromptNodeController,
                          hintText: l10n.settingsComfyPromptNodeHint,
                          fillColor: colors.cardBackground,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: SettingsTextField(
                          controller: _draft.comfyResolutionNodeController,
                          hintText: l10n.settingsComfyResolutionNodeHint,
                          fillColor: colors.cardBackground,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: SettingsTextField(
                          controller: _draft.comfyParamsNodeController,
                          hintText: l10n.settingsComfyParamsNodeHint,
                          fillColor: colors.cardBackground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 6. 词库云同步区块：将「测试连接」独立至分组标题尾部，不再与命名空间框混排
class _LibrarySyncSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _LibrarySyncSection({required this.draft});

  @override
  State<_LibrarySyncSection> createState() => _LibrarySyncSectionState();
}

class _LibrarySyncSectionState extends State<_LibrarySyncSection> {
  GeneralSettingsDraft get _draft => widget.draft;
  bool _syncTesting = false;
  String _syncTestMessage = '';
  bool _syncTestOk = false;

  void _mutate(VoidCallback fn) {
    setState(fn);
    _draft.notifyChanged();
  }

  Future<void> _testLibrarySync() async {
    if (_syncTesting) return;
    final l10n = context.l10n;
    setState(() {
      _syncTesting = true;
      _syncTestMessage = '';
    });
    try {
      final health = await PromptLibrarySyncService.instance.testConnection(
        PromptLibrarySyncConfig(
          endpoint: _draft.promptSyncEndpointController.text.trim(),
          token: _draft.promptSyncTokenController.text.trim(),
          namespace: _draft.promptSyncNamespaceController.text.trim(),
        ),
      );
      if (!mounted) return;
      setState(() {
        _syncTestOk = true;
        _syncTestMessage = l10n.librarySyncTestSuccess(
          health.activeEntries,
          health.imageCount,
          health.revision,
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncTestOk = false;
        _syncTestMessage = l10n.librarySyncTestFailed(e.toString());
      });
    } finally {
      if (mounted) setState(() => _syncTesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.settingsSectionLibrarySync,
          trailing: AppActionButton(
            icon: _syncTestOk && _syncTestMessage.isNotEmpty
                ? Icons.check_circle_outline_rounded
                : Icons.network_check_rounded,
            label: _syncTesting
                ? l10n.librarySyncTesting
                : l10n.librarySyncTestConnection,
            height: SettingsMetrics.toolbarHeight,
            isLoading: _syncTesting,
            onPressed: _syncTesting ? null : _testLibrarySync,
          ),
        ),
        AppPanelReveal(
          visible: _syncTestMessage.isNotEmpty,
          enableBlur: false,
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: SettingsSoftContainer(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: SettingsStatusBanner(
                isSuccess: _syncTestOk,
                message: _syncTestMessage,
              ),
            ),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncEndpointTitle,
          control: SettingsTextField(
            controller: _draft.promptSyncEndpointController,
            hintText: l10n.settingsLibrarySyncEndpointHint,
            maxWidth: SettingsMetrics.fieldWidth,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncTokenTitle,
          control: SettingsKeyField(
            controller: _draft.promptSyncTokenController,
            hintText: l10n.settingsLibrarySyncTokenHint,
            width: SettingsMetrics.fieldWidth,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile(
          title: l10n.settingsLibrarySyncNamespaceTitle,
          control: SettingsTextField(
            controller: _draft.promptSyncNamespaceController,
            hintText: l10n.settingsLibrarySyncNamespaceHint,
            width: SettingsMetrics.fieldWidthCompact,
            fillColor: colors.cardBackground,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsLibrarySyncAutoTitle,
          subtitle: l10n.settingsLibrarySyncAutoSubtitle,
          value: _draft.promptSyncAutoEnabled,
          onChanged: (val) =>
              _mutate(() => _draft.promptSyncAutoEnabled = val),
        ),
        AppPanelReveal(
          visible: _draft.promptSyncAutoEnabled,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: AppSettingTile(
              title: l10n.settingsLibrarySyncAutoIntervalTitle,
              control: AppDropdown<int>.simple(
                value: _draft.promptSyncAutoIntervalMinutes,
                items: PromptLibrarySyncConfig.allowedAutoSyncIntervals,
                labelOf: (minutes) => minutes <= 0
                    ? l10n.librarySyncIntervalChangeOnly
                    : l10n.librarySyncIntervalMinutes(minutes),
                width: SettingsMetrics.dropdownWidth,
                height: SettingsMetrics.controlHeight,
                onChanged: (val) =>
                    _mutate(() => _draft.promptSyncAutoIntervalMinutes = val),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 7. 网络搜索区块 (AnySearch)
class _WebSearchSection extends StatelessWidget {
  final GeneralSettingsDraft draft;

  const _WebSearchSection({required this.draft});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionWebSearch),
        AppSettingTile(
          title: l10n.settingsAnySearchKeyTitle,
          control: SettingsKeyField(
            controller: draft.anySearchKeyController,
            hintText: 'as_sk-...',
            fillColor: context.colors.cardBackground,
          ),
        ),
      ],
    );
  }
}

/// 存储文本 (#RRGGBB) → Color；null/非法返回 null
Color? _seedColorOf(String? text) {
  final argb = parseSeedColorText(text);
  return argb == null ? null : Color(argb);
}

/// 种子色色块控件 (点击打开取色器)
class _AccentSeedSwatch extends StatelessWidget {
  final Color color;
  final VoidCallback onTap;
  final String? tooltip;

  const _AccentSeedSwatch({
    required this.color,
    required this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: tooltip ?? context.l10n.settingsAccentSeed,
      child: AppHoverLift(
        lift: -1.5,
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            width: SettingsMetrics.controlHeight,
            height: SettingsMetrics.controlHeight,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.borderDefault),
            ),
            child: Align(
              alignment: Alignment.bottomRight,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: colors.borderDefault),
                ),
                child: Icon(
                  Icons.colorize,
                  size: 10,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义背景色行控件：精选预设小色块 + 自定义取色器色块 + 恢复默认按钮
class _BackgroundColorRow extends StatelessWidget {
  final Color currentColor;
  final Color defaultColor;
  final List<Color> presets;
  final bool hasCustomValue;
  final String tooltip;
  final String resetTooltip;
  final ValueChanged<Color> onSelectPreset;
  final VoidCallback onPickCustom;
  final VoidCallback onReset;

  const _BackgroundColorRow({
    required this.currentColor,
    required this.defaultColor,
    required this.presets,
    required this.hasCustomValue,
    required this.tooltip,
    required this.resetTooltip,
    required this.onSelectPreset,
    required this.onPickCustom,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        for (final preset in presets)
          GestureDetector(
            onTap: () => onSelectPreset(preset),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: preset,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: currentColor.toARGB32() == preset.toARGB32()
                        ? colors.primary
                        : colors.borderDefault,
                    width: currentColor.toARGB32() == preset.toARGB32()
                        ? 2.0
                        : 1.0,
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(width: 2),
        _AccentSeedSwatch(
          color: currentColor,
          tooltip: tooltip,
          onTap: onPickCustom,
        ),
        if (hasCustomValue &&
            currentColor.toARGB32() != defaultColor.toARGB32())
          AppIconButton(
            icon: Icons.refresh_rounded,
            size: SettingsMetrics.controlHeight,
            iconSize: 16,
            radius: AppRadius.md,
            variant: AppIconButtonVariant.ghost,
            tooltip: resetTooltip,
            onPressed: onReset,
          ),
      ],
    );
  }
}
