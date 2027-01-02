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
  String get settingsPromptToolUse => '提示词工具调用';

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
  String chatContextNotes(int count) {
    return '笔记 $count';
  }

  @override
  String get chatContextCompacting => '后台压缩中';

  @override
  String get chatContextFailed => '压缩失败';

  @override
  String get chatContextWindowSection => '当前上下文';

  @override
  String get chatUsageInputLabel => '输入';

  @override
  String get chatUsageInputInclCacheLabel => '输入（含缓存）';

  @override
  String get chatUsageOutputLabel => '输出';

  @override
  String get chatUsageCacheLabel => '缓存读';

  @override
  String get chatUsageCacheReadInclLabel => '其中缓存读';

  @override
  String get chatUsageCacheWriteInclLabel => '其中缓存写';

  @override
  String chatUsageCacheShareOfInput(String rate) {
    return '占输入 $rate%';
  }

  @override
  String get chatUsageCachePartialTooltip => '部分请求未返回缓存读数，暂不统计总占比';

  @override
  String get chatUsageTotalLabel => '总计';

  @override
  String get chatUsageCacheSection => '连续对话缓存命中';

  @override
  String chatUsageCacheActiveTurns(int count) {
    return '$count 轮连续请求';
  }

  @override
  String get chatUsageCacheActiveTooltip => '仅统计 5 分钟内同模型的连续请求，不含首轮冷启动与超时失效轮次';

  @override
  String chatUsageCacheMissedTokens(String tokens) {
    return '未命中 $tokens';
  }

  @override
  String get chatUsageByModelLabel => '按模型';

  @override
  String chatUsageSourceModel(String model) {
    return '统计模型：$model';
  }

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
  String get v5Stamina => 'V5 体力';

  @override
  String get tabParameters => '参数设置';

  @override
  String get tabPrompts => '提示词';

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
  String get settingsSectionAppearance => '外观';

  @override
  String get settingsThemeMode => '主题模式';

  @override
  String get themeModeSystem => '跟随系统';

  @override
  String get themeModeLight => '亮色';

  @override
  String get themeModeDark => '深色';

  @override
  String get settingsAccentSource => '强调色';

  @override
  String get accentModeSystem => '跟随系统';

  @override
  String get accentModeDefault => '经典蓝';

  @override
  String get accentModeAdaptive => '跟随图片';

  @override
  String get accentModeManual => '手动';

  @override
  String get settingsAccentVariant => '取色方案';

  @override
  String get accentVariantTonalSpot => '色调点（默认）';

  @override
  String get accentVariantVibrant => '鲜艳';

  @override
  String get accentVariantExpressive => '表现力';

  @override
  String get accentVariantContent => '内容保真';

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
  String get settingsBackgroundMode => '背景色';

  @override
  String get backgroundModeFollowAccent => '跟随强调色';

  @override
  String get backgroundModeClassic => '经典灰白';

  @override
  String get settingsBackgroundLightColor => '亮色背景';

  @override
  String get settingsBackgroundDarkColor => '深色背景';

  @override
  String get settingsBackgroundColor => '画布背景色';

  @override
  String get settingsShadowIntensity => '界面阴影';

  @override
  String get shadowIntensitySubtle => '轻柔';

  @override
  String get shadowIntensityElevated => '立体';

  @override
  String get settingsSurfaceBorders => '界面描边';

  @override
  String get settingsGlassEffect => '玻璃效果';

  @override
  String get settingsReduceMotion => '减少动画';

  @override
  String get settingsDisableHaptics => '关闭振动';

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
  String get colorPickerHexInvalid => '色值格式无效，请输入 #RRGGBB';

  @override
  String get settingsLanguage => '语言';

  @override
  String get localeChinese => '中文';

  @override
  String get localeEnglish => 'English';

  @override
  String get settingsUiZoom => '界面缩放';

  @override
  String get settingsSectionNovelaiService => 'NovelAI 服务';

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
  String get settingsFetchAllAccountInfo => '刷新点数与体力';

  @override
  String get settingsApiKeyFetchFailed => '获取失败';

  @override
  String get settingsSectionWebSearch => '网络搜索';

  @override
  String get settingsAnySearchKeyTitle => 'AnySearch API Key';

  @override
  String get settingsImageSaveTemplateTitle => '图片命名模板';

  @override
  String get settingsImageSaveTemplatePreview => '路径示例（相对于存储目录）';

  @override
  String get settingsImageSaveInsertMacro => '插入宏';

  @override
  String get settingsImageSavePreset => '套用示例';

  @override
  String get settingsImageSaveDefault => '默认';

  @override
  String get settingsImageSaveByDate => '按日期';

  @override
  String get settingsImageSaveByModel => '按月份与模型';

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
  String get settingsAndroidSaveDirSubtitle =>
      '图片与历史保存在应用私有目录，重启后保留。长按图片选择保存到文件夹可写入公共 Pictures 目录；开启同步导出到系统图库后自动保存也会写入。卸载应用会删除应用内图片。';

  @override
  String get settingsSaveDirHint => '存储路径...';

  @override
  String get settingsChooseButton => '选择';

  @override
  String get settingsAutoSaveTitle => '自动保存生成图片';

  @override
  String get settingsGalleryExportTitle => '同步导出到系统图库';

  @override
  String get settingsExportFolderTitle => '导出文件夹';

  @override
  String get settingsExportFolderNone => '未选择，默认写入系统图库 Pictures/NovelAI';

  @override
  String settingsExportFolderSelected(Object name) {
    return '已选择：$name';
  }

  @override
  String get settingsExportFolderClear => '清除';

  @override
  String get settingsStreamPreviewTitle => '实时生图预览';

  @override
  String get settingsImagePersistenceTitle => '重启后保留图片历史';

  @override
  String get settingsMaxImagesTitle => '历史图片保留上限';

  @override
  String settingsImageCount(int count) {
    return '$count 张';
  }

  @override
  String get settingsSectionTagAutocomplete => 'Danbooru 标签补全';

  @override
  String get settingsTagAutocompleteTitle => '标签自动补全';

  @override
  String get settingsDictUpdateTitle => '词库在线更新';

  @override
  String get settingsDictUpdateNowButton => '立即更新';

  @override
  String get settingsDictAutoCheckTitle => '启动时自动检查更新';

  @override
  String get settingsTagTranslationsTitle => '显示标签中文释义';

  @override
  String get settingsTagColorsTitle => '标签分类着色高亮';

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
  String get settingsModelTemperature => '温度';

  @override
  String get settingsModelReasoning => '深度思考';

  @override
  String get settingsModelThinkingEffort => '思考等级';

  @override
  String get settingsModelMultimodal => '多模态 (图像输入)';

  @override
  String get settingsModelImageOutput => '图像输出';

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
    return '已获取 $count 个模型';
  }

  @override
  String settingsFetchModelsSuccessWithEnriched(int count, int enrichedCount) {
    return '已获取 $count 个模型，其中 $enrichedCount 个已补全 models.dev 参数信息';
  }

  @override
  String get settingsEndpointUrlNotConfigured => '未配置 URL';

  @override
  String get settingsSectionModels => '模型列表';

  @override
  String get settingsSectionImageEdit => 'AI 图像编辑';

  @override
  String get settingsDeleteCurrentProviderTooltip => '删除当前供应商';

  @override
  String get settingsProviderName => '供应商名称';

  @override
  String get settingsProviderNameHint => '如 DeepSeek / OpenAI / 本地 Ollama';

  @override
  String get settingsApiEndpointAndProtocol => 'API 接口与协议';

  @override
  String get settingsLlmApiKeyTitle => 'LLM API Key';

  @override
  String get settingsThinkingParamFormat => '思考参数格式';

  @override
  String get settingsFetchingModels => '获取中...';

  @override
  String get settingsFetchModelsOnline => '在线获取模型';

  @override
  String get settingsImageEditModelTitle => '图像模型';

  @override
  String get settingsDropdownNoModelSelected => '未选择模型';

  @override
  String settingsImageEditUnrecognizedModel(String modelId) {
    return '$modelId（未识别为图像模型）';
  }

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
  String get settingsModelSortThinkingFirst => '思考优先';

  @override
  String get settingsModelSortMultimodalFirst => '多模态优先';

  @override
  String get settingsModelSortImageOutputFirst => '图像模型优先';

  @override
  String get settingsFilterImageOnly => '仅图像模型';

  @override
  String get settingsFilterImageOnlyTooltip => '仅显示支持图像输出的模型';

  @override
  String settingsModelCount(int current, int total) {
    return '$current / $total 个模型';
  }

  @override
  String get settingsNoModelsInProvider => '当前供应商暂无模型';

  @override
  String get settingsNoMatchingImageModels => '当前供应商暂无支持生图的模型';

  @override
  String get settingsExportFolderPickFailed => '选择导出文件夹失败';

  @override
  String settingsNoMatchingModels(String query) {
    return '没有匹配 \"$query\" 的模型';
  }

  @override
  String get settingsBadgeBuiltin => '内置';

  @override
  String get settingsSectionPresetProfile => '预设信息与系统提示词';

  @override
  String get settingsSectionAvailableSkills => '可用技能';

  @override
  String get settingsSectionEnabledTools => '启用的工具';

  @override
  String get settingsSectionModifiableParams => '可修改的参数';

  @override
  String get presetBadgeActiveDefault => '当前默认';

  @override
  String get presetSetAsActiveDefault => '设为当前默认';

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
  String get presetNewSystemPrompt => '你是由 SaltToast 驱动的绘画创作助手。';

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
  String get presetDisplayNameHint => '如 NovelAI 绘图助手';

  @override
  String get presetDescription => '预设描述';

  @override
  String get presetDescriptionHint => '如：支持自然语言与标签构词、参数调节...';

  @override
  String get presetSystemPrompt => '系统提示词';

  @override
  String get presetSystemPromptHint => '输入 AI 助手的核心人设与工作流指引...';

  @override
  String get presetParamPrompt => '提示词';

  @override
  String get presetParamWidth => '宽度';

  @override
  String get presetParamHeight => '高度';

  @override
  String get presetParamScale => '提示词引导';

  @override
  String get presetParamCfgRescale => 'CFG Rescale';

  @override
  String get presetParamQualityPreset => '质量标签';

  @override
  String get presetParamCharacterAiPosition => '角色定位模式';

  @override
  String get skillTooltipExport => '导出技能包 (.zip)';

  @override
  String get skillTooltipEdit => '查看与编辑技能';

  @override
  String get skillTooltipDelete => '删除技能';

  @override
  String get skillNoDescription => '暂无描述';

  @override
  String get skillDialogImportTitle => '导入技能';

  @override
  String get skillDialogNewTitle => '新建技能';

  @override
  String skillDialogEditTitle(String name) {
    return '编辑技能 ($name)';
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
  String get skillSave => '保存技能';

  @override
  String get skillFieldIdHint => '如 v5-architect';

  @override
  String get skillFieldNameHint => '如 NovelAI 提示词与排版';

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
  String get skillImportFile => '选择文件 (.zip / .skill / .md)';

  @override
  String get skillImportFolder => '选择技能文件夹';

  @override
  String get skillImportPaste => '粘贴 SKILL.md';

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
  String get skillIdEmptyError => '技能标识不能为空';

  @override
  String get toolTooltipEdit => '编辑工具';

  @override
  String get toolTooltipInspectSchema => '查看 Schema';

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
    return '如：执行完成，结果：$placeholder';
  }

  @override
  String get toolSave => '保存工具';

  @override
  String get toolNameEmptyError => '工具名称不能为空';

  @override
  String toolSchemaParseError(String error) {
    return 'Schema JSON 解析失败: $error';
  }

  @override
  String get settingsSaveButton => '保存设置';

  @override
  String get settingsSectionModelAndSampler => '模型与采样器';

  @override
  String get settingsDefaultModelTitle => '默认生图模型';

  @override
  String get settingsDefaultSamplerTitle => '默认采样器';

  @override
  String get settingsDefaultNoiseScheduleTitle => '默认噪声调度';

  @override
  String get settingsSectionDefaultStepsAndScale => '默认步数与提示词引导';

  @override
  String get settingsDefaultStepsTitle => '步数';

  @override
  String get settingsDefaultScaleTitle => '提示词引导';

  @override
  String get settingsSectionAgentLoop => '执行限制';

  @override
  String get settingsAgentMaxRetriesTitle => '错误自动重试次数';

  @override
  String get settingsSectionUsageBill => '用量账单';

  @override
  String get billPeriodToday => '今天';

  @override
  String get billPeriodLast7Days => '近 7 天';

  @override
  String get billPeriodLast30Days => '近 30 天';

  @override
  String get billEmptyRecords => '该周期内暂无用量记录';

  @override
  String get billTableHeaderRequests => '请求数';

  @override
  String get billTableHeaderOutput => '输出';

  @override
  String get billTableHeaderCacheRead => '缓存读';

  @override
  String get billTableHeaderHitRate => '命中率';

  @override
  String get billTableHeaderTotal => '总计';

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
  String get billMetricImageTopSource => '主要来源';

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
  String get billImageSourceInpaint => '局部修复';

  @override
  String get billImageSourceUpscale => '官方超分';

  @override
  String get billImageSourcePreview => '词库预览';

  @override
  String billImageCountUnit(int count) {
    return '$count 张';
  }

  @override
  String get paramsSectionModel => '模型';

  @override
  String get paramsEffort => '算力';

  @override
  String get paramsEffortHigh => '高';

  @override
  String get paramsEffortMedium => '中';

  @override
  String get paramsEffortMediumHint =>
      '锁定 14 步与 Euler Ancestral，不支持调整提示词引导重缩放及自定义负面提示词；正向提示词中的负权重仍可用。';

  @override
  String get promptsMediumUcLocked => '中算力档使用固定负面提示词预设。此处内容会保留，切回高算力档后恢复。';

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
  String get paramsSeedTimingGroup => '更新时机';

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
  String get paramsAddWatermark => '添加水印';

  @override
  String get paramsKeepOriginalImage => '保持原图像';

  @override
  String get resolutionTitle => '分辨率';

  @override
  String get resolutionOrientationLandscape => '横向';

  @override
  String get resolutionOrientationPortrait => '纵向';

  @override
  String get resolutionOrientationSquare => '正方形';

  @override
  String get resolutionOrientationSquareDisabled => '正方形（Wallpaper 暂无 1:1 比例）';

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
  String get watermarkSmartPositionApplied => '已自动放置到细节最少的区域';

  @override
  String get watermarkSmartPositionNoImage => '画板暂无图片，无法智能选位';

  @override
  String get watermarkPositionTitle => '位置';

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
  String get watermarkAutoContrast => '自动对比度';

  @override
  String get watermarkScalePercent => '缩放 (%)';

  @override
  String get watermarkOpacityPercent => '不透明度 (%)';

  @override
  String get watermarkMarginPercent => '边距比例 (%)';

  @override
  String get watermarkBlindTitle => '盲水印';

  @override
  String get watermarkBlindSubtitle => '不可见数字水印，可在元数据弹窗中提取';

  @override
  String get watermarkBlindTextHint => '签名 / 版权信息文本';

  @override
  String get watermarkBlindStrength => '强度';

  @override
  String get watermarkLoadedImage => '已加载水印图片';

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
  String get promptsCorePromptHint =>
      '输入标签或自然语言描述，如：1girl, solo, silver hair, masterpiece...';

  @override
  String get promptsSwitchToTabbedMode => '切换为标签页模式';

  @override
  String get promptsCustomUndesiredHint =>
      '输入自定义负面提示词，如：bad hands, blurry, extra limbs...';

  @override
  String get promptsSwitchToStackedMode => '切换为上下排列模式';

  @override
  String get promptsTabbedPromptHint =>
      '输入标签或自然语言描述，如：1girl, solo, silver hair...';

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
  String get promptsTagBrowserTooltip => '打开 Danbooru 标签库';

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
  String get charPromptUnsupportedModel =>
      '当前模型不支持角色提示词 (仅 V4 及以上模型生效)，下方配置将保留但不会参与生成。';

  @override
  String get charPromptEmptyTitle => '暂无独立角色提示词';

  @override
  String get charPromptEmptyDescription => '点击右上角「添加角色」分别配置每个角色的提示词与位置';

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
  String get charPromptExpandTooltip => '展开角色';

  @override
  String get charPromptCollapseTooltip => '收起角色';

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
  String get affixResizePrefixTooltip => '拖动调整前置词高度 (双击重置)';

  @override
  String get affixResizeSuffixTooltip => '拖动调整后置词高度 (双击重置)';

  @override
  String get affixSaveStyleLabel => '存为画风';

  @override
  String get affixSaveStyleTooltip => '将当前前置词、后置词和负面提示词保存为画风预设';

  @override
  String get affixStylePresetsLabel => '画风库';

  @override
  String get affixStylePresetsTooltip => '从词库应用画风预设（前置词、后置词与负面提示词）';

  @override
  String get affixStylePresetsEmpty => '词库暂无风格条目，可先点击「存为画风」创建';

  @override
  String get affixSaveStyleEmptyNotice => '当前前置词、后置词和负面提示词均为空';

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
  String get annotHistoryEmpty => '无图片';

  @override
  String get annotHistoryImportTooltip => '导入本地图片为参考图';

  @override
  String get inpaintPageTitle => '修复设置';

  @override
  String get inpaintSectionMode => '修复模式';

  @override
  String get inpaintModeFocus => '焦点';

  @override
  String get inpaintModeStandard => '标准';

  @override
  String get inpaintModeAiEdit => 'AI 编辑';

  @override
  String get inpaintAiEditAspectRatio => '生图比例';

  @override
  String get inpaintAiEditFollowSource => '跟随原图';

  @override
  String get inpaintAiEditResolution => '生图分辨率';

  @override
  String get inpaintAiEditTask => '任务模式';

  @override
  String get inpaintAiEditTaskEdit => '图像编辑';

  @override
  String get inpaintAiEditTaskUpscale => '超分放大';

  @override
  String get inpaintAiEditTaskDecompose => '图层拆分';

  @override
  String get inpaintAiEditTaskSvgLayering => '分层 SVG';

  @override
  String get inpaintAiEditThinkingLevel => '思考强度';

  @override
  String get inpaintAiEditThinkingMinimal => '极低';

  @override
  String get inpaintAiEditThinkingMedium => '中';

  @override
  String get inpaintAiEditThinkingHigh => '高';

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
  String get inpaintContextPadding => '选区外扩 (px)';

  @override
  String get inpaintStrength => '重绘强度';

  @override
  String get inpaintNoise => '噪声';

  @override
  String get inpaintSectionInstruction => '修改指令';

  @override
  String get inpaintSectionPrompt => '提示词';

  @override
  String get inpaintReuseMainPromptAsInstruction => '复用工作台提示词作为指令';

  @override
  String get inpaintReuseMainPrompt => '复用工作台提示词';

  @override
  String get inpaintCustomInstruction => '自定义修改指令';

  @override
  String get inpaintCustomPrompt => '自定义提示词';

  @override
  String get inpaintInstructionHint => '输入自然语言修改指令，如: 把背景换成夕阳下的海滩...';

  @override
  String get inpaintPromptHint => '输入自定义正向提示词...';

  @override
  String get inpaintMainPrompt => '工作台提示词';

  @override
  String get inpaintMainNegativePrompt => '工作台负面提示词';

  @override
  String get inpaintReuseMainNegative => '复用工作台负面提示词';

  @override
  String get inpaintCustomNegative => '自定义负面提示词';

  @override
  String get inpaintNegativePromptHint => '输入自定义负面提示词...';

  @override
  String get inpaintConsumeQuota => '消耗图像模型额度';

  @override
  String get inpaintProvider => '供应商';

  @override
  String get inpaintLatentFocusGeometry => '焦点重绘区域';

  @override
  String get inpaintRequiresPoints => '需消耗点数';

  @override
  String get inpaintTargetSelection => '目标选区';

  @override
  String get inpaintContextCrop => '外扩裁剪区';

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
    return '外扩范围 +${padding}px';
  }

  @override
  String get inpaintOverlayInProgress => '局部修复中...';

  @override
  String get inpaintOverlayAiEditHint => 'AI 编辑 · 作用于整张图片，无需框选区域';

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
  String get inpaintEditMask => '编辑蒙版';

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
  String get paletteCustomColor => '自定义颜色';

  @override
  String get paletteAppliedAccent => '已设为主题强调色';

  @override
  String get paletteCopiedHex => '已复制色值';

  @override
  String get paletteM3PreviewTitle => 'MD3 取色方案预览';

  @override
  String get paletteM3TokenPrimary => '主色';

  @override
  String get paletteM3TokenLight => '浅色';

  @override
  String get paletteM3TokenDark => '深色';

  @override
  String get paletteM3TokenTint => '底色';

  @override
  String get canvasActionDeleteFromHistory => '从历史记录删除';

  @override
  String get canvasActionClearHistory => '清空历史记录';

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
  String get canvasEnterAnnotationTooltip => '进入批注模式（选区 / 图钉 / 整图）';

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
  String get metadataNegativePromptTitle => '负面提示词';

  @override
  String get metadataCopiedNegativePrompt => '已复制负面提示词';

  @override
  String metadataDimensions(String width, String height) {
    return '尺寸: $width x $height';
  }

  @override
  String metadataNegativePrefix(String negative) {
    return '负面：$negative';
  }

  @override
  String get metadataParametersTitle => '生成参数';

  @override
  String get metadataParamUnknown => '未知';

  @override
  String get metadataParamQualityPreset => '质量标签预设';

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
  String get metadataImportSelectAll => '全选';

  @override
  String get metadataImportSelectNone => '全不选';

  @override
  String get metadataImportQuality => '质量标签与预设';

  @override
  String dockAbortWithSteps(int current, int total) {
    return '终止生成 ($current/$total)';
  }

  @override
  String dockGenerateWithCost(int cost) {
    return '生成图片 ($cost Anlas)';
  }

  @override
  String get dockFree => 'Free';

  @override
  String dockAnlasAmount(int amount) {
    return '$amount Anlas';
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
  String get dockRefreshAllAccountsTooltip => '刷新全部账号点数与体力';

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
  String get boardPastedImage => '已粘贴图片至批注画板';

  @override
  String boardImportedReferenceNamed(String name) {
    return '已导入参考图: $name';
  }

  @override
  String get boardAddedHistoryImage => '已将历史图片添加为参考图';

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
  String get boardToolRect => '选区';

  @override
  String get boardToolPoint => '图钉';

  @override
  String get boardToolAddNote => '+ 便签';

  @override
  String get boardToolAddImage => '+ 参考图';

  @override
  String boardToolPasteImage(String shortcut) {
    return '粘贴图片 ($shortcut)';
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
  String get boardAnnotationDeleteRect => '删除选区';

  @override
  String get boardAnnotationDeletePoint => '删除图钉';

  @override
  String get boardAnnotationResizeRect => '拖拽调节选区大小';

  @override
  String get boardAnnotationSelectTooltip => '点击选中该批注';

  @override
  String get boardWireDragSourceTooltip => '按住拖出连线到选区/图钉';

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
  String get libraryExportCopied =>
      '已复制词库 JSON 到剪贴板（不含本机预览图与参考图路径，完整图片备份请使用云同步）';

  @override
  String libraryExportFailed(String error) {
    return '导出失败: $error';
  }

  @override
  String get libraryImportDialogTitle => '导入词库 JSON';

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
  String libraryDeletedCombo(String title) {
    return '已删除词组合: $title';
  }

  @override
  String get libraryEmptyTitle => '词库暂无条目';

  @override
  String get libraryNoMatchingTitle => '没有匹配的词组合';

  @override
  String get libraryEmptyDescription => '点击右上角「新建词组合」创建词库条目';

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
  String get libraryMenuApplyStyleReplace => '应用画风（覆盖词缀与负面提示词）';

  @override
  String get libraryMenuApplyStyleAppend => '追加到词缀与负面提示词';

  @override
  String get libraryMenuEdit => '编辑';

  @override
  String get libraryCardApply => '应用到工作台';

  @override
  String get libraryCardApplyStyle => '应用画风';

  @override
  String get libraryCardAddAsCharacterTooltip => '添加为工作台多角色卡片';

  @override
  String get libraryCardAddCharacter => '+ 角色';

  @override
  String get libraryEditCustomCategoryOption => '自定义...';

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
  String get libraryEditFieldPrefix => '前置词';

  @override
  String get libraryEditFieldPrefixHint =>
      '放置于主提示词最前的画风/画师前缀 (如: artist:..., watercolor style...)';

  @override
  String get libraryEditFieldSuffix => '后置词';

  @override
  String get libraryEditFieldSuffixHint =>
      '放置于主提示词最后的画风后缀 (如: very aesthetic, soft lighting...)';

  @override
  String get libraryEditFillAllStyleFromWorkbench => '从工作台填入画风';

  @override
  String get libraryEditStyleContentEmpty => '请至少填写前置词、后置词、负面提示词或模型参数与预设中的一项';

  @override
  String get libraryEditCharacterOnlyBadge => '角色 / 风格可用';

  @override
  String get libraryEditFillFromNegative => '填入工作台负面提示词';

  @override
  String get libraryEditFieldNegativeHint =>
      '角色/画风专有负面词 (如: worst quality, bad hands, mutated...)';

  @override
  String get libraryEditFieldTags => '检索标签';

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
  String get tagBrowserTitle => 'Danbooru 标签库';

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
  String get chatModelNoVisionNotice => '当前模型不支持图片输入，请先切换到多模态模型';

  @override
  String chatMaxAttachmentsNotice(int count) {
    return '一次最多附带 $count 张图片';
  }

  @override
  String get chatImageParseFailedNotice => '图片解析失败，请换一张图片重试';

  @override
  String chatMaxFileAttachmentsNotice(int count) {
    return '一次最多附带 $count 个文件';
  }

  @override
  String get chatAttachmentParseFailedNotice => '附件解析失败，请换一个文件重试';

  @override
  String get chatAttachmentUnsupportedNotice => '暂不支持该文件格式或文件超过 2 MB 上限';

  @override
  String get chatModelNoVisionBeforeSendNotice => '当前模型不支持图片输入，发送前请切换到多模态模型';

  @override
  String get chatInputHint => '输入消息...';

  @override
  String get chatSendTooltip => '发送（Enter）';

  @override
  String get chatSendingTooltip => '正在回复';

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
  String get chatConceiving => '处理中...';

  @override
  String get chatRemoveAttachmentTooltip => '移除附件';

  @override
  String get chatAddAttachmentTooltip => '添加附件';

  @override
  String get rewindBackTooltip => '返回对话 (ESC)';

  @override
  String get rewindTitle => '回溯对话';

  @override
  String get rewindEmptyTitle => '当前会话暂无历史对话轮次可回溯';

  @override
  String get rewindBackAction => '返回对话';

  @override
  String get rewindCurrentBadge => '当前';

  @override
  String get rewindContinueHereAction => '从此继续';

  @override
  String get rewindSwitchHereAction => '切到此处';

  @override
  String get rewindEditPromptAction => '改写提问';

  @override
  String get rewindReplyBranchLabel => '回复分支';

  @override
  String get rewindSelectNodeHint => '选择节点切换或改写';

  @override
  String rewindRestoreParamsHint(String time) {
    return '同步恢复 $time 参数';
  }

  @override
  String rewindImageAttachments(int count) {
    return '$count 张图片';
  }

  @override
  String get sessionRenameTitle => '重命名会话';

  @override
  String get sessionRenameHint => '请输入会话新名称...';

  @override
  String get sessionDeleteTitle => '删除会话';

  @override
  String sessionDateFormat(int month, int day, String time) {
    return '$month月$day日 $time';
  }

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
  String get sessionFilterTooltip => '筛选';

  @override
  String get sessionGroupYesterday => '昨天';

  @override
  String get sessionGroupEarlier => '更早';

  @override
  String get sessionFilterEmpty => '空会话';

  @override
  String get sessionInvertSelection => '反选';

  @override
  String get askCardDefaultHeader => '向用户提问';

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
  String get llmProtocolOpenAiResponses => 'OpenAI Responses (/responses)';

  @override
  String get llmProtocolAnthropicMessages => 'Anthropic Messages (/messages)';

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
  String get vmChatSlashNoImage => '当前指令不支持附带附件，请直接发送对话消息或使用 /skill 等带消息指令';

  @override
  String get vmChatSlashBusy => '回复生成中暂不支持执行此指令';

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
  String vmChatRetryUnlimitedNotice(int attempt, String reason, String retry) {
    return '持续重试中 (第 $attempt 次): $reason · $retry';
  }

  @override
  String get chatRetryNowButton => '立即重试';

  @override
  String vmChatCompacted(int before, int after) {
    return '上下文已自动压缩 ($before → $after tokens)，更早消息已摘要替换';
  }

  @override
  String vmChatError(String error) {
    return '对话异常: $error';
  }

  @override
  String get vmChatProviderNotConfigured => '未配置 LLM 供应商，请在设置中添加供应商和 API Key。';

  @override
  String get vmChatApiKeyMissing => '当前 LLM 供应商未填写 API Key，请在设置中添加。';

  @override
  String get vmChatContextWindowInsufficient =>
      '压缩后上下文仍超过模型的安全窗口。请释放旧回复、手动压缩，或切换到更大上下文窗口的模型。';

  @override
  String get vmChatModelRequestFailed => '模型请求失败。请检查供应商和模型设置后重试。';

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
  String get vmAiEditNoModel => '未配置 AI 编辑模型，请在设置 → 模型页选择供应商与图像模型。';

  @override
  String vmAiEditNoKey(String provider) {
    return '图像模型供应商「$provider」未配置 API Key，请先在设置中填写。';
  }

  @override
  String get vmAiEditEmptyPrompt => '请先输入 AI 编辑的修改指令（在修复页关闭「复用工作台提示词作为指令」后填写）。';

  @override
  String get vmAiEditRunning => '正在执行 AI 编辑...';

  @override
  String get vmAiEditDone => 'AI 编辑完成';

  @override
  String vmAiEditDoneLayers(int count) {
    return 'AI 编辑完成，已生成 $count 个图层';
  }

  @override
  String vmAiEditDoneSvg(int count) {
    return 'AI 编辑完成，已导出 $count 个 SVG 文件';
  }

  @override
  String vmAiEditDoneLayersAndSvg(int layers, int svgs) {
    return 'AI 编辑完成，已生成 $layers 个图层并导出 $svgs 个 SVG 文件';
  }

  @override
  String vmAiEditFailed(String error) {
    return 'AI 编辑失败: $error';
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
  String get vmRewindChatAndParams => '已回到该轮对话，原后续记录已保留为分支，参数已回退';

  @override
  String get vmRewindChatOnly => '已回到该轮对话，原后续记录已保留为分支';

  @override
  String get vmRewindToInput => '消息已放回输入框，不会自动发送。原后续记录已保留为分支';

  @override
  String get vmRewindToInputWithParams => '消息已放回输入框，不会自动发送。原后续记录已保留为分支，参数已回退';

  @override
  String get vmRewindUndone => '已撤回回溯，恢复原对话';

  @override
  String get vmHistoryDeleted => '已从历史记录删除图片';

  @override
  String get vmHistoryCleared => '已清空历史记录';

  @override
  String get vmMetadataApplied => '已应用图片元数据至工作台';

  @override
  String get vmNewCharacterName => '新角色';

  @override
  String get slashHelpHeader => '快捷指令参考：';

  @override
  String get slashCatAgent => '智能体';

  @override
  String get slashCatSession => '对话';

  @override
  String get slashCatStudio => '绘图';

  @override
  String get slashDescHelp => '指令帮助';

  @override
  String get slashDescParams => '当前参数';

  @override
  String get slashDescPreset => '切换预设';

  @override
  String get slashDescSkill => '加载技能';

  @override
  String get slashDescModel => '切换模型';

  @override
  String get slashDescThink => '思考强度';

  @override
  String get slashDescSys => '系统指令';

  @override
  String get slashDescNote => '会话笔记';

  @override
  String get slashDescNai => '快速生图';

  @override
  String get slashDescSize => '画布尺寸';

  @override
  String get slashDescUpscale => '超分放大';

  @override
  String get slashDescAccount => '账号额度';

  @override
  String get slashDescCompact => '压缩上下文';

  @override
  String get slashDescNew => '新建会话';

  @override
  String get slashDescUndo => '撤回上一条';

  @override
  String get slashDescRetry => '重试上一轮';

  @override
  String get slashDescRewind => '历史回溯';

  @override
  String get slashDescRename => '重命名';

  @override
  String get slashDescSession => '引用会话';

  @override
  String get slashDescSessions => '会话列表';

  @override
  String get slashDescExport => '导出记录';

  @override
  String get slashArgsSkill => '<技能>';

  @override
  String get slashArgsModel => '<模型>';

  @override
  String get slashArgsThink => '<档位>';

  @override
  String get slashArgsPreset => '<预设>';

  @override
  String get slashArgsSession => '<会话>';

  @override
  String get slashArgsPrompt => '[提示词]';

  @override
  String get slashArgsTitle => '[标题]';

  @override
  String get slashArgsNewTitle => '<标题>';

  @override
  String get slashArgsInstruction => '<指令>';

  @override
  String get slashArgsNote => '[内容]';

  @override
  String get slashArgsSize => '<尺寸>';

  @override
  String get slashArgsUpscale => '[nai|rtx]';

  @override
  String get slashSysUsage => '用法: /sys <系统指令>（下一轮生效，不影响已有提示词缓存）';

  @override
  String get slashSysActiveIntro => '当前生效的系统指令：';

  @override
  String get chatSystemInstructionLabel => '系统指令';

  @override
  String get slashPresetListIntro => '可用预设列表：';

  @override
  String get slashPresetUsage => '用法: /preset <预设名称或ID> [消息]';

  @override
  String slashPresetSwitched(String name) {
    return '已切换预设：$name';
  }

  @override
  String slashPresetNotFound(String query) {
    return '未找到预设 \"$query\"，输入 /preset 查看可用预设。';
  }

  @override
  String get slashModelListIntro => '可用模型列表：';

  @override
  String get slashModelUsage => '用法: /model <模型名称或ID> [消息]';

  @override
  String slashModelSwitched(String name) {
    return '已切换模型：$name';
  }

  @override
  String slashModelNotFound(String query) {
    return '未找到模型 \"$query\"，输入 /model 查看可用模型。';
  }

  @override
  String get slashThinkUnsupported => '当前模型不支持调整思考强度。';

  @override
  String slashThinkListIntro(String levels, String current) {
    return '当前模型支持思考强度：$levels（当前：$current）';
  }

  @override
  String slashThinkSwitched(String level) {
    return '思考强度已设为：$level';
  }

  @override
  String slashThinkInvalid(String query, String levels) {
    return '无效思考档位 \"$query\"，支持：$levels';
  }

  @override
  String get slashSkillListIntro => '可用技能列表：';

  @override
  String get slashSkillUsage => '用法: /skill <技能名称或ID> [消息]';

  @override
  String slashSkillApplied(String name) {
    return '已载入技能：$name';
  }

  @override
  String get slashSkillMountedChipLabel => '技能';

  @override
  String get slashSkillChipRemoveTooltip => '移除技能';

  @override
  String slashSkillSendDefaultPrompt(String names) {
    return '请应用技能「$names」处理当前任务。';
  }

  @override
  String slashSkillNotFound(String query) {
    return '未找到技能 \"$query\"，输入 /skill 查看可用技能。';
  }

  @override
  String get slashNoteEmpty => '当前会话暂无笔记。输入 /note <内容> 添加，压缩后仍会保留。';

  @override
  String slashNoteListIntro(int count) {
    return '当前会话笔记（共 $count 条）：';
  }

  @override
  String get slashNoteUsage => '用法: /note <内容> | /note del <编号> | /note clear';

  @override
  String slashNoteAdded(int id) {
    return '已添加会话笔记 #$id';
  }

  @override
  String slashNoteDeleted(int id) {
    return '已删除会话笔记 #$id';
  }

  @override
  String slashNoteNotFound(int id) {
    return '未找到编号为 #$id 的笔记。';
  }

  @override
  String get slashNoteCleared => '已清空全部会话笔记。';

  @override
  String get slashRetryNothing => '当前没有可重试的未完成请求。';

  @override
  String get slashCompactNoProvider => '未配置 LLM 供应商，无法压缩上下文。';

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
  String get slashNewNoTitle => '已创建新会话。';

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
  String get slashSessionListIntro => '可引用的历史会话：';

  @override
  String get slashSessionUsage => '用法: /session <会话标题或ID> [消息]';

  @override
  String get slashSessionEmpty => '暂无其他历史会话可引用。';

  @override
  String slashSessionNotFound(String query) {
    return '未找到历史会话 \"$query\"。';
  }

  @override
  String slashSessionAttached(String title) {
    return '已授权访问会话：$title';
  }

  @override
  String get slashSessionChipLabel => '会话';

  @override
  String get slashSessionChipRemoveTooltip => '取消引用会话';

  @override
  String slashSessionSendDefaultPrompt(String titles) {
    return '请查阅我引用的历史会话「$titles」并总结关键信息。';
  }

  @override
  String slashSessionMsgCount(int count) {
    return '$count 条';
  }

  @override
  String slashSizeSwitched(int width, int height) {
    return '画布尺寸已设为 $width×$height';
  }

  @override
  String slashSizeInvalid(String query) {
    return '无效尺寸 \"$query\"，支持 portrait/landscape/square/wallpaper 或 宽x高（如 832x1216）。';
  }

  @override
  String get slashSizePortrait => '竖图';

  @override
  String get slashSizeLandscape => '横图';

  @override
  String get slashSizeSquare => '方图';

  @override
  String get slashSizeLargePortrait => '大竖图';

  @override
  String get slashSizeLargeLandscape => '大横图';

  @override
  String get slashSizeWallpaper => '壁纸';

  @override
  String get slashSizeFreeBadge => 'Opus 免费';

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
  String get slashAccountQuotaExhausted => '• V5 体力已用完，生图将按标准价消耗 Anlas';

  @override
  String get slashAccountFailed => '查询账号信息失败，请检查 API Key 设置。';

  @override
  String get slashUpscaleDone => '超分放大完成';

  @override
  String get slashUpscaleNaiLabel => '官方超分';

  @override
  String get slashUpscaleRtxLabel => 'RTX 本地放大';

  @override
  String get slashUpscaleRtxUnavailable => '当前设备不可用本地 RTX 放大。';

  @override
  String get slashUpscaleNoImage => '当前未选中图片，无法超分放大。';

  @override
  String get slashNaiUsage => '用法: /nai [方向参数] <提示词>（工作台已有提示词时可直接输入 /nai）';

  @override
  String slashNaiDone(String path, int width, int height, int seed) {
    return '图片已生成: $path\n尺寸: ${width}x$height, 种子: $seed';
  }

  @override
  String get slashNaiDoneFallback => '完成';

  @override
  String get slashPanelEmpty => '无匹配指令';

  @override
  String get vmSlashParamsTitle => '工作台当前生图参数：';

  @override
  String get promptTokenEstimated => '约';

  @override
  String get promptTokenEstimatedTooltip => 'V3 按近似规则估算，仅供参考';

  @override
  String get promptTokenBreakdownPrompt => '提示词';

  @override
  String get promptTokenBreakdownFixedAffixes => '固定词缀';

  @override
  String get promptTokenBreakdownCharacters => '角色';

  @override
  String get promptTokenBreakdownNegativePrompt => '负面提示词';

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
  String get comfySchedulerLabel => '调度器';

  @override
  String get comfyFollowWorkflow => '跟随工作流';

  @override
  String get comfyOptionsPendingHint => '连接 ComfyUI 后自动获取可用采样器与调度器';

  @override
  String get settingsComfyEnabledTitle => '启用 ComfyUI 模式';

  @override
  String get settingsComfyBaseUrlTitle => '服务地址';

  @override
  String get settingsComfyBaseUrlHint => 'http://192.168.1.20:8188';

  @override
  String get settingsComfyNodeIdsTitle => '目标节点 ID (可选)';

  @override
  String get settingsComfyPromptNodeHint => 'Prompt Panel 节点 ID';

  @override
  String get settingsComfyResolutionNodeHint => 'Resolution Master 节点 ID';

  @override
  String get settingsComfyParamsNodeHint => 'Params Panel 节点 ID';

  @override
  String get settingsCacheModeAuto => '自动';

  @override
  String get settingsCacheModeOff => '不发送缓存标记';

  @override
  String get settingsCacheAffinity => '会话亲和请求头';

  @override
  String get settingsCachePolicy => '提示词缓存';

  @override
  String get settingsCacheTierStandard => '标准（默认）';

  @override
  String get settingsCacheTierLong => '长效（1h / 24h）';

  @override
  String get settingsCacheAdvanced => '高级缓存兼容';

  @override
  String get settingsCacheFormatOverride => '指定缓存格式';

  @override
  String get chatQueueFollowUpTooltip => '当前回复完成后发送 (Enter)';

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
  String chatQueueFileSummary(int count) {
    return '文件 ×$count';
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
  String get settingsTabModels => '模型';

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
  String get settingsAutoCompaction => '自动压缩';

  @override
  String get settingsBackgroundCompaction => '后台异步压缩';

  @override
  String get settingsCompactionProvider => '压缩供应商';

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
  String get commonAll => '全部';

  @override
  String get commonDefault => '默认';

  @override
  String get commonCustom => '自定义';

  @override
  String get commonAuto => '自动';

  @override
  String get commonOff => '关闭';

  @override
  String get commonReset => '恢复默认';

  @override
  String get commonNew => '新建';

  @override
  String get commonBack => '返回';

  @override
  String get commonDownload => '下载';

  @override
  String get commonConnected => '已连接';

  @override
  String get commonNotConfigured => '未配置';

  @override
  String get promptsTransparentBackground => '透明背景';

  @override
  String get promptsQualityTags => '质量标签';

  @override
  String get skillFileUnreadable => '无法读取所选文件。';

  @override
  String get promptsPositiveTitle => '正向提示词';

  @override
  String get promptsNegativeTitle => '负面提示词';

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
  String get skillErrorYamlMapping => 'SKILL.md 头部 YAML 必须是键值对格式。';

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
  String get chatCopyMessageTooltip => '复制内容';

  @override
  String get chatEditAndRewindTooltip => '编辑并撤回后续对话';

  @override
  String get chatRewindToHereTooltip => '回退到此回复';

  @override
  String get vmBranchSwitched => '已切换到该版本';

  @override
  String get vmSessionForked => '已分叉为新会话';

  @override
  String chatBranchVersionLabel(int index, int count) {
    return '$index/$count';
  }

  @override
  String get chatBranchVersionsTooltip => '其他版本';

  @override
  String get chatBranchPrevTooltip => '上一个版本';

  @override
  String get chatBranchNextTooltip => '下一个版本';

  @override
  String get chatForkSessionTooltip => '从此分叉为新会话';

  @override
  String chatRewindUndoToastTurns(int count) {
    return '已回溯，原后续 $count 轮已保留为分支';
  }

  @override
  String get chatRewindUndoToastInput => '已放回输入框，原记录已保留为分支';

  @override
  String get chatRewindUndoToastGeneric => '已回溯，原记录已保留为分支';

  @override
  String chatContinuationBranchTitle(int count) {
    return '$count 条后续分支';
  }

  @override
  String get chatContinuationBranchRestore => '恢复';

  @override
  String chatContinuationTurnsCount(int count) {
    return '$count 轮';
  }

  @override
  String chatContinuationMessagesCount(int count) {
    return '$count 条';
  }

  @override
  String get chatScrollToBottomTooltip => '回到底部';

  @override
  String get settingsFrameRateLimit => '帧率上限';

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
  String get settingsLibrarySyncEndpointTitle => '同步服务地址';

  @override
  String get settingsLibrarySyncEndpointHint =>
      'https://your-worker.workers.dev';

  @override
  String get settingsLibrarySyncTokenTitle => '访问令牌';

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
  String get librarySyncStatusConfigured => '已配置';

  @override
  String get librarySyncStatusError => '连接异常';

  @override
  String get librarySyncConfigSection => '连接配置';

  @override
  String get librarySyncConfigCollapsedHint => '展开可修改 Worker 地址、密钥或命名空间';

  @override
  String get librarySyncOverwriteSection => '强制覆盖与恢复';

  @override
  String get librarySyncForcePushHint => '以本地为准覆盖云端（云端多余条目将标记为已删除）';

  @override
  String get librarySyncForcePullHint => '以云端为准替换本地（本地未同步的修改会丢失）';

  @override
  String get librarySyncOverwriteConfirmButton => '确认覆盖';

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
  String get notificationSourceAgent => '助手';

  @override
  String get notificationSourceAccount => '账号';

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
  String get extensionsSegmentSkills => '技能库';

  @override
  String get extensionsSegmentMcp => 'MCP 服务';

  @override
  String get extensionsSegmentLocalMcp => '本机 MCP';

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
  String get skillDropHintTitle => '拖拽 .zip / .skill / .md 或技能文件夹到此处导入';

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
  String get skillFieldCategory => '分类';

  @override
  String get skillFieldCategoryHint => '输入或选择分类（选填）';

  @override
  String get skillCategoryUncategorized => '未分类';

  @override
  String get skillBatchManage => '多选';

  @override
  String skillBatchSelectedCount(int count) {
    return '已选 $count 项';
  }

  @override
  String get skillBatchSelectAll => '全选';

  @override
  String get skillBatchDeselectAll => '取消全选';

  @override
  String get skillBatchSetCategory => '设置分类';

  @override
  String get skillBatchSetCategoryTitle => '批量设置分类';

  @override
  String skillBatchSetCategorySuccess(int count) {
    return '已更新 $count 个技能的分类';
  }

  @override
  String get skillBatchDeleteConfirmTitle => '批量删除技能';

  @override
  String skillBatchDeleteConfirmMessage(int count) {
    return '确定删除已选中的 $count 个自定义技能？此操作会立即生效。';
  }

  @override
  String skillBatchDeleteSuccess(int count) {
    return '已删除 $count 个技能';
  }

  @override
  String get skillBatchDeleteNoDeletable => '所选技能均为内置技能，无法删除';

  @override
  String skillResourceBinaryHint(int bytes) {
    return '该资源为二进制文件（$bytes 字节），已随技能包保存。';
  }

  @override
  String get skillManageLibraryButton => '管理技能库';

  @override
  String get skillDuplicateAndEnable => '复制预设并启用';

  @override
  String get presetAllowMcpTools => '允许 MCP 工具（CodeMode）';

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
  String mcpDialogEditTitle(String name) {
    return '编辑 MCP 服务 · $name';
  }

  @override
  String get mcpFieldName => '服务名称';

  @override
  String get mcpFieldNameHint => '例如：Filesystem / Context7 / 本地工具';

  @override
  String get mcpFieldId => '服务标识';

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
  String get mcpFieldCommand => '启动命令';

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
  String get localMcpEnableTitle => '本机 MCP 服务';

  @override
  String get localMcpStatusRunning => '运行中';

  @override
  String get localMcpStatusStarting => '启动中';

  @override
  String get localMcpStatusStopped => '已停止';

  @override
  String get localMcpStatusError => '启动失败';

  @override
  String get localMcpPortLabel => '监听端口';

  @override
  String get localMcpPortInvalid => '端口需在 1024–65535 之间';

  @override
  String get localMcpApplyPort => '应用端口';

  @override
  String get localMcpRestart => '重启服务';

  @override
  String get localMcpEndpointLabel => '服务端点';

  @override
  String get localMcpCopyEndpoint => '复制端点地址';

  @override
  String get localMcpEndpointCopied => '已复制端点地址';

  @override
  String get localMcpTokenLabel => 'Bearer Token';

  @override
  String get localMcpTokenShow => '显示 Token';

  @override
  String get localMcpTokenHide => '隐藏 Token';

  @override
  String get localMcpTokenCopy => '复制 Token';

  @override
  String get localMcpTokenCopied => '已复制 Bearer Token';

  @override
  String get localMcpTokenRegenerate => '重新生成';

  @override
  String get localMcpTokenRegenerateTitle => '重新生成 Bearer Token';

  @override
  String get localMcpTokenRegenerateConfirm =>
      '重新生成后旧 Token 会立即失效，已连接的外部 Agent 需要更新配置。';

  @override
  String get localMcpTokenRegenerated => '已生成新的 Bearer Token';

  @override
  String get localMcpCopyClientJson => '复制客户端 JSON';

  @override
  String get localMcpClientJsonCopied => '已复制外部 Agent MCP 配置 JSON';

  @override
  String get localMcpPaidPolicyLabel => '需点数操作策略';

  @override
  String get localMcpPaidPolicyAsk => '弹窗确认';

  @override
  String get localMcpPaidPolicyFreeOnly => '仅限免费';

  @override
  String get localMcpPaidPolicyAllowPaid => '自动放行';

  @override
  String get localMcpExposedToolsTitle => '对外开放工具';

  @override
  String localMcpRuntimeStats(int requests) {
    return '已处理 $requests 次请求';
  }

  @override
  String localMcpLastToolCall(String name) {
    return '最近调用：$name';
  }

  @override
  String get inpaintToolPan => '抓手漫游 (H / 按住空格 / 中键或右键拖拽)';

  @override
  String get inpaintToolPanLabel => '抓手漫游';

  @override
  String get inpaintToolRectTooltip => '框选 (R)';

  @override
  String get inpaintToolBrushTooltip => '画笔 (B)';

  @override
  String get inpaintToolEraserTooltip => '橡皮 (E)';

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
  String settingsUiZoomShortcutTooltip(
    String zoomIn,
    String zoomOut,
    String reset,
  ) {
    return '界面缩放 ($zoomIn / $zoomOut / $reset)';
  }

  @override
  String get rewindTitleWithShortcut => '回溯对话 (Esc ×2)';

  @override
  String chatThinkingToggleTooltip(String shortcut) {
    return '展开/折叠思考过程 ($shortcut)';
  }

  @override
  String get sidebarTabReference => '参考';

  @override
  String get tabReference => '精准参考';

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
  String get referenceTypeCharacter => '角色';

  @override
  String get referenceTypeCharacterAndStyle => '角色与风格';

  @override
  String get referenceTypeStyle => '风格';

  @override
  String get referenceTypeOutfit => '服装';

  @override
  String get referencePreferSameOutfit => '保持相同服装';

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
  String get referenceOutfitUnsupportedBadge => '当前模型不支持服装参考，发送时将忽略';

  @override
  String get referenceClipboardEmpty => '剪贴板中没有可用图片';

  @override
  String referenceImageItemTitle(int index) {
    return '参考图 #$index';
  }

  @override
  String get paramsEffortForcedByReferenceHint =>
      '精准参考仅支持高算力档，移除或停用全部精准参考图后可切回中算力档。';

  @override
  String get canvasActionSendToReference => '设为精准参考';

  @override
  String get canvasAddedToReference => '已添加到精准参考';

  @override
  String get vibeTabTitle => 'Vibe Transfer';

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
  String get vibeStatusRawV3 => 'V3 原图';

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
  String get pasteMetadataDetected => '检测到生成元数据';

  @override
  String get pasteMetadataNone => '普通图片';

  @override
  String get pasteActionReadMetadata => '读取图片元数据';

  @override
  String get pasteActionPreciseUnsupportedSubtitle =>
      '当前模型不支持，切换至 V5 / V4.5 后生效';

  @override
  String get pasteActionVibeUnsupportedSubtitle =>
      'V5 暂不支持，切换至 V4.5 / V4 / V3 后生效';

  @override
  String get pasteActionBoard => '导入批注画板参考图';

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
  String get libraryInboxAskAgentAll => '整理全部';

  @override
  String get libraryInboxAskAgentOne => '后台整理';

  @override
  String get libraryInboxManualConvert => '转为词条';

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
  String get libraryInboxOrganizerAutoRerunTitle => '拆分后自动重新生成预览图';

  @override
  String get libraryInboxOrganizerAutoRerunSubtitle =>
      '拆出角色、服装、构图等条目后，后台分别生成预览图（遵循免点保护，不影响工作台）';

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
  String get libraryInboxCharacterNameHint => '角色名称（可选）';

  @override
  String get libraryInboxCharacterPromptHint => '角色正向提示词';

  @override
  String get libraryInboxCharacterNegativeHint => '角色负面提示词（可选）';

  @override
  String get libraryInboxSavedChanges => '已保存待整理项修改';

  @override
  String get libraryEditImportWorkspaceChars => '导入当前工作台角色';

  @override
  String get libraryEditWorkspaceCharsEmpty => '当前工作台没有启用的角色提示词';

  @override
  String get libraryEditAddLinkedEntry => '关联词条';

  @override
  String get libraryEditLinkedEntryEmpty => '暂无其他可关联的词库条目';

  @override
  String libraryCardCharacterPromptBadge(int count) {
    return '角色词 ×$count';
  }

  @override
  String librarySentComboToAgent(String title) {
    return '已将「$title」发送到助手输入框';
  }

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
  String settingsProviderApplyCacheDone(int count) {
    return '已将缓存策略应用到 $count 个模型';
  }

  @override
  String get settingsAgentImageRetentionTitle => '历史图片发送策略';

  @override
  String get settingsAgentImageRetentionPerTurn => '仅当前轮';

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
  String chatSessionCacheActiveHitRate(String rate) {
    return '连续命中 $rate%';
  }

  @override
  String chatSessionCacheDriftCount(int count) {
    return '缓存中断 $count 次';
  }

  @override
  String get chatSessionCacheAffinityHint => '检测到缓存频繁失效，建议为当前模型或供应商开启会话亲和请求头';

  @override
  String get settingsDiscardChanges => '放弃更改';

  @override
  String get settingsUnsavedChangesTitle => '未保存的更改';

  @override
  String get settingsUnsavedChangesMessage => '当前有未保存的设置更改，确定放弃并关闭吗？';

  @override
  String get settingsKeepEditing => '继续编辑';

  @override
  String get libraryInboxOrganizerThinkingEffortTitle => '思考强度';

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
  String librarySeriesDissolveConfirmMessage(String name) {
    return '确定解散系列「$name」？词条本身不会被删除。';
  }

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
  String get chatLibraryPickerEmpty => '暂无词库条目';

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
  String get pasteActionInpaint => '用于局部修复';

  @override
  String get pasteActionImportToCanvas => '放入画板';

  @override
  String get canvasImportedToCanvas => '已放入画板';

  @override
  String get settingsSectionSemanticSearch => '语义检索与重排';

  @override
  String get settingsSemanticPresetTitle => '快捷预设';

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
      '当前优先使用本地向量包 (Embedding)';

  @override
  String get settingsTagAutocompleteSemanticRouteRemote => '当前使用远程 Danbooru 搜索';

  @override
  String get settingsDanbooruRemoteUrlSubtitleLocalFirst =>
      '标签搜索优先使用本地向量包；此地址用于关联标签与画师推荐';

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
  String get settingsDanbooruVectorIndexImport => '导入文件';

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
  String get settingsDanbooruVectorPackTier80k => '标准 80k';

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
  String get cloudSyncSidebarLabel => '云同步';

  @override
  String get cloudSyncSidebarTooltip => '全域云同步';

  @override
  String get cloudSyncQuickSyncNow => '立即同步';

  @override
  String get cloudSyncOpenSettings => '云同步设置';

  @override
  String get cloudSyncConnectionSection => 'Cloudflare Worker 连接';

  @override
  String get cloudSyncScopesSection => '同步内容';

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
  String get cloudSyncScopeUsageLedger => '用量账单';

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
  String get cloudSyncRunGc => '清理未引用文件';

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
  String get cloudSyncDiffBulkKeepLocal => '冲突全部保留本地';

  @override
  String get cloudSyncDiffBulkKeepRemote => '冲突全部保留云端';

  @override
  String get cloudSyncDiffLocalSide => '本地';

  @override
  String get cloudSyncDiffRemoteSide => '云端';

  @override
  String get cloudSyncDiffNoMatchingItems => '当前筛选下无变更项';

  @override
  String get cloudSyncHistoryButton => '同步记录';

  @override
  String get cloudSyncHistoryEmpty => '暂无同步记录';

  @override
  String get cloudSyncHistoryModeManual => '手动';

  @override
  String get cloudSyncHistoryModeForcePush => '覆盖云端';

  @override
  String get cloudSyncHistoryModeForcePull => '覆盖本地';

  @override
  String cloudSyncPendingConflictsBanner(int count) {
    return '自动同步检测到 $count 处冲突，已暂停覆盖，请点击核对并选择保留版本';
  }

  @override
  String get cloudSyncResolveConflictsButton => '处理冲突';

  @override
  String get cloudSyncQuickConfigureNow => '前往配置';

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
  String get chatModelErrorQuickRetry => '重试';

  @override
  String get chatModelErrorRetryUntilSuccess => '持续重试';

  @override
  String chatModelErrorRetryHistory(int count) {
    return '$count 次重试';
  }

  @override
  String get chatToolToggleJsonTooltip => '切换原始 JSON';

  @override
  String get settingsSectionMobileDock => '移动端底部栏';

  @override
  String get settingsMobileDockBehaviorTitle => '创作入口方式';

  @override
  String get settingsMobileDockModeMerged => '合并长按';

  @override
  String get settingsMobileDockModeExpanded => '平铺展开';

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
  String get chatTimelineFooterCompleted => '完成';

  @override
  String chatTimelineFooterErrors(int count) {
    return '$count 项异常';
  }

  @override
  String get chatToolBatchVarsLabel => '预设变量';

  @override
  String get chatToolBatchStepSkipped => '已跳过';

  @override
  String get chatToolBatchStepFailed => '失败';

  @override
  String get chatToolBatchStepDone => '完成';

  @override
  String chatToolBatchMoreCount(String preview, int count) {
    return '$preview 等 $count 项';
  }

  @override
  String chatToolBatchItemCount(int count) {
    return '共 $count 项';
  }

  @override
  String get chatToolExpandValue => '展开';

  @override
  String get chatToolCollapseValue => '收起';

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
  String get organizerPreviewNoApiKey => '未配置 NovelAI API Key，无法自动重新生成预览图。';

  @override
  String organizerPreviewOpusProtected(int cost) {
    return '当前账号无法免点生成该预览图（预计消耗 $cost Anlas，已开启免点保护），已跳过重新生成并保留原预览图。';
  }

  @override
  String get organizerPreviewWorkbenchClosed => '工作台已关闭，取消预览图保存。';

  @override
  String get organizerPreviewEmptyBytes => '预览图生成结果为空。';

  @override
  String get organizerPreviewSaveFailed => '预览图保存失败。';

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
    return '重新生成预览图失败：$error';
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
    return '自动重新生成预览图: $state';
  }

  @override
  String get organizerLogEnabled => '开启';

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

  @override
  String chatProviderUseLastModel(String model) {
    return '启用 · $model';
  }

  @override
  String get resolutionModePad => '手写板';

  @override
  String get resolutionModeRatioMp => '比例像素';

  @override
  String get resolutionFavoriteAddTooltip => '收藏当前分辨率';

  @override
  String get resolutionFavoriteRemoveTooltip => '取消收藏';

  @override
  String get resolutionCustomRatioHint => '比例';

  @override
  String get resolutionTotalPixelsLabel => '总像素';

  @override
  String get resolutionRenameLabel => '设置备注名';

  @override
  String get resolutionRenameHint => '如：手机壁纸、横版封面';

  @override
  String get resolutionRemoveRecent => '移除记录';

  @override
  String get resolutionFavoriteToggle => '收藏分辨率';

  @override
  String get resolutionFavoritesSection => '收藏';

  @override
  String get resolutionRecentsSection => '近期';

  @override
  String resolutionFavoritedToast(String size) {
    return '已收藏 $size';
  }

  @override
  String resolutionUnfavoritedToast(String size) {
    return '已取消收藏 $size';
  }

  @override
  String get resolutionSetLabelAction => '设备注';

  @override
  String get commonUndo => '撤回';

  @override
  String undoDeletedSession(String title) {
    return '已删除会话「$title」';
  }

  @override
  String get undoDeletedNote => '已删除便利贴';

  @override
  String get undoDeletedAnnotation => '已删除批注';

  @override
  String undoDeletedCharacter(String name) {
    return '已移除角色「$name」';
  }

  @override
  String get settingsModelsProviderSection => '供应商与模型库';

  @override
  String get settingsModelsProviderSettings => '供应商设置';

  @override
  String settingsModelsProviderCountSummary(int count, String active) {
    return '$count 个供应商 · $active';
  }

  @override
  String get settingsModelsDefaultSection => '默认模型';

  @override
  String get settingsDefaultChatModelTitle => '默认对话模型';

  @override
  String get settingsCompactionModelTitle => '上下文压缩模型';

  @override
  String get settingsInboxOrganizerModelTitle => '词库后台整理模型';

  @override
  String get settingsFollowActiveModel => '跟随当前对话模型';

  @override
  String get settingsSwitchProviderTitle => '切换供应商';

  @override
  String get settingsSearchProviderHint => '搜索供应商';

  @override
  String get settingsSwitchPresetTitle => '切换预设';

  @override
  String get settingsSearchPresetHint => '搜索预设';

  @override
  String settingsProviderModelCount(int count) {
    return '$count 个模型';
  }

  @override
  String get settingsProviderAdvancedOptions => '高级选项';

  @override
  String charPromptPositionedCount(int count) {
    return '已定位 $count 位角色';
  }

  @override
  String get resolutionFavoritedShort => '已收藏';

  @override
  String get resolutionFavoriteShort => '收藏';

  @override
  String get settingsSectionDisplay => '显示与语言';

  @override
  String get settingsSectionColorsAndBackground => '配色与背景';

  @override
  String get settingsSectionAppearanceOverview => '外观与显示';

  @override
  String get settingsSectionDockPreview => '行为与预览';

  @override
  String get settingsSectionDockItems => '图标排序';

  @override
  String get settingsSectionTagDictionary => '标签词库';

  @override
  String get settingsSectionLocalVectorIndex => '本地向量索引';

  @override
  String get settingsSectionSemanticRerank => '语义重排';

  @override
  String get settingsSectionRemoteTagSource => '远程标签源';

  @override
  String get settingsSectionInboxModel => '整理模型';

  @override
  String get settingsSectionInboxPresetAndTrigger => '预设与触发';

  @override
  String get settingsSectionInboxCategories => '启用分类';

  @override
  String get settingsSectionInboxInstructions => '自定义指令';

  @override
  String get settingsSectionContextCompaction => '上下文压缩';

  @override
  String get settingsSectionHistoryImages => '历史图片保留';

  @override
  String get cloudSyncScopeGroupContent => '创作与内容';

  @override
  String get cloudSyncScopeGroupConfig => '配置与账号';

  @override
  String get settingsSectionProviderBasic => '基本信息与认证';

  @override
  String get settingsSectionProviderEndpoint => '接口与协议';

  @override
  String get settingsTabAbout => '关于';

  @override
  String get aboutSectionAppInfo => '应用信息';

  @override
  String get aboutSectionEnvironment => '运行环境';

  @override
  String get aboutSectionLegal => '许可与诊断';

  @override
  String get aboutVersionLabel => '版本';

  @override
  String get aboutAuthorLabel => '作者';

  @override
  String get aboutCopyrightLabel => '版权';

  @override
  String get aboutPlatformLabel => '平台';

  @override
  String get aboutBuildModeLabel => '构建模式';

  @override
  String get aboutFrameworkLabel => '界面框架';

  @override
  String get aboutCopyDiagnostics => '复制诊断信息';

  @override
  String get aboutDiagnosticsCopied => '诊断信息已复制';

  @override
  String get aboutOpenLicenses => '开源许可';

  @override
  String aboutDeveloperTapRemaining(int count) {
    return '再点击 $count 次进入开发者画板';
  }

  @override
  String get aboutDeveloperUnlocked => '开发者画板已解锁';

  @override
  String get aboutDeveloperBoardTitle => '开发者画板';

  @override
  String get aboutDeveloperBoardOpen => '打开画板';

  @override
  String get aboutDesignTokenInspectorTitle => '设计令牌检查器';

  @override
  String get aboutDesignTokenInspectorOpen => '检查';

  @override
  String get aboutRuntimeDebugSectionTitle => '运行时调试';

  @override
  String get aboutRuntimePerfOverlay => '性能监控叠层';

  @override
  String get aboutRuntimeViewportHud => '视口与渲染 HUD';

  @override
  String get aboutRuntimeRepaintRainbow => '重绘彩虹 (Debug)';

  @override
  String get aboutRuntimePaintSize => '布局边界 (Debug)';

  @override
  String get aboutRuntimeReduceMotionOverride => '减弱动效临时覆盖';

  @override
  String get aboutRuntimeShadowScaleOverride => '阴影强度临时覆盖';

  @override
  String get aboutRuntimeSurfaceBordersOverride => '界面描边临时覆盖';

  @override
  String get aboutRuntimeGlassEffectOverride => '玻璃效果临时覆盖';

  @override
  String get aboutRuntimeUiZoomPresets => '界面缩放快捷档';

  @override
  String get aboutRuntimeResetAll => '重置全部调试覆盖';

  @override
  String get aboutDebugOn => '开启';

  @override
  String get hudNarrow => '窄屏';

  @override
  String get hudWide => '宽屏';

  @override
  String get hudAuto => '自动';

  @override
  String get hudTitle => '视口 HUD';

  @override
  String get hudLogical => '逻辑尺寸';

  @override
  String get hudPhysical => '物理尺寸';

  @override
  String get hudTier => '布局';

  @override
  String get hudFps => '帧率限制 / 屏幕';

  @override
  String get hudImages => '图片缓存';

  @override
  String get hudClearImages => '清空图片缓存';

  @override
  String get aboutRuntimeFollowApp => '跟随应用';

  @override
  String aboutTokenCopied(String value) {
    return '已复制 $value';
  }

  @override
  String get aboutOpenDiagnosticViewer => '诊断日志与存储目录';

  @override
  String get aboutDiagnosticsCopyFailed => '复制诊断信息失败';

  @override
  String get diagnosticsViewerTitle => '脱敏诊断日志与存储检查';

  @override
  String get diagnosticsFilterAll => '全部';

  @override
  String get diagnosticsFilterError => '错误';

  @override
  String get diagnosticsFilterInfo => '信息';

  @override
  String get diagnosticsSearchHint => '搜索模块或日志内容…';

  @override
  String get diagnosticsClearLogs => '清空日志';

  @override
  String get diagnosticsExportTxt => '导出 .txt';

  @override
  String get diagnosticsExportJson => '导出 .json';

  @override
  String get diagnosticsExported => '诊断文件已导出';

  @override
  String get diagnosticsExportFailed => '导出诊断文件失败';

  @override
  String get diagnosticsStorageSection => '存储目录与安全存储';

  @override
  String get diagnosticsSecretStoreHealth => '安全存储状态';

  @override
  String get diagnosticsSecretStoreHealthy => '正常';

  @override
  String get diagnosticsSecretStoreWarning => '告警';

  @override
  String get diagnosticsLogsEmpty => '暂无脱敏诊断日志';

  @override
  String get devBoardPointerTool => '交互';

  @override
  String get devBoardPanTool => '漫游';

  @override
  String get devBoardResetView => '居中视角';

  @override
  String get devBoardResetLayout => '重置布局';

  @override
  String get devBoardTriggerAll => '触发全部动画';

  @override
  String get devBoardExit => '退出画板';

  @override
  String get devBoardZoomOut => '缩小';

  @override
  String get devBoardZoomIn => '放大';

  @override
  String get devBoardReduceMotionPreview => '减弱动效';

  @override
  String get devBoardActionReplay => '重播';

  @override
  String get devBoardActionTrigger => '触发';

  @override
  String get devBoardActionToggle => '切换';

  @override
  String get devBoardActionPushBanner => '推入横幅';

  @override
  String get devBoardActionClearBanners => '清空';

  @override
  String get licensesSearchHint => '搜索依赖包…';

  @override
  String licensesPackageCount(int count) {
    return '$count 个依赖包';
  }

  @override
  String licensesEntryCount(int count) {
    return '$count 份许可';
  }

  @override
  String get licensesEmptySearch => '未找到匹配的依赖包';

  @override
  String get licensesEmptyList => '暂无开源许可记录';

  @override
  String get licensesLoadError => '加载开源许可失败';

  @override
  String get licensesRetry => '重试';

  @override
  String get licensesClearSearch => '清空搜索';

  @override
  String get licensesCopyAll => '复制许可';

  @override
  String get licensesCopied => '许可文本已复制';

  @override
  String get libraryEditStyleParamsTitle => '模型参数与预设';

  @override
  String get libraryEditFillStyleParamsFromWorkbench => '从工作台读取';

  @override
  String get libraryEditStyleParamsFollowWorkbench => '跟随工作台';

  @override
  String libraryCardStyleParamsBadge(int count) {
    return '参数 ×$count';
  }

  @override
  String get libraryMenuApplyStyleParamsOnly => '仅应用模型参数与预设';

  @override
  String get librarySelectiveApplyStyleParamsSection => '模型参数与预设';

  @override
  String get chatToolNameWorkspaceFiles => '工作区文件';

  @override
  String get chatToolNameWorkspaceExec => '工作区终端';

  @override
  String get chatToolNameWorkspaceMediaBridge => '工作区画布桥接';

  @override
  String get chatToolNameSendChatImage => '发送图片到聊天区';

  @override
  String get vmWorkspaceExecTitle => '终端命令审批';

  @override
  String vmWorkspaceExecQuestion(String workingDir, String command) {
    return '助手请求在工作区（$workingDir）执行以下命令：\n$command';
  }

  @override
  String vmWorkspaceExecHighRiskHint(String reason) {
    return '\n风险提示：$reason';
  }

  @override
  String get vmWorkspaceExecAllowOnce => '允许本次';

  @override
  String vmWorkspaceExecAllowRemember(String signature) {
    return '允许并记住（$signature）';
  }

  @override
  String get vmWorkspaceExecDeny => '拒绝执行';

  @override
  String get settingsSectionWorkspace => '编程工作区';

  @override
  String get settingsWorkspaceGroupDirectory => '工作区目录';

  @override
  String get settingsWorkspaceDirTitle => '工作区文件夹';

  @override
  String get settingsWorkspaceDirHint => '留空使用默认工作区目录';

  @override
  String get settingsWorkspaceDirResetDefault => '恢复默认';

  @override
  String get settingsWorkspaceOpenFolder => '打开文件夹';

  @override
  String get settingsWorkspaceGroupProjects => '项目隔离与清理';

  @override
  String get settingsWorkspaceRefresh => '刷新';

  @override
  String get settingsWorkspaceNewProject => '新建项目';

  @override
  String get settingsWorkspaceNewProjectHint => '如 cyberpunk-bg、gif-lab';

  @override
  String get settingsWorkspaceProjectNameInvalid => '名称不合法（仅支持常规文件夹名且不超过 48 字）';

  @override
  String get settingsWorkspaceProjectActiveBadge => '当前';

  @override
  String get settingsWorkspacePartialStats => '部分统计';

  @override
  String get settingsWorkspaceBrowserPartial => '扫描未完成，文件列表或大小可能不完整。';

  @override
  String settingsWorkspaceProjectStats(int files, String size) {
    return '$files 个文件 · $size';
  }

  @override
  String settingsWorkspaceProjectStatsWithTemp(
    int files,
    String size,
    String tempSize,
  ) {
    return '$files 个文件 · $size（临时文件 $tempSize）';
  }

  @override
  String get settingsWorkspaceProjectSwitch => '切换';

  @override
  String get settingsWorkspaceProjectBrowse => '文件';

  @override
  String get settingsWorkspaceProjectCleanTemp => '清临时';

  @override
  String get settingsWorkspaceProjectClear => '清空';

  @override
  String get settingsWorkspaceProjectDelete => '删除';

  @override
  String settingsWorkspaceClearConfirmTitle(String name) {
    return '清空项目「$name」？';
  }

  @override
  String get settingsWorkspaceClearConfirmMessage =>
      '将永久删除该项目目录下的全部文件与子文件夹，操作不可撤销。';

  @override
  String settingsWorkspaceDeleteConfirmTitle(String name) {
    return '删除项目「$name」？';
  }

  @override
  String get settingsWorkspaceDeleteConfirmMessage =>
      '将永久删除整个项目目录及其中的全部文件，操作不可撤销。';

  @override
  String settingsWorkspaceCleanedToast(int count, String size) {
    return '已清理 $count 项，释放 $size';
  }

  @override
  String get settingsWorkspaceCleanedNothingToast => '没有发现可清理的临时文件';

  @override
  String settingsWorkspaceBrowserTitle(String name) {
    return '项目文件 · $name';
  }

  @override
  String get settingsWorkspaceBrowserEmpty => '当前目录为空';

  @override
  String get settingsWorkspaceBrowserUp => '返回上级';

  @override
  String settingsWorkspaceBrowserDeleteFileTitle(String name) {
    return '删除「$name」？';
  }

  @override
  String get settingsWorkspaceBrowserDeleteFileMessage => '删除后不可恢复。';

  @override
  String get settingsWorkspaceGroupSecurity => '命令审批';

  @override
  String get settingsWorkspaceApprovalModeTitle => '命令审批策略';

  @override
  String get settingsWorkspaceApprovalAskAlways => '每次都询问';

  @override
  String get settingsWorkspaceApprovalAllowApproved => '允许过的不再询问';

  @override
  String get settingsWorkspaceApprovalAllowAll => '始终允许';

  @override
  String settingsWorkspaceApprovedCountTitle(int count) {
    return '已记住命令（$count）';
  }

  @override
  String get settingsWorkspaceClearApproved => '清空';

  @override
  String get settingsWorkspaceAndroidDistroTitle => '安卓 Linux 发行版';

  @override
  String get settingsWorkspaceDistroUbuntu => 'Ubuntu Base 24.04（推荐）';

  @override
  String get settingsWorkspaceDistroAlpine => 'Alpine Linux 3.21（轻量）';

  @override
  String get settingsWorkspaceAndroidStatusTitle => '微型 Linux 环境';

  @override
  String get settingsWorkspaceAndroidRuntimeTitle => '运行状态';

  @override
  String settingsWorkspaceStatusReady(String size) {
    return '已就绪（$size）';
  }

  @override
  String get settingsWorkspaceStatusNotInstalled => '未初始化';

  @override
  String get settingsWorkspaceStatusUnsupported => '当前设备不支持';

  @override
  String get settingsWorkspaceInitAction => '初始化';

  @override
  String get settingsWorkspaceResetAction => '重置';

  @override
  String get settingsWorkspaceWorking => '处理中...';

  @override
  String get settingsWorkspaceProjectsEmpty => '暂无项目';

  @override
  String get settingsWorkspaceRetry => '重试';

  @override
  String get settingsWorkspaceResetConfirmTitle => '重置工作区运行环境？';

  @override
  String get settingsWorkspaceResetConfirmMessage =>
      '将移除已安装的 Linux 运行环境并需要重新初始化，已有项目文件不会受影响。';

  @override
  String get settingsWorkspaceBrowserLoadFailed => '加载目录失败';

  @override
  String get chatSlashCommandTitle => '快捷指令';

  @override
  String get chatModelPickerNoResults => '未找到匹配项';

  @override
  String get tokenInspectorColorGroupSurface => '表面';

  @override
  String get tokenInspectorColorGroupBorder => '边框';

  @override
  String get tokenInspectorColorGroupText => '文本';

  @override
  String get tokenInspectorColorGroupAccent => '强调色';

  @override
  String get tokenInspectorColorGroupStatus => '状态色';

  @override
  String get tokenInspectorColorGroupDanbooruTags => 'Danbooru 标签';

  @override
  String get tokenInspectorSectionWcag => 'WCAG 2.1 对比度检查';

  @override
  String get tokenInspectorSectionShadowScale => '阴影层级与界面描边';

  @override
  String get tokenInspectorSectionTypography => '字体与等宽排版';

  @override
  String tokenInspectorSectionSpacing(int count) {
    return 'AppSpacing（$count 级间距）';
  }

  @override
  String tokenInspectorSectionRadius(int count) {
    return 'AppRadius（$count 级圆角）';
  }

  @override
  String tokenInspectorSectionOpacity(int count) {
    return 'AppOpacity（$count 级不透明度）';
  }

  @override
  String get tokenInspectorShadowFlat => '扁平 (0.0)';

  @override
  String get tokenInspectorShadowDialogUnscaled => 'shadowDialog（固定不缩放）';

  @override
  String get aboutLogsStorageDirDocuments => '应用数据';

  @override
  String get aboutLogsStorageDirSupport => '应用支持';

  @override
  String get aboutLogsStorageDirImageOutput => '出图目录';

  @override
  String get aboutLogsStorageDirSessionLogs => '会话日志';

  @override
  String get aboutLogsRefreshStorage => '刷新存储信息';

  @override
  String get aboutLogsFilteredEmpty => '没有符合当前筛选条件的日志';

  @override
  String get aboutLogsResetFilters => '重置筛选';

  @override
  String get aboutLicensesCopyFailed => '复制许可证正文失败';

  @override
  String get aboutLogsStorageDirCodingWorkspace => '编程工作区';

  @override
  String get aboutLogsStorageDirAndroidProotRootfs => 'Android PRoot 根目录';

  @override
  String get diagnosticsStorageLoadFailed => '存储快照加载失败';

  @override
  String get hudCycleCorner => '切换角落';

  @override
  String get hudCollapse => '折叠 HUD';

  @override
  String get hudExpand => '展开 HUD';

  @override
  String get aboutRuntimeThemeModeOverride => '主题模式覆写';

  @override
  String get aboutRuntimeLocaleOverride => '语言覆写';

  @override
  String get aboutRuntimeTextScaleOverride => '字体缩放覆写';

  @override
  String get tokenInspectorTabAll => '全部';

  @override
  String get tokenInspectorTabColors => '色彩';

  @override
  String get tokenInspectorTabShadowsGlass => '阴影与毛玻璃';

  @override
  String get tokenInspectorTabTypographyScales => '排版与标尺';

  @override
  String get tokenInspectorTabMotion => '动效';

  @override
  String get tokenInspectorSectionGlass => 'AppGlass 毛玻璃、描边与阴影';

  @override
  String tokenInspectorSectionMotionDurations(int count) {
    return 'AppMotionDurations ($count)';
  }

  @override
  String tokenInspectorSectionMotionCurves(int count) {
    return 'AppMotionCurves ($count)';
  }

  @override
  String get tokenInspectorSectionMotionGeometry => 'AppMotion 位移、缩放、倾角与模糊';

  @override
  String get tokenInspectorCurveOvershootTag => '过冲 · 仅限几何';

  @override
  String get chatMediaPlayVideo => '播放视频';

  @override
  String get chatMediaOpenExternal => '外部应用打开';

  @override
  String get chatMediaDownload => '下载保存';

  @override
  String chatMediaSavedToast(String path) {
    return '已保存至 $path';
  }

  @override
  String get chatMediaSaveFailedToast => '保存失败';

  @override
  String get chatMediaOpenFailedToast => '无法打开该文件';

  @override
  String get lightboxDownloadTooltip => '保存图片';

  @override
  String get settingsWorkspaceBrowserExport => '导出文件';

  @override
  String get settingsWorkspaceBrowserOpen => '打开查看';

  @override
  String settingsWorkspaceBrowserExportedToast(String path) {
    return '已导出至 $path';
  }

  @override
  String chatModelSearchAllProviders(int count) {
    return '在全部供应商中搜索 ($count)';
  }

  @override
  String get cloudSyncWorkerManageButton => '管理 / 部署 Worker';

  @override
  String get cloudSyncWorkerDialogTitle => 'Cloudflare Worker 管理与部署';

  @override
  String get cloudSyncWorkerModeUpgrade => '升级已有 Worker';

  @override
  String get cloudSyncWorkerModeBootstrap => '首次一键部署';

  @override
  String cloudSyncWorkerVersionUpToDate(String version) {
    return 'Worker v$version · 最新';
  }

  @override
  String get cloudSyncWorkerVersionUpdateAvailable => 'Worker 可更新';

  @override
  String get cloudSyncWorkerVersionRemoteNewer => '线上版本较新';

  @override
  String get cloudSyncWorkerVersionUnknown => '未检查版本';

  @override
  String get cloudSyncWorkerRemoteVersionLabel => '线上版本';

  @override
  String get cloudSyncWorkerBundledVersionLabel => '客户端配套';

  @override
  String get cloudSyncWorkerCheckVersionButton => '检查版本';

  @override
  String cloudSyncWorkerUpdateBanner(String remote, String bundled) {
    return '检测到线上 Worker ($remote) 落后于客户端配套版本 ($bundled)，可一键在线升级。';
  }

  @override
  String cloudSyncWorkerRemoteNewerBanner(String remote, String bundled) {
    return '线上 Worker ($remote) 高于当前客户端配套版本 ($bundled)，建议先升级客户端。';
  }

  @override
  String get cloudSyncWorkerUpgradeAction => '更新 Worker';

  @override
  String get cloudSyncWorkerApiTokenLabel => 'Cloudflare API Token';

  @override
  String get cloudSyncWorkerApiTokenHint => '粘贴 Cloudflare API Token';

  @override
  String get cloudSyncWorkerTokenPermissionUpgrade =>
      '需要权限：Workers Scripts: Edit（自动拉取账号需 Account Settings: Read）';

  @override
  String get cloudSyncWorkerTokenPermissionBootstrap =>
      '需要权限：Workers Scripts: Edit + D1: Edit（自动拉取账号需 Account Settings: Read）';

  @override
  String get cloudSyncWorkerLoadAccountsButton => '加载账号';

  @override
  String get cloudSyncWorkerSaveTokenLocally => '仅在本机安全保存 API Token';

  @override
  String get cloudSyncWorkerClearTokenButton => '清除已存 Token';

  @override
  String get cloudSyncWorkerAccountIdLabel => 'Cloudflare Account ID';

  @override
  String get cloudSyncWorkerAccountIdHint => '选择或粘贴 Account ID';

  @override
  String get cloudSyncWorkerInspectAccountButton => '加载资源';

  @override
  String get cloudSyncWorkerScriptNameLabel => 'Worker 名称';

  @override
  String get cloudSyncWorkerScriptNameHint => '例如 novelai-prompt-library-sync';

  @override
  String get cloudSyncWorkerSubdomainLabel => 'workers.dev 子域名';

  @override
  String get cloudSyncWorkerSubdomainHint => '首次使用请填写期望子域前缀';

  @override
  String cloudSyncWorkerSubdomainReady(String subdomain) {
    return '已激活：$subdomain.workers.dev';
  }

  @override
  String get cloudSyncWorkerDatabaseModeLabel => 'D1 数据库';

  @override
  String get cloudSyncWorkerDatabaseModeCreate => '新建 D1 数据库';

  @override
  String get cloudSyncWorkerDatabaseModeReuse => '复用已有 D1';

  @override
  String get cloudSyncWorkerDatabaseNameLabel => 'D1 数据库名称';

  @override
  String get cloudSyncWorkerDatabaseSelectLabel => '选择已有 D1 数据库';

  @override
  String get cloudSyncWorkerSyncTokenLabel => '同步访问密钥 (SYNC_TOKEN)';

  @override
  String get cloudSyncWorkerGenerateTokenButton => '随机生成';

  @override
  String get cloudSyncWorkerUpgradeStartButton => '开始升级';

  @override
  String get cloudSyncWorkerBootstrapStartButton => '一键部署并填入配置';

  @override
  String cloudSyncWorkerUpgradeSuccess(String version) {
    return 'Worker 已升级至 v$version';
  }

  @override
  String get cloudSyncWorkerBootstrapSuccess => '部署完成，服务地址与同步密钥已自动填入';

  @override
  String get cloudSyncWorkerStageLoadingAccounts => '正在读取 Cloudflare 账号…';

  @override
  String get cloudSyncWorkerStageInspectingWorker => '正在校验目标 Worker 绑定…';

  @override
  String get cloudSyncWorkerStageCheckingRemoteVersion => '正在比对线上 Worker 版本…';

  @override
  String get cloudSyncWorkerStageEnsuringSubdomain => '正在检查 workers.dev 子域…';

  @override
  String get cloudSyncWorkerStagePreparingDatabase => '正在准备 D1 数据库…';

  @override
  String get cloudSyncWorkerStageUploadingScript => '正在上传 Worker 模块代码…';

  @override
  String get cloudSyncWorkerStageEnablingSubdomain => '正在启用 workers.dev 路由…';

  @override
  String get cloudSyncWorkerStageVerifyingHealth => '正在验证线上服务并初始化表结构…';

  @override
  String get settingsSectionNetworkProxy => '网络代理';

  @override
  String get settingsProxyMode => '代理模式';

  @override
  String get proxyModeDirect => '直连';

  @override
  String get settingsProxySystemStatus => '系统代理';

  @override
  String get settingsProxySystemNotDetected => '未检测到（直连）';

  @override
  String settingsProxySystemSocksOnly(String address) {
    return '仅检测到 SOCKS ($address)，请开启 HTTP 代理';
  }

  @override
  String get settingsProxyRefreshTooltip => '刷新系统代理';

  @override
  String get settingsProxyCustomAddress => '代理地址';

  @override
  String get settingsProxyErrorEmpty =>
      '请输入 HTTP 代理地址，例如 http://127.0.0.1:7897';

  @override
  String get settingsProxyErrorUnsupportedScheme =>
      '暂不支持 SOCKS 协议，请填写 HTTP/混合端口';

  @override
  String get settingsProxyErrorInvalidPort => '请包含有效端口号（1-65535）';

  @override
  String get settingsProxyErrorInvalidFormat =>
      '代理地址格式无效，例如 http://127.0.0.1:7897';

  @override
  String get hudShadowScale => '阴影强度';

  @override
  String get hudSurfaceBorders => '表面描边';

  @override
  String get hudGlassEffect => '毛玻璃效果';

  @override
  String get hudTextScale => '文字缩放';

  @override
  String get hudReduceMotion => '减弱动态';

  @override
  String get tokenInspectorCurveStandardTag => '标准';

  @override
  String tokenInspectorSectionMotionSprings(int count) {
    return 'AppExpressiveSprings ($count)';
  }

  @override
  String get tokenInspectorSectionSurfaceMatrix => '毛玻璃与表面描边矩阵';

  @override
  String get tokenInspectorGlassOn => '毛玻璃开';

  @override
  String get tokenInspectorGlassOff => '毛玻璃关';

  @override
  String get tokenInspectorBordersOn => '描边开';

  @override
  String get tokenInspectorBordersOff => '描边关';

  @override
  String get devBoardJumpMenu => '快速跳转';

  @override
  String get devBoardCategoryAll => '全部故事';

  @override
  String get devBoardCategoryCore => '核心组件';

  @override
  String get devBoardCategoryMotion => '动效实验室';

  @override
  String get devBoardCategoryLayout => '布局与浮层';

  @override
  String get devBoardCategoryShared => '共享业务组件';

  @override
  String get devBoardCategorySettings => '设置域组件';

  @override
  String get devBoardCategoryStudio => '工作台组件';

  @override
  String get devBoardToggleGlass => '毛玻璃';

  @override
  String get devBoardToggleBorders => '描边';

  @override
  String get devBoardToggleShadow => '阴影';

  @override
  String get devBoardOpticalAlignLabel => '光学中轴原生对齐';

  @override
  String get devBoardTooltipSample => 'AppTooltip · 悬浮平滑弹出提示';

  @override
  String get devBoardBannerConnected => '连接正常 · 24ms';

  @override
  String get devBoardBannerAuthFailed => '鉴权失败 · 请检查密钥';

  @override
  String get devBoardChipDrawParams => '绘图参数';

  @override
  String get devBoardChipAppearance => '外观与主题';

  @override
  String get devBoardSearchClearHint => '输入文本后点击右侧清空看溶散动效';

  @override
  String get devBoardSegmentSystem => '跟随系统';

  @override
  String get devBoardSegmentLight => '浅色';

  @override
  String get devBoardSegmentDark => '深色';

  @override
  String get devBoardPrevPage => '上一页';

  @override
  String get devBoardNextPage => '下一页';

  @override
  String devBoardDirectionalSlideItem(int index) {
    return '方向感知单向入场滑移 #$index';
  }

  @override
  String get devBoardCollapsibleTitle => '高级参数折叠区';

  @override
  String get devBoardGroupedSettingTitle => '分组设置行';

  @override
  String get devBoardEmptyStateTitle => '暂无记录';

  @override
  String get devBoardSwapIdle => '待命';

  @override
  String get devBoardSwapQueued => '排队中…';

  @override
  String get devBoardSwapRendered => '渲染完成';

  @override
  String get devBoardSwapSaved => '已保存到本地';

  @override
  String get devBoardThinkingComposition => '分析画面构图与景深…';

  @override
  String get devBoardThinkingTags => '检索 Danbooru 角色标签…';

  @override
  String get devBoardThinkingLighting => '优化光影与色彩权重…';

  @override
  String get devBoardThinkingEngine => '调度生成引擎…';

  @override
  String get devBoardErrorApiKeyInvalid => 'API Key 校验未通过';

  @override
  String get devBoardShimmerText => 'ShaderMask 持续流光扫掠…';

  @override
  String get devBoardCardExpandedTitle => '展开态容器（300ms smoothOut）';

  @override
  String get devBoardCardCompactTitle => '紧凑态容器';

  @override
  String get devBoardCardExpandedDesc => '自动测量新旧高度并平滑过渡，适配动态详情卡片与状态栏展开。';

  @override
  String get devBoardPanelRevealBody => '高度裁剪 + 位移 + 可选模糊同步揭示';

  @override
  String get devBoardPanelRevealBlurToggle => '模糊';

  @override
  String get devBoardPanelRevealAlignTopLeft => '左上对齐';

  @override
  String get devBoardPanelRevealAlignTopCenter => '居中对齐';

  @override
  String get devBoardSkeletonReadyTitle => '真实数据已就绪';

  @override
  String get devBoardSkeletonReadyDesc => '交叉溶解 + 轻模糊过渡完成并释放骨架 Ticker';

  @override
  String get devBoardProgressDecrease => '减少进度';

  @override
  String get devBoardProgressIncrease => '增加进度';

  @override
  String get devBoardBannerStackHint => '32-banner-stacking · 悬停可展开队列';

  @override
  String get devBoardConfirmDestructiveTitle => '破坏性操作确认';

  @override
  String get devBoardConfirmStandardTitle => '标准确认弹窗';

  @override
  String get devBoardConfirmMessage => '演示 AppConfirmDialog 与 06-modal 缩放淡入动效。';

  @override
  String get devBoardConfirmDelete => '确认删除';

  @override
  String get devBoardConfirmOk => '确定';

  @override
  String get devBoardToastConfirmed => '已点击确认';

  @override
  String get devBoardToastCancelled => '已取消';

  @override
  String get devBoardInputDialogTitle => '单行输入弹窗';

  @override
  String get devBoardInputDialogHint => '留空提交可触发错误晃动';

  @override
  String devBoardToastInputValue(String value) {
    return '输入值: $value';
  }

  @override
  String get devBoardBottomSheetDesc => '自适应高度底部弹层，顶部 AppRadius.xl 圆角与平滑面板曲线。';

  @override
  String get devBoardBottomSheetClose => '关闭弹层';

  @override
  String devBoardToastColorPicked(String hex) {
    return '已选颜色 #$hex';
  }

  @override
  String get devBoardMenuCopyItem => '复制项目';

  @override
  String get devBoardToastCopyTriggered => '触发复制';

  @override
  String get devBoardMenuRunAction => '执行操作';

  @override
  String get devBoardToastActionDone => '操作已完成';

  @override
  String get devBoardMenuDeleteSample => '删除示例';

  @override
  String get devBoardToastDangerTriggered => '触发危险动作';

  @override
  String get devBoardToastInfoSample => 'Info Toast · 信息提示';

  @override
  String get devBoardToastSuccessSample => 'Success Toast · 操作成功';

  @override
  String get devBoardToastWarningSample => 'Warning Toast · 注意检查';

  @override
  String get devBoardToastErrorSample => 'Error Toast · 请求失败';

  @override
  String get devBoardToastRemovedSample => '已移除示例项目';

  @override
  String get devBoardToastUndoDelete => '已撤回删除';

  @override
  String get devBoardDockGlassStrength => 'glassStrength';

  @override
  String get devBoardDockRevealOpacity => 'revealOpacity';

  @override
  String get devBoardAnchoredPopoverDemo => 'showAnchoredPopover';

  @override
  String get devBoardAnchoredPopoverTrigger => '打开浮层';

  @override
  String get devBoardAnchoredPopoverHeader => '锚定浮层菜单';

  @override
  String get devBoardAnchoredPopoverOptionInspect => '检查布局指标';

  @override
  String get devBoardAnchoredPopoverOptionDuplicate => '复制示例节点';

  @override
  String get devBoardAnchoredPopoverOptionReset => '重置预览状态';

  @override
  String get devBoardZoomSelectionDemo => 'ZoomSafeScrollableSelection';

  @override
  String get devBoardZoomSelectionSample1 => '第 1 行 · 跨行拖拽验证缩放安全的文本选择。';

  @override
  String get devBoardZoomSelectionSample2 => '第 2 行 · 视口缩放下仍保持准确选区手柄与复制。';

  @override
  String get devBoardWorkerStatusUnknown => '未知';

  @override
  String get devBoardWorkerStatusUpToDate => '最新';

  @override
  String get devBoardWorkerStatusUpdateAvailable => '有更新';

  @override
  String get devBoardWorkerStatusRemoteNewer => '远端更新';

  @override
  String get onboardingSkipAll => '跳过全部';

  @override
  String get onboardingStepWelcome => '外观与语言';

  @override
  String get onboardingStepCloudSync => '云同步';

  @override
  String get onboardingStepDrawing => '绘图引擎';

  @override
  String get onboardingStepLlm => 'AI 助手';

  @override
  String onboardingStepProgress(int current, int total) {
    return '第 $current / $total 步';
  }

  @override
  String get onboardingBack => '上一步';

  @override
  String get onboardingSkipStep => '跳过此步';

  @override
  String get onboardingNext => '下一步';

  @override
  String get onboardingFinish => '进入工作台';

  @override
  String get onboardingWelcomeTitle => '欢迎使用 SaltToast';

  @override
  String get onboardingWelcomeSubtitle => '先选好语言与外观，之后随时可在设置中调整';

  @override
  String get onboardingPreviewTitle => '主题预览';

  @override
  String get onboardingPreviewAction => '主要按钮';

  @override
  String get onboardingPreviewBadge => '强调色';

  @override
  String get onboardingCloudSyncTitle => '云同步';

  @override
  String get onboardingCloudSyncSubtitle =>
      '通过 Cloudflare Workers + D1 在多设备间同步配置、词库与会话，请先选择你的情况';

  @override
  String get onboardingCloudSyncChoiceExistingTitle => '已有云同步';

  @override
  String get onboardingCloudSyncChoiceExistingDesc =>
      '填入已有 Worker 地址与同步令牌，一键拉回配置与词库';

  @override
  String get onboardingCloudSyncChoiceNewTitle => '新建并自动部署';

  @override
  String get onboardingCloudSyncChoiceNewDesc =>
      '按指引获取 Cloudflare API Token，一键创建数据库并部署';

  @override
  String get onboardingCloudSyncChoiceSkipTitle => '暂不使用';

  @override
  String get onboardingCloudSyncChoiceSkipDesc => '仅本机使用，之后随时可在设置 → 云同步开启';

  @override
  String get onboardingCloudSyncGuideTitle => '获取 Cloudflare API Token 指引';

  @override
  String get onboardingCloudSyncGuideStep1 =>
      '1. 登录 Cloudflare 控制台并打开 API Tokens 页面：';

  @override
  String get onboardingCloudSyncGuideStep2 =>
      '2. 点击「Create Token」→「Create Custom Token」，添加以下 3 项账户权限：';

  @override
  String get onboardingCloudSyncGuideStep3 =>
      '3. 复制生成的 API Token，点击下方按钮自动创建 D1 数据库、部署 Worker 并回填地址与密钥。';

  @override
  String get onboardingCloudSyncDeployButton => '一键自动部署 Cloudflare Worker';

  @override
  String onboardingCloudSyncDeployedReady(String endpoint) {
    return '部署完成并已保存：$endpoint';
  }

  @override
  String get onboardingCloudSyncSkipNotice => '已选择暂不使用云同步，直接点击下一步即可。';

  @override
  String get onboardingCloudSyncEndpointLabel => 'Worker 地址';

  @override
  String get onboardingCloudSyncTokenLabel => '同步令牌';

  @override
  String get onboardingCloudSyncTokenHint => '输入同步 API Token';

  @override
  String get onboardingCloudSyncNamespaceLabel => '命名空间';

  @override
  String get onboardingCloudSyncRestoreButton => '从云端恢复';

  @override
  String get onboardingCloudSyncRestoring => '正在恢复...';

  @override
  String onboardingCloudSyncRestored(int count) {
    return '已恢复 $count 项云端数据';
  }

  @override
  String onboardingCloudSyncConnected(int version, int entries) {
    return '连接正常 · 协议 v$version · $entries 条记录';
  }

  @override
  String get onboardingCloudSyncEnterNow => '直接进入工作台';

  @override
  String get onboardingCloudSyncMissingFields => '请先填写 Worker 地址与同步令牌';

  @override
  String get onboardingDrawingTitle => '配置绘图引擎';

  @override
  String get onboardingDrawingSubtitle => '选择 NovelAI 官方接口或本地 ComfyUI Bridge';

  @override
  String get onboardingDrawingEngineLabel => '绘图引擎';

  @override
  String get onboardingDrawingNovelaiKeyLabel => 'NovelAI API Key';

  @override
  String get onboardingDrawingNovelaiKeyHint =>
      '粘贴 Persistent API Token（pst-...）';

  @override
  String get onboardingDrawingConfiguredBadge => '已配置';

  @override
  String get onboardingDrawingVerifyKey => '验证并查询点数';

  @override
  String get onboardingDrawingVerifying => '验证中...';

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
    return '连接正常 · 提示词 $prompts / 分辨率 $resolutions / 参数 $params';
  }

  @override
  String get onboardingDrawingKeyEmpty => '请先输入 NovelAI API Key';

  @override
  String get onboardingLlmTitle => '配置 AI 助手';

  @override
  String get onboardingLlmSubtitle => '连接对话模型，用于提示词编写、词库检索与画布协作';

  @override
  String get onboardingLlmQuickPresets => '选择供应商';

  @override
  String get onboardingLlmAddCustomProvider => '新增自定义';

  @override
  String get onboardingLlmAddModel => '新增模型';

  @override
  String get onboardingLlmAddModelConfirm => '添加';

  @override
  String get onboardingLlmEmptyModelsHint =>
      '填好接口地址与 API Key 后可点击「拉取模型」，或手动输入模型 ID 添加';

  @override
  String get onboardingLlmBaseUrlLabel => '接口地址';

  @override
  String get onboardingLlmBaseUrlHint => 'https://api.openai.com/v1';

  @override
  String get onboardingLlmApiKeyHint => '输入供应商 API Key';

  @override
  String get onboardingLlmFetchModels => '拉取模型';

  @override
  String onboardingLlmFetchedCount(int count) {
    return '已获取 $count 个模型';
  }

  @override
  String get onboardingLlmDefaultModel => '默认对话模型';

  @override
  String get onboardingLlmModelIdHint => '输入或选择模型 ID';

  @override
  String get onboardingLlmMissingFields => '请先填写接口地址与 API Key';

  @override
  String get onboardingReopenTitle => '重新运行首次使用引导';

  @override
  String get studioTourReopenTitle => '重新观看工作台导览';

  @override
  String get aboutSectionGuides => '使用引导';

  @override
  String get studioTourPhaseWorkspace => '工作台导览';

  @override
  String get studioTourPhaseAssistant => 'AI 助手导览';

  @override
  String get studioTourSkip => '跳过导览';

  @override
  String get studioTourBack => '上一步';

  @override
  String get studioTourNext => '下一步';

  @override
  String get studioTourFinish => '完成导览';

  @override
  String studioTourStepCounter(int current, int total) {
    return '$current / $total';
  }

  @override
  String get studioTourPreviewBadge => '仅演示，不会改动你的设置';

  @override
  String get studioTourAccountTitle => '账号切换、添加与刷新';

  @override
  String get studioTourAccountDesc =>
      '点击顶部状态区可实时刷新点数与 V5 体力；点开账号切换面板可在多个 NovelAI 账号间切换、并发刷新余额或添加新 Key。';

  @override
  String get studioTourEngineTitle => 'NovelAI 与 ComfyUI 切换';

  @override
  String get studioTourEngineDesc =>
      '在参数页顶部可随时切换 NovelAI 官方接口或本地 ComfyUI Bridge，下方参数区会自动切换为对应引擎的设置项。';

  @override
  String get studioTourEnginePreviewNovelAi => '预览 NovelAI';

  @override
  String get studioTourEnginePreviewComfyUi => '预览 ComfyUI';

  @override
  String get studioTourModelTitle => '切换绘图模型与算力档';

  @override
  String get studioTourModelDesc =>
      '点击模型下拉框可选择 NAI Diffusion V5、V4.5 等模型；V5 模型还支持在「高」与「中」算力档间切换，按需平衡出图质量与速度。';

  @override
  String get studioTourResolutionPadTitle => '分辨率 · 2D 手写板模式';

  @override
  String get studioTourResolutionPadDesc =>
      '在 2D 画板中拖动边框或四角即可直观调整宽高，自动对齐 64 像素步进，并实时标记是否处于 Opus 免费范围。';

  @override
  String get studioTourResolutionRatioTitle => '分辨率 · 比例与像素模式';

  @override
  String get studioTourResolutionRatioDesc =>
      '切到「比例与像素」模式后，可直接点选常用画幅比例、输入自定义宽高比、拖动总像素滑块，或一键锁定 Opus 免费上限。';

  @override
  String get studioTourSeedTitle => '种子模式与更新时机';

  @override
  String get studioTourSeedDesc =>
      '点击种子框右侧图标可展开种子菜单：支持「随机 / 递增 / 固定」三种模式与「生成前 / 生成后」两种更新时机，方便固定构图微调或批量抽卡。';

  @override
  String get studioTourPresetsTitle => '认识 AI 助手预设';

  @override
  String get studioTourPresetsDesc =>
      '点击设置入口进入「设置 → AI 助手 → 预设」，即可管理不同角色的助手预设，自由配置系统提示词、启用技能包、工具权限与可修改的参数范围。';

  @override
  String get studioTourPresetsPath => '设置 → AI 助手 → 预设';

  @override
  String get studioTourLibraryTitle => '认识本地词库';

  @override
  String get studioTourLibraryDesc =>
      '点击侧栏或顶部的「词库」入口即可进入提示词库，按分类和系列收藏角色、画风与场景词组合，支持一键填入工作台、待整理区自动归类与云同步。';

  @override
  String get studioTourChatIntroTitle => 'AI 助手协作对话';

  @override
  String get studioTourChatIntroDesc =>
      '这里已为你加载一段示例对话。助手不仅能帮你写提示词，还能直接调用工具修改工作台参数、检索词库和查看画布图片（退出导览后示例会自动清除）。';

  @override
  String get studioTourChatSessionsTitle => '左上角 · 会话管理';

  @override
  String get studioTourChatSessionsDesc =>
      '点击左上角菜单按钮可打开会话列表，支持按时间分组浏览、搜索筛选、重命名、批量管理与跨会话切换。';

  @override
  String get studioTourChatRewindTitle => '右上角 · 历史回溯';

  @override
  String get studioTourChatRewindDesc =>
      '点击右上角时钟按钮（或桌面端双击 Esc）可打开多轨分支回溯图，随时回到任意一轮回答或改写之前的提问继续分叉探索。';

  @override
  String get studioTourToggleEntry => '看入口位置';

  @override
  String get studioTourToggleOpenPanel => '展开面板';

  @override
  String get studioTourToggleOpenMenu => '展开菜单';

  @override
  String get studioTourToggleEnterPage => '点进去看看';

  @override
  String get studioTourChatNewSessionTitle => '右上角 · 新建对话';

  @override
  String get studioTourChatNewSessionDesc =>
      '点击右上角新建按钮即可开启全新空白对话，原有会话会自动保存，随时可在会话管理中找回。';

  @override
  String get studioTourChatPlusTitle => '输入框 · 加号工具菜单';

  @override
  String get studioTourChatPlusDesc =>
      '点击输入框左侧「+」号，可一站式添加图片/视频/文本附件、从词库选择条目引用，或快速插入斜杠指令（/）。';

  @override
  String get studioTourChatMentionTitle => '输入框 · 用 @ 引用词库';

  @override
  String get studioTourChatMentionDesc =>
      '在输入框中输入 @ 即可弹出词库补全列表，按分类或系列快速插入角色与画风卡片，助手会自动读取其完整设定词。';

  @override
  String get studioTourMentionDemoCharacterTitle => '示例角色 · 银发少女';

  @override
  String get studioTourMentionDemoStyleTitle => '示例画风 · 雨夜霓虹';

  @override
  String get studioTourMentionDemoSceneTitle => '示例场景 · 赛博雨巷';

  @override
  String get studioTourChatModelPickerTitle => '模型、预设与供应商切换';

  @override
  String get studioTourChatModelPickerDesc =>
      '点开模型选择器可在同一面板内切换 AI 模型、思考强度、助手预设，以及在不同的 API 供应商之间自由筛选切换。';

  @override
  String get studioTourChatContextTitle => '上下文与缓存监控';

  @override
  String get studioTourChatContextDesc =>
      '环形指示器实时显示当前上下文窗口占用比例；点开可查看各模型 Token 消耗、提示词缓存命中率与自动压缩状态。';

  @override
  String get studioTourDemoSessionTitle => '示例：雨夜霓虹角色插画';

  @override
  String get studioTourDemoUser1 => '帮我用 @[示例角色] 画一张雨夜霓虹街头的半身插画，冷暖光影对比强一点。';

  @override
  String get studioTourDemoThought1 =>
      '已读取词库角色特征，准备组合雨夜霓虹场景光影与半身构图，并同步设置 3:4 竖图分辨率与 V5 模型参数。';

  @override
  String get studioTourDemoAssistant1 =>
      '已为你整理好正向提示词并更新工作台参数：\n\n- **画面氛围**：雨夜霓虹街道、潮湿地面倒影、青蓝与品红冷暖逆光\n- **构图参数**：竖图 3:4（Opus 免费范围内）、步数 28\n\n你可以直接点击生成，或继续告诉我需要微调的细节。';

  @override
  String get studioTourDemoUser2 => '把镜头改成略微仰视，再增加一点雨滴反光细节。';

  @override
  String get studioTourDemoAssistant2 =>
      '已补充 `from below` 仰视镜头与雨滴高光细节，提示词和参数都已同步到左侧工作台。';

  @override
  String get chatExportBundleTooltip => '导出上下文与资产包';

  @override
  String get chatExportDialogTitle => '导出与打包';

  @override
  String get chatExportTabContext => '保存上下文';

  @override
  String get chatExportTabBundle => '打包资产';

  @override
  String get chatExportSelectTurnsLabel => '对话轮次';

  @override
  String chatExportSelectedCount(int selected, int total) {
    return '已选 $selected / $total';
  }

  @override
  String get chatExportSelectAll => '全选';

  @override
  String get chatExportClearSelection => '清空';

  @override
  String chatExportTurnLabel(int index) {
    return '第 $index 轮';
  }

  @override
  String chatExportChatImageBadge(int count) {
    return '$count 图';
  }

  @override
  String get chatExportNoTurns => '当前对话暂无可导出内容';

  @override
  String get chatExportFormatLabel => '导出格式';

  @override
  String get chatExportIncludeThoughts => '包含思考过程';

  @override
  String get chatExportIncludeToolCalls => '包含工具调用与结果';

  @override
  String get chatExportPathLabel => '文件名或工作区相对路径（可选）';

  @override
  String get chatExportPathHintContext => '留空自动写入 context_exports/';

  @override
  String get chatExportPathHintBundle => '留空自动写入 exports/';

  @override
  String get chatExportSaveToWorkspace => '保存到工作区';

  @override
  String get chatExportSaveAsFile => '另存为文件';

  @override
  String get chatExportBundleContextOption => '包含对话上下文 (conversation.md)';

  @override
  String chatExportBundleChatImagesOption(int count) {
    return '包含聊天区图片 ($count 张)';
  }

  @override
  String get chatExportBundleCanvasSection => '画板图片';

  @override
  String get chatExportCanvasModeNone => '不包含';

  @override
  String chatExportCanvasModeAll(int count) {
    return '全部 ($count)';
  }

  @override
  String chatExportCanvasModeCustom(int selected) {
    return '自选 ($selected)';
  }

  @override
  String get chatExportNoCanvasImages => '画板暂无历史图片';

  @override
  String get chatExportPackToWorkspace => '打包到工作区';

  @override
  String get chatExportSaveZip => '导出 ZIP';

  @override
  String get chatExportNothingSelected => '请至少选择一项要导出的内容';

  @override
  String chatExportContextSavedToast(int count, String path) {
    return '已保存上下文（$count 条消息）到 $path';
  }

  @override
  String chatExportBundleSavedToast(
    int chatCount,
    int canvasCount,
    String path,
  ) {
    return '已打包 $chatCount 张聊天图、$canvasCount 张画板图到 $path';
  }

  @override
  String chatExportFailedToast(String error) {
    return '导出失败：$error';
  }

  @override
  String get diagnosticsCopyEntry => '复制日志';

  @override
  String get devBoardSearchStoriesHint => '按标题、ID 或分类搜索故事';

  @override
  String get devBoardSearchNoMatches => '没有匹配的故事';

  @override
  String get devBoardToggleTheme => '主题';

  @override
  String get devBoardToggleLocale => '语言';

  @override
  String get devStoryTitleCoreButtons => '核心 · 按钮与操作';

  @override
  String get devStoryTitleCoreBadges => '核心 · 徽章与头像';

  @override
  String get devStoryTitleCoreForms => '核心 · 表单与输入';

  @override
  String get devStoryTitleCoreNavigation => '核心 · 导航与控件';

  @override
  String get devStoryTitleCoreContainers => '核心 · 容器与空状态';

  @override
  String get devStoryTitleMotionStates => '动效 · 状态过渡';

  @override
  String get devStoryTitleMotionReveal => '动效 · 显隐与错落';

  @override
  String get devStoryTitleMotionCurves => '动效 · 曲线与弹簧';

  @override
  String get devStoryTitleLayoutOverlaysTokens => '布局 · 浮层与令牌';

  @override
  String get devStoryTitleLayoutChrome => '布局 · 标题栏与悬浮坞';

  @override
  String get devStoryTitleLayoutMediaDialogs => '布局 · 媒体与弹窗';

  @override
  String get devStoryTitleLayoutSurfaceDropdowns => '布局 · 材质与下拉框';

  @override
  String get devStoryTitleLayoutPanGestures => '布局 · 平移与缩放手势';

  @override
  String get devStoryTitleLayoutViewportHud => '布局 · 视口调试浮层';

  @override
  String get devStoryTitleSharedCloudSync => '共享 · 云同步与横幅';

  @override
  String get devStoryTitleSharedOnboardingSteps => '共享 · 引导步骤轨道';

  @override
  String get devStoryTitleSharedOnboardingCloudSync => '引导 · 云同步步骤';

  @override
  String get devStoryTitleSharedOnboardingDrawing => '引导 · 绘图引擎步骤';

  @override
  String get devStoryTitleSharedOnboardingLlm => '引导 · AI 模型步骤';

  @override
  String get devStoryTitleSettingsBillUsage => '设置 · 账单与用量';

  @override
  String get devStoryTitleSettingsModelsRailDock => '设置 · 模型、侧栏与底坞';

  @override
  String get devStoryTitleSettingsSkillCard => '设置 · 技能卡片';

  @override
  String get devStoryTitleSettingsToolCard => '设置 · 工具卡片';

  @override
  String get devStoryTitleSettingsImageSaveTemplate => '设置 · 图片保存路径模板';

  @override
  String get devStoryTitleStudioChatSurfaces => '工作台 · 对话分支、报错与操作栏';

  @override
  String get devStoryTitleStudioAgentProcessTimeline => '工作台 · Agent 过程时间线';

  @override
  String get devStoryTitleStudioInpaint => '工作台 · 局部重绘控件';

  @override
  String get devStoryTitleStudioRewindGraph => '工作台 · 对话回溯图谱';

  @override
  String get devStoryTitleStudioControlsLibrary => '工作台 · 控件与词库';

  @override
  String get devStoryTitleStudioPromptInboxCard => '工作台 · 词库待整理卡片';

  @override
  String get devStoryTitleStudioTagAutocompleteCard => '工作台 · 标签补全浮卡';

  @override
  String get devStoryTitleStudioSessionBoard => '工作台 · 会话与画板';

  @override
  String get devStoryTitleStudioTourCoachCard => '工作台 · 新手导览卡片';

  @override
  String tokenInspectorShadowScaleBadge(String scale) {
    return '阴影 $scale×';
  }

  @override
  String get tokenInspectorTapToToggle => '点击切换实时调试覆写';

  @override
  String get tokenInspectorWcagFail => '未通过';

  @override
  String tokenInspectorSectionChromeColors(int count) {
    return 'AppChromeColors 固定铬件色 ($count)';
  }

  @override
  String tokenInspectorSectionBreakpoints(int count) {
    return '响应式布局断点 ($count)';
  }

  @override
  String tokenInspectorCurrentViewport(String width) {
    return '当前视口宽度：${width}dp';
  }
}
