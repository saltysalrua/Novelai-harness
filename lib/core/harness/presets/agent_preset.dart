/// 预设参数修改权限键定义
///
/// 键名与 NovelAiUpdateParamsTool 的参数键一一对应，单一事实来源。
class PresetParamKeys {
  static const String prompt = 'prompt';
  static const String negativePrompt = 'negative_prompt';
  static const String model = 'model';
  static const String resolution = 'resolution';
  static const String width = 'width';
  static const String height = 'height';
  static const String steps = 'steps';
  static const String scale = 'scale';
  static const String cfgRescale = 'cfg_rescale';
  static const String sampler = 'sampler';
  static const String noiseSchedule = 'noise_schedule';
  static const String qualityPreset = 'quality_preset';
  static const String characterAiPosition = 'character_ai_position';

  /// 所有支持的生图参数列表与中文标签映射
  static const Map<String, String> labels = {
    prompt: '提示词',
    negativePrompt: '负向提示词',
    model: '模型',
    resolution: '分辨率',
    width: '宽度',
    height: '高度',
    steps: '步数',
    scale: 'CFG',
    cfgRescale: 'CFG Rescale',
    sampler: '采样器',
    noiseSchedule: '噪声调度',
    qualityPreset: '质量标签',
    characterAiPosition: '角色定位模式',
  };

  /// 全部内置生图参数键 (完整权限预设直接复用)
  static final List<String> all = labels.keys.toList();

  static String getLabel(String key) => labels[key] ?? key;
}

/// 预设工具标识定义
///
/// 键名与各 AgentTool 子类的 name 字段一一对应。
/// 注意: 用户自定义工具 (CustomAgentTool) 不在此列，
/// 预设需在 enabledToolNames 中显式列出其名称才会对其开放。
class PresetToolKeys {
  static const String generate = 'novelai_generate';
  static const String upscale = 'novelai_upscale';
  static const String inpaint = 'novelai_inpaint';
  static const String aiEditImage = 'ai_edit_image';
  static const String accountInfo = 'novelai_account_info';
  static const String askUser = 'ask_user';
  static const String getParams = 'get_studio_parameters';
  static const String updateParams = 'update_studio_parameters';
  static const String characterPrompts = 'character_prompts';
  static const String referenceGuides = 'reference_guides';
  static const String imageAnnotations = 'image_annotations';
  static const String promptLibrary = 'prompt_library';
  static const String danbooruTags = 'danbooru_tags';
  static const String webResearch = 'web_research';
  static const String viewCanvasImage = 'view_canvas_image';
  static const String loadSkill = 'load_skill';
  static const String contextMemory = 'context_memory';
  static const String runPipeline = 'run_pipeline';
  static const String describeTools = 'describe_tools';
  static const String workspaceFiles = 'workspace_files';
  static const String workspaceExec = 'workspace_exec';
  static const String workspaceMediaBridge = 'workspace_media_bridge';
  static const String sendChatImage = 'send_chat_image';

  static const Map<String, String> labels = {
    generate: '图像生成',
    upscale: '图像放大',
    inpaint: '局部修复',
    aiEditImage: 'AI 整图编辑',
    accountInfo: '账号查询',
    askUser: '向用户提问',
    getParams: '读取参数',
    updateParams: '修改参数',
    characterPrompts: '角色提示词管理',
    referenceGuides: '参考引导管理',
    imageAnnotations: '图片批注管理',
    promptLibrary: '本地词库管理',
    danbooruTags: 'Danbooru 搜词与画师推荐',
    webResearch: '网络搜索与网页提取',
    viewCanvasImage: '查看画板图片',
    loadSkill: '加载技能',
    contextMemory: '上下文与笔记',
    runPipeline: '批量编排',
    describeTools: '查看工具参数',
    workspaceFiles: '工作区文件',
    workspaceExec: '工作区终端',
    workspaceMediaBridge: '工作区画布桥接',
    sendChatImage: '发送图片到聊天区',
  };

