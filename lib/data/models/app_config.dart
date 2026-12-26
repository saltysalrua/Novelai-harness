import 'package:novelai_harness/core/harness/mcp/mcp_models.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/data/models/cloud_sync_models.dart';
import 'package:novelai_harness/data/models/mobile_dock_config.dart';
import 'package:novelai_harness/data/models/novelai_api_key_profile.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/semantic_search_models.dart';

export 'package:novelai_harness/data/models/mobile_dock_config.dart';
export 'package:novelai_harness/data/models/novelai_api_key_profile.dart';

/// 主题模式偏好 (跟随系统 / 亮色 / 深色)
///
/// 纯 Dart 枚举，不依赖 Flutter Material 的 [ThemeMode]；
/// 由 UI 层负责映射 (见 ui/core/theme/theme_mode_controller.dart)。
/// 阶段 3 颜色清洗完成前出厂默认锁定亮色，避免半黑半白视觉破损。
enum AppThemeModePreference { system, light, dark }

/// 存储字符串 → 枚举 (未知/缺失值一律回退亮色，保持旧行为)
AppThemeModePreference parseThemeModePreference(String? raw) => switch (raw) {
  'system' => AppThemeModePreference.system,
  'dark' => AppThemeModePreference.dark,
  _ => AppThemeModePreference.light,
};

/// 枚举 → 存储字符串
String themeModePreferenceStorage(AppThemeModePreference mode) =>
    switch (mode) {
      AppThemeModePreference.system => 'system',
      AppThemeModePreference.light => 'light',
      AppThemeModePreference.dark => 'dark',
    };

/// 语言偏好 (跟随系统 / 中文 / English)
///
/// 纯 Dart 枚举，不依赖 Flutter 的 [Locale]；
/// 由 UI 层负责映射 (见 ui/core/locale/app_locale_controller.dart)。
enum AppLocalePreference { system, zh, en }

/// 存储字符串 → 枚举 (未知/缺失值一律回退跟随系统，保持旧行为)
AppLocalePreference parseLocalePreference(String? raw) => switch (raw) {
  'zh' => AppLocalePreference.zh,
  'en' => AppLocalePreference.en,
  _ => AppLocalePreference.system,
};

/// 枚举 → 存储字符串
String localePreferenceStorage(AppLocalePreference locale) => switch (locale) {
  AppLocalePreference.system => 'system',
  AppLocalePreference.zh => 'zh',
  AppLocalePreference.en => 'en',
};

/// 主题强调色来源 (默认 Notion 蓝 / 跟随当前图片自适应 / 手动指定种子色)
///
/// 纯 Dart 枚举；种子色推导与主题注入见 ui/core/theme/md3_accent.dart。
enum AppAccentMode { defaultBlue, adaptive, manual }

/// 存储字符串 → 枚举 (未知/缺失值回退默认蓝，保持旧行为)
AppAccentMode parseAccentMode(String? raw) => switch (raw) {
  'adaptive' => AppAccentMode.adaptive,
  'manual' => AppAccentMode.manual,
  _ => AppAccentMode.defaultBlue,
};

/// 枚举 → 存储字符串
String accentModeStorage(AppAccentMode mode) => switch (mode) {
  AppAccentMode.defaultBlue => 'default',
  AppAccentMode.adaptive => 'adaptive',
  AppAccentMode.manual => 'manual',
};

/// MD3 动态取色方案 (与 material_color_utilities Variant 一一对应)
///
/// tonalSpot 为 Android 12/13 Material You 默认方案。
enum AppAccentVariant {
  tonalSpot,
  vibrant,
  expressive,
  content,
  neutral,
  monochrome,
  rainbow,
  fruitSalad,
}

/// 存储字符串 → 枚举 (未知/缺失值回退 tonalSpot)
AppAccentVariant parseAccentVariant(String? raw) => switch (raw) {
  'vibrant' => AppAccentVariant.vibrant,
  'expressive' => AppAccentVariant.expressive,
  'content' => AppAccentVariant.content,
  'neutral' => AppAccentVariant.neutral,
  'monochrome' => AppAccentVariant.monochrome,
  'rainbow' => AppAccentVariant.rainbow,
  'fruit_salad' => AppAccentVariant.fruitSalad,
  _ => AppAccentVariant.tonalSpot,
};

