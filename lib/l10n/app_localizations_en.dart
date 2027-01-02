// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get settingsStreaming => 'Streaming';

  @override
  String get settingsPromptToolUse => 'Prompt-based tool calling';

  @override
  String get chatStopOutput => 'Stop output (Esc)';

  @override
  String get chatStopOutputMobile => 'Stop output';

  @override
  String get chatContextTitle => 'Context and usage';

  @override
  String chatContextEstimate(int tokens, int window) {
    return 'Context ≈$tokens / $window';
  }

  @override
  String chatContextNotes(int count) {
    return 'Notes $count';
  }

  @override
  String get chatContextCompacting => 'Compacting in background';

  @override
  String get chatContextFailed => 'Compaction failed';

  @override
  String get chatContextWindowSection => 'Context window';

  @override
  String get chatUsageInputLabel => 'Input';

  @override
  String get chatUsageInputInclCacheLabel => 'Input (incl. cache)';

  @override
  String get chatUsageOutputLabel => 'Output';

  @override
  String get chatUsageCacheLabel => 'Cache read';

  @override
  String get chatUsageCacheReadInclLabel => 'Incl. cache read';

  @override
  String get chatUsageCacheWriteInclLabel => 'Incl. cache write';

  @override
  String chatUsageCacheShareOfInput(String rate) {
    return '$rate% of input';
  }

  @override
  String get chatUsageCachePartialTooltip =>
      'Some requests did not report cache read, so total share is omitted';

  @override
  String get chatUsageTotalLabel => 'Total';

  @override
  String get chatUsageCacheSection => 'Consecutive cache hit';

  @override
  String chatUsageCacheActiveTurns(int count) {
    return '$count active turns';
  }

  @override
  String get chatUsageCacheActiveTooltip =>
      'Measures consecutive same-model turns within 5 min, excluding cold starts and idle expirations';

  @override
  String chatUsageCacheMissedTokens(String tokens) {
    return 'Missed $tokens';
  }

  @override
  String get chatUsageByModelLabel => 'By model';

  @override
  String chatUsageSourceModel(String model) {
    return 'Recorded for $model';
  }

  @override
  String get sessionManage => 'Manage sessions';

  @override
  String get sessionSelectAll => 'Select search results';

  @override
  String sessionSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String sessionDeleteBatchConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected sessions',
      one: '1 selected session',
    );
    return 'Delete $_temp0? This cannot be undone.';
  }

  @override
  String get generateImage => 'Generate Image';

  @override
  String get startInpaint => 'Start Inpaint';

  @override
  String get startAiEdit => 'Start AI Edit';

  @override
  String get abortGeneration => 'Abort Generation';

  @override
  String get opusFree => 'Opus Free';

  @override
  String get v5Stamina => 'V5 Stamina';

  @override
  String get tabParameters => 'Parameters';

  @override
  String get tabPrompts => 'Prompts';

  @override
  String get tabLibrary => 'Library';

  @override
  String get history => 'History';

  @override
  String get settings => 'Settings';

  @override
  String get save => 'Save';

  @override
  String get cancel => 'Cancel';

  @override
  String get confirm => 'Confirm';

  @override
  String get clear => 'Clear';

  @override
  String get delete => 'Delete';

  @override
  String get copy => 'Copy';

  @override
  String get close => 'Close';

  @override
  String get import => 'Import';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsThemeMode => 'Theme Mode';

  @override
  String get themeModeSystem => 'Follow System';

  @override
  String get themeModeLight => 'Light';

  @override
  String get themeModeDark => 'Dark';

  @override
  String get settingsAccentSource => 'Accent Color';

  @override
  String get accentModeSystem => 'System';

  @override
  String get accentModeDefault => 'Classic Blue';

  @override
  String get accentModeAdaptive => 'Follow Image';

  @override
  String get accentModeManual => 'Manual';

  @override
  String get settingsAccentVariant => 'Color Scheme';

  @override
  String get accentVariantTonalSpot => 'Tonal Spot (Default)';

  @override
  String get accentVariantVibrant => 'Vibrant';

  @override
  String get accentVariantExpressive => 'Expressive';

  @override
  String get accentVariantContent => 'Content';

  @override
  String get accentVariantNeutral => 'Neutral';

  @override
  String get accentVariantMonochrome => 'Monochrome';

  @override
  String get accentVariantRainbow => 'Rainbow';

  @override
  String get accentVariantFruitSalad => 'Fruit Salad';

  @override
  String get settingsAccentSeed => 'Seed Color';

  @override
  String get settingsBackgroundMode => 'Background';

  @override
  String get backgroundModeFollowAccent => 'Follow Accent';

  @override
  String get backgroundModeClassic => 'Classic';

  @override
  String get settingsBackgroundLightColor => 'Light Background';

  @override
  String get settingsBackgroundDarkColor => 'Dark Background';

  @override
  String get settingsBackgroundColor => 'Canvas Background';

  @override
  String get settingsShadowIntensity => 'Surface Shadows';

  @override
  String get shadowIntensitySubtle => 'Subtle';

  @override
  String get shadowIntensityElevated => 'Elevated';

  @override
  String get settingsSurfaceBorders => 'Surface Borders';

  @override
  String get settingsGlassEffect => 'Glass Effect';

  @override
  String get settingsReduceMotion => 'Reduce Motion';

  @override
  String get settingsDisableHaptics => 'Disable Haptics';

  @override
  String get colorPickerTitle => 'Pick a Color';

  @override
  String get colorPickerHue => 'Hue';

  @override
  String get colorPickerSaturation => 'Saturation';

  @override
  String get colorPickerBrightness => 'Brightness';

  @override
  String get colorPickerPresets => 'Presets';

  @override
  String get colorPickerHexInvalid => 'Invalid color, expected #RRGGBB';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get localeChinese => '中文';

  @override
  String get localeEnglish => 'English';

  @override
  String get settingsUiZoom => 'UI Zoom';

  @override
  String get settingsSectionNovelaiService => 'NovelAI Service';

  @override
  String get settingsAddApiKey => 'Add Key';

  @override
  String get settingsApiKeyNameHint => 'Label (optional)';

  @override
  String get settingsApiKeyActiveBadge => 'Active';

  @override
  String settingsApiKeyDefaultLabel(int index) {
    return 'Account $index';
  }

  @override
  String get settingsApiKeySetActiveTooltip => 'Use this key';

  @override
  String get settingsApiKeyDeleteTooltip => 'Delete key';

  @override
  String get settingsFetchAllAccountInfo => 'Refresh Anlas & Stamina';

  @override
  String get settingsApiKeyFetchFailed => 'Fetch failed';

  @override
  String get settingsSectionWebSearch => 'Web Search';

  @override
  String get settingsAnySearchKeyTitle => 'AnySearch API Key';

  @override
  String get settingsImageSaveTemplateTitle => 'Image Naming Template';

  @override
  String get settingsImageSaveTemplatePreview =>
      'Example path (relative to storage directory)';

  @override
  String get settingsImageSaveInsertMacro => 'Insert Macro';

  @override
  String get settingsImageSavePreset => 'Use Example';

  @override
  String get settingsImageSaveDefault => 'Default';

  @override
  String get settingsImageSaveByDate => 'By Date';

  @override
  String get settingsImageSaveByModel => 'By Month & Model';

  @override
  String get settingsImageSaveInvalidMacro =>
      'Unknown macro, invalid date format or unmatched braces. Choose from Insert Macro.';

  @override
  String get settingsImageSaveInvalidPath =>
      'Use a relative path without empty folders, .., absolute paths, invalid characters or cache / board_refs as the first folder.';

  @override
  String get settingsImageSaveTooLong =>
      'Use at most 512 characters and 7 levels of subfolders.';

  @override
  String get settingsSaveDirTitle => 'Local Storage Directory';

  @override
  String get settingsAndroidSaveDirSubtitle =>
      'Images and history use app-private storage and survive restarts. Long-press an image and choose Save to folder to write into the public Pictures directory; with gallery export enabled, auto-saved images go there too. Uninstalling the app deletes its private images.';

  @override
  String get settingsSaveDirHint => 'Storage path...';

  @override
  String get settingsChooseButton => 'Choose';

  @override
  String get settingsAutoSaveTitle => 'Auto-save Generated Images';

  @override
  String get settingsGalleryExportTitle => 'Also Export to System Gallery';

  @override
  String get settingsExportFolderTitle => 'Export Folder';

  @override
  String get settingsExportFolderNone =>
      'Not selected; defaults to system gallery Pictures/NovelAI';

  @override
  String settingsExportFolderSelected(Object name) {
    return 'Selected: $name';
  }

  @override
  String get settingsExportFolderClear => 'Clear';

  @override
  String get settingsStreamPreviewTitle => 'Live Generation Preview';

  @override
  String get settingsImagePersistenceTitle => 'Keep Image History';

  @override
  String get settingsMaxImagesTitle => 'Max Saved History Images';

  @override
  String settingsImageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '1 image',
    );
    return '$_temp0';
  }

  @override
  String get settingsSectionTagAutocomplete => 'Danbooru Tag Autocomplete';

  @override
  String get settingsTagAutocompleteTitle => 'Tag Autocomplete';

  @override
  String get settingsDictUpdateTitle => 'Online Dictionary Update';

  @override
  String get settingsDictUpdateNowButton => 'Update Now';

  @override
  String get settingsDictAutoCheckTitle => 'Check for Updates at Startup';

  @override
  String get settingsTagTranslationsTitle => 'Show Chinese Tag Meanings';

  @override
  String get settingsTagColorsTitle => 'Tag Category Highlight';

  @override
  String dictOnlineInfo(int count, String date) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return 'Online dictionary, $_temp0 · updated $date';
  }

  @override
  String dictBuiltinInfo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return 'Built-in dictionary, $_temp0';
  }

  @override
  String get dictBuiltinLoading => 'Built-in dictionary (loading)';

  @override
  String get settingsSectionProtection => 'Protection';

  @override
  String get settingsOpusTitle => 'Opus Free-Tier Protection';

  @override
  String dictUpdateFailed(String error) {
    return 'Update failed: $error';
  }

  @override
  String get settingsModelSettings => 'Model Settings';

  @override
  String get settingsDeleteModel => 'Delete Model';

  @override
  String get settingsModelBadgeThinking => 'Thinking';

  @override
  String get settingsModelBadgeMultimodal => 'Multimodal';

  @override
  String get settingsModelBadgeImageOutput => 'Image';

  @override
  String settingsModelBadgeContext(String tokens) {
    return '$tokens Context';
  }

  @override
  String get settingsAddModel => 'Add Model';

  @override
  String get settingsModelIdEmptyError => 'Model ID cannot be empty';

  @override
  String get settingsModelDisplayName => 'Display Name';

  @override
  String get settingsModelDisplayNameHint => 'e.g. DeepSeek R1';

  @override
  String get settingsModelId => 'Model ID';

  @override
  String get settingsModelIdHint => 'Model identifier sent to API';

  @override
  String get settingsModelTemperature => 'Temperature';

  @override
  String get settingsModelReasoning => 'Reasoning';

  @override
  String get settingsModelThinkingEffort => 'Thinking Effort';

  @override
  String get settingsModelMultimodal => 'Multimodal (Image Input)';

  @override
  String get settingsModelImageOutput => 'Image Output';

  @override
  String get settingsModelContextWindow => 'Context Window (tokens)';

  @override
  String get settingsModelMaxTokens => 'Max Output (tokens)';

  @override
  String get settingsAdd => 'Add';

  @override
  String get settingsCustomProviderDefaultName => 'Custom Provider';

  @override
  String settingsNewProviderDefaultName(int index) {
    return 'New Provider $index';
  }

  @override
  String get settingsFetchModelsEnterBaseUrl =>
      'Please enter a valid API Base URL first';

  @override
  String settingsFetchModelsSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count models',
      one: '1 model',
    );
    return 'Fetched $_temp0';
  }

  @override
  String settingsFetchModelsSuccessWithEnriched(int count, int enrichedCount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count models',
      one: '1 model',
    );
    return 'Fetched $_temp0, $enrichedCount matched with models.dev metadata';
  }

  @override
  String get settingsEndpointUrlNotConfigured => 'URL not configured';

  @override
  String get settingsSectionModels => 'Models';

  @override
  String get settingsSectionImageEdit => 'AI Image Edit';

  @override
  String get settingsDeleteCurrentProviderTooltip => 'Delete current provider';

  @override
  String get settingsProviderName => 'Provider Name';

  @override
  String get settingsProviderNameHint =>
      'e.g. DeepSeek / OpenAI / Local Ollama';

  @override
  String get settingsApiEndpointAndProtocol => 'API Endpoint & Protocol';

  @override
  String get settingsLlmApiKeyTitle => 'LLM API Key';

  @override
  String get settingsThinkingParamFormat => 'Thinking Param Format';

  @override
  String get settingsFetchingModels => 'Fetching...';

  @override
  String get settingsFetchModelsOnline => 'Fetch Models';

  @override
  String get settingsImageEditModelTitle => 'Image Model';

  @override
  String get settingsDropdownNoModelSelected => 'No Model Selected';

  @override
  String settingsImageEditUnrecognizedModel(String modelId) {
    return '$modelId (not recognized as image model)';
  }

  @override
  String get settingsSearchModelHint => 'Search model name or ID';

  @override
  String get settingsModelSortDefault => 'Original Order';

  @override
  String get settingsModelSortNameAsc => 'Name A-Z';

  @override
  String get settingsModelSortNameDesc => 'Name Z-A';

  @override
  String get settingsModelSortContextDesc => 'Context: High to Low';

  @override
  String get settingsModelSortMaxTokensDesc => 'Max Output: High to Low';

  @override
  String get settingsModelSortThinkingFirst => 'Thinking First';

  @override
  String get settingsModelSortMultimodalFirst => 'Multimodal First';

  @override
  String get settingsModelSortImageOutputFirst => 'Image Models First';

  @override
  String get settingsFilterImageOnly => 'Image Models Only';

  @override
  String get settingsFilterImageOnlyTooltip =>
      'Only show models that support image output';

  @override
  String settingsModelCount(int current, int total) {
    return '$current / $total models';
  }

  @override
  String get settingsNoModelsInProvider => 'No models in current provider';

  @override
  String get settingsNoMatchingImageModels =>
      'No image-capable models in current provider';

  @override
  String get settingsExportFolderPickFailed => 'Failed to select export folder';

  @override
  String settingsNoMatchingModels(String query) {
    return 'No models matching \"$query\"';
  }

  @override
  String get settingsBadgeBuiltin => 'Built-in';

  @override
  String get settingsSectionPresetProfile => 'Preset Profile & System Prompt';

  @override
  String get settingsSectionAvailableSkills => 'Available Skills';

  @override
  String get settingsSectionEnabledTools => 'Enabled Tools';

  @override
  String get settingsSectionModifiableParams => 'Modifiable Parameters';

  @override
  String get presetBadgeActiveDefault => 'Default';

  @override
  String get presetSetAsActiveDefault => 'Set as Default';

  @override
  String get presetDeleteTooltip => 'Delete this preset';

  @override
  String get presetDefaultCustomName => 'Custom Preset';

  @override
  String presetNewName(int index) {
    return 'New Preset $index';
  }

  @override
  String get presetNewDescription => 'Custom Agent preset description';

  @override
  String get presetNewSystemPrompt =>
      'You are an illustration assistant powered by SaltToast.';

  @override
  String presetDuplicateName(String name) {
    return '$name (Copy)';
  }

  @override
  String presetExportSkillSuccess(String name) {
    return 'Exported skill package $name';
  }

  @override
  String get presetBuiltinNotice =>
      'Built-in presets are factory defaults refreshed automatically from code on launch and cannot be edited directly. To customize, click \"Copy\" first to make a copy.';

  @override
  String get presetDisplayName => 'Preset Display Name';

  @override
  String get presetDisplayNameHint => 'e.g. NovelAI Drawing Assistant';

  @override
  String get presetDescription => 'Preset Description';

  @override
  String get presetDescriptionHint =>
      'e.g. Natural language and tag prompts, parameter tuning...';

  @override
  String get presetSystemPrompt => 'System Prompt';

  @override
  String get presetSystemPromptHint =>
      'Enter the core persona and workflow guidelines for the AI assistant...';

  @override
  String get presetParamPrompt => 'Prompt';

  @override
  String get presetParamWidth => 'Width';

  @override
  String get presetParamHeight => 'Height';

  @override
  String get presetParamScale => 'Prompt Guidance';

  @override
  String get presetParamCfgRescale => 'CFG Rescale';

  @override
  String get presetParamQualityPreset => 'Quality Tags';

  @override
  String get presetParamCharacterAiPosition => 'Character Position';

  @override
  String get skillTooltipExport => 'Export skill package (.zip)';

  @override
  String get skillTooltipEdit => 'View & Edit Skill';

  @override
  String get skillTooltipDelete => 'Delete Skill';

  @override
  String get skillNoDescription => 'No description';

  @override
  String get skillDialogImportTitle => 'Import Skill';

  @override
  String get skillDialogNewTitle => 'New Skill';

  @override
  String skillDialogEditTitle(String name) {
    return 'Edit Skill ($name)';
  }

  @override
  String get skillEditorTabStructured => 'Structured Edit';

  @override
  String get skillEditorTabRaw => 'SKILL.md Source';

  @override
  String get skillCopySkillMd => 'Copy SKILL.md';

  @override
  String get skillCopySuccess =>
      'Copied standard SKILL.md content to clipboard';

  @override
  String get skillSave => 'Save Skill';

  @override
  String get skillFieldIdHint => 'e.g. v5-architect';

  @override
  String get skillFieldNameHint => 'e.g. NovelAI Prompts & Layout';

  @override
  String get skillFieldDescription => 'Skill Description';

  @override
  String get skillFieldDescriptionHint =>
      'Briefly describe task scenarios this skill excels at...';

  @override
  String get skillFieldPrompt => 'Skill Instructions';

  @override
  String get skillFieldDisableInvocation => 'Disable model auto-invocation';

  @override
  String get skillFieldPromptHint =>
      'Enter complete prompt and specifications applied when this skill is loaded...';

  @override
  String get skillImportFile => 'Choose file (.zip / .skill / .md)';

  @override
  String get skillImportFolder => 'Choose skill folder';

  @override
  String get skillImportPaste => 'Paste SKILL.md';

  @override
  String skillPackageFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'Resources: $_temp0';
  }

  @override
  String skillDuplicateId(String id) {
    return 'Skill ID $id already exists. Choose a different ID before importing.';
  }

  @override
  String skillOperationFailed(String error) {
    return 'Skill operation failed: $error';
  }

  @override
  String get skillImportedEnableHint =>
      'Skill imported. Built-in presets are read-only; duplicate a preset and enable this skill.';

  @override
  String get skillIdEmptyError => 'Skill ID cannot be empty';

  @override
  String get toolTooltipEdit => 'Edit Tool';

  @override
  String get toolTooltipInspectSchema => 'View Schema';

  @override
  String get toolNoDescription => 'No tool description';

  @override
  String toolDialogSchemaTitle(String label) {
    return 'Tool Schema ($label)';
  }

  @override
  String get toolDialogNewTitle => 'New Custom Tool';

  @override
  String toolDialogEditTitle(String label) {
    return 'Edit Custom Tool ($label)';
  }

  @override
  String get toolFieldId => 'ID';

  @override
  String get toolFieldIdHint => 'e.g. custom_tool';

  @override
  String get toolFieldName => 'Name';

  @override
  String get toolFieldNameHint => 'e.g. Custom Tool';

  @override
  String get toolFieldDescription => 'Tool Description';

  @override
  String get toolFieldDescriptionHint =>
      'Clearly describe what this tool does and when to use it...';

  @override
  String get toolFieldSchema => 'Parameter Schema';

  @override
  String get toolCopySchema => 'Copy Schema';

  @override
  String get toolCopySchemaSuccess => 'Copied Schema JSON to clipboard';

  @override
  String get toolFieldOutputTemplate => 'Output Template';

  @override
  String toolFieldOutputTemplateHint(String placeholder) {
    return 'e.g. Completed with result: $placeholder';
  }

  @override
  String get toolSave => 'Save Tool';

  @override
  String get toolNameEmptyError => 'Tool name cannot be empty';

  @override
  String toolSchemaParseError(String error) {
    return 'Schema JSON parse failed: $error';
  }

  @override
  String get settingsSaveButton => 'Save Settings';

  @override
  String get settingsSectionModelAndSampler => 'Model & Sampler';

  @override
  String get settingsDefaultModelTitle => 'Default Model';

  @override
  String get settingsDefaultSamplerTitle => 'Default Sampler';

  @override
  String get settingsDefaultNoiseScheduleTitle => 'Default Noise Schedule';

  @override
  String get settingsSectionDefaultStepsAndScale => 'Default Steps & Guidance';

  @override
  String get settingsDefaultStepsTitle => 'Steps';

  @override
  String get settingsDefaultScaleTitle => 'Prompt Guidance';

  @override
  String get settingsSectionAgentLoop => 'Execution';

  @override
  String get settingsAgentMaxRetriesTitle => 'Auto Retries on Error';

  @override
  String get settingsSectionUsageBill => 'Usage Bill';

  @override
  String get billPeriodToday => 'Today';

  @override
  String get billPeriodLast7Days => 'Last 7 Days';

  @override
  String get billPeriodLast30Days => 'Last 30 Days';

  @override
  String get billEmptyRecords => 'No usage records in this period';

  @override
  String get billTableHeaderRequests => 'Requests';

  @override
  String get billTableHeaderOutput => 'Output';

  @override
  String get billTableHeaderCacheRead => 'Cache Read';

  @override
  String get billTableHeaderHitRate => 'Hit Rate';

  @override
  String get billTableHeaderTotal => 'Total';

  @override
  String get billTabModelUsage => 'Model Usage';

  @override
  String get billTabImageStats => 'Image Stats';

  @override
  String get billFilterAllProviders => 'All Providers';

  @override
  String get billFilterAllSources => 'All Sources';

  @override
  String get billFilterSearchHint => 'Filter models…';

  @override
  String get billFilterEmptyRecords => 'No matching records';

  @override
  String get billFilterReset => 'Reset Filters';

  @override
  String get billMetricEstimatedCost => 'Est. Cost';

  @override
  String billMetricUnpricedCount(int count) {
    return '$count unpriced';
  }

  @override
  String get billMetricTotalTokens => 'Total Tokens';

  @override
  String get billMetricCacheHitRate => 'Cache Hit';

  @override
  String get billCacheHitUnreportedReason =>
      'Cache read unreported; counted as 0% hit';

  @override
  String get billCacheHitPartialReason =>
      'Some requests omitted cache read; unreported portion counted as 0% hit';

  @override
  String get billMetricImageTotal => 'Total Images';

  @override
  String get billMetricImageOpusFree => 'Opus Free';

  @override
  String get billMetricImagePaidOrOther => 'Paid / Other';

  @override
  String get billMetricImageTopSource => 'Top Source';

  @override
  String get billTableHeaderCost => 'Cost';

  @override
  String get billTableHeaderSource => 'Source';

  @override
  String get billTableHeaderCount => 'Count';

  @override
  String get billTableHeaderShare => 'Share';

  @override
  String get billCostUnpriced => 'Unpriced';

  @override
  String get billImageEmptyRecords =>
      'No image generation records in this period';

  @override
  String get billImageSourceInpaint => 'Inpaint';

  @override
  String get billImageSourceUpscale => 'Upscale';

  @override
  String get billImageSourcePreview => 'Library Preview';

  @override
  String billImageCountUnit(int count) {
    return '$count';
  }

  @override
  String get paramsSectionModel => 'Model';

  @override
  String get paramsEffort => 'Effort';

  @override
  String get paramsEffortHigh => 'High';

  @override
  String get paramsEffortMedium => 'Medium';

  @override
  String get paramsEffortMediumHint =>
      'Locked to 14 steps and Euler Ancestral. Prompt Guidance Rescale and custom undesired content are unavailable. Negative emphasis in the prompt still works.';

  @override
  String get promptsMediumUcLocked =>
      'Medium effort uses a fixed undesired content preset. Your text is kept and restores on High.';

  @override
  String get paramsSteps => 'Steps';

  @override
  String get paramsPromptGuidance => 'Prompt Guidance';

  @override
  String get paramsSectionSeed => 'Seed';

  @override
  String get paramsSeedHint => 'Enter a seed';

  @override
  String paramsSeedTooltip(String mode, String timing) {
    return 'Seed Settings ($mode · $timing)';
  }

  @override
  String get paramsSeedModeRandomShort => 'Random';

  @override
  String get paramsSeedModeIncreaseShort => 'Increase';

  @override
  String get paramsSeedModeFixedShort => 'Fixed';

  @override
  String get paramsSeedTimingBefore => 'Before';

  @override
  String get paramsSeedTimingAfter => 'After';

  @override
  String get paramsSectionSampler => 'Sampler';

  @override
  String get paramsSeedModeGroup => 'Seed Mode';

  @override
  String get paramsSeedTimingGroup => 'Update Timing';

  @override
  String get paramsSeedRandomizeNow => 'Randomize Seed Now';

  @override
  String get paramsSeedResetRandom => 'Reset to Random (-1)';

  @override
  String get paramsSectionAdvanced => 'Advanced Settings';

  @override
  String get paramsPromptGuidanceRescale => 'Prompt Guidance Rescale';

  @override
  String get paramsSectionNoiseSchedule => 'Noise Schedule';

  @override
  String get paramsStripMetadata => 'Strip Metadata';

  @override
  String get paramsAddWatermark => 'Add Watermark';

  @override
  String get paramsKeepOriginalImage => 'Keep Original Image';

  @override
  String get resolutionTitle => 'Resolution';

  @override
  String get resolutionOrientationLandscape => 'Landscape';

  @override
  String get resolutionOrientationPortrait => 'Portrait';

  @override
  String get resolutionOrientationSquare => 'Square';

  @override
  String get resolutionOrientationSquareDisabled =>
      'Square (1:1 aspect ratio unavailable for Wallpaper)';

  @override
  String get resolutionSwapTooltip => 'Swap';

  @override
  String watermarkPickImageFailed(String error) {
    return 'Failed to select image: $error';
  }

  @override
  String get watermarkPositionTopLeft => 'Top Left';

  @override
  String get watermarkPositionTopRight => 'Top Right';

  @override
  String get watermarkPositionCenter => 'Center';

  @override
  String get watermarkPositionBottomLeft => 'Bottom Left';

  @override
  String get watermarkPositionBottomRight => 'Bottom Right';

  @override
  String get watermarkSmartPositionApplied =>
      'Placed on the least detailed area';

  @override
  String get watermarkSmartPositionNoImage =>
      'No image on canvas for smart positioning';

  @override
  String get watermarkPositionTitle => 'Position';

  @override
  String get watermarkSmartPositionTooltip =>
      'Smart Positioning: Analyze canvas image and place watermark in the lowest-detail area';

  @override
  String get watermarkPositionPillTooltip =>
      'Drag to position watermark on canvas (or press ESC to exit)';

  @override
  String watermarkPositionPillLabel(String position) {
    return 'Position: $position';
  }

  @override
  String get watermarkAutoPosition => 'Auto Position';

  @override
  String get watermarkAutoContrast => 'Auto Contrast';

  @override
  String get watermarkScalePercent => 'Scale (%)';

  @override
  String get watermarkOpacityPercent => 'Opacity (%)';

  @override
  String get watermarkMarginPercent => 'Margin (%)';

  @override
  String get watermarkBlindTitle => 'Blind Watermark';

  @override
  String get watermarkBlindSubtitle =>
      'Invisible watermark; extractable in the Metadata dialog';

  @override
  String get watermarkBlindTextHint => 'Signature / copyright text';

  @override
  String get watermarkBlindStrength => 'Strength';

  @override
  String get watermarkLoadedImage => 'Watermark image loaded';

  @override
  String get watermarkChangeImageTooltip => 'Change image';

  @override
  String get watermarkClearImageTooltip => 'Clear watermark image';

  @override
  String get watermarkSelectLocalImage =>
      'Click to select local watermark image (PNG/JPG)';

  @override
  String watermarkOverlayScale(String scale) {
    return 'Scale: $scale%';
  }

  @override
  String watermarkOverlayPosition(int x, int y) {
    return 'Position: $x%, $y%';
  }

  @override
  String get promptsPageTitle => 'Prompt Management';

  @override
  String get promptsCorePromptHint =>
      'Enter tags or natural language, e.g.: 1girl, solo, silver hair, masterpiece...';

  @override
  String get promptsSwitchToTabbedMode => 'Switch to tabbed mode';

  @override
  String get promptsCustomUndesiredHint =>
      'Enter custom undesired content, e.g.: bad hands, blurry, extra limbs...';

  @override
  String get promptsSwitchToStackedMode => 'Switch to stacked mode';

  @override
  String get promptsTabbedPromptHint =>
      'Enter tags or natural language, e.g.: 1girl, solo, silver hair...';

  @override
  String get promptsTabbedUndesiredHint =>
      'Exclude unwanted artifacts or defects, e.g.: lowres, bad anatomy, bad hands...';

  @override
  String get promptsResizePromptTooltip =>
      'Drag to resize prompt input height (double-click to reset)';

  @override
  String get promptsIncreaseWeightTooltip =>
      'Increase tag numeric weight (Ctrl+Up, format x.x::tag::)';

  @override
  String get promptsDecreaseWeightTooltip =>
      'Decrease tag numeric weight (Ctrl+Down, format x.x::tag::)';

  @override
  String get promptsToggleDisabledTooltip => 'Toggle disabled state (Ctrl+/)';

  @override
  String get promptsFormatTooltip =>
      'Format and convert SD syntax (Ctrl+Shift+F)';

  @override
  String get promptsTagBrowserTooltip => 'Open Danbooru tag browser';

  @override
  String get charPromptDeckTabCharacter => 'Character Prompts';

  @override
  String get charPromptDeckTabAffixes => 'Fixed Affixes';

  @override
  String get charPromptEnabled => 'Enabled';

  @override
  String get charPromptDisabled => 'Disabled';

  @override
  String get charPromptPositionAi => 'AI Auto';

  @override
  String get charPromptUnsupportedModel =>
      'Current model does not support character prompts (V4+ only). Settings below are kept but will not be used in generation.';

  @override
  String get charPromptEmptyTitle => 'No character prompts yet';

  @override
  String get charPromptEmptyDescription =>
      'Click \"Add Character\" above to configure per-character prompts and positions';

  @override
  String get charPromptExitCanvasEditTooltip => 'Exit canvas position editing';

  @override
  String get charPromptEnterCanvasEditTooltip =>
      'Edit character position on canvas';

  @override
  String get charPromptCanvasEditing => 'Editing';

  @override
  String get charPromptCanvasEdit => 'Canvas Edit';

  @override
  String get charPromptAddCharacter => 'Add Character';

  @override
  String get charPromptAddFemaleTooltip =>
      'Add female character (initial prompt: girl)';

  @override
  String get charPromptAddMaleTooltip =>
      'Add male character (initial prompt: boy)';

  @override
  String get charPromptAddOtherTooltip =>
      'Add other character (empty initial prompt)';

  @override
  String get charPromptLimitReached => 'Limit Reached';

  @override
  String get charPromptGenderFemale => 'Female';

  @override
  String get charPromptGenderMale => 'Male';

  @override
  String get charPromptGenderOther => 'Other';

  @override
  String charPromptDefaultName(int index) {
    return 'Character $index';
  }

  @override
  String get charPromptNameHint => 'Character name (optional)';

  @override
  String get charPromptSaveToLibraryTooltip =>
      'Save character to prompt library';

  @override
  String get charPromptDeleteTooltip => 'Delete character';

  @override
  String get charPromptExpandTooltip => 'Expand character';

  @override
  String get charPromptCollapseTooltip => 'Collapse character';

  @override
  String get charPromptEnable => 'Enable';

  @override
  String get charPromptDisable => 'Disable';

  @override
  String get charPromptPromptHint =>
      'Character prompt, e.g.: 1girl, silver hair, twintails, smile...';

  @override
  String get charPromptResizePromptTooltip =>
      'Drag to resize prompt height (double-click to reset)';

  @override
  String get charPromptNegativePromptHint =>
      'Character negative prompt (optional), e.g.: bad hands, blurry...';

  @override
  String get charPromptResizeNegativeTooltip =>
      'Drag to resize negative prompt height (double-click to reset)';

  @override
  String get affixResizePrefixTooltip =>
      'Drag to resize prefix height (double-click to reset)';

  @override
  String get affixResizeSuffixTooltip =>
      'Drag to resize suffix height (double-click to reset)';

  @override
  String get affixSaveStyleLabel => 'Save Style';

  @override
  String get affixSaveStyleTooltip =>
      'Save current prefix, suffix, and negative prompt as a style preset';

  @override
  String get affixStylePresetsLabel => 'Style Library';

  @override
  String get affixStylePresetsTooltip =>
      'Apply prefix, suffix, and negative prompt from a saved style preset';

  @override
  String get affixStylePresetsEmpty =>
      'No style presets in library yet. Click \"Save Style\" to create one.';

  @override
  String get affixSaveStyleEmptyNotice =>
      'Prefix, suffix, and negative prompt are all empty';

  @override
  String affixAppliedStyleNotice(String title) {
    return 'Applied style preset: $title';
  }

  @override
  String get bannedWordsTitle => 'Strip banned words';

  @override
  String get bannedWordsSubtitle =>
      'Hidden from assistant only; still sent to generation';

  @override
  String get bannedWordsHint =>
      'Comma-separated terms to hide from assistant...';

  @override
  String get annotHistoryEmpty => 'No images';

  @override
  String get annotHistoryImportTooltip => 'Import local image as reference';

  @override
  String get inpaintPageTitle => 'Inpaint Settings';

  @override
  String get inpaintSectionMode => 'Inpaint Mode';

  @override
  String get inpaintModeFocus => 'Focus';

  @override
  String get inpaintModeStandard => 'Standard';

  @override
  String get inpaintModeAiEdit => 'AI Edit';

  @override
  String get inpaintAiEditAspectRatio => 'Aspect Ratio';

  @override
  String get inpaintAiEditFollowSource => 'Match Source';

  @override
  String get inpaintAiEditResolution => 'Resolution';

  @override
  String get inpaintAiEditTask => 'Task';

  @override
  String get inpaintAiEditTaskEdit => 'Edit';

  @override
  String get inpaintAiEditTaskUpscale => 'Upscale';

  @override
  String get inpaintAiEditTaskDecompose => 'Layer Decomposition';

  @override
  String get inpaintAiEditTaskSvgLayering => 'Layered SVG';

  @override
  String get inpaintAiEditThinkingLevel => 'Thinking Level';

  @override
  String get inpaintAiEditThinkingMinimal => 'Minimal';

  @override
  String get inpaintAiEditThinkingMedium => 'Medium';

  @override
  String get inpaintAiEditThinkingHigh => 'High';

  @override
  String get inpaintAiEditTransparentBackground =>
      'Transparent Background (RGBA PNG)';

  @override
  String get inpaintAiEditMultiTurn => 'Multi-Turn Editing';

  @override
  String get inpaintAiEditSessionActive => 'Session Linked';

  @override
  String get inpaintAiEditResetSession => 'Reset Session';

  @override
  String get inpaintDecomposeInstructionHint =>
      'Optional: describe layers to separate, or leave blank for default background + transparent foreground...';

  @override
  String get inpaintSvgInstructionHint =>
      'Optional: describe vector layout or editable text, or leave blank to vectorize the source image...';

  @override
  String get inpaintContextPadding => 'Context Padding (px)';

  @override
  String get inpaintStrength => 'Strength';

  @override
  String get inpaintNoise => 'Noise';

  @override
  String get inpaintSectionInstruction => 'Edit Instructions';

  @override
  String get inpaintSectionPrompt => 'Prompts';

  @override
  String get inpaintReuseMainPromptAsInstruction =>
      'Reuse main prompt as instruction';

  @override
  String get inpaintReuseMainPrompt => 'Reuse main prompt';

  @override
  String get inpaintCustomInstruction => 'Custom Instruction';

  @override
  String get inpaintCustomPrompt => 'Custom Prompt';

  @override
  String get inpaintInstructionHint =>
      'Enter natural language instruction, e.g.: change background to sunset beach...';

  @override
  String get inpaintPromptHint => 'Enter custom positive prompt...';

  @override
  String get inpaintMainPrompt => 'Main Prompt';

  @override
  String get inpaintMainNegativePrompt => 'Main Negative Prompt';

  @override
  String get inpaintReuseMainNegative => 'Reuse main negative prompt';

  @override
  String get inpaintCustomNegative => 'Custom Negative Prompt';

  @override
  String get inpaintNegativePromptHint => 'Enter custom negative prompt...';

  @override
  String get inpaintConsumeQuota => 'Consumes image model quota';

  @override
  String get inpaintProvider => 'Provider';

  @override
  String get inpaintLatentFocusGeometry => 'Focus Inpaint Region';

  @override
  String get inpaintRequiresPoints => 'Requires Anlas';

  @override
  String get inpaintTargetSelection => 'Target Selection';

  @override
  String get inpaintContextCrop => 'Context Crop';

  @override
  String get inpaintRequestResolution => 'Request Resolution';

  @override
  String inpaintSupersample(String scale) {
    return '${scale}x supersampling';
  }

  @override
  String inpaintReusedLabel(String label) {
    return 'Reused $label';
  }

  @override
  String get inpaintReusedPromptEmpty => '(Empty, configure in Prompt tab)';

  @override
  String get inpaintOverlayEmptyHint =>
      'Generate or select an image to start inpainting';

  @override
  String inpaintOverlayContextCrop(int padding) {
    return 'Context padding +${padding}px';
  }

  @override
  String get inpaintOverlayInProgress => 'Inpainting...';

  @override
  String get inpaintOverlayAiEditHint =>
      'AI Edit · Edits the entire image; no mask needed';

  @override
  String get inpaintToolRect => 'Marquee';

  @override
  String get inpaintToolBrush => 'Brush';

  @override
  String get inpaintToolEraser => 'Eraser';

  @override
  String get inpaintClearMask => 'Clear Mask';

  @override
  String get inpaintCompareOriginal => 'Original';

  @override
  String get inpaintCompareSplit => 'Split';

  @override
  String get inpaintCompareResult => 'Result';

  @override
  String get inpaintAdoptAsSource => 'Use as Base';

  @override
  String get inpaintAdoptedAsSource => 'Set as new base image';

  @override
  String get inpaintViewResult => 'View Result';

  @override
  String get inpaintEditMask => 'Edit Mask';

  @override
  String get inpaintRetry => 'Inpaint Again';

  @override
  String get inpaintDiscardResults => 'Dismiss Results';

  @override
  String get inpaintPrevResult => 'Previous Result';

  @override
  String get inpaintNextResult => 'Next Result';

  @override
  String get inpaintFreeShort => 'Free';

  @override
  String get inpaintPointsShort => 'Anlas';

  @override
  String canvasImportedReference(String fileName) {
    return 'Imported reference image: $fileName';
  }

  @override
  String get canvasDropTargetTitle =>
      'Drop image to import (Metadata will be auto-detected)';

  @override
  String get canvasCopiedRawImage => 'Original image copied to clipboard';

  @override
  String get canvasCopiedImage => 'Image copied to clipboard';

  @override
  String get canvasCopyImageFailed => 'Failed to copy image';

  @override
  String get canvasActionAddAnnotation => 'Add Annotation';

  @override
  String canvasActionViewAnnotation(int count) {
    return 'View Annotations ($count)';
  }

  @override
  String get canvasActionSendToInpaint => 'Send to Inpaint';

  @override
  String get canvasActionUpscale => 'Upscale';

  @override
  String get canvasActionRtxUpscale => 'RTX Upscale';

  @override
  String get settingsRtxScaleTitle => 'Scale factor';

  @override
  String get canvasActionCopyImage => 'Copy Image';

  @override
  String get canvasActionCopyRawImage => 'Copy Original Image';

  @override
  String get canvasActionCopyPrompt => 'Copy Prompt';

  @override
  String get canvasCopiedPrompt => 'Prompt copied to clipboard';

  @override
  String get canvasActionReuseParams => 'Reuse Parameters';

  @override
  String get canvasAppliedParams =>
      'Applied image parameters to the left panel';

  @override
  String get canvasActionViewLightbox => 'View Full Size';

  @override
  String get canvasActionViewPalette => 'View Palette';

  @override
  String get paletteDialogTitle => 'Color Palette';

  @override
  String get paletteExtractFailed => 'Failed to extract colors from this image';

  @override
  String get paletteCustomColor => 'Custom Color';

  @override
  String get paletteAppliedAccent => 'Set as theme accent color';

  @override
  String get paletteCopiedHex => 'Hex value copied';

  @override
  String get paletteM3PreviewTitle => 'MD3 Scheme Preview';

  @override
  String get paletteM3TokenPrimary => 'Primary';

  @override
  String get paletteM3TokenLight => 'Light';

  @override
  String get paletteM3TokenDark => 'Dark';

  @override
  String get paletteM3TokenTint => 'Tint';

  @override
  String get canvasActionDeleteFromHistory => 'Delete from History';

  @override
  String get canvasActionClearHistory => 'Clear History';

  @override
  String canvasClearHistoryAutoSaveMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '1 image',
    );
    return 'Are you sure you want to clear $_temp0 from canvas history? Only UI records will be cleared, locally saved files are kept. This action cannot be undone.';
  }

  @override
  String canvasClearHistoryManualSaveMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '1 image',
    );
    return 'Are you sure you want to clear $_temp0 from history? Unsaved cached images will be deleted, manually saved files are kept. This action cannot be undone.';
  }

  @override
  String get canvasHistoryEmpty => 'No history';

  @override
  String get canvasCopySeedTooltip => 'Click to copy seed';

  @override
  String get canvasCopiedSeed => 'Seed copied to clipboard';

  @override
  String get canvasEnterAnnotationTooltip =>
      'Enter annotation mode (Selection / Pin / Full Image)';

  @override
  String get canvasAnnotate => 'Annotate';

  @override
  String canvasAnnotateWithCount(int count) {
    return 'Annotate ($count)';
  }

  @override
  String get canvasSaveButtonTooltip =>
      'Save current image to local directory (apply metadata and watermark per export settings)';

  @override
  String canvasSavedImage(String path) {
    return 'Saved: $path';
  }

  @override
  String get canvasSaveFailed =>
      'Save failed, please check storage directory settings';

  @override
  String get canvasSaveImage => 'Save Image';

  @override
  String get canvasSaveToFolder => 'Save to Folder...';

  @override
  String get mobileTabCanvas => 'Canvas';

  @override
  String get mobileTabChat => 'Chat';

  @override
  String get canvasUnseenLatestBanner =>
      'New image generated · Click to view latest';

  @override
  String get canvasOpenHistoryTooltip => 'Expand history';

  @override
  String get canvasEmptyTitle => 'No image on canvas';

  @override
  String get canvasEmptyDescription =>
      'Configure parameters on the left to generate images. History will be displayed as a vertical stream.';

  @override
  String get metadataBlindWatermarkContent => 'Blind Watermark Content';

  @override
  String get metadataBlindWatermarkNotFound => 'No blind watermark detected';

  @override
  String get metadataDialogTitle => 'Image Metadata Reader';

  @override
  String get metadataPromptTitle => 'Positive Prompt';

  @override
  String get metadataCopiedPrompt => 'Prompt copied to clipboard';

  @override
  String get metadataNegativePromptTitle => 'Negative Prompt';

  @override
  String get metadataCopiedNegativePrompt =>
      'Negative prompt copied to clipboard';

  @override
  String metadataDimensions(String width, String height) {
    return 'Dimensions: $width x $height';
  }

  @override
  String metadataNegativePrefix(String negative) {
    return 'Negative: $negative';
  }

  @override
  String get metadataParametersTitle => 'Generation Parameters';

  @override
  String get metadataParamUnknown => 'Unknown';

  @override
  String get metadataParamQualityPreset => 'Quality Tag Preset';

  @override
  String get metadataParamTransparentBg => 'Transparent Background';

  @override
  String get metadataParamEnabled => 'Enabled';

  @override
  String get metadataRawJsonTitle => 'Raw Metadata';

  @override
  String get metadataCopyRawTooltip => 'Copy raw text';

  @override
  String get metadataCopiedRaw => 'Raw metadata copied to clipboard';

  @override
  String get metadataExtractBlindWatermark => 'Extract Blind Watermark';

  @override
  String get metadataImportAsReference => 'Import as Reference';

  @override
  String get metadataImportedReference => 'Imported reference image';

  @override
  String get metadataApplyToWorkbench => 'Apply Selected Parameters';

  @override
  String get metadataImportSelection => 'Choose What to Apply';

  @override
  String get metadataImportSelectAll => 'Select All';

  @override
  String get metadataImportSelectNone => 'Deselect All';

  @override
  String get metadataImportQuality => 'Quality Tags & Preset';

  @override
  String dockAbortWithSteps(int current, int total) {
    return 'Abort Generation ($current/$total)';
  }

  @override
  String dockGenerateWithCost(int cost) {
    return 'Generate Image ($cost Anlas)';
  }

  @override
  String get dockFree => 'Free';

  @override
  String dockAnlasAmount(int amount) {
    return '$amount Anlas';
  }

  @override
  String get dockGenerateNeedPoints => 'Generate Image (Costs Anlas)';

  @override
  String get dockNoAccountInfo => 'Account info unavailable (Check API Key)';

  @override
  String get dockAiEditing => 'AI Editing...';

  @override
  String get dockInpainting => 'Inpainting...';

  @override
  String get dockRefreshTooltip => 'Refresh stamina and Anlas';

  @override
  String get dockSwitchApiKeyTooltip => 'Switch NovelAI Key';

  @override
  String get dockSwitchApiKeyTitle => 'Switch Account';

  @override
  String get dockRefreshAllAccountsTooltip =>
      'Refresh Anlas & stamina for all keys';

  @override
  String get dockManageApiKeys => 'Manage API Keys';

  @override
  String get dockApiKeyEmptyHint => 'No key configured';

  @override
  String get sidebarTabParameters => 'Parameters';

  @override
  String get sidebarTabInpaint => 'Inpaint';

  @override
  String get sidebarSettingsTooltip =>
      'Global settings (API Key / Storage / LLM)';

  @override
  String get sidebarCollapse => 'Collapse';

  @override
  String get sidebarCollapseTooltip => 'Collapse left sidebar';

  @override
  String get sidebarExpandTooltip => 'Expand left sidebar';

  @override
  String get promptResizeTooltip =>
      'Drag to resize height (double-click to reset)';

  @override
  String get studioClipboardImageDefaultName => 'clipboard_image.png';

  @override
  String get boardPastedImage => 'Image pasted to annotation board';

  @override
  String boardImportedReferenceNamed(String name) {
    return 'Imported reference image: $name';
  }

  @override
  String get boardAddedHistoryImage => 'Added history image as reference';

  @override
  String get boardDropInternalHint => 'Release mouse to place reference image';

  @override
  String get boardDropExternalHint =>
      'Release mouse to import external reference image';

  @override
  String get boardExitAnnotation => 'Exit Annotation';

  @override
  String get boardSendAllToAi => 'Send Notes';

  @override
  String get boardWireMissedTarget =>
      'No selection or pin hit, connection cancelled';

  @override
  String get boardToolPan => 'Pan';

  @override
  String get boardToolRect => 'Selection';

  @override
  String get boardToolPoint => 'Pin';

  @override
  String get boardToolAddNote => '+ Note';

  @override
  String get boardToolAddImage => '+ Reference';

  @override
  String boardToolPasteImage(String shortcut) {
    return 'Paste image ($shortcut)';
  }

  @override
  String get boardToolResetView => 'Reset View';

  @override
  String get boardImageCardMainTitle => 'Main';

  @override
  String boardImageCardRefTitle(int width, int height) {
    return 'Reference Image (${width}x$height)';
  }

  @override
  String get boardImageCardRemoveTooltip => 'Remove reference image card';

  @override
  String get boardImageResizeTooltip =>
      'Drag to resize image card (Hold Shift to lock aspect ratio)';

  @override
  String get boardAnnotationDeleteRect => 'Delete selection';

  @override
  String get boardAnnotationDeletePoint => 'Delete pin';

  @override
  String get boardAnnotationResizeRect => 'Drag to resize selection';

  @override
  String get boardAnnotationSelectTooltip => 'Click to select annotation';

  @override
  String get boardWireDragSourceTooltip =>
      'Drag to connect to selection or pin';

  @override
  String get boardNoteDisconnectTooltip => 'Disconnect wire';

  @override
  String get boardNoteDeleteTooltip => 'Delete note';

  @override
  String get boardNoteHint => 'Enter feedback or notes...';

  @override
  String get boardNoteResizeTooltip => 'Drag to resize note';

  @override
  String charPosCanvasTempBoard(int width, int height) {
    return 'Temporary Canvas · $width × $height';
  }

  @override
  String get posControlsDoneEditing => 'Done Editing';

  @override
  String get lightboxCloseTooltip => 'Close full size view';

  @override
  String get librarySearchHint => 'Search combo name, prompt, tags...';

  @override
  String get libraryDataManagement => 'Data Management';

  @override
  String get libraryExportJson => 'Export Library (JSON)';

  @override
  String get libraryImportJson => 'Import Library (JSON)';

  @override
  String get libraryManageButton => 'Manage';

  @override
  String get libraryNewCombo => 'New Prompt Combo';

  @override
  String get libraryExportCopied =>
      'Copied prompt library JSON to clipboard (local preview/reference image paths are omitted; use Cloud Sync for full image backup)';

  @override
  String libraryExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get libraryImportDialogTitle => 'Import Library JSON';

  @override
  String libraryImportSuccess(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count prompt combo entries',
      one: '1 prompt combo entry',
    );
    return 'Successfully imported $_temp0';
  }

  @override
  String libraryImportFailed(String error) {
    return 'Import failed, please check JSON format: $error';
  }

  @override
  String libraryApplyAsCharacter(String title) {
    return 'Added character card: $title';
  }

  @override
  String libraryApplyReplace(String title) {
    return 'Replaced workbench prompt: $title';
  }

  @override
  String libraryApplyAppendBoth(String title) {
    return 'Appended positive and negative prompts: $title';
  }

  @override
  String libraryApplyAppendPrompt(String title) {
    return 'Appended main prompt: $title';
  }

  @override
  String get libraryReturnToWorkbench => 'Return to Workbench';

  @override
  String libraryDeletedCombo(String title) {
    return 'Deleted prompt combo: $title';
  }

  @override
  String get libraryEmptyTitle => 'No entries in prompt library';

  @override
  String get libraryNoMatchingTitle => 'No matching prompt combos';

  @override
  String get libraryEmptyDescription =>
      'Click \"New Prompt Combo\" in the top right to add an entry';

  @override
  String get libraryNoMatchingDescription =>
      'Try changing search terms or category filters';

  @override
  String get libraryResetFilter => 'Reset filters';

  @override
  String libraryCardCopiedPrompt(String title) {
    return 'Copied prompt of \"$title\" to clipboard';
  }

  @override
  String get libraryMenuAppendToPrompt => 'Append to Workbench Prompt';

  @override
  String get libraryMenuReplacePrompt => 'Replace Workbench Prompt';

  @override
  String get libraryMenuAddAsCharacter => 'Add as Character Card';

  @override
  String get libraryMenuSendToAgent => 'Send to Assistant Input';

  @override
  String get libraryMenuApplyStyleReplace =>
      'Apply Style (Replace Affixes & Negative)';

  @override
  String get libraryMenuApplyStyleAppend => 'Append to Affixes & Negative';

  @override
  String get libraryMenuEdit => 'Edit';

  @override
  String get libraryCardApply => 'Apply to Workbench';

  @override
  String get libraryCardApplyStyle => 'Apply Style';

  @override
  String get libraryCardAddAsCharacterTooltip =>
      'Add as workbench character card';

  @override
  String get libraryCardAddCharacter => '+ Character';

  @override
  String get libraryEditCustomCategoryOption => 'Custom...';

  @override
  String get libraryEditAdoptedCanvasImage =>
      'Current canvas image set as preview';

  @override
  String get libraryEditCanvasNoImage => 'No generated image on canvas';

  @override
  String get libraryEditWorkspacePromptEmpty =>
      'Workbench main prompt is empty';

  @override
  String get libraryEditWorkspaceNegativeEmpty =>
      'Workbench negative prompt is empty';

  @override
  String get libraryEditTitleEmpty => 'Please enter a combo title';

  @override
  String get libraryEditPromptEmpty => 'Please enter main prompt content';

  @override
  String libraryEditUpdatedSuccess(String title) {
    return 'Updated prompt combo: $title';
  }

  @override
  String libraryEditCreatedSuccess(String title) {
    return 'Added prompt combo: $title';
  }

  @override
  String libraryEditSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get libraryEditDialogTitleEdit => 'Edit Prompt Combo';

  @override
  String get libraryEditFieldTitle => 'Title';

  @override
  String get libraryEditFieldTitleHint =>
      'e.g. Cyberpunk Catgirl / Anime Watercolor';

  @override
  String get libraryEditFieldCategory => 'Category';

  @override
  String get libraryEditFieldCustomCategoryHint =>
      'Enter custom category name (e.g. Lighting, Angle)';

  @override
  String get libraryEditFieldPrompt => 'Main Prompt';

  @override
  String get libraryEditFillFromPrompt => 'Fill from Workbench';

  @override
  String get libraryEditFieldPromptHint =>
      'Enter positive prompt (e.g. 1girl, hatsune miku, cybernetic...)';

  @override
  String get libraryEditFieldPrefix => 'Prefix';

  @override
  String get libraryEditFieldPrefixHint =>
      'Style/artist tags placed before main prompt (e.g. artist:..., watercolor style...)';

  @override
  String get libraryEditFieldSuffix => 'Suffix';

  @override
  String get libraryEditFieldSuffixHint =>
      'Style suffix placed after main prompt (e.g. very aesthetic, soft lighting...)';

  @override
  String get libraryEditFillAllStyleFromWorkbench =>
      'Fill Style from Workbench';

  @override
  String get libraryEditStyleContentEmpty =>
      'Please enter at least one of prefix, suffix, negative prompt, or model params & presets';

  @override
  String get libraryEditCharacterOnlyBadge => 'Character & Style';

  @override
  String get libraryEditFillFromNegative => 'Fill from Negative';

  @override
  String get libraryEditFieldNegativeHint =>
      'Character or style negative tags (e.g. worst quality, bad hands...)';

  @override
  String get libraryEditFieldTags => 'Search Tags';

  @override
  String get libraryEditFieldTagsHint =>
      'For quick filtering, separated by commas (e.g. miku, watercolor, cyber)';

  @override
  String get libraryEditSaveButton => 'Save Changes';

  @override
  String get libraryEditCreateButton => 'Create Prompt Combo';

  @override
  String get libraryEditPosterTitle => 'Set Preview Image';

  @override
  String get libraryEditPickLocalImage => 'Choose Local Image';

  @override
  String get libraryEditUseCanvasImage => 'Use Current Canvas Image';

  @override
  String get libraryEditRemovePreviewImage => 'Remove Preview Image';

  @override
  String tagAcAlias(String alias) {
    return 'Alias: $alias';
  }

  @override
  String get tagBrowserTitle => 'Danbooru Tag Browser';

  @override
  String get tagBrowserSearchHint =>
      'Search 140k+ Danbooru tags in English or Chinese...';

  @override
  String tagBrowserAddedTag(String tag) {
    return 'Added tag: $tag';
  }

  @override
  String tagBrowserAddedTagWithZh(String tag, String zh) {
    return 'Added tag: $tag ($zh)';
  }

  @override
  String get tagBrowserNoMatchingTitle => 'No matching tags found';

  @override
  String get chatModelNoVisionNotice =>
      'Current model does not support image input, please switch to a multimodal model first';

  @override
  String chatMaxAttachmentsNotice(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'At most $count images can be attached at a time',
      one: 'At most 1 image can be attached at a time',
    );
    return '$_temp0';
  }

  @override
  String get chatImageParseFailedNotice =>
      'Image parsing failed, please try another image';

  @override
  String chatMaxFileAttachmentsNotice(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'At most $count files can be attached at a time',
      one: 'At most 1 file can be attached at a time',
    );
    return '$_temp0';
  }

  @override
  String get chatAttachmentParseFailedNotice =>
      'Failed to parse attachment, please try another file';

  @override
  String get chatAttachmentUnsupportedNotice =>
      'Unsupported file format or file exceeds the 2 MB limit';

  @override
  String get chatModelNoVisionBeforeSendNotice =>
      'Current model does not support image input, please switch to a multimodal model before sending';

  @override
  String get chatInputHint => 'Message...';

  @override
  String get chatSendTooltip => 'Send (Enter)';

  @override
  String get chatSendingTooltip => 'Replying';

  @override
  String get chatThinkingEffortNone => 'None';

  @override
  String get chatThinkingEffortLow => 'Low';

  @override
  String get chatThinkingEffortMedium => 'Medium';

  @override
  String get chatThinkingEffortHigh => 'High';

  @override
  String get chatThinkingEffortXHigh => 'XHigh';

  @override
  String get chatThinkingEffortMax => 'Max';

  @override
  String get chatSessionUsageEmpty =>
      'No Token usage recorded for current session';

  @override
  String get chatSessionUsageTitle => 'Current session Token usage';

  @override
  String chatSessionUsageDetail(String input, String output, String total) {
    return 'Input $input · Output $output · Total $total';
  }

  @override
  String chatSessionUsageCacheRead(String cacheRead) {
    return ' · Cache read $cacheRead';
  }

  @override
  String chatSessionUsageCacheReadWithRate(String cacheRead, String rate) {
    return ' · Cache read $cacheRead ($rate%)';
  }

  @override
  String get chatToolNoOutput => '(No output)';

  @override
  String chatToolResultSummary(int count, String firstLine) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines · $firstLine',
      one: '1 line · $firstLine',
    );
    return '$_temp0';
  }

  @override
  String get chatThinkingProgress => 'Thinking...';

  @override
  String get chatConceiving => 'Working...';

  @override
  String get chatRemoveAttachmentTooltip => 'Remove attachment';

  @override
  String get chatAddAttachmentTooltip => 'Add attachment';

  @override
  String get rewindBackTooltip => 'Back to Chat (ESC)';

  @override
  String get rewindTitle => 'Rewind Chat';

  @override
  String get rewindEmptyTitle =>
      'No chat checkpoints available to rewind in current session';

  @override
  String get rewindBackAction => 'Back to Chat';

  @override
  String get rewindCurrentBadge => 'Current';

  @override
  String get rewindContinueHereAction => 'Continue here';

  @override
  String get rewindSwitchHereAction => 'Switch here';

  @override
  String get rewindEditPromptAction => 'Edit prompt';

  @override
  String get rewindReplyBranchLabel => 'Reply branch';

  @override
  String get rewindSelectNodeHint => 'Select a node to switch or edit';

  @override
  String rewindRestoreParamsHint(String time) {
    return 'Restores $time params';
  }

  @override
  String rewindImageAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count images',
      one: '1 image',
    );
    return '$_temp0';
  }

  @override
  String get sessionRenameTitle => 'Rename Session';

  @override
  String get sessionRenameHint => 'Enter a new session name...';

  @override
  String get sessionDeleteTitle => 'Delete Session';

  @override
  String sessionDateFormat(int month, int day, String time) {
    return '$month/$day $time';
  }

  @override
  String get sessionTitle => 'Session Management';

  @override
  String get sessionNew => 'New Session';

  @override
  String get sessionSearchHint => 'Search history sessions...';

  @override
  String get sessionNoMatchingTitle => 'No matching sessions found';

  @override
  String get sessionEmptyTitle => 'No session history recorded';

  @override
  String get sessionCurrentBadge => 'Current';

  @override
  String get sessionRenameAction => 'Rename';

  @override
  String get sessionFilterTooltip => 'Filter';

  @override
  String get sessionGroupYesterday => 'Yesterday';

  @override
  String get sessionGroupEarlier => 'Earlier';

  @override
  String get sessionFilterEmpty => 'Empty';

  @override
  String get sessionInvertSelection => 'Invert';

  @override
  String get askCardDefaultHeader => 'Question for User';

  @override
  String get askCardSubmit => 'Submit Answer';

  @override
  String get askCardCustomInputHint => 'Enter custom answer...';

  @override
  String get askCardNextQuestion => 'Next';

  @override
  String get askCardPrevQuestionTooltip => 'Previous question';

  @override
  String get askCardNextQuestionTooltip => 'Next question';

  @override
  String get askCardNoticeAction => 'View';

  @override
  String get askCardNoticeQuestionTitle => 'AI Waiting for Reply';

  @override
  String get askCardNoticePaymentTitle => 'Anlas Approval Needed';

  @override
  String get chatThinkingProcess => 'Thinking Process';

  @override
  String get canvasBadgeUnsaved => 'Unsaved';

  @override
  String get canvasBadgeUpscale => 'Upscaled';

  @override
  String get canvasBadgeInpaint => 'Inpainted';

  @override
  String get canvasBadgeAiEdit => 'AI Edited';

  @override
  String get canvasBadgeImported => 'Imported';

  @override
  String get tagCatGeneral => 'General';

  @override
  String get tagCatArtist => 'Artist';

  @override
  String get tagCatCopyright => 'Copyright';

  @override
  String get tagCatCharacter => 'Character';

  @override
  String get tagCatMeta => 'Meta';

  @override
  String get llmProtocolOpenAiChat => 'OpenAI-compatible (/chat/completions)';

  @override
  String get llmProtocolOpenAiResponses => 'OpenAI Responses (/responses)';

  @override
  String get llmProtocolAnthropicMessages => 'Anthropic Messages (/messages)';

  @override
  String get llmProtocolGoogleInteractions =>
      'Google Interactions (/interactions)';

  @override
  String get llmProtocolOpenAiImages =>
      'Image Generation (/images/generations)';

  @override
  String get thinkingFormatAuto => 'Auto (detect by endpoint)';

  @override
  String get thinkingFormatOpenai => 'OpenAI (reasoning_effort)';

  @override
  String get thinkingFormatDeepseek => 'DeepSeek (thinking)';

  @override
  String get thinkingFormatQwen => 'Qwen (enable_thinking)';

  @override
  String get thinkingFormatQwenChatTemplate => 'Qwen Chat Template';

  @override
  String get thinkingFormatZai => 'Z.ai (thinking + clear_thinking)';

  @override
  String get thinkingFormatOpenrouter => 'OpenRouter (reasoning.effort)';

  @override
  String get thinkingFormatTogether => 'Together (reasoning.enabled)';

  @override
  String get libraryCatCharacter => 'Character';

  @override
  String get libraryCatStyle => 'Style';

  @override
  String get libraryCatAttire => 'Attire';

  @override
  String get libraryCatComposition => 'Composition';

  @override
  String get libraryCatEnvironment => 'Environment';

  @override
  String get libraryCatEffect => 'Effects';

  @override
  String get libraryCatOther => 'Other';

  @override
  String get vmGenDoneUnsaved =>
      'Generation complete (unsaved, click save at the canvas bottom-right)';

  @override
  String vmGenDoneSavedTo(String path) {
    return 'Generation complete, saved to $path';
  }

  @override
  String get vmGenLocalPath => 'local storage';

  @override
  String get vmGenNoSaveDir =>
      'No local storage directory set. Configure the save path in Settings first.';

  @override
  String get vmGenSaveFailedNoTarget =>
      'Failed to save image: image not found or storage directory not writable.';

  @override
  String vmGenSavedTo(String path) {
    return 'Saved to $path';
  }

  @override
  String vmGenSaveFailed(String error) {
    return 'Failed to save image: $error';
  }

  @override
  String get vmGenAborted => 'Generation aborted';

  @override
  String get vmGenEmptyPrompt =>
      'Prompt cannot be empty. Enter a description on the left panel or in the chat first.';

  @override
  String get vmGenNoApiKey =>
      'NovelAI API Key not configured. Open Settings at the top-right.';

  @override
  String vmGenRequesting(int width, int height, int steps) {
    return 'Requesting NovelAI generation (${width}x$height, $steps steps)...';
  }

  @override
  String vmGenFailed(String error) {
    return 'Generation failed: $error';
  }

  @override
  String get vmUpscaleNoImage => 'No image on the canvas to upscale.';

  @override
  String get vmUpscaleNoApiKey => 'NovelAI API Key not configured.';

  @override
  String get vmUpscaleRunning => 'Upscaling image...';

  @override
  String vmUpscaleDoneUnsaved(int width, int height) {
    return 'Upscale complete (${width}x$height, unsaved)';
  }

  @override
  String vmUpscaleDone(int width, int height) {
    return 'Upscale complete (${width}x$height)';
  }

  @override
  String vmUpscaleFailed(String error) {
    return 'Upscale failed: $error';
  }

  @override
  String get vmChatSlashNoImage =>
      'This command does not support attachments. Send a normal message or include a prompt with /skill.';

  @override
  String get vmChatSlashBusy => 'This command is unavailable while generating.';

  @override
  String vmChatSlashFailed(String error) {
    return 'Command failed: $error';
  }

  @override
  String vmChatRetryNotice(int attempt, int max, String reason, String retry) {
    return 'Transient failure, auto-retrying ($attempt/$max): $reason · $retry';
  }

  @override
  String vmChatRetryDelayed(int seconds) {
    return 'retrying in ${seconds}s';
  }

  @override
  String get vmChatRetrySoon => 'retrying now';

  @override
  String vmChatRetryUnlimitedNotice(int attempt, String reason, String retry) {
    return 'Retrying until success (#$attempt): $reason · $retry';
  }

  @override
  String get chatRetryNowButton => 'Retry now';

  @override
  String vmChatCompacted(int before, int after) {
    return 'Context auto-compacted ($before → $after tokens). Earlier messages were replaced with a summary.';
  }

  @override
  String vmChatError(String error) {
    return 'Chat error: $error';
  }

  @override
  String get vmChatProviderNotConfigured =>
      'No LLM provider is configured. Add a provider and API key in Settings.';

  @override
  String get vmChatApiKeyMissing =>
      'The current LLM provider has no API key. Add it in Settings.';

  @override
  String get vmChatContextWindowInsufficient =>
      'The context is still over the model\'s safe window after compaction. Release old replies, compact manually, or switch to a model with a larger context window.';

  @override
  String get vmChatModelRequestFailed =>
      'The model request failed. Check the provider and model settings, then try again.';

  @override
  String get vmChatForceAborted => 'Current generation force-terminated';

  @override
  String get vmCostNoOpusQuota => 'Current account has no Opus free quota';

  @override
  String vmCostEstimate(int cost) {
    return 'Estimated cost: $cost Anlas';
  }

  @override
  String get vmCostWillCost => 'Will consume Anlas';

  @override
  String get vmCostTitle => 'Anlas Cost Request';

  @override
  String vmCostGenQuestion(String reasons, String cost) {
    return 'Generation parameters ($reasons) $cost. Confirm generation?';
  }

  @override
  String get vmCostGenConfirm => 'Confirm Generation';

  @override
  String get vmCostGenConfirmDesc =>
      'Generate with current parameters and deduct Anlas';

  @override
  String get vmCostGenCancel => 'Cancel Generation';

  @override
  String get vmCostGenCancelDesc =>
      'Cancel this generation and adjust parameters into the free range';

  @override
  String vmCostUpscaleQuestion(int width, int height, int cost) {
    return 'Upscale the ${width}x$height input image via official upscaling. Estimated cost: $cost Anlas. Confirm?';
  }

  @override
  String get vmCostUpscaleConfirm => 'Confirm Upscale';

  @override
  String get vmCostUpscaleConfirmDesc =>
      'Run official upscaling and deduct Anlas';

  @override
  String get vmCostUpscaleCancel => 'Cancel Upscale';

  @override
  String get vmCostUpscaleCancelDesc => 'Cancel this upscale operation';

  @override
  String get vmInpaintConverted => 'Annotation converted to inpaint selection';

  @override
  String vmInpaintSentToBoard(String path) {
    return 'Sent to inpaint canvas: $path';
  }

  @override
  String get vmInpaintNoImage =>
      'No base image to inpaint. Select or generate an image first.';

  @override
  String get vmInpaintNoMask =>
      'Select or paint the region to inpaint on the canvas first.';

  @override
  String get vmInpaintNoApiKey =>
      'NovelAI API Key not configured. Enter the token in Settings.';

  @override
  String get vmInpaintRunning => 'Inpainting...';

  @override
  String get vmInpaintDone => 'Inpaint complete';

  @override
  String vmInpaintFailed(String error) {
    return 'Inpaint failed: $error';
  }

  @override
  String get vmAiEditNoImage =>
      'No base image to edit. Select or generate an image first.';

  @override
  String get vmAiEditNoModel =>
      'No AI Edit model configured. Select a provider and image model in Settings → Models.';

  @override
  String vmAiEditNoKey(String provider) {
    return 'Image model provider \"$provider\" has no API key configured. Add it in Settings first.';
  }

  @override
  String get vmAiEditEmptyPrompt =>
      'Enter an AI Edit instruction first (disable \"Reuse main prompt as instruction\" on the Inpaint page to enter a custom one).';

  @override
  String get vmAiEditRunning => 'Running AI Edit...';

  @override
  String get vmAiEditDone => 'AI Edit complete';

  @override
  String vmAiEditDoneLayers(int count) {
    return 'AI Edit complete: $count layer(s) generated';
  }

  @override
  String vmAiEditDoneSvg(int count) {
    return 'AI Edit complete: $count SVG file(s) exported';
  }

  @override
  String vmAiEditDoneLayersAndSvg(int layers, int svgs) {
    return 'AI Edit complete: $layers layer(s) and $svgs SVG file(s) exported';
  }

  @override
  String vmAiEditFailed(String error) {
    return 'AI Edit failed: $error';
  }

  @override
  String vmSessionSwitched(String title) {
    return 'Switched session: $title';
  }

  @override
  String get vmSessionCreated => 'New session created';

  @override
  String get vmSessionDeleted => 'Session deleted';

  @override
  String get vmRewindChatAndParams =>
      'Rewound to that turn. Later chat was kept as a branch and parameters reverted.';

  @override
  String get vmRewindChatOnly =>
      'Rewound to that turn. Later chat was kept as a branch.';

  @override
  String get vmRewindToInput =>
      'That message is back in the input. Later chat was kept as a branch. Nothing was sent.';

  @override
  String get vmRewindToInputWithParams =>
      'That message is back in the input. Later chat was kept as a branch and parameters reverted. Nothing was sent.';

  @override
  String get vmRewindUndone => 'Rewind undone; restored previous chat';

  @override
  String get vmHistoryDeleted => 'Image deleted from history';

  @override
  String get vmHistoryCleared => 'History cleared';

  @override
  String get vmMetadataApplied => 'Image metadata applied to workbench';

  @override
  String get vmNewCharacterName => 'New Character';

  @override
  String get slashHelpHeader => 'Slash command reference:';

  @override
  String get slashCatAgent => 'Agent';

  @override
  String get slashCatSession => 'Chat';

  @override
  String get slashCatStudio => 'Studio';

  @override
  String get slashDescHelp => 'Command help';

  @override
  String get slashDescParams => 'Current params';

  @override
  String get slashDescPreset => 'Switch preset';

  @override
  String get slashDescSkill => 'Load skill';

  @override
  String get slashDescModel => 'Switch model';

  @override
  String get slashDescThink => 'Thinking effort';

  @override
  String get slashDescSys => 'System instruction';

  @override
  String get slashDescNote => 'Session notes';

  @override
  String get slashDescNai => 'Generate image';

  @override
  String get slashDescSize => 'Canvas size';

  @override
  String get slashDescUpscale => 'Upscale image';

  @override
  String get slashDescAccount => 'Account quota';

  @override
  String get slashDescCompact => 'Compact context';

  @override
  String get slashDescNew => 'New session';

  @override
  String get slashDescUndo => 'Undo last turn';

  @override
  String get slashDescRetry => 'Retry last turn';

  @override
  String get slashDescRewind => 'Rewind history';

  @override
  String get slashDescRename => 'Rename session';

  @override
  String get slashDescSession => 'Reference session';

  @override
  String get slashDescSessions => 'Sessions';

  @override
  String get slashDescExport => 'Export';

  @override
  String get slashArgsSkill => '<skill>';

  @override
  String get slashArgsModel => '<model>';

  @override
  String get slashArgsThink => '<level>';

  @override
  String get slashArgsPreset => '<preset>';

  @override
  String get slashArgsSession => '<session>';

  @override
  String get slashArgsPrompt => '[prompt]';

  @override
  String get slashArgsTitle => '[title]';

  @override
  String get slashArgsNewTitle => '<title>';

  @override
  String get slashArgsInstruction => '<instruction>';

  @override
  String get slashArgsNote => '[note]';

  @override
  String get slashArgsSize => '<size>';

  @override
  String get slashArgsUpscale => '[nai|rtx]';

  @override
  String get slashSysUsage =>
      'Usage: /sys <system instruction> (applies next turn without invalidating prior cache)';

  @override
  String get slashSysActiveIntro => 'Active system instructions:';

  @override
  String get chatSystemInstructionLabel => 'System instruction';

  @override
  String get slashPresetListIntro => 'Available presets:';

  @override
  String get slashPresetUsage => 'Usage: /preset <preset name or ID> [message]';

  @override
  String slashPresetSwitched(String name) {
    return 'Switched preset: $name';
  }

  @override
  String slashPresetNotFound(String query) {
    return 'Preset \"$query\" not found. Type /preset to list available presets.';
  }

  @override
  String get slashModelListIntro => 'Available models:';

  @override
  String get slashModelUsage => 'Usage: /model <model name or ID> [message]';

  @override
  String slashModelSwitched(String name) {
    return 'Switched model: $name';
  }

  @override
  String slashModelNotFound(String query) {
    return 'Model \"$query\" not found. Type /model to list available models.';
  }

  @override
  String get slashThinkUnsupported =>
      'The active model does not support thinking effort.';

  @override
  String slashThinkListIntro(String levels, String current) {
    return 'Supported thinking levels: $levels (current: $current)';
  }

  @override
  String slashThinkSwitched(String level) {
    return 'Thinking effort set to: $level';
  }

  @override
  String slashThinkInvalid(String query, String levels) {
    return 'Invalid thinking level \"$query\". Supported: $levels';
  }

  @override
  String get slashSkillListIntro => 'Available skills:';

  @override
  String get slashSkillUsage => 'Usage: /skill <skill name or ID> [message]';

  @override
  String slashSkillApplied(String name) {
    return 'Skill loaded: $name';
  }

  @override
  String get slashSkillMountedChipLabel => 'Skill';

  @override
  String get slashSkillChipRemoveTooltip => 'Remove skill';

  @override
  String slashSkillSendDefaultPrompt(String names) {
    return 'Apply skill(s) \"$names\" to the current task.';
  }

  @override
  String slashSkillNotFound(String query) {
    return 'Skill \"$query\" not found. Type /skill to list available skills.';
  }

  @override
  String get slashNoteEmpty =>
      'No session notes yet. Use /note <text> to pin a note across compaction.';

  @override
  String slashNoteListIntro(int count) {
    return 'Session notes ($count):';
  }

  @override
  String get slashNoteUsage =>
      'Usage: /note <text> | /note del <id> | /note clear';

  @override
  String slashNoteAdded(int id) {
    return 'Added session note #$id';
  }

  @override
  String slashNoteDeleted(int id) {
    return 'Deleted session note #$id';
  }

  @override
  String slashNoteNotFound(int id) {
    return 'Note #$id not found.';
  }

  @override
  String get slashNoteCleared => 'Cleared all session notes.';

  @override
  String get slashRetryNothing => 'No incomplete turn to retry.';

  @override
  String get slashCompactNoProvider =>
      'No LLM provider configured; cannot compact the context.';

  @override
  String get slashCompactEmpty =>
      'The conversation is empty; nothing to compact.';

  @override
  String get slashCompactRunning => 'Compacting conversation context...';

  @override
  String get slashCompactNothing =>
      'Nothing to compact (needs at least two chat turns), or summary generation failed.';

  @override
  String slashCompactDone(int before, int after, String summary) {
    return 'Context compacted ($before → $after tokens). Earlier messages were replaced by the summary below; originals are kept in the chat stream and session log:\n\n$summary';
  }

  @override
  String get slashNewNoTitle => 'New session created.';

  @override
  String slashNewWithTitle(String title) {
    return 'New session created: $title';
  }

  @override
  String get slashUndoNothing => 'No user message to undo.';

  @override
  String get slashRenameUsage => 'Usage: /rename <new title>';

  @override
  String get slashRenameNoSession => 'No active session to rename.';

  @override
  String slashRenamed(String title) {
    return 'Session renamed to \"$title\"';
  }

  @override
  String get slashSessionListIntro => 'Available historical sessions:';

  @override
  String get slashSessionUsage =>
      'Usage: /session <session title or ID> [message]';

  @override
  String get slashSessionEmpty => 'No other historical sessions available.';

  @override
  String slashSessionNotFound(String query) {
    return 'Session \"$query\" not found.';
  }

  @override
  String slashSessionAttached(String title) {
    return 'Session access granted: $title';
  }

  @override
  String get slashSessionChipLabel => 'Session';

  @override
  String get slashSessionChipRemoveTooltip => 'Remove session reference';

  @override
  String slashSessionSendDefaultPrompt(String titles) {
    return 'Review the referenced session(s) \"$titles\" and summarize the key points.';
  }

  @override
  String slashSessionMsgCount(int count) {
    return '$count msgs';
  }

  @override
  String slashSizeSwitched(int width, int height) {
    return 'Canvas size set to $width×$height';
  }

  @override
  String slashSizeInvalid(String query) {
    return 'Invalid size \"$query\". Use portrait/landscape/square/wallpaper or WxH (e.g. 832x1216).';
  }

  @override
  String get slashSizePortrait => 'Portrait';

  @override
  String get slashSizeLandscape => 'Landscape';

  @override
  String get slashSizeSquare => 'Square';

  @override
  String get slashSizeLargePortrait => 'Large Portrait';

  @override
  String get slashSizeLargeLandscape => 'Large Landscape';

  @override
  String get slashSizeWallpaper => 'Wallpaper';

  @override
  String get slashSizeFreeBadge => 'Opus Free';

  @override
  String get slashAccountTitle => 'NovelAI account status:';

  @override
  String slashAccountTier(String tier) {
    return '• Subscription tier: $tier';
  }

  @override
  String slashAccountStamina(String percent) {
    return '• V5 stamina pool: $percent%';
  }

  @override
  String slashAccountAnlas(int total, int fixed, int purchased) {
    return '• Available Anlas: $total (gifted: $fixed, purchased: $purchased)';
  }

  @override
  String get slashAccountQuotaExhausted =>
      '• V5 stamina exhausted; generation will consume Anlas at standard price';

  @override
  String get slashAccountFailed =>
      'Failed to query account info. Check the API Key settings.';

  @override
  String get slashUpscaleDone => 'Upscale complete';

  @override
  String get slashUpscaleNaiLabel => 'NovelAI Upscale';

  @override
  String get slashUpscaleRtxLabel => 'RTX Local Upscale';

  @override
  String get slashUpscaleRtxUnavailable =>
      'Local RTX upscale is unavailable on this device.';

  @override
  String get slashUpscaleNoImage => 'No image selected to upscale.';

  @override
  String get slashNaiUsage =>
      'Usage: /nai [flags] <prompt> (run /nai alone to reuse workbench prompt)';

  @override
  String slashNaiDone(String path, int width, int height, int seed) {
    return 'Image generated: $path\nSize: ${width}x$height, seed: $seed';
  }

  @override
  String get slashNaiDoneFallback => 'done';

  @override
  String get slashPanelEmpty => 'No matching commands';

  @override
  String get vmSlashParamsTitle => 'Workbench generation parameters:';

  @override
  String get promptTokenEstimated => '~';

  @override
  String get promptTokenEstimatedTooltip =>
      'V3 uses an approximate estimate, for reference only';

  @override
  String get promptTokenBreakdownPrompt => 'Prompt';

  @override
  String get promptTokenBreakdownFixedAffixes => 'Fixed affixes';

  @override
  String get promptTokenBreakdownCharacters => 'Characters';

  @override
  String get promptTokenBreakdownNegativePrompt => 'Negative prompt';

  @override
  String get promptTokenBreakdownCharacterNegatives => 'Character negatives';

  @override
  String get promptTokenFeatureLimited =>
      'Over the text rendering support limit; text rendering is limited';

  @override
  String get promptTokenOverLimit =>
      'Over the model token limit; excess tokens will be truncated';

  @override
  String get vmComfyPushing => 'Pushing parameters to ComfyUI...';

  @override
  String vmComfyBridgeUnreachable(String error) {
    return 'Cannot reach the ComfyUI Bridge: $error';
  }

  @override
  String get vmComfyNoPromptPanel =>
      'No Prompt Panel node found in the ComfyUI workflow; add one on the canvas first';

  @override
  String get vmComfyQueued => 'Queued, waiting for ComfyUI to finish...';

  @override
  String get vmComfyWaitTimeout =>
      'Timed out waiting for an image: keep the ComfyUI browser canvas open (queueing needs the frontend online) and make sure the workflow has an AI Image Output node';

  @override
  String vmComfyFailed(String error) {
    return 'ComfyUI generation failed: $error';
  }

  @override
  String get comfyStatusConnected => 'ComfyUI connected';

  @override
  String get comfyStatusConnecting => 'Connecting to ComfyUI...';

  @override
  String get comfyStatusDisconnected => 'ComfyUI disconnected';

  @override
  String comfyBridgeNodeSummary(int prompts, int resolutions, int params) {
    return 'Prompt panels $prompts · Resolutions $resolutions · Params panels $params';
  }

  @override
  String get comfyBackendNovelAI => 'NovelAI';

  @override
  String get comfyBackendComfyUI => 'ComfyUI';

  @override
  String get comfyBridgeNoPanelHint =>
      'The workflow has no Prompt Panel node; install the PromptToolkit plugin, add its nodes on the ComfyUI canvas, and keep the browser canvas open';

  @override
  String get comfySchedulerLabel => 'Scheduler';

  @override
  String get comfyFollowWorkflow => 'Follow workflow';

  @override
  String get comfyOptionsPendingHint =>
      'Connect to ComfyUI to fetch the available samplers and schedulers';

  @override
  String get settingsComfyEnabledTitle => 'Enable ComfyUI mode';

  @override
  String get settingsComfyBaseUrlTitle => 'Server address';

  @override
  String get settingsComfyBaseUrlHint => 'http://192.168.1.20:8188';

  @override
  String get settingsComfyNodeIdsTitle => 'Target node IDs (optional)';

  @override
  String get settingsComfyPromptNodeHint => 'Prompt Panel node ID';

  @override
  String get settingsComfyResolutionNodeHint => 'Resolution Master node ID';

  @override
  String get settingsComfyParamsNodeHint => 'Params Panel node ID';

  @override
  String get settingsCacheModeAuto => 'Automatic';

  @override
  String get settingsCacheModeOff => 'No cache control';

  @override
  String get settingsCacheAffinity => 'Session affinity headers';

  @override
  String get settingsCachePolicy => 'Prompt cache';

  @override
  String get settingsCacheTierStandard => 'Standard (Default)';

  @override
  String get settingsCacheTierLong => 'Extended (1h / 24h)';

  @override
  String get settingsCacheAdvanced => 'Advanced cache compatibility';

  @override
  String get settingsCacheFormatOverride => 'Cache format override';

  @override
  String get chatQueueFollowUpTooltip =>
      'Send after current reply finishes (Enter)';

  @override
  String get chatQueuePromoteTooltip => 'Send right after next tool call';

  @override
  String get chatQueueSteerPendingBadge => 'Next tool';

  @override
  String get chatQueueRemoveTooltip => 'Remove from queue';

  @override
  String chatQueueImageSummary(int count) {
    return '$count image(s)';
  }

  @override
  String chatQueueFileSummary(int count) {
    return '$count file(s)';
  }

  @override
  String get cacheUsageUnreported => 'Not reported';

  @override
  String get cacheUsagePartial => 'Partially reported';

  @override
  String get cacheUsageInputUncached => 'Input (uncached)';

  @override
  String get windowMinimize => 'Minimize';

  @override
  String get windowRestore => 'Restore Down';

  @override
  String get windowMaximize => 'Maximize';

  @override
  String get settingsTabModels => 'Models';

  @override
  String get settingsTabBill => 'Bill';

  @override
  String get bootLoadFailedTitle => 'Failed to load startup configuration';

  @override
  String get bootLoadFailedHint =>
      'The image storage directory is unavailable. Check storage permissions and free space, then retry.';

  @override
  String get bootRetry => 'Retry';

  @override
  String get bootGrantPermission => 'Grant storage permission';

  @override
  String get bootOpenSettings => 'Open app settings';

  @override
  String get bootContinueAnyway => 'Continue anyway (temporary memory)';

  @override
  String get bootStorageFallbackBanner =>
      'Image storage directory unavailable; running in temporary memory mode. Check permissions or free space.';

  @override
  String get settingsAutoCompaction => 'Automatic compaction';

  @override
  String get settingsBackgroundCompaction => 'Background compaction';

  @override
  String get settingsCompactionProvider => 'Compaction provider';

  @override
  String get settingsCompactionModel => 'Compaction model';

  @override
  String get settingsFollowMainModel => 'Use main model';

  @override
  String get commonSearchHint => 'Search…';

  @override
  String get commonClearInput => 'Clear input';

  @override
  String get commonCopied => 'Copied';

  @override
  String get commonClickToCopy => 'Click to copy';

  @override
  String get commonRequiredInput => 'Enter a value';

  @override
  String get commonInputHint => 'Enter a value…';

  @override
  String get commonDropImage => 'Drop image to import';

  @override
  String get commonUnrecognizedOption => 'Unrecognized';

  @override
  String get commonNoMatchingOptions => 'No matching options';

  @override
  String get commonResizeWidth =>
      'Drag to resize width (double-click to reset)';

  @override
  String get commonAll => 'All';

  @override
  String get commonDefault => 'Default';

  @override
  String get commonCustom => 'Custom';

  @override
  String get commonAuto => 'Auto';

  @override
  String get commonOff => 'Off';

  @override
  String get commonReset => 'Reset';

  @override
  String get commonNew => 'New';

  @override
  String get commonBack => 'Back';

  @override
  String get commonDownload => 'Download';

  @override
  String get commonConnected => 'Connected';

  @override
  String get commonNotConfigured => 'Not Configured';

  @override
  String get promptsTransparentBackground => 'Transparent background';

  @override
  String get promptsQualityTags => 'Quality Tags';

  @override
  String get skillFileUnreadable => 'Cannot read the selected file.';

  @override
  String get promptsPositiveTitle => 'Prompt';

  @override
  String get promptsNegativeTitle => 'Undesired Content';

  @override
  String get promptsPrefixBadge => 'PREFIX';

  @override
  String get promptsSuffixBadge => 'SUFFIX';

  @override
  String get presetLevelStandard => 'Standard';

  @override
  String get presetLevelLight => 'Light';

  @override
  String get presetLevelHeavy => 'Heavy';

  @override
  String get presetLevelHuman => 'Human';

  @override
  String get presetLevelNone => 'None';

  @override
  String get tagGroupQuality => 'Quality';

  @override
  String get tagGroupAesthetic => 'Aesthetics';

  @override
  String get tagGroupComplexity => 'Complexity';

  @override
  String get tagGroupYear => 'Year';

  @override
  String get tagGroupDataset => 'Dataset';

  @override
  String get tagGroupAlpha => 'Transparency';

  @override
  String get tagGroupRenamed => 'Renamed tags';

  @override
  String get tagGroupOther => 'Other';

  @override
  String get tagGroupQualityAesthetics => 'Quality and aesthetics';

  @override
  String get tagGroupCameraComposition => 'Camera and composition';

  @override
  String get tagGroupLighting => 'Lighting and atmosphere';

  @override
  String get tagGroupExpression => 'Expressions';

  @override
  String get tagGroupHair => 'Hair';

  @override
  String get tagGroupClothing => 'Clothing';

  @override
  String get tagGroupPose => 'Actions and poses';

  @override
  String get tagGroupBackground => 'Backgrounds';

  @override
  String get presetImportButton => 'Import presets';

  @override
  String get presetExportButton => 'Export preset';

  @override
  String get presetImportInvalidJson =>
      'Choose a valid JSON file containing a preset object or an array of presets.';

  @override
  String presetImportInvalidField(String field) {
    return 'Preset field $field is missing or invalid. Permission lists must be explicit; empty arrays are allowed.';
  }

  @override
  String presetImportUnknownTool(String field) {
    return 'Unknown tool $field. Import that tool first or check the file.';
  }

  @override
  String presetImportUnknownParameter(String field) {
    return 'Unknown parameter permission $field. Check the file.';
  }

  @override
  String presetTransferFailed(String error) {
    return 'Could not import or export preset: $error';
  }

  @override
  String presetImportedDraft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $count presets',
      one: 'Added 1 preset',
    );
    return '$_temp0. Save to keep them or Cancel to discard. The active preset has not changed.';
  }

  @override
  String get skillErrorPackageTooLarge =>
      'Skill packages must not exceed 32 MiB.';

  @override
  String get skillErrorInstructionsTooLarge =>
      'SKILL.md must not exceed 256 KiB.';

  @override
  String get skillErrorFileType => 'Choose a .zip, .skill or .md file.';

  @override
  String get skillErrorTooManyEntries =>
      'The skill package contains too many entries.';

  @override
  String get skillErrorSpecialFile =>
      'Links and special files are not allowed in skill packages.';

  @override
  String skillErrorDuplicatePath(String detail) {
    return 'Duplicate path in skill package: $detail';
  }

  @override
  String get skillErrorSizeLimit =>
      'Skill package limits: 8 MiB per file, 32 MiB total, 512 files.';

  @override
  String get skillErrorEncrypted =>
      'Encrypted or damaged skill packages are not supported.';

  @override
  String get skillErrorMissingData =>
      'File data is missing from the skill package.';

  @override
  String get skillErrorCompression =>
      'Skill packages support only ZIP Store or Deflate compression.';

  @override
  String get skillErrorChecksum =>
      'Skill package length or CRC verification failed.';

  @override
  String get skillErrorInvalidZip =>
      'Cannot read the ZIP skill package. Check that the file is complete.';

  @override
  String get skillErrorDirectory =>
      'Choose a regular skill folder, not a link.';

  @override
  String get skillErrorLinkFile =>
      'Linked files are not allowed in skill packages.';

  @override
  String get skillErrorPathEscape => 'The path is outside the skill package.';

  @override
  String get skillErrorPackageLimit =>
      'Skill packages must not exceed 32 MiB or 512 files.';

  @override
  String get skillErrorSpecialEntry =>
      'Special files are not allowed in skill packages.';

  @override
  String get skillErrorOneEntry =>
      'Choose a folder or archive containing exactly one SKILL.md. Import multiple skills separately.';

  @override
  String get skillErrorInvalidId =>
      'Skill IDs must contain 1–64 lowercase letters, digits or hyphens, without a leading or trailing hyphen.';

  @override
  String get skillErrorDescription =>
      'A skill description must contain 1–1024 characters.';

  @override
  String skillErrorDuplicateFile(String detail) {
    return 'Duplicate skill file: $detail';
  }

  @override
  String get skillErrorFileLimit =>
      'The skill package exceeds the file size or count limit.';

  @override
  String get skillErrorTreeConflict =>
      'File and folder paths conflict in the skill package.';

  @override
  String get skillErrorRelativePath =>
      'Invalid relative path in the skill package.';

  @override
  String get skillErrorPathDepth =>
      'The skill package has too many nested folders.';

  @override
  String skillErrorUnsafePath(String detail) {
    return 'Unsafe skill package path: $detail';
  }

  @override
  String get skillErrorStorageId => 'Invalid skill storage identifier.';

  @override
  String get skillErrorMissingPackage =>
      'Skill package files are missing. Import the package again.';

  @override
  String get skillErrorMissingResource =>
      'The resource was not found in this skill package.';

  @override
  String get skillErrorReadLink =>
      'Links inside skill packages cannot be read.';

  @override
  String get skillErrorResourceEscape =>
      'The resource path is outside the skill package.';

  @override
  String get skillErrorReadSize =>
      'The file exceeds the skill package size limit.';

  @override
  String get skillErrorUnpackedSize =>
      'The extracted file exceeds the size limit.';

  @override
  String get skillErrorYamlDelimiter =>
      'The SKILL.md YAML header is missing its closing delimiter.';

  @override
  String skillErrorYamlInvalid(String detail) {
    return 'Invalid SKILL.md YAML: $detail';
  }

  @override
  String get skillErrorYamlMapping =>
      'The SKILL.md YAML header must be a key-value mapping.';

  @override
  String get skillErrorYamlDepth =>
      'The SKILL.md YAML has too much nesting or too many fields.';

  @override
  String get skillErrorYamlKeys => 'YAML field names must be strings.';

  @override
  String get skillErrorYamlValue => 'Unsupported YAML value.';

  @override
  String skillErrorYamlString(String detail) {
    return 'The SKILL.md field $detail must be a string.';
  }

  @override
  String get skillErrorYamlBoolean =>
      'disable-model-invocation must be a boolean.';

  @override
  String get promptsUcPreset => 'UC Preset';

  @override
  String get referenceImageBadge => 'REF';

  @override
  String get toolFallbackName => 'Tool';

  @override
  String get chatCopyMessageTooltip => 'Copy message';

  @override
  String get chatEditAndRewindTooltip => 'Edit & rewind following messages';

  @override
  String get chatRewindToHereTooltip => 'Rewind to this reply';

  @override
  String get vmBranchSwitched => 'Switched to this version';

  @override
  String get vmSessionForked => 'Forked into a new session';

  @override
  String chatBranchVersionLabel(int index, int count) {
    return '$index/$count';
  }

  @override
  String get chatBranchVersionsTooltip => 'Other versions';

  @override
  String get chatBranchPrevTooltip => 'Previous version';

  @override
  String get chatBranchNextTooltip => 'Next version';

  @override
  String get chatForkSessionTooltip => 'Fork into a new session from here';

  @override
  String chatRewindUndoToastTurns(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Rewound; $count later turns kept as a branch',
      one: 'Rewound; 1 later turn kept as a branch',
    );
    return '$_temp0';
  }

  @override
  String get chatRewindUndoToastInput =>
      'Returned to input; original kept as a branch';

  @override
  String get chatRewindUndoToastGeneric =>
      'Rewound; previous chat kept as a branch';

  @override
  String chatContinuationBranchTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count continuation branches',
      one: '1 continuation branch',
    );
    return '$_temp0';
  }

  @override
  String get chatContinuationBranchRestore => 'Restore';

  @override
  String chatContinuationTurnsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count turns',
      one: '1 turn',
    );
    return '$_temp0';
  }

  @override
  String chatContinuationMessagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count msgs',
      one: '1 msg',
    );
    return '$_temp0';
  }

  @override
  String get chatScrollToBottomTooltip => 'Scroll to bottom';

  @override
  String get settingsFrameRateLimit => 'Frame Rate Limit';

  @override
  String get frameRateUnlimited => 'Uncapped (Display)';

  @override
  String frameRateFpsOption(int fps) {
    return '$fps FPS';
  }

  @override
  String get inpaintExit => 'Exit Inpaint';

  @override
  String get canvasQuickGenerate => 'Generate';

  @override
  String get canvasQuickAbort => 'Stop';

  @override
  String get canvasActionReadMetadata => 'Read Image Metadata';

  @override
  String get metadataNoParamsNotice =>
      'No generation metadata detected. You can try extracting a blind watermark or importing as a reference.';

  @override
  String metadataPickImageFailed(String error) {
    return 'Failed to read image: $error';
  }

  @override
  String get settingsSectionProviderBehavior => 'Request Behavior';

  @override
  String get settingsModelSectionCapabilities => 'Capabilities';

  @override
  String get settingsModelSectionParameters => 'Parameters & Limits';

  @override
  String get settingsModelSectionCache => 'Prompt Cache';

  @override
  String get settingsModelSectionPricing => 'Pricing (\$ / 1M tokens)';

  @override
  String get settingsModelPriceInput => 'Input';

  @override
  String get settingsModelPriceCacheWrite => 'Cache Write';

  @override
  String get settingsConfirmDeleteProviderTitle => 'Delete Provider';

  @override
  String settingsConfirmDeleteProviderMessage(String name) {
    return 'Delete provider \"$name\" and its model configurations?';
  }

  @override
  String get settingsEndpointCopied => 'Endpoint URL copied';

  @override
  String get presetDuplicateToEdit => 'Duplicate to Edit';

  @override
  String get presetCopiedPrompt => 'System prompt copied';

  @override
  String get presetConfirmDeleteTitle => 'Delete Preset';

  @override
  String presetConfirmDeleteMessage(String name) {
    return 'Delete preset \"$name\"?';
  }

  @override
  String get presetEnableAll => 'Enable all';

  @override
  String get presetDisableAll => 'Disable all';

  @override
  String get skillSearchHint => 'Search skill name, ID, or description';

  @override
  String get skillNoMatching => 'No matching skills';

  @override
  String get skillConfirmDeleteTitle => 'Delete Skill';

  @override
  String skillConfirmDeleteMessage(String name) {
    return 'Delete custom skill \"$name\"? This takes effect immediately.';
  }

  @override
  String get toolSearchHint => 'Search tool name, ID, or description';

  @override
  String get toolNoMatching => 'No matching tools';

  @override
  String get toolConfirmDeleteTitle => 'Delete Custom Tool';

  @override
  String toolConfirmDeleteMessage(String name) {
    return 'Delete custom tool \"$name\"? This takes effect immediately.';
  }

  @override
  String get toolFormatSchema => 'Format JSON';

  @override
  String get toolFormatSchemaInvalid => 'Invalid JSON; cannot format';

  @override
  String get settingsLibrarySyncEndpointTitle => 'Sync Service URL';

  @override
  String get settingsLibrarySyncEndpointHint =>
      'https://your-worker.workers.dev';

  @override
  String get settingsLibrarySyncTokenTitle => 'Access Token';

  @override
  String get settingsLibrarySyncTokenHint => 'SYNC_TOKEN configured in Worker';

  @override
  String get settingsLibrarySyncNamespaceTitle => 'Namespace';

  @override
  String get settingsLibrarySyncNamespaceHint => 'default';

  @override
  String get librarySyncButton => 'Cloud Sync';

  @override
  String get librarySyncingLabel => 'Syncing...';

  @override
  String get librarySyncSettingsMenu => 'Cloud Sync Settings...';

  @override
  String get librarySyncMergeMenu => 'Sync Now (Two-way Merge)';

  @override
  String get librarySyncForcePushMenu => 'Force Upload (Overwrite Cloud)';

  @override
  String get librarySyncForcePullMenu => 'Force Pull (Overwrite Local)';

  @override
  String get librarySyncDialogTitle => 'Library Cloud Sync';

  @override
  String get librarySyncTestConnection => 'Test Connection';

  @override
  String get librarySyncTesting => 'Testing...';

  @override
  String librarySyncTestSuccess(int entries, int images, int revision) {
    return 'Connected: $entries cloud entries · $images images (rev r$revision)';
  }

  @override
  String librarySyncTestFailed(String error) {
    return 'Connection failed: $error';
  }

  @override
  String get librarySyncSaveConfig => 'Save Config';

  @override
  String get librarySyncConfigSaved => 'Cloud sync configuration saved';

  @override
  String librarySyncLastSynced(String time) {
    return 'Last synced: $time';
  }

  @override
  String get librarySyncNeverSynced => 'Not synced yet';

  @override
  String librarySyncDoneUpToDate(int revision) {
    return 'Sync complete; local and cloud are up to date (r$revision)';
  }

  @override
  String librarySyncDoneSummary(
    int pushed,
    int pulled,
    int deletedLocal,
    int deletedRemote,
    int uploadedImages,
    int downloadedImages,
  ) {
    return 'Synced: pushed $pushed · pulled $pulled · local del $deletedLocal · cloud del $deletedRemote · img ↑$uploadedImages/↓$downloadedImages';
  }

  @override
  String librarySyncForcePushDone(int count, int images) {
    return 'Force uploaded $count entries to cloud ($images images uploaded)';
  }

  @override
  String librarySyncForcePullDone(int count, int images) {
    return 'Force pulled $count entries from cloud ($images images downloaded)';
  }

  @override
  String librarySyncFailed(String error) {
    return 'Cloud sync failed: $error';
  }

  @override
  String get librarySyncForcePushConfirmTitle => 'Force Upload to Cloud';

  @override
  String get librarySyncForcePushConfirmMessage =>
      'This will overwrite the cloud namespace with your current local library (extra cloud entries will be marked deleted). Continue?';

  @override
  String get librarySyncForcePullConfirmTitle => 'Force Pull from Cloud';

  @override
  String get librarySyncForcePullConfirmMessage =>
      'This will replace your local library with the cloud copy. Unsynced local additions or edits will be overwritten. Continue?';

  @override
  String get librarySyncStatusConfigured => 'Configured';

  @override
  String get librarySyncStatusError => 'Error';

  @override
  String get librarySyncConfigSection => 'Connection Settings';

  @override
  String get librarySyncConfigCollapsedHint =>
      'Expand to edit Worker URL, token, or namespace';

  @override
  String get librarySyncOverwriteSection => 'Force Overwrite & Recovery';

  @override
  String get librarySyncForcePushHint =>
      'Overwrite cloud with local library (extra cloud items will be deleted)';

  @override
  String get librarySyncForcePullHint =>
      'Replace local library with cloud copy (unsynced local edits will be lost)';

  @override
  String get librarySyncOverwriteConfirmButton => 'Confirm Overwrite';

  @override
  String get canvasQuickPromptTooltip => 'Open compact prompt panel';

  @override
  String get quickPromptOpenFullTooltip => 'Open full prompt panel';

  @override
  String quickPromptCharactersCount(int enabled, int total) {
    return '$enabled/$total active';
  }

  @override
  String get notifications => 'Notifications';

  @override
  String get notificationsTooltip => 'Notifications & error log';

  @override
  String get notificationCenterTitle => 'Notifications';

  @override
  String get notificationCenterEmpty => 'No notifications yet';

  @override
  String get notificationCenterCopyAll => 'Copy all';

  @override
  String get notificationCenterClearAll => 'Clear all';

  @override
  String get notificationCenterCopied => 'Copied to clipboard';

  @override
  String get notificationSourceGeneration => 'Generate';

  @override
  String get notificationSourceAgent => 'Agent';

  @override
  String get notificationSourceAccount => 'Account';

  @override
  String get notificationSourceStorage => 'Storage';

  @override
  String get notificationSourceSystem => 'System';

  @override
  String vmAccountRefreshFailed(String error) {
    return 'Failed to refresh NovelAI account: $error';
  }

  @override
  String get settingsTabExtensions => 'Skills & MCP';

  @override
  String get extensionsSegmentSkills => 'Skills';

  @override
  String get extensionsSegmentMcp => 'MCP Servers';

  @override
  String get extensionsSegmentLocalMcp => 'Local MCP';

  @override
  String get skillFilterPackaged => 'Packaged';

  @override
  String get skillBadgeModified => 'Modified';

  @override
  String get skillResetDefault => 'Reset to default';

  @override
  String skillResetDefaultSuccess(String name) {
    return 'Reset built-in skill \"$name\" to default';
  }

  @override
  String get skillDropHintTitle =>
      'Drop .zip / .skill / .md or a skill folder here to import';

  @override
  String get skillDropActiveTitle =>
      'Release to parse and preview skill package';

  @override
  String get skillImportArchive => 'Import archive / file';

  @override
  String get skillBatchImportTitle => 'Batch Import Skills';

  @override
  String skillBatchImportSubtitle(int count) {
    return 'Found $count skills in the archive. Select the ones to import:';
  }

  @override
  String skillBatchImportButton(int count) {
    return 'Import selected ($count)';
  }

  @override
  String get skillBatchImportConflict => 'ID conflict (already exists)';

  @override
  String skillBatchImportSuccess(int count) {
    return 'Imported $count skills';
  }

  @override
  String get skillFieldCategory => 'Category';

  @override
  String get skillFieldCategoryHint => 'Enter or select a category (optional)';

  @override
  String get skillCategoryUncategorized => 'Uncategorized';

  @override
  String get skillBatchManage => 'Select';

  @override
  String skillBatchSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get skillBatchSelectAll => 'Select All';

  @override
  String get skillBatchDeselectAll => 'Deselect All';

  @override
  String get skillBatchSetCategory => 'Set Category';

  @override
  String get skillBatchSetCategoryTitle => 'Set Category';

  @override
  String skillBatchSetCategorySuccess(int count) {
    return 'Updated category for $count skill(s)';
  }

  @override
  String get skillBatchDeleteConfirmTitle => 'Delete Skills';

  @override
  String skillBatchDeleteConfirmMessage(int count) {
    return 'Delete $count selected custom skill(s)? This takes effect immediately.';
  }

  @override
  String skillBatchDeleteSuccess(int count) {
    return 'Deleted $count skill(s)';
  }

  @override
  String get skillBatchDeleteNoDeletable =>
      'Selected skills are all built-in and cannot be deleted';

  @override
  String skillResourceBinaryHint(int bytes) {
    return 'Binary resource ($bytes bytes), saved inside the skill package.';
  }

  @override
  String get skillManageLibraryButton => 'Manage Skills';

  @override
  String get skillDuplicateAndEnable => 'Duplicate Preset & Enable';

  @override
  String get presetAllowMcpTools => 'Allow MCP Tools (CodeMode)';

  @override
  String get mcpAddServer => 'Add MCP Server';

  @override
  String get mcpImportJson => 'Import JSON';

  @override
  String get mcpExportJson => 'Copy JSON';

  @override
  String get mcpReconnectAll => 'Reconnect All';

  @override
  String get mcpEmptyTitle => 'No MCP servers configured';

  @override
  String get mcpStatusConnecting => 'Connecting';

  @override
  String get mcpStatusDisconnected => 'Disconnected';

  @override
  String get mcpStatusError => 'Error';

  @override
  String mcpToolsCount(int count) {
    return '$count tools';
  }

  @override
  String get mcpReconnect => 'Reconnect';

  @override
  String mcpDialogEditTitle(String name) {
    return 'Edit MCP Server · $name';
  }

  @override
  String get mcpFieldName => 'Server Name';

  @override
  String get mcpFieldNameHint => 'e.g. Filesystem / Context7 / Local Tools';

  @override
  String get mcpFieldId => 'Server ID';

  @override
  String get mcpFieldIdHint =>
      'Used for tool prefix mcp_<id>_<tool>, auto-generated if empty';

  @override
  String get mcpFieldTransport => 'Transport';

  @override
  String get mcpTransportHttp => 'HTTP / SSE';

  @override
  String get mcpTransportStdio => 'Stdio Command';

  @override
  String get mcpFieldUrl => 'Endpoint URL';

  @override
  String get mcpFieldUrlHint =>
      'https://example.com/mcp or http://127.0.0.1:3000/mcp';

  @override
  String get mcpFieldHeaders => 'HTTP Headers (Key: Value per line, optional)';

  @override
  String get mcpFieldHeadersHint => 'Authorization: Bearer your-token';

  @override
  String get mcpFieldCommand => 'Command';

  @override
  String get mcpFieldCommandHint => 'e.g. npx / uvx / python / node';

  @override
  String get mcpFieldArgs => 'Arguments (one per line, optional)';

  @override
  String get mcpFieldArgsHint =>
      '-y\n@modelcontextprotocol/server-filesystem\nD:/Workspace';

  @override
  String get mcpFieldEnv =>
      'Environment Variables (KEY=VALUE per line, optional)';

  @override
  String get mcpFieldEnvHint => 'API_KEY=your-key';

  @override
  String get mcpFieldTimeout => 'Timeout (seconds)';

  @override
  String get mcpStdioDesktopOnly =>
      'Stdio commands are only supported on desktop (Windows / macOS / Linux).';

  @override
  String get mcpImportJsonTitle => 'Import mcpServers JSON';

  @override
  String mcpImportJsonSuccess(int count) {
    return 'Imported $count MCP server(s)';
  }

  @override
  String get mcpExportJsonCopied => 'Copied mcpServers JSON to clipboard';

  @override
  String get mcpConfirmDeleteTitle => 'Delete MCP Server';

  @override
  String mcpConfirmDeleteMessage(String name) {
    return 'Delete MCP server \"$name\" and disconnect it?';
  }

  @override
  String get mcpValidationError =>
      'Please enter a valid server name and endpoint URL (or command).';

  @override
  String get localMcpEnableTitle => 'Local MCP Server';

  @override
  String get localMcpStatusRunning => 'Running';

  @override
  String get localMcpStatusStarting => 'Starting';

  @override
  String get localMcpStatusStopped => 'Stopped';

  @override
  String get localMcpStatusError => 'Error';

  @override
  String get localMcpPortLabel => 'Port';

  @override
  String get localMcpPortInvalid => 'Port must be between 1024 and 65535';

  @override
  String get localMcpApplyPort => 'Apply Port';

  @override
  String get localMcpRestart => 'Restart';

  @override
  String get localMcpEndpointLabel => 'Endpoint';

  @override
  String get localMcpCopyEndpoint => 'Copy Endpoint';

  @override
  String get localMcpEndpointCopied => 'Endpoint URL copied';

  @override
  String get localMcpTokenLabel => 'Bearer Token';

  @override
  String get localMcpTokenShow => 'Show Token';

  @override
  String get localMcpTokenHide => 'Hide Token';

  @override
  String get localMcpTokenCopy => 'Copy Token';

  @override
  String get localMcpTokenCopied => 'Bearer token copied';

  @override
  String get localMcpTokenRegenerate => 'Regenerate';

  @override
  String get localMcpTokenRegenerateTitle => 'Regenerate Bearer Token';

  @override
  String get localMcpTokenRegenerateConfirm =>
      'The previous token will stop working immediately and connected external agents must update their configuration.';

  @override
  String get localMcpTokenRegenerated => 'New bearer token generated';

  @override
  String get localMcpCopyClientJson => 'Copy Client JSON';

  @override
  String get localMcpClientJsonCopied => 'MCP client JSON copied';

  @override
  String get localMcpPaidPolicyLabel => 'Paid Generation Policy';

  @override
  String get localMcpPaidPolicyAsk => 'Ask';

  @override
  String get localMcpPaidPolicyFreeOnly => 'Free Only';

  @override
  String get localMcpPaidPolicyAllowPaid => 'Allow Paid';

  @override
  String get localMcpExposedToolsTitle => 'Exposed Tools';

  @override
  String localMcpRuntimeStats(int requests) {
    return '$requests requests';
  }

  @override
  String localMcpLastToolCall(String name) {
    return 'Last call: $name';
  }

  @override
  String get inpaintToolPan =>
      'Pan view (H / Hold Space / Middle or Right drag)';

  @override
  String get inpaintToolPanLabel => 'Pan view';

  @override
  String get inpaintToolRectTooltip => 'Marquee (R)';

  @override
  String get inpaintToolBrushTooltip => 'Brush (B)';

  @override
  String get inpaintToolEraserTooltip => 'Eraser (E)';

  @override
  String get inpaintUndoMask => 'Undo mask (Ctrl+Z)';

  @override
  String get inpaintRedoMask => 'Redo mask (Ctrl+Shift+Z)';

  @override
  String get inpaintToggleMaskVisibility => 'Hide mask to compare (V)';

  @override
  String get inpaintShowMask => 'Show mask (V)';

  @override
  String get inpaintZoomOut => 'Zoom out';

  @override
  String get inpaintZoomIn => 'Zoom in';

  @override
  String get inpaintZoomReset => 'Fit to canvas (0)';

  @override
  String settingsUiZoomShortcutTooltip(
    String zoomIn,
    String zoomOut,
    String reset,
  ) {
    return 'UI Zoom ($zoomIn / $zoomOut / $reset)';
  }

  @override
  String get rewindTitleWithShortcut => 'Rewind Chat (Esc x2)';

  @override
  String chatThinkingToggleTooltip(String shortcut) {
    return 'Toggle thinking blocks ($shortcut)';
  }

  @override
  String get sidebarTabReference => 'Ref';

  @override
  String get tabReference => 'Precise Reference';

  @override
  String get referencePickImage => 'Pick Image';

  @override
  String get referencePasteImage => 'Paste';

  @override
  String get referenceUseCanvasImage => 'Canvas Image';

  @override
  String get referenceDropTitle => 'Drop images to add Precise Reference';

  @override
  String get referenceDropSubtitle =>
      'Supports PNG / JPG / WebP, multiple files allowed';

  @override
  String get referenceEmptyTitle => 'No Precise Reference images';

  @override
  String get referenceTypeCharacter => 'Character';

  @override
  String get referenceTypeCharacterAndStyle => 'Character & Style';

  @override
  String get referenceTypeStyle => 'Style';

  @override
  String get referenceTypeOutfit => 'Outfit';

  @override
  String get referencePreferSameOutfit => 'Prefer same outfit';

  @override
  String get referenceStrength => 'Strength';

  @override
  String get referenceFidelity => 'Fidelity';

  @override
  String referenceCostPerGen(int cost) {
    return '+$cost Anlas / gen';
  }

  @override
  String get referenceUnsupportedModelHint =>
      'The current model does not support Precise Reference. Switch to V5 or V4.5.';

  @override
  String get referenceComfyModeHint =>
      'ComfyUI mode is active. Precise Reference only applies in NovelAI mode.';

  @override
  String get referenceOutfitUnsupportedBadge =>
      'Outfit Reference is not supported by this model and will be ignored';

  @override
  String get referenceClipboardEmpty => 'No image found in clipboard';

  @override
  String referenceImageItemTitle(int index) {
    return 'Reference #$index';
  }

  @override
  String get paramsEffortForcedByReferenceHint =>
      'Precise Reference requires High effort. Remove or disable all references to use Medium effort.';

  @override
  String get canvasActionSendToReference => 'Add to Precise Reference';

  @override
  String get canvasAddedToReference => 'Added to Precise Reference';

  @override
  String get vibeTabTitle => 'Vibe Transfer';

  @override
  String get vibePickFile => 'Pick Image / Vibe';

  @override
  String get vibeDropTitle => 'Drop files to import Vibe Transfer';

  @override
  String get vibeDropSubtitle =>
      'Supports PNG / JPG / WebP / .naiv4vibe / .naiv4vibebundle';

  @override
  String get vibeEmptyTitle => 'No Vibe Transfer references';

  @override
  String get vibeNormalizeStrengths => 'Normalize Strengths';

  @override
  String get vibeInfoExtracted => 'Information Extracted';

  @override
  String get vibeUnsupportedModelHint =>
      'Vibe Transfer is not available on V5. Use Precise Reference or switch to V4.5 / V4 / V3.';

  @override
  String get vibeBlockedByPreciseHint =>
      'Precise Reference is active; Vibe Transfer is bypassed while Precise Reference images are enabled.';

  @override
  String vibeOverFourCostHint(int cost) {
    return 'Using more than 4 vibes adds +2 Anlas per extra vibe per image (+$cost Anlas).';
  }

  @override
  String get vibeStatusUnsupported => 'Unsupported';

  @override
  String get vibeStatusRawV3 => 'V3 Raw Image';

  @override
  String get vibeStatusMissingSource => 'Missing Image';

  @override
  String get vibeStatusEncoded => 'Encoded (0 Anlas)';

  @override
  String get vibeStatusNeedsEncode => 'Needs Encode (+2 Anlas)';

  @override
  String get vibeStatusMissingModelEncoding => 'No Model Encoding';

  @override
  String get vibeEncodeNow => 'Encode Now (2 Anlas)';

  @override
  String get vibeEncodingNow => 'Encoding...';

  @override
  String get vibeMissingEncodingHint =>
      'This pre-encoded file has no encoding for the selected model and no raw image to re-encode.';

  @override
  String get vibeV3MissingImageHint =>
      'V3 Vibe Transfer requires raw image bytes; encoding-only files cannot be used on V3.';

  @override
  String get canvasActionSendToVibe => 'Add to Vibe Transfer';

  @override
  String get canvasAddedToVibe => 'Added to Vibe Transfer';

  @override
  String get pasteDialogTitle => 'Paste Image';

  @override
  String get pasteMetadataDetected => 'Generation metadata found';

  @override
  String get pasteMetadataNone => 'Plain image';

  @override
  String get pasteActionReadMetadata => 'Inspect Image Metadata';

  @override
  String get pasteActionPreciseUnsupportedSubtitle =>
      'Unsupported by current model (requires V5 / V4.5)';

  @override
  String get pasteActionVibeUnsupportedSubtitle =>
      'Not available on V5 (requires V4.5 / V4 / V3)';

  @override
  String get pasteActionBoard => 'Import to Annotation Board';

  @override
  String get referenceSaveToLibrary => 'Save to Library';

  @override
  String get referencePreferSameOutfitShort => 'Same outfit';

  @override
  String libraryCardPreciseRefBadge(int count) {
    return 'Ref ×$count';
  }

  @override
  String libraryCardVibeBadge(int count) {
    return 'Vibe ×$count';
  }

  @override
  String get libraryCardApplyReference => 'Apply Ref';

  @override
  String get libraryMenuSelectiveApply => 'Selective Apply...';

  @override
  String get libraryMenuApplyPreciseRefsOnly => 'Apply Precise Ref Only';

  @override
  String get libraryMenuApplyVibesOnly => 'Apply Vibe Transfer Only';

  @override
  String librarySelectiveApplyTitle(String title) {
    return 'Selective Apply · $title';
  }

  @override
  String get librarySelectiveApplyPromptSection => 'Prompts';

  @override
  String librarySelectiveApplyPreciseSection(int count) {
    return 'Precise Reference ($count)';
  }

  @override
  String librarySelectiveApplyVibeSection(int count) {
    return 'Vibe Transfer ($count)';
  }

  @override
  String get librarySelectiveApplySelectAll => 'Select all';

  @override
  String get librarySelectiveApplyUnselectAll => 'Clear';

  @override
  String get librarySelectiveApplyRefModeLabel => 'Reference apply mode';

  @override
  String get librarySelectiveApplyModeAppend => 'Append';

  @override
  String get librarySelectiveApplyModeReplace => 'Replace';

  @override
  String get librarySelectiveApplyConfirm => 'Apply Selected';

  @override
  String librarySelectiveApplySuccess(String title, String parts) {
    return 'Applied \"$title\" ($parts)';
  }

  @override
  String get libraryApplyRefMissingFiles =>
      'Could not load reference images (local files missing)';

  @override
  String get libraryEditFieldReferenceGuides => 'Linked Precise Ref & Vibe';

  @override
  String get libraryEditImportWorkspaceRefs => 'Import from Workbench';

  @override
  String get libraryEditAddPreciseRef => 'Add Precise Ref';

  @override
  String get libraryEditAddVibeRef => 'Add Vibe';

  @override
  String get libraryEditWorkspaceRefsEmpty =>
      'No Precise Reference or Vibe set in workbench';

  @override
  String libraryEditImportedWorkspaceRefs(int precise, int vibe) {
    return 'Imported $precise Precise Ref(s) and $vibe Vibe(s)';
  }

  @override
  String get referenceClearConfirmTitle => 'Clear Precise References';

  @override
  String referenceClearConfirmMessage(int count) {
    return 'Remove all $count Precise Reference image(s)?';
  }

  @override
  String get vibeClearConfirmTitle => 'Clear Vibe Transfer';

  @override
  String vibeClearConfirmMessage(int count) {
    return 'Remove all $count Vibe Transfer item(s)? Unsaved encodings will be lost.';
  }

  @override
  String get canvasActionSaveToLibraryInbox => 'Save to Library Inbox';

  @override
  String get canvasSavedToLibraryInbox => 'Saved to library inbox';

  @override
  String get canvasSaveToLibraryInboxFailed =>
      'Nothing to save to library inbox';

  @override
  String get libraryCategoryInbox => 'Inbox';

  @override
  String get libraryInboxEmptyTitle => 'Inbox is empty';

  @override
  String get libraryInboxEmptyDescription =>
      'Right-click any canvas or history image and choose \"Save to Library Inbox\" to stage its prompts and image here for the agent to organize.';

  @override
  String get libraryInboxAskAgentAll => 'Organize All';

  @override
  String get libraryInboxAskAgentOne => 'Organize';

  @override
  String get libraryInboxManualConvert => 'Create Entry';

  @override
  String get libraryInboxClearConfirmTitle => 'Clear Inbox';

  @override
  String libraryInboxClearConfirmMessage(int count) {
    return 'Delete all $count inbox item(s)? Staged images not used by library entries will also be removed.';
  }

  @override
  String get libraryInboxCleared => 'Inbox cleared';

  @override
  String get libraryInboxDeleted => 'Inbox item deleted';

  @override
  String get libraryInboxCopiedPrompt => 'Inbox prompt copied';

  @override
  String libraryInboxCharacterCount(int count) {
    return '$count character(s)';
  }

  @override
  String get settingsLibrarySyncAutoTitle => 'Auto Cloud Sync';

  @override
  String get settingsLibrarySyncAutoSubtitle =>
      'Automatically merge on startup and after library changes';

  @override
  String get settingsLibrarySyncAutoIntervalTitle => 'Scheduled Sync Interval';

  @override
  String get librarySyncIntervalChangeOnly => 'Startup & changes only';

  @override
  String librarySyncIntervalMinutes(int minutes) {
    return 'Every $minutes min';
  }

  @override
  String get librarySyncAutoBadge => 'Auto';

  @override
  String get libraryInboxOrganizerSettings => 'Organizer Settings';

  @override
  String get libraryInboxOrganizerModelTitle => 'Organizer Model';

  @override
  String get libraryInboxOrganizerProviderTitle => 'Organizer Provider';

  @override
  String get libraryInboxOrganizerAutoRerunTitle =>
      'Auto-regenerate previews after split';

  @override
  String get libraryInboxOrganizerAutoRerunSubtitle =>
      'Generate dedicated previews in background for split entries (Opus-free safe, keeps workbench untouched)';

  @override
  String get libraryInboxLogsTitle => 'Background Organizer Logs';

  @override
  String get libraryInboxLogsEmpty => 'No organizer logs yet';

  @override
  String get libraryInboxStopOrganizing => 'Stop';

  @override
  String get libraryInboxClearLogs => 'Clear Logs';

  @override
  String get libraryInboxRunningBanner => 'Background organizing...';

  @override
  String get libraryInboxViewLogs => 'View Logs';

  @override
  String get libraryInboxHideLogs => 'Hide Logs';

  @override
  String get libraryInboxDetailTitle => 'Inbox Item Details';

  @override
  String get libraryInboxMainPromptLabel =>
      'Main Prompt (excluding fixed affixes)';

  @override
  String get libraryInboxMainNegativeLabel => 'Main Negative Prompt';

  @override
  String get libraryInboxCharactersLabel => 'Character Prompts';

  @override
  String get libraryInboxCharacterNameHint => 'Character name (optional)';

  @override
  String get libraryInboxCharacterPromptHint => 'Character positive prompt';

  @override
  String get libraryInboxCharacterNegativeHint =>
      'Character negative prompt (optional)';

  @override
  String get libraryInboxSavedChanges => 'Inbox item updated';

  @override
  String get libraryEditImportWorkspaceChars => 'Import Workbench Characters';

  @override
  String get libraryEditWorkspaceCharsEmpty =>
      'No enabled character prompts in workbench';

  @override
  String get libraryEditAddLinkedEntry => 'Link Entry';

  @override
  String get libraryEditLinkedEntryEmpty => 'No other library entries to link';

  @override
  String libraryCardCharacterPromptBadge(int count) {
    return 'Chars ×$count';
  }

  @override
  String librarySentComboToAgent(String title) {
    return 'Sent \"$title\" to Agent input';
  }

  @override
  String get libraryInboxOrganizerCategoriesTitle => 'Allowed Split Categories';

  @override
  String get libraryInboxOrganizerCategoriesHint =>
      'Unchecked categories will not be extracted by the background organizer';

  @override
  String get libraryInboxOrganizerAtLeastOneCategory =>
      'Keep at least one category enabled';

  @override
  String get libraryInboxOrganizerPresetTitle => 'Additional System Preset';

  @override
  String get libraryInboxOrganizerPresetDefault => 'None (Built-in Rules Only)';

  @override
  String get libraryInboxOrganizerCustomInstructionsTitle =>
      'Custom Instructions';

  @override
  String get libraryInboxOrganizerCustomInstructionsHint =>
      'Optional: add split preferences, naming rules, or tags to keep…';

  @override
  String get settingsProviderDefaultCache => 'Default cache policy';

  @override
  String settingsProviderApplyCacheDone(int count) {
    return 'Applied cache policy to $count models';
  }

  @override
  String get settingsAgentImageRetentionTitle => 'History image policy';

  @override
  String get settingsAgentImageRetentionPerTurn => 'Current turn only';

  @override
  String get settingsAgentImageRetentionRecentCache =>
      'Keep recent (cache-first)';

  @override
  String get settingsAgentImageRetentionAlways => 'Always keep';

  @override
  String get settingsAgentRetainedImageCountTitle => 'Recent image limit';

  @override
  String get skillTooltipPinPrefix => 'Pin to system prefix (shared cache)';

  @override
  String get skillTooltipUnpinPrefix => 'Unpin from system prefix';

  @override
  String chatSessionCacheActiveHitRate(String rate) {
    return 'Active hit $rate%';
  }

  @override
  String chatSessionCacheDriftCount(int count) {
    return '$count cache resets';
  }

  @override
  String get chatSessionCacheAffinityHint =>
      'Frequent cache resets detected; enable session affinity headers for this model or provider';

  @override
  String get settingsDiscardChanges => 'Discard';

  @override
  String get settingsUnsavedChangesTitle => 'Unsaved Changes';

  @override
  String get settingsUnsavedChangesMessage =>
      'You have unsaved settings changes. Discard them and close?';

  @override
  String get settingsKeepEditing => 'Keep Editing';

  @override
  String get libraryInboxOrganizerThinkingEffortTitle => 'Thinking Effort';

  @override
  String settingsProviderCacheDivergedHint(int count) {
    return '$count model(s) use a custom cache policy';
  }

  @override
  String get settingsProviderCacheSyncAll => 'Sync all';

  @override
  String settingsProviderCacheAllSynced(int count) {
    return 'Synced to all $count models';
  }

  @override
  String get librarySeriesLabel => 'Series';

  @override
  String get libraryEditFieldSeries => 'Series';

  @override
  String get libraryEditSeriesHint =>
      'Enter or pick a series name (e.g. character variants)';

  @override
  String get libraryEditSeriesSiblings => 'In Same Series';

  @override
  String get libraryGroupBySeriesTooltip => 'Group by Series';

  @override
  String get libraryMenuAssignSeries => 'Assign to Series…';

  @override
  String get libraryMenuCreateSeries => 'Create / Group Series…';

  @override
  String get libraryMenuOpenSeries => 'Open Series';

  @override
  String get libraryMenuRenameSeries => 'Rename Series';

  @override
  String get libraryMenuDissolveSeries => 'Dissolve Series';

  @override
  String librarySeriesCountBadge(int count) {
    return '$count items';
  }

  @override
  String get librarySeriesManageTitle => 'Assign to Series';

  @override
  String get librarySeriesNameLabel => 'Series Name';

  @override
  String get librarySeriesNameHint => 'e.g. Hatsune Miku / Cyber Set';

  @override
  String get librarySeriesSelectEntries => 'Select Entries';

  @override
  String get librarySeriesRemoveFromSeries => 'Remove from Series';

  @override
  String librarySeriesUpdatedToast(String name) {
    return 'Updated series \"$name\"';
  }

  @override
  String get librarySeriesRemovedToast => 'Removed from series';

  @override
  String librarySeriesDissolvedToast(String name) {
    return 'Dissolved series \"$name\"';
  }

  @override
  String librarySeriesDissolveConfirmMessage(String name) {
    return 'Dissolve series \"$name\"? Entries will not be deleted.';
  }

  @override
  String get librarySeriesAddMembers => 'Add Entries';

  @override
  String librarySentSeriesToAgent(String name) {
    return 'Sent series \"$name\" to Agent input';
  }

  @override
  String get chatLibraryPickerTooltip => 'Link Library (@)';

  @override
  String get chatLibraryPickerSearchHint => 'Search entries or series…';

  @override
  String get chatLibraryPickerEmpty => 'No library entries';

  @override
  String get chatLibraryMentionSwitchForm => 'Switch Series Form';

  @override
  String chatLibraryMentionWholeSeries(int count) {
    return 'Link entire series ($count)';
  }

  @override
  String get chatLibraryMentionLinkedEntries => 'Linked Entries';

  @override
  String get chatLibraryAutoLinkedLabel => 'Auto-linked';

  @override
  String get chatLibraryAutoLinkDismissTooltip => 'Dismiss for this message';

  @override
  String get chatLibraryMentionRemoveTooltip => 'Remove link';

  @override
  String get librarySortTooltip => 'Sort by';

  @override
  String get librarySortNewest => 'Newest created';

  @override
  String get librarySortOldest => 'Oldest created';

  @override
  String get librarySortRecentlyUpdated => 'Recently updated';

  @override
  String get librarySortFavoriteFirst => 'Favorites first';

  @override
  String get librarySortTitleAsc => 'Name A→Z';

  @override
  String get librarySortTitleDesc => 'Name Z→A';

  @override
  String get librarySortCategory => 'By category';

  @override
  String get referenceSubTabPrecise => 'Precise';

  @override
  String get referenceSubTabVibe => 'Vibe';

  @override
  String get img2imgTabTitle => 'Img2Img';

  @override
  String get img2imgEmptyTitle => 'No Img2Img base image';

  @override
  String get img2imgDropTitle => 'Drop image to set Img2Img base';

  @override
  String get img2imgDropSubtitle => 'Supports PNG / JPG / WebP';

  @override
  String get img2imgStrength => 'Strength';

  @override
  String get img2imgNoise => 'Noise';

  @override
  String img2imgSyncResolution(int width, int height) {
    return 'Match Size ($width×$height)';
  }

  @override
  String img2imgResolutionSynced(int width, int height) {
    return 'Generation size set to $width×$height';
  }

  @override
  String get img2imgComfyModeHint =>
      'ComfyUI mode is active. Img2Img only applies in NovelAI mode.';

  @override
  String get img2imgDefaultName => 'Img2Img Base';

  @override
  String get canvasActionSendToImg2Img => 'Use for Img2Img';

  @override
  String get canvasAddedToImg2Img => 'Set as Img2Img base image';

  @override
  String get canvasSentToInpaint => 'Sent to Inpaint';

  @override
  String get importImageDialogTitle => 'Import Image';

  @override
  String get pasteActionInpaint => 'Use for Inpaint';

  @override
  String get pasteActionImportToCanvas => 'Import to Canvas';

  @override
  String get canvasImportedToCanvas => 'Imported to canvas';

  @override
  String get settingsSectionSemanticSearch => 'Semantic Search & Rerank';

  @override
  String get settingsSemanticPresetTitle => 'Quick Preset';

  @override
  String get settingsSemanticEmbeddingEnable =>
      'Enable Embedding Vector Search';

  @override
  String get settingsSemanticProviderTitle => 'Embedding Protocol';

  @override
  String get settingsSemanticProviderOpenAi => 'OpenAI Compatible';

  @override
  String get settingsSemanticProviderGemini => 'Google Gemini';

  @override
  String get settingsSemanticProviderCohere => 'Cohere';

  @override
  String get settingsSemanticBaseUrlTitle => 'Embedding URL';

  @override
  String get settingsSemanticApiKeyTitle => 'Embedding API Key';

  @override
  String get settingsSemanticModelTitle => 'Embedding Model';

  @override
  String get settingsSemanticDimTitle => 'Dimensions';

  @override
  String get settingsSemanticDimHint => '0 = default';

  @override
  String get settingsSemanticTestButton => 'Test';

  @override
  String get settingsSemanticTesting => 'Testing…';

  @override
  String settingsSemanticTestOk(int dim) {
    return 'Connected (${dim}d)';
  }

  @override
  String get settingsSemanticRerankEnable => 'Enable Rerank';

  @override
  String get settingsSemanticRerankBaseUrlTitle => 'Rerank URL';

  @override
  String get settingsSemanticRerankApiKeyTitle => 'Rerank API Key';

  @override
  String get settingsSemanticRerankApiKeyHint =>
      'Leave empty to reuse Embedding key';

  @override
  String get settingsSemanticRerankModelTitle => 'Rerank Model';

  @override
  String settingsSemanticRerankTestOk(String score) {
    return 'Connected (score $score)';
  }

  @override
  String get settingsSemanticLibraryIndexTitle => 'Library Vector Index';

  @override
  String settingsSemanticLibraryIndexStats(int indexed, int total) {
    return 'Indexed $indexed / $total';
  }

  @override
  String get settingsSemanticSyncing => 'Syncing…';

  @override
  String settingsSemanticSyncDone(int updated, int removed) {
    return 'Synced: $updated updated, $removed removed';
  }

  @override
  String get settingsDanbooruRemoteUrlTitle => 'Danbooru Search URL';

  @override
  String get settingsTagAutocompleteOnlineTitle =>
      'Semantic boost in autocomplete';

  @override
  String get settingsTagAutocompleteSemanticRouteLocal =>
      'Active route: Local vector pack (Embedding)';

  @override
  String get settingsTagAutocompleteSemanticRouteRemote =>
      'Active route: Remote Danbooru search';

  @override
  String get settingsDanbooruRemoteUrlSubtitleLocalFirst =>
      'Tag search uses local vector pack first; this URL is used for related tags & artists';

  @override
  String get settingsDanbooruRemoteUrlSubtitleRemote =>
      'Used for Danbooru semantic tag search, related tags & artists';

  @override
  String get settingsDanbooruVectorIndexTitle => 'Danbooru Local Vector Pack';

  @override
  String get settingsDanbooruVectorIndexNone =>
      'Not installed (uses remote search)';

  @override
  String settingsDanbooruVectorIndexInfo(
    int count,
    int dim,
    String quant,
    String sizeMb,
  ) {
    return '$count tags · ${dim}d · $quant · $sizeMb MB';
  }

  @override
  String get settingsDanbooruVectorIndexImport => 'Import';

  @override
  String get settingsDanbooruVectorIndexDownloading => 'Downloading…';

  @override
  String get settingsDanbooruVectorIndexRemove => 'Remove';

  @override
  String get settingsDanbooruVectorPackDialogTitle =>
      'Download Danbooru Vector Pack';

  @override
  String get settingsDanbooruVectorPackSelectButton => 'Choose & Download';

  @override
  String get settingsDanbooruVectorPackTier50k => 'Lite 50k';

  @override
  String get settingsDanbooruVectorPackTier80k => 'Standard 80k';

  @override
  String get settingsDanbooruVectorPackTierFull => 'Full 182k';

  @override
  String get settingsDanbooruVectorPackCustomUrlHint =>
      'Custom direct URL (.nhvec / .nhvec.gz)';

  @override
  String get settingsDanbooruVectorPackInstalledBadge => 'Installed';

  @override
  String get settingsSectionImageStorage => 'Image Storage & Export';

  @override
  String get cloudSyncSidebarLabel => 'Sync';

  @override
  String get cloudSyncSidebarTooltip => 'Cloud Sync';

  @override
  String get cloudSyncQuickSyncNow => 'Sync Now';

  @override
  String get cloudSyncOpenSettings => 'Sync Settings';

  @override
  String get cloudSyncConnectionSection => 'Cloudflare Worker Connection';

  @override
  String get cloudSyncScopesSection => 'Sync Content';

  @override
  String get cloudSyncAutoAndQuotaSection => 'Auto Sync & Free-Tier Guard';

  @override
  String get cloudSyncMaintenanceSection => 'Overwrite & Maintenance';

  @override
  String get cloudSyncScopePromptLibrary => 'Prompt Combo Library';

  @override
  String get cloudSyncScopePromptInbox => 'Prompt Inbox';

  @override
  String get cloudSyncScopeAgentBundle =>
      'Agent Presets, Custom Tools & Skills';

  @override
  String get cloudSyncScopePreferences =>
      'Preferences, Defaults, Theme & Watermark';

  @override
  String get cloudSyncScopeUsageLedger => 'Usage Ledger';

  @override
  String get cloudSyncScopeProviderProfiles =>
      'LLM Providers, HTTP MCP & Search Profiles';

  @override
  String get cloudSyncScopeSessions => 'Agent Chat Sessions';

  @override
  String get cloudSyncScopeLibraryVectors => 'Library Semantic Vector Cache';

  @override
  String get cloudSyncSecretsE2eeTitle => 'E2EE API Key Sync';

  @override
  String get cloudSyncSecretsE2eeSubtitle =>
      'Encrypt API keys locally with your passphrase before upload';

  @override
  String get cloudSyncE2eePassphraseTitle => 'E2EE Passphrase';

  @override
  String get cloudSyncE2eePassphraseHint =>
      'Local passphrase for key encryption';

  @override
  String get cloudSyncIncludeSessionImagesTitle =>
      'Include images in session sync';

  @override
  String get cloudSyncDailyBudgetTitle => 'Daily auto-sync request budget';

  @override
  String cloudSyncDailyBudgetUsage(int used, int budget) {
    return 'Today $used / $budget reqs';
  }

  @override
  String get cloudSyncRunGc => 'Clean Unused Files';

  @override
  String cloudSyncGcDone(int count) {
    return 'Removed $count unused cloud files';
  }

  @override
  String cloudSyncWorkerV2Ready(
    String version,
    int entries,
    int blobs,
    String sizeMb,
  ) {
    return 'Worker v$version · $entries entries · $blobs files ($sizeMb MB)';
  }

  @override
  String get cloudSyncWorkerLegacyWarning =>
      'Remote Worker is v1; run npm run deploy to upgrade to v2';

  @override
  String cloudSyncSummaryDone(int pushed, int pulled, int requests) {
    return 'Synced: $pushed pushed · $pulled pulled · $requests reqs';
  }

  @override
  String cloudSyncSummaryUpToDate(int requests) {
    return 'Up to date ($requests reqs)';
  }

  @override
  String cloudSyncBudgetSkipped(int used, int budget) {
    return 'Daily auto-sync budget reached ($used/$budget)';
  }

  @override
  String get cloudSyncSelectAllScopes => 'All';

  @override
  String get cloudSyncSelectDefaultScopes => 'Recommended';

  @override
  String get cloudSyncDiffTitle => 'Sync Diff Preview';

  @override
  String get cloudSyncDiffConfirmButton => 'Confirm Sync';

  @override
  String cloudSyncDiffFilterAll(int count) {
    return 'All ($count)';
  }

  @override
  String cloudSyncDiffFilterConflict(int count) {
    return 'Conflicts ($count)';
  }

  @override
  String cloudSyncDiffFilterUpload(int count) {
    return 'Upload ($count)';
  }

  @override
  String cloudSyncDiffFilterDownload(int count) {
    return 'Download ($count)';
  }

  @override
  String cloudSyncDiffFilterDelete(int count) {
    return 'Delete ($count)';
  }

  @override
  String cloudSyncDiffFilterSkipped(int count) {
    return 'Skipped ($count)';
  }

  @override
  String get cloudSyncDiffActionUpload => 'Upload';

  @override
  String get cloudSyncDiffActionDeleteLocal => 'Del Local';

  @override
  String get cloudSyncDiffActionDeleteRemote => 'Del Remote';

  @override
  String get cloudSyncDiffActionConflict => 'Conflict';

  @override
  String get cloudSyncDiffKeepLocal => 'Keep Local';

  @override
  String get cloudSyncDiffKeepRemote => 'Keep Cloud';

  @override
  String get cloudSyncDiffApply => 'Apply';

  @override
  String get cloudSyncDiffSkip => 'Skip';

  @override
  String get cloudSyncDiffBulkKeepLocal => 'Conflicts: All Local';

  @override
  String get cloudSyncDiffBulkKeepRemote => 'Conflicts: All Cloud';

  @override
  String get cloudSyncDiffLocalSide => 'Local';

  @override
  String get cloudSyncDiffRemoteSide => 'Cloud';

  @override
  String get cloudSyncDiffNoMatchingItems => 'No changes match this filter';

  @override
  String get cloudSyncHistoryButton => 'Sync History';

  @override
  String get cloudSyncHistoryEmpty => 'No sync history yet';

  @override
  String get cloudSyncHistoryModeManual => 'Manual';

  @override
  String get cloudSyncHistoryModeForcePush => 'Force Push';

  @override
  String get cloudSyncHistoryModeForcePull => 'Force Pull';

  @override
  String cloudSyncPendingConflictsBanner(int count) {
    return '$count conflicts skipped during auto-sync; review and choose which side to keep';
  }

  @override
  String get cloudSyncResolveConflictsButton => 'Resolve';

  @override
  String get cloudSyncQuickConfigureNow => 'Configure';

  @override
  String cloudSyncScopesEnabledCount(int enabled, int total) {
    return '$enabled / $total enabled';
  }

  @override
  String get cloudSyncAutoPausedBanner =>
      'Auto-sync paused after repeated failures. Sync manually or check connection';

  @override
  String get cloudSyncE2eePassphraseRequired =>
      'Enter a passphrase to enable encrypted key sync';

  @override
  String get cloudSyncDiffExpandAll => 'Expand all';

  @override
  String get cloudSyncDiffCollapseAll => 'Collapse all';

  @override
  String get cloudSyncDiffSearchHint => 'Search changes...';

  @override
  String get cloudSyncDiffWinningTag => 'Selected';

  @override
  String cloudSyncDiffConfirmWithCount(int count) {
    return 'Confirm Sync ($count)';
  }

  @override
  String cloudSyncDiffSubtitle(int total) {
    return '$total changes';
  }

  @override
  String cloudSyncDiffSubtitleWithConflicts(int total, int conflicts) {
    return '$total changes · $conflicts conflicts';
  }

  @override
  String cloudSyncHistoryRequestsLabel(int count) {
    return '$count reqs';
  }

  @override
  String get cloudSyncErrorCopied => 'Error copied';

  @override
  String get cloudSyncOverviewTab => 'Overview';

  @override
  String get cloudSyncConfigTab => 'Config';

  @override
  String get cloudSyncHistoryBackToList => 'Back to history';

  @override
  String get chatModelErrorTitle => 'Model request failed';

  @override
  String get chatModelErrorDismissTooltip => 'Dismiss error';

  @override
  String get chatModelErrorQuickRetry => 'Retry';

  @override
  String get chatModelErrorRetryUntilSuccess => 'Keep retrying';

  @override
  String chatModelErrorRetryHistory(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count retries',
      one: '1 retry',
    );
    return '$_temp0';
  }

  @override
  String get chatToolToggleJsonTooltip => 'Toggle raw JSON';

  @override
  String get settingsSectionMobileDock => 'Mobile Bottom Dock';

  @override
  String get settingsMobileDockBehaviorTitle => 'Composer Entry';

  @override
  String get settingsMobileDockModeMerged => 'Merged (Hold)';

  @override
  String get settingsMobileDockModeExpanded => 'Expanded';

  @override
  String get settingsMobileDockVisibleTitle => 'Active Icons';

  @override
  String get settingsMobileDockHiddenTitle => 'Hidden Icons';

  @override
  String get settingsMobileDockEmptyHint =>
      'All shortcut icons hidden (Generate button remains)';

  @override
  String get settingsMobileDockItemComposer =>
      'Composer (Prompts / Params / Ref)';

  @override
  String get settingsMobileDockItemConditionImage => 'With image';

  @override
  String get settingsMobileDockItemConditionUnsaved => 'Unsaved';

  @override
  String get settingsMobileDockMoveUpTooltip => 'Move left';

  @override
  String get settingsMobileDockMoveDownTooltip => 'Move right';

  @override
  String get settingsMobileDockHideTooltip => 'Hide icon';

  @override
  String get settingsMobileDockItemMore => 'More';

  @override
  String get sessionMoreActions => 'More actions';

  @override
  String get resizeDecreaseTooltip => 'Decrease size';

  @override
  String get resizeResetTooltip => 'Reset size';

  @override
  String get resizeIncreaseTooltip => 'Increase size';

  @override
  String get settingsKeyFieldShowTooltip => 'Show key';

  @override
  String get settingsKeyFieldHideTooltip => 'Hide key';

  @override
  String get settingsGroupCreation => 'Creation';

  @override
  String get settingsGroupApp => 'App';

  @override
  String get settingsTabDrawing => 'Drawing';

  @override
  String get settingsTabLibrarySearch => 'Library & Search';

  @override
  String get settingsTabAssistant => 'Assistant';

  @override
  String get settingsTabAppearance => 'Appearance';

  @override
  String get drawingSegmentEngine => 'Engine & Params';

  @override
  String get drawingSegmentStorage => 'Storage & Export';

  @override
  String get librarySegmentTagsAndSemantic => 'Tags & Semantic';

  @override
  String get librarySegmentOrganizer => 'Inbox Organizer';

  @override
  String get assistantSegmentPresets => 'Presets';

  @override
  String get assistantSegmentRuntime => 'Runtime & Context';

  @override
  String get chatToolNameGenerate => 'Generate image';

  @override
  String get chatToolNameUpscale => 'Upscale image';

  @override
  String get chatToolNameInpaint => 'Inpaint image';

  @override
  String get chatToolNameGetInpaintGeometry => 'Read inpaint region';

  @override
  String get chatToolNameAiEditImage => 'AI edit image';

  @override
  String get chatToolNameSuggestTags => 'Suggest tags';

  @override
  String get chatToolNameAccountInfo => 'Check account quota';

  @override
  String get chatToolNameGetStudioParameters => 'Read studio parameters';

  @override
  String get chatToolNameUpdateStudioParameters => 'Update studio parameters';

  @override
  String get chatToolNameRunPipeline => 'Run pipeline';

  @override
  String get chatToolNameViewCanvasImage => 'View canvas image';

  @override
  String get chatToolNameViewAnnotations => 'View annotations';

  @override
  String get chatToolNameAddAnnotation => 'Add annotation';

  @override
  String get chatToolNameUpdateAnnotation => 'Update annotation';

  @override
  String get chatToolNameRemoveAnnotation => 'Remove annotation';

  @override
  String get chatToolNameClearAnnotations => 'Clear annotations';

  @override
  String get chatToolNameManageAnnotations => 'Manage annotations';

  @override
  String get chatToolNameListCharacterPrompts => 'List character prompts';

  @override
  String get chatToolNameAddCharacterPrompt => 'Add character prompt';

  @override
  String get chatToolNameUpdateCharacterPrompt => 'Update character prompt';

  @override
  String get chatToolNameRemoveCharacterPrompt => 'Remove character prompt';

  @override
  String get chatToolNameManageCharacterPrompts => 'Manage character prompts';

  @override
  String get chatToolNameReferenceGuides => 'Manage reference guides';

  @override
  String get chatToolNameDanbooruSearchTags => 'Search Danbooru tags';

  @override
  String get chatToolNameDanbooruRelatedTags => 'Find related tags';

  @override
  String get chatToolNameDanbooruRecommendArtists => 'Recommend artists';

  @override
  String get chatToolNameDanbooruTags => 'Query Danbooru tags';

  @override
  String get chatToolNameSearchPromptLibrary => 'Search prompt library';

  @override
  String get chatToolNameAddPromptLibraryEntry => 'Add library entry';

  @override
  String get chatToolNameUpdatePromptLibraryEntry => 'Update library entry';

  @override
  String get chatToolNameDeletePromptLibraryEntry => 'Delete library entry';

  @override
  String get chatToolNameSetPromptLibraryPreview => 'Set library preview';

  @override
  String get chatToolNameGenerateLibraryPreview => 'Generate library preview';

  @override
  String get chatToolNamePromptLibrary => 'Prompt library';

  @override
  String get chatToolNameWebSearch => 'Web search';

  @override
  String get chatToolNameWebExtract => 'Extract web page';

  @override
  String get chatToolNameWebResearch => 'Web research';

  @override
  String get chatToolNameGetSearchDomains => 'Check search domains';

  @override
  String get chatToolNameLoadSkill => 'Load skill';

  @override
  String get chatToolNameContextMemory => 'Update session memory';

  @override
  String get chatToolNameDescribeTools => 'Inspect tools';

  @override
  String get chatToolNameAskUser => 'Ask user';

  @override
  String chatToolPipelineSteps(int count) {
    return 'Pipeline ($count steps)';
  }

  @override
  String chatTimelineRunningStep(String title) {
    return '$title...';
  }

  @override
  String chatTimelineActionsWithErrors(int total, int errorCount) {
    return 'Ran $total actions ($errorCount failed)';
  }

  @override
  String chatTimelineCompletedSingle(String title) {
    return 'Completed · $title';
  }

  @override
  String chatTimelineCompletedMultiple(int total, String title) {
    return 'Ran $total actions · $title';
  }

  @override
  String get chatTimelineShowFullReasoning => 'Show full reasoning';

  @override
  String get chatTimelineFooterRunning => 'Running...';

  @override
  String get chatTimelineFooterCompleted => 'Done';

  @override
  String chatTimelineFooterErrors(int count) {
    return '$count failed';
  }

  @override
  String get chatToolBatchVarsLabel => 'Variables';

  @override
  String get chatToolBatchStepSkipped => 'Skipped';

  @override
  String get chatToolBatchStepFailed => 'Failed';

  @override
  String get chatToolBatchStepDone => 'Done';

  @override
  String chatToolBatchMoreCount(String preview, int count) {
    return '$preview ($count items)';
  }

  @override
  String chatToolBatchItemCount(int count) {
    return '$count items';
  }

  @override
  String get chatToolExpandValue => 'Expand';

  @override
  String get chatToolCollapseValue => 'Collapse';

  @override
  String get organizerLogFallbackToolCall => 'Tool call';

  @override
  String get organizerLogFallbackToolResult => 'Tool result';

  @override
  String get organizerLogFallbackError => 'Organization failed';

  @override
  String get organizerLogThinkingLive => 'Thinking';

  @override
  String get organizerLogSummarizingLive => 'Summarizing';

  @override
  String get organizerLogReportTitle => 'Summary report';

  @override
  String get organizerStatusStopRequested => 'Stopping organizer…';

  @override
  String get organizerPreviewNoApiKey =>
      'NovelAI API key is not configured; cannot auto-regenerate preview.';

  @override
  String organizerPreviewOpusProtected(int cost) {
    return 'Cannot generate this preview for free (estimated $cost Anlas; Opus free mode enabled). Skipped regeneration and kept the existing preview.';
  }

  @override
  String get organizerPreviewWorkbenchClosed =>
      'Workbench closed; canceled saving preview.';

  @override
  String get organizerPreviewEmptyBytes =>
      'Preview generation returned empty data.';

  @override
  String get organizerPreviewSaveFailed => 'Failed to save preview image.';

  @override
  String organizerPreviewEntryNotFound(String title) {
    return 'Entry \"$title\" no longer exists.';
  }

  @override
  String organizerPreviewRegenerated(
    String title,
    String id,
    int width,
    int height,
  ) {
    return 'Regenerated dedicated preview for \"$title\" ($id) (${width}x$height).';
  }

  @override
  String organizerPreviewFailed(String error) {
    return 'Preview regeneration failed: $error';
  }

  @override
  String get organizerStatusMissingApiKey =>
      'Organizer not started: model API key not configured';

  @override
  String get organizerLogTitleMissingConfig => 'Missing configuration';

  @override
  String organizerLogMissingApiKeyDetail(String modelLabel) {
    return 'Configure an API key for \"$modelLabel\" in Settings or switch to a configured model.';
  }

  @override
  String organizerStatusOrganizingOne(String itemId) {
    return 'Organizing inbox item $itemId…';
  }

  @override
  String organizerStatusOrganizingAll(int count) {
    return 'Organizing all $count inbox items…';
  }

  @override
  String get organizerLogTitleStarted => 'Background organizer started';

  @override
  String organizerLogModelSegment(String modelLabel, String suffix) {
    return 'Model: $modelLabel$suffix';
  }

  @override
  String get organizerLogFollowingMainSuffix => ' (following main model)';

  @override
  String organizerLogThinkingSegment(String effort) {
    return 'Thinking: $effort';
  }

  @override
  String organizerLogVisionSegment(String mode) {
    return 'Vision: $mode';
  }

  @override
  String get organizerLogVisionSupported => 'Supported';

  @override
  String get organizerLogVisionTextOnly => 'Text only';

  @override
  String organizerLogAutoRerunSegment(String state) {
    return 'Auto-regenerate preview: $state';
  }

  @override
  String get organizerLogEnabled => 'On';

  @override
  String organizerLogPresetSegment(String name) {
    return 'Preset: $name (+built-in rules)';
  }

  @override
  String get organizerLogRulesBuiltInOnly => 'Rules: Built-in only';

  @override
  String get organizerLogCustomInstructionsAttached =>
      'Custom instructions attached';

  @override
  String organizerLogAllowedCategoriesSegment(String categories) {
    return 'Allowed categories: $categories';
  }

  @override
  String organizerStatusCallingTool(String toolName) {
    return 'Calling tool: $toolName';
  }

  @override
  String get organizerLogVisualImageAttached => '[Visual image attached]';

  @override
  String get organizerLogToolResultError => 'Tool returned error';

  @override
  String get organizerLogToolResultDone => 'Tool completed';

  @override
  String organizerLogRetryTitle(int attempt, int maxAttempts) {
    return 'Auto-retry ($attempt/$maxAttempts)';
  }

  @override
  String get organizerLogRuntimeErrorTitle => 'Runtime error';

  @override
  String get organizerLogStartFailedTitle => 'Failed to start';

  @override
  String get organizerStatusStopped => 'Organizer stopped';

  @override
  String get organizerStatusEndedWithError => 'Organizer ended with errors';

  @override
  String get organizerStatusCompleted => 'Background organization completed';

  @override
  String organizerLogFinishSummary(int remainingInbox, int totalEntries) {
    return '$remainingInbox inbox item(s) remaining · $totalEntries library entries total.';
  }

  @override
  String chatProviderUseLastModel(String model) {
    return 'Use · $model';
  }

  @override
  String get resolutionModePad => 'Pad';

  @override
  String get resolutionModeRatioMp => 'Ratio & MP';

  @override
  String get resolutionFavoriteAddTooltip => 'Favorite resolution';

  @override
  String get resolutionFavoriteRemoveTooltip => 'Remove favorite';

  @override
  String get resolutionCustomRatioHint => 'Ratio';

  @override
  String get resolutionTotalPixelsLabel => 'Pixels';

  @override
  String get resolutionRenameLabel => 'Set label';

  @override
  String get resolutionRenameHint => 'e.g. Phone wallpaper, Banner';

  @override
  String get resolutionRemoveRecent => 'Remove record';

  @override
  String get resolutionFavoriteToggle => 'Favorite';

  @override
  String get resolutionFavoritesSection => 'Favorites';

  @override
  String get resolutionRecentsSection => 'Recent';

  @override
  String resolutionFavoritedToast(String size) {
    return 'Favorited $size';
  }

  @override
  String resolutionUnfavoritedToast(String size) {
    return 'Unfavorited $size';
  }

  @override
  String get resolutionSetLabelAction => 'Label';

  @override
  String get commonUndo => 'Undo';

  @override
  String undoDeletedSession(String title) {
    return 'Deleted session \"$title\"';
  }

  @override
  String get undoDeletedNote => 'Deleted sticky note';

  @override
  String get undoDeletedAnnotation => 'Deleted annotation';

  @override
  String undoDeletedCharacter(String name) {
    return 'Removed character \"$name\"';
  }

  @override
  String get settingsModelsProviderSection => 'Providers & Models';

  @override
  String get settingsModelsProviderSettings => 'Provider Settings';

  @override
  String settingsModelsProviderCountSummary(int count, String active) {
    return '$count providers · $active';
  }

  @override
  String get settingsModelsDefaultSection => 'Default Models';

  @override
  String get settingsDefaultChatModelTitle => 'Default Chat Model';

  @override
  String get settingsCompactionModelTitle => 'Context Compaction Model';

  @override
  String get settingsInboxOrganizerModelTitle => 'Library Organizer Model';

  @override
  String get settingsFollowActiveModel => 'Follow active chat model';

  @override
  String get settingsSwitchProviderTitle => 'Switch Provider';

  @override
  String get settingsSearchProviderHint => 'Search providers';

  @override
  String get settingsSwitchPresetTitle => 'Switch Preset';

  @override
  String get settingsSearchPresetHint => 'Search presets';

  @override
  String settingsProviderModelCount(int count) {
    return '$count models';
  }

  @override
  String get settingsProviderAdvancedOptions => 'Advanced Options';

  @override
  String charPromptPositionedCount(int count) {
    return '$count positioned';
  }

  @override
  String get resolutionFavoritedShort => 'Saved';

  @override
  String get resolutionFavoriteShort => 'Save';

  @override
  String get settingsSectionDisplay => 'Display & Language';

  @override
  String get settingsSectionColorsAndBackground => 'Colors & Background';

  @override
  String get settingsSectionAppearanceOverview => 'Appearance & Display';

  @override
  String get settingsSectionDockPreview => 'Behavior & Preview';

  @override
  String get settingsSectionDockItems => 'Dock Items';

  @override
  String get settingsSectionTagDictionary => 'Tag Dictionary';

  @override
  String get settingsSectionLocalVectorIndex => 'Local Vector Index';

  @override
  String get settingsSectionSemanticRerank => 'Semantic Rerank';

  @override
  String get settingsSectionRemoteTagSource => 'Remote Tag Source';

  @override
  String get settingsSectionInboxModel => 'Organizer Model';

  @override
  String get settingsSectionInboxPresetAndTrigger => 'Preset & Trigger';

  @override
  String get settingsSectionInboxCategories => 'Categories';

  @override
  String get settingsSectionInboxInstructions => 'Custom Instructions';

  @override
  String get settingsSectionContextCompaction => 'Context Compaction';

  @override
  String get settingsSectionHistoryImages => 'History Image Retention';

  @override
  String get cloudSyncScopeGroupContent => 'Content & Data';

  @override
  String get cloudSyncScopeGroupConfig => 'Settings & Accounts';

  @override
  String get settingsSectionProviderBasic => 'Profile & Auth';

  @override
  String get settingsSectionProviderEndpoint => 'Endpoint & Protocol';

  @override
  String get settingsTabAbout => 'About';

  @override
  String get aboutSectionAppInfo => 'Application';

  @override
  String get aboutSectionEnvironment => 'Environment';

  @override
  String get aboutSectionLegal => 'Licenses & Diagnostics';

  @override
  String get aboutVersionLabel => 'Version';

  @override
  String get aboutAuthorLabel => 'Author';

  @override
  String get aboutCopyrightLabel => 'Copyright';

  @override
  String get aboutPlatformLabel => 'Platform';

  @override
  String get aboutBuildModeLabel => 'Build Mode';

  @override
  String get aboutFrameworkLabel => 'UI Framework';

  @override
  String get aboutCopyDiagnostics => 'Copy Diagnostics';

  @override
  String get aboutDiagnosticsCopied => 'Diagnostics copied';

  @override
  String get aboutOpenLicenses => 'Open-Source Licenses';

  @override
  String aboutDeveloperTapRemaining(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more taps to open Developer Board',
      one: '1 more tap to open Developer Board',
    );
    return '$_temp0';
  }

  @override
  String get aboutDeveloperUnlocked => 'Developer Board unlocked';

  @override
  String get aboutDeveloperBoardTitle => 'Developer Board';

  @override
  String get aboutDeveloperBoardOpen => 'Open Board';

  @override
  String get aboutDesignTokenInspectorTitle => 'Design Token Inspector';

  @override
  String get aboutDesignTokenInspectorOpen => 'Inspect';

  @override
  String get aboutRuntimeDebugSectionTitle => 'Runtime Debug';

  @override
  String get aboutRuntimePerfOverlay => 'Performance Overlay';

  @override
  String get aboutRuntimeViewportHud => 'Viewport & Render HUD';

  @override
  String get aboutRuntimeRepaintRainbow => 'Repaint Rainbow (Debug)';

  @override
  String get aboutRuntimePaintSize => 'Layout Bounds (Debug)';

  @override
  String get aboutRuntimeReduceMotionOverride => 'Reduced Motion Override';

  @override
  String get aboutRuntimeShadowScaleOverride => 'Shadow Scale Override';

  @override
  String get aboutRuntimeSurfaceBordersOverride => 'Surface Borders Override';

  @override
  String get aboutRuntimeGlassEffectOverride => 'Glass Effect Override';

  @override
  String get aboutRuntimeUiZoomPresets => 'UI Zoom Presets';

  @override
  String get aboutRuntimeResetAll => 'Reset All Debug Overrides';

  @override
  String get aboutDebugOn => 'On';

  @override
  String get hudNarrow => 'Narrow';

  @override
  String get hudWide => 'Wide';

  @override
  String get hudAuto => 'Auto';

  @override
  String get hudTitle => 'Viewport HUD';

  @override
  String get hudLogical => 'Logical';

  @override
  String get hudPhysical => 'Physical';

  @override
  String get hudTier => 'Layout';

  @override
  String get hudFps => 'FPS cap / Display';

  @override
  String get hudImages => 'Image cache';

  @override
  String get hudClearImages => 'Clear image cache';

  @override
  String get aboutRuntimeFollowApp => 'Follow App';

  @override
  String aboutTokenCopied(String value) {
    return 'Copied $value';
  }

  @override
  String get aboutOpenDiagnosticViewer => 'Diagnostic Logs & Storage';

  @override
  String get aboutDiagnosticsCopyFailed => 'Failed to copy diagnostics';

  @override
  String get diagnosticsViewerTitle => 'Sanitized Diagnostics & Storage';

  @override
  String get diagnosticsFilterAll => 'All';

  @override
  String get diagnosticsFilterError => 'Error';

  @override
  String get diagnosticsFilterInfo => 'Info';

  @override
  String get diagnosticsSearchHint => 'Search scope or message…';

  @override
  String get diagnosticsClearLogs => 'Clear Logs';

  @override
  String get diagnosticsExportTxt => 'Export .txt';

  @override
  String get diagnosticsExportJson => 'Export .json';

  @override
  String get diagnosticsExported => 'Diagnostics exported';

  @override
  String get diagnosticsExportFailed => 'Failed to export diagnostics';

  @override
  String get diagnosticsStorageSection => 'Storage & Secret Store';

  @override
  String get diagnosticsSecretStoreHealth => 'Secret Store';

  @override
  String get diagnosticsSecretStoreHealthy => 'Healthy';

  @override
  String get diagnosticsSecretStoreWarning => 'Warning';

  @override
  String get diagnosticsLogsEmpty => 'No sanitized diagnostic logs';

  @override
  String get devBoardPointerTool => 'Interact';

  @override
  String get devBoardPanTool => 'Pan';

  @override
  String get devBoardResetView => 'Center View';

  @override
  String get devBoardResetLayout => 'Reset Layout';

  @override
  String get devBoardTriggerAll => 'Trigger All';

  @override
  String get devBoardExit => 'Exit Board';

  @override
  String get devBoardZoomOut => 'Zoom Out';

  @override
  String get devBoardZoomIn => 'Zoom In';

  @override
  String get devBoardReduceMotionPreview => 'Reduce Motion';

  @override
  String get devBoardActionReplay => 'Replay';

  @override
  String get devBoardActionTrigger => 'Trigger';

  @override
  String get devBoardActionToggle => 'Toggle';

  @override
  String get devBoardActionPushBanner => 'Push Banner';

  @override
  String get devBoardActionClearBanners => 'Clear';

  @override
  String get licensesSearchHint => 'Search packages…';

  @override
  String licensesPackageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count packages',
      one: '1 package',
    );
    return '$_temp0';
  }

  @override
  String licensesEntryCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count licenses',
      one: '1 license',
    );
    return '$_temp0';
  }

  @override
  String get licensesEmptySearch => 'No matching packages';

  @override
  String get licensesEmptyList => 'No open-source licenses found';

  @override
  String get licensesLoadError => 'Failed to load open-source licenses';

  @override
  String get licensesRetry => 'Retry';

  @override
  String get licensesClearSearch => 'Clear Search';

  @override
  String get licensesCopyAll => 'Copy License';

  @override
  String get licensesCopied => 'License text copied';

  @override
  String get libraryEditStyleParamsTitle => 'Model Params & Presets';

  @override
  String get libraryEditFillStyleParamsFromWorkbench => 'Fill from Workbench';

  @override
  String get libraryEditStyleParamsFollowWorkbench => 'Keep Current';

  @override
  String libraryCardStyleParamsBadge(int count) {
    return '$count params';
  }

  @override
  String get libraryMenuApplyStyleParamsOnly =>
      'Apply Model Params & Presets Only';

  @override
  String get librarySelectiveApplyStyleParamsSection =>
      'Model Params & Presets';

  @override
  String get chatToolNameWorkspaceFiles => 'Workspace files';

  @override
  String get chatToolNameWorkspaceExec => 'Workspace terminal';

  @override
  String get chatToolNameWorkspaceMediaBridge => 'Workspace canvas bridge';

  @override
  String get chatToolNameSendChatImage => 'Send image to chat';

  @override
  String get vmWorkspaceExecTitle => 'Terminal Command Approval';

  @override
  String vmWorkspaceExecQuestion(String workingDir, String command) {
    return 'The assistant wants to run this command in workspace ($workingDir):\n$command';
  }

  @override
  String vmWorkspaceExecHighRiskHint(String reason) {
    return '\nRisk notice: $reason';
  }

  @override
  String get vmWorkspaceExecAllowOnce => 'Allow Once';

  @override
  String vmWorkspaceExecAllowRemember(String signature) {
    return 'Allow & Remember ($signature)';
  }

  @override
  String get vmWorkspaceExecDeny => 'Deny';

  @override
  String get settingsSectionWorkspace => 'Coding Workspace';

  @override
  String get settingsWorkspaceGroupDirectory => 'Workspace Directory';

  @override
  String get settingsWorkspaceDirTitle => 'Workspace Folder';

  @override
  String get settingsWorkspaceDirHint =>
      'Leave blank for default workspace folder';

  @override
  String get settingsWorkspaceDirResetDefault => 'Default';

  @override
  String get settingsWorkspaceOpenFolder => 'Open Folder';

  @override
  String get settingsWorkspaceGroupProjects => 'Projects & Cleanup';

  @override
  String get settingsWorkspaceRefresh => 'Refresh';

  @override
  String get settingsWorkspaceNewProject => 'New Project';

  @override
  String get settingsWorkspaceNewProjectHint => 'e.g. cyberpunk-bg, gif-lab';

  @override
  String get settingsWorkspaceProjectNameInvalid =>
      'Invalid folder name (max 48 standard chars)';

  @override
  String get settingsWorkspaceProjectActiveBadge => 'Active';

  @override
  String get settingsWorkspacePartialStats => 'Partial totals';

  @override
  String get settingsWorkspaceBrowserPartial =>
      'Scan incomplete. Some files or sizes may be missing.';

  @override
  String settingsWorkspaceProjectStats(int files, String size) {
    return '$files files · $size';
  }

  @override
  String settingsWorkspaceProjectStatsWithTemp(
    int files,
    String size,
    String tempSize,
  ) {
    return '$files files · $size (temp $tempSize)';
  }

  @override
  String get settingsWorkspaceProjectSwitch => 'Switch';

  @override
  String get settingsWorkspaceProjectBrowse => 'Files';

  @override
  String get settingsWorkspaceProjectCleanTemp => 'Clean Temp';

  @override
  String get settingsWorkspaceProjectClear => 'Clear';

  @override
  String get settingsWorkspaceProjectDelete => 'Delete';

  @override
  String settingsWorkspaceClearConfirmTitle(String name) {
    return 'Clear project \"$name\"?';
  }

  @override
  String get settingsWorkspaceClearConfirmMessage =>
      'This permanently deletes all files and subfolders inside this project.';

  @override
  String settingsWorkspaceDeleteConfirmTitle(String name) {
    return 'Delete project \"$name\"?';
  }

  @override
  String get settingsWorkspaceDeleteConfirmMessage =>
      'This permanently deletes the entire project directory and all its files.';

  @override
  String settingsWorkspaceCleanedToast(int count, String size) {
    return 'Cleaned $count items, freed $size';
  }

  @override
  String get settingsWorkspaceCleanedNothingToast => 'No temporary junk found';

  @override
  String settingsWorkspaceBrowserTitle(String name) {
    return 'Project Files · $name';
  }

  @override
  String get settingsWorkspaceBrowserEmpty => 'This folder is empty';

  @override
  String get settingsWorkspaceBrowserUp => 'Up';

  @override
  String settingsWorkspaceBrowserDeleteFileTitle(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get settingsWorkspaceBrowserDeleteFileMessage =>
      'This cannot be undone.';

  @override
  String get settingsWorkspaceGroupSecurity => 'Command Approval';

  @override
  String get settingsWorkspaceApprovalModeTitle => 'Command Approval';

  @override
  String get settingsWorkspaceApprovalAskAlways => 'Ask every time';

  @override
  String get settingsWorkspaceApprovalAllowApproved => 'Remember approved';

  @override
  String get settingsWorkspaceApprovalAllowAll => 'Always allow';

  @override
  String settingsWorkspaceApprovedCountTitle(int count) {
    return 'Approved Commands ($count)';
  }

  @override
  String get settingsWorkspaceClearApproved => 'Clear';

  @override
  String get settingsWorkspaceAndroidDistroTitle => 'Android Linux Distro';

  @override
  String get settingsWorkspaceDistroUbuntu => 'Ubuntu Base 24.04 (Recommended)';

  @override
  String get settingsWorkspaceDistroAlpine => 'Alpine Linux 3.21 (Minimal)';

  @override
  String get settingsWorkspaceAndroidStatusTitle => 'Micro Linux Runtime';

  @override
  String get settingsWorkspaceAndroidRuntimeTitle => 'Runtime Status';

  @override
  String settingsWorkspaceStatusReady(String size) {
    return 'Ready ($size)';
  }

  @override
  String get settingsWorkspaceStatusNotInstalled => 'Not initialized';

  @override
  String get settingsWorkspaceStatusUnsupported => 'Unsupported on this device';

  @override
  String get settingsWorkspaceInitAction => 'Initialize';

  @override
  String get settingsWorkspaceResetAction => 'Reset';

  @override
  String get settingsWorkspaceWorking => 'Working...';

  @override
  String get settingsWorkspaceProjectsEmpty => 'No projects yet';

  @override
  String get settingsWorkspaceRetry => 'Retry';

  @override
  String get settingsWorkspaceResetConfirmTitle => 'Reset Workspace Runtime?';

  @override
  String get settingsWorkspaceResetConfirmMessage =>
      'This will remove the installed Linux runtime and require re-initialization. Your projects will remain intact.';

  @override
  String get settingsWorkspaceBrowserLoadFailed => 'Failed to load directory';

  @override
  String get chatSlashCommandTitle => 'Slash commands';

  @override
  String get chatModelPickerNoResults => 'No matching results';

  @override
  String get tokenInspectorColorGroupSurface => 'Surface';

  @override
  String get tokenInspectorColorGroupBorder => 'Border';

  @override
  String get tokenInspectorColorGroupText => 'Text';

  @override
  String get tokenInspectorColorGroupAccent => 'Accent';

  @override
  String get tokenInspectorColorGroupStatus => 'Status';

  @override
  String get tokenInspectorColorGroupDanbooruTags => 'Danbooru Tags';

  @override
  String get tokenInspectorSectionWcag => 'WCAG 2.1 Contrast Ratios';

  @override
  String get tokenInspectorSectionShadowScale =>
      'Shadow Scale & Surface Borders';

  @override
  String get tokenInspectorSectionTypography => 'Typography & Monospace';

  @override
  String tokenInspectorSectionSpacing(int count) {
    return 'AppSpacing ($count steps)';
  }

  @override
  String tokenInspectorSectionRadius(int count) {
    return 'AppRadius ($count steps)';
  }

  @override
  String tokenInspectorSectionOpacity(int count) {
    return 'AppOpacity ($count tokens)';
  }

  @override
  String get tokenInspectorShadowFlat => 'Flat (0.0)';

  @override
  String get tokenInspectorShadowDialogUnscaled => 'shadowDialog (unscaled)';

  @override
  String get aboutLogsStorageDirDocuments => 'App Data';

  @override
  String get aboutLogsStorageDirSupport => 'App Support';

  @override
  String get aboutLogsStorageDirImageOutput => 'Image Output';

  @override
  String get aboutLogsStorageDirSessionLogs => 'Session Logs';

  @override
  String get aboutLogsRefreshStorage => 'Refresh storage';

  @override
  String get aboutLogsFilteredEmpty => 'No logs match the current filters';

  @override
  String get aboutLogsResetFilters => 'Reset filters';

  @override
  String get aboutLicensesCopyFailed => 'Failed to copy license text';

  @override
  String get aboutLogsStorageDirCodingWorkspace => 'Coding Workspace';

  @override
  String get aboutLogsStorageDirAndroidProotRootfs => 'Android PRoot Rootfs';

  @override
  String get diagnosticsStorageLoadFailed => 'Failed to load storage snapshot';

  @override
  String get hudCycleCorner => 'Move corner';

  @override
  String get hudCollapse => 'Collapse HUD';

  @override
  String get hudExpand => 'Expand HUD';

  @override
  String get aboutRuntimeThemeModeOverride => 'Theme Mode Override';

  @override
  String get aboutRuntimeLocaleOverride => 'Locale Override';

  @override
  String get aboutRuntimeTextScaleOverride => 'Text Scale Override';

  @override
  String get tokenInspectorTabAll => 'All';

  @override
  String get tokenInspectorTabColors => 'Colors';

  @override
  String get tokenInspectorTabShadowsGlass => 'Shadows & Glass';

  @override
  String get tokenInspectorTabTypographyScales => 'Type & Scales';

  @override
  String get tokenInspectorTabMotion => 'Motion';

  @override
  String get tokenInspectorSectionGlass => 'AppGlass Blur, Border & Shadows';

  @override
  String tokenInspectorSectionMotionDurations(int count) {
    return 'AppMotionDurations ($count)';
  }

  @override
  String tokenInspectorSectionMotionCurves(int count) {
    return 'AppMotionCurves ($count)';
  }

  @override
  String get tokenInspectorSectionMotionGeometry =>
      'AppMotion Distances, Scales, Tilts & Blurs';

  @override
  String get tokenInspectorCurveOvershootTag => 'Overshoot · Geometry Only';

  @override
  String get chatMediaPlayVideo => 'Play video';

  @override
  String get chatMediaOpenExternal => 'Open externally';

  @override
  String get chatMediaDownload => 'Download';

  @override
  String chatMediaSavedToast(String path) {
    return 'Saved to $path';
  }

  @override
  String get chatMediaSaveFailedToast => 'Failed to save';

  @override
  String get chatMediaOpenFailedToast => 'Unable to open file';

  @override
  String get lightboxDownloadTooltip => 'Save image';

  @override
  String get settingsWorkspaceBrowserExport => 'Export file';

  @override
  String get settingsWorkspaceBrowserOpen => 'Open';

  @override
  String settingsWorkspaceBrowserExportedToast(String path) {
    return 'Exported to $path';
  }

  @override
  String chatModelSearchAllProviders(int count) {
    return 'Search all providers ($count)';
  }

  @override
  String get cloudSyncWorkerManageButton => 'Manage / Deploy Worker';

  @override
  String get cloudSyncWorkerDialogTitle => 'Cloudflare Worker Manager';

  @override
  String get cloudSyncWorkerModeUpgrade => 'Upgrade Existing';

  @override
  String get cloudSyncWorkerModeBootstrap => 'First-Time Deploy';

  @override
  String cloudSyncWorkerVersionUpToDate(String version) {
    return 'Worker v$version · Up to date';
  }

  @override
  String get cloudSyncWorkerVersionUpdateAvailable => 'Worker Update';

  @override
  String get cloudSyncWorkerVersionRemoteNewer => 'Remote Newer';

  @override
  String get cloudSyncWorkerVersionUnknown => 'Version Unchecked';

  @override
  String get cloudSyncWorkerRemoteVersionLabel => 'Remote Version';

  @override
  String get cloudSyncWorkerBundledVersionLabel => 'Bundled Version';

  @override
  String get cloudSyncWorkerCheckVersionButton => 'Check Version';

  @override
  String cloudSyncWorkerUpdateBanner(String remote, String bundled) {
    return 'Remote Worker ($remote) is behind bundled version ($bundled). Upgrade online.';
  }

  @override
  String cloudSyncWorkerRemoteNewerBanner(String remote, String bundled) {
    return 'Remote Worker ($remote) is newer than bundled ($bundled). Update the app first.';
  }

  @override
  String get cloudSyncWorkerUpgradeAction => 'Update Worker';

  @override
  String get cloudSyncWorkerApiTokenLabel => 'Cloudflare API Token';

  @override
  String get cloudSyncWorkerApiTokenHint => 'Paste Cloudflare API Token';

  @override
  String get cloudSyncWorkerTokenPermissionUpgrade =>
      'Requires: Workers Scripts: Edit (add Account Settings: Read to auto-list accounts)';

  @override
  String get cloudSyncWorkerTokenPermissionBootstrap =>
      'Requires: Workers Scripts: Edit + D1: Edit (add Account Settings: Read to auto-list accounts)';

  @override
  String get cloudSyncWorkerLoadAccountsButton => 'Load Accounts';

  @override
  String get cloudSyncWorkerSaveTokenLocally => 'Save API Token locally only';

  @override
  String get cloudSyncWorkerClearTokenButton => 'Clear Saved Token';

  @override
  String get cloudSyncWorkerAccountIdLabel => 'Cloudflare Account ID';

  @override
  String get cloudSyncWorkerAccountIdHint => 'Select or paste Account ID';

  @override
  String get cloudSyncWorkerInspectAccountButton => 'Load Resources';

  @override
  String get cloudSyncWorkerScriptNameLabel => 'Worker Name';

  @override
  String get cloudSyncWorkerScriptNameHint =>
      'e.g. novelai-prompt-library-sync';

  @override
  String get cloudSyncWorkerSubdomainLabel => 'workers.dev Subdomain';

  @override
  String get cloudSyncWorkerSubdomainHint => 'Enter desired subdomain prefix';

  @override
  String cloudSyncWorkerSubdomainReady(String subdomain) {
    return 'Active: $subdomain.workers.dev';
  }

  @override
  String get cloudSyncWorkerDatabaseModeLabel => 'D1 Database';

  @override
  String get cloudSyncWorkerDatabaseModeCreate => 'Create New D1';

  @override
  String get cloudSyncWorkerDatabaseModeReuse => 'Reuse Existing D1';

  @override
  String get cloudSyncWorkerDatabaseNameLabel => 'D1 Database Name';

  @override
  String get cloudSyncWorkerDatabaseSelectLabel => 'Select Existing D1';

  @override
  String get cloudSyncWorkerSyncTokenLabel => 'Sync Token (SYNC_TOKEN)';

  @override
  String get cloudSyncWorkerGenerateTokenButton => 'Generate';

  @override
  String get cloudSyncWorkerUpgradeStartButton => 'Upgrade Worker';

  @override
  String get cloudSyncWorkerBootstrapStartButton => 'Deploy & Apply Config';

  @override
  String cloudSyncWorkerUpgradeSuccess(String version) {
    return 'Worker upgraded to v$version';
  }

  @override
  String get cloudSyncWorkerBootstrapSuccess =>
      'Deployed. Endpoint and sync token applied.';

  @override
  String get cloudSyncWorkerStageLoadingAccounts =>
      'Loading Cloudflare accounts...';

  @override
  String get cloudSyncWorkerStageInspectingWorker =>
      'Verifying Worker bindings...';

  @override
  String get cloudSyncWorkerStageCheckingRemoteVersion =>
      'Comparing remote Worker version...';

  @override
  String get cloudSyncWorkerStageEnsuringSubdomain =>
      'Checking workers.dev subdomain...';

  @override
  String get cloudSyncWorkerStagePreparingDatabase =>
      'Preparing D1 database...';

  @override
  String get cloudSyncWorkerStageUploadingScript =>
      'Uploading Worker modules...';

  @override
  String get cloudSyncWorkerStageEnablingSubdomain =>
      'Enabling workers.dev route...';

  @override
  String get cloudSyncWorkerStageVerifyingHealth =>
      'Verifying health & bootstrapping schema...';

  @override
  String get settingsSectionNetworkProxy => 'Network Proxy';

  @override
  String get settingsProxyMode => 'Proxy Mode';

  @override
  String get proxyModeDirect => 'Direct';

  @override
  String get settingsProxySystemStatus => 'System Proxy';

  @override
  String get settingsProxySystemNotDetected => 'Not detected (Direct)';

  @override
  String settingsProxySystemSocksOnly(String address) {
    return 'SOCKS only ($address); enable HTTP proxy';
  }

  @override
  String get settingsProxyRefreshTooltip => 'Refresh system proxy';

  @override
  String get settingsProxyCustomAddress => 'Proxy Address';

  @override
  String get settingsProxyErrorEmpty =>
      'Enter an HTTP proxy address, e.g. http://127.0.0.1:7897';

  @override
  String get settingsProxyErrorUnsupportedScheme =>
      'SOCKS is not supported; use an HTTP/mixed port';

  @override
  String get settingsProxyErrorInvalidPort =>
      'Include a valid port number (1-65535)';

  @override
  String get settingsProxyErrorInvalidFormat =>
      'Invalid proxy format, e.g. http://127.0.0.1:7897';

  @override
  String get hudShadowScale => 'Shadow scale';

  @override
  String get hudSurfaceBorders => 'Surface borders';

  @override
  String get hudGlassEffect => 'Glass effect';

  @override
  String get hudTextScale => 'Text scale';

  @override
  String get hudReduceMotion => 'Reduce motion';

  @override
  String get tokenInspectorCurveStandardTag => 'Standard';

  @override
  String tokenInspectorSectionMotionSprings(int count) {
    return 'AppExpressiveSprings ($count)';
  }

  @override
  String get tokenInspectorSectionSurfaceMatrix =>
      'Glass & Surface Border Matrix';

  @override
  String get tokenInspectorGlassOn => 'Glass On';

  @override
  String get tokenInspectorGlassOff => 'Glass Off';

  @override
  String get tokenInspectorBordersOn => 'Borders On';

  @override
  String get tokenInspectorBordersOff => 'Borders Off';

  @override
  String get devBoardJumpMenu => 'Jump to Card';

  @override
  String get devBoardCategoryAll => 'All Stories';

  @override
  String get devBoardCategoryCore => 'Core Components';

  @override
  String get devBoardCategoryMotion => 'Motion Lab';

  @override
  String get devBoardCategoryLayout => 'Layout & Overlays';

  @override
  String get devBoardCategoryShared => 'Shared Components';

  @override
  String get devBoardCategorySettings => 'Settings Components';

  @override
  String get devBoardCategoryStudio => 'Studio Components';

  @override
  String get devBoardToggleGlass => 'Glass';

  @override
  String get devBoardToggleBorders => 'Borders';

  @override
  String get devBoardToggleShadow => 'Shadow';

  @override
  String get devBoardOpticalAlignLabel => 'Optical baseline alignment';

  @override
  String get devBoardTooltipSample => 'AppTooltip · Smooth floating hover hint';

  @override
  String get devBoardBannerConnected => 'Connected · 24ms';

  @override
  String get devBoardBannerAuthFailed => 'Auth failed · Check API key';

  @override
  String get devBoardChipDrawParams => 'Generation Params';

  @override
  String get devBoardChipAppearance => 'Appearance & Theme';

  @override
  String get devBoardSearchClearHint =>
      'Type text then tap clear for dissolve motion';

  @override
  String get devBoardSegmentSystem => 'System';

  @override
  String get devBoardSegmentLight => 'Light';

  @override
  String get devBoardSegmentDark => 'Dark';

  @override
  String get devBoardPrevPage => 'Previous page';

  @override
  String get devBoardNextPage => 'Next page';

  @override
  String devBoardDirectionalSlideItem(int index) {
    return 'Directional single-axis slide #$index';
  }

  @override
  String get devBoardCollapsibleTitle => 'Advanced parameters section';

  @override
  String get devBoardGroupedSettingTitle => 'Grouped setting row';

  @override
  String get devBoardEmptyStateTitle => 'No records yet';

  @override
  String get devBoardSwapIdle => 'Idle';

  @override
  String get devBoardSwapQueued => 'Queued…';

  @override
  String get devBoardSwapRendered => 'Rendered';

  @override
  String get devBoardSwapSaved => 'Saved locally';

  @override
  String get devBoardThinkingComposition => 'Analyzing composition & depth…';

  @override
  String get devBoardThinkingTags => 'Searching Danbooru character tags…';

  @override
  String get devBoardThinkingLighting => 'Balancing lighting & color weights…';

  @override
  String get devBoardThinkingEngine => 'Dispatching generation engine…';

  @override
  String get devBoardErrorApiKeyInvalid => 'API Key validation failed';

  @override
  String get devBoardShimmerText => 'ShaderMask continuous shimmer sweep…';

  @override
  String get devBoardCardExpandedTitle =>
      'Expanded container (300ms smoothOut)';

  @override
  String get devBoardCardCompactTitle => 'Compact container';

  @override
  String get devBoardCardExpandedDesc =>
      'Measures old and new heights automatically for smooth card and status expansion.';

  @override
  String get devBoardPanelRevealBody =>
      'Height clip + slide + optional blur synchronized reveal';

  @override
  String get devBoardPanelRevealBlurToggle => 'Blur';

  @override
  String get devBoardPanelRevealAlignTopLeft => 'Top-Left';

  @override
  String get devBoardPanelRevealAlignTopCenter => 'Top-Center';

  @override
  String get devBoardSkeletonReadyTitle => 'Live data ready';

  @override
  String get devBoardSkeletonReadyDesc =>
      'Cross-fade + soft blur completed and skeleton ticker released';

  @override
  String get devBoardProgressDecrease => 'Decrease progress';

  @override
  String get devBoardProgressIncrease => 'Increase progress';

  @override
  String get devBoardBannerStackHint =>
      '32-banner-stacking · Hover to expand queue';

  @override
  String get devBoardConfirmDestructiveTitle => 'Confirm destructive action';

  @override
  String get devBoardConfirmStandardTitle => 'Standard confirmation';

  @override
  String get devBoardConfirmMessage =>
      'Demonstrates AppConfirmDialog and 06-modal scale-fade motion.';

  @override
  String get devBoardConfirmDelete => 'Confirm Delete';

  @override
  String get devBoardConfirmOk => 'Confirm';

  @override
  String get devBoardToastConfirmed => 'Confirmed';

  @override
  String get devBoardToastCancelled => 'Cancelled';

  @override
  String get devBoardInputDialogTitle => 'Single-line input dialog';

  @override
  String get devBoardInputDialogHint =>
      'Submit empty to trigger shake feedback';

  @override
  String devBoardToastInputValue(String value) {
    return 'Input value: $value';
  }

  @override
  String get devBoardBottomSheetDesc =>
      'Auto-sized bottom sheet with AppRadius.xl top corners and smooth panel curve.';

  @override
  String get devBoardBottomSheetClose => 'Close Sheet';

  @override
  String devBoardToastColorPicked(String hex) {
    return 'Picked color #$hex';
  }

  @override
  String get devBoardMenuCopyItem => 'Copy item';

  @override
  String get devBoardToastCopyTriggered => 'Copy triggered';

  @override
  String get devBoardMenuRunAction => 'Run action';

  @override
  String get devBoardToastActionDone => 'Action completed';

  @override
  String get devBoardMenuDeleteSample => 'Delete sample';

  @override
  String get devBoardToastDangerTriggered => 'Destructive action triggered';

  @override
  String get devBoardToastInfoSample => 'Info Toast · Informational notice';

  @override
  String get devBoardToastSuccessSample =>
      'Success Toast · Operation succeeded';

  @override
  String get devBoardToastWarningSample => 'Warning Toast · Please review';

  @override
  String get devBoardToastErrorSample => 'Error Toast · Request failed';

  @override
  String get devBoardToastRemovedSample => 'Removed sample item';

  @override
  String get devBoardToastUndoDelete => 'Deletion undone';

  @override
  String get devBoardDockGlassStrength => 'glassStrength';

  @override
  String get devBoardDockRevealOpacity => 'revealOpacity';

  @override
  String get devBoardAnchoredPopoverDemo => 'showAnchoredPopover';

  @override
  String get devBoardAnchoredPopoverTrigger => 'Open Popover';

  @override
  String get devBoardAnchoredPopoverHeader => 'Anchored Popover';

  @override
  String get devBoardAnchoredPopoverOptionInspect => 'Inspect layout metrics';

  @override
  String get devBoardAnchoredPopoverOptionDuplicate => 'Duplicate sample node';

  @override
  String get devBoardAnchoredPopoverOptionReset => 'Reset preview state';

  @override
  String get devBoardZoomSelectionDemo => 'ZoomSafeScrollableSelection';

  @override
  String get devBoardZoomSelectionSample1 =>
      'Line 1 · Drag across lines to verify zoom-safe multi-item selection.';

  @override
  String get devBoardZoomSelectionSample2 =>
      'Line 2 · Viewport scaling preserves accurate selection handles & copy.';

  @override
  String get devBoardWorkerStatusUnknown => 'Unknown';

  @override
  String get devBoardWorkerStatusUpToDate => 'Up to Date';

  @override
  String get devBoardWorkerStatusUpdateAvailable => 'Update Avail';

  @override
  String get devBoardWorkerStatusRemoteNewer => 'Remote Newer';

  @override
  String get onboardingSkipAll => 'Skip all';

  @override
  String get onboardingStepWelcome => 'Appearance';

  @override
  String get onboardingStepCloudSync => 'Cloud Sync';

  @override
  String get onboardingStepDrawing => 'Image Engine';

  @override
  String get onboardingStepLlm => 'AI Assistant';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get onboardingBack => 'Back';

  @override
  String get onboardingSkipStep => 'Skip';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingFinish => 'Open Studio';

  @override
  String get onboardingWelcomeTitle => 'Welcome to SaltToast';

  @override
  String get onboardingWelcomeSubtitle =>
      'Pick your language and look. You can change these anytime in Settings.';

  @override
  String get onboardingPreviewTitle => 'Theme Preview';

  @override
  String get onboardingPreviewAction => 'Primary Button';

  @override
  String get onboardingPreviewBadge => 'Accent';

  @override
  String get onboardingCloudSyncTitle => 'Cloud Sync';

  @override
  String get onboardingCloudSyncSubtitle =>
      'Sync settings, prompt library, and sessions across devices via Cloudflare Workers + D1.';

  @override
  String get onboardingCloudSyncChoiceExistingTitle =>
      'I already have Cloud Sync';

  @override
  String get onboardingCloudSyncChoiceExistingDesc =>
      'Enter your existing Worker URL and token to restore data';

  @override
  String get onboardingCloudSyncChoiceNewTitle => 'Set up & auto-deploy';

  @override
  String get onboardingCloudSyncChoiceNewDesc =>
      'Get a Cloudflare API Token and auto-deploy a free Worker + D1';

  @override
  String get onboardingCloudSyncChoiceSkipTitle => 'Not now';

  @override
  String get onboardingCloudSyncChoiceSkipDesc =>
      'Use locally for now; enable anytime in Settings → Cloud Sync';

  @override
  String get onboardingCloudSyncGuideTitle =>
      'How to get a Cloudflare API Token';

  @override
  String get onboardingCloudSyncGuideStep1 =>
      '1. Sign in to the Cloudflare dashboard and open API Tokens:';

  @override
  String get onboardingCloudSyncGuideStep2 =>
      '2. Click Create Token → Create Custom Token and add these 3 account permissions:';

  @override
  String get onboardingCloudSyncGuideStep3 =>
      '3. Copy the generated token, then click below to create the D1 database, deploy the Worker, and fill in your credentials.';

  @override
  String get onboardingCloudSyncDeployButton => 'Auto-Deploy Cloudflare Worker';

  @override
  String onboardingCloudSyncDeployedReady(String endpoint) {
    return 'Deployed and saved: $endpoint';
  }

  @override
  String get onboardingCloudSyncSkipNotice =>
      'Cloud Sync skipped. Click Next to continue.';

  @override
  String get onboardingCloudSyncEndpointLabel => 'Worker URL';

  @override
  String get onboardingCloudSyncTokenLabel => 'Sync Token';

  @override
  String get onboardingCloudSyncTokenHint => 'Enter sync API token';

  @override
  String get onboardingCloudSyncNamespaceLabel => 'Namespace';

  @override
  String get onboardingCloudSyncRestoreButton => 'Restore from Cloud';

  @override
  String get onboardingCloudSyncRestoring => 'Restoring...';

  @override
  String onboardingCloudSyncRestored(int count) {
    return 'Restored $count items from cloud';
  }

  @override
  String onboardingCloudSyncConnected(int version, int entries) {
    return 'Connected · Protocol v$version · $entries entries';
  }

  @override
  String get onboardingCloudSyncEnterNow => 'Enter Studio Now';

  @override
  String get onboardingCloudSyncMissingFields =>
      'Enter Worker URL and sync token first';

  @override
  String get onboardingDrawingTitle => 'Image Engine';

  @override
  String get onboardingDrawingSubtitle =>
      'Connect NovelAI API or a local ComfyUI Bridge.';

  @override
  String get onboardingDrawingEngineLabel => 'Engine';

  @override
  String get onboardingDrawingNovelaiKeyLabel => 'NovelAI API Key';

  @override
  String get onboardingDrawingNovelaiKeyHint =>
      'Paste Persistent API Token (pst-...)';

  @override
  String get onboardingDrawingConfiguredBadge => 'Configured';

  @override
  String get onboardingDrawingVerifyKey => 'Verify & Check Anlas';

  @override
  String get onboardingDrawingVerifying => 'Verifying...';

  @override
  String onboardingDrawingNaiVerified(String tier, int anlas) {
    return '$tier · $anlas Anlas';
  }

  @override
  String onboardingDrawingComfyVerified(
    int prompts,
    int resolutions,
    int params,
  ) {
    return 'Connected · Prompts $prompts / Resolutions $resolutions / Params $params';
  }

  @override
  String get onboardingDrawingKeyEmpty => 'Enter a NovelAI API Key first';

  @override
  String get onboardingLlmTitle => 'AI Assistant';

  @override
  String get onboardingLlmSubtitle =>
      'Connect a chat model for prompt crafting, library search, and canvas collaboration.';

  @override
  String get onboardingLlmQuickPresets => 'Choose Provider';

  @override
  String get onboardingLlmAddCustomProvider => 'New Custom';

  @override
  String get onboardingLlmAddModel => 'Add Model';

  @override
  String get onboardingLlmAddModelConfirm => 'Add';

  @override
  String get onboardingLlmEmptyModelsHint =>
      'Click Fetch Models after entering Base URL and API Key, or add a model ID manually.';

  @override
  String get onboardingLlmBaseUrlLabel => 'Base URL';

  @override
  String get onboardingLlmBaseUrlHint => 'https://api.openai.com/v1';

  @override
  String get onboardingLlmApiKeyHint => 'Enter provider API Key';

  @override
  String get onboardingLlmFetchModels => 'Fetch Models';

  @override
  String onboardingLlmFetchedCount(int count) {
    return 'Fetched $count models';
  }

  @override
  String get onboardingLlmDefaultModel => 'Default Chat Model';

  @override
  String get onboardingLlmModelIdHint => 'Enter or select model ID';

  @override
  String get onboardingLlmMissingFields => 'Enter base URL and API Key first';

  @override
  String get onboardingReopenTitle => 'Re-run Setup Guide';

  @override
  String get studioTourReopenTitle => 'Replay Workspace Tour';

  @override
  String get aboutSectionGuides => 'Guides';

  @override
  String get studioTourPhaseWorkspace => 'Workspace Tour';

  @override
  String get studioTourPhaseAssistant => 'Assistant Tour';

  @override
  String get studioTourSkip => 'Skip Tour';

  @override
  String get studioTourBack => 'Back';

  @override
  String get studioTourNext => 'Next';

  @override
  String get studioTourFinish => 'Finish';

  @override
  String studioTourStepCounter(int current, int total) {
    return '$current / $total';
  }

  @override
  String get studioTourPreviewBadge =>
      'Demo only — your settings stay unchanged';

  @override
  String get studioTourAccountTitle => 'Accounts, Switching & Refresh';

  @override
  String get studioTourAccountDesc =>
      'Tap the top status bar to refresh Anlas and V5 stamina. Open the account switcher to switch between NovelAI keys, refresh all balances, or add new keys.';

  @override
  String get studioTourEngineTitle => 'NovelAI / ComfyUI Switch';

  @override
  String get studioTourEngineDesc =>
      'Switch between NovelAI official API and local ComfyUI Bridge at the top of Parameters. Controls below automatically adapt to the selected engine.';

  @override
  String get studioTourEnginePreviewNovelAi => 'Preview NovelAI';

  @override
  String get studioTourEnginePreviewComfyUi => 'Preview ComfyUI';

  @override
  String get studioTourModelTitle => 'Model & Effort Selection';

  @override
  String get studioTourModelDesc =>
      'Open the model dropdown to choose NAI Diffusion V5, V4.5, and more. V5 models also let you toggle High and Medium effort to balance quality and speed.';

  @override
  String get studioTourResolutionPadTitle => 'Resolution · 2D Pad Mode';

  @override
  String get studioTourResolutionPadDesc =>
      'Drag the edges or corner of the 2D pad to resize smoothly in 64px steps, with a live indicator showing whether it stays Opus Free.';

  @override
  String get studioTourResolutionRatioTitle => 'Resolution · Ratio & MP Mode';

  @override
  String get studioTourResolutionRatioDesc =>
      'Switch to Ratio & MP mode to pick preset aspect ratios, enter a custom ratio, slide total megapixels, or lock the Opus Free limit.';

  @override
  String get studioTourSeedTitle => 'Seed Mode & Update Timing';

  @override
  String get studioTourSeedDesc =>
      'Tap the icon inside the seed field to open the seed menu: choose Random, Increase, or Fixed mode and Before/After generation timing.';

  @override
  String get studioTourPresetsTitle => 'Meet AI Assistant Presets';

  @override
  String get studioTourPresetsDesc =>
      'Tap Settings and go to Settings → AI Assistant → Presets to manage assistant personas, system prompts, enabled skills, tool access, and studio parameter permissions.';

  @override
  String get studioTourPresetsPath => 'Settings → AI Assistant → Presets';

  @override
  String get studioTourLibraryTitle => 'Meet Prompt Library';

  @override
  String get studioTourLibraryDesc =>
      'Tap the Library button in the sidebar or top bar to open your Prompt Library, organize character/style/scene combos by category or series, apply them in one tap, and sync across devices.';

  @override
  String get studioTourChatIntroTitle => 'AI Assistant Collaboration';

  @override
  String get studioTourChatIntroDesc =>
      'A sample conversation is loaded here. The assistant can write prompts, update studio parameters, search your library, and inspect canvas images (this sample is cleared automatically when the tour ends).';

  @override
  String get studioTourChatSessionsTitle => 'Top-Left · Session Manager';

  @override
  String get studioTourChatSessionsDesc =>
      'Tap the top-left menu button to browse sessions grouped by date, search and filter conversations, rename, or batch manage history.';

  @override
  String get studioTourChatRewindTitle => 'Top-Right · Branch Rewind';

  @override
  String get studioTourChatRewindDesc =>
      'Tap the top-right clock button (or press Esc twice on desktop) to open the multi-branch timeline, jump to any turn, or edit an earlier prompt to fork.';

  @override
  String get studioTourToggleEntry => 'Show Entry';

  @override
  String get studioTourToggleOpenPanel => 'Open Panel';

  @override
  String get studioTourToggleOpenMenu => 'Open Menu';

  @override
  String get studioTourToggleEnterPage => 'Open Page';

  @override
  String get studioTourChatNewSessionTitle => 'Top-Right · New Chat';

  @override
  String get studioTourChatNewSessionDesc =>
      'Tap the top-right compose button to start a fresh conversation anytime. Previous chats stay saved in Session Manager.';

  @override
  String get studioTourChatPlusTitle => 'Composer · Plus (+) Menu';

  @override
  String get studioTourChatPlusDesc =>
      'Tap + on the left of the input bar to attach images, videos, or text files, pick entries from your Prompt Library, or insert slash commands (/).';

  @override
  String get studioTourChatMentionTitle =>
      'Composer · Reference Library with @';

  @override
  String get studioTourChatMentionDesc =>
      'Type @ in the input bar to trigger Prompt Library autocomplete by category or series. Inserted chips automatically supply full tags to the assistant.';

  @override
  String get studioTourMentionDemoCharacterTitle =>
      'Sample Character · Silver-haired Girl';

  @override
  String get studioTourMentionDemoStyleTitle => 'Sample Style · Rainy Neon';

  @override
  String get studioTourMentionDemoSceneTitle => 'Sample Scene · Cyber Alley';

  @override
  String get studioTourChatModelPickerTitle =>
      'Model, Preset & Provider Picker';

  @override
  String get studioTourChatModelPickerDesc =>
      'Open the model picker to switch LLM models, adjust thinking effort, change Assistant Presets, and filter across multiple API providers in one place.';

  @override
  String get studioTourChatContextTitle => 'Context & Cache Monitor';

  @override
  String get studioTourChatContextDesc =>
      'The ring indicator shows live context window usage. Open it to inspect per-model token usage, prompt cache hit rate, and auto-compaction status.';

  @override
  String get studioTourDemoSessionTitle =>
      'Sample: Rainy Neon Character Illustration';

  @override
  String get studioTourDemoUser1 =>
      'Draw a half-body rainy neon street illustration using @[Sample Character] with strong warm/cool lighting contrast.';

  @override
  String get studioTourDemoThought1 =>
      'Loaded character traits from the library. Combining rainy neon reflections with a 3:4 portrait layout and V5 parameters.';

  @override
  String get studioTourDemoAssistant1 =>
      'I have prepared the prompt and updated the studio parameters:\n\n- **Atmosphere**: Rainy neon street, wet reflections, cyan & magenta rim lighting\n- **Layout**: 3:4 portrait (Opus Free), 28 steps\n\nYou can generate right away or tell me any tweaks you want.';

  @override
  String get studioTourDemoUser2 =>
      'Make it a slightly low-angle shot and add finer raindrop specular highlights.';

  @override
  String get studioTourDemoAssistant2 =>
      'Added `from below` framing and raindrop specular highlights, synced directly to the workbench on the left.';

  @override
  String get chatExportBundleTooltip => 'Export Context & Asset Bundle';

  @override
  String get chatExportDialogTitle => 'Export & Bundle';

  @override
  String get chatExportTabContext => 'Save Context';

  @override
  String get chatExportTabBundle => 'Pack Assets';

  @override
  String get chatExportSelectTurnsLabel => 'Conversation Turns';

  @override
  String chatExportSelectedCount(int selected, int total) {
    return '$selected / $total selected';
  }

  @override
  String get chatExportSelectAll => 'Select All';

  @override
  String get chatExportClearSelection => 'Clear';

  @override
  String chatExportTurnLabel(int index) {
    return 'Turn $index';
  }

  @override
  String chatExportChatImageBadge(int count) {
    return '$count img';
  }

  @override
  String get chatExportNoTurns => 'No conversation turns to export';

  @override
  String get chatExportFormatLabel => 'Format';

  @override
  String get chatExportIncludeThoughts => 'Include thoughts';

  @override
  String get chatExportIncludeToolCalls => 'Include tool calls & results';

  @override
  String get chatExportPathLabel =>
      'File name or workspace relative path (optional)';

  @override
  String get chatExportPathHintContext => 'Leave blank for context_exports/';

  @override
  String get chatExportPathHintBundle => 'Leave blank for exports/';

  @override
  String get chatExportSaveToWorkspace => 'Save to Workspace';

  @override
  String get chatExportSaveAsFile => 'Save As...';

  @override
  String get chatExportBundleContextOption =>
      'Include conversation (conversation.md)';

  @override
  String chatExportBundleChatImagesOption(int count) {
    return 'Include chat images ($count)';
  }

  @override
  String get chatExportBundleCanvasSection => 'Canvas Images';

  @override
  String get chatExportCanvasModeNone => 'None';

  @override
  String chatExportCanvasModeAll(int count) {
    return 'All ($count)';
  }

  @override
  String chatExportCanvasModeCustom(int selected) {
    return 'Custom ($selected)';
  }

  @override
  String get chatExportNoCanvasImages => 'No canvas images yet';

  @override
  String get chatExportPackToWorkspace => 'Pack to Workspace';

  @override
  String get chatExportSaveZip => 'Export ZIP';

  @override
  String get chatExportNothingSelected => 'Select at least one item to export';

  @override
  String chatExportContextSavedToast(int count, String path) {
    return 'Saved context ($count messages) to $path';
  }

  @override
  String chatExportBundleSavedToast(
    int chatCount,
    int canvasCount,
    String path,
  ) {
    return 'Packed $chatCount chat images and $canvasCount canvas images to $path';
  }

  @override
  String chatExportFailedToast(String error) {
    return 'Export failed: $error';
  }

  @override
  String get diagnosticsCopyEntry => 'Copy entry';

  @override
  String get devBoardSearchStoriesHint =>
      'Search stories by title, ID, or category';

  @override
  String get devBoardSearchNoMatches => 'No matching stories';

  @override
  String get devBoardToggleTheme => 'Theme';

  @override
  String get devBoardToggleLocale => 'Locale';

  @override
  String get devStoryTitleCoreButtons => 'Core · Buttons & Actions';

  @override
  String get devStoryTitleCoreBadges => 'Core · Badges & Avatars';

  @override
  String get devStoryTitleCoreForms => 'Core · Forms & Inputs';

  @override
  String get devStoryTitleCoreNavigation => 'Core · Navigation & Controls';

  @override
  String get devStoryTitleCoreContainers => 'Core · Containers & Empty States';

  @override
  String get devStoryTitleMotionStates => 'Motion · Stateful Transitions';

  @override
  String get devStoryTitleMotionReveal => 'Motion · Reveals & Staggers';

  @override
  String get devStoryTitleMotionCurves => 'Motion · Curves & Springs';

  @override
  String get devStoryTitleLayoutOverlaysTokens => 'Layout · Overlays & Tokens';

  @override
  String get devStoryTitleLayoutChrome => 'Layout · Chrome & Docks';

  @override
  String get devStoryTitleLayoutMediaDialogs => 'Layout · Media & Dialogs';

  @override
  String get devStoryTitleLayoutSurfaceDropdowns =>
      'Layout · Surfaces & Dropdowns';

  @override
  String get devStoryTitleLayoutPanGestures => 'Layout · Pan & Scale Gestures';

  @override
  String get devStoryTitleLayoutViewportHud => 'Layout · Viewport HUD';

  @override
  String get devStoryTitleSharedCloudSync => 'Shared · Cloud Sync & Banners';

  @override
  String get devStoryTitleSharedOnboardingSteps =>
      'Shared · Onboarding Step Rail';

  @override
  String get devStoryTitleSharedOnboardingCloudSync =>
      'Onboarding · Cloud Sync Step';

  @override
  String get devStoryTitleSharedOnboardingDrawing =>
      'Onboarding · Drawing Engine Step';

  @override
  String get devStoryTitleSharedOnboardingLlm =>
      'Onboarding · LLM Provider Step';

  @override
  String get devStoryTitleSettingsBillUsage => 'Settings · Billing & Usage';

  @override
  String get devStoryTitleSettingsModelsRailDock =>
      'Settings · Models, Rail & Dock';

  @override
  String get devStoryTitleSettingsSkillCard => 'Settings · Skill Card';

  @override
  String get devStoryTitleSettingsToolCard => 'Settings · Tool Card';

  @override
  String get devStoryTitleSettingsImageSaveTemplate =>
      'Settings · Image Save Template';

  @override
  String get devStoryTitleStudioChatSurfaces =>
      'Studio · Chat Branch, Error & Actions';

  @override
  String get devStoryTitleStudioAgentProcessTimeline =>
      'Studio · Agent Process Timeline';

  @override
  String get devStoryTitleStudioInpaint => 'Studio · Inpaint Controls';

  @override
  String get devStoryTitleStudioRewindGraph => 'Studio · Rewind Graph';

  @override
  String get devStoryTitleStudioControlsLibrary =>
      'Studio · Controls & Library';

  @override
  String get devStoryTitleStudioPromptInboxCard => 'Studio · Prompt Inbox Card';

  @override
  String get devStoryTitleStudioTagAutocompleteCard =>
      'Studio · Tag Autocomplete Card';

  @override
  String get devStoryTitleStudioSessionBoard => 'Studio · Session & Board';

  @override
  String get devStoryTitleStudioTourCoachCard => 'Studio · Tour Coach Card';

  @override
  String tokenInspectorShadowScaleBadge(String scale) {
    return 'Shadow $scale×';
  }

  @override
  String get tokenInspectorTapToToggle => 'Click to toggle debug override';

  @override
  String get tokenInspectorWcagFail => 'FAIL';

  @override
  String tokenInspectorSectionChromeColors(int count) {
    return 'AppChromeColors ($count)';
  }

  @override
  String tokenInspectorSectionBreakpoints(int count) {
    return 'Layout Breakpoints ($count)';
  }

  @override
  String tokenInspectorCurrentViewport(String width) {
    return 'Current viewport width: ${width}dp';
  }
}
