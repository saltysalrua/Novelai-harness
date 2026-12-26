// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get settingsStreaming => '流式输出';

  @override
  String get settingsStreamingSubtitle => '开启后边生成边显示。关闭后一次返回完整结果，适合不支持流式的接口。';

  @override
  String get settingsPromptToolUse => '提示词工具调用';

  @override
  String get settingsPromptToolUseSubtitle =>
      '将工具定义与结果转成聊天文本，绕过渠道原生工具协议。仅在工具调用不兼容时开启；可靠性取决于模型遵循格式的能力。';

  @override
  String get chatStopOutput => '停止输出 (Esc)';

  @override
  String get chatStopOutputMobile => '停止输出';

  @override
  String get chatContextTitle => '上下文与用量';

  @override
  String chatContextEstimate(int tokens, int window) {
    return '上下文 ≈$tokens / $window';
  }

  @override
  String chatContextShort(int percent) {
    return '上下文 $percent%';
  }

  @override
  String chatContextNotes(int count) {
    return '笔记 $count';
  }

  @override
  String get chatContextCompacting => '后台压缩中';

  @override
  String get chatContextFailed => '压缩失败';

  @override
  String get chatContextExplanation =>
      '当前请求上下文估算，含系统提示词、工具、摘要和笔记；不是会话累计用量。可用 /compact 手动压缩。';

  @override
  String get sessionManage => '批量管理';

  @override
  String get sessionSelectAll => '全选搜索结果';

  @override
  String sessionSelectedCount(int count) {
    return '已选 $count 项';
  }

  @override
  String sessionDeleteBatchConfirm(int count) {
    return '删除选中的 $count 个会话？此操作无法撤销。';
  }

  @override
  String get appTitle => 'NovelAI Harness';

  @override
  String get generateImage => '生成图片';

  @override
  String get startInpaint => '开始修复';

  @override
  String get startAiEdit => '开始 AI 编辑';

  @override
  String get abortGeneration => '终止生成';

  @override
  String get opusFree => 'Opus 免费';

  @override
  String get needAnlas => '需点数';

  @override
  String get v5Stamina => 'V5 体力';

  @override
  String get tabParameters => '参数设置';

  @override
  String get tabPrompts => '提示词';

  @override
  String get tabInpaint => '局部修复';

  @override
  String get tabLibrary => '词库';

  @override
  String get history => '历史记录';

  @override
  String get settings => '设置';

  @override
  String get save => '保存';

  @override
  String get cancel => '取消';

  @override
  String get confirm => '确定';

  @override
  String get clear => '清空';

  @override
  String get delete => '删除';

  @override
  String get copy => '复制';

  @override
  String get close => '关闭';

  @override
  String get import => '导入';

  @override
  String get export => '导出';

  @override
  String get settingsSectionAppearance => '外观';

  @override
  String get settingsThemeMode => '主题模式';

  @override
  String get settingsThemeModeSubtitle => '切换亮色/深色工作台外观，深色采用 Notion 极简暗调色板';

  @override
  String get themeModeSystem => '跟随系统';

  @override
  String get themeModeLight => '亮色';

  @override
  String get themeModeDark => '深色';

  @override
  String get settingsAccentSource => '强调色';

  @override
  String get settingsAccentSourceSubtitle => '默认 Notion 蓝，或跟随当前图片主色 MD3 动态取色';

  @override
  String get accentModeDefault => '默认蓝色';

  @override
  String get accentModeAdaptive => '跟随图片';

  @override
  String get accentModeManual => '手动选择';

  @override
  String get settingsAccentVariant => '取色方案';

  @override
  String get settingsAccentVariantSubtitle =>
      'MD3 DynamicScheme 推导风格，强调色跟随图片或手动指定时生效';

  @override
  String get accentVariantTonalSpot => '色斑 (默认)';

  @override
  String get accentVariantVibrant => '鲜艳';

  @override
  String get accentVariantExpressive => '表现力';

  @override
  String get accentVariantContent => '忠实内容';

  @override
  String get accentVariantNeutral => '中性';

  @override
  String get accentVariantMonochrome => '单色';

  @override
  String get accentVariantRainbow => '彩虹';

  @override
  String get accentVariantFruitSalad => '水果沙拉';

  @override
  String get settingsAccentSeed => '种子色';

  @override
  String get settingsAccentSeedSubtitle => '手动模式下生效：点击打开取色器自由指定任意颜色';

  @override
  String get settingsBackgroundMode => '背景色';

  @override
  String get settingsBackgroundModeSubtitle =>
      '切换工作台画布与面板底色：默认纸本/暗灰、跟随强调色微染或自由指定';

  @override
  String get backgroundModeDefault => '默认';

  @override
  String get backgroundModeFollowAccent => '跟随强调色';

  @override
  String get backgroundModeCustom => '自定义';

  @override
  String get settingsBackgroundLightColor => '亮色背景';

  @override
  String get settingsBackgroundDarkColor => '深色背景';

  @override
  String get settingsBackgroundColor => '画布背景色';

  @override
  String get settingsBackgroundReset => '恢复默认';

  @override
  String get colorPickerTitle => '选择颜色';

  @override
  String get colorPickerHue => '色相';

  @override
  String get colorPickerSaturation => '饱和度';

  @override
  String get colorPickerBrightness => '明度';

  @override
  String get colorPickerPresets => '预设颜色';

  @override
  String get colorPickerHexLabel => '十六进制色值';

  @override
  String get colorPickerHexInvalid => '色值格式无效，请输入 #RRGGBB';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsLanguageSubtitle => '切换软件界面语言；技能正文、提示词和用户内容保持原样。';

  @override
  String get localeSystem => '跟随系统';

  @override
  String get localeChinese => '中文';

  @override
  String get localeEnglish => 'English';

  @override
  String get settingsUiZoom => '界面缩放';

  @override
  String settingsUiZoomSubtitle(String modifier) {
    return '整体缩放工作台界面；快捷键 $modifier + = / $modifier + - 步进，$modifier + 0 重置';
  }

  @override
  String get settingsSectionNovelaiService => 'NovelAI 服务';

  @override
  String get settingsApiKeyTitle => 'NovelAI API Key';

  @override
  String get settingsApiKeySubtitle => '官方 API 凭证 (pst-...)，用于图像生成与体力池同步';

  @override
  String get settingsAddApiKey => '添加 Key';

  @override
  String get settingsApiKeyNameHint => '备注名（选填）';

  @override
  String get settingsApiKeyActiveBadge => '当前';

  @override
  String settingsApiKeyDefaultLabel(int index) {
    return '账号 $index';
  }

  @override
  String get settingsApiKeySetActiveTooltip => '切换为此 Key';

  @override
  String get settingsApiKeyDeleteTooltip => '删除 Key';

  @override
  String get settingsFetchAllAccountInfo => '拉取点数与体力';

  @override
  String get settingsApiKeyFetchFailed => '拉取失败';

  @override
  String get settingsSectionWebSearch => '网络搜索';

  @override
  String get settingsAnySearchKeyTitle => 'AnySearch API Key';

  @override
  String get settingsAnySearchKeySubtitle => '可选，用于 Agent 网页搜索工具；未配置时匿名访问，限流较低';

  @override
  String get settingsImageSaveTemplateTitle => '图片命名模板';

  @override
  String get settingsImageSaveTemplateSubtitle =>
      '相对于存储目录；自动保存与手动保存共用，末尾自动补 .png';

  @override
  String get settingsImageSaveTemplatePreview => '路径示例（相对于存储目录）';

  @override
  String get settingsImageSaveTemplateHelp =>
      '宏用花括号包裹；/ 或反斜杠分隔子目录。日期使用图片生成时间；同名自动追加编号，原图副本保持同目录并加 _raw。非法字符和过长名称会自动净化、截短。留空恢复默认。';

  @override
  String get settingsImageSaveMacroHelp =>
      'prefix：来源前缀；type：generate / inpaint / ai_edit / upscale / comfyui；date / time / year / month / day：日期时间；seed：种子；model：模型 ID（ComfyUI 为 comfyui）；width / height / resolution：输出尺寸；steps / cfg / sampler / scheduler：生成参数；prompt：基础提示词（可能含私密内容，请谨慎用于文件名）。ComfyUI 的采样参数来自工作台，不代表未下发的工作流参数。';

  @override
  String get settingsImageSaveMacros => '宏说明';

  @override
  String get settingsImageSaveInsertMacro => '插入宏';

  @override
  String get settingsImageSavePreset => '套用示例';

  @override
  String get settingsImageSaveDefault => '默认命名';

  @override
  String get settingsImageSaveByDate => '按日期分目录';

  @override
  String get settingsImageSaveByModel => '按月份和模型分目录';

  @override
  String get settingsImageSaveInvalidMacro => '宏名称或日期格式无效，或花括号未配对。请从“插入宏”选择。';

  @override
  String get settingsImageSaveInvalidPath =>
      '请使用相对路径；不能含空目录、..、绝对路径、非法字符或使用 cache / board_refs 根子目录。';

  @override
  String get settingsImageSaveTooLong => '模板最多 512 个字符，最多 7 层子目录。';

  @override
  String get settingsSaveDirTitle => '本地存储目录';

  @override
  String get settingsSaveDirSubtitle => '生成的高清图像与元数据自动保存至此路径';

  @override
  String get settingsAndroidSaveDirSubtitle =>
      '图片与历史保存在应用可写目录，重启后保留。长按图片选择保存到文件夹可写入公共 Pictures 目录；开启同步导出到系统图库后自动保存也会写入。卸载应用会删除应用内图片。';

  @override
  String get settingsSaveDirHint => '存储路径...';

  @override
  String get settingsChooseButton => '选择';

  @override
  String get settingsAutoSaveTitle => '自动保存生成图片';

  @override
  String get settingsAutoSaveSubtitleOn => '生成图片自动写入本地存储目录 (按导出设置处理元数据与水印)';

  @override
  String get settingsAutoSaveSubtitleOff =>
      '生成图片先存入缓存目录 (无水印)，在画板右下角点击保存按钮手动保存；超出历史上限的缓存图片自动删除';

  @override
  String get settingsGalleryExportTitle => '同步导出到系统图库';

  @override
  String get settingsExportFolderTitle => '导出文件夹';

  @override
  String get settingsExportFolderSubtitle => '自动保存与手动导出的成品写入此文件夹，其他应用可见';

  @override
  String get settingsExportFolderNone => '未选择，默认写入系统图库 Pictures/NovelAI';

  @override
  String settingsExportFolderSelected(Object name) {
    return '已选择：$name';
  }

  @override
  String get settingsExportFolderClear => '清除';

  @override
  String get settingsGalleryExportSubtitle =>
      '自动保存的成品同时写入公共 Pictures/NovelAI 目录 (系统媒体库登记，相册与其他应用可见)';

  @override
  String get settingsStreamPreviewTitle => '实时生图预览';

  @override
  String get settingsStreamPreviewSubtitle =>
      '生图过程中接收并实时渲染中间去噪步数预览图 (Stream Preview)';

  @override
  String get settingsImagePersistenceTitle => '图片历史持久化';

  @override
  String get settingsImagePersistenceSubtitle => '应用重启后自动恢复画板历史中的生成图片记录';

  @override
  String get settingsMaxImagesTitle => '可持久化图像上限';

  @override
  String get settingsMaxImagesSubtitle => '限制本地画板历史中保留的最大图片数量';

  @override
  String settingsImageCount(int count) {
    return '$count 张';
  }

  @override
  String get settingsSectionTagAutocomplete => 'Danbooru 标签补全';

  @override
  String get settingsTagAutocompleteTitle => '标签智能自动补全';

  @override
  String get settingsTagAutocompleteSubtitle =>
      '输入提示词时自动弹出 32万+ Danbooru 词库悬浮联想建议';

  @override
  String get settingsDictUpdateTitle => '词库在线更新';

  @override
  String get settingsDictUpdateNowButton => '立即更新';

  @override
  String get settingsDictAutoCheckTitle => '启动时自动检查更新';

  @override
  String get settingsDictAutoCheckSubtitle =>
      '每日一次后台拉取最新词库 (ffdkj 每日构建，含新标签与中文翻译)';

  @override
  String get settingsTagTranslationsTitle => '显示标签中文释义';

  @override
  String get settingsTagTranslationsSubtitle => '在补全候选词列表与灵感库中展示对应的中文翻译释义';

  @override
  String get settingsTagColorsTitle => '标签分类着色高亮';

  @override
  String get settingsTagColorsSubtitle => '在提示词输入框中对画师、角色、作品、通用等标签施加分类色彩高亮';

  @override
  String dictOnlineInfo(int count, String date) {
    return '在线词库 $count 条 · 更新于 $date';
  }

  @override
  String dictBuiltinInfo(int count) {
    return '内置词库 $count 条';
  }

  @override
  String get dictBuiltinLoading => '内置词库 (加载中)';

  @override
  String get settingsSectionProtection => '保护';

  @override
  String get settingsOpusTitle => 'Opus 免点数保护';

  @override
  String get settingsOpusSubtitle =>
      '自动将默认参数限制在免费区间内 (像素 <= 1048576 且 步数 <= 28)';

  @override
  String dictUpdateFailed(String error) {
    return '更新失败: $error';
  }

  @override
  String get settingsModelSettings => '模型设置';

  @override
  String get settingsDeleteModel => '删除模型';

  @override
  String get settingsModelBadgeThinking => '思考';

  @override
  String get settingsModelBadgeMultimodal => '多模态';

  @override
  String get settingsModelBadgeImageOutput => '绘图';

  @override
  String settingsModelBadgeContext(String tokens) {
    return '$tokens 上下文';
  }

  @override
  String get settingsAddModel => '添加模型';

  @override
  String get settingsModelIdEmptyError => '模型 ID 不能为空';

  @override
  String get settingsModelDisplayName => '显示名称';

  @override
  String get settingsModelDisplayNameHint => '如 DeepSeek R1';

  @override
  String get settingsModelId => '模型 ID';

  @override
  String get settingsModelIdHint => '发送给 API 的模型标识';

  @override
  String get settingsModelTemperature => '温度 (Temperature)';

  @override
  String get settingsModelReasoning => '深度思考 (Reasoning)';

  @override
  String get settingsModelThinkingEffort => '思考等级';

  @override
  String get settingsModelMultimodal => '多模态 (图像输入)';

  @override
  String get settingsModelImageOutput => '图像输出 (绘图模型)';

  @override
  String get settingsModelContextWindow => '上下文窗口 (tokens)';

  @override
  String get settingsModelMaxTokens => '最大输出 (tokens)';

  @override
  String get settingsAdd => '添加';

  @override
  String get settingsCustomProviderDefaultName => '自定义供应商';

  @override
  String settingsNewProviderDefaultName(int index) {
    return '新供应商 $index';
  }

  @override
  String get settingsFetchModelsEnterBaseUrl => '请先填写有效的 API 基础 URL';

  @override
  String settingsFetchModelsSuccess(int count) {
    return '成功拉取 $count 个模型';
  }

  @override
  String settingsFetchModelsSuccessWithEnriched(int count, int enrichedCount) {
    return '成功拉取 $count 个模型，$enrichedCount 个已匹配 models.dev 元数据';
  }

  @override
  String get settingsEndpointUrlNotConfigured => '未配置 URL';

  @override
  String settingsFullEndpoint(String endpoint) {
    return '完整接口地址: $endpoint';
  }

  @override
  String get settingsSectionProviderSelection => '服务商选择';

  @override
  String get settingsSectionProviderProfile => '服务商信息与接口';

  @override
  String get settingsSectionModels => '模型列表';

  @override
  String get settingsSectionImageEdit => 'AI 整图编辑';

  @override
  String get settingsCurrentProvider => '当前供应商';

  @override
  String get settingsCurrentProviderSubtitle => '选择要配置的 AI 服务商，或添加自定义供应商';

  @override
  String get settingsNewProviderButton => '新建';

  @override
  String get settingsDeleteCurrentProviderTooltip => '删除当前供应商';

  @override
  String get settingsProviderName => '供应商名称';

  @override
  String get settingsProviderNameSubtitle => '在界面与下拉菜单中显示的自定义标识';

  @override
  String get settingsProviderNameHint => '如 DeepSeek / OpenAI / 本地 Ollama';

  @override
  String get settingsApiEndpointAndProtocol => 'API 接口与协议';

  @override
  String get settingsApiEndpointAndProtocolSubtitle => '服务基础 URL 与对应的通讯协议格式';

  @override
  String get settingsLlmApiKeyTitle => 'LLM API Key';

  @override
  String get settingsLlmApiKeySubtitle => '访问该供应商所需的身份密钥';

  @override
  String get settingsThinkingParamFormat => '思考参数格式';

  @override
  String get settingsThinkingParamFormatSubtitle =>
      '不同供应商用不同字段开关思维链，格式不匹配时思考会被静默丢弃；中转站请按其上游格式指定';

  @override
  String get settingsModelsListTitle => '模型列表';

  @override
  String get settingsModelsListSubtitle => '点击卡片切换当前模型，设置按钮调整模型参数与能力档案';

  @override
  String get settingsFetchingModels => '拉取中...';

  @override
  String get settingsFetchModelsOnline => '在线拉取模型';

  @override
  String get settingsImageEditModelTitle => '绘图模型';

  @override
  String get settingsImageEditModelSubtitle =>
      '修复页「AI 整图编辑」使用的供应商与模型 (仅列出绘图模型)，独立于对话 LLM；需选择具备图像输出能力的模型 (如 nano banana / gpt-image)';

  @override
  String get settingsDropdownNotConfigured => '未配置';

  @override
  String get settingsDropdownNoModelSelected => '未选择模型';

  @override
  String settingsImageEditUnrecognizedModel(String modelId) {
    return '$modelId (未识别为绘图模型)';
  }

  @override
  String get settingsImageEditTip =>
      '整图编辑不消耗 Anlas 点数，计费走绘图模型供应商；未识别到能力的模型可在模型设置中手动开启「图像输出」';

  @override
  String get settingsSearchModelHint => '搜索模型名称或 ID';

  @override
  String get settingsModelSortDefault => '原始顺序';

  @override
  String get settingsModelSortNameAsc => '名称 A-Z';

  @override
  String get settingsModelSortNameDesc => '名称 Z-A';

  @override
  String get settingsModelSortContextDesc => '上下文从大到小';

  @override
  String get settingsModelSortMaxTokensDesc => '最大输出从大到小';

  @override
  String get settingsModelSortThinkingFirst => '支持思考优先';

  @override
  String get settingsModelSortMultimodalFirst => '支持多模态优先';

  @override
  String get settingsModelSortImageOutputFirst => '绘图模型优先';

  @override
  String get settingsFilterImageOnly => '仅绘图模型';

  @override
  String get settingsFilterImageOnlyTooltip =>
      '仅显示具备图像输出能力的模型 (如 nano banana / gpt-image)';

  @override
  String settingsModelCount(int current, int total) {
    return '$current / $total 个模型';
  }

  @override
  String get settingsNoModelsInProvider => '当前供应商暂无模型';

  @override
  String get settingsNoModelsInProviderDesc => '点击上方\"在线拉取模型\"或\"添加模型\"';

  @override
  String settingsNoMatchingModels(String query) {
    return '没有匹配 \"$query\" 的模型';
  }

  @override
  String get settingsBadgeBuiltin => '内置';

  @override
  String get settingsBadgeCustom => '自定义';

  @override
  String get settingsSectionPresetSelection => '预设选择';

  @override
  String get settingsSectionPresetProfile => '预设信息与系统提示词';

  @override
  String get settingsSectionAvailableSkills => '可用技能';

  @override
  String get settingsSectionEnabledTools => '启用的工具';

  @override
  String get settingsSectionModifiableParams => '可修改的参数';

  @override
  String get presetCurrentPreset => '当前预设';

  @override
  String get presetCurrentPresetSubtitle =>
      '选择要配置的 Agent 预设（系统提示词、可用技能、工具与参数权限）';

  @override
  String get presetBadgeActiveDefault => '当前默认';

  @override
  String get presetSetAsActiveDefault => '设为当前默认';

  @override
  String get presetNewButton => '新建';

  @override
  String get presetDeleteTooltip => '删除此预设';

  @override
  String get presetDefaultCustomName => '自定义预设';

  @override
  String presetNewName(int index) {
    return '新预设 $index';
  }

  @override
  String get presetNewDescription => '自定义 Agent 预设描述';

  @override
  String get presetNewSystemPrompt => '你是由 NovelAI Harness 驱动的绘画创作助手。';

  @override
  String presetDuplicateName(String name) {
    return '$name (副本)';
  }

  @override
  String presetExportSkillSuccess(String name) {
    return '已导出技能包 $name';
  }

  @override
  String get presetBuiltinNotice =>
      '内置预设为出厂定义，每次启动以代码为准自动刷新，不支持直接修改。需要定制请先点击「复制」生成副本。';

  @override
  String get presetDisplayName => '预设显示名称';

  @override
  String get presetDisplayNameHint => '如 V5 自然语言架构师';

  @override
  String get presetDescription => '预设描述';

  @override
  String get presetDescriptionHint => '如 擅长 V5 自然语言散文提示词...';

  @override
  String get presetSystemPrompt => '系统提示词 (System Prompt - 作为对话首要根基指令)';

  @override
  String get presetSystemPromptHint => '输入 AI 助手的核心人设与工作流指引...';

  @override
  String get presetImportSkill => '导入技能';

  @override
  String get presetNewSkill => '新建 Skill';

  @override
  String get presetNewCustomTool => '新建自定义工具';

  @override
  String get presetParamPrompt => '提示词';

  @override
  String get presetParamNegativePrompt => '负向提示词';

  @override
  String get presetParamModel => '模型';

  @override
  String get presetParamResolution => '分辨率';

  @override
  String get presetParamWidth => '宽度';

  @override
  String get presetParamHeight => '高度';

  @override
  String get presetParamSteps => '步数';

  @override
  String get presetParamScale => 'CFG';

  @override
  String get presetParamCfgRescale => 'CFG Rescale';

  @override
  String get presetParamSampler => '采样器';

  @override
  String get presetParamNoiseSchedule => '噪声调度';

  @override
  String get presetParamQualityPreset => '质量标签';

  @override
  String get presetParamCharacterAiPosition => '角色定位模式';

  @override
  String get skillTooltipExport => '导出技能包 (.zip)';

  @override
  String get skillTooltipEdit => '查看与编辑 Skill';

  @override
  String get skillTooltipDelete => '删除 Skill';

  @override
  String get skillNoDescription => '暂无描述';

  @override
  String get skillDialogImportTitle => '导入技能';

  @override
  String get skillDialogNewTitle => '新建 Skill';

  @override
  String skillDialogEditTitle(String name) {
    return '编辑 Skill ($name)';
  }

  @override
  String get skillEditorTabStructured => '结构化编辑';

  @override
  String get skillEditorTabRaw => 'SKILL.md 源码';

  @override
  String get skillCopySkillMd => '复制 SKILL.md';

  @override
  String get skillCopySuccess => '已复制标准 SKILL.md 内容至剪贴板';

  @override
  String get skillSave => '保存 Skill';

  @override
  String get skillFieldId => '标识';

  @override
  String get skillFieldIdHint => '如 v5-architect';

  @override
  String get skillFieldName => '名称';

  @override
  String get skillFieldNameHint => '如 V5 自然语言架构师';

  @override
  String get skillFieldDescription => '技能描述';

  @override
  String get skillFieldDescriptionHint => '简要说明该技能擅长处理的任务场景...';

  @override
  String get skillFieldPrompt => '技能指令';

  @override
  String get skillFieldDisableInvocation => '禁止自动调用';

  @override
  String get skillFieldPromptHint => '输入该技能加载后生效的完整提示词与规范...';

  @override
  String get skillRawEditorHelp =>
      '粘贴或编辑标准 SKILL.md (含 YAML Frontmatter 与 Markdown Body)：';

  @override
  String get skillImportFile => '选择文件 (.zip / .skill / .md)';

  @override
  String get skillImportFolder => '选择技能文件夹';

  @override
  String get skillImportPaste => '粘贴 SKILL.md';

  @override
  String get skillPackageImportHelp =>
      '导入含 SKILL.md 的单个技能包，保留 scripts、references、assets 等文件。ZIP 可包含外层目录；脚本不会自动执行。手机请使用压缩包。';

  @override
  String get skillPackageResourceHelp => '配套文件会随编辑保留，供 Agent 按需读取；脚本只读不执行。';

  @override
  String skillPackageFiles(int count) {
    return '配套文件：$count 个';
  }

  @override
  String skillDuplicateId(String id) {
    return '技能标识 $id 已存在，请修改标识后再导入。';
  }

  @override
  String skillOperationFailed(String error) {
    return '技能操作失败：$error';
  }

  @override
  String get skillImportedEnableHint => '技能已导入。内置预设只读，请复制预设后勾选此技能。';

  @override
  String get skillIdEmptyError => 'Skill 标识 (ID) 不能为空';

  @override
  String get toolTooltipEdit => '编辑工具';

  @override
  String get toolTooltipInspectSchema => '查看 Schema';

  @override
  String get toolTooltipDelete => '删除自定义工具';

  @override
  String get toolNoDescription => '暂无工具描述';

  @override
  String toolDialogSchemaTitle(String label) {
    return '工具 Schema ($label)';
  }

  @override
  String get toolDialogNewTitle => '新建自定义工具';

  @override
  String toolDialogEditTitle(String label) {
    return '编辑自定义工具 ($label)';
  }

  @override
  String get toolFieldId => '标识';

  @override
  String get toolFieldIdHint => '如 custom_tool';

  @override
  String get toolFieldName => '名称';

  @override
  String get toolFieldNameHint => '如 自定义工具';

  @override
  String get toolFieldDescription => '工具描述';

  @override
  String get toolFieldDescriptionHint => '清楚描述该工具的作用与使用时机...';

  @override
  String get toolFieldSchema => '参数 Schema';

  @override
  String get toolCopySchema => '复制 Schema';

  @override
  String get toolCopySchemaSuccess => '已复制 Schema JSON 至剪贴板';

  @override
  String get toolFieldOutputTemplate => '输出模板';

  @override
  String toolFieldOutputTemplateHint(String placeholder) {
    return '如：已成功执行并构建结果：$placeholder';
  }

  @override
  String get toolSave => '保存工具';

  @override
  String get toolNameEmptyError => '工具名称 (Name) 不能为空';

  @override
  String toolSchemaParseError(String error) {
    return 'Schema JSON 解析失败: $error';
  }

  @override
  String get settingsSaveButton => '保存设置';

  @override
  String get settingsSubtitleGeneral => '配置 NovelAI 绘图服务凭证、本地存储目录与 Opus 免点保护。';

  @override
  String get settingsSubtitleModels =>
      '按供应商管理大语言模型服务，在线拉取模型列表并自动匹配 models.dev 能力元数据。';

  @override
  String get settingsSubtitlePresets =>
      '管理 Agent 预设，配置系统提示词、按需加载的 Skill 库与生图参数控制权限。';

  @override
  String get settingsSubtitleDefaults => '配置启动时的出厂默认生图模型、采样算法与步数引导。';

  @override
  String get settingsSubtitleBill => '按周期统计各模型的 Token 用量账单，数据来自本地增量账本。';

  @override
  String get settingsSectionModelAndSampler => '模型与采样器';

  @override
  String get settingsDefaultModelTitle => '默认生图模型';

  @override
  String get settingsDefaultModelSubtitle => '应用启动或参数重置时的默认出厂模型';

  @override
  String get settingsDefaultSamplerTitle => '默认采样算法';

  @override
  String get settingsDefaultSamplerSubtitle => '生图时默认使用的降噪采样器';

  @override
  String get settingsDefaultNoiseScheduleTitle => '默认噪声调度';

  @override
  String get settingsDefaultNoiseScheduleSubtitle => '采样降噪过程中的时间步长调度算法';

  @override
  String get settingsSectionDefaultStepsAndScale => '默认步数与引导强度';

  @override
  String get settingsDefaultStepsTitle => '默认步数 (Steps)';

  @override
  String get settingsDefaultStepsSubtitle => '初始采样迭代步数';

  @override
  String get settingsDefaultScaleTitle => '默认 CFG Scale';

  @override
  String settingsDefaultScaleSubtitle(String scale) {
    return '提示词引导强度 (当前: $scale)';
  }

  @override
  String get settingsSectionAgentLoop => '助手循环';

  @override
  String get settingsAgentMaxTurnsTitle => 'Agent 最大工具轮数';

  @override
  String get settingsAgentMaxTurnsSubtitle => '单次对话允许的工具链式调用轮数，达到后自动收尾总结';

  @override
  String get settingsSectionUsageBill => '用量账单';

  @override
  String get billPeriodToday => '今天';

  @override
  String get billPeriodLast7Days => '近 7 天';

  @override
  String get billPeriodLast30Days => '近 30 天';

  @override
  String get billPeriodAll => '全部';

  @override
  String billSummaryRequestsAndTokens(int requests, String tokens) {
    return '$requests 次请求 · 总计 $tokens tokens';
  }

  @override
  String get billEmptyRecords => '该周期内暂无用量记录';

  @override
  String get billTableHeaderModel => '模型';

  @override
  String get billTableHeaderRequests => '请求数';

  @override
  String get billTableHeaderInput => '输入';

  @override
  String get billTableHeaderOutput => '输出';

  @override
  String get billTableHeaderCacheRead => '缓存读';

  @override
  String get billTableHeaderHitRate => '命中率';

  @override
  String get billTableHeaderTotal => '总计';

  @override
  String get billTableTotalRow => '总计';

  @override
  String get billTabModelUsage => '模型用量';

  @override
  String get billTabImageStats => '生图统计';

  @override
  String get billFilterAllProviders => '全部供应商';

  @override
  String get billFilterAllSources => '全部来源';

  @override
  String get billFilterSearchHint => '筛选模型…';

  @override
  String get billFilterEmptyRecords => '当前筛选条件下无记录';

  @override
  String get billFilterReset => '重置筛选';

  @override
  String get billMetricEstimatedCost => '预估金额';

  @override
  String billMetricUnpricedCount(int count) {
    return '含 $count 项未定价';
  }

  @override
  String get billMetricTotalTokens => '总 Token';

  @override
  String get billMetricCacheHitRate => '缓存命中率';

  @override
  String get billCacheHitUnreportedReason => '未报告缓存读数，已按 0% 命中计入';

  @override
  String get billCacheHitPartialReason => '部分请求未报告缓存读数，未报告部分已按 0% 命中计入';

  @override
  String get billMetricImageTotal => '总生图数';

  @override
  String get billMetricImageOpusFree => 'Opus 免费';

  @override
  String get billMetricImagePaidOrOther => '其他 / 需点数';

  @override
  String get billMetricImageTopSource => '主力来源';

  @override
  String get billTableHeaderCost => '金额';

  @override
  String get billTableHeaderSource => '来源';

  @override
  String get billTableHeaderCount => '次数';

  @override
  String get billTableHeaderShare => '占比';

  @override
  String get billCostUnpriced => '未定价';

  @override
  String get billImageEmptyRecords => '该周期内暂无生图记录';

  @override
  String get billImageSourceNovelAi => 'NovelAI';

  @override
  String get billImageSourceInpaint => '局部修复';

  @override
  String get billImageSourceUpscale => '官方超分';

  @override
  String get billImageSourceComfyUi => 'ComfyUI';

  @override
  String get billImageSourceAiEdit => 'AI 整图编辑';

  @override
  String get billImageSourcePreview => '词库预览';

  @override
  String billImageCountUnit(int count) {
    return '$count 张';
  }

  @override
  String get paramsPageTitle => '参数设置';

  @override
  String get paramsPageSubtitle => '模型、分辨率与采样属性调节';

  @override
  String get paramsSectionModel => '模型';

  @override
  String get paramsEffort => '算力';

  @override
  String get paramsEffortHigh => '通常';

  @override
  String get paramsEffortMedium => '节约';

  @override
  String get paramsEffortMediumHint =>
      '锁定 14 步和 Euler Ancestral，不能改提示词引导重缩放，也不能改排除词或预设。正向提示词里的负权重仍然可用。';

  @override
  String get promptsMediumUcLocked => '节约档使用固定排除词。这里的内容会保留，切回通常后恢复。';

  @override
  String get paramsSteps => '步数';

  @override
  String get paramsPromptGuidance => '提示词引导强度';

  @override
  String get paramsSectionSeed => '种子';

  @override
  String get paramsSeedHint => '输入种子';

  @override
  String paramsSeedTooltip(String mode, String timing) {
    return '种子设置 ($mode · $timing)';
  }

  @override
  String get paramsSeedModeRandomShort => '随机';

  @override
  String get paramsSeedModeIncreaseShort => '递增';

  @override
  String get paramsSeedModeFixedShort => '固定';

  @override
  String get paramsSeedTimingBefore => '生成前';

  @override
  String get paramsSeedTimingAfter => '生成后';

  @override
  String get paramsSectionSampler => '采样器';

  @override
  String get paramsSeedModeGroup => '种子模式';

  @override
  String get paramsSeedModeRandomTitle => '1. Random (随机)';

  @override
  String get paramsSeedModeRandomSubtitle => '生图时自动生成全新随机种子';

  @override
  String get paramsSeedModeIncreaseTitle => '2. Increase (递增)';

  @override
  String get paramsSeedModeIncreaseSubtitle => '生图时种子数值自动 +1';

  @override
  String get paramsSeedModeFixedTitle => '3. Fixed (固定)';

  @override
  String get paramsSeedModeFixedSubtitle => '保持当前设置的种子数值不变';

  @override
  String get paramsSeedTimingGroup => '生成控制';

  @override
  String get paramsSeedRandomizeNow => '立即随机种子';

  @override
  String get paramsSeedResetRandom => '清空重置为随机 (-1)';

  @override
  String get paramsSectionAdvanced => '高级设置';

  @override
  String get paramsPromptGuidanceRescale => '提示词引导重缩放';

  @override
  String get paramsSectionNoiseSchedule => '噪声调度';

  @override
  String get paramsStripMetadata => '删除元数据';

  @override
  String get paramsStripMetadataSubtitle => '导出与复制时抹除所有生成参数与隐写';

  @override
  String get paramsAddWatermark => '添加水印';

  @override
  String get paramsAddWatermarkSubtitle => '仅在复制/下载时生效，UI 画板不显示';

  @override
  String get paramsKeepOriginalImage => '保持原图像';

  @override
  String get paramsKeepOriginalImageSubtitle => '生图落盘时额外保存一份纯净原图 (_raw.png)';

  @override
  String get resolutionTitle => '分辨率';

  @override
  String get resolutionOrientationLandscape => '横向';

  @override
  String get resolutionOrientationPortrait => '纵向';

  @override
  String get resolutionOrientationSquare => '正方形';

  @override
  String get resolutionOrientationSquareDisabled =>
      'Square (Wallpaper 暂无 1:1 比例)';

  @override
  String get resolutionSwapTooltip => '交换宽高';

  @override
  String watermarkPickImageFailed(String error) {
    return '选择图片失败: $error';
  }

  @override
  String get watermarkPositionTopLeft => '左上';

  @override
  String get watermarkPositionTopRight => '右上';

  @override
  String get watermarkPositionCenter => '居中';

  @override
  String get watermarkPositionBottomLeft => '左下';

  @override
  String get watermarkPositionBottomRight => '右下';

  @override
  String get watermarkSmartPositionApplied => '已按低信息区域智能选位';

  @override
  String get watermarkSmartPositionNoImage => '画板暂无图片，无法智能选位';

  @override
  String get watermarkPositionTitle => '水印位置';

  @override
  String get watermarkSmartPositionTooltip => '智能选位：分析当前画板图像，把水印放到细节最少的区域';

  @override
  String get watermarkPositionPillTooltip => '在画板上拖动定位水印 (或按 ESC 退出)';

  @override
  String watermarkPositionPillLabel(String position) {
    return '位置: $position';
  }

  @override
  String get watermarkAutoPosition => '自动选位';

  @override
  String get watermarkAutoPositionSubtitle => '每次合成时分析图像，自动放入信息量最低的区域';

  @override
  String get watermarkAutoContrast => '自动对比度';

  @override
  String get watermarkAutoContrastSubtitle => '按水印下方背景亮度自动加深或提亮，保证可见';

  @override
  String get watermarkScalePercent => '水印缩放 (%)';

  @override
  String get watermarkOpacityPercent => '不透明度 (%)';

  @override
  String get watermarkMarginPercent => '边距比例 (%)';

  @override
  String get watermarkBlindTitle => '盲水印';

  @override
  String get watermarkBlindSubtitle => '频域隐形水印，肉眼不可见；粘贴图片到元数据弹窗可提取';

  @override
  String get watermarkBlindEnable => '启用';

  @override
  String get watermarkBlindTextHint => '签名 / 版权信息文本';

  @override
  String get watermarkBlindStrength => '盲水印强度';

  @override
  String get watermarkLoadedImage => '已加载水印图片';

  @override
  String get watermarkEffectiveOnExport => '仅在复制/下载时合成生效';

  @override
  String get watermarkChangeImageTooltip => '更换图片';

  @override
  String get watermarkClearImageTooltip => '清除水印图片';

  @override
  String get watermarkSelectLocalImage => '点击选择本地水印图片 (PNG/JPG)';

  @override
  String watermarkOverlayScale(String scale) {
    return '缩放: $scale%';
  }

  @override
  String watermarkOverlayPosition(int x, int y) {
    return '位置: $x%, $y%';
  }

  @override
  String get promptsPageTitle => '提示词管理';

  @override
  String get promptsPageSubtitle => '正向提示词、负面排除词与全局固定词缀';

  @override
  String get promptsCorePromptHint =>
      '输入核心提示词或自然语言散文描述，如: 1girl, solo, silver hair, masterpiece...';

  @override
  String get promptsSwitchToTabbedMode => '切换为标签页模式';

  @override
  String get promptsCustomUndesiredHint =>
      '输入自定义排除词，如: bad hands, blurry, extra limbs...';

  @override
  String get promptsSwitchToStackedMode => '切换为垂直并排模式';

  @override
  String get promptsTabbedPromptHint =>
      '输入核心提示词或自然语言散文描述，如: 1girl, solo, silver hair...';

  @override
  String get promptsTabbedUndesiredHint =>
      '排除不需要的特征与缺陷，如: lowres, bad anatomy, bad hands...';

  @override
  String get promptsResizePromptTooltip => '拖动调整提示词输入区高度 (双击重置)';

  @override
  String get promptsIncreaseWeightTooltip => '增加标签数值权重 (Ctrl+↑，格式 x.x::tag::)';

  @override
  String get promptsDecreaseWeightTooltip => '降低标签数值权重 (Ctrl+↓，格式 x.x::tag::)';

  @override
  String get promptsToggleDisabledTooltip => '切换禁用状态 (Ctrl+/)';

  @override
  String get promptsFormatTooltip => '格式化与SD语法转换 (Ctrl+Shift+F)';

  @override
  String get promptsTagBrowserTooltip => '打开 Danbooru 标签灵感库';

  @override
  String get promptsAffixesHint => '全局固定前置与后置词缀';

  @override
  String get charPromptDeckTabCharacter => '多角色提示词';

  @override
  String get charPromptDeckTabAffixes => '固定词缀';

  @override
  String get charPromptEnabled => '已启用';

  @override
  String get charPromptDisabled => '已停用';

  @override
  String get charPromptPositionAi => 'AI 自动';

  @override
  String get charPromptPositionCustom => '自定义';

  @override
  String get charPromptIsolationHint => '独立角色物理隔离';

  @override
  String get charPromptUnsupportedModel =>
      '当前模型不支持角色提示词 (仅 V4 及以上模型生效)，下方配置将保留但不会参与生成。';

  @override
  String get charPromptEmptyTitle => '暂无独立角色提示词';

  @override
  String get charPromptEmptyDescription => '点击右上角「添加角色」按钮即可开启多角色防串色隔离生图';

  @override
  String get charPromptExitCanvasEditTooltip => '退出画板位置编辑';

  @override
  String get charPromptEnterCanvasEditTooltip => '在中间画板编辑角色位置';

  @override
  String get charPromptCanvasEditing => '编辑中';

  @override
  String get charPromptCanvasEdit => '画板编辑';

  @override
  String get charPromptAddCharacter => '添加角色';

  @override
  String get charPromptAddFemaleTooltip => '添加女角色 (初始提示词 girl)';

  @override
  String get charPromptAddMaleTooltip => '添加男角色 (初始提示词 boy)';

  @override
  String get charPromptAddOtherTooltip => '添加其他角色 (初始提示词留空)';

  @override
  String get charPromptLimitReached => '已达上限';

  @override
  String get charPromptGenderFemale => '女';

  @override
  String get charPromptGenderMale => '男';

  @override
  String get charPromptGenderOther => '其他';

  @override
  String charPromptDefaultName(int index) {
    return '角色 $index';
  }

  @override
  String get charPromptNameHint => '角色名称 (可选)';

  @override
  String get charPromptSaveToLibraryTooltip => '保存角色到词库';

  @override
  String get charPromptDeleteTooltip => '删除该角色';

  @override
  String get charPromptEnable => '启用';

  @override
  String get charPromptDisable => '停用';

  @override
  String get charPromptPromptHint =>
      '角色正向提示词，如: 1girl, silver hair, twintails, smile...';

  @override
  String get charPromptResizePromptTooltip => '拖动调整正向提示词高度 (双击重置)';

  @override
  String get charPromptNegativePromptHint =>
      '角色负面提示词 (可选)，如: bad hands, blurry...';

  @override
  String get charPromptResizeNegativeTooltip => '拖动调整负面提示词高度 (双击重置)';

  @override
  String get affixPrefixTitle => '前置词 (放置于主提示词最前)';

  @override
  String get affixResizePrefixTooltip => '拖动调整前置词高度 (双击重置)';

  @override
  String get affixSuffixTitle => '后缀词 (放置于主提示词最后)';

  @override
  String get affixResizeSuffixTooltip => '拖动调整后缀词高度 (双击重置)';

  @override
  String get affixSaveStyleLabel => '存为画风';

  @override
  String get affixSaveStyleTooltip => '将当前前缀词、后缀词和负面提示词保存为画风预设';

  @override
  String get affixStylePresetsLabel => '画风库';

  @override
  String get affixStylePresetsTooltip => '从词库一键填入画风预设（前置词、后置词与负面词）';

  @override
  String get affixStylePresetsEmpty => '词库暂无风格条目，可先点击「存为画风」创建';

  @override
  String get affixSaveStyleEmptyNotice => '当前前置词、后缀词和负面提示词均为空';

  @override
  String affixAppliedStyleNotice(String title) {
    return '已填入画风预设: $title';
  }

  @override
  String get bannedWordsTitle => '排除违禁词';

  @override
  String get bannedWordsSubtitle => '仅对助手隐藏，不影响生图';

  @override
  String get bannedWordsHint => '输入要对助手隐藏的词条，用逗号分隔...';

  @override
  String get annotHistoryTitle => '历史记录 ';

  @override
  String get annotHistoryEmpty => '无图片';

  @override
  String get annotHistoryAddedAsReference => '已将历史图片添加为大画布参考图';

  @override
  String get annotHistoryImportTooltip => '导入本地图片为参考图';

  @override
  String get annotHistoryImportImage => '导入图片';

  @override
  String get inpaintPageTitle => '修复设置';

  @override
  String get inpaintPageSubtitle => '局部重绘与高精度潜空间焦点特写';

  @override
  String get inpaintSectionMode => '修复模式';

  @override
  String get inpaintModeFocus => '焦点特写';

  @override
  String get inpaintModeFocusSubtitle => '超采样无损回贴';

  @override
  String get inpaintModeStandard => '常规重绘';

  @override
  String get inpaintModeStandardSubtitle => '整图尺度重绘';

  @override
  String get inpaintModeAiEdit => 'AI 整图编辑';

  @override
  String get inpaintModeAiEditSubtitle => '外部绘图模型重绘';

  @override
  String get inpaintAiEditAspectRatio => '生图比例';

  @override
  String get inpaintAiEditFollowSource => '跟随原图';

  @override
  String get inpaintAiEditResolution => '生图分辨率';

  @override
  String get inpaintAiEditDefaultResolution => '默认';

  @override
  String get inpaintAiEditTask => '任务模式';

  @override
  String get inpaintAiEditTaskEdit => '标准编辑';

  @override
  String get inpaintAiEditTaskUpscale => '直接超分';

  @override
  String get inpaintAiEditTaskDecompose => '图层拆分';

  @override
  String get inpaintAiEditTaskSvgLayering => '分层 SVG';

  @override
  String get inpaintAiEditThinkingLevel => '思考强度';

  @override
  String get inpaintAiEditThinkingDefault => '默认';

  @override
  String get inpaintAiEditThinkingMinimal => '极简';

  @override
  String get inpaintAiEditThinkingMedium => '中等';

  @override
  String get inpaintAiEditThinkingHigh => '深度';

  @override
  String get inpaintAiEditTransparentBackground => '透明背景 (RGBA PNG)';

  @override
  String get inpaintAiEditMultiTurn => '多轮连续编辑';

  @override
  String get inpaintAiEditSessionActive => '已衔接上一轮';

  @override
  String get inpaintAiEditResetSession => '重置会话';

  @override
  String get inpaintDecomposeInstructionHint =>
      '可选：描述需要拆分的图层，留空按默认拆出背景与透明前景...';

  @override
  String get inpaintSvgInstructionHint => '可选：描述矢量排版或可编辑文字要求，留空按原图生成分层 SVG...';

  @override
  String get inpaintContextPadding => '外延上下文 (px)';

  @override
  String get inpaintStrength => '重绘强度';

  @override
  String get inpaintNoise => '附加噪声';

  @override
  String get inpaintSectionInstruction => '修改指令设置';

  @override
  String get inpaintSectionPrompt => '提示词设置';

  @override
  String get inpaintReuseMainPromptAsInstruction => '复用主工作台正向词作为指令';

  @override
  String get inpaintReuseMainPrompt => '复用主工作台正向词';

  @override
  String get inpaintCustomInstruction => '自定义修改指令';

  @override
  String get inpaintCustomPrompt => '修复专属正向词';

  @override
  String get inpaintInstructionHint => '输入自然语言修改指令，如: 把背景换成夕阳下的海滩...';

  @override
  String get inpaintPromptHint => '输入修复专属正向提示词...';

  @override
  String get inpaintMainPrompt => '主工作台正向词';

  @override
  String get inpaintMainNegativePrompt => '主工作台负向词';

  @override
  String get inpaintReuseMainNegative => '复用主工作台负向词';

  @override
  String get inpaintCustomNegative => '修复专属负向词';

  @override
  String get inpaintNegativePromptHint => '输入修复专属负向提示词...';

  @override
  String get inpaintImageModel => '绘图模型';

  @override
  String get inpaintConsumeQuota => '消耗绘图模型额度';

  @override
  String get inpaintProvider => '供应商';

  @override
  String get inpaintModel => '模型';

  @override
  String get inpaintNoModelConfigured =>
      '未配置绘图模型。请到设置 → Models 页「AI 整图编辑」选择具备图像输出能力的模型供应商与模型 (如 nano banana / gpt-image)。';

  @override
  String get inpaintLatentFocusGeometry => '潜空间焦点几何';

  @override
  String get inpaintRequiresPoints => '需消耗点数';

  @override
  String get inpaintTargetSelection => '目标选区';

  @override
  String get inpaintContextCrop => '上下文外延';

  @override
  String get inpaintRequestResolution => '请求分辨率';

  @override
  String inpaintSupersample(String scale) {
    return '${scale}x 超采样';
  }

  @override
  String inpaintReusedLabel(String label) {
    return '已复用 $label';
  }

  @override
  String get inpaintReusedPromptEmpty => '（内容为空，可至提示词管理页配置）';

  @override
  String get inpaintOverlayEmptyHint => '生成或选择一张图片后即可开始局部修复';

  @override
  String inpaintOverlayContextCrop(int padding) {
    return '上下文外延 +${padding}px';
  }

  @override
  String get inpaintOverlayInProgress => '局部修复中...';

  @override
  String get inpaintOverlayAiEditHint => 'AI 整图编辑 · 整张图片重绘，无需框选区域';

  @override
  String get inpaintToolRect => '框选';

  @override
  String get inpaintToolBrush => '画笔';

  @override
  String get inpaintToolEraser => '橡皮';

  @override
  String get inpaintClearMask => '清除蒙版';

  @override
  String get inpaintCompareOriginal => '原图';

  @override
  String get inpaintCompareSplit => '分屏';

  @override
  String get inpaintCompareResult => '结果';

  @override
  String get inpaintAdoptAsSource => '设为底图';

  @override
  String get inpaintAdoptedAsSource => '已设为新修复底图';

  @override
  String get inpaintViewResult => '查看结果';

  @override
  String get inpaintEditMask => '改蒙版';

  @override
  String get inpaintRetry => '重新修复';

  @override
  String get inpaintDiscardResults => '收起结果';

  @override
  String get inpaintPrevResult => '上一张结果';

  @override
  String get inpaintNextResult => '下一张结果';

  @override
  String get inpaintFreeShort => '免费';

  @override
  String get inpaintPointsShort => '需点数';

  @override
  String get inpaintParamsToggleTooltip => '修复设置';

  @override
  String canvasImportedReference(String fileName) {
    return '已导入参考图: $fileName';
  }

  @override
  String get canvasDropTargetTitle => '松开鼠标导入图片 (自动识别生成元数据)';

  @override
  String get canvasCopiedRawImage => '已复制原图像到剪贴板';

  @override
  String get canvasCopiedImage => '已复制图像到剪贴板';

  @override
  String get canvasCopyImageFailed => '复制图像失败';

  @override
  String get canvasActionAddAnnotation => '添加批注';

  @override
  String canvasActionViewAnnotation(int count) {
    return '查看批注 ($count)';
  }

  @override
  String get canvasActionSendToInpaint => '发送到修复';

  @override
  String get canvasActionUpscale => '超分放大';

  @override
  String get canvasActionRtxUpscale => 'RTX 放大';

  @override
  String get settingsRtxScaleTitle => '放大倍率';

  @override
  String get settingsRtxScaleSubtitle =>
      '图片右键菜单使用此倍率。需要 NVIDIA RTX 显卡，画质由 NVIDIA 视频超分设置控制。';

  @override
  String get canvasActionCopyImage => '复制图像';

  @override
  String get canvasActionCopyRawImage => '复制原图像';

  @override
  String get canvasActionCopyPrompt => '复制提示词';

  @override
  String get canvasCopiedPrompt => '已复制提示词到剪贴板';

  @override
  String get canvasActionReuseParams => '复用参数';

  @override
  String get canvasAppliedParams => '已应用该图参数至左侧面板';

  @override
  String get canvasActionViewLightbox => '查看大图';

  @override
  String get canvasActionViewPalette => '查看调色盘';

  @override
  String get paletteDialogTitle => '调色盘';

  @override
  String get paletteExtractFailed => '未能从这张图片提取主色';

  @override
  String get paletteHintAdaptive => '已开启「跟随图片」：切换图片时主题强调色将自动更新';

  @override
  String get paletteHintManual => '点击色块设为主题强调色，右键复制色值';

  @override
  String get paletteCustomColor => '自定义颜色';

  @override
  String get paletteAppliedAccent => '已设为主题强调色';

  @override
  String get paletteCopiedHex => '已复制色值';

  @override
  String get paletteM3PreviewTitle => 'MD3 取色方案预览';

  @override
  String get paletteM3PreviewLight => '亮色';

  @override
  String get paletteM3PreviewDark => '暗色';

  @override
  String get paletteM3TokenPrimary => '主色';

  @override
  String get paletteM3TokenLight => '亮档';

  @override
  String get paletteM3TokenDark => '深档';

  @override
  String get paletteM3TokenTint => '底色';

  @override
  String get canvasActionDeleteFromHistory => '从历史记录删除';

  @override
  String get canvasDeletedFromHistory => '已从历史记录删除图片';

  @override
  String get canvasActionClearHistory => '清空历史记录';

  @override
  String get canvasClearedHistory => '已清空历史记录';

  @override
  String canvasClearHistoryAutoSaveMessage(int count) {
    return '确定要清空画板历史中的 $count 张图片吗？仅清空界面记录，本地已保存的图片文件会保留，此操作无法撤销。';
  }

  @override
  String canvasClearHistoryManualSaveMessage(int count) {
    return '确定要清空历史中的 $count 张图片吗？缓存中未保存的图片会被删除，已手动保存到存储目录的文件会保留，此操作无法撤销。';
  }

  @override
  String get canvasHistoryEmpty => '暂无历史';

  @override
  String get canvasCopySeedTooltip => '点击复制随机种子';

  @override
  String get canvasCopiedSeed => '已复制种子到剪贴板';

  @override
  String get canvasEnterAnnotationTooltip => '进入画板批注模式 (圈选/锚点/整图)';

  @override
  String get canvasAnnotate => '批注';

  @override
  String canvasAnnotateWithCount(int count) {
    return '批注 ($count)';
  }

  @override
  String get canvasSaveButtonTooltip => '保存当前图片到本地存储目录 (按导出设置处理元数据与水印)';

  @override
  String canvasSavedImage(String path) {
    return '已保存: $path';
  }

  @override
  String get canvasSaveFailed => '保存失败，请检查存储目录设置';

  @override
  String get canvasSaveImage => '保存图片';

  @override
  String get canvasSaveToFolder => '保存至指定文件夹...';

  @override
  String get mobileTabStudio => '生图';

  @override
  String get mobileTabCanvas => '画板';

  @override
  String get mobileTabChat => '助手';

  @override
  String get canvasUnseenLatestBanner => '已生成新图片 · 点击查看最新';

  @override
  String get canvasOpenHistoryTooltip => '展开历史记录';

  @override
  String get canvasEmptyTitle => '画板暂无图像';

  @override
  String get canvasEmptyDescription => '可在左侧配置参数后生成图片，历史记录将以垂直图像流展示';

  @override
  String get metadataBlindWatermarkContent => '盲水印内容';

  @override
  String get metadataBlindWatermarkNotFound => '未检测到盲水印';

  @override
  String get metadataDialogTitle => '图像元数据读取';

  @override
  String get metadataPromptTitle => '正向提示词';

  @override
  String get metadataCopiedPrompt => '已复制正向提示词';

  @override
  String get metadataNegativePromptTitle => '负向提示词';

  @override
  String get metadataCopiedNegativePrompt => '已复制负向提示词';

  @override
  String get metadataDimensionAuto => '自动';

  @override
  String metadataDimensions(String width, String height) {
    return '尺寸: $width x $height';
  }

  @override
  String get metadataModelUnknown => '未知模型';

  @override
  String get metadataSamplerDefault => '默认';

  @override
  String metadataModelAndSampler(String model, String sampler) {
    return '模型: $model  ·  采样: $sampler';
  }

  @override
  String metadataSeedLabel(String seed) {
    return '种子: $seed';
  }

  @override
  String get metadataCharacterPromptsTitle => '多角色提示词';

  @override
  String metadataCharacterIndex(int index) {
    return '角色 $index';
  }

  @override
  String metadataNegativePrefix(String negative) {
    return '负向: $negative';
  }

  @override
  String get metadataParametersTitle => '生成参数';

  @override
  String get metadataParamModel => '模型';

  @override
  String get metadataParamUnknown => '未知';

  @override
  String get metadataParamSampler => '采样算法';

  @override
  String get metadataParamDefault => '默认';

  @override
  String get metadataParamSteps => '步数';

  @override
  String get metadataParamSeed => '种子 (Seed)';

  @override
  String get metadataParamSeedRandom => '随机';

  @override
  String get metadataParamNoiseSchedule => '噪声调度';

  @override
  String get metadataParamQualityPreset => '质量预设';

  @override
  String get metadataParamUcPreset => 'UC 预设';

  @override
  String get metadataParamTransparentBg => '透明背景';

  @override
  String get metadataParamEnabled => '开启';

  @override
  String get metadataRawJsonTitle => '原始元数据';

  @override
  String get metadataCopyRawTooltip => '复制原始文本';

  @override
  String get metadataCopiedRaw => '已复制原始元数据';

  @override
  String get metadataExtractBlindWatermark => '提取盲水印';

  @override
  String get metadataImportAsReference => '作为参考图导入';

  @override
  String get metadataImportedReference => '已导入参考图';

  @override
  String get metadataApplyToWorkbench => '填入选中参数';

  @override
  String get metadataImportSelection => '选择要填入的内容';

  @override
  String get metadataImportSelectionHint => '未勾选或图片中缺失的参数保持不变。';

  @override
  String get metadataImportSelectAll => '全选';

  @override
  String get metadataImportSelectNone => '全不选';

  @override
  String get metadataImportQuality => '质量词开关与预设';

  @override
  String dockAbortWithSteps(int current, int total) {
    return '终止生成 ($current/$total)';
  }

  @override
  String dockGenerateWithCost(int cost) {
    return '生成图片 ($cost Anlas)';
  }

  @override
  String get dockGenerateNeedPoints => '生成图片 (需点数)';

  @override
  String get dockNoAccountInfo => '未获取账号信息 (请检查 API Key)';

  @override
  String get dockAiEditing => 'AI 编辑中...';

  @override
  String get dockInpainting => '修复中...';

  @override
  String get dockRefreshTooltip => '刷新体力与点数';

  @override
  String get dockSwitchApiKeyTooltip => '切换 NovelAI Key';

  @override
  String get dockSwitchApiKeyTitle => '切换账号';

  @override
  String get dockRefreshAllAccountsTooltip => '一键拉取全部账号点数与体力';

  @override
  String get dockManageApiKeys => '管理 API Key';

  @override
  String get dockApiKeyEmptyHint => '未配置 Key';

  @override
  String get sidebarTabParameters => '参数';

  @override
  String get sidebarTabInpaint => '修复';

  @override
  String get sidebarSettingsTooltip => '全局配置 (API Key / 存储 / LLM)';

  @override
  String get sidebarCollapse => '收起';

  @override
  String get sidebarCollapseTooltip => '收起左侧栏';

  @override
  String get sidebarExpandTooltip => '展开左侧栏';

  @override
  String get promptResizeTooltip => '拖动调整高度 (双击重置)';

  @override
  String get studioClipboardImageDefaultName => '剪贴板图片.png';

  @override
  String get studioImportedReference => '已导入参考图';

  @override
  String get boardPastedImage => '已粘贴图片至大画布';

  @override
  String boardImportedReferenceNamed(String name) {
    return '已导入参考图: $name';
  }

  @override
  String get boardAddedHistoryImage => '已将历史图片添加为大画布参考图';

  @override
  String get boardDropInternalHint => '松开鼠标放置参考图';

  @override
  String get boardDropExternalHint => '松开鼠标导入外部参考图';

  @override
  String get boardExitAnnotation => '退出批注';

  @override
  String get boardSendAllToAi => '发送批注';

  @override
  String get boardWireMissedTarget => '未命中选区/图钉，已取消连线';

  @override
  String get boardToolPan => '漫游';

  @override
  String get boardToolRect => '圈选选区';

  @override
  String get boardToolPoint => '图钉锚点';

  @override
  String get boardToolAddNote => '+ 便利贴';

  @override
  String get boardToolAddImage => '+ 参考图';

  @override
  String boardToolPasteImage(String shortcut) {
    return '粘贴图 ($shortcut)';
  }

  @override
  String get boardToolResetView => '适应视口';

  @override
  String get boardImageCardMainTitle => '主图';

  @override
  String boardImageCardRefTitle(int width, int height) {
    return '参考图 (${width}x$height)';
  }

  @override
  String get boardImageCardRemoveTooltip => '移除参考图卡片';

  @override
  String get boardImageResizeTooltip => '拖拽调节图片卡片大小 (按住 Shift 锁定宽高比)';

  @override
  String get boardImageSendToInpaint => '发送到修复';

  @override
  String get boardAnnotationDeleteRect => '删除选区';

  @override
  String get boardAnnotationDeletePoint => '删除锚点';

  @override
  String get boardAnnotationResizeRect => '拖拽调节选区大小';

  @override
  String get boardAnnotationSelectTooltip => '点击选中该批注';

  @override
  String get boardWireDragSourceTooltip => '按住拖出连线到选区/图钉';

  @override
  String get boardNoteConnected => '已连线';

  @override
  String get boardNoteTitle => '便签';

  @override
  String get boardNoteDisconnectTooltip => '断开连线';

  @override
  String get boardNoteDeleteTooltip => '删除便签';

  @override
  String get boardNoteHint => '输入修改意见...';

  @override
  String get boardNoteResizeTooltip => '拖拽调节便签大小';

  @override
  String charPosCanvasTempBoard(int width, int height) {
    return '临时画板 · $width × $height';
  }

  @override
  String get posControlsDoneEditing => '完成编辑';

  @override
  String get lightboxCloseTooltip => '关闭大图展示';

  @override
  String get librarySearchHint => '搜索词组合名称、提示词、标签...';

  @override
  String get libraryDataManagement => '数据管理';

  @override
  String get libraryExportJson => '导出词库 (JSON)';

  @override
  String get libraryImportJson => '导入词库 (JSON)';

  @override
  String get libraryManageButton => '管理';

  @override
  String get libraryNewCombo => '新建词组合';

  @override
  String get libraryCategorySidebarTitle => '标签分类';

  @override
  String libraryEntriesCount(int count) {
    return '$count 条';
  }

  @override
  String get libraryCategoryAll => '全部';

  @override
  String get libraryExportCopied =>
      '已复制词库 JSON 到剪贴板（不含本机预览图与参考图路径，完整图片备份请使用云同步）';

  @override
  String libraryExportFailed(String error) {
    return '导出失败: $error';
  }

  @override
  String get libraryImportDialogTitle => '导入词库 JSON';

  @override
  String get libraryImportPrompt => '请粘贴导出的词库 JSON 文本：';

  @override
  String libraryImportSuccess(int count) {
    return '成功导入 $count 个新词组合条目';
  }

  @override
  String libraryImportFailed(String error) {
    return '导入失败，请检查 JSON 格式: $error';
  }

  @override
  String libraryApplyAsCharacter(String title) {
    return '已添加角色卡片: $title';
  }

  @override
  String libraryApplyReplace(String title) {
    return '已替换工作台提示词: $title';
  }

  @override
  String libraryApplyAppendBoth(String title) {
    return '已追加正负提示词: $title';
  }

  @override
  String libraryApplyAppendPrompt(String title) {
    return '已追加主提示词: $title';
  }

  @override
  String get libraryReturnToWorkbench => '返回工作台';

  @override
  String get libraryDeleteDialogTitle => '删除词组合';

  @override
  String libraryDeleteDialogMessage(String title) {
    return '确定要删除词组合「$title」吗？此操作无法撤销。';
  }

  @override
  String libraryDeletedCombo(String title) {
    return '已删除词组合: $title';
  }

  @override
  String get libraryEmptyTitle => '词库暂无条目';

  @override
  String get libraryNoMatchingTitle => '没有匹配的词组合';

  @override
  String get libraryEmptyDescription => '点击右上角「新建词组合」创建您的第一个专属提示词组合';

  @override
  String get libraryNoMatchingDescription => '请尝试更换搜索词或分类筛选条件';

  @override
  String get libraryResetFilter => '重置筛选条件';

  @override
  String libraryCardCopiedPrompt(String title) {
    return '已复制「$title」提示词到剪贴板';
  }

  @override
  String get libraryMenuAppendToPrompt => '追加到工作台提示词';

  @override
  String get libraryMenuReplacePrompt => '替换工作台提示词';

  @override
  String get libraryMenuAddAsCharacter => '添加为多角色卡片';

  @override
  String get libraryMenuSendToAgent => '发送到助手输入框';

  @override
  String get libraryMenuApplyStyleReplace => '一键填入画风 (覆盖词缀与负面词)';

  @override
  String get libraryMenuApplyStyleAppend => '追加到词缀与负面词';

  @override
  String get libraryMenuCopyPrompt => '复制提示词';

  @override
  String get libraryMenuEdit => '编辑';

  @override
  String get libraryCardApply => '应用到工作台';

  @override
  String get libraryCardApplyStyle => '应用画风';

  @override
  String get libraryCardSendToAgentTooltip => '发送到助手输入框';

  @override
  String librarySentCharacterToAgent(String title) {
    return '已将角色「$title」发送到助手输入框';
  }

  @override
  String libraryApplyStyleSuccess(String title) {
    return '已填入画风预设: $title';
  }

  @override
  String get libraryCardAddAsCharacterTooltip => '添加为工作台多角色卡片';

  @override
  String get libraryCardAddCharacter => '+ 角色';

  @override
  String get libraryCardNoPreview => '无预览图';

  @override
  String get libraryEditCustomCategoryOption => '自定义...';

  @override
  String libraryEditPickImageFailed(String error) {
    return '选择图片失败: $error';
  }

  @override
  String get libraryEditAdoptedCanvasImage => '已采用当前画板图像作为预览图';

  @override
  String get libraryEditCanvasNoImage => '画板当前暂无生成的图像';

  @override
  String get libraryEditWorkspacePromptEmpty => '工作台主提示词为空';

  @override
  String get libraryEditWorkspaceNegativeEmpty => '工作台负面提示词为空';

  @override
  String get libraryEditTitleEmpty => '请输入词组合名称';

  @override
  String get libraryEditPromptEmpty => '请输入主提示词内容';

  @override
  String libraryEditUpdatedSuccess(String title) {
    return '已更新词组合: $title';
  }

  @override
  String libraryEditCreatedSuccess(String title) {
    return '已添加词组合: $title';
  }

  @override
  String libraryEditSaveFailed(String error) {
    return '保存失败: $error';
  }

  @override
  String get libraryEditDialogTitleEdit => '编辑词组合';

  @override
  String get libraryEditDialogTitleNew => '新建词组合';

  @override
  String get libraryEditFieldTitle => '组合名称';

  @override
  String get libraryEditFieldTitleHint => '例如：赛博朋克猫耳少女 / 日系水彩插画';

  @override
  String get libraryEditFieldCategory => '分类';

  @override
  String get libraryEditFieldCustomCategoryHint => '输入自定义分类名称 (如：光影、视角)';

  @override
  String get libraryEditFieldPrompt => '主提示词';

  @override
  String get libraryEditFillFromPrompt => '填入工作台主词';

  @override
  String get libraryEditFieldPromptHint =>
      '输入正向提示词 (如: 1girl, hatsune miku, cybernetic...)';

  @override
  String get libraryEditFieldPrefix => '前置词 (Prefix)';

  @override
  String get libraryEditFieldPrefixHint =>
      '放置于主提示词最前的画风/画师前缀 (如: artist:..., watercolor style...)';

  @override
  String get libraryEditFieldSuffix => '后置词 (Suffix)';

  @override
  String get libraryEditFieldSuffixHint =>
      '放置于主提示词最后的画风后缀 (如: very aesthetic, soft lighting...)';

  @override
  String get libraryEditFillAllStyleFromWorkbench => '从工作台填入画风';

  @override
  String get libraryEditWorkspaceStyleEmpty => '工作台前置词、后缀词和负面提示词均为空';

  @override
  String get libraryEditStyleContentEmpty => '请至少填写前置词、后缀词或负面提示词中的一项';

  @override
  String get libraryEditFieldNegative => '负面提示词';

  @override
  String get libraryEditCharacterOnlyBadge => '角色 / 风格可用';

  @override
  String get libraryEditFillFromNegative => '填入工作台负向词';

  @override
  String get libraryEditFieldNegativeHint =>
      '角色/画风专有负面词 (如: worst quality, bad hands, mutated...)';

  @override
  String get libraryEditFieldTags => '检索标签 (Tags)';

  @override
  String get libraryEditFieldTagsHint => '用于快速筛选，用逗号分隔 (例如：miku, 水彩, 二次元, 赛博)';

  @override
  String get libraryEditSaveButton => '保存修改';

  @override
  String get libraryEditCreateButton => '创建词组合';

  @override
  String get libraryEditPosterTitle => '设置预览图';

  @override
  String get libraryEditPickLocalImage => '选择本地图片';

  @override
  String get libraryEditUseCanvasImage => '使用画板当前图';

  @override
  String get libraryEditRemovePreviewImage => '移除预览图';

  @override
  String tagAcAlias(String alias) {
    return '别名: $alias';
  }

  @override
  String get tagBrowserTitle => 'Danbooru 标签灵感库';

  @override
  String get tagBrowserSearchHint => '输入英文或中文搜索 14万+ Danbooru 标签...';

  @override
  String tagBrowserAddedTag(String tag) {
    return '已添加标签: $tag';
  }

  @override
  String tagBrowserAddedTagWithZh(String tag, String zh) {
    return '已添加标签: $tag ($zh)';
  }

  @override
  String get tagBrowserNoMatchingTitle => '未找到匹配标签';

  @override
  String get tagBrowserNoMatchingDesc => '请尝试输入其他英文或中文关键词检索';

  @override
  String get chatSessionManagementTooltip => '会话管理';

  @override
  String get chatModelNoVisionNotice => '当前模型不支持图片输入，请先切换到多模态模型';

  @override
  String chatMaxAttachmentsNotice(int count) {
    return '一次最多附带 $count 张图片';
  }

  @override
  String get chatImageParseFailedNotice => '图片解析失败，请换一张图片重试';

  @override
  String get chatModelNoVisionBeforeSendNotice => '当前模型不支持图片输入，发送前请切换到多模态模型';

  @override
  String get chatInputHint => '输入消息...';

  @override
  String get chatCharacterMentionHeader => '词库角色';

  @override
  String get chatLinkedCharacterRemoveTooltip => '移除关联角色';

  @override
  String get chatSendTooltip => '发送（Enter）';

  @override
  String get chatSendingTooltip => '正在回复';

  @override
  String get chatThinkingLabel => '思考:';

  @override
  String get chatThinkingEffortNone => '无';

  @override
  String get chatThinkingEffortLow => '低';

  @override
  String get chatThinkingEffortMedium => '中';

  @override
  String get chatThinkingEffortHigh => '高';

  @override
  String get chatThinkingEffortXHigh => '超高';

  @override
  String get chatThinkingEffortMax => '最高';

  @override
  String get chatSessionUsageEmpty => '当前会话暂无 Token 用量记录';

  @override
  String get chatSessionUsageTitle => '当前会话 Token 用量';

  @override
  String chatSessionUsageDetail(String input, String output, String total) {
    return '输入 $input · 输出 $output · 总计 $total';
  }

  @override
  String chatSessionUsageCacheRead(String cacheRead) {
    return ' · 缓存读 $cacheRead';
  }

  @override
  String chatSessionUsageCacheReadWithRate(String cacheRead, String rate) {
    return ' · 缓存读 $cacheRead ($rate%)';
  }

  @override
  String get chatToolNoOutput => '(无输出)';

  @override
  String chatToolResultSummary(int count, String firstLine) {
    return '$count 行 · $firstLine';
  }

  @override
  String get chatThinkingProgress => '正在思考...';

  @override
  String get chatConceiving => '构思中...';

  @override
  String get chatRemoveAttachmentTooltip => '移除附件';

  @override
  String get chatAddAttachmentTooltip => '添加附件';

  @override
  String get rewindBackTooltip => '返回对话 (ESC)';

  @override
  String get rewindTitle => '回溯历史时刻';

  @override
  String get rewindEscExit => 'ESC 退出';

  @override
  String get rewindDescription =>
      '选择要回退的对话。确认后该条消息回到输入框，此时刻及之后的对话与修改都会撤回，不会自动发送。';

  @override
  String get rewindEmptyTitle => '当前会话暂无历史对话轮次可回溯';

  @override
  String get rewindBackAction => '返回对话';

  @override
  String get rewindLatestBadge => '(最新时刻)';

  @override
  String rewindSelectedTurn(int index) {
    return '已选择第 #$index 轮对话';
  }

  @override
  String get rewindSelectPrompt => '请在上方列表中选择要回退的轮次';

  @override
  String get rewindCancelButton => '取消';

  @override
  String get rewindConfirmButton => '回到此时刻';

  @override
  String rewindDiscardSummary(int count) {
    return '撤回后续 $count 轮，此条消息放回输入框';
  }

  @override
  String get rewindRestoreOnlySummary => '此条消息放回输入框，不自动发送';

  @override
  String rewindImageAttachments(int count) {
    return '$count 张图片';
  }

  @override
  String rewindToolCallsCount(int count) {
    return '$count 次工具';
  }

  @override
  String get sessionRenameTitle => '重命名会话';

  @override
  String get sessionRenameHint => '请输入会话新名称...';

  @override
  String get sessionSave => '保存';

  @override
  String get sessionCancel => '取消';

  @override
  String get sessionDeleteTitle => '删除会话';

  @override
  String sessionDeleteConfirm(String title) {
    return '确定要永久删除会话 \"$title\" 吗？此操作无法撤销。';
  }

  @override
  String get sessionDeleteConfirmButton => '删除';

  @override
  String sessionDateFormat(int month, int day, String time) {
    return '$month月$day日 $time';
  }

  @override
  String get sessionBackTooltip => '返回对话';

  @override
  String get sessionTitle => '会话管理';

  @override
  String get sessionNew => '新建会话';

  @override
  String get sessionSearchHint => '搜索历史会话...';

  @override
  String get sessionNoMatchingTitle => '未找到匹配的会话';

  @override
  String get sessionEmptyTitle => '暂无历史会话记录';

  @override
  String get sessionCurrentBadge => '当前';

  @override
  String get sessionRenameAction => '重命名';

  @override
  String get sessionDeleteAction => '删除';

  @override
  String sessionMessageCount(int count) {
    return '$count 条';
  }

  @override
  String get sessionGroupToday => '今天';

  @override
  String get sessionGroupYesterday => '昨天';

  @override
  String get sessionGroupLast7Days => '近 7 天';

  @override
  String get sessionGroupEarlier => '更早';

  @override
  String get sessionFilterAll => '全部';

  @override
  String get sessionFilterEmpty => '空会话';

  @override
  String get sessionInvertSelection => '反选';

  @override
  String get askCardDefaultHeader => '向用户提问';

  @override
  String get askCardPendingConfirm => '待确认';

  @override
  String get askCardCancel => '取消';

  @override
  String get askCardSubmit => '提交回答';

  @override
  String get askCardCustomInputHint => '输入自定义回答...';

  @override
  String get askCardNextQuestion => '下一题';

  @override
  String get askCardPrevQuestionTooltip => '上一题';

  @override
  String get askCardNextQuestionTooltip => '下一题';

  @override
  String get askCardNoticeAction => '前往处理';

  @override
  String get askCardNoticeQuestionTitle => 'AI 正在等待回答';

  @override
  String get askCardNoticePaymentTitle => 'AI 请求点数确认';

  @override
  String get chatThinkingProcess => '思考过程';

  @override
  String get canvasBadgeUnsaved => '未保存';

  @override
  String get canvasBadgeUpscale => '放大';

  @override
  String get canvasBadgeInpaint => '修复';

  @override
  String get canvasBadgeAiEdit => 'AI 编辑';

  @override
  String get canvasBadgeImported => '导入';

  @override
  String get tagCatGeneral => '通用';

  @override
  String get tagCatArtist => '画师';

  @override
  String get tagCatCopyright => '作品';

  @override
  String get tagCatCharacter => '角色';

  @override
  String get tagCatMeta => '元数据';

  @override
  String get llmProtocolOpenAiChat => 'OpenAI 兼容 (/chat/completions)';

  @override
  String get llmProtocolOpenAiResponses => 'Response (/responses)';

  @override
  String get llmProtocolAnthropicMessages => 'Message (/messages)';

  @override
  String get llmProtocolGoogleInteractions =>
      'Google Interactions (/interactions)';

  @override
  String get llmProtocolOpenAiImages => '图像生成 (/images/generations)';

  @override
  String get thinkingFormatAuto => '自动 (按端点识别)';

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
  String get libraryCatCharacter => '角色';

  @override
  String get libraryCatStyle => '风格';

  @override
  String get libraryCatAttire => '服装';

  @override
  String get libraryCatComposition => '构图';

  @override
  String get libraryCatEnvironment => '环境';

  @override
  String get libraryCatEffect => '特效';

  @override
  String get libraryCatOther => '其他';

  @override
  String get libraryCatCustom => '自定义...';

  @override
  String get vmGenDoneUnsaved => '生图完成 (未保存，可点击画板右下角保存)';

  @override
  String vmGenDoneSavedTo(String path) {
    return '生图完成，已保存在 $path';
  }

  @override
  String get vmGenLocalPath => '本地';

  @override
  String get vmGenNoSaveDir => '未设置本地存储目录，请先在设置中配置保存路径。';

  @override
  String get vmGenSaveFailedNoTarget => '保存图片失败：未找到图片或存储目录不可写。';

  @override
  String vmGenSavedTo(String path) {
    return '已保存到 $path';
  }

  @override
  String vmGenSaveFailed(String error) {
    return '保存图片失败: $error';
  }

  @override
  String get vmGenAborted => '已终止生成';

  @override
  String get vmGenEmptyPrompt => '提示词不能为空，请先在左侧或对话框中输入描述。';

  @override
  String get vmGenNoApiKey => '未配置 NovelAI API Key，请点击右上角设置。';

  @override
  String vmGenRequesting(int width, int height, int steps) {
    return '正在请求 NovelAI 生图 (${width}x$height, $steps步)...';
  }

  @override
  String vmGenFailed(String error) {
    return '生图失败: $error';
  }

  @override
  String get vmUpscaleNoImage => '当前画板中无图片可供放大。';

  @override
  String get vmUpscaleNoApiKey => '未配置 NovelAI API Key。';

  @override
  String get vmUpscaleRunning => '正在执行图像超分放大...';

  @override
  String vmUpscaleDoneUnsaved(int width, int height) {
    return '放大完成 (${width}x$height，未保存)';
  }

  @override
  String vmUpscaleDone(int width, int height) {
    return '放大完成 (${width}x$height)';
  }

  @override
  String vmUpscaleFailed(String error) {
    return '放大失败: $error';
  }

  @override
  String get vmChatSlashNoImage => '斜杠指令不支持附带图片，请直接发送对话消息';

  @override
  String vmChatSlashFailed(String error) {
    return '指令执行失败: $error';
  }

  @override
  String vmChatRetryNotice(int attempt, int max, String reason, String retry) {
    return '请求失败自动重试 ($attempt/$max): $reason · $retry';
  }

  @override
  String vmChatRetryDelayed(int seconds) {
    return '$seconds 秒后重试';
  }

  @override
  String get vmChatRetrySoon => '即将重试';

  @override
  String vmChatCompacted(int before, int after) {
    return '上下文已自动压缩 ($before → $after tokens)，更早消息已摘要替换';
  }

  @override
  String vmChatError(String error) {
    return '对话异常: $error';
  }

  @override
  String get vmChatProviderNotConfigured => '未配置 LLM 提供商，请在设置中添加提供商和 API Key。';

  @override
  String get vmChatApiKeyMissing => '当前 LLM 提供商未填写 API Key，请在设置中添加。';

  @override
  String get vmChatContextWindowInsufficient =>
      '压缩后上下文仍超过模型的安全窗口。请释放旧回复、手动压缩，或切换到更大上下文窗口的模型。';

  @override
  String get vmChatModelRequestFailed => '模型请求失败。请检查提供商和模型设置后重试。';

  @override
  String get vmChatForceAborted => '已强制终止当前生成';

  @override
  String get vmCostNoOpusQuota => '当前账号无 Opus 免费额度';

  @override
  String vmCostEstimate(int cost) {
    return '预计消耗 $cost Anlas 点数';
  }

  @override
  String get vmCostWillCost => '将消耗 Anlas 点数';

  @override
  String get vmCostTitle => '点数消耗申请';

  @override
  String vmCostGenQuestion(String reasons, String cost) {
    return '本次生图参数（$reasons）$cost。是否确认生成？';
  }

  @override
  String get vmCostGenConfirm => '确认生成';

  @override
  String get vmCostGenConfirmDesc => '使用当前参数直接生图并扣除点数';

  @override
  String get vmCostGenCancel => '取消生图';

  @override
  String get vmCostGenCancelDesc => '取消本次生成，调整参数至免费区间';

  @override
  String vmCostUpscaleQuestion(int width, int height, int cost) {
    return '将输入尺寸 ${width}x$height 的图片执行官方超分放大，预计消耗 $cost Anlas 点数。是否确认放大？';
  }

  @override
  String get vmCostUpscaleConfirm => '确认放大';

  @override
  String get vmCostUpscaleConfirmDesc => '执行官方超分并扣除点数';

  @override
  String get vmCostUpscaleCancel => '取消放大';

  @override
  String get vmCostUpscaleCancelDesc => '取消本次超分操作';

  @override
  String get vmInpaintConverted => '已将批注转换为修复选区';

  @override
  String vmInpaintSentToBoard(String path) {
    return '已发送到修复画板: $path';
  }

  @override
  String get vmInpaintNoImage => '未找到可供修复的底图，请先选择或生成图片。';

  @override
  String get vmInpaintNoMask => '请先在修复画板框选或用画笔绘制待修复区域。';

  @override
  String get vmInpaintNoApiKey => '未配置 NovelAI API Key，请在设置中输入 Token。';

  @override
  String get vmInpaintRunning => '正在执行局部修复...';

  @override
  String get vmInpaintDone => '局部修复完成';

  @override
  String vmInpaintFailed(String error) {
    return '修复失败: $error';
  }

  @override
  String get vmAiEditNoImage => '未找到可供编辑的底图，请先选择或生成图片。';

  @override
  String get vmAiEditNoModel => '未配置 AI 整图编辑的绘图模型，请在设置 → Models 页选择绘图模型供应商与模型。';

  @override
  String vmAiEditNoKey(String provider) {
    return '绘图模型供应商「$provider」未配置 API Key，请先在设置中填写。';
  }

  @override
  String get vmAiEditEmptyPrompt =>
      '请先输入 AI 整图编辑的修改指令 (修复页提示词设置，或关闭「复用主工作台正向词」后填写)。';

  @override
  String get vmAiEditRunning => 'AI 整图编辑中 (绘图模型处理中，通常需要数十秒)...';

  @override
  String get vmAiEditDone => 'AI 整图编辑完成';

  @override
  String vmAiEditDoneLayers(int count) {
    return 'AI 整图编辑完成，已生成 $count 个图层';
  }

  @override
  String vmAiEditDoneSvg(int count) {
    return 'AI 整图编辑完成，已导出 $count 个 SVG 文件';
  }

  @override
  String vmAiEditDoneLayersAndSvg(int layers, int svgs) {
    return 'AI 整图编辑完成，已生成 $layers 个图层并导出 $svgs 个 SVG 文件';
  }

  @override
  String vmAiEditFailed(String error) {
    return 'AI 整图编辑失败: $error';
  }

  @override
  String vmSessionSwitched(String title) {
    return '已切换会话: $title';
  }

  @override
  String get vmSessionCreated => '已创建新会话';

  @override
  String get vmSessionDeleted => '会话已删除';

  @override
  String get vmRewindChatAndParams => '已回到历史时刻，后续对话与参数修改已撤回';

  @override
  String get vmRewindChatOnly => '已回到历史时刻，后续对话与修改已撤回';

  @override
  String get vmRewindToInput => '已回到该条消息，内容已放回输入框。后续对话已撤回，不会自动发送';

  @override
  String get vmRewindToInputWithParams =>
      '已回到该条消息，内容已放回输入框。后续对话与参数修改已撤回，不会自动发送';

  @override
  String get vmHistoryDeleted => '已从历史记录删除图片';

  @override
  String get vmHistoryCleared => '已清空历史记录';

  @override
  String get vmMetadataApplied => '已应用图片元数据至工作台';

  @override
  String vmPresetSwitched(String name, String description) {
    return '已切换为预设: 【$name】\n$description';
  }

  @override
  String vmCharacterDefaultName(int index) {
    return '角色 $index';
  }

  @override
  String get vmNewCharacterName => '新角色';

  @override
  String get slashHelpHeader => '快捷指令说明：';

  @override
  String get slashDescHelp => '查看指令帮助列表';

  @override
  String get slashDescParams => '查看工作台当前生效的生图参数';

  @override
  String get slashDescPreset => '切换当前 Agent 预设';

  @override
  String get slashDescSkill => '按需加载并执行专业技能';

  @override
  String get slashDescSys => '注入中段系统指令 (下一轮生效，保提示词缓存)';

  @override
  String get slashDescNai =>
      '快速生成插画，支持 --landscape/--portrait/--square/--wallpaper 方向标志';

  @override
  String get slashDescUpscale => '超分放大当前图片';

  @override
  String get slashDescTag => '查询 Danbooru 官方标签联想';

  @override
  String get slashDescAccount => '查询账号等级与 V5 专属体力池';

  @override
  String get slashDescCompact => '手动压缩对话上下文 (摘要替换更早消息，原始消息仍保留)';

  @override
  String get slashDescNew => '新建一个空白会话 (可附带标题)';

  @override
  String get slashDescUndo => '撤回上一条用户消息到输入框 (不自动发送，回复与参数修改一并回滚)';

  @override
  String get slashDescRename => '重命名当前会话';

  @override
  String get slashDescSessions => '列出已保存的会话';

  @override
  String get slashDescClear => '清空对话历史';

  @override
  String get slashArgsName => '<名称>';

  @override
  String get slashArgsPrompt => '<提示词>';

  @override
  String get slashArgsKeyword => '<关键词>';

  @override
  String get slashArgsTitle => '<标题>';

  @override
  String get slashArgsInstruction => '<指令>';

  @override
  String get slashSysUsage => '用法: /sys <系统指令>（将在下一轮生效，不击穿前序缓存）';

  @override
  String get slashSysActiveIntro => '当前生效的中段系统指令：';

  @override
  String get chatSystemInstructionLabel => '系统指令';

  @override
  String get slashPresetListIntro => '可用预设列表：';

  @override
  String get slashPresetUsage => '用法: /preset <预设名称或ID>';

  @override
  String slashPresetNotFound(String query) {
    return '未找到预设 \"$query\"，输入 /preset 查看可用预设。';
  }

  @override
  String get slashSkillListIntro => '可用技能列表：';

  @override
  String get slashSkillUsage => '用法: /skill <技能名称或ID>';

  @override
  String slashSkillLoaded(
    String name,
    String description,
    String systemPrompt,
  ) {
    return '【Skill 已载入】$name\n$description\n\n$systemPrompt';
  }

  @override
  String slashSkillNotFound(String query) {
    return '未找到技能 \"$query\"，输入 /skill 查看可用技能。';
  }

  @override
  String get slashCompactNoProvider => '未配置 LLM 提供商，无法压缩上下文。';

  @override
  String get slashCompactEmpty => '当前对话为空，无需压缩上下文。';

  @override
  String get slashCompactRunning => '正在压缩对话上下文...';

  @override
  String get slashCompactNothing => '上下文没有可压缩的内容 (需要至少两轮对话)，或摘要生成失败。';

  @override
  String slashCompactDone(int before, int after, String summary) {
    return '上下文压缩完成 ($before → $after tokens)。更早的消息已替换为以下摘要，原始消息仍保留在对话流与会话记录中：\n\n$summary';
  }

  @override
  String get slashNewNoTitle => '已创建新会话，开始新的对话吧。';

  @override
  String slashNewWithTitle(String title) {
    return '已创建新会话: $title';
  }

  @override
  String get slashUndoNothing => '没有可撤回的用户消息。';

  @override
  String get slashRenameUsage => '用法: /rename <新标题>';

  @override
  String get slashRenameNoSession => '当前没有活跃会话，无法重命名。';

  @override
  String slashRenamed(String title) {
    return '会话已重命名为 \"$title\"';
  }

  @override
  String get slashSessionsEmpty => '暂无已保存的会话。';

  @override
  String slashSessionsHeader(int count) {
    return '已保存的会话 (共 $count 个，按最近使用排序)：';
  }

  @override
  String slashSessionMsgCount(int count) {
    return '$count 条消息';
  }

  @override
  String get slashSessionCurrentMarker => ' [当前]';

  @override
  String slashSessionsMore(int count) {
    return '…… 其余 $count 个会话请打开会话管理视图查看。';
  }

  @override
  String get slashAccountTitle => 'NovelAI 账号状态：';

  @override
  String slashAccountTier(String tier) {
    return '• 订阅等级: $tier';
  }

  @override
  String slashAccountStamina(String percent) {
    return '• V5 专属体力池: $percent%';
  }

  @override
  String slashAccountAnlas(int total, int fixed, int purchased) {
    return '• 可用 Anlas: $total (赠送: $fixed, 购买: $purchased)';
  }

  @override
  String get slashAccountQuotaExhausted => '• V5 体力配额已透支，生图将按正常价消耗 Anlas';

  @override
  String get slashAccountFailed => '查询账号信息失败，请检查 API Key 设置。';

  @override
  String get slashTagUsage => '用法: /tag <关键词> (例如: /tag silver)';

  @override
  String slashTagNotFound(String query) {
    return '未找到与 \"$query\" 相关的标签。';
  }

  @override
  String slashTagSuggestions(String query, String list) {
    return '标签联想建议 (\"$query\"):\n$list';
  }

  @override
  String get slashUpscaleDone => '已执行超分放大';

  @override
  String get slashNaiUsage => '用法: /nai <提示词>';

  @override
  String slashNaiDone(String path, int width, int height, int seed) {
    return '插画已生成: $path\n尺寸: ${width}x$height, 种子: $seed';
  }

  @override
  String get slashNaiDoneFallback => '完成';

  @override
  String slashUnknown(String cmd) {
    return '未知指令 \"$cmd\"，输入 /help 查看可用指令。';
  }

  @override
  String get vmSlashParamsTitle => '工作台当前生图参数：';

  @override
  String get promptTokenLabel => 'Token';

  @override
  String get promptTokenEstimated => '约';

  @override
  String get promptTokenEstimatedTooltip => 'V3 使用 CLIP 启发式估算，仅作参考';

  @override
  String get promptTokenBreakdownPrompt => '提示词';

  @override
  String get promptTokenBreakdownFixedAffixes => '固定词缀';

  @override
  String get promptTokenBreakdownQualityTags => '质量词';

  @override
  String get promptTokenBreakdownCharacters => '角色';

  @override
  String get promptTokenBreakdownNegativePrompt => '负面提示词';

  @override
  String get promptTokenBreakdownUcPreset => 'UC 预设';

  @override
  String get promptTokenBreakdownCharacterNegatives => '角色负面';

  @override
  String get promptTokenFeatureLimited => '超过文字渲染支持上限，文字渲染功能受限';

  @override
  String get promptTokenOverLimit => '超过模型 Token 上限，超出部分将被截断';

  @override
  String get vmComfyPushing => '正在向 ComfyUI 推送参数…';

  @override
  String vmComfyBridgeUnreachable(String error) {
    return '无法连接 ComfyUI Bridge：$error';
  }

  @override
  String get vmComfyNoPromptPanel => 'ComfyUI 工作流中未发现 Prompt Panel 节点，请先在画布添加';

  @override
  String get vmComfyQueued => '已排队，等待 ComfyUI 出图…';

  @override
  String get vmComfyWaitTimeout =>
      '等待出图超时：请确认 ComfyUI 浏览器画布已打开 (排队需前端在线) 且工作流含 AI Image Output 节点';

  @override
  String vmComfyFailed(String error) {
    return 'ComfyUI 生图失败：$error';
  }

  @override
  String get comfyStatusConnected => 'ComfyUI 已连接';

  @override
  String get comfyStatusConnecting => '正在连接 ComfyUI…';

  @override
  String get comfyStatusDisconnected => 'ComfyUI 未连接';

  @override
  String comfyBridgeNodeSummary(int prompts, int resolutions, int params) {
    return '提示词面板 $prompts · 分辨率 $resolutions · 参数面板 $params';
  }

  @override
  String get comfyBackendNovelAI => 'NovelAI';

  @override
  String get comfyBackendComfyUI => 'ComfyUI';

  @override
  String get comfyBridgeNoPanelHint =>
      '工作流缺少 Prompt Panel 节点；需安装 PromptToolkit 插件并在 ComfyUI 画布中添加节点后保持浏览器画布打开';

  @override
  String get comfySamplerLabel => '采样器';

  @override
  String get comfySchedulerLabel => '调度器';

  @override
  String get comfyFollowWorkflow => '跟随工作流';

  @override
  String get comfyOptionsPendingHint => '连接 ComfyUI 后自动获取可用采样器与调度器';

  @override
  String get settingsSectionComfy => 'ComfyUI 模式';

  @override
  String get settingsComfyEnabledTitle => '启用 ComfyUI 模式';

  @override
  String get settingsComfyEnabledDesc =>
      '经 PromptToolkit AI Bridge 驱动本地或局域网 ComfyUI 生图；此模式下质量词与 UC 预设及 Token 上限计算均不生效';

  @override
  String get settingsComfyBaseUrlTitle => '服务地址';

  @override
  String get settingsComfyBaseUrlHint => 'http://192.168.1.20:8188';

  @override
  String get settingsComfyNodeIdsTitle => '目标节点 ID (可选)';

  @override
  String get settingsComfyNodeIdsHint => '留空自动使用工作流中第一个注册节点';

  @override
  String get settingsComfyPromptNodeHint => 'Prompt Panel 节点 ID';

  @override
  String get settingsComfyResolutionNodeHint => 'Resolution Master 节点 ID';

  @override
  String get settingsComfyParamsNodeHint => 'Params Panel 节点 ID';

  @override
  String get settingsCacheMode => '提示缓存格式';

  @override
  String get settingsCacheModeAuto => '自动';

  @override
  String get settingsCacheModeOff => '不发送缓存提示';

  @override
  String get settingsCacheModeDesc =>
      '自动仅识别 OpenAI 官方及 OpenRouter 的 Anthropic 模型。中转站需确认兼容格式；不发送提示不等于禁用上游自动缓存。';

  @override
  String get settingsCacheRetention => '缓存保留时间';

  @override
  String get settingsCacheRetentionShort => '默认';

  @override
  String get settingsCacheRetentionLong => '延长';

  @override
  String get settingsCacheRetentionDesc =>
      '延长需端点支持：OpenAI 24 小时 / Anthropic 1 小时，可能改变计费。';

  @override
  String get settingsCacheAffinity => '会话亲和请求头';

  @override
  String get settingsCacheAffinityOff => '不发送';

  @override
  String get settingsCacheAffinityDesc => '仅在网关支持时启用，帮助同一会话路由至同一缓存；不保证命中。';

  @override
  String get settingsCachePolicy => '提示词缓存';

  @override
  String get settingsCacheTierOff => '关闭';

  @override
  String get settingsCacheTierStandard => '标准缓存（默认）';

  @override
  String get settingsCacheTierLong => '长保留（1h / 24h）';

  @override
  String get settingsCacheAdvanced => '高级缓存兼容';

  @override
  String get settingsCacheFormatOverride => '缓存格式覆写';

  @override
  String get settingsCacheAffinityAuto => '自动';

  @override
  String get settingsCacheAffinityDisabled => '关闭';

  @override
  String get chatQueueSteer => '插话纠偏';

  @override
  String get chatQueueFollowUp => '顺延排队';

  @override
  String get chatQueueSteerTooltip => '下轮工具完成后立即插话纠偏 (Ctrl+Enter)';

  @override
  String get chatQueueFollowUpTooltip => '当前任务结束后再顺延发送 (Enter)';

  @override
  String get chatQueueSendTooltip => '加入队列发送';

  @override
  String get chatQueuePromoteTooltip => '在下一次工具调用结束后立即发送';

  @override
  String get chatQueueSteerPendingBadge => '下轮工具后';

  @override
  String get chatQueueRemoveTooltip => '取消排队';

  @override
  String chatQueueImageSummary(int count) {
    return '图片 ×$count';
  }

  @override
  String get cacheUsageUnreported => '未报告';

  @override
  String get cacheUsagePartial => '部分报告';

  @override
  String get cacheUsageInputUncached => '输入（未缓存）';

  @override
  String get windowMinimize => '最小化';

  @override
  String get windowRestore => '向下还原';

  @override
  String get windowMaximize => '最大化';

  @override
  String get settingsTabGeneral => '常规';

  @override
  String get settingsTabModels => '模型';

  @override
  String get settingsTabPresets => '预设';

  @override
  String get settingsTabDefaults => '默认';

  @override
  String get settingsTabBill => '账单';

  @override
  String get bootLoadFailedTitle => '启动配置加载失败';

  @override
  String get bootLoadFailedHint => '图片存储目录不可用，请检查存储权限与剩余空间后重试。';

  @override
  String get bootRetry => '重试';

  @override
  String get bootGrantPermission => '授予存储权限';

  @override
  String get bootOpenSettings => '打开应用设置';

  @override
  String get bootContinueAnyway => '继续进入（仅内存缓存）';

  @override
  String get bootStorageFallbackBanner => '图片存储目录不可用，当前以临时内存模式运行；请检查权限或剩余空间。';

  @override
  String get settingsSectionContextManagement => '上下文管理';

  @override
  String get settingsAutoCompaction => '自动压缩';

  @override
  String get settingsAutoCompactionHint => '保留近期消息，将更早内容转换为摘要；原始历史不删除。';

  @override
  String get settingsBackgroundCompaction => '后台异步压缩';

  @override
  String get settingsBackgroundCompactionHint => '安全窗口使用到 70% 时提前压缩；到达上限才等待。';

  @override
  String get settingsAgentPersistentImages => '图片持久发送';

  @override
  String get settingsAgentPersistentImagesHint =>
      '历史轮次的图片附件不再折叠，每轮重发给视觉模型；显著增加 Token 消耗，也可能击穿提示缓存。';

  @override
  String get settingsCompactionProvider => '压缩供应商';

  @override
  String get settingsCompactionProviderHint =>
      '未选择独立模型或配置不可用时使用主模型。压缩请求单独计入账单。';

  @override
  String get settingsCompactionModel => '压缩模型';

  @override
  String get settingsFollowMainModel => '跟随主模型';

  @override
  String get commonSearchHint => '搜索…';

  @override
  String get commonClearInput => '清空输入';

  @override
  String get commonCopied => '已复制';

  @override
  String get commonClickToCopy => '点击复制';

  @override
  String get commonRequiredInput => '内容不能为空';

  @override
  String get commonInputHint => '请输入内容…';

  @override
  String get commonDropImage => '松开鼠标导入图片';

  @override
  String get commonUnrecognizedOption => '未识别';

  @override
  String get commonNoMatchingOptions => '无匹配选项';

  @override
  String get commonResizeWidth => '左右拖动调整宽度（双击重置）';

  @override
  String get inpaintSelectionLabel => '修复选区';

  @override
  String get promptsTransparentBackground => '透明背景';

  @override
  String get promptsQualityTags => '质量词';

  @override
  String get skillFileUnreadable => '无法读取所选文件。';

  @override
  String get promptsPositiveTitle => '正向提示词';

  @override
  String get promptsNegativeTitle => '负向提示词';

  @override
  String get promptsPrefixBadge => '前缀';

  @override
  String get promptsSuffixBadge => '后缀';

  @override
  String get presetLevelStandard => '标准';

  @override
  String get presetLevelLight => '轻量';

  @override
  String get presetLevelHeavy => '强力';

  @override
  String get presetLevelHuman => '人物';

  @override
  String get presetLevelNone => '关闭';

  @override
  String get tagGroupQuality => '画质';

  @override
  String get tagGroupAesthetic => '美学';

  @override
  String get tagGroupComplexity => '复杂度';

  @override
  String get tagGroupYear => '年代';

  @override
  String get tagGroupDataset => '数据集';

  @override
  String get tagGroupAlpha => '透明通道';

  @override
  String get tagGroupRenamed => '改名标签';

  @override
  String get tagGroupOther => '其他';

  @override
  String get tagGroupQualityAesthetics => '画质与美学';

  @override
  String get tagGroupCameraComposition => '镜头与构图';

  @override
  String get tagGroupLighting => '光影与氛围';

  @override
  String get tagGroupExpression => '表情与神情';

  @override
  String get tagGroupHair => '发型与发色';

  @override
  String get tagGroupClothing => '服饰与装扮';

  @override
  String get tagGroupPose => '动作与姿势';

  @override
  String get tagGroupBackground => '背景与场景';

  @override
  String get presetImportButton => '导入预设';

  @override
  String get presetExportButton => '导出预设';

  @override
  String get presetImportInvalidJson => '请选择包含一个预设对象或预设数组的有效 JSON 文件。';

  @override
  String presetImportInvalidField(String field) {
    return '预设字段 $field 缺失或格式错误。权限列表必须显式填写，允许为空数组。';
  }

  @override
  String presetImportUnknownTool(String field) {
    return '未识别工具 $field，请先导入对应工具或检查文件。';
  }

  @override
  String presetImportUnknownParameter(String field) {
    return '未识别参数权限 $field，请检查文件。';
  }

  @override
  String presetTransferFailed(String error) {
    return '预设导入或导出失败：$error';
  }

  @override
  String presetImportedDraft(int count) {
    return '已追加 $count 个预设。点击“保存”保留，点击“取消”放弃；当前使用的预设未切换。';
  }

  @override
  String get skillErrorPackageTooLarge => '技能包不能超过 32 MiB。';

  @override
  String get skillErrorInstructionsTooLarge => 'SKILL.md 不能超过 256 KiB。';

  @override
  String get skillErrorFileType => '请选择 .zip、.skill 或 .md 文件。';

  @override
  String get skillErrorTooManyEntries => '技能包条目过多。';

  @override
  String get skillErrorSpecialFile => '技能包不允许链接或特殊文件。';

  @override
  String skillErrorDuplicatePath(String detail) {
    return '技能包存在重复路径：$detail';
  }

  @override
  String get skillErrorSizeLimit => '技能包超出限制：单文件 8 MiB、总量 32 MiB、512 个文件。';

  @override
  String get skillErrorEncrypted => '不支持加密或损坏的技能包。';

  @override
  String get skillErrorMissingData => '技能包文件数据缺失。';

  @override
  String get skillErrorCompression => '技能包仅支持 ZIP Store / Deflate 压缩。';

  @override
  String get skillErrorChecksum => '技能包长度或 CRC 校验失败。';

  @override
  String get skillErrorInvalidZip => '无法读取 ZIP 技能包，请检查文件是否完整。';

  @override
  String get skillErrorDirectory => '请选择普通技能文件夹，不能选择链接。';

  @override
  String get skillErrorLinkFile => '技能包不允许链接文件。';

  @override
  String get skillErrorPathEscape => '技能包路径越界。';

  @override
  String get skillErrorPackageLimit => '技能包不能超过 32 MiB 或 512 个文件。';

  @override
  String get skillErrorSpecialEntry => '技能包不允许特殊文件。';

  @override
  String get skillErrorOneEntry => '请选择包含一个 SKILL.md 的技能目录或压缩包；多个技能请分别导入。';

  @override
  String get skillErrorInvalidId => '技能标识应为 1–64 位小写字母、数字与连字符，不能以连字符开头或结尾。';

  @override
  String get skillErrorDescription => '标准技能 description 必须为 1–1024 个字符。';

  @override
  String skillErrorDuplicateFile(String detail) {
    return '重复的技能文件：$detail';
  }

  @override
  String get skillErrorFileLimit => '技能包超出文件大小或数量限制。';

  @override
  String get skillErrorTreeConflict => '技能包文件和目录路径冲突。';

  @override
  String get skillErrorRelativePath => '无效的技能包相对路径。';

  @override
  String get skillErrorPathDepth => '技能包目录层级过深。';

  @override
  String skillErrorUnsafePath(String detail) {
    return '不安全的技能包路径：$detail';
  }

  @override
  String get skillErrorStorageId => '无效的技能存储标识。';

  @override
  String get skillErrorMissingPackage => '技能包文件缺失，请重新导入。';

  @override
  String get skillErrorMissingResource => '未找到该技能包内的资源。';

  @override
  String get skillErrorReadLink => '不能读取技能包内的链接。';

  @override
  String get skillErrorResourceEscape => '技能资源路径越界。';

  @override
  String get skillErrorReadSize => '文件超过技能包大小限制。';

  @override
  String get skillErrorUnpackedSize => '解压文件超过大小限制。';

  @override
  String get skillErrorYamlDelimiter => 'SKILL.md 的 YAML 头缺少结束分隔符。';

  @override
  String skillErrorYamlInvalid(String detail) {
    return 'SKILL.md YAML 格式错误：$detail';
  }

  @override
  String get skillErrorYamlMapping => 'SKILL.md 的 YAML 头必须是字段映射。';

  @override
  String get skillErrorYamlDepth => 'SKILL.md YAML 嵌套过深或字段过多。';

  @override
  String get skillErrorYamlKeys => 'YAML 字段名必须是字符串。';

  @override
  String get skillErrorYamlValue => '不支持的 YAML 值。';

  @override
  String skillErrorYamlString(String detail) {
    return 'SKILL.md 的 $detail 必须是字符串。';
  }

  @override
  String get skillErrorYamlBoolean => 'disable-model-invocation 必须是布尔值。';

  @override
  String get promptsUcPreset => 'UC 预设';

  @override
  String get referenceImageBadge => '参考图';

  @override
  String get toolFallbackName => '工具';

  @override
  String get chatAssistantLabel => 'AI 助手';

  @override
  String get chatCopyMessageTooltip => '复制内容';

  @override
  String get chatCopiedTooltip => '已复制';

  @override
  String get chatEditAndRewindTooltip => '编辑并撤回后续对话';

  @override
  String get chatRewindToHereTooltip => '回退到此回复';

  @override
  String get chatScrollToBottomTooltip => '回到底部';

  @override
  String get chatEmptyWelcomeTitle => '有什么可以帮您创作？';

  @override
  String get chatEmptySuggestionDraw => '帮我构思画面并生成图片';

  @override
  String get chatEmptySuggestionRefine => '优化当前提示词标签与权重';

  @override
  String get chatEmptySuggestionAnalyze => '分析画板图片并给出修改建议';

  @override
  String get chatToolArgsLabel => '调用参数';

  @override
  String get chatToolOutputLabel => '返回结果';

  @override
  String get settingsFrameRateLimit => '帧率上限';

  @override
  String get settingsFrameRateLimitSubtitle =>
      '限制高刷新率显示器的最高渲染帧率，降低 GPU 光栅负载与卡顿';

  @override
  String get frameRateUnlimited => '不限制（随显示器）';

  @override
  String frameRateFpsOption(int fps) {
    return '$fps FPS';
  }

  @override
  String get inpaintExit => '退出修复';

  @override
  String get canvasQuickGenerate => '生成';

  @override
  String get canvasQuickAbort => '终止';

  @override
  String get libraryReturn => '返回';

  @override
  String get canvasActionReadMetadata => '读取图片参数';

  @override
  String get metadataNoParamsNotice => '未检测到生成参数，可尝试提取盲水印或作为参考图导入';

  @override
  String metadataPickImageFailed(String error) {
    return '读取图片失败: $error';
  }

  @override
  String get settingsSectionProviderBehavior => '请求行为';

  @override
  String get settingsModelSectionCapabilities => '模型能力';

  @override
  String get settingsModelSectionParameters => '采样与限制';

  @override
  String get settingsModelSectionCache => '提示词缓存';

  @override
  String get settingsModelSectionPricing => '单价 (\$ / 1M tokens)';

  @override
  String get settingsModelPriceInput => '输入';

  @override
  String get settingsModelPriceOutput => '输出';

  @override
  String get settingsModelPriceCacheRead => '缓存读';

  @override
  String get settingsModelPriceCacheWrite => '缓存写';

  @override
  String get settingsConfirmDeleteProviderTitle => '删除供应商';

  @override
  String settingsConfirmDeleteProviderMessage(String name) {
    return '确定删除供应商「$name」及其下的模型配置吗？';
  }

  @override
  String get settingsEndpointCopied => '已复制完整接口地址';

  @override
  String get presetDuplicateToEdit => '复制并自定义';

  @override
  String get presetCopyPrompt => '复制提示词';

  @override
  String get presetCopiedPrompt => '已复制系统提示词';

  @override
  String get presetConfirmDeleteTitle => '删除预设';

  @override
  String presetConfirmDeleteMessage(String name) {
    return '确定删除预设「$name」吗？';
  }

  @override
  String get presetEnableAll => '全部启用';

  @override
  String get presetDisableAll => '全部停用';

  @override
  String get skillSearchHint => '搜索技能名称、标识或描述';

  @override
  String get skillNoMatching => '没有匹配的技能';

  @override
  String get skillConfirmDeleteTitle => '删除技能';

  @override
  String skillConfirmDeleteMessage(String name) {
    return '确定删除自定义技能「$name」吗？此操作会立即生效。';
  }

  @override
  String get skillImportFileDesc => '支持 .zip、.skill 技能包或单个 SKILL.md 文件';

  @override
  String get skillImportFolderDesc => '导入包含 SKILL.md 与配套资源的本地目录';

  @override
  String get skillImportPasteDesc => '直接粘贴 SKILL.md 文本内容并解析';

  @override
  String get toolSearchHint => '搜索工具名称、标识或描述';

  @override
  String get toolNoMatching => '没有匹配的工具';

  @override
  String get toolConfirmDeleteTitle => '删除自定义工具';

  @override
  String toolConfirmDeleteMessage(String name) {
    return '确定删除自定义工具「$name」吗？此操作会立即生效。';
  }

  @override
  String get toolFormatSchema => '格式化 JSON';

  @override
  String get toolFormatSchemaInvalid => 'JSON 格式无效，无法格式化';

  @override
  String get settingsSectionLibrarySync => '词库云同步';

  @override
  String get settingsLibrarySyncEndpointTitle => '同步服务地址';

  @override
  String get settingsLibrarySyncEndpointHint =>
      'https://your-worker.workers.dev';

  @override
  String get settingsLibrarySyncTokenTitle => '访问密钥 (Token)';

  @override
  String get settingsLibrarySyncTokenHint => '在 Worker 中配置的 SYNC_TOKEN';

  @override
  String get settingsLibrarySyncNamespaceTitle => '命名空间';

  @override
  String get settingsLibrarySyncNamespaceHint => 'default';

  @override
  String get librarySyncButton => '云同步';

  @override
  String get librarySyncingLabel => '同步中...';

  @override
  String get librarySyncSettingsMenu => '云同步设置...';

  @override
  String get librarySyncMergeMenu => '立即云同步 (双向合并)';

  @override
  String get librarySyncForcePushMenu => '强制上传覆盖云端';

  @override
  String get librarySyncForcePullMenu => '强制拉取覆盖本地';

  @override
  String get librarySyncDialogTitle => '词库云同步';

  @override
  String get librarySyncDialogSubtitle =>
      '通过 Cloudflare Workers + D1 免费同步词组合与去重预览图。';

  @override
  String get librarySyncTestConnection => '测试连接';

  @override
  String get librarySyncTesting => '测试中...';

  @override
  String librarySyncTestSuccess(int entries, int images, int revision) {
    return '连接成功：云端 $entries 条词条 · $images 张预览图 (版本 r$revision)';
  }

  @override
  String librarySyncTestFailed(String error) {
    return '连接失败：$error';
  }

  @override
  String get librarySyncSaveConfig => '保存配置';

  @override
  String get librarySyncConfigSaved => '已保存云同步配置';

  @override
  String librarySyncLastSynced(String time) {
    return '上次同步：$time';
  }

  @override
  String get librarySyncNeverSynced => '尚未同步过';

  @override
  String librarySyncDoneUpToDate(int revision) {
    return '云同步完成，本地与云端已一致 (r$revision)';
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
    return '同步完成：上传 $pushed · 拉取 $pulled · 删本地 $deletedLocal · 删云端 $deletedRemote · 图 ↑$uploadedImages/↓$downloadedImages';
  }

  @override
  String librarySyncForcePushDone(int count, int images) {
    return '已强制上传覆盖云端 ($count 条，上传图片 $images 张)';
  }

  @override
  String librarySyncForcePullDone(int count, int images) {
    return '已强制拉取覆盖本地 ($count 条，下载图片 $images 张)';
  }

  @override
  String librarySyncFailed(String error) {
    return '云同步失败：$error';
  }

  @override
  String get librarySyncForcePushConfirmTitle => '强制上传覆盖云端';

  @override
  String get librarySyncForcePushConfirmMessage =>
      '将用本地当前全部词条覆盖云端命名空间中的记录（云端多余条目会被标记删除）。确定继续吗？';

  @override
  String get librarySyncForcePullConfirmTitle => '强制拉取覆盖本地';

  @override
  String get librarySyncForcePullConfirmMessage =>
      '将用云端词库完全替换本地当前词库，本地未同步的新增或修改将被覆盖且无法撤销。确定继续吗？';

  @override
  String get librarySyncStatusUnconfigured => '未配置';

  @override
  String get librarySyncStatusConfigured => '已配置';

  @override
  String get librarySyncStatusConnected => '已连接';

  @override
  String get librarySyncStatusError => '连接异常';

  @override
  String get librarySyncConfigSection => '连接配置';

  @override
  String get librarySyncConfigCollapsedHint => '展开可修改 Worker 地址、密钥或命名空间';

  @override
  String get librarySyncOverwriteSection => '强制覆盖与恢复';

  @override
  String get librarySyncOverwriteSectionHint => '仅在冲突无法合并或需要整库重置时使用';

  @override
  String get librarySyncForcePushHint => '以本地为准覆盖云端（云端多余条目将标记为已删除）';

  @override
  String get librarySyncForcePullHint => '以云端为准替换本地（本地未同步的修改会丢失）';

  @override
  String get librarySyncOverwriteConfirmButton => '确认覆盖';

  @override
  String get librarySyncEndpointSubtitle => '已部署的 Cloudflare Worker 访问地址';

  @override
  String get librarySyncTokenSubtitle => '与 Worker 中配置的 SYNC_TOKEN Secret 一致';

  @override
  String get librarySyncNamespaceSubtitle => '用于隔离多套词库（默认 default）';

  @override
  String get canvasQuickPromptTooltip => '打开精简提示词面板';

  @override
  String get quickPromptOpenFullTooltip => '展开完整提示词面板';

  @override
  String quickPromptCharactersCount(int enabled, int total) {
    return '$enabled/$total 已启用';
  }

  @override
  String get notifications => '通知';

  @override
  String get notificationsTooltip => '通知与错误记录';

  @override
  String get notificationCenterTitle => '通知记录';

  @override
  String get notificationCenterEmpty => '暂无通知记录';

  @override
  String get notificationCenterCopyAll => '复制全部';

  @override
  String get notificationCenterClearAll => '清空记录';

  @override
  String get notificationCenterCopied => '已复制到剪贴板';

  @override
  String get notificationSourceGeneration => '生图';

  @override
  String get notificationSourceInpaint => '局部修复';

  @override
  String get notificationSourceAgent => '助手';

  @override
  String get notificationSourceAccount => '账号';

  @override
  String get notificationSourceComfyUi => 'ComfyUI';

  @override
  String get notificationSourceStorage => '存储';

  @override
  String get notificationSourceSystem => '系统';

  @override
  String vmAccountRefreshFailed(String error) {
    return '刷新 NovelAI 账号信息失败：$error';
  }

  @override
  String get settingsTabExtensions => '技能与 MCP';

  @override
  String get settingsSubtitleExtensions =>
      '管理专业技能包（支持压缩包拖拽导入）与外部 MCP 服务（通过 CodeMode 按需编排）';

  @override
  String get extensionsSegmentSkills => '技能库';

  @override
  String get extensionsSegmentMcp => 'MCP 服务';

  @override
  String get skillFilterAll => '全部';

  @override
  String get skillFilterBuiltin => '内置';

  @override
  String get skillFilterCustom => '自定义';

  @override
  String get skillFilterPackaged => '含资源包';

  @override
  String get skillBadgeModified => '已修改';

  @override
  String get skillResetDefault => '恢复默认';

  @override
  String skillResetDefaultSuccess(String name) {
    return '已恢复内置技能「$name」为出厂默认';
  }

  @override
  String get skillBuiltinOverrideHint => '修改内置技能将保存为本地覆盖版本，可随时恢复出厂默认。';

  @override
  String get skillDropHintTitle => '拖拽 .zip / .skill / .md 或技能文件夹到此处导入';

  @override
  String get skillDropHintSubtitle =>
      '支持标准 Agent Skills 压缩包（含单技能或多技能合集），也支持下方按钮导入';

  @override
  String get skillDropActiveTitle => '松开鼠标即可解析并预览技能包';

  @override
  String get skillImportArchive => '导入压缩包 / 文件';

  @override
  String get skillBatchImportTitle => '批量导入技能包';

  @override
  String skillBatchImportSubtitle(int count) {
    return '在压缩包中检测到 $count 个技能，勾选需要导入的条目：';
  }

  @override
  String skillBatchImportButton(int count) {
    return '导入选中 ($count)';
  }

  @override
  String get skillBatchImportConflict => 'ID 冲突（已存在）';

  @override
  String skillBatchImportSuccess(int count) {
    return '已导入 $count 个技能';
  }

  @override
  String get skillResourcePreviewEmpty => '点击上方文件名可预览包内资源内容';

  @override
  String skillResourceBinaryHint(int bytes) {
    return '该资源为二进制文件（$bytes 字节），已随技能包托管保存。';
  }

  @override
  String get skillManageLibraryButton => '管理技能库';

  @override
  String get skillDuplicateAndEnable => '复制预设并启用';

  @override
  String get presetAllowMcpTools => '允许 MCP 工具（CodeMode）';

  @override
  String get presetAllowMcpToolsHint =>
      '开启后，已连接的 MCP 服务工具将自动收纳到 CodeMode 二级索引，由 describe_tools 与 run_pipeline 按需调度，不占用顶层上下文。';

  @override
  String get mcpCodeModeNotice =>
      '所有已连接的 MCP 工具都会通过 CodeMode（describe_tools + run_pipeline）按需索引与编排，不直接塞入顶层工具 Schema，既省 Token 又稳缓存。';

  @override
  String get mcpAddServer => '添加 MCP 服务';

  @override
  String get mcpImportJson => '粘贴 JSON 导入';

  @override
  String get mcpExportJson => '复制 JSON';

  @override
  String get mcpReconnectAll => '全部重连';

  @override
  String get mcpEmptyTitle => '尚未配置 MCP 服务';

  @override
  String get mcpEmptySubtitle =>
      '支持 Streamable HTTP / SSE（全平台）与本地 Stdio 命令（桌面端），也可直接粘贴标准 mcpServers JSON。';

  @override
  String get mcpStatusConnected => '已连接';

  @override
  String get mcpStatusConnecting => '连接中';

  @override
  String get mcpStatusDisconnected => '未连接';

  @override
  String get mcpStatusError => '连接失败';

  @override
  String mcpToolsCount(int count) {
    return '$count 个工具';
  }

  @override
  String get mcpReconnect => '重连';

  @override
  String get mcpDialogNewTitle => '添加 MCP 服务';

  @override
  String mcpDialogEditTitle(String name) {
    return '编辑 MCP 服务 · $name';
  }

  @override
  String get mcpFieldName => '服务名称';

  @override
  String get mcpFieldNameHint => '例如：Filesystem / Context7 / 本地工具';

  @override
  String get mcpFieldId => '服务标识 (ID)';

  @override
  String get mcpFieldIdHint => '用于工具前缀 mcp_<id>_<tool>，留空自动生成';

  @override
  String get mcpFieldTransport => '传输协议';

  @override
  String get mcpTransportHttp => 'HTTP / SSE';

  @override
  String get mcpTransportStdio => 'Stdio 本地命令';

  @override
  String get mcpFieldUrl => '端点 URL';

  @override
  String get mcpFieldUrlHint =>
      'https://example.com/mcp 或 http://127.0.0.1:3000/mcp';

  @override
  String get mcpFieldHeaders => 'HTTP 请求头（每行 Key: Value，可选）';

  @override
  String get mcpFieldHeadersHint => 'Authorization: Bearer your-token';

  @override
  String get mcpFieldCommand => '可执行命令 (command)';

  @override
  String get mcpFieldCommandHint => '例如：npx / uvx / python / node';

  @override
  String get mcpFieldArgs => '命令参数（每行一个参数，可选）';

  @override
  String get mcpFieldArgsHint =>
      '-y\n@modelcontextprotocol/server-filesystem\nD:/Workspace';

  @override
  String get mcpFieldEnv => '环境变量（每行 KEY=VALUE，可选）';

  @override
  String get mcpFieldEnvHint => 'API_KEY=your-key';

  @override
  String get mcpFieldTimeout => '请求超时（秒）';

  @override
  String get mcpStdioDesktopOnly =>
      'Stdio 本地命令仅支持桌面端（Windows / macOS / Linux）。';

  @override
  String get mcpImportJsonTitle => '导入 mcpServers JSON';

  @override
  String get mcpImportJsonHelp =>
      '兼容 Claude Desktop / Cursor / Antigravity 的 mcpServers JSON 格式，同名服务将覆盖更新。';

  @override
  String mcpImportJsonSuccess(int count) {
    return '已导入 $count 个 MCP 服务';
  }

  @override
  String get mcpExportJsonCopied => '已复制 mcpServers JSON 到剪贴板';

  @override
  String get mcpConfirmDeleteTitle => '删除 MCP 服务';

  @override
  String mcpConfirmDeleteMessage(String name) {
    return '确定要删除 MCP 服务「$name」并断开其连接吗？';
  }

  @override
  String get mcpValidationError => '请填写完整的服务名称与端点地址（或命令）。';

  @override
  String get inpaintToolPan => '抓手漫游 (H / 按住空格 / 中键或右键拖拽)';

  @override
  String get inpaintUndoMask => '撤销蒙版 (Ctrl+Z)';

  @override
  String get inpaintRedoMask => '重做蒙版 (Ctrl+Shift+Z)';

  @override
  String get inpaintToggleMaskVisibility => '隐藏蒙版对比原图 (V)';

  @override
  String get inpaintShowMask => '显示蒙版 (V)';

  @override
  String get inpaintZoomOut => '缩小视图';

  @override
  String get inpaintZoomIn => '放大视图';

  @override
  String get inpaintZoomReset => '适应画布 (0)';

  @override
  String get sidebarTabReference => '参考';

  @override
  String get tabReference => '精准参考';

  @override
  String get referencePageSubtitle => '通过参考图控制角色外观、画风与服装 (每张 +5 Anlas)';

  @override
  String get referencePickImage => '选择图片';

  @override
  String get referencePasteImage => '粘贴图片';

  @override
  String get referenceUseCanvasImage => '当前画板图';

  @override
  String get referenceDropTitle => '松开鼠标添加精准参考图';

  @override
  String get referenceDropSubtitle => '支持 PNG / JPG / WebP，可一次拖入多张';

  @override
  String get referenceEmptyTitle => '暂无精准参考图';

  @override
  String get referenceEmptyDescription =>
      '拖入、选择或粘贴图片以引导生成。V5 支持角色、风格与服装参考，强度可调至 5.0。';

  @override
  String get referenceTypeLabel => '参考类型';

  @override
  String get referenceTypeCharacter => '角色';

  @override
  String get referenceTypeCharacterAndStyle => '角色与风格';

  @override
  String get referenceTypeStyle => '风格';

  @override
  String get referenceTypeOutfit => '服装';

  @override
  String get referencePreferSameOutfit => '倾向相同服装';

  @override
  String get referenceStrength => '参考强度';

  @override
  String get referenceFidelity => '保真度';

  @override
  String referenceCostPerGen(int cost) {
    return '+$cost Anlas / 次';
  }

  @override
  String get referenceUnsupportedModelHint => '当前模型不支持精准参考，请切换至 V5 或 V4.5 模型。';

  @override
  String get referenceComfyModeHint => '当前处于 ComfyUI 模式，精准参考仅在 NovelAI 模式下生效。';

  @override
  String get referenceV5InpaintHint => 'V5 局部修复暂不支持精准参考，普通生图正常生效。';

  @override
  String get referenceOutfitUnsupportedBadge => '当前模型不支持服装参考，发送时将忽略';

  @override
  String get referenceClipboardEmpty => '剪贴板中没有可用图片';

  @override
  String referenceImageItemTitle(int index) {
    return '参考图 #$index';
  }

  @override
  String get paramsEffortForcedByReferenceHint =>
      '精准参考需要通常档，移除或停用全部精准参考图后可切回节约档。';

  @override
  String get canvasActionSendToReference => '设为精准参考';

  @override
  String get canvasAddedToReference => '已添加到精准参考';

  @override
  String get vibeTabTitle => 'Vibe Transfer';

  @override
  String get vibePageSubtitle => '迁移参考图氛围与风格 (前 4 张免槽位费，V4/V4.5 新图编码 2 Anlas)';

  @override
  String get vibePickFile => '选择图片 / Vibe';

  @override
  String get vibeDropTitle => '松开鼠标导入 Vibe Transfer';

  @override
  String get vibeDropSubtitle =>
      '支持 PNG / JPG / WebP / .naiv4vibe / .naiv4vibebundle';

  @override
  String get vibeEmptyTitle => '暂无 Vibe Transfer 参考';

  @override
  String get vibeEmptyDescription =>
      '支持拖入图片或官方 .naiv4vibe / .naiv4vibebundle 预编码文件；预编码文件可零编码费直接复用。';

  @override
  String get vibeNormalizeStrengths => '归一化多图强度';

  @override
  String get vibeInfoExtracted => '信息提取度';

  @override
  String get vibeUnsupportedModelHint =>
      'V5 模型暂未开放 Vibe Transfer，请使用「精准参考」或切换至 V4.5 / V4 / V3 模型。';

  @override
  String get vibeBlockedByPreciseHint =>
      '已启用精准参考图，当前生成将优先使用精准参考并忽略 Vibe Transfer。';

  @override
  String vibeOverFourCostHint(int cost) {
    return '启用超过 4 张 Vibe 时，超出的槽位按每张每图 +2 Anlas 计费 (当前 +$cost Anlas)。';
  }

  @override
  String get vibeStatusUnsupported => '当前模型不支持';

  @override
  String get vibeStatusRawV3 => 'V3 原图直传';

  @override
  String get vibeStatusMissingSource => '缺少原图';

  @override
  String get vibeStatusEncoded => '已编码 (0 Anlas)';

  @override
  String get vibeStatusNeedsEncode => '待编码 (+2 Anlas)';

  @override
  String get vibeStatusMissingModelEncoding => '缺少当前模型编码';

  @override
  String get vibeEncodeNow => '立即编码 (2 Anlas)';

  @override
  String get vibeEncodingNow => '编码中...';

  @override
  String get vibeMissingEncodingHint => '该预编码文件不包含当前模型的编码且无原始图，无法在当前模型下使用。';

  @override
  String get vibeV3MissingImageHint =>
      'V3 Vibe Transfer 需要原始图片字节，纯编码文件无法用于 V3。';

  @override
  String get canvasActionSendToVibe => '设为 Vibe Transfer';

  @override
  String get canvasAddedToVibe => '已添加到 Vibe Transfer';

  @override
  String get pasteDialogTitle => '粘贴图片';

  @override
  String get pasteDialogSubtitle => '选择如何处理剪贴板中的图片 (支持数字键 1-4 快速选择)';

  @override
  String get pasteMetadataDetected => '检测到生成元数据';

  @override
  String get pasteMetadataNone => '普通图片';

  @override
  String get pasteActionReadMetadata => '读取图片元数据';

  @override
  String get pasteActionReadMetadataSubtitle => '查看提示词、种子与采样参数，支持一键回填到工作台';

  @override
  String get pasteActionPrecise => '设为精准参考';

  @override
  String get pasteActionPreciseSubtitle => '添加到侧边栏精准参考，用于角色、风格或服装引导';

  @override
  String get pasteActionPreciseUnsupportedSubtitle =>
      '当前模型不支持，切换至 V5 / V4.5 后生效';

  @override
  String get pasteActionVibe => '设为 Vibe Transfer';

  @override
  String get pasteActionVibeSubtitle => '添加到侧边栏 Vibe Transfer，迁移画面氛围与风格';

  @override
  String get pasteActionVibeUnsupportedSubtitle =>
      'V5 暂不支持，切换至 V4.5 / V4 / V3 后生效';

  @override
  String get pasteActionBoard => '导入大画布参考图';

  @override
  String get pasteActionBoardSubtitle => '放入自由画布 / 批注板用于对比或给 AI 审查';

  @override
  String get referenceSaveToLibrary => '保存到词库';

  @override
  String get referencePreferSameOutfitShort => '同服装';

  @override
  String libraryCardPreciseRefBadge(int count) {
    return '精准参考 ×$count';
  }

  @override
  String libraryCardVibeBadge(int count) {
    return 'Vibe ×$count';
  }

  @override
  String get libraryCardApplyReference => '应用参考';

  @override
  String get libraryMenuSelectiveApply => '选择性应用...';

  @override
  String get libraryMenuApplyPreciseRefsOnly => '仅应用精准参考';

  @override
  String get libraryMenuApplyVibesOnly => '仅应用 Vibe Transfer';

  @override
  String librarySelectiveApplyTitle(String title) {
    return '选择性应用 · $title';
  }

  @override
  String get librarySelectiveApplyPromptSection => '提示词';

  @override
  String librarySelectiveApplyPreciseSection(int count) {
    return '精准参考 ($count)';
  }

  @override
  String librarySelectiveApplyVibeSection(int count) {
    return 'Vibe Transfer ($count)';
  }

  @override
  String get librarySelectiveApplySelectAll => '全选';

  @override
  String get librarySelectiveApplyUnselectAll => '取消全选';

  @override
  String get librarySelectiveApplyRefModeLabel => '参考图写入方式';

  @override
  String get librarySelectiveApplyModeAppend => '追加';

  @override
  String get librarySelectiveApplyModeReplace => '替换';

  @override
  String get librarySelectiveApplyConfirm => '应用选中项';

  @override
  String librarySelectiveApplySuccess(String title, String parts) {
    return '已应用「$title」($parts)';
  }

  @override
  String get libraryApplyRefMissingFiles => '未能加载参考图（本地图片文件缺失）';

  @override
  String get libraryEditFieldReferenceGuides => '关联精准参考与 Vibe';

  @override
  String get libraryEditImportWorkspaceRefs => '导入当前工作台';

  @override
  String get libraryEditAddPreciseRef => '添加精准参考';

  @override
  String get libraryEditAddVibeRef => '添加 Vibe';

  @override
  String get libraryEditWorkspaceRefsEmpty => '当前工作台没有可导入的精准参考或 Vibe';

  @override
  String libraryEditImportedWorkspaceRefs(int precise, int vibe) {
    return '已导入 $precise 张精准参考、$vibe 条 Vibe';
  }

  @override
  String get referenceClearConfirmTitle => '清空精准参考';

  @override
  String referenceClearConfirmMessage(int count) {
    return '将移除当前全部 $count 张精准参考图。';
  }

  @override
  String get vibeClearConfirmTitle => '清空 Vibe Transfer';

  @override
  String vibeClearConfirmMessage(int count) {
    return '将移除当前全部 $count 条 Vibe Transfer，未保存的编码将丢失。';
  }

  @override
  String get canvasActionSaveToLibraryInbox => '保存到词库待整理区';

  @override
  String get canvasSavedToLibraryInbox => '已保存到词库待整理区';

  @override
  String get canvasSaveToLibraryInboxFailed => '图片与提示词均为空，未保存到待整理区';

  @override
  String get libraryCategoryInbox => '待整理';

  @override
  String get libraryInboxEmptyTitle => '待整理区为空';

  @override
  String get libraryInboxEmptyDescription =>
      '在画板或历史图片上右键「保存到词库待整理区」，可暂存主提示词、角色提示词与图片，后续交给助手统一整理。';

  @override
  String get libraryInboxAskAgentAll => '让助手整理全部';

  @override
  String get libraryInboxAskAgentOne => '让助手整理';

  @override
  String get libraryInboxManualConvert => '手动建词条';

  @override
  String get libraryInboxClearAll => '清空';

  @override
  String get libraryInboxClearConfirmTitle => '清空待整理区';

  @override
  String libraryInboxClearConfirmMessage(int count) {
    return '将删除待整理区内的全部 $count 项，尚未转存为正式词条的暂存图也会被清理。';
  }

  @override
  String get libraryInboxCleared => '已清空待整理区';

  @override
  String get libraryInboxDeleted => '已删除待整理项';

  @override
  String get libraryInboxCopiedPrompt => '已复制待整理提示词';

  @override
  String libraryInboxCharacterCount(int count) {
    return '$count 个角色';
  }

  @override
  String get libraryInboxAgentBusy => '助手正在回复中，请稍后再试';

  @override
  String get libraryInboxAgentPromptAll =>
      '请帮我整理词库待整理区中的全部条目：先调用 prompt_library(action: \"list_inbox\") 查看清单，逐条用 read_inbox 读取完整主提示词、角色提示词与图片，按角色/风格/服装/构图/环境/特效等分类提炼并查重后存入正式词库（可用 preview_inbox_id 复用待整理图片作为预览图），整理完成后调用 delete_inbox 清理已处理的待整理项。';

  @override
  String libraryInboxAgentPromptOne(String id) {
    return '请帮我整理词库待整理区中 ID 为 $id 的条目：调用 prompt_library(action: \"read_inbox\", inbox_id: \"$id\") 查看其主提示词、角色提示词与图片，拆解提炼为合适的正式词库条目并查重入库（可用 preview_inbox_id: \"$id\" 复用该图片作预览图），整理完成后调用 delete_inbox 删除该待整理项。';
  }

  @override
  String get settingsLibrarySyncAutoTitle => '自动云同步';

  @override
  String get settingsLibrarySyncAutoSubtitle => '启动时及词库变更后自动双向合并';

  @override
  String get settingsLibrarySyncAutoIntervalTitle => '定时同步间隔';

  @override
  String get librarySyncIntervalChangeOnly => '仅启动与变更时';

  @override
  String librarySyncIntervalMinutes(int minutes) {
    return '每 $minutes 分钟';
  }

  @override
  String get librarySyncAutoBadge => '自动同步';

  @override
  String get libraryInboxOrganizerSettings => '整理设置';

  @override
  String get libraryInboxOrganizerModelTitle => '后台整理模型';

  @override
  String get libraryInboxOrganizerProviderTitle => '整理供应商';

  @override
  String get libraryInboxOrganizerAutoRerunTitle => '分离后自动重跑预览图';

  @override
  String get libraryInboxOrganizerAutoRerunSubtitle =>
      '拆出角色/服装/构图等条目后，后台分别重跑专属预览图（受免点保护，不改工作台）';

  @override
  String get libraryInboxLogsTitle => '后台整理日志';

  @override
  String get libraryInboxLogsEmpty => '暂无整理日志';

  @override
  String get libraryInboxStopOrganizing => '停止整理';

  @override
  String get libraryInboxClearLogs => '清空日志';

  @override
  String get libraryInboxRunningBanner => '后台整理运行中';

  @override
  String get libraryInboxViewLogs => '查看日志';

  @override
  String get libraryInboxHideLogs => '收起日志';

  @override
  String get libraryInboxDetailTitle => '待整理项详情';

  @override
  String get libraryInboxMainPromptLabel => '主提示词（不含固定词缀）';

  @override
  String get libraryInboxMainNegativeLabel => '主负面提示词';

  @override
  String get libraryInboxCharactersLabel => '角色提示词';

  @override
  String get libraryInboxAddCharacter => '添加角色';

  @override
  String get libraryInboxCharacterNameHint => '角色名称（可选）';

  @override
  String get libraryInboxCharacterPromptHint => '角色正向提示词';

  @override
  String get libraryInboxCharacterNegativeHint => '角色负面提示词（可选）';

  @override
  String get libraryInboxSavedChanges => '已保存待整理项修改';

  @override
  String get libraryEditFieldCharacters => '多角色提示词';

  @override
  String get libraryEditImportWorkspaceChars => '导入当前工作台角色';

  @override
  String get libraryEditWorkspaceCharsEmpty => '当前工作台没有启用的角色提示词';

  @override
  String get libraryEditFieldLinkedEntries => '关联条目';

  @override
  String get libraryEditAddLinkedEntry => '关联词条';

  @override
  String get libraryEditLinkedEntryEmpty => '暂无其他可关联的词库条目';

  @override
  String get libraryEditLinkedEntryHint => '关联所属角色或配套套装';

  @override
  String libraryCardCharacterPromptBadge(int count) {
    return '角色词 ×$count';
  }

  @override
  String libraryCardLinkedLabel(String title) {
    return '关联：$title';
  }

  @override
  String librarySentComboToAgent(String title) {
    return '已将「$title」发送到助手输入框';
  }

  @override
  String get settingsSectionInboxOrganizer => '词库后台整理';

  @override
  String get libraryInboxOrganizerCategoriesTitle => '允许拆分的分类';

  @override
  String get libraryInboxOrganizerCategoriesHint => '取消勾选的分类将被禁止由后台助手拆出';

  @override
  String get libraryInboxOrganizerAtLeastOneCategory => '至少保留一个允许拆分的分类';

  @override
  String get libraryInboxOrganizerPresetTitle => '附加系统预设';

  @override
  String get libraryInboxOrganizerPresetDefault => '不附加（仅内置规则）';

  @override
  String get libraryInboxOrganizerCustomInstructionsTitle => '自定义整理指令';

  @override
  String get libraryInboxOrganizerCustomInstructionsHint =>
      '可选：补充拆解偏好，如保留画师词、命名风格、特殊合并规则等…';

  @override
  String get settingsProviderDefaultCache => '默认缓存策略';

  @override
  String get settingsProviderApplyCacheToAll => '应用到全部模型';

  @override
  String settingsProviderApplyCacheDone(int count) {
    return '已将缓存策略应用到 $count 个模型';
  }

  @override
  String get settingsAgentImageRetentionTitle => '历史图片发送策略';

  @override
  String get settingsAgentImageRetentionPerTurn => '每轮折叠';

  @override
  String get settingsAgentImageRetentionRecentCache => '保留近期（缓存优先）';

  @override
  String get settingsAgentImageRetentionAlways => '始终保留';

  @override
  String get settingsAgentRetainedImageCountTitle => '近期保留图片上限';

  @override
  String get skillTooltipPinPrefix => '常驻系统前缀（跨会话共享缓存）';

  @override
  String get skillTooltipUnpinPrefix => '取消常驻前缀';

  @override
  String get skillBadgePinned => '常驻';

  @override
  String chatSessionCacheActiveHitRate(String rate) {
    return '连续命中 $rate%';
  }

  @override
  String chatSessionCacheDriftCount(int count) {
    return '短间隔归零 $count 次';
  }

  @override
  String get chatSessionCacheAffinityHint => '检测到连续请求缓存归零，建议为当前模型/供应商开启会话亲和头';

  @override
  String get settingsDiscardChanges => '放弃更改';

  @override
  String get libraryInboxOrganizerThinkingEffortTitle => '思考强度';

  @override
  String get libraryInboxOrganizerThinkingEffortDefault => '默认';

  @override
  String settingsProviderCacheDivergedHint(int count) {
    return '有 $count 个模型使用独立缓存配置';
  }

  @override
  String get settingsProviderCacheSyncAll => '统一覆盖';

  @override
  String settingsProviderCacheAllSynced(int count) {
    return '已同步至全部 $count 个模型';
  }

  @override
  String get librarySeriesLabel => '系列';

  @override
  String get libraryEditFieldSeries => '所属系列';

  @override
  String get libraryEditSeriesHint => '输入或选择系列名（如角色不同形态）';

  @override
  String get libraryEditSeriesSiblings => '同系列条目';

  @override
  String get libraryGroupBySeriesTooltip => '按系列收纳';

  @override
  String get libraryMenuAssignSeries => '收录到系列…';

  @override
  String get libraryMenuCreateSeries => '新建 / 收录系列…';

  @override
  String get libraryMenuOpenSeries => '查看系列';

  @override
  String get libraryMenuRenameSeries => '重命名系列';

  @override
  String get libraryMenuDissolveSeries => '解散系列';

  @override
  String librarySeriesCountBadge(int count) {
    return '$count 项';
  }

  @override
  String get librarySeriesManageTitle => '收录到系列';

  @override
  String get librarySeriesNameLabel => '系列名称';

  @override
  String get librarySeriesNameHint => '如：初音未来 / 赛博套装';

  @override
  String get librarySeriesSelectEntries => '选择词条';

  @override
  String get librarySeriesRemoveFromSeries => '移出系列';

  @override
  String librarySeriesUpdatedToast(String name) {
    return '已更新系列「$name」';
  }

  @override
  String get librarySeriesRemovedToast => '已移出系列';

  @override
  String librarySeriesDissolvedToast(String name) {
    return '已解散系列「$name」';
  }

  @override
  String get librarySeriesDissolveConfirmTitle => '解散系列';

  @override
  String librarySeriesDissolveConfirmMessage(String name) {
    return '确定解散系列「$name」？词条本身不会被删除。';
  }

  @override
  String get librarySeriesAllBack => '全部';

  @override
  String get librarySeriesAddMembers => '收录词条';

  @override
  String librarySentSeriesToAgent(String name) {
    return '已将系列「$name」发送到助手输入框';
  }

  @override
  String get chatLibraryPickerTooltip => '关联词库 (@)';

  @override
  String get chatLibraryPickerSearchHint => '搜索词条或系列…';

  @override
  String get chatLibraryPickerAll => '全部';

  @override
  String get chatLibraryPickerSeriesTab => '系列';

  @override
  String get chatLibraryPickerEmpty => '暂无词库条目';

  @override
  String get chatLibraryPickerInsertSeries => '引用整组';

  @override
  String get chatLibraryMentionSwitchForm => '切换同系列形态';

  @override
  String chatLibraryMentionWholeSeries(int count) {
    return '引用整个系列（$count 项）';
  }

  @override
  String get chatLibraryMentionLinkedEntries => '关联词条';

  @override
  String get chatLibraryAutoLinkedLabel => '自动关联';

  @override
  String get chatLibraryAutoLinkDismissTooltip => '本次不关联';

  @override
  String get chatLibraryMentionRemoveTooltip => '移除关联';

  @override
  String get chatLibraryMentionExpandSeries => '查看形态';

  @override
  String get chatLibraryMentionBackToAll => '返回';

  @override
  String get librarySortTooltip => '排序方式';

  @override
  String get librarySortNewest => '最新创建';

  @override
  String get librarySortOldest => '最早创建';

  @override
  String get librarySortRecentlyUpdated => '最近更新';

  @override
  String get librarySortFavoriteFirst => '收藏优先';

  @override
  String get librarySortTitleAsc => '名称 A→Z';

  @override
  String get librarySortTitleDesc => '名称 Z→A';

  @override
  String get librarySortCategory => '按分类';

  @override
  String get referenceSubTabPrecise => '精准参考';

  @override
  String get referenceSubTabVibe => 'Vibe';

  @override
  String get img2imgTabTitle => '图生图';

  @override
  String get img2imgEmptyTitle => '暂无图生图底图';

  @override
  String get img2imgDropTitle => '松开鼠标设为图生图底图';

  @override
  String get img2imgDropSubtitle => '支持 PNG / JPG / WebP';

  @override
  String get img2imgStrength => '变化强度';

  @override
  String get img2imgNoise => '噪声量';

  @override
  String img2imgSyncResolution(int width, int height) {
    return '同步尺寸 ($width×$height)';
  }

  @override
  String img2imgResolutionSynced(int width, int height) {
    return '已同步生成尺寸为 $width×$height';
  }

  @override
  String get img2imgComfyModeHint => '当前处于 ComfyUI 模式，图生图仅在 NovelAI 模式下生效。';

  @override
  String get img2imgDefaultName => '图生图底图';

  @override
  String get canvasActionSendToImg2Img => '设为图生图';

  @override
  String get canvasAddedToImg2Img => '已设为图生图底图';

  @override
  String get canvasSentToInpaint => '已导入到局部修复';

  @override
  String get importImageDialogTitle => '导入图片';

  @override
  String get pasteActionImg2Img => '设为图生图';

  @override
  String get pasteActionInpaint => '用于局部修复';

  @override
  String get metadataSendToImg2Img => '设为图生图';

  @override
  String get metadataSendToInpaint => '用于局部修复';

  @override
  String get inpaintImportImage => '导入图片';

  @override
  String get pasteActionImportToCanvas => '放入画板';

  @override
  String get canvasImportedToCanvas => '已放入画板';

  @override
  String get metadataImportToCanvas => '放入画板';

  @override
  String get settingsSectionSemanticSearch => '语义检索与重排';

  @override
  String get settingsSemanticPresetTitle => '快捷预设';

  @override
  String get settingsSemanticPresetApply => '套用预设';

  @override
  String get settingsSemanticEmbeddingEnable => '启用 Embedding 向量检索';

  @override
  String get settingsSemanticProviderTitle => 'Embedding 协议';

  @override
  String get settingsSemanticProviderOpenAi => 'OpenAI 兼容';

  @override
  String get settingsSemanticProviderGemini => 'Google Gemini';

  @override
  String get settingsSemanticProviderCohere => 'Cohere';

  @override
  String get settingsSemanticBaseUrlTitle => 'Embedding 地址';

  @override
  String get settingsSemanticApiKeyTitle => 'Embedding 密钥';

  @override
  String get settingsSemanticModelTitle => 'Embedding 模型';

  @override
  String get settingsSemanticDimTitle => '输出维度';

  @override
  String get settingsSemanticDimHint => '0 = 默认';

  @override
  String get settingsSemanticTestButton => '测试连接';

  @override
  String get settingsSemanticTesting => '测试中…';

  @override
  String settingsSemanticTestOk(int dim) {
    return '连接成功 ($dim 维)';
  }

  @override
  String get settingsSemanticRerankEnable => '启用 Rerank 重排';

  @override
  String get settingsSemanticRerankBaseUrlTitle => 'Rerank 地址';

  @override
  String get settingsSemanticRerankApiKeyTitle => 'Rerank 密钥';

  @override
  String get settingsSemanticRerankApiKeyHint => '留空则复用 Embedding 密钥';

  @override
  String get settingsSemanticRerankModelTitle => 'Rerank 模型';

  @override
  String settingsSemanticRerankTestOk(String score) {
    return '连接成功 (得分 $score)';
  }

  @override
  String get settingsSemanticLibraryIndexTitle => '个人词库向量索引';

  @override
  String settingsSemanticLibraryIndexStats(int indexed, int total) {
    return '已索引 $indexed / $total 条';
  }

  @override
  String get settingsSemanticSyncNow => '立即同步';

  @override
  String get settingsSemanticSyncing => '同步中…';

  @override
  String settingsSemanticSyncDone(int updated, int removed) {
    return '同步完成：更新 $updated 条，清理 $removed 条';
  }

  @override
  String get settingsDanbooruRemoteUrlTitle => 'Danbooru 搜索地址';

  @override
  String get settingsTagAutocompleteOnlineTitle => '补全时启用语义增强';

  @override
  String get settingsTagAutocompleteSemanticRouteLocal =>
      '当前优先走本地向量包 (Embedding)';

  @override
  String get settingsTagAutocompleteSemanticRouteRemote => '当前走远程 Danbooru 搜索';

  @override
  String get settingsDanbooruRemoteUrlSubtitleLocalFirst =>
      '搜词优先走本地向量包；此地址用于关联标签与画师推荐';

  @override
  String get settingsDanbooruRemoteUrlSubtitleRemote =>
      '用于 Danbooru 语义搜词、关联标签与画师推荐';

  @override
  String get settingsDanbooruVectorIndexTitle => 'Danbooru 本地向量包';

  @override
  String get settingsDanbooruVectorIndexNone => '未安装（使用远程搜索）';

  @override
  String settingsDanbooruVectorIndexInfo(
    int count,
    int dim,
    String quant,
    String sizeMb,
  ) {
    return '$count 词 · $dim 维 · $quant · $sizeMb MB';
  }

  @override
  String get settingsDanbooruVectorIndexUrlTitle => '向量包下载地址';

  @override
  String get settingsDanbooruVectorIndexImport => '导入文件';

  @override
  String get settingsDanbooruVectorIndexDownload => '下载';

  @override
  String get settingsDanbooruVectorIndexDownloading => '下载中…';

  @override
  String get settingsDanbooruVectorIndexRemove => '移除';

  @override
  String get settingsDanbooruVectorPackDialogTitle => '选择 Danbooru 向量包';

  @override
  String get settingsDanbooruVectorPackSelectButton => '选择下载';

  @override
  String get settingsDanbooruVectorPackTier50k => '轻量 50k';

  @override
  String get settingsDanbooruVectorPackTier80k => '进阶 80k';

  @override
  String get settingsDanbooruVectorPackTierFull => '全量 182k';

  @override
  String get settingsDanbooruVectorPackCustomUrlHint =>
      '自定义直链 (.nhvec / .nhvec.gz)';

  @override
  String get settingsDanbooruVectorPackInstalledBadge => '当前已安装';

  @override
  String get settingsSectionImageStorage => '图片存储与导出';

  @override
  String get settingsTabCloudSync => '云同步';

  @override
  String get cloudSyncSidebarLabel => '云同步';

  @override
  String get cloudSyncSidebarTooltip => '全域云同步';

  @override
  String get cloudSyncQuickSyncNow => '立即同步';

  @override
  String get cloudSyncOpenSettings => '云同步设置';

  @override
  String get cloudSyncStatusSection => '连接与同步状态';

  @override
  String get cloudSyncConnectionSection => 'Cloudflare Worker 连接';

  @override
  String get cloudSyncScopesSection => '同步内容选择';

  @override
  String get cloudSyncAutoAndQuotaSection => '自动同步与免费额度保护';

  @override
  String get cloudSyncMaintenanceSection => '覆盖与存储维护';

  @override
  String get cloudSyncScopePromptLibrary => '词组合预设库';

  @override
  String get cloudSyncScopePromptInbox => '词库待整理区';

  @override
  String get cloudSyncScopeAgentBundle => 'Agent 预设、自定义工具与技能包';

  @override
  String get cloudSyncScopePreferences => '通用偏好、默认参数与主题水印';

  @override
  String get cloudSyncScopeUsageLedger => 'Token 账单账本';

  @override
  String get cloudSyncScopeProviderProfiles => 'LLM 供应商、HTTP MCP 与语义搜索档案';

  @override
  String get cloudSyncScopeSessions => 'Agent 对话会话历史';

  @override
  String get cloudSyncScopeLibraryVectors => '词库语义向量缓存';

  @override
  String get cloudSyncSecretsE2eeTitle => '端到端加密同步 API 密钥';

  @override
  String get cloudSyncSecretsE2eeSubtitle => '开启后使用本地口令加密同步密钥，口令不上传服务器';

  @override
  String get cloudSyncE2eePassphraseTitle => '端到端加密口令';

  @override
  String get cloudSyncE2eePassphraseHint => '输入用于本地加解密的口令';

  @override
  String get cloudSyncIncludeSessionImagesTitle => '会话同步包含附带图片';

  @override
  String get cloudSyncDailyBudgetTitle => '每日自动同步请求上限';

  @override
  String cloudSyncDailyBudgetUsage(int used, int budget) {
    return '今日请求 $used / $budget';
  }

  @override
  String get cloudSyncRunGc => '清理孤儿文件';

  @override
  String cloudSyncGcDone(int count) {
    return '已清理 $count 个未引用云端文件';
  }

  @override
  String cloudSyncWorkerV2Ready(
    String version,
    int entries,
    int blobs,
    String sizeMb,
  ) {
    return 'Worker v$version · $entries 词条 · $blobs 文件 ($sizeMb MB)';
  }

  @override
  String get cloudSyncWorkerLegacyWarning =>
      '当前线上 Worker 仍为旧版 v1，请重新执行 npm run deploy 升级到 v2';

  @override
  String cloudSyncSummaryDone(int pushed, int pulled, int requests) {
    return '同步完成：上传 $pushed · 拉取 $pulled · 本次 $requests 次请求';
  }

  @override
  String cloudSyncSummaryUpToDate(int requests) {
    return '已是最新（本次 $requests 次请求）';
  }

  @override
  String cloudSyncBudgetSkipped(int used, int budget) {
    return '今日自动同步请求已达上限 ($used/$budget)';
  }

  @override
  String get cloudSyncSelectAllScopes => '全选';

  @override
  String get cloudSyncSelectDefaultScopes => '推荐';

  @override
  String get cloudSyncDiffTitle => '同步变更预览';

  @override
  String get cloudSyncDiffConfirmButton => '确认同步';

  @override
  String cloudSyncDiffFilterAll(int count) {
    return '全部 ($count)';
  }

  @override
  String cloudSyncDiffFilterConflict(int count) {
    return '冲突 ($count)';
  }

  @override
  String cloudSyncDiffFilterUpload(int count) {
    return '上传 ($count)';
  }

  @override
  String cloudSyncDiffFilterDownload(int count) {
    return '下载 ($count)';
  }

  @override
  String cloudSyncDiffFilterDelete(int count) {
    return '删除 ($count)';
  }

  @override
  String cloudSyncDiffFilterSkipped(int count) {
    return '跳过 ($count)';
  }

  @override
  String get cloudSyncDiffActionUpload => '上传';

  @override
  String get cloudSyncDiffActionDownload => '下载';

  @override
  String get cloudSyncDiffActionDeleteLocal => '删本地';

  @override
  String get cloudSyncDiffActionDeleteRemote => '删云端';

  @override
  String get cloudSyncDiffActionConflict => '冲突';

  @override
  String get cloudSyncDiffKeepLocal => '保留本地';

  @override
  String get cloudSyncDiffKeepRemote => '保留云端';

  @override
  String get cloudSyncDiffApply => '执行';

  @override
  String get cloudSyncDiffSkip => '跳过';

  @override
  String get cloudSyncDiffBulkKeepLocal => '冲突全留本地';

  @override
  String get cloudSyncDiffBulkKeepRemote => '冲突全留云端';

  @override
  String get cloudSyncDiffLocalSide => '本地';

  @override
  String get cloudSyncDiffRemoteSide => '云端';

  @override
  String cloudSyncDiffFooterSummary(
    int upload,
    int download,
    int delete,
    int skip,
  ) {
    return '上传 $upload · 下载 $download · 删除 $delete · 跳过 $skip';
  }

  @override
  String get cloudSyncDiffNoMatchingItems => '当前筛选下无变更项';

  @override
  String get cloudSyncHistoryButton => '同步记录';

  @override
  String get cloudSyncHistoryTitle => '云同步记录';

  @override
  String get cloudSyncHistoryEmpty => '暂无同步记录';

  @override
  String get cloudSyncHistoryModeAuto => '自动';

  @override
  String get cloudSyncHistoryModeManual => '手动';

  @override
  String get cloudSyncHistoryModeForcePush => '覆盖云端';

  @override
  String get cloudSyncHistoryModeForcePull => '覆盖本地';

  @override
  String cloudSyncPendingConflictsBanner(int count) {
    return '自动同步检测到 $count 处冲突已暂停覆盖，点击核对并选择保留哪边';
  }

  @override
  String get cloudSyncResolveConflictsButton => '处理冲突';

  @override
  String get cloudSyncQuickConfigureNow => '前往配置';

  @override
  String get cloudSyncRecentActivity => '最近记录';

  @override
  String cloudSyncScopesEnabledCount(int enabled, int total) {
    return '已启用 $enabled / $total';
  }

  @override
  String get cloudSyncAutoPausedBanner => '自动同步连续失败已暂停，请手动同步或检查连接';

  @override
  String get cloudSyncE2eePassphraseRequired => '请填写加密口令以启用密钥同步';

  @override
  String get cloudSyncDiffExpandAll => '展开全部';

  @override
  String get cloudSyncDiffCollapseAll => '收起全部';

  @override
  String get cloudSyncDiffSearchHint => '搜索变更项...';

  @override
  String get cloudSyncDiffWinningTag => '将保留';

  @override
  String get cloudSyncDiffEmptyValue => '无';

  @override
  String cloudSyncDiffConfirmWithCount(int count) {
    return '确认同步 ($count)';
  }

  @override
  String cloudSyncDiffSubtitle(int total) {
    return '共 $total 项变更';
  }

  @override
  String cloudSyncDiffSubtitleWithConflicts(int total, int conflicts) {
    return '共 $total 项变更 · $conflicts 处冲突';
  }

  @override
  String cloudSyncHistoryRequestsLabel(int count) {
    return '$count 次请求';
  }

  @override
  String get cloudSyncErrorCopied => '已复制错误信息';

  @override
  String get cloudSyncOverviewTab => '概览';

  @override
  String get cloudSyncConfigTab => '配置';

  @override
  String get cloudSyncHistoryBackToList => '返回记录';

  @override
  String get chatModelErrorTitle => '模型调用失败';

  @override
  String get chatModelErrorDismissTooltip => '关闭错误提示';

  @override
  String chatModelErrorRetryHistory(int count) {
    return '重试记录（$count 次）';
  }

  @override
  String get settingsSectionMobileDock => '移动端底部栏';

  @override
  String get settingsMobileDockBehaviorTitle => '创作入口方式';

  @override
  String get settingsMobileDockModeMerged => '合并长按';

  @override
  String get settingsMobileDockModeExpanded => '平铺展开';

  @override
  String get settingsMobileDockReset => '恢复默认';

  @override
  String get settingsMobileDockVisibleTitle => '已启用图标';

  @override
  String get settingsMobileDockHiddenTitle => '未启用图标';

  @override
  String get settingsMobileDockEmptyHint => '已隐藏全部快捷图标，仅保留右侧生成按钮';

  @override
  String get settingsMobileDockItemComposer => '创作入口（提示词 / 参数 / 参考）';

  @override
  String get settingsMobileDockItemConditionImage => '有图时';

  @override
  String get settingsMobileDockItemConditionUnsaved => '未保存时';

  @override
  String get settingsMobileDockMoveUpTooltip => '前移';

  @override
  String get settingsMobileDockMoveDownTooltip => '后移';

  @override
  String get settingsMobileDockHideTooltip => '隐藏图标';

  @override
  String get settingsMobileDockItemMore => '更多';

  @override
  String get sessionMoreActions => '更多操作';

  @override
  String get resizeDecreaseTooltip => '减小尺寸';

  @override
  String get resizeResetTooltip => '重置尺寸';

  @override
  String get resizeIncreaseTooltip => '增大尺寸';

  @override
  String get settingsKeyFieldShowTooltip => '显示密钥';

  @override
  String get settingsKeyFieldHideTooltip => '隐藏密钥';

  @override
  String get settingsGroupCreation => '创作';

  @override
  String get settingsGroupAssistant => '助手';

  @override
  String get settingsGroupApp => '应用';

  @override
  String get settingsTabDrawing => '绘画';

  @override
  String get settingsTabLibrarySearch => '词库与检索';

  @override
  String get settingsTabAssistant => '助手';

  @override
  String get settingsTabAppearance => '外观与界面';

  @override
  String get drawingSegmentEngine => '引擎与参数';

  @override
  String get drawingSegmentStorage => '存储与导出';

  @override
  String get librarySegmentTagsAndSemantic => '标签与语义';

  @override
  String get librarySegmentOrganizer => '词库整理';

  @override
  String get assistantSegmentPresets => '预设';

  @override
  String get assistantSegmentRuntime => '运行与上下文';

  @override
  String get chatToolNameGenerate => '生成图片';

  @override
  String get chatToolNameUpscale => '放大图片';

  @override
  String get chatToolNameInpaint => '局部修复';

  @override
  String get chatToolNameGetInpaintGeometry => '读取修复区域';

  @override
  String get chatToolNameAiEditImage => 'AI 编辑图片';

  @override
  String get chatToolNameSuggestTags => '联想标签';

  @override
  String get chatToolNameAccountInfo => '查询账号额度';

  @override
  String get chatToolNameGetStudioParameters => '读取工作台参数';

  @override
  String get chatToolNameUpdateStudioParameters => '修改工作台参数';

  @override
  String get chatToolNameRunPipeline => '执行批处理流水线';

  @override
  String get chatToolNameViewCanvasImage => '查看画布图片';

  @override
  String get chatToolNameViewAnnotations => '查看画布批注';

  @override
  String get chatToolNameAddAnnotation => '添加画布批注';

  @override
  String get chatToolNameUpdateAnnotation => '更新画布批注';

  @override
  String get chatToolNameRemoveAnnotation => '删除画布批注';

  @override
  String get chatToolNameClearAnnotations => '清空画布批注';

  @override
  String get chatToolNameManageAnnotations => '管理画布批注';

  @override
  String get chatToolNameListCharacterPrompts => '读取角色提示词';

  @override
  String get chatToolNameAddCharacterPrompt => '添加角色提示词';

  @override
  String get chatToolNameUpdateCharacterPrompt => '修改角色提示词';

  @override
  String get chatToolNameRemoveCharacterPrompt => '删除角色提示词';

  @override
  String get chatToolNameManageCharacterPrompts => '调整角色提示词';

  @override
  String get chatToolNameReferenceGuides => '调整参考图引导';

  @override
  String get chatToolNameDanbooruSearchTags => '搜索标签词库';

  @override
  String get chatToolNameDanbooruRelatedTags => '查询关联标签';

  @override
  String get chatToolNameDanbooruRecommendArtists => '推荐画师标签';

  @override
  String get chatToolNameDanbooruTags => '检索标签词库';

  @override
  String get chatToolNameSearchPromptLibrary => '搜索本地词库';

  @override
  String get chatToolNameAddPromptLibraryEntry => '新增词库条目';

  @override
  String get chatToolNameUpdatePromptLibraryEntry => '更新词库条目';

  @override
  String get chatToolNameDeletePromptLibraryEntry => '删除词库条目';

  @override
  String get chatToolNameSetPromptLibraryPreview => '设置词库预览图';

  @override
  String get chatToolNameGenerateLibraryPreview => '生成词库预览图';

  @override
  String get chatToolNamePromptLibrary => '操作本地词库';

  @override
  String get chatToolNameWebSearch => '联网搜索';

  @override
  String get chatToolNameWebExtract => '提取网页内容';

  @override
  String get chatToolNameWebResearch => '联网调研';

  @override
  String get chatToolNameGetSearchDomains => '查看搜索来源';

  @override
  String get chatToolNameLoadSkill => '加载技能';

  @override
  String get chatToolNameContextMemory => '更新会话记忆';

  @override
  String get chatToolNameDescribeTools => '查看工具说明';

  @override
  String get chatToolNameAskUser => '向用户确认';

  @override
  String chatToolPipelineSteps(int count) {
    return '批处理操作（$count 步）';
  }

  @override
  String chatTimelineRunningStep(String title) {
    return '正在$title...';
  }

  @override
  String chatTimelineActionsWithErrors(int total, int errorCount) {
    return '已执行 $total 项操作（$errorCount 项异常）';
  }

  @override
  String chatTimelineCompletedSingle(String title) {
    return '已完成 · $title';
  }

  @override
  String chatTimelineCompletedMultiple(int total, String title) {
    return '已执行 $total 项操作 · $title';
  }

  @override
  String get chatTimelineShowFullReasoning => '展开全部思考';

  @override
  String get chatTimelineFooterRunning => '正在执行...';

  @override
  String chatTimelineFooterErrors(int errorCount) {
    return '有 $errorCount 项执行异常';
  }

  @override
  String get chatTimelineFooterCompleted => '已完成';

  @override
  String get organizerLogFallbackToolCall => '调用工具';

  @override
  String get organizerLogFallbackToolResult => '工具结果';

  @override
  String get organizerLogFallbackError => '整理出错';

  @override
  String get organizerLogThinkingLive => '正在思考';

  @override
  String get organizerLogSummarizingLive => '正在汇总';

  @override
  String get organizerLogReportTitle => '整理汇报';

  @override
  String get organizerStatusStopRequested => '已请求停止整理…';

  @override
  String get organizerPreviewNoApiKey => '未配置 NovelAI API Key，无法自动重跑预览图。';

  @override
  String organizerPreviewOpusProtected(int cost) {
    return '当前账号无法免点生成该预览图（预计消耗 $cost Anlas，已开启免点保护），已跳过重跑并保留原预览图。';
  }

  @override
  String get organizerPreviewWorkbenchClosed => '工作台已关闭，取消预览图保存。';

  @override
  String get organizerPreviewEmptyBytes => '预览图生成返回空字节。';

  @override
  String get organizerPreviewSaveFailed => '预览图落盘失败。';

  @override
  String organizerPreviewEntryNotFound(String title) {
    return '条目「$title」已不存在。';
  }

  @override
  String organizerPreviewRegenerated(
    String title,
    String id,
    int width,
    int height,
  ) {
    return '已为「$title」($id) 重新生成专属预览图 (${width}x$height)。';
  }

  @override
  String organizerPreviewFailed(String error) {
    return '重跑预览图失败：$error';
  }

  @override
  String get organizerStatusMissingApiKey => '整理未启动：模型未配置 API Key';

  @override
  String get organizerLogTitleMissingConfig => '配置缺失';

  @override
  String organizerLogMissingApiKeyDetail(String modelLabel) {
    return '请先在设置中为「$modelLabel」填写 API Key，或切换为已配置的模型。';
  }

  @override
  String organizerStatusOrganizingOne(String itemId) {
    return '正在后台整理条目 $itemId…';
  }

  @override
  String organizerStatusOrganizingAll(int count) {
    return '正在后台整理全部 $count 项…';
  }

  @override
  String get organizerLogTitleStarted => '后台整理已启动';

  @override
  String organizerLogModelSegment(String modelLabel, String suffix) {
    return '模型: $modelLabel$suffix';
  }

  @override
  String get organizerLogFollowingMainSuffix => ' (跟随主模型)';

  @override
  String organizerLogThinkingSegment(String effort) {
    return '思考: $effort';
  }

  @override
  String organizerLogVisionSegment(String mode) {
    return '视觉: $mode';
  }

  @override
  String get organizerLogVisionSupported => '支持';

  @override
  String get organizerLogVisionTextOnly => '纯文本';

  @override
  String organizerLogAutoRerunSegment(String state) {
    return '自动重跑预览图: $state';
  }

  @override
  String get organizerLogEnabled => '开启';

  @override
  String get organizerLogDisabled => '关闭';

  @override
  String organizerLogPresetSegment(String name) {
    return '附加预设: $name (+内置规则)';
  }

  @override
  String get organizerLogRulesBuiltInOnly => '规则: 仅内置规则';

  @override
  String get organizerLogCustomInstructionsAttached => '已附自定义指令';

  @override
  String organizerLogAllowedCategoriesSegment(String categories) {
    return '允许分类: $categories';
  }

  @override
  String organizerStatusCallingTool(String toolName) {
    return '调用工具: $toolName';
  }

  @override
  String get organizerLogVisualImageAttached => '[已附视觉图片]';

  @override
  String get organizerLogToolResultError => '工具返回错误';

  @override
  String get organizerLogToolResultDone => '工具执行完成';

  @override
  String organizerLogRetryTitle(int attempt, int maxAttempts) {
    return '自动重试 ($attempt/$maxAttempts)';
  }

  @override
  String get organizerLogRuntimeErrorTitle => '运行异常';

  @override
  String get organizerLogStartFailedTitle => '启动失败';

  @override
  String get organizerStatusStopped => '已停止整理';

  @override
  String get organizerStatusEndedWithError => '整理异常结束';

  @override
  String get organizerStatusCompleted => '后台整理已完成';

  @override
  String organizerLogFinishSummary(int remainingInbox, int totalEntries) {
    return '剩余待整理 $remainingInbox 项 · 词库共 $totalEntries 条。';
  }
}