/// 枚举 → 存储字符串
String accentVariantStorage(AppAccentVariant variant) => switch (variant) {
  AppAccentVariant.tonalSpot => 'tonal_spot',
  AppAccentVariant.vibrant => 'vibrant',
  AppAccentVariant.expressive => 'expressive',
  AppAccentVariant.content => 'content',
  AppAccentVariant.neutral => 'neutral',
  AppAccentVariant.monochrome => 'monochrome',
  AppAccentVariant.rainbow => 'rainbow',
  AppAccentVariant.fruitSalad => 'fruit_salad',
};

/// 种子色存储文本 (#RRGGBB) → ARGB 整型；非法/空文本返回 null
int? parseSeedColorText(String? raw) {
  if (raw == null) return null;
  final hex = raw.startsWith('#') ? raw.substring(1) : raw;
  if (hex.length != 6) return null;
  final rgb = int.tryParse(hex, radix: 16);
  if (rgb == null) return null;
  return 0xFF000000 | rgb;
}

/// ARGB 整型 → 种子色存储文本 (#RRGGBB)；null 返回 null
String? seedColorText(int? argb) {
  if (argb == null) return null;
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// UI 缩放合法范围 (80% ~ 175%)，与 AppUiZoomController 共用的单一事实源
const double kMinUiZoom = 0.8;
const double kMaxUiZoom = 1.75;

/// UI 缩放安全档位：钳到合法范围并防御 NaN/无穷 (损坏的持久化值回退 1.0)
double clampUiZoomValue(double value) {
  if (value.isNaN || value.isInfinite) return 1.0;
  return value.clamp(kMinUiZoom, kMaxUiZoom).toDouble();
}

/// 帧率上限合法档位（0 = 不限制，正整数 = 目标 FPS）
const List<int> kSupportedMaxFrameRates = [0, 30, 60, 90, 120, 144];
const int kMinFrameRate = 24;
const int kMaxFrameRateLimit = 240;

/// 帧率上限安全档位：0 或负数归一化为 0（不限制），其余钳到 24~240 FPS
int clampMaxFrameRateValue(int value) {
  if (value <= 0) return 0;
  return value.clamp(kMinFrameRate, kMaxFrameRateLimit);
}

/// 界面背景色来源 (默认 Notion 纸本/暗灰 / 跟随强调色柔和微染 / 自定义背景色)
///
/// 纯 Dart 枚举；四层背景与对比度推导见 ui/core/theme/md3_accent.dart。
enum AppBackgroundMode { defaultNotion, followAccent, custom }

/// 存储字符串 → 枚举 (未知/缺失值回退默认 Notion 背景)
AppBackgroundMode parseBackgroundMode(String? raw) => switch (raw) {
  'follow_accent' => AppBackgroundMode.followAccent,
  'custom' => AppBackgroundMode.custom,
  _ => AppBackgroundMode.defaultNotion,
};

/// 枚举 → 存储字符串
String backgroundModeStorage(AppBackgroundMode mode) => switch (mode) {
  AppBackgroundMode.defaultNotion => 'default',
  AppBackgroundMode.followAccent => 'follow_accent',
  AppBackgroundMode.custom => 'custom',
};

/// 全局配置数据模型
class AppConfig {
  // NovelAI 设置
  final String novelAiKey;

  /// 已保存的多个 NovelAI API Key 账号列表（空列表表示兼容旧单 Key 模式）
  final List<NovelAiApiKeyProfile> novelAiKeys;

  /// 当前激活的 NovelAI API Key ID（对应 [novelAiKeys] 中某一项的 `id`）
  final String activeNovelAiKeyId;

  /// AnySearch 网络搜索 API Key (可选，空 = 匿名访问限流更低)
  final String anySearchApiKey;
  final NaiModel defaultModel;
  final NaiSampler defaultSampler;
  final NoiseSchedule defaultNoiseSchedule;
  final ResolutionPreset defaultResolution;
  final int customWidth;
  final int customHeight;
  final int defaultSteps;
  final double defaultScale;
  final double defaultCfgRescale;
  final bool opusFreeMode;

  /// 主题模式偏好 (跟随系统/亮色/深色)，由 AppThemeModeController 映射到 MaterialApp
  final AppThemeModePreference themeMode;

  /// 主题强调色来源 (默认蓝/跟随图片/手动种子)，由 AppAccentController 映射到主题
  final AppAccentMode accentMode;

  /// MD3 取色方案 (accentMode 非 defaultBlue 时生效)
  final AppAccentVariant accentVariant;

  /// 手动模式下的种子色 (存储为 #RRGGBB 文本，null = 未指定)
  final String? accentSeedColor;

  /// 背景色来源 (默认 Notion / 跟随强调色微染 / 自定义背景色)
  final AppBackgroundMode backgroundMode;

  /// 自定义亮色模式画布背景色 (#RRGGBB，null = 使用默认暖纸 #F6F5F4)
  final String? customLightBackgroundColor;

  /// 自定义深色模式画布背景色 (#RRGGBB，null = 使用默认暗灰 #191919)
  final String? customDarkBackgroundColor;

  /// 语言偏好 (跟随系统/中文/English)，由 AppLocaleController 映射到 MaterialApp
  final AppLocalePreference localePreference;

  /// 全局 UI 缩放系数 (浏览器式 Ctrl+=/- 整体缩放)，1.0 = 100%；
  /// 由 AppUiZoomController 在 MaterialApp 根节点 Transform 生效
  final double uiZoom;

  /// 移动端 Stage A 底部悬浮栏自定义配置（行为模式、图标排序与显隐）
  final MobileDockConfig mobileDockConfig;

  /// 最大渲染帧率上限（`0` = 不限制，跟随显示器原生刷新率）；
  /// 由 AppFrameRateController 与 AppWidgetsFlutterBinding 协同生效
  final int maxFrameRate;
  final bool enableStreamPreview;
  final bool enableTagAutocomplete;
  final bool showTagTranslations;
  final bool showTagCategoryColors;
  final bool enableTagDictionaryAutoUpdate;
  final bool enableImagePersistence;
  final int maxPersistentImages;

  /// 自动保存生成图片：开启时生图直接写入本地存储目录；
  /// 关闭时先生成到缓存目录 (无水印)，由用户在画板右下角手动保存
  final bool autoSaveImages;

  /// 安卓专用：自动保存的成品同时写入系统公共图片库
  /// (MediaStore `Pictures/NovelAI/...`)，相册与文件管理器立即可见。
  /// 仅在 Android 平台生效，其他平台忽略。
  final bool androidGalleryExport;

  /// 安卓自选导出目录的 SAF 树 URI (content://...)，空 = 未选择。
  /// 选择后原生侧持久化读写授权，成品直接写入该目录，其他应用可见。
  final String androidExportTreeUri;

  final String prefixPrompt;
  final String suffixPrompt;
  final String negativePrompt;
  final String saveDirectory;

  /// 相对于 saveDirectory 的目录/文件名宏模板；空串使用默认命名。
  final String imageSaveTemplate;
  final bool stripMetadata;
  final bool enableWatermark;
  final bool keepOriginalImage;
  final WatermarkConfig watermarkConfig;

  /// Windows RTX 本地放大倍率 (2 / 4)，默认 2 倍。
  final int rtxUpscaleScale;

  // ComfyUI 模式 (经 PromptToolkit AI Bridge 驱动本地/局域网 ComfyUI 生图)
  /// 是否启用 ComfyUI 模式：开启后生图改走 Bridge，
  /// 质量词/UC 预设拼接与 Token 上限计数全部旁路
  final bool comfyUiEnabled;

  /// ComfyUI 服务地址 (支持局域网地址，方便手机等设备连接)
  final String comfyUiBaseUrl;

  /// 目标节点 ID 覆盖 (空 = 自动取注册表第一个)
  final String comfyUiPromptNodeId;
  final String comfyUiResolutionNodeId;
  final String comfyUiParamsNodeId;

  /// ComfyUI 采样器 (空 = 跟随工作流，不下发；
  /// 可选值实时来自服务器 /object_info，如 euler / dpmpp_2m)
  final String comfyUiSampler;

  /// ComfyUI 噪声调度器 (空 = 跟随工作流，不下发；
  /// 如 normal / karras / exponential)
  final String comfyUiScheduler;

  // 全域云同步设置 (Cloudflare Workers + D1, Protocol v2)
  final String promptSyncEndpoint;
  final String promptSyncToken;
  final String promptSyncNamespace;
  final bool promptSyncAutoEnabled;
  final int promptSyncAutoIntervalMinutes;
  final List<String> cloudSyncEnabledScopes;
  final bool cloudSyncSecretsE2ee;
  final String cloudSyncE2eePassphrase;
  final bool cloudSyncIncludeSessionImages;
  final int cloudSyncDailyRequestBudget;

  /// 聚合后的全域云同步配置视图
  CloudSyncConfig get cloudSyncConfig => CloudSyncConfig(
    endpoint: promptSyncEndpoint,
    token: promptSyncToken,
    namespace: promptSyncNamespace,
    autoSyncEnabled: promptSyncAutoEnabled,
    autoSyncIntervalMinutes: promptSyncAutoIntervalMinutes,
    enabledScopes: CloudSyncScope.parseIdList(
      cloudSyncEnabledScopes,
      fallbackToDefault: false,
    ),
    syncSecretsE2ee: cloudSyncSecretsE2ee,
    e2eePassphrase: cloudSyncE2eePassphrase,
    includeSessionImages: cloudSyncIncludeSessionImages,
    dailyRequestBudget: cloudSyncDailyRequestBudget,
  );

  // 语义向量检索与重排设置 (Embedding / Rerank / Danbooru 控流)
  final SemanticSearchConfig semanticSearch;

  // LLM 设置 (多供应商配置)
  final List<LlmProviderConfig> llmProviders;
  final String activeLlmProviderId;

  /// AI 整图编辑：绘图模型供应商与模型 ID (独立于对话 LLM，可为空 = 未配置)
  final String imageEditProviderId;
  final String imageEditModelId;

  /// Agent 单次对话最大工具调用轮数 (达到后自动收尾)
  final int agentMaxTurns;
  final bool agentCompactionEnabled;
  final bool agentBackgroundCompaction;

  /// 图片持久发送：历史轮次图片不再折叠为占位符，每轮重发给视觉模型
  final bool agentPersistentImages;

  /// 缓存优先近期历史图片保留上限 (0 = 每轮折叠，> 0 = 活跃会话内保留最近 N 张不击穿前缀)
  final int agentRetainedHistoryImages;
  final String compactionProviderId;
  final String compactionModelId;

  // 词库待整理区后台整理 Agent 配置 (留空 = 跟随主模型)
  final String inboxOrganizerProviderId;
  final String inboxOrganizerModelId;

  /// 后台整理模型思考强度 (留空 = 使用该模型默认思考强度；非空时为 ThinkingEffort.id)
  final String inboxOrganizerThinkingEffort;
  final bool inboxAutoRerunPreview;

  /// 禁止后台整理 Agent 拆分出的分类名列表 (空 = 允许全部标准分类)
  final List<String> inboxOrganizerExcludedCategories;

  /// 后台整理 Agent 附加的系统预设 ID（置顶叠加，内置词库整理规则始终生效；留空 = 仅内置规则）
  final String inboxOrganizerPresetId;

  /// 后台整理 Agent 额外自定义指令 (可选，注入整理系统提示词末尾)
  final String inboxOrganizerCustomInstructions;

  // Agent 预设 (多预设配置)
  final List<AgentPreset> presets;
  final String activePresetId;

  // 自定义 Skill 库、自定义 Tool 库与 MCP 服务列表
  final List<Skill> customSkills;
  final List<CustomAgentTool> customTools;
  final List<McpServerConfig> mcpServers;

  /// 当前可用的 NovelAI API Key 列表（兼容旧单 Key 模式）
  List<NovelAiApiKeyProfile> get effectiveNovelAiKeys {
    if (novelAiKeys.isNotEmpty) return novelAiKeys;
    final single = novelAiKey.trim();
    if (single.isEmpty) return const [];
    return [
      NovelAiApiKeyProfile(id: NovelAiApiKeyProfile.defaultId, apiKey: single),
    ];
  }

  /// 当前激活的 NovelAI API Key 配置项（未配置时返回 null）
  NovelAiApiKeyProfile? get activeNovelAiKeyProfile {
    final list = effectiveNovelAiKeys;
    if (list.isEmpty) return null;
    for (final item in list) {
      if (item.id == activeNovelAiKeyId) return item;
    }
    return list.first;
  }

  /// 当前激活的 NovelAI API Key ID（空串表示尚未配置任何 Key）
  String get effectiveActiveNovelAiKeyId => activeNovelAiKeyProfile?.id ?? '';

  /// 当前激活的 LLM 供应商配置
  LlmProviderConfig get activeLlmProvider {
    final list = llmProviders.isNotEmpty
        ? llmProviders
        : LlmProviderConfig.defaultProviders;
    return list.firstWhere(
      (p) => p.id == activeLlmProviderId,
      orElse: () => list.first,
    );
  }

  /// AI 整图编辑供应商 (未配置或找不到时返回 null)
  LlmProviderConfig? get imageEditProvider {
    if (imageEditProviderId.isEmpty || imageEditModelId.isEmpty) return null;
    final list = llmProviders.isNotEmpty
        ? llmProviders
        : LlmProviderConfig.defaultProviders;
    for (final p in list) {
      if (p.id == imageEditProviderId) return p;
    }
    return null;
  }

  /// AI 整图编辑模型配置 (供应商存在且模型列表里有对应模型时返回)
  LlmModelConfig? get imageEditModel {
    final provider = imageEditProvider;
    if (provider == null) return null;
    for (final m in provider.models) {
      if (m.id == imageEditModelId) return m;
    }
    return null;
  }

  /// 当前激活的 Agent 预设
  AgentPreset get activePreset {
    final list = presets.isNotEmpty ? presets : BuiltinPresets.all;
    return list.firstWhere(
      (p) => p.id == activePresetId,
      orElse: () => list.first,
    );
  }

  // 向后兼容快捷访问属性
  double get llmTemperature => activeLlmProvider.activeModel.temperature;

  const AppConfig({
    this.novelAiKey = '',
    this.novelAiKeys = const [],
    this.activeNovelAiKeyId = '',
    this.anySearchApiKey = '',
    this.defaultModel = NaiModel.v5Full,
    this.defaultSampler = NaiSampler.kEuler,
    this.defaultNoiseSchedule = NoiseSchedule.karras,
    this.defaultResolution = ResolutionPreset.portrait,
    this.customWidth = 832,
    this.customHeight = 1216,
    this.defaultSteps = 28,
    this.defaultScale = 5.0,
    this.defaultCfgRescale = 0.0,
    this.opusFreeMode = true,
    this.themeMode = AppThemeModePreference.light,
    this.accentMode = AppAccentMode.defaultBlue,
    this.accentVariant = AppAccentVariant.tonalSpot,
    this.accentSeedColor,
    this.backgroundMode = AppBackgroundMode.defaultNotion,
    this.customLightBackgroundColor,
    this.customDarkBackgroundColor,
    this.localePreference = AppLocalePreference.system,
    this.uiZoom = 1.0,
    this.mobileDockConfig = const MobileDockConfig(),
    this.maxFrameRate = 0,
    this.enableStreamPreview = true,
    this.enableTagAutocomplete = true,
    this.showTagTranslations = true,
    this.showTagCategoryColors = true,
    this.enableTagDictionaryAutoUpdate = true,
    this.enableImagePersistence = true,
    this.maxPersistentImages = 50,
    this.autoSaveImages = false,
    this.androidGalleryExport = true,
    this.androidExportTreeUri = '',
    this.prefixPrompt = '',
    this.suffixPrompt = '',
    this.negativePrompt = '',
    this.saveDirectory = '',
    this.imageSaveTemplate = '',
    this.stripMetadata = false,
    this.enableWatermark = false,
    this.keepOriginalImage = false,
    this.watermarkConfig = const WatermarkConfig(),
    this.rtxUpscaleScale = 2,
    this.comfyUiEnabled = false,
    this.comfyUiBaseUrl = 'http://127.0.0.1:8188',
    this.comfyUiPromptNodeId = '',
    this.comfyUiResolutionNodeId = '',
    this.comfyUiParamsNodeId = '',
    this.comfyUiSampler = '',
    this.comfyUiScheduler = '',
    this.promptSyncEndpoint = '',
    this.promptSyncToken = '',
    this.promptSyncNamespace = 'default',
    this.promptSyncAutoEnabled = false,
    this.promptSyncAutoIntervalMinutes = 0,
    this.cloudSyncEnabledScopes = const [
      'prompt_library',
      'prompt_inbox',
      'agent_bundle',
      'preferences',
      'usage_ledger',
      'provider_profiles',
    ],
    this.cloudSyncSecretsE2ee = false,
    this.cloudSyncE2eePassphrase = '',
    this.cloudSyncIncludeSessionImages = false,
    this.cloudSyncDailyRequestBudget =
        CloudSyncConfig.defaultDailyRequestBudget,
    this.semanticSearch = const SemanticSearchConfig(),
    this.llmProviders = const [],
    this.activeLlmProviderId = 'deepseek',
    this.imageEditProviderId = '',
    this.imageEditModelId = '',
    this.agentMaxTurns = 30,
    this.agentCompactionEnabled = true,
    this.agentBackgroundCompaction = true,
    this.agentPersistentImages = false,
    this.agentRetainedHistoryImages = 3,
    this.compactionProviderId = '',
    this.compactionModelId = '',
    this.inboxOrganizerProviderId = '',
    this.inboxOrganizerModelId = '',
    this.inboxOrganizerThinkingEffort = '',
    this.inboxAutoRerunPreview = false,
    this.inboxOrganizerExcludedCategories = const [],
    this.inboxOrganizerPresetId = '',
    this.inboxOrganizerCustomInstructions = '',

    this.presets = const [],
    this.activePresetId = 'v5-architect-preset',
    this.customSkills = const [],
    this.customTools = const [],
    this.mcpServers = const [],
  });

  AppConfig copyWith({
    String? novelAiKey,
    List<NovelAiApiKeyProfile>? novelAiKeys,
    String? activeNovelAiKeyId,
    String? anySearchApiKey,
    NaiModel? defaultModel,
    NaiSampler? defaultSampler,
    NoiseSchedule? defaultNoiseSchedule,
    ResolutionPreset? defaultResolution,
    int? customWidth,
    int? customHeight,
    int? defaultSteps,
    double? defaultScale,
    double? defaultCfgRescale,
    bool? opusFreeMode,
    AppThemeModePreference? themeMode,
    AppAccentMode? accentMode,
    AppAccentVariant? accentVariant,
    String? accentSeedColor,
    AppBackgroundMode? backgroundMode,
    String? customLightBackgroundColor,
    bool clearCustomLightBackgroundColor = false,
    String? customDarkBackgroundColor,
    bool clearCustomDarkBackgroundColor = false,
    AppLocalePreference? localePreference,
    double? uiZoom,
    MobileDockConfig? mobileDockConfig,
    int? maxFrameRate,
    bool? enableStreamPreview,
    bool? enableTagAutocomplete,
    bool? showTagTranslations,
    bool? showTagCategoryColors,
    bool? enableTagDictionaryAutoUpdate,
    bool? enableImagePersistence,
    int? maxPersistentImages,
    bool? autoSaveImages,
    bool? androidGalleryExport,
    String? androidExportTreeUri,
    String? prefixPrompt,
    String? suffixPrompt,
    String? negativePrompt,
    String? saveDirectory,
    String? imageSaveTemplate,
    bool? stripMetadata,
    bool? enableWatermark,
    bool? keepOriginalImage,
    WatermarkConfig? watermarkConfig,
    int? rtxUpscaleScale,
    bool? comfyUiEnabled,
    String? comfyUiBaseUrl,
    String? comfyUiPromptNodeId,
    String? comfyUiResolutionNodeId,
    String? comfyUiParamsNodeId,
    String? comfyUiSampler,
    String? comfyUiScheduler,
    String? promptSyncEndpoint,
    String? promptSyncToken,
    String? promptSyncNamespace,
    bool? promptSyncAutoEnabled,
    int? promptSyncAutoIntervalMinutes,
    List<String>? cloudSyncEnabledScopes,
    bool? cloudSyncSecretsE2ee,
    String? cloudSyncE2eePassphrase,
    bool? cloudSyncIncludeSessionImages,
    int? cloudSyncDailyRequestBudget,
    SemanticSearchConfig? semanticSearch,
    List<LlmProviderConfig>? llmProviders,
    String? activeLlmProviderId,
    String? imageEditProviderId,
    String? imageEditModelId,
    int? agentMaxTurns,
    bool? agentCompactionEnabled,
    bool? agentBackgroundCompaction,
    bool? agentPersistentImages,
    int? agentRetainedHistoryImages,
    String? compactionProviderId,
    String? compactionModelId,
    String? inboxOrganizerProviderId,
    String? inboxOrganizerModelId,
    String? inboxOrganizerThinkingEffort,
    bool? inboxAutoRerunPreview,
    List<String>? inboxOrganizerExcludedCategories,
    String? inboxOrganizerPresetId,
    String? inboxOrganizerCustomInstructions,

    List<AgentPreset>? presets,
    String? activePresetId,
    List<Skill>? customSkills,
    List<CustomAgentTool>? customTools,
    List<McpServerConfig>? mcpServers,
  }) {
    final updatedProviders = llmProviders ?? this.llmProviders;
    final targetActiveId = activeLlmProviderId ?? this.activeLlmProviderId;

    var updatedNovelAiKeys = novelAiKeys ?? this.novelAiKeys;
    var targetActiveNaiKeyId = activeNovelAiKeyId ?? this.activeNovelAiKeyId;
    var resolvedNovelAiKey = novelAiKey ?? this.novelAiKey;

    if (novelAiKey != null && novelAiKeys == null) {
      if (updatedNovelAiKeys.isNotEmpty) {
        final matchIndex = updatedNovelAiKeys.indexWhere(
          (k) => k.id == targetActiveNaiKeyId,
        );
        final idx = matchIndex >= 0 ? matchIndex : 0;
        updatedNovelAiKeys = [
          for (var i = 0; i < updatedNovelAiKeys.length; i++)
            i == idx
                ? updatedNovelAiKeys[i].copyWith(apiKey: novelAiKey)
                : updatedNovelAiKeys[i],
        ];
        targetActiveNaiKeyId = updatedNovelAiKeys[idx].id;
      }
      resolvedNovelAiKey = novelAiKey;
    } else if (novelAiKeys != null || activeNovelAiKeyId != null) {
      if (updatedNovelAiKeys.isNotEmpty) {
        final matched = updatedNovelAiKeys.firstWhere(
          (k) => k.id == targetActiveNaiKeyId,
          orElse: () => updatedNovelAiKeys.first,
        );
        targetActiveNaiKeyId = matched.id;
        resolvedNovelAiKey = novelAiKey ?? matched.apiKey;
      } else if (novelAiKeys != null) {
        targetActiveNaiKeyId = '';
        resolvedNovelAiKey = novelAiKey ?? '';
      }
    }

    return AppConfig(
      novelAiKey: resolvedNovelAiKey,
      novelAiKeys: updatedNovelAiKeys,
      activeNovelAiKeyId: targetActiveNaiKeyId,
      defaultModel: defaultModel ?? this.defaultModel,
      defaultSampler: defaultSampler ?? this.defaultSampler,
      defaultNoiseSchedule: defaultNoiseSchedule ?? this.defaultNoiseSchedule,
      defaultResolution: defaultResolution ?? this.defaultResolution,
      customWidth: customWidth ?? this.customWidth,
      customHeight: customHeight ?? this.customHeight,
      defaultSteps: defaultSteps ?? this.defaultSteps,
      defaultScale: defaultScale ?? this.defaultScale,
      defaultCfgRescale: defaultCfgRescale ?? this.defaultCfgRescale,
      opusFreeMode: opusFreeMode ?? this.opusFreeMode,
      themeMode: themeMode ?? this.themeMode,
      accentMode: accentMode ?? this.accentMode,
      accentVariant: accentVariant ?? this.accentVariant,
      accentSeedColor: accentSeedColor ?? this.accentSeedColor,
      backgroundMode: backgroundMode ?? this.backgroundMode,
      customLightBackgroundColor: clearCustomLightBackgroundColor
          ? null
          : (customLightBackgroundColor ?? this.customLightBackgroundColor),
      customDarkBackgroundColor: clearCustomDarkBackgroundColor
          ? null
          : (customDarkBackgroundColor ?? this.customDarkBackgroundColor),
      localePreference: localePreference ?? this.localePreference,
      uiZoom: uiZoom ?? this.uiZoom,
      mobileDockConfig: mobileDockConfig ?? this.mobileDockConfig,
      maxFrameRate: maxFrameRate ?? this.maxFrameRate,
      enableStreamPreview: enableStreamPreview ?? this.enableStreamPreview,
      enableTagAutocomplete:
          enableTagAutocomplete ?? this.enableTagAutocomplete,
      showTagTranslations: showTagTranslations ?? this.showTagTranslations,
      showTagCategoryColors:
          showTagCategoryColors ?? this.showTagCategoryColors,
      enableTagDictionaryAutoUpdate:
          enableTagDictionaryAutoUpdate ?? this.enableTagDictionaryAutoUpdate,
      enableImagePersistence:
          enableImagePersistence ?? this.enableImagePersistence,
      maxPersistentImages: maxPersistentImages ?? this.maxPersistentImages,
      autoSaveImages: autoSaveImages ?? this.autoSaveImages,
      androidGalleryExport: androidGalleryExport ?? this.androidGalleryExport,
      androidExportTreeUri: androidExportTreeUri ?? this.androidExportTreeUri,
      prefixPrompt: prefixPrompt ?? this.prefixPrompt,
      suffixPrompt: suffixPrompt ?? this.suffixPrompt,
      negativePrompt: negativePrompt ?? this.negativePrompt,
      saveDirectory: saveDirectory ?? this.saveDirectory,
      imageSaveTemplate: imageSaveTemplate ?? this.imageSaveTemplate,
      stripMetadata: stripMetadata ?? this.stripMetadata,
      enableWatermark: enableWatermark ?? this.enableWatermark,
      keepOriginalImage: keepOriginalImage ?? this.keepOriginalImage,
      watermarkConfig: watermarkConfig ?? this.watermarkConfig,
      rtxUpscaleScale: rtxUpscaleScale ?? this.rtxUpscaleScale,
      comfyUiEnabled: comfyUiEnabled ?? this.comfyUiEnabled,
      comfyUiBaseUrl: comfyUiBaseUrl ?? this.comfyUiBaseUrl,
      comfyUiPromptNodeId: comfyUiPromptNodeId ?? this.comfyUiPromptNodeId,
      comfyUiResolutionNodeId:
          comfyUiResolutionNodeId ?? this.comfyUiResolutionNodeId,
      comfyUiParamsNodeId: comfyUiParamsNodeId ?? this.comfyUiParamsNodeId,
      comfyUiSampler: comfyUiSampler ?? this.comfyUiSampler,
      comfyUiScheduler: comfyUiScheduler ?? this.comfyUiScheduler,
      promptSyncEndpoint: promptSyncEndpoint ?? this.promptSyncEndpoint,
      promptSyncToken: promptSyncToken ?? this.promptSyncToken,
      promptSyncNamespace: promptSyncNamespace ?? this.promptSyncNamespace,
      promptSyncAutoEnabled:
          promptSyncAutoEnabled ?? this.promptSyncAutoEnabled,
      promptSyncAutoIntervalMinutes:
          promptSyncAutoIntervalMinutes ?? this.promptSyncAutoIntervalMinutes,
      cloudSyncEnabledScopes:
          cloudSyncEnabledScopes ?? this.cloudSyncEnabledScopes,
      cloudSyncSecretsE2ee: cloudSyncSecretsE2ee ?? this.cloudSyncSecretsE2ee,
      cloudSyncE2eePassphrase:
          cloudSyncE2eePassphrase ?? this.cloudSyncE2eePassphrase,
      cloudSyncIncludeSessionImages:
          cloudSyncIncludeSessionImages ?? this.cloudSyncIncludeSessionImages,
      cloudSyncDailyRequestBudget:
          cloudSyncDailyRequestBudget ?? this.cloudSyncDailyRequestBudget,
      semanticSearch: semanticSearch ?? this.semanticSearch,
      llmProviders: updatedProviders,
      activeLlmProviderId: targetActiveId,
      anySearchApiKey: anySearchApiKey ?? this.anySearchApiKey,
      imageEditProviderId: imageEditProviderId ?? this.imageEditProviderId,
      imageEditModelId: imageEditModelId ?? this.imageEditModelId,
      agentMaxTurns: agentMaxTurns ?? this.agentMaxTurns,
      agentCompactionEnabled:
          agentCompactionEnabled ?? this.agentCompactionEnabled,
      agentBackgroundCompaction:
          agentBackgroundCompaction ?? this.agentBackgroundCompaction,
      agentPersistentImages:
          agentPersistentImages ?? this.agentPersistentImages,
      agentRetainedHistoryImages:
          agentRetainedHistoryImages ?? this.agentRetainedHistoryImages,
      compactionProviderId: compactionProviderId ?? this.compactionProviderId,
      compactionModelId: compactionModelId ?? this.compactionModelId,
      inboxOrganizerProviderId:
          inboxOrganizerProviderId ?? this.inboxOrganizerProviderId,
      inboxOrganizerModelId:
          inboxOrganizerModelId ?? this.inboxOrganizerModelId,
      inboxOrganizerThinkingEffort:
          inboxOrganizerThinkingEffort ?? this.inboxOrganizerThinkingEffort,
      inboxAutoRerunPreview:
          inboxAutoRerunPreview ?? this.inboxAutoRerunPreview,
      inboxOrganizerExcludedCategories:
          inboxOrganizerExcludedCategories ??
          this.inboxOrganizerExcludedCategories,
      inboxOrganizerPresetId:
          inboxOrganizerPresetId ?? this.inboxOrganizerPresetId,
      inboxOrganizerCustomInstructions:
          inboxOrganizerCustomInstructions ??
          this.inboxOrganizerCustomInstructions,

      presets: presets ?? this.presets,
      activePresetId: activePresetId ?? this.activePresetId,
      customSkills: customSkills ?? this.customSkills,
      customTools: customTools ?? this.customTools,
      mcpServers: mcpServers ?? this.mcpServers,
    );
  }
}