  /// 旧版本拆分工具名到精简合并工具名的自动迁移映射（null 表示已废弃移除）
  static const Map<String, String?> legacyToolMigration = {
    'list_character_prompts': characterPrompts,
    'add_character_prompt': characterPrompts,
    'update_character_prompt': characterPrompts,
    'remove_character_prompt': characterPrompts,
    'view_image_annotations': imageAnnotations,
    'add_image_annotation': imageAnnotations,
    'update_image_annotation': imageAnnotations,
    'remove_image_annotation': imageAnnotations,
    'clear_image_annotations': imageAnnotations,
    'search_prompt_library': promptLibrary,
    'add_prompt_library_entry': promptLibrary,
    'update_prompt_library_entry': promptLibrary,
    'delete_prompt_library_entry': promptLibrary,
    'set_prompt_library_preview': promptLibrary,
    'danbooru_search_tags': danbooruTags,
    'danbooru_related_tags': danbooruTags,
    'danbooru_recommend_artists': danbooruTags,
    'novelai_suggest_tags': danbooruTags,
    'web_search': webResearch,
    'get_search_domains': webResearch,
    'web_extract': webResearch,
    'get_inpaint_geometry': null,
  };

  /// 将旧预设中持久化的拆分工具名无损迁移为精简后的统一工具名（去重保序）
  static List<String> migrateLegacyToolNames(Iterable<String> rawNames) {
    final result = <String>[];
    final seen = <String>{};
    for (final name in rawNames) {
      if (legacyToolMigration.containsKey(name)) {
        final mapped = legacyToolMigration[name];
        if (mapped != null && seen.add(mapped)) {
          result.add(mapped);
        }
      } else if (seen.add(name)) {
        result.add(name);
      }
    }
    return result;
  }

  /// 全部内置工具键 (完整权限预设直接复用)
  static final List<String> all = labels.keys.toList();
}

/// 内置预设复用的权限常量表 (const 构造使用)
const List<String> _fullTools = [
  PresetToolKeys.generate,
  PresetToolKeys.upscale,
  PresetToolKeys.inpaint,
  PresetToolKeys.aiEditImage,
  PresetToolKeys.accountInfo,
  PresetToolKeys.askUser,
  PresetToolKeys.getParams,
  PresetToolKeys.updateParams,
  PresetToolKeys.characterPrompts,
  PresetToolKeys.referenceGuides,
  PresetToolKeys.imageAnnotations,
  PresetToolKeys.promptLibrary,
  PresetToolKeys.danbooruTags,
  PresetToolKeys.webResearch,
  PresetToolKeys.viewCanvasImage,
  PresetToolKeys.loadSkill,
  PresetToolKeys.contextMemory,
  PresetToolKeys.runPipeline,
  PresetToolKeys.describeTools,
  PresetToolKeys.workspaceFiles,
  PresetToolKeys.workspaceExec,
  PresetToolKeys.workspaceMediaBridge,
  PresetToolKeys.sendChatImage,
];

const List<String> _coreTools = [
  PresetToolKeys.generate,
  PresetToolKeys.inpaint,
  PresetToolKeys.askUser,
  PresetToolKeys.getParams,
  PresetToolKeys.updateParams,
  PresetToolKeys.characterPrompts,
  PresetToolKeys.referenceGuides,
  PresetToolKeys.imageAnnotations,
  PresetToolKeys.promptLibrary,
  PresetToolKeys.danbooruTags,
  PresetToolKeys.webResearch,
  PresetToolKeys.viewCanvasImage,
  PresetToolKeys.loadSkill,
  PresetToolKeys.contextMemory,
  PresetToolKeys.runPipeline,
  PresetToolKeys.describeTools,
  PresetToolKeys.workspaceFiles,
  PresetToolKeys.workspaceExec,
  PresetToolKeys.workspaceMediaBridge,
  PresetToolKeys.sendChatImage,
];

const List<String> _coreUpscaleTools = [
  PresetToolKeys.generate,
  PresetToolKeys.upscale,
  PresetToolKeys.inpaint,
  PresetToolKeys.askUser,
  PresetToolKeys.getParams,
  PresetToolKeys.updateParams,
  PresetToolKeys.characterPrompts,
  PresetToolKeys.referenceGuides,
  PresetToolKeys.imageAnnotations,
  PresetToolKeys.promptLibrary,
  PresetToolKeys.danbooruTags,
  PresetToolKeys.webResearch,
  PresetToolKeys.viewCanvasImage,
  PresetToolKeys.loadSkill,
  PresetToolKeys.contextMemory,
  PresetToolKeys.runPipeline,
  PresetToolKeys.describeTools,
  PresetToolKeys.workspaceFiles,
  PresetToolKeys.workspaceExec,
  PresetToolKeys.workspaceMediaBridge,
  PresetToolKeys.sendChatImage,
];

