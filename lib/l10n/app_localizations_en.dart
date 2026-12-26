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
  String get settingsStreamingSubtitle =>
      'Show text as it is generated. Turn off to wait for the full response when the API does not support streaming.';

  @override
  String get settingsPromptToolUse => 'Prompt-based tool calling';

  @override
  String get settingsPromptToolUseSubtitle =>
      'Send tool definitions and results as chat text to bypass native tool protocol incompatibilities. Enable only when needed; reliability depends on the model following the format.';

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
  String chatContextShort(int percent) {
    return 'Context $percent%';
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
  String get chatContextExplanation =>
      'Estimated current request context, including system instructions, tools, summaries and notes; not cumulative session usage. Use /compact to compact manually.';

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
  String get appTitle => 'NovelAI Harness';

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
  String get needAnlas => 'Costs Anlas';

  @override
  String get v5Stamina => 'V5 Stamina';

  @override
  String get tabParameters => 'Parameters';

  @override
  String get tabPrompts => 'Prompts';

  @override
  String get tabInpaint => 'Inpaint';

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
  String get export => 'Export';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsThemeMode => 'Theme Mode';

  @override
  String get settingsThemeModeSubtitle =>
      'Switch between light/dark workspace; dark uses a Notion-minimal palette';

  @override
  String get themeModeSystem => 'Follow System';

  @override
  String get themeModeLight => 'Light';

  @override
  String get themeModeDark => 'Dark';

  @override
  String get settingsAccentSource => 'Accent Color';

  @override
  String get settingsAccentSourceSubtitle =>
      'Default Notion blue, or MD3 dynamic color from the current image';

  @override
  String get accentModeDefault => 'Default Blue';

  @override
  String get accentModeAdaptive => 'Follow Image';

  @override
  String get accentModeManual => 'Manual';

  @override
  String get settingsAccentVariant => 'Color Scheme';

  @override
  String get settingsAccentVariantSubtitle =>
      'MD3 DynamicScheme style, applies when accent follows image or manual seed';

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
  String get settingsAccentSeedSubtitle =>
      'Applies in Manual mode: open the picker to choose any color';

  @override
  String get settingsBackgroundMode => 'Background';

  @override
  String get settingsBackgroundModeSubtitle =>
      'Customize workspace canvas and surfaces: default, softly tinted by accent, or custom color';

  @override
  String get backgroundModeDefault => 'Default';

  @override
  String get backgroundModeFollowAccent => 'Follow Accent';

  @override
  String get backgroundModeCustom => 'Custom';

  @override
  String get settingsBackgroundLightColor => 'Light Background';

  @override
  String get settingsBackgroundDarkColor => 'Dark Background';

  @override
  String get settingsBackgroundColor => 'Canvas Background';

  @override
  String get settingsBackgroundReset => 'Reset';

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
  String get colorPickerHexLabel => 'Hex value';

  @override
  String get colorPickerHexInvalid => 'Invalid color, expected #RRGGBB';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageSubtitle =>
      'Change the interface language. Skills, prompts and your content keep their original text.';

  @override
  String get localeSystem => 'Follow System';

  @override
  String get localeChinese => '中文';

  @override
  String get localeEnglish => 'English';

  @override
  String get settingsUiZoom => 'UI Zoom';

  @override
  String settingsUiZoomSubtitle(String modifier) {
    return 'Scale the whole workspace; $modifier+= / $modifier+- to step, $modifier+0 to reset';
  }

  @override
  String get settingsSectionNovelaiService => 'NovelAI Service';

  @override
  String get settingsApiKeyTitle => 'NovelAI API Key';

  @override
  String get settingsApiKeySubtitle =>
      'Official API token (pst-...) for image generation and stamina sync';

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
  String get settingsFetchAllAccountInfo => 'Fetch Points & Stamina';

  @override
  String get settingsApiKeyFetchFailed => 'Fetch failed';

  @override
  String get settingsSectionWebSearch => 'Web Search';

  @override
  String get settingsAnySearchKeyTitle => 'AnySearch API Key';

  @override
  String get settingsAnySearchKeySubtitle =>
      'Optional key for the agent web search tools; anonymous access works with lower rate limits';

  @override
  String get settingsImageSaveTemplateTitle => 'Image Naming Template';

  @override
  String get settingsImageSaveTemplateSubtitle =>
      'Relative to the storage directory; shared by automatic and manual saves. Adds .png automatically.';

  @override
  String get settingsImageSaveTemplatePreview =>
      'Example path (relative to storage directory)';

  @override
  String get settingsImageSaveTemplateHelp =>
      'Wrap macros in braces; / or backslash separates folders. Dates use image creation time. Duplicates receive a number; originals share the folder with a _raw suffix. Invalid characters and long names are sanitized or truncated. Leave blank for the default.';

  @override
  String get settingsImageSaveMacroHelp =>
      'prefix: source prefix; type: generate / inpaint / ai_edit / upscale / comfyui; date / time / year / month / day: creation time; seed: seed; model: model ID (comfyui for ComfyUI); width / height / resolution: output size; steps / cfg / sampler / scheduler: generation parameters; prompt: base prompt (may contain private information). ComfyUI sampling parameters reflect the workbench, not unspecified workflow values.';

  @override
  String get settingsImageSaveMacros => 'Macro Reference';

  @override
  String get settingsImageSaveInsertMacro => 'Insert Macro';

  @override
  String get settingsImageSavePreset => 'Use Example';

  @override
  String get settingsImageSaveDefault => 'Default Names';

  @override
  String get settingsImageSaveByDate => 'Folders by Date';

  @override
  String get settingsImageSaveByModel => 'Folders by Month and Model';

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
  String get settingsSaveDirSubtitle =>
      'Generated images and metadata are saved to this path';

  @override
  String get settingsAndroidSaveDirSubtitle =>
      'Images and history use app-writable storage and survive restarts. Long-press an image and choose Save to folder to write into the public Pictures directory; with gallery export enabled, auto-saved images go there too. Uninstalling the app deletes its private images.';

  @override
  String get settingsSaveDirHint => 'Storage path...';

  @override
  String get settingsChooseButton => 'Choose';

  @override
  String get settingsAutoSaveTitle => 'Auto-save Generated Images';

  @override
  String get settingsAutoSaveSubtitleOn =>
      'Images are written to the storage directory automatically (metadata & watermark follow export settings)';

  @override
  String get settingsAutoSaveSubtitleOff =>
      'Images go to the cache directory (no watermark) first; save manually from the canvas, and cache beyond the history limit is pruned automatically';

  @override
  String get settingsGalleryExportTitle => 'Also Export to System Gallery';

  @override
  String get settingsExportFolderTitle => 'Export Folder';

  @override
  String get settingsExportFolderSubtitle =>
      'Auto-saved and manually exported images are written here, visible to other apps';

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
  String get settingsGalleryExportSubtitle =>
      'Auto-saved images are also written to the public Pictures/NovelAI folder (registered in MediaStore, visible to gallery and other apps)';

  @override
  String get settingsStreamPreviewTitle => 'Live Generation Preview';

  @override
  String get settingsStreamPreviewSubtitle =>
      'Receive and render intermediate denoising previews during generation (Stream Preview)';

  @override
  String get settingsImagePersistenceTitle => 'Image History Persistence';

  @override
  String get settingsImagePersistenceSubtitle =>
      'Restore canvas history images after app restart';

  @override
  String get settingsMaxImagesTitle => 'Max Persisted Images';

  @override
  String get settingsMaxImagesSubtitle =>
      'Cap the number of images kept in local canvas history';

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
  String get settingsTagAutocompleteTitle => 'Smart Tag Autocomplete';

  @override
  String get settingsTagAutocompleteSubtitle =>
      'Pop up suggestions from the 320k+ Danbooru dictionary while typing prompts';

  @override
  String get settingsDictUpdateTitle => 'Online Dictionary Update';

  @override
  String get settingsDictUpdateNowButton => 'Update Now';

  @override
  String get settingsDictAutoCheckTitle => 'Check for Updates at Startup';

  @override
  String get settingsDictAutoCheckSubtitle =>
      'Fetch the latest dictionary once daily in the background (ffdkj daily builds with new tags and Chinese translations)';

  @override
  String get settingsTagTranslationsTitle => 'Show Chinese Tag Meanings';

  @override
  String get settingsTagTranslationsSubtitle =>
      'Show Chinese translations in the suggestion list and the tag browser';

  @override
  String get settingsTagColorsTitle => 'Tag Category Highlight';

  @override
  String get settingsTagColorsSubtitle =>
      'Colorize artist, character, copyright and general tags in the prompt editor';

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
  String get settingsOpusSubtitle =>
      'Clamp default parameters into the free tier (pixels <= 1048576 and steps <= 28)';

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
  String get settingsModelImageOutput => 'Image Output (Drawing Model)';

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
    return 'Successfully fetched $_temp0';
  }

  @override
  String settingsFetchModelsSuccessWithEnriched(int count, int enrichedCount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count models',
      one: '1 model',
    );
    return 'Successfully fetched $_temp0, $enrichedCount matched with models.dev metadata';
  }

  @override
  String get settingsEndpointUrlNotConfigured => 'URL not configured';

  @override
  String settingsFullEndpoint(String endpoint) {
    return 'Full Endpoint: $endpoint';
  }

  @override
  String get settingsSectionProviderSelection => 'Provider Selection';

  @override
  String get settingsSectionProviderProfile => 'Provider Profile & Endpoint';

  @override
  String get settingsSectionModels => 'Models';

  @override
  String get settingsSectionImageEdit => 'AI Image Edit';

  @override
  String get settingsCurrentProvider => 'Current Provider';

  @override
  String get settingsCurrentProviderSubtitle =>
      'Select an AI provider to configure, or add a custom provider';

  @override
  String get settingsNewProviderButton => 'New';

  @override
  String get settingsDeleteCurrentProviderTooltip => 'Delete current provider';

  @override
  String get settingsProviderName => 'Provider Name';

  @override
  String get settingsProviderNameSubtitle =>
      'Custom label displayed in UI and dropdown menus';

  @override
  String get settingsProviderNameHint =>
      'e.g. DeepSeek / OpenAI / Local Ollama';

  @override
  String get settingsApiEndpointAndProtocol => 'API Endpoint & Protocol';

  @override
  String get settingsApiEndpointAndProtocolSubtitle =>
      'Service base URL and communication protocol format';

  @override
  String get settingsLlmApiKeyTitle => 'LLM API Key';

  @override
  String get settingsLlmApiKeySubtitle =>
      'Credentials required to access this provider';

  @override
  String get settingsThinkingParamFormat => 'Thinking Param Format';

  @override
  String get settingsThinkingParamFormatSubtitle =>
      'Different providers use different fields to toggle reasoning. Reasoning will be silently discarded if the format does not match; configure according to the upstream format for relays.';

  @override
  String get settingsModelsListTitle => 'Models';

  @override
  String get settingsModelsListSubtitle =>
      'Click a card to switch current model; use settings to adjust parameters and capability profiles';

  @override
  String get settingsFetchingModels => 'Fetching...';

  @override
  String get settingsFetchModelsOnline => 'Fetch Models Online';

  @override
  String get settingsImageEditModelTitle => 'Drawing Model';

  @override
  String get settingsImageEditModelSubtitle =>
      'Provider and model used by Inpaint \'AI Image Edit\' (drawing models only), independent of chat LLM; select a model with image output capabilities (e.g. nano banana / gpt-image)';

  @override
  String get settingsDropdownNotConfigured => 'Not Configured';

  @override
  String get settingsDropdownNoModelSelected => 'No Model Selected';

  @override
  String settingsImageEditUnrecognizedModel(String modelId) {
    return '$modelId (not recognized as drawing model)';
  }

  @override
  String get settingsImageEditTip =>
      'Image edit does not consume Anlas points, billing follows the drawing model provider; models without auto-detected capabilities can enable \'Image Output\' manually in model settings';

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
  String get settingsModelSortImageOutputFirst => 'Drawing Models First';

  @override
  String get settingsFilterImageOnly => 'Drawing Models Only';

  @override
  String get settingsFilterImageOnlyTooltip =>
      'Only show models with image output capabilities (e.g. nano banana / gpt-image)';

  @override
  String settingsModelCount(int current, int total) {
    return '$current / $total models';
  }

  @override
  String get settingsNoModelsInProvider => 'No models in current provider';

  @override
  String get settingsNoModelsInProviderDesc =>
      'Click \"Fetch Models Online\" or \"Add Model\" above';

  @override
  String settingsNoMatchingModels(String query) {
    return 'No models matching \"$query\"';
  }

  @override
  String get settingsBadgeBuiltin => 'Built-in';

  @override
  String get settingsBadgeCustom => 'Custom';

  @override
  String get settingsSectionPresetSelection => 'Preset Selection';

  @override
  String get settingsSectionPresetProfile => 'Preset Profile & System Prompt';

  @override
  String get settingsSectionAvailableSkills => 'Available Skills';

  @override
  String get settingsSectionEnabledTools => 'Enabled Tools';

  @override
  String get settingsSectionModifiableParams => 'Modifiable Parameters';

  @override
  String get presetCurrentPreset => 'Current Preset';

  @override
  String get presetCurrentPresetSubtitle =>
      'Select an Agent preset to configure (system prompt, available skills, tool and parameter permissions)';

  @override
  String get presetBadgeActiveDefault => 'Default';

  @override
  String get presetSetAsActiveDefault => 'Set as Default';

  @override
  String get presetNewButton => 'New';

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
      'You are a painting creation assistant powered by NovelAI Harness.';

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
  String get presetDisplayNameHint => 'e.g. V5 Natural Language Architect';

  @override
  String get presetDescription => 'Preset Description';

  @override
  String get presetDescriptionHint =>
      'e.g. Specialized in V5 natural language prose prompts...';

  @override
  String get presetSystemPrompt =>
      'System Prompt (serves as the primary root instruction for conversations)';

  @override
  String get presetSystemPromptHint =>
      'Enter the core persona and workflow guidelines for the AI assistant...';

  @override
  String get presetImportSkill => 'Import Skill';

  @override
  String get presetNewSkill => 'New Skill';

  @override
  String get presetNewCustomTool => 'New Custom Tool';

  @override
  String get presetParamPrompt => 'Prompt';

  @override
  String get presetParamNegativePrompt => 'Negative Prompt';

  @override
  String get presetParamModel => 'Model';

  @override
  String get presetParamResolution => 'Resolution';

  @override
  String get presetParamWidth => 'Width';

  @override
  String get presetParamHeight => 'Height';

  @override
  String get presetParamSteps => 'Steps';

  @override
  String get presetParamScale => 'CFG';

  @override
  String get presetParamCfgRescale => 'CFG Rescale';

  @override
  String get presetParamSampler => 'Sampler';

  @override
  String get presetParamNoiseSchedule => 'Noise Schedule';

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
  String get skillFieldId => 'ID';

  @override
  String get skillFieldIdHint => 'e.g. v5-architect';

  @override
  String get skillFieldName => 'Name';

  @override
  String get skillFieldNameHint => 'e.g. V5 Natural Language Architect';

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
  String get skillRawEditorHelp =>
      'Paste or edit standard SKILL.md (including YAML Frontmatter and Markdown Body):';

  @override
  String get skillImportFile => 'Choose file (.zip / .skill / .md)';

  @override
  String get skillImportFolder => 'Choose skill folder';

  @override
  String get skillImportPaste => 'Paste SKILL.md';

  @override
  String get skillPackageImportHelp =>
      'Import one skill containing SKILL.md, preserving scripts, references, assets and other files. ZIP wrappers are supported. Scripts are not executed. Use an archive on mobile.';

  @override
  String get skillPackageResourceHelp =>
      'Resources are retained when editing and read on demand. Scripts are read-only, never executed.';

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
  String get toolTooltipDelete => 'Delete Custom Tool';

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
    return 'e.g. Successfully executed and built result: $placeholder';
  }

  @override
  String get toolSave => 'Save Tool';

  @override
  String get toolNameEmptyError => 'Tool Name cannot be empty';

  @override
  String toolSchemaParseError(String error) {
    return 'Schema JSON parse failed: $error';
  }

  @override
  String get settingsSaveButton => 'Save Settings';

  @override
  String get settingsSubtitleGeneral =>
      'Configure NovelAI image generation credentials, local storage directory, and Opus free-tier protection.';

  @override
  String get settingsSubtitleModels =>
      'Manage LLM services by provider, fetch model lists online, and automatically match models.dev capability metadata.';

  @override
  String get settingsSubtitlePresets =>
      'Manage Agent presets, configure system prompts, on-demand Skill libraries, and image generation parameter permissions.';

  @override
  String get settingsSubtitleDefaults =>
      'Configure startup default image generation model, sampling algorithm, and step guidance.';

  @override
  String get settingsSubtitleBill =>
      'Track Token usage bills for each model by period, powered by the local incremental ledger.';

  @override
  String get settingsSectionModelAndSampler => 'Model & Sampler';

  @override
  String get settingsDefaultModelTitle => 'Default Model';

  @override
  String get settingsDefaultModelSubtitle =>
      'Default factory model used at application startup or after parameter reset';

  @override
  String get settingsDefaultSamplerTitle => 'Default Sampler';

  @override
  String get settingsDefaultSamplerSubtitle =>
      'Default denoising sampler used during image generation';

  @override
  String get settingsDefaultNoiseScheduleTitle => 'Default Noise Schedule';

  @override
  String get settingsDefaultNoiseScheduleSubtitle =>
      'Time step schedule algorithm used during denoising';

  @override
  String get settingsSectionDefaultStepsAndScale => 'Default Steps & Scale';

  @override
  String get settingsDefaultStepsTitle => 'Default Steps (Steps)';

  @override
  String get settingsDefaultStepsSubtitle => 'Initial sampling iteration steps';

  @override
  String get settingsDefaultScaleTitle => 'Default CFG Scale';

  @override
  String settingsDefaultScaleSubtitle(String scale) {
    return 'Prompt guidance scale (current: $scale)';
  }

  @override
  String get settingsSectionAgentLoop => 'Agent Loop';

  @override
  String get settingsAgentMaxTurnsTitle => 'Agent Max Turns';

  @override
  String get settingsAgentMaxTurnsSubtitle =>
      'Maximum tool chain call turns allowed per single conversation before automatically wrapping up';

  @override
  String get settingsSectionUsageBill => 'Usage Bill';

  @override
  String get billPeriodToday => 'Today';

  @override
  String get billPeriodLast7Days => 'Last 7 Days';

  @override
  String get billPeriodLast30Days => 'Last 30 Days';

  @override
  String get billPeriodAll => 'All';

  @override
  String billSummaryRequestsAndTokens(int requests, String tokens) {
    return '$requests requests · Total $tokens tokens';
  }

  @override
  String get billEmptyRecords => 'No usage records in this period';

  @override
  String get billTableHeaderModel => 'Model';

  @override
  String get billTableHeaderRequests => 'Requests';

  @override
  String get billTableHeaderInput => 'Input';

  @override
  String get billTableHeaderOutput => 'Output';

  @override
  String get billTableHeaderCacheRead => 'Cache Read';

  @override
  String get billTableHeaderHitRate => 'Hit Rate';

  @override
  String get billTableHeaderTotal => 'Total';

  @override
  String get billTableTotalRow => 'Total';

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
  String get billImageSourceNovelAi => 'NovelAI';

  @override
  String get billImageSourceInpaint => 'Inpaint';

  @override
  String get billImageSourceUpscale => 'Upscale';

  @override
  String get billImageSourceComfyUi => 'ComfyUI';

  @override
  String get billImageSourceAiEdit => 'AI Edit';

  @override
  String get billImageSourcePreview => 'Library Preview';

  @override
  String billImageCountUnit(int count) {
    return '$count';
  }

  @override
  String get paramsPageTitle => 'Parameters';

  @override
  String get paramsPageSubtitle =>
      'Adjust model, resolution, and sampling attributes';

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
      'Medium uses a fixed undesired content preset. This text is kept and returns on High.';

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
  String get paramsSeedModeRandomTitle => '1. Random';

  @override
  String get paramsSeedModeRandomSubtitle =>
      'Generate a new random seed on each image generation';

  @override
  String get paramsSeedModeIncreaseTitle => '2. Increase';

  @override
  String get paramsSeedModeIncreaseSubtitle =>
      'Increment seed value by 1 on each image generation';

  @override
  String get paramsSeedModeFixedTitle => '3. Fixed';

  @override
  String get paramsSeedModeFixedSubtitle => 'Keep current seed value unchanged';

  @override
  String get paramsSeedTimingGroup => 'Generation Timing';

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
  String get paramsStripMetadataSubtitle =>
      'Remove all generation parameters and steganography when exporting and copying';

  @override
  String get paramsAddWatermark => 'Add Watermark';

  @override
  String get paramsAddWatermarkSubtitle =>
      'Applies only on copy/download, not displayed on canvas';

  @override
  String get paramsKeepOriginalImage => 'Keep Original Image';

  @override
  String get paramsKeepOriginalImageSubtitle =>
      'Save an additional clean raw image (_raw.png) when saving generated images';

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
      'Positioned smartly on low-detail area';

  @override
  String get watermarkSmartPositionNoImage =>
      'No image on canvas for smart positioning';

  @override
  String get watermarkPositionTitle => 'Watermark Position';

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
  String get watermarkAutoPositionSubtitle =>
      'Analyze image on each composition and automatically place in lowest-detail area';

  @override
  String get watermarkAutoContrast => 'Auto Contrast';

  @override
  String get watermarkAutoContrastSubtitle =>
      'Automatically darken or brighten based on background luminance to ensure visibility';

  @override
  String get watermarkScalePercent => 'Watermark Scale (%)';

  @override
  String get watermarkOpacityPercent => 'Opacity (%)';

  @override
  String get watermarkMarginPercent => 'Margin (%)';

  @override
  String get watermarkBlindTitle => 'Blind Watermark';

  @override
  String get watermarkBlindSubtitle =>
      'Frequency-domain invisible watermark, invisible to the eye; extractable by pasting image in metadata dialog';

  @override
  String get watermarkBlindEnable => 'Enable';

  @override
  String get watermarkBlindTextHint => 'Signature / copyright text';

  @override
  String get watermarkBlindStrength => 'Blind Watermark Strength';

  @override
  String get watermarkLoadedImage => 'Watermark image loaded';

  @override
  String get watermarkEffectiveOnExport => 'Effective only upon copy/download';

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
  String get promptsPageSubtitle =>
      'Positive prompts, negative undesired content, and global fixed affixes';

  @override
  String get promptsCorePromptHint =>
      'Enter core tags or natural language prose, e.g.: 1girl, solo, silver hair, masterpiece...';

  @override
  String get promptsSwitchToTabbedMode => 'Switch to tabbed mode';

  @override
  String get promptsCustomUndesiredHint =>
      'Enter custom negative tags, e.g.: bad hands, blurry, extra limbs...';

  @override
  String get promptsSwitchToStackedMode => 'Switch to stacked mode';

  @override
  String get promptsTabbedPromptHint =>
      'Enter core tags or natural language prose, e.g.: 1girl, solo, silver hair...';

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
  String get promptsAffixesHint => 'Global fixed prefix & suffix affixes';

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
  String get charPromptPositionCustom => 'Custom';

  @override
  String get charPromptIsolationHint => 'Isolated character prompts';

  @override
  String get charPromptUnsupportedModel =>
      'Current model does not support character prompts (V4+ only). Settings below are kept but will not be used in generation.';

  @override
  String get charPromptEmptyTitle => 'No character prompts yet';

  @override
  String get charPromptEmptyDescription =>
      'Click Add Character above to choose a preset and start multi-character generation';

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
  String get affixPrefixTitle => 'Prefix (placed before main prompt)';

  @override
  String get affixResizePrefixTooltip =>
      'Drag to resize prefix height (double-click to reset)';

  @override
  String get affixSuffixTitle => 'Suffix (placed after main prompt)';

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
      'Fill prefix, suffix, and negative prompt from a saved style preset';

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
  String get annotHistoryTitle => 'History ';

  @override
  String get annotHistoryEmpty => 'No images';

  @override
  String get annotHistoryAddedAsReference =>
      'Added history image to canvas as reference';

  @override
  String get annotHistoryImportTooltip => 'Import local image as reference';

  @override
  String get annotHistoryImportImage => 'Import Image';

  @override
  String get inpaintPageTitle => 'Inpaint Settings';

  @override
  String get inpaintPageSubtitle =>
      'Inpainting & high-precision latent focus closeup';

  @override
  String get inpaintSectionMode => 'Inpaint Mode';

  @override
  String get inpaintModeFocus => 'Focus Closeup';

  @override
  String get inpaintModeFocusSubtitle => 'Supersampled lossless blend';

  @override
  String get inpaintModeStandard => 'Standard Inpaint';

  @override
  String get inpaintModeStandardSubtitle => 'Full canvas inpainting';

  @override
  String get inpaintModeAiEdit => 'AI Edit';

  @override
  String get inpaintModeAiEditSubtitle => 'External image model repaint';

  @override
  String get inpaintAiEditAspectRatio => 'Aspect Ratio';

  @override
  String get inpaintAiEditFollowSource => 'Match Source';

  @override
  String get inpaintAiEditResolution => 'Resolution';

  @override
  String get inpaintAiEditDefaultResolution => 'Default';

  @override
  String get inpaintAiEditTask => 'Task';

  @override
  String get inpaintAiEditTaskEdit => 'Standard Edit';

  @override
  String get inpaintAiEditTaskUpscale => 'Direct Upscale';

  @override
  String get inpaintAiEditTaskDecompose => 'Layer Decomposition';

  @override
  String get inpaintAiEditTaskSvgLayering => 'Layered SVG';

  @override
  String get inpaintAiEditThinkingLevel => 'Thinking Level';

  @override
  String get inpaintAiEditThinkingDefault => 'Default';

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
  String get inpaintStrength => 'Inpaint Strength';

  @override
  String get inpaintNoise => 'Noise';

  @override
  String get inpaintSectionInstruction => 'Edit Instructions';

  @override
  String get inpaintSectionPrompt => 'Prompt Settings';

  @override
  String get inpaintReuseMainPromptAsInstruction =>
      'Reuse main prompt as instruction';

  @override
  String get inpaintReuseMainPrompt => 'Reuse main prompt';

  @override
  String get inpaintCustomInstruction => 'Custom Instruction';

  @override
  String get inpaintCustomPrompt => 'Custom Inpaint Prompt';

  @override
  String get inpaintInstructionHint =>
      'Enter natural language instruction, e.g.: change background to sunset beach...';

  @override
  String get inpaintPromptHint => 'Enter inpaint positive prompt...';

  @override
  String get inpaintMainPrompt => 'Main Positive Prompt';

  @override
  String get inpaintMainNegativePrompt => 'Main Negative Prompt';

  @override
  String get inpaintReuseMainNegative => 'Reuse main negative prompt';

  @override
  String get inpaintCustomNegative => 'Custom Negative Prompt';

  @override
  String get inpaintNegativePromptHint => 'Enter inpaint negative prompt...';

  @override
  String get inpaintImageModel => 'Image Model';

  @override
  String get inpaintConsumeQuota => 'Consumes model quota';

  @override
  String get inpaintProvider => 'Provider';

  @override
  String get inpaintModel => 'Model';

  @override
  String get inpaintNoModelConfigured =>
      'No image model configured. Go to Settings -> Models -> AI Edit to select a model provider and model with image output capabilities (e.g. nano banana / gpt-image).';

  @override
  String get inpaintLatentFocusGeometry => 'Latent Focus Geometry';

  @override
  String get inpaintRequiresPoints => 'Requires Points';

  @override
  String get inpaintTargetSelection => 'Target Selection';

  @override
  String get inpaintContextCrop => 'Context Extension';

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
    return 'Context extension +${padding}px';
  }

  @override
  String get inpaintOverlayInProgress => 'Inpainting...';

  @override
  String get inpaintOverlayAiEditHint =>
      'AI Edit · Full image repaint, no region selection needed';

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
  String get inpaintRetry => 'Repair Again';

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
  String get inpaintParamsToggleTooltip => 'Inpaint Settings';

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
  String get settingsRtxScaleSubtitle =>
      'Used by the image context menu. Requires an NVIDIA RTX GPU; quality is controlled by NVIDIA Video Super Resolution settings.';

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
  String get paletteHintAdaptive =>
      'Follow Image is on: the theme accent updates automatically when the image changes';

  @override
  String get paletteHintManual =>
      'Click a swatch to set it as the theme accent; right-click to copy the hex value';

  @override
  String get paletteCustomColor => 'Custom Color';

  @override
  String get paletteAppliedAccent => 'Set as theme accent color';

  @override
  String get paletteCopiedHex => 'Hex value copied';

  @override
  String get paletteM3PreviewTitle => 'MD3 Scheme Preview';

  @override
  String get paletteM3PreviewLight => 'Light';

  @override
  String get paletteM3PreviewDark => 'Dark';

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
  String get canvasDeletedFromHistory => 'Image deleted from history';

  @override
  String get canvasActionClearHistory => 'Clear History';

  @override
  String get canvasClearedHistory => 'History cleared';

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
      'Enter annotation mode (Select / Pin / Full Image)';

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
  String get mobileTabStudio => 'Studio';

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
  String get metadataDimensionAuto => 'Auto';

  @override
  String metadataDimensions(String width, String height) {
    return 'Dimensions: $width x $height';
  }

  @override
  String get metadataModelUnknown => 'Unknown Model';

  @override
  String get metadataSamplerDefault => 'Default';

  @override
  String metadataModelAndSampler(String model, String sampler) {
    return 'Model: $model  ·  Sampler: $sampler';
  }

  @override
  String metadataSeedLabel(String seed) {
    return 'Seed: $seed';
  }

  @override
  String get metadataCharacterPromptsTitle => 'Character Prompts';

  @override
  String metadataCharacterIndex(int index) {
    return 'Character $index';
  }

  @override
  String metadataNegativePrefix(String negative) {
    return 'Negative: $negative';
  }

  @override
  String get metadataParametersTitle => 'Generation Parameters';

  @override
  String get metadataParamModel => 'Model';

  @override
  String get metadataParamUnknown => 'Unknown';

  @override
  String get metadataParamSampler => 'Sampler';

  @override
  String get metadataParamDefault => 'Default';

  @override
  String get metadataParamSteps => 'Steps';

  @override
  String get metadataParamSeed => 'Seed';

  @override
  String get metadataParamSeedRandom => 'Random';

  @override
  String get metadataParamNoiseSchedule => 'Noise Schedule';

  @override
  String get metadataParamQualityPreset => 'Quality Preset';

  @override
  String get metadataParamUcPreset => 'UC Preset';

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
  String get metadataImportSelectionHint =>
      'Unchecked or missing parameters stay unchanged.';

  @override
  String get metadataImportSelectAll => 'Select All';

  @override
  String get metadataImportSelectNone => 'Deselect All';

  @override
  String get metadataImportQuality => 'Quality Toggle and Preset';

  @override
  String dockAbortWithSteps(int current, int total) {
    return 'Abort Generation ($current/$total)';
  }

  @override
  String dockGenerateWithCost(int cost) {
    return 'Generate Image ($cost Anlas)';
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
  String get dockRefreshTooltip => 'Refresh stamina and points';

  @override
  String get dockSwitchApiKeyTooltip => 'Switch NovelAI Key';

  @override
  String get dockSwitchApiKeyTitle => 'Switch Account';

  @override
  String get dockRefreshAllAccountsTooltip =>
      'Fetch points & stamina for all keys';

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
  String get studioImportedReference => 'Imported reference image';

  @override
  String get boardPastedImage => 'Image pasted to board';

  @override
  String boardImportedReferenceNamed(String name) {
    return 'Imported reference image: $name';
  }

  @override
  String get boardAddedHistoryImage => 'History image added as board reference';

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
  String get boardToolRect => 'Selection Box';

  @override
  String get boardToolPoint => 'Pin Anchor';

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
  String get boardImageSendToInpaint => 'Send to Inpaint';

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
  String get boardNoteConnected => 'Connected';

  @override
  String get boardNoteTitle => 'Note';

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
  String get libraryCategorySidebarTitle => 'Categories';

  @override
  String libraryEntriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get libraryCategoryAll => 'All';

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
  String get libraryImportPrompt => 'Paste exported library JSON text:';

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
  String get libraryDeleteDialogTitle => 'Delete Prompt Combo';

  @override
  String libraryDeleteDialogMessage(String title) {
    return 'Are you sure you want to delete prompt combo \"$title\"? This action cannot be undone.';
  }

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
      'Click \"New Prompt Combo\" in top right to create your first combo';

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
  String get libraryMenuCopyPrompt => 'Copy Prompt';

  @override
  String get libraryMenuEdit => 'Edit';

  @override
  String get libraryCardApply => 'Apply to Workbench';

  @override
  String get libraryCardApplyStyle => 'Apply Style';

  @override
  String get libraryCardSendToAgentTooltip => 'Send to assistant input';

  @override
  String librarySentCharacterToAgent(String title) {
    return 'Sent character \"$title\" to assistant input';
  }

  @override
  String libraryApplyStyleSuccess(String title) {
    return 'Applied style preset: $title';
  }

  @override
  String get libraryCardAddAsCharacterTooltip =>
      'Add as workbench character card';

  @override
  String get libraryCardAddCharacter => '+ Character';

  @override
  String get libraryCardNoPreview => 'No Preview';

  @override
  String get libraryEditCustomCategoryOption => 'Custom...';

  @override
  String libraryEditPickImageFailed(String error) {
    return 'Failed to select image: $error';
  }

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
  String get libraryEditDialogTitleNew => 'New Prompt Combo';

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
  String get libraryEditWorkspaceStyleEmpty =>
      'Workbench prefix, suffix, and negative prompt are all empty';

  @override
  String get libraryEditStyleContentEmpty =>
      'Please enter at least one of prefix, suffix, or negative prompt';

  @override
  String get libraryEditFieldNegative => 'Negative Prompt';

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
  String get tagBrowserTitle => 'Danbooru Tag Inspiration Library';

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
  String get tagBrowserNoMatchingDesc =>
      'Try searching with different English or Chinese keywords';

  @override
  String get chatSessionManagementTooltip => 'Session Management';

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
  String get chatModelNoVisionBeforeSendNotice =>
      'Current model does not support image input, please switch to a multimodal model before sending';

  @override
  String get chatInputHint => 'Message...';

  @override
  String get chatCharacterMentionHeader => 'Library Characters';

  @override
  String get chatLinkedCharacterRemoveTooltip => 'Remove linked character';

  @override
  String get chatSendTooltip => 'Send (Enter)';

  @override
  String get chatSendingTooltip => 'Replying';

  @override
  String get chatThinkingLabel => 'Thinking:';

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
  String get chatConceiving => 'Conceiving...';

  @override
  String get chatRemoveAttachmentTooltip => 'Remove attachment';

  @override
  String get chatAddAttachmentTooltip => 'Add attachment';

  @override
  String get rewindBackTooltip => 'Back to Chat (ESC)';

  @override
  String get rewindTitle => 'Rewind Checkpoints';

  @override
  String get rewindEscExit => 'ESC to Exit';

  @override
  String get rewindDescription =>
      'Select a turn to rewind. That message returns to the input for editing. This turn and everything after it are discarded. Nothing is sent until you send it.';

  @override
  String get rewindEmptyTitle =>
      'No chat checkpoints available to rewind in current session';

  @override
  String get rewindBackAction => 'Back to Chat';

  @override
  String get rewindLatestBadge => '(Latest)';

  @override
  String rewindSelectedTurn(int index) {
    return 'Selected turn #$index';
  }

  @override
  String get rewindSelectPrompt => 'Please select a turn to rewind above';

  @override
  String get rewindCancelButton => 'Cancel';

  @override
  String get rewindConfirmButton => 'Rewind to This Checkpoint';

  @override
  String rewindDiscardSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Undoes $count later turns; returns this message to input',
      one: 'Undoes 1 later turn; returns this message to input',
    );
    return '$_temp0';
  }

  @override
  String get rewindRestoreOnlySummary =>
      'Returns this message to input without sending';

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
  String rewindToolCallsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tools',
      one: '1 tool',
    );
    return '$_temp0';
  }

  @override
  String get sessionRenameTitle => 'Rename Session';

  @override
  String get sessionRenameHint => 'Enter a new session name...';

  @override
  String get sessionSave => 'Save';

  @override
  String get sessionCancel => 'Cancel';

  @override
  String get sessionDeleteTitle => 'Delete Session';

  @override
  String sessionDeleteConfirm(String title) {
    return 'Are you sure you want to permanently delete session \"$title\"? This action cannot be undone.';
  }

  @override
  String get sessionDeleteConfirmButton => 'Delete';

  @override
  String sessionDateFormat(int month, int day, String time) {
    return '$month/$day $time';
  }

  @override
  String get sessionBackTooltip => 'Back to Chat';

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
  String get sessionDeleteAction => 'Delete';

  @override
  String sessionMessageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
    );
    return '$_temp0';
  }

  @override
  String get sessionGroupToday => 'Today';

  @override
  String get sessionGroupYesterday => 'Yesterday';

  @override
  String get sessionGroupLast7Days => 'Last 7 Days';

  @override
  String get sessionGroupEarlier => 'Earlier';

  @override
  String get sessionFilterAll => 'All';

  @override
  String get sessionFilterEmpty => 'Empty';

  @override
  String get sessionInvertSelection => 'Invert';

  @override
  String get askCardDefaultHeader => 'Question for User';

  @override
  String get askCardPendingConfirm => 'Pending Confirmation';

  @override
  String get askCardCancel => 'Cancel';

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
  String get llmProtocolOpenAiResponses => 'Response (/responses)';

  @override
  String get llmProtocolAnthropicMessages => 'Message (/messages)';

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
  String get libraryCatCustom => 'Custom...';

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
      'Slash commands do not support attached images. Send a normal chat message instead.';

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
      'No base image to repair. Select or generate an image first.';

  @override
  String get vmInpaintNoMask =>
      'Select or paint the region to repair on the inpaint canvas first.';

  @override
  String get vmInpaintNoApiKey =>
      'NovelAI API Key not configured. Enter the token in Settings.';

  @override
  String get vmInpaintRunning => 'Running local inpaint...';

  @override
  String get vmInpaintDone => 'Local inpaint complete';

  @override
  String vmInpaintFailed(String error) {
    return 'Inpaint failed: $error';
  }

  @override
  String get vmAiEditNoImage =>
      'No base image to edit. Select or generate an image first.';

  @override
  String get vmAiEditNoModel =>
      'No image-editing model configured. Pick an image-model provider and model in Settings → Models.';

  @override
  String vmAiEditNoKey(String provider) {
    return 'Image-model provider \"$provider\" has no API Key configured. Fill it in Settings first.';
  }

  @override
  String get vmAiEditEmptyPrompt =>
      'Enter the AI full-image edit instruction first (inpaint page prompt, or turn off \"Reuse workbench prompt\" and fill it in).';

  @override
  String get vmAiEditRunning =>
      'Running AI full-image edit (image model processing, usually takes tens of seconds)...';

  @override
  String get vmAiEditDone => 'AI full-image edit complete';

  @override
  String vmAiEditDoneLayers(int count) {
    return 'AI edit complete: $count layers generated';
  }

  @override
  String vmAiEditDoneSvg(int count) {
    return 'AI edit complete: $count SVG file(s) exported';
  }

  @override
  String vmAiEditDoneLayersAndSvg(int layers, int svgs) {
    return 'AI edit complete: $layers layer(s) and $svgs SVG file(s) exported';
  }

  @override
  String vmAiEditFailed(String error) {
    return 'AI full-image edit failed: $error';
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
      'Rewound to a past moment. Later chat and parameter changes were reverted.';

  @override
  String get vmRewindChatOnly =>
      'Rewound to a past moment. Later chat and edits were reverted.';

  @override
  String get vmRewindToInput =>
      'That message is back in the input. Later chat was discarded. Nothing was sent.';

  @override
  String get vmRewindToInputWithParams =>
      'That message is back in the input. Later chat and parameter changes were discarded. Nothing was sent.';

  @override
  String get vmHistoryDeleted => 'Image deleted from history';

  @override
  String get vmHistoryCleared => 'History cleared';

  @override
  String get vmMetadataApplied => 'Image metadata applied to workbench';

  @override
  String vmPresetSwitched(String name, String description) {
    return 'Switched preset: [$name]\n$description';
  }

  @override
  String vmCharacterDefaultName(int index) {
    return 'Character $index';
  }

  @override
  String get vmNewCharacterName => 'New Character';

  @override
  String get slashHelpHeader => 'Slash command reference:';

  @override
  String get slashDescHelp => 'Show the command help list';

  @override
  String get slashDescParams =>
      'Show the workbench\'s current effective generation parameters';

  @override
  String get slashDescPreset => 'Switch the current Agent preset';

  @override
  String get slashDescSkill => 'Load and run a professional skill on demand';

  @override
  String get slashDescSys =>
      'Inject a mid-conversation system instruction (takes effect next turn, keeps prompt cache)';

  @override
  String get slashDescNai =>
      'Quick-generate an illustration, supports --landscape/--portrait/--square/--wallpaper orientation flags';

  @override
  String get slashDescUpscale => 'Upscale the current image';

  @override
  String get slashDescTag => 'Query official Danbooru tag suggestions';

  @override
  String get slashDescAccount => 'Query account tier and the V5 stamina pool';

  @override
  String get slashDescCompact =>
      'Manually compact the conversation context (earlier messages replaced by a summary, originals kept)';

  @override
  String get slashDescNew => 'Create a new blank session (optional title)';

  @override
  String get slashDescUndo =>
      'Move the last user message back to the input (nothing is sent; replies and parameter changes roll back)';

  @override
  String get slashDescRename => 'Rename the current session';

  @override
  String get slashDescSessions => 'List saved sessions';

  @override
  String get slashDescClear => 'Clear the chat history';

  @override
  String get slashArgsName => '<name>';

  @override
  String get slashArgsPrompt => '<prompt>';

  @override
  String get slashArgsKeyword => '<keyword>';

  @override
  String get slashArgsTitle => '<title>';

  @override
  String get slashArgsInstruction => '<instruction>';

  @override
  String get slashSysUsage =>
      'Usage: /sys <system instruction> (takes effect on the next turn without invalidating prior cache)';

  @override
  String get slashSysActiveIntro =>
      'Active mid-conversation system instructions:';

  @override
  String get chatSystemInstructionLabel => 'System instruction';

  @override
  String get slashPresetListIntro => 'Available presets:';

  @override
  String get slashPresetUsage => 'Usage: /preset <preset name or ID>';

  @override
  String slashPresetNotFound(String query) {
    return 'Preset \"$query\" not found. Type /preset to list available presets.';
  }

  @override
  String get slashSkillListIntro => 'Available skills:';

  @override
  String get slashSkillUsage => 'Usage: /skill <skill name or ID>';

  @override
  String slashSkillLoaded(
    String name,
    String description,
    String systemPrompt,
  ) {
    return '[Skill loaded] $name\n$description\n\n$systemPrompt';
  }

  @override
  String slashSkillNotFound(String query) {
    return 'Skill \"$query\" not found. Type /skill to list available skills.';
  }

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
  String get slashNewNoTitle =>
      'New session created. Start a fresh conversation!';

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
  String get slashSessionsEmpty => 'No saved sessions yet.';

  @override
  String slashSessionsHeader(int count) {
    return 'Saved sessions ($count total, sorted by recent use):';
  }

  @override
  String slashSessionMsgCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
    );
    return '$_temp0';
  }

  @override
  String get slashSessionCurrentMarker => ' [current]';

  @override
  String slashSessionsMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more sessions',
      one: '1 more session',
    );
    return '…… $_temp0 in the session manager view.';
  }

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
      '• V5 stamina quota exhausted; generation will consume Anlas at full price';

  @override
  String get slashAccountFailed =>
      'Failed to query account info. Check the API Key settings.';

  @override
  String get slashTagUsage => 'Usage: /tag <keyword> (e.g. /tag silver)';

  @override
  String slashTagNotFound(String query) {
    return 'No tags found for \"$query\".';
  }

  @override
  String slashTagSuggestions(String query, String list) {
    return 'Tag suggestions (\"$query\"):\n$list';
  }

  @override
  String get slashUpscaleDone => 'Upscale executed';

  @override
  String get slashNaiUsage => 'Usage: /nai <prompt>';

  @override
  String slashNaiDone(String path, int width, int height, int seed) {
    return 'Illustration generated: $path\nSize: ${width}x$height, seed: $seed';
  }

  @override
  String get slashNaiDoneFallback => 'done';

  @override
  String slashUnknown(String cmd) {
    return 'Unknown command \"$cmd\". Type /help for available commands.';
  }

  @override
  String get vmSlashParamsTitle => 'Workbench generation parameters:';

  @override
  String get promptTokenLabel => 'Token';

  @override
  String get promptTokenEstimated => '~';

  @override
  String get promptTokenEstimatedTooltip =>
      'V3 uses a CLIP heuristic estimate, for reference only';

  @override
  String get promptTokenBreakdownPrompt => 'Prompt';

  @override
  String get promptTokenBreakdownFixedAffixes => 'Fixed affixes';

  @override
  String get promptTokenBreakdownQualityTags => 'Quality tags';

  @override
  String get promptTokenBreakdownCharacters => 'Characters';

  @override
  String get promptTokenBreakdownNegativePrompt => 'Negative prompt';

  @override
  String get promptTokenBreakdownUcPreset => 'UC preset';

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
  String get comfySamplerLabel => 'Sampler';

  @override
  String get comfySchedulerLabel => 'Scheduler';

  @override
  String get comfyFollowWorkflow => 'Follow workflow';

  @override
  String get comfyOptionsPendingHint =>
      'Connect to ComfyUI to fetch the available samplers and schedulers';

  @override
  String get settingsSectionComfy => 'ComfyUI Mode';

  @override
  String get settingsComfyEnabledTitle => 'Enable ComfyUI mode';

  @override
  String get settingsComfyEnabledDesc =>
      'Drive a local or LAN ComfyUI via the PromptToolkit AI Bridge; quality/UC presets and token limit counting are disabled in this mode';

  @override
  String get settingsComfyBaseUrlTitle => 'Server address';

  @override
  String get settingsComfyBaseUrlHint => 'http://192.168.1.20:8188';

  @override
  String get settingsComfyNodeIdsTitle => 'Target node IDs (optional)';

  @override
  String get settingsComfyNodeIdsHint =>
      'Leave empty to use the first registered node in the workflow';

  @override
  String get settingsComfyPromptNodeHint => 'Prompt Panel node ID';

  @override
  String get settingsComfyResolutionNodeHint => 'Resolution Master node ID';

  @override
  String get settingsComfyParamsNodeHint => 'Params Panel node ID';

  @override
  String get settingsCacheMode => 'Prompt cache format';

  @override
  String get settingsCacheModeAuto => 'Automatic';

  @override
  String get settingsCacheModeOff => 'No cache hints';

  @override
  String get settingsCacheModeDesc =>
      'Automatic recognizes direct OpenAI and Anthropic models on OpenRouter only. Confirm proxy compatibility first; omitting hints does not disable automatic upstream caching.';

  @override
  String get settingsCacheRetention => 'Cache retention';

  @override
  String get settingsCacheRetentionShort => 'Default';

  @override
  String get settingsCacheRetentionLong => 'Extended';

  @override
  String get settingsCacheRetentionDesc =>
      'Requires endpoint support: OpenAI 24h / Anthropic 1h. Pricing may change.';

  @override
  String get settingsCacheAffinity => 'Session affinity headers';

  @override
  String get settingsCacheAffinityOff => 'Do not send';

  @override
  String get settingsCacheAffinityDesc =>
      'Enable only when supported by the gateway. Helps route a session to the same cache; hits are not guaranteed.';

  @override
  String get settingsCachePolicy => 'Prompt cache';

  @override
  String get settingsCacheTierOff => 'Off';

  @override
  String get settingsCacheTierStandard => 'Standard (Default)';

  @override
  String get settingsCacheTierLong => 'Extended (1h / 24h)';

  @override
  String get settingsCacheAdvanced => 'Advanced cache compatibility';

  @override
  String get settingsCacheFormatOverride => 'Cache format override';

  @override
  String get settingsCacheAffinityAuto => 'Auto';

  @override
  String get settingsCacheAffinityDisabled => 'Off';

  @override
  String get chatQueueSteer => 'Steer';

  @override
  String get chatQueueFollowUp => 'Follow-up';

  @override
  String get chatQueueSteerTooltip =>
      'Interrupt after current tool turn (Ctrl+Enter)';

  @override
  String get chatQueueFollowUpTooltip =>
      'Queue after current run finishes (Enter)';

  @override
  String get chatQueueSendTooltip => 'Queue message';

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
  String get settingsTabGeneral => 'General';

  @override
  String get settingsTabModels => 'Models';

  @override
  String get settingsTabPresets => 'Presets';

  @override
  String get settingsTabDefaults => 'Defaults';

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
  String get settingsSectionContextManagement => 'Context management';

  @override
  String get settingsAutoCompaction => 'Automatic compaction';

  @override
  String get settingsAutoCompactionHint =>
      'Keep recent messages and summarize older content without deleting the original history.';

  @override
  String get settingsBackgroundCompaction => 'Background compaction';

  @override
  String get settingsBackgroundCompactionHint =>
      'Start compaction at 70% of the safe context window; wait only when the limit is reached.';

  @override
  String get settingsAgentPersistentImages => 'Persist image attachments';

  @override
  String get settingsAgentPersistentImagesHint =>
      'Image attachments from earlier turns are re-sent to the vision model every turn instead of being collapsed; this noticeably increases token usage and may break prompt caching.';

  @override
  String get settingsCompactionProvider => 'Compaction provider';

  @override
  String get settingsCompactionProviderHint =>
      'Use the main model if no separate model is selected or available. Compaction requests are billed separately.';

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
  String get inpaintSelectionLabel => 'Inpaint selection';

  @override
  String get promptsTransparentBackground => 'Transparent background';

  @override
  String get promptsQualityTags => 'Quality tags';

  @override
  String get skillFileUnreadable => 'Cannot read the selected file.';

  @override
  String get promptsPositiveTitle => 'Prompt';

  @override
  String get promptsNegativeTitle => 'Undesired content';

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
      'The SKILL.md YAML header must be a mapping of fields.';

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
  String get promptsUcPreset => 'UC preset';

  @override
  String get referenceImageBadge => 'REF';

  @override
  String get toolFallbackName => 'Tool';

  @override
  String get chatAssistantLabel => 'AI Assistant';

  @override
  String get chatCopyMessageTooltip => 'Copy message';

  @override
  String get chatCopiedTooltip => 'Copied';

  @override
  String get chatEditAndRewindTooltip => 'Edit & rewind following messages';

  @override
  String get chatRewindToHereTooltip => 'Rewind to this reply';

  @override
  String get chatScrollToBottomTooltip => 'Scroll to bottom';

  @override
  String get chatEmptyWelcomeTitle => 'What would you like to create?';

  @override
  String get chatEmptySuggestionDraw => 'Design a scene and generate an image';

  @override
  String get chatEmptySuggestionRefine =>
      'Refine current prompt tags & weights';

  @override
  String get chatEmptySuggestionAnalyze =>
      'Analyze the canvas image and suggest edits';

  @override
  String get chatToolArgsLabel => 'Arguments';

  @override
  String get chatToolOutputLabel => 'Output';

  @override
  String get settingsFrameRateLimit => 'Frame Rate Limit';

  @override
  String get settingsFrameRateLimitSubtitle =>
      'Cap the maximum render FPS on high-refresh displays to reduce GPU raster load and jank';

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
  String get libraryReturn => 'Back';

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
  String get settingsModelPriceOutput => 'Output';

  @override
  String get settingsModelPriceCacheRead => 'Cache Read';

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
  String get presetCopyPrompt => 'Copy Prompt';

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
  String get skillImportFileDesc =>
      'Supports .zip, .skill packages, or a single SKILL.md file';

  @override
  String get skillImportFolderDesc =>
      'Import a local folder containing SKILL.md and resources';

  @override
  String get skillImportPasteDesc => 'Paste SKILL.md text directly and parse';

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
  String get settingsSectionLibrarySync => 'Library Cloud Sync';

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
  String get librarySyncDialogSubtitle =>
      'Sync prompt combos and deduplicated preview images via Cloudflare Workers + D1.';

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
  String get librarySyncStatusUnconfigured => 'Not Configured';

  @override
  String get librarySyncStatusConfigured => 'Configured';

  @override
  String get librarySyncStatusConnected => 'Connected';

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
  String get librarySyncOverwriteSectionHint =>
      'Use only when resolving conflicts or resetting a library';

  @override
  String get librarySyncForcePushHint =>
      'Overwrite cloud with local library (extra cloud items will be deleted)';

  @override
  String get librarySyncForcePullHint =>
      'Replace local library with cloud copy (unsynced local edits will be lost)';

  @override
  String get librarySyncOverwriteConfirmButton => 'Confirm Overwrite';

  @override
  String get librarySyncEndpointSubtitle =>
      'Your deployed Cloudflare Worker URL';

  @override
  String get librarySyncTokenSubtitle =>
      'Matches SYNC_TOKEN Secret configured on the Worker';

  @override
  String get librarySyncNamespaceSubtitle =>
      'Isolate multiple libraries (defaults to default)';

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
  String get notificationSourceInpaint => 'Inpaint';

  @override
  String get notificationSourceAgent => 'Agent';

  @override
  String get notificationSourceAccount => 'Account';

  @override
  String get notificationSourceComfyUi => 'ComfyUI';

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
  String get settingsSubtitleExtensions =>
      'Manage skill packages (drag & drop ZIP import) and external MCP servers via CodeMode';

  @override
  String get extensionsSegmentSkills => 'Skills';

  @override
  String get extensionsSegmentMcp => 'MCP Servers';

  @override
  String get skillFilterAll => 'All';

  @override
  String get skillFilterBuiltin => 'Built-in';

  @override
  String get skillFilterCustom => 'Custom';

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
  String get skillBuiltinOverrideHint =>
      'Editing a built-in skill saves a local override that can be reset at any time.';

  @override
  String get skillDropHintTitle =>
      'Drop .zip / .skill / .md or a skill folder here to import';

  @override
  String get skillDropHintSubtitle =>
      'Supports standard Agent Skills archives (single or multi-skill bundles) as well as buttons below';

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
  String get skillResourcePreviewEmpty =>
      'Click a resource file above to preview its contents';

  @override
  String skillResourceBinaryHint(int bytes) {
    return 'Binary resource ($bytes bytes), stored inside the managed skill package.';
  }

  @override
  String get skillManageLibraryButton => 'Manage Skills';

  @override
  String get skillDuplicateAndEnable => 'Duplicate Preset & Enable';

  @override
  String get presetAllowMcpTools => 'Allow MCP Tools (CodeMode)';

  @override
  String get presetAllowMcpToolsHint =>
      'Connected MCP server tools are indexed in CodeMode secondary tools and invoked via describe_tools & run_pipeline without bloating top-level schemas.';

  @override
  String get mcpCodeModeNotice =>
      'Connected MCP tools are indexed lazily through CodeMode (describe_tools + run_pipeline), keeping top-level function schemas lean and prompt caches stable.';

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
  String get mcpEmptySubtitle =>
      'Supports Streamable HTTP / SSE (all platforms) and local Stdio commands (desktop), or paste standard mcpServers JSON.';

  @override
  String get mcpStatusConnected => 'Connected';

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
  String get mcpDialogNewTitle => 'Add MCP Server';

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
  String get mcpFieldCommand => 'Executable Command';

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
  String get mcpImportJsonHelp =>
      'Compatible with Claude Desktop / Cursor / Antigravity mcpServers JSON format. Existing IDs will be updated.';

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
  String get inpaintToolPan =>
      'Pan view (H / Hold Space / Middle or Right drag)';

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
  String get sidebarTabReference => 'Ref';

  @override
  String get tabReference => 'Precise Reference';

  @override
  String get referencePageSubtitle =>
      'Guide character appearance, art style, and outfit (+5 Anlas per ref)';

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
  String get referenceEmptyDescription =>
      'Drop, pick, or paste images to guide generations. V5 supports Character, Style, and Outfit references with Strength up to 5.0.';

  @override
  String get referenceTypeLabel => 'Reference Type';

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
  String get referenceV5InpaintHint =>
      'Inpainting with Precise Reference is not yet supported on V5.';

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
  String get vibePageSubtitle =>
      'Transfer visual vibe and aesthetics (first 4 slots free; V4/V4.5 encode +2 Anlas)';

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
  String get vibeEmptyDescription =>
      'Drop images or official .naiv4vibe / .naiv4vibebundle files. Pre-encoded files reuse cached vectors with 0 encode cost.';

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
  String get pasteDialogSubtitle =>
      'Choose what to do with the clipboard image (press 1-4 for quick select)';

  @override
  String get pasteMetadataDetected => 'Generation metadata found';

  @override
  String get pasteMetadataNone => 'Plain image';

  @override
  String get pasteActionReadMetadata => 'Inspect Image Metadata';

  @override
  String get pasteActionReadMetadataSubtitle =>
      'View prompts, seed, and sampling settings with one-click apply';

  @override
  String get pasteActionPrecise => 'Add to Precise Reference';

  @override
  String get pasteActionPreciseSubtitle =>
      'Add to Precise Reference for character, style, or outfit guidance';

  @override
  String get pasteActionPreciseUnsupportedSubtitle =>
      'Unsupported by current model (requires V5 / V4.5)';

  @override
  String get pasteActionVibe => 'Add to Vibe Transfer';

  @override
  String get pasteActionVibeSubtitle =>
      'Add to Vibe Transfer to transfer visual vibe and aesthetics';

  @override
  String get pasteActionVibeUnsupportedSubtitle =>
      'Not available on V5 (requires V4.5 / V4 / V3)';

  @override
  String get pasteActionBoard => 'Import to Canvas Board';

  @override
  String get pasteActionBoardSubtitle =>
      'Place on the freeform annotation board for reference or review';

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
      'No Precise Reference or Vibe mounted in workbench';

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
  String get libraryInboxAskAgentAll => 'Organize All with Agent';

  @override
  String get libraryInboxAskAgentOne => 'Organize with Agent';

  @override
  String get libraryInboxManualConvert => 'Create Entry';

  @override
  String get libraryInboxClearAll => 'Clear';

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
  String get libraryInboxAgentBusy =>
      'Agent is currently busy, please try again later';

  @override
  String get libraryInboxAgentPromptAll =>
      'Please organize all items in the prompt library inbox: call prompt_library(action: \"list_inbox\") first, inspect each item via read_inbox (main prompt, character prompts, and image), extract and deduplicate reusable presets into the formal library (use preview_inbox_id to reuse staged images as previews), and clean up processed items via delete_inbox.';

  @override
  String libraryInboxAgentPromptOne(String id) {
    return 'Please organize inbox item $id: call prompt_library(action: \"read_inbox\", inbox_id: \"$id\") to inspect its main prompt, character prompts, and image, extract reusable presets into the formal library (use preview_inbox_id: \"$id\" for preview images), and delete the processed inbox item via delete_inbox.';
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
      'Auto-rerun previews after split';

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
  String get libraryInboxAddCharacter => 'Add Character';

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
  String get libraryEditFieldCharacters => 'Character Prompts';

  @override
  String get libraryEditImportWorkspaceChars => 'Import Workbench Characters';

  @override
  String get libraryEditWorkspaceCharsEmpty =>
      'No enabled character prompts in workbench';

  @override
  String get libraryEditFieldLinkedEntries => 'Linked Entries';

  @override
  String get libraryEditAddLinkedEntry => 'Link Entry';

  @override
  String get libraryEditLinkedEntryEmpty => 'No other library entries to link';

  @override
  String get libraryEditLinkedEntryHint =>
      'Link to a character or matching preset';

  @override
  String libraryCardCharacterPromptBadge(int count) {
    return 'Chars ×$count';
  }

  @override
  String libraryCardLinkedLabel(String title) {
    return 'Linked: $title';
  }

  @override
  String librarySentComboToAgent(String title) {
    return 'Sent \"$title\" to Agent input';
  }

  @override
  String get settingsSectionInboxOrganizer => 'Library Background Organizer';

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
  String get settingsProviderApplyCacheToAll => 'Apply to all models';

  @override
  String settingsProviderApplyCacheDone(int count) {
    return 'Applied cache policy to $count models';
  }

  @override
  String get settingsAgentImageRetentionTitle => 'History image policy';

  @override
  String get settingsAgentImageRetentionPerTurn => 'Collapse each turn';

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
  String get skillBadgePinned => 'Pinned';

  @override
  String chatSessionCacheActiveHitRate(String rate) {
    return 'Active hit $rate%';
  }

  @override
  String chatSessionCacheDriftCount(int count) {
    return '$count mid-session resets';
  }

  @override
  String get chatSessionCacheAffinityHint =>
      'Mid-session cache resets detected; enable session affinity headers for this model/provider';

  @override
  String get settingsDiscardChanges => 'Discard';

  @override
  String get libraryInboxOrganizerThinkingEffortTitle => 'Thinking Effort';

  @override
  String get libraryInboxOrganizerThinkingEffortDefault => 'Default';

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
  String get librarySeriesDissolveConfirmTitle => 'Dissolve Series';

  @override
  String librarySeriesDissolveConfirmMessage(String name) {
    return 'Dissolve series \"$name\"? Entries will not be deleted.';
  }

  @override
  String get librarySeriesAllBack => 'All';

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
  String get chatLibraryPickerAll => 'All';

  @override
  String get chatLibraryPickerSeriesTab => 'Series';

  @override
  String get chatLibraryPickerEmpty => 'No library entries';

  @override
  String get chatLibraryPickerInsertSeries => 'Link Series';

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
  String get chatLibraryMentionExpandSeries => 'View forms';

  @override
  String get chatLibraryMentionBackToAll => 'Back';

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
  String get pasteActionImg2Img => 'Use for Img2Img';

  @override
  String get pasteActionInpaint => 'Use for Inpaint';

  @override
  String get metadataSendToImg2Img => 'Use for Img2Img';

  @override
  String get metadataSendToInpaint => 'Use for Inpaint';

  @override
  String get inpaintImportImage => 'Import Image';

  @override
  String get pasteActionImportToCanvas => 'Import to Canvas';

  @override
  String get canvasImportedToCanvas => 'Imported to canvas';

  @override
  String get metadataImportToCanvas => 'Import to Canvas';

  @override
  String get settingsSectionSemanticSearch => 'Semantic Search & Rerank';

  @override
  String get settingsSemanticPresetTitle => 'Quick Preset';

  @override
  String get settingsSemanticPresetApply => 'Apply Preset';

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
  String get settingsSemanticSyncNow => 'Sync Now';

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
      'Tag search uses local vector pack first; used for related tags & artists';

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
  String get settingsDanbooruVectorIndexUrlTitle => 'Vector Pack URL';

  @override
  String get settingsDanbooruVectorIndexImport => 'Import';

  @override
  String get settingsDanbooruVectorIndexDownload => 'Download';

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
  String get settingsTabCloudSync => 'Cloud Sync';

  @override
  String get cloudSyncSidebarLabel => 'Sync';

  @override
  String get cloudSyncSidebarTooltip => 'Cloud Sync';

  @override
  String get cloudSyncQuickSyncNow => 'Sync Now';

  @override
  String get cloudSyncOpenSettings => 'Sync Settings';

  @override
  String get cloudSyncStatusSection => 'Connection & Status';

  @override
  String get cloudSyncConnectionSection => 'Cloudflare Worker Connection';

  @override
  String get cloudSyncScopesSection => 'Sync Modules';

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
  String get cloudSyncScopeUsageLedger => 'Token Usage Ledger';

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
  String get cloudSyncRunGc => 'Clean Orphan Blobs';

  @override
  String cloudSyncGcDone(int count) {
    return 'Removed $count unreferenced cloud blobs';
  }

  @override
  String cloudSyncWorkerV2Ready(
    String version,
    int entries,
    int blobs,
    String sizeMb,
  ) {
    return 'Worker v$version · $entries entries · $blobs blobs ($sizeMb MB)';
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
  String get cloudSyncDiffActionDownload => 'Download';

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
  String cloudSyncDiffFooterSummary(
    int upload,
    int download,
    int delete,
    int skip,
  ) {
    return 'Upload $upload · Download $download · Delete $delete · Skip $skip';
  }

  @override
  String get cloudSyncDiffNoMatchingItems => 'No changes match this filter';

  @override
  String get cloudSyncHistoryButton => 'Sync History';

  @override
  String get cloudSyncHistoryTitle => 'Cloud Sync History';

  @override
  String get cloudSyncHistoryEmpty => 'No sync history yet';

  @override
  String get cloudSyncHistoryModeAuto => 'Auto';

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
  String get cloudSyncRecentActivity => 'Recent';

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
  String get cloudSyncDiffEmptyValue => 'None';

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
  String chatModelErrorRetryHistory(int count) {
    return 'Retry history ($count)';
  }

  @override
  String get settingsSectionMobileDock => 'Mobile Bottom Dock';

  @override
  String get settingsMobileDockBehaviorTitle => 'Composer Entry';

  @override
  String get settingsMobileDockModeMerged => 'Merged (Hold)';

  @override
  String get settingsMobileDockModeExpanded => 'Expanded';

  @override
  String get settingsMobileDockReset => 'Reset';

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
  String get settingsGroupAssistant => 'Assistant';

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
  String chatTimelineFooterErrors(int errorCount) {
    return '$errorCount action(s) failed';
  }

  @override
  String get chatTimelineFooterCompleted => 'Completed';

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
      'Preview generation returned empty bytes.';

  @override
  String get organizerPreviewSaveFailed =>
      'Failed to save preview image to disk.';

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
    return 'Auto-rerun preview: $state';
  }

  @override
  String get organizerLogEnabled => 'On';

  @override
  String get organizerLogDisabled => 'Off';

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
}