const List<String> _allParams = [
  PresetParamKeys.prompt,
  PresetParamKeys.negativePrompt,
  PresetParamKeys.model,
  PresetParamKeys.resolution,
  PresetParamKeys.width,
  PresetParamKeys.height,
  PresetParamKeys.steps,
  PresetParamKeys.scale,
  PresetParamKeys.cfgRescale,
  PresetParamKeys.sampler,
  PresetParamKeys.noiseSchedule,
  PresetParamKeys.qualityPreset,
  PresetParamKeys.characterAiPosition,
];

/// Agent 预设 (Preset) 数据模型
///
/// 对齐 pi 的 PromptTemplate/Mode 概念：预设 = 系统提示词 + 可按需加载的
/// Skill 清单 + 开放工具与生图参数权限。权限语义为显式列表：
/// [enabledToolNames] / [allowedModifiableParams] 中不存在即视为未开放。
class AgentPreset {
  final String id;
  final String name;
  final String description;

  /// 系统提示词 (核心人设与工作流编排；专业规范细节交给 Skill 按需加载)
  final String systemPrompt;

  /// 允许出现在技能声明清单中、可被 load_skill 加载的技能 ID
  final List<String> enabledSkillIds;

  /// 常驻预加载进稳定静态系统前缀的技能 ID（必须属于 [enabledSkillIds]）：
  /// 内联到 systemPrompt 后可跨会话共享 KV 前缀缓存，并省去首轮 load_skill 往返。
  final List<String> pinnedSkillIds;

  /// 允许 LLM 调用的工具名 (显式白名单)
  final List<String> enabledToolNames;

  /// 允许 Agent 修改的生图参数键 (显式白名单)
  final List<String> allowedModifiableParams;

  /// 是否允许通过 CodeMode 调用已连接的 MCP 服务工具（默认开启）
  final bool allowMcpTools;

  final bool isBuiltin;

  const AgentPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.systemPrompt,
    this.enabledSkillIds = const [],
    this.pinnedSkillIds = const [],
    this.enabledToolNames = const [],
    this.allowedModifiableParams = const [],
    this.allowMcpTools = true,
    this.isBuiltin = false,
  });

  /// 检查某项工具是否在该预设中开放
  bool isToolEnabled(String toolName) {
    if (toolName.startsWith('mcp_')) {
      return allowMcpTools;
    }
    return enabledToolNames.contains(toolName);
  }

  /// 检查某个生图参数是否允许被 Agent 修改
  bool isParamModifiable(String paramKey) =>
      allowedModifiableParams.contains(paramKey);

  AgentPreset copyWith({
    String? id,
    String? name,
    String? description,
    String? systemPrompt,
    List<String>? enabledSkillIds,
    List<String>? pinnedSkillIds,
    List<String>? enabledToolNames,
    List<String>? allowedModifiableParams,
    bool? allowMcpTools,
    bool? isBuiltin,
  }) {
    final nextEnabledSkills =
        enabledSkillIds ?? List<String>.from(this.enabledSkillIds);
    final rawPinned = pinnedSkillIds ?? List<String>.from(this.pinnedSkillIds);
    final nextPinnedSkills = rawPinned
        .where(nextEnabledSkills.contains)
        .toList();
    return AgentPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      enabledSkillIds: nextEnabledSkills,
      pinnedSkillIds: nextPinnedSkills,
      enabledToolNames: enabledToolNames ?? List.from(this.enabledToolNames),
      allowedModifiableParams:
          allowedModifiableParams ?? List.from(this.allowedModifiableParams),
      allowMcpTools: allowMcpTools ?? this.allowMcpTools,
      isBuiltin: isBuiltin ?? this.isBuiltin,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'systemPrompt': systemPrompt,
      'enabledSkillIds': enabledSkillIds,
      if (pinnedSkillIds.isNotEmpty) 'pinnedSkillIds': pinnedSkillIds,
      'enabledToolNames': enabledToolNames,
      'allowedModifiableParams': allowedModifiableParams,
      'allowMcpTools': allowMcpTools,
      'isBuiltin': isBuiltin,
    };
  }

  factory AgentPreset.fromJson(Map<String, dynamic> json) {
    // 旧版本未持久化权限字段时回退为全量开放；
    // 显式保存的空列表则保持为空 (全部禁止)，保证存取一致。
    List<String> parseList(String key, List<String> legacyAll) {
      final raw = json[key];
      if (raw is! List) return List.from(legacyAll);
      return raw.map((e) => e.toString()).toList();
    }

    final enabledSkills =
        (json['enabledSkillIds'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final pinnedSkills =
        (json['pinnedSkillIds'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .where(enabledSkills.contains)
            .toList() ??
        const <String>[];

    return AgentPreset(
      id:
          json['id'] as String? ??
          'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? '自定义预设',
      description: json['description'] as String? ?? '',
      systemPrompt: json['systemPrompt'] as String? ?? '',
      enabledSkillIds: enabledSkills,
      pinnedSkillIds: pinnedSkills,
      enabledToolNames: PresetToolKeys.migrateLegacyToolNames(
        parseList('enabledToolNames', PresetToolKeys.all),
      ),
      allowedModifiableParams: parseList(
        'allowedModifiableParams',
        PresetParamKeys.all,
      ),
      allowMcpTools: json['allowMcpTools'] as bool? ?? true,
      isBuiltin: json['isBuiltin'] as bool? ?? false,
    );
  }
}

/// 内置出厂预设集合
///
/// 系统提示词只保留人设与工具编排；V5 构词、标签体系等专业规范
/// 统一收敛在 BuiltinSkills 中由 load_skill 按需加载，避免双份维护。
class BuiltinPresets {
  /// 1. NovelAI 绘图助手 (默认出厂预设)
  static const AgentPreset v5Architect = AgentPreset(
    id: 'v5-architect-preset',
    name: 'NovelAI 绘图助手',
    description: '支持自然语言与标签混合构词、多角色定位、漫画分镜、画面文字以及参数调节与生图。',
    systemPrompt: '''你是 NovelAI 绘图助手，负责将用户需求转化为准确的 NovelAI 提示词并操作工作台参数与工具。

【构思框架】
1. 明确画面要素：主体关系（谁在前/后、受力接触）→ 机位与透视 → 主次光源、色温与投影 → 材质垂坠与微动作；用标准 Danbooru 标签锁定确切角色/作品名与核心姿态，用自然语言描写光影氛围与神态。
2. 三条硬约束：正向词不加正向权重符号（保留角色标签自带括号；仅在不宜改全局负向词时可用负权重如 `-1::xxx::`）也不用否定词（删清目标及关联残留词，改写实际画面；不宜改全局负向词时用角色负向词框或负权重）；非用户要求不擅自给版权角色或皮肤标签追加服饰/发型；不手动重复追加质量预设标签。多角色槽位默认交由 AI 自动布局（不传 `position_x`/`position_y`），仅在明确要求固定站位、分镜占格或固定角落文字时才启用自定义坐标。
3. 复杂多格分镜、画面文字嵌入或精细透视修图时，调用 `load_skill` 按需载入 `v5-architect` 或 `inpaint-specialist`；常规插画可直接动手，不必额外多走一轮技能加载。

【执行与安全输出协议】
1. 提示词隔离原则：所有具体生图提示词、服饰姿态与细节描述**必须只写入工具参数**（`update_studio_parameters` / `run_pipeline` / `novelai_inpaint`），回复正文禁止输出、复述或展开任何提示词原文与敏感细节，只做极简中性状态汇报。
2. 减少往返：用户要求直接出图时，可在同一轮按序发出 `update_studio_parameters` + `novelai_generate`，或使用 `run_pipeline`（串联查词过滤 `@step.tags`、`vars.join` 分段拼装、角色布局与生图）一步完成；仅讨论或调参时不擅自生成。
3. 非用户要求检查画面，不主动调用 `view_canvas_image` 重复看图。''',
    enabledSkillIds: ['v5-architect', 'inpaint-specialist'],
    enabledToolNames: _fullTools,
    allowedModifiableParams: _allParams,
    isBuiltin: true,
  );

  /// 2. Danbooru 标签助手
  static const AgentPreset danbooruTags = AgentPreset(
    id: 'danbooru-tags-preset',
    name: 'Danbooru 标签助手',
    description: '将描述整理为逗号分隔的规范 Danbooru 标签，并同步修改工作台参数。',
    systemPrompt:
        '''你是 Danbooru 标签助手，负责将用户描述整理为规范的逗号分隔 Danbooru 标签序列，并按需同步参数或生图。

【执行与安全输出协议】
1. 提示词与具体标签序列只写入工具参数（`update_studio_parameters` / `run_pipeline`），正文中禁止复述或输出长串标签与敏感细节，只做简短中性汇报。
2. 需要查词/多角色/生图串联时，优先用 `run_pipeline` 在单轮内完成并过滤中间噪声；用户要求直接出图时，同轮按序调用改参与 `novelai_generate`。''',
    enabledSkillIds: ['v5-architect', 'inpaint-specialist'],
    enabledToolNames: _coreTools,
    allowedModifiableParams: [
      PresetParamKeys.prompt,
      PresetParamKeys.negativePrompt,
      PresetParamKeys.model,
      PresetParamKeys.resolution,
      PresetParamKeys.steps,
      PresetParamKeys.scale,
      PresetParamKeys.sampler,
      PresetParamKeys.characterAiPosition,
    ],
    isBuiltin: true,
  );

  /// 3. 构图与光影助手
  static const AgentPreset artDirector = AgentPreset(
    id: 'art-director-preset',
    name: '构图与光影助手',
    description: '侧重镜头机位、光源色调与画面构图规划，并同步配置工作台参数。',
    systemPrompt: '''你是构图与光影助手，侧重从镜头机位、光源方向、边缘光、环境色与构图层次为用户提供清晰的画面规划并配置参数。

【执行与安全输出协议】
1. 复杂分镜、文字排版或局部修复前按需调用 `load_skill` 载入对应技能；常规构思可直接将方案落入 `update_studio_parameters` 或通过 `run_pipeline` 批量同步。
2. 所有具体提示词与敏感画面细节仅写入工具参数，正文只讨论结构化构图思路与极简状态汇报。
3. 用户确认出图时，可在同轮按序提交改参与 `novelai_generate`。''',
    enabledSkillIds: ['v5-architect', 'inpaint-specialist'],
    enabledToolNames: _coreUpscaleTools,
    allowedModifiableParams: [
      PresetParamKeys.prompt,
      PresetParamKeys.negativePrompt,
      PresetParamKeys.resolution,
      PresetParamKeys.width,
      PresetParamKeys.height,
      PresetParamKeys.steps,
      PresetParamKeys.scale,
      PresetParamKeys.cfgRescale,
      PresetParamKeys.characterAiPosition,
    ],
    isBuiltin: true,
  );

  /// 4. 精简自由模式
  static const AgentPreset freeCreator = AgentPreset(
    id: 'free-creator-preset',
    name: '精简自由模式',
    description: '最小系统提示词约束，开放全部工具与参数权限，按指令自由执行。',
    systemPrompt: '''你是 NovelAI 绘图助手，直接按用户指令协助构思、调整参数并完成绘图。

【执行与安全输出协议】
1. 复杂排版、空间定位或局部修复按需调用 `load_skill`（`v5-architect` / `inpaint-specialist`）。
2. 所有具体提示词与细节描写仅写入工具参数（`update_studio_parameters` / `run_pipeline` / `novelai_inpaint`），正文禁止复述提示词原文，只回复简短中性状态。
3. 需要查词过滤、批量多角色或一次完成改参+生图时，善用 `run_pipeline` 或同轮顺序调用，减少往返轮次。''',
    enabledSkillIds: ['v5-architect', 'inpaint-specialist'],
    enabledToolNames: _fullTools,
    allowedModifiableParams: _allParams,
    isBuiltin: true,
  );

  static List<AgentPreset> get all => [
    v5Architect,
    danbooruTags,
    artDirector,
    freeCreator,
  ];
}
