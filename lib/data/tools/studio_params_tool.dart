import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/services/anlas_calculator.dart';
import 'package:novelai_harness/data/tools/character_prompt_tools.dart'
    show buildCharacterPromptsReport;
import 'package:novelai_harness/data/tools/reference_guide_tools.dart'
    show buildReferenceGuidesReport;

/// 回调类型：更新生图参数
typedef OnStudioParamsUpdate = void Function(NaiGenerationParams newParams);

/// 回调类型：获取当前生图参数
typedef CurrentParamsGetter = NaiGenerationParams Function();

/// 当前生图后端实际消费的正负提示词。
typedef StudioEffectivePrompts = ({
  String backend,
  String prompt,
  String negativePrompt,
});

/// 按当次参数快照解析当前后端的实际发送串。
typedef StudioEffectivePromptsResolver =
    StudioEffectivePrompts Function(NaiGenerationParams params);

/// 回调类型：检查参数是否允许修改
typedef ParamPermissionChecker = bool Function(String paramKey);

/// `update_studio_parameters` 对外公开的精确模型 ID。
///
/// 数据模型还包含其他模型，但本工具只接受 schema 公开的值，
/// 避免 [NaiModel.fromId] 的宽松回退将未知值静默替换为另一模型。
const _studioModelIds = <String>[
  'nai-diffusion-5-full',
  'nai-diffusion-5-curated',
  'nai-diffusion-4-5-full',
  'nai-diffusion-4-5-curated',
  'nai-diffusion-4-full',
  'nai-diffusion-3',
];

/// 写进 Agent 工具结果前处理一段参数文本。开关关闭时保留原文，包括空白。
String _agentVisibleParamText(NaiGenerationParams params, String text) {
  final shown = params.textForAgent(text);
  return shown.isEmpty ? '(空)' : shown;
}

/// 压缩全量参数报表中的长提示词重复：
/// 短提示词 (<= 120 字符) 原样双出以兼顾直观阅读；
/// 长提示词若最终串与原始串一致或仅自动附加了前后缀，则只报告差异，
/// 避免单次 get_studio_parameters 工具结果把数千字符重复发送两遍。
String _formatCompactEffectivePromptLine({
  required String label,
  required String rawText,
  required String effectiveText,
}) {
  if (rawText == '(空)' || rawText.length <= 120) {
    return '• 最终$label: $effectiveText';
  }
  if (effectiveText == rawText) {
    return '• 最终$label: (与原始$label一致，已省略重复输出)';
  }
  final rawIdx = effectiveText.indexOf(rawText);
  if (rawIdx >= 0) {
    final prefix = effectiveText.substring(0, rawIdx).trim();
    final suffix = effectiveText.substring(rawIdx + rawText.length).trim();
    final parts = <String>[
      if (prefix.isNotEmpty) '前缀 "$prefix"',
      if (suffix.isNotEmpty) '后缀 "$suffix"',
    ];
    if (parts.isEmpty) {
      return '• 最终$label: (与原始$label一致，已省略重复输出)';
    }
    return '• 最终$label: (在原始$label基础上自动附加 ${parts.join('、')})';
  }
  return '• 最终$label: $effectiveText';
}

/// 按当前生图后端返回与请求路径一致的实际提示词。
StudioEffectivePrompts resolveStudioEffectivePrompts(
  NaiGenerationParams params, {
  required bool isComfyUi,
}) => isComfyUi
    ? (
        backend: 'ComfyUI',
        prompt: params.finalPrompt,
        negativePrompt: params.negativePrompt.trim(),
      )
    : (
        backend: 'NovelAI',
        prompt: params.effectivePrompt,
        negativePrompt: params.requestNegativePrompt,
      );

/// 构建点数预估状态文本 (Opus 免费/精确预估，供报表与单键查询共用)
String buildCostEstimateStatus(NaiGenerationParams params) {
  if (params.isOpusFree) {
    final plainCost = AnlasCalculator.estimateGenerationCost(
      params: params,
      isOpus: false,
    );
    return '符合 Opus 免费区间 (0 Anlas；无订阅 $plainCost Anlas)';
  }
  final cost = AnlasCalculator.estimateGenerationCost(
    params: params,
    isOpus: true,
  );
  if (cost < 0) return '超出计费上限 (无法估算)';
  return '超出免费区间 (预计 $cost Anlas)';
}

/// 格式化收藏与近期分辨率报表 (供 get_studio_parameters 按需读取，避免写入系统提示词击穿 Prompt Cache)
String buildFavoriteResolutionsReport({
  required List<ResolutionEntry> favorites,
  required List<ResolutionEntry> recents,
}) {
  final buffer = StringBuffer();
  if (favorites.isEmpty) {
    buffer.writeln('• 收藏分辨率: (暂无)');
  } else {
    buffer.writeln('• 收藏分辨率 (${favorites.length} 项):');
    for (final entry in favorites) {
      final name = entry.label.isNotEmpty ? '${entry.label} · ' : '';
      final opusText = entry.isOpusFree ? 'Opus 免费' : '需点数';
      buffer.writeln(
        '  - $name${entry.width}x${entry.height} '
        '(${ResolutionMath.formatAspectAndMp(entry.width, entry.height)} · $opusText · 使用 ${entry.useCount} 次)',
      );
    }
  }
  final favKeys = {for (final f in favorites) f.key};
  final nonFavRecents = recents.where((r) => !favKeys.contains(r.key)).toList();
  if (nonFavRecents.isNotEmpty) {
    buffer.writeln('• 近期常用分辨率 (${nonFavRecents.length} 项):');
    for (final entry in nonFavRecents.take(6)) {
      final opusText = entry.isOpusFree ? 'Opus 免费' : '需点数';
      buffer.writeln(
        '  - ${entry.width}x${entry.height} '
        '(${ResolutionMath.formatAspectAndMp(entry.width, entry.height)} · $opusText · 使用 ${entry.useCount} 次)',
      );
    }
  }
  return buffer.toString().trimRight();
}

/// 构建工作台全部生图参数的可读报表 (get_studio_parameters 工具与 /params 指令共用)
String buildStudioParamsReport(
  NaiGenerationParams params, {
  String title = '工作台全部生图参数：',
  StudioEffectivePrompts? effectivePrompts,
  List<ResolutionEntry> favoriteResolutions = const [],
  List<ResolutionEntry> recentResolutions = const [],
}) {
  final effective =
      effectivePrompts ??
      resolveStudioEffectivePrompts(params, isComfyUi: false);
  final costStatus = buildCostEstimateStatus(params);
  final rawPositive = _agentVisibleParamText(params, params.prompt);
  final effectivePositive = _agentVisibleParamText(params, effective.prompt);
  final rawNegative = _agentVisibleParamText(params, params.negativePrompt);
  final effectiveNegative = _agentVisibleParamText(
    params,
    effective.negativePrompt,
  );
  final lines = <String>[
    '• 原始正向提示词: $rawPositive',
    _formatCompactEffectivePromptLine(
      label: '正向提示词',
      rawText: rawPositive,
      effectiveText: effectivePositive,
    ),
    '• 原始负向提示词: $rawNegative',
    _formatCompactEffectivePromptLine(
      label: '负向提示词',
      rawText: rawNegative,
      effectiveText: effectiveNegative,
    ),
    '• 实际生图后端: ${effective.backend}',
    '• 绘图模型: ${params.model.label} (${params.apiModelId})',
    if (params.supportsEffort) '• 算力: ${params.isMediumEffort ? '节约' : '通常'}',
    '• 画面尺寸: ${params.width}x${params.height} '
        '(${ResolutionMath.formatAspectAndMp(params.width, params.height)})',
    '• 采样步数: ${params.effectiveSteps} 步',
    '• CFG 强度: ${params.scale} (Rescale: ${params.effectiveCfgRescale})',
    '• 采样算法: ${params.effectiveSampler.label} (${params.effectiveSampler.id})',
    '• 噪声调度: ${params.noiseSchedule.label} (${params.noiseSchedule.id})',
    '• 质量标签: ${params.qualityToggle ? params.qualityPreset : 'Off'}',
    '• 质量开关: ${params.qualityToggle ? '开启' : '关闭'} '
        '(quality_toggle: ${params.qualityToggle})',
    params.isMediumEffort
        ? '• UC 预设: Heavy（节约档固定）'
        : '• UC 预设: ${params.ucPresetKey}',
    '• 角色位置模式: '
        '${params.characterAiPosition ? 'AI 自动布局' : '自定义定位'} '
        '(character_ai_position: ${params.characterAiPosition})',
    '• 随机种子: ${params.seed == -1 ? '随机 (-1)' : params.seed}',
    '• 点数预估: $costStatus',
  ];
  final characterReport = buildCharacterPromptsReport(
    params.characterPrompts,
    aiPosition: params.characterAiPosition,
    sanitizeText: params.textForAgent,
  );
  var report = '$title\n${lines.join('\n')}';
  report += '\n\n角色提示词详情：\n$characterReport';
  if (params.preciseReferences.isNotEmpty ||
      params.vibeReferences.isNotEmpty ||
      params.img2imgReference != null) {
    report += '\n\n参考引导状态：\n${buildReferenceGuidesReport(params)}';
  }
  if (favoriteResolutions.isNotEmpty || recentResolutions.isNotEmpty) {
    report +=
        '\n\n收藏与近期分辨率：\n'
        '${buildFavoriteResolutionsReport(favorites: favoriteResolutions, recents: recentResolutions)}';
  }
  return report;
}

/// 工作台当前生图参数读取工具 (按需查询指定参数或查看全部)
class NovelAiGetStudioParamsTool extends AgentTool {
  final CurrentParamsGetter getCurrentParams;
  final StudioEffectivePromptsResolver? resolveEffectivePrompts;
  final List<ResolutionEntry> Function()? getFavoriteResolutions;
  final List<ResolutionEntry> Function()? getRecentResolutions;

  NovelAiGetStudioParamsTool({
    required this.getCurrentParams,
    this.resolveEffectivePrompts,
    this.getFavoriteResolutions,
    this.getRecentResolutions,
  }) : super(
         name: 'get_studio_parameters',
         label: '读取参数',
         description:
             '按需读取工作台当前生效的生图参数（含用户收藏与近期分辨率）。可传入 keys 参数指定要查看的一个或多个参数字段；未指定 keys 或包含 "all" 时返回全部参数。',
         parameters: const {
           'type': 'object',
           'properties': {
             'keys': {
               'type': 'array',
               'items': {
                 'type': 'string',
                 'enum': [
                   'prompt',
                   'negative_prompt',
                   'model',
                   'resolution',
                   'favorite_resolutions',
                   'width',
                   'height',
                   'steps',
                   'scale',
                   'cfg_rescale',
                   'sampler',
                   'noise_schedule',
                   'quality_preset',
                   'quality_toggle',
                   'uc_preset',
                   'effective_prompt',
                   'effective_negative_prompt',
                   'generation_backend',
                   'character_ai_position',
                   'seed',
                   'opus_free_status',
                   'references',
                   'all',
                 ],
               },
               'description':
                   '要查询的参数键名列表（支持多选，如 ["prompt", "steps", "favorite_resolutions"]；留空或包含 "all" 则返回全部）',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final params = getCurrentParams();
    final effective =
        resolveEffectivePrompts?.call(params) ??
        resolveStudioEffectivePrompts(params, isComfyUi: false);
    final rawKeys = args['keys'];
    List<String> requestedKeys = [];
    if (rawKeys is List) {
      requestedKeys = rawKeys
          .map((e) => e.toString().toLowerCase().trim())
          .toList();
    }

    final queryAll = requestedKeys.isEmpty || requestedKeys.contains('all');

    if (queryAll) {
      return ToolResult(
        toolCallId: toolCallId,
        content: buildStudioParamsReport(
          params,
          effectivePrompts: effective,
          favoriteResolutions: getFavoriteResolutions?.call() ?? const [],
          recentResolutions: getRecentResolutions?.call() ?? const [],
        ),
      );
    }

    final lines = _collectRequestedParamLines(params, effective, requestedKeys);

    if (lines.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '未匹配到指定的参数名称: ${requestedKeys.join(', ')}。支持的键名: prompt, negative_prompt, effective_prompt, effective_negative_prompt, generation_backend, uc_preset, quality_preset, quality_toggle, character_ai_position, model, resolution, steps, scale, sampler, seed, opus_free_status 等。',
      );
    }

    return ToolResult(
      toolCallId: toolCallId,
      content: '工作台查询参数：\n${lines.join('\n')}',
    );
  }

  List<String> _collectRequestedParamLines(
    NaiGenerationParams params,
    StudioEffectivePrompts effective,
    List<String> requestedKeys,
  ) {
    final lines = <String>[];
    _appendPromptParamLines(lines, params, effective, requestedKeys);
    _appendSamplingParamLines(lines, params, requestedKeys);
    _appendMetaParamLines(lines, params, requestedKeys);
    return lines;
  }

  void _appendPromptParamLines(
    List<String> lines,
    NaiGenerationParams params,
    StudioEffectivePrompts effective,
    List<String> requestedKeys,
  ) {
    if (requestedKeys.contains('prompt')) {
      lines.add('• 原始正向提示词: ${_agentVisibleParamText(params, params.prompt)}');
    }
    if (requestedKeys.contains('negative_prompt')) {
      lines.add(
        '• 原始负向提示词: ${_agentVisibleParamText(params, params.negativePrompt)}',
      );
    }
    if (requestedKeys.contains('effective_prompt')) {
      lines.add(
        '• 最终正向提示词: ${_agentVisibleParamText(params, effective.prompt)}',
      );
    }
    if (requestedKeys.contains('effective_negative_prompt')) {
      lines.add(
        '• 最终负向提示词: ${_agentVisibleParamText(params, effective.negativePrompt)}',
      );
    }
    if (requestedKeys.contains('generation_backend')) {
      lines.add('• 实际生图后端: ${effective.backend}');
    }
  }

  void _appendSamplingParamLines(
    List<String> lines,
    NaiGenerationParams params,
    List<String> requestedKeys,
  ) {
    if (requestedKeys.contains('model')) {
      lines.add('• 绘图模型: ${params.model.label} (${params.apiModelId})');
      if (params.supportsEffort) {
        lines.add('• 算力: ${params.isMediumEffort ? '节约' : '通常'}');
      }
    }
    if (requestedKeys.contains('resolution')) {
      lines.add(
        '• 画面尺寸: ${params.width}x${params.height} '
        '(${ResolutionMath.formatAspectAndMp(params.width, params.height)})',
      );
    } else {
      if (requestedKeys.contains('width')) {
        lines.add('• 宽度: ${params.width}');
      }
      if (requestedKeys.contains('height')) {
        lines.add('• 高度: ${params.height}');
      }
    }
    if (requestedKeys.contains('favorite_resolutions')) {
      lines.add(
        buildFavoriteResolutionsReport(
          favorites: getFavoriteResolutions?.call() ?? const [],
          recents: getRecentResolutions?.call() ?? const [],
        ),
      );
    }
    if (requestedKeys.contains('steps')) {
      lines.add('• 采样步数: ${params.effectiveSteps} 步');
    }
    if (requestedKeys.contains('scale')) {
      lines.add('• CFG 强度: ${params.scale}');
    }
    if (requestedKeys.contains('cfg_rescale')) {
      lines.add('• CFG Rescale: ${params.effectiveCfgRescale}');
    }
    if (requestedKeys.contains('sampler')) {
      lines.add(
        '• 采样算法: ${params.effectiveSampler.label} (${params.effectiveSampler.id})',
      );
    }
    if (requestedKeys.contains('noise_schedule')) {
      lines.add(
        '• 噪声调度: ${params.noiseSchedule.label} (${params.noiseSchedule.id})',
      );
    }
  }

  void _appendMetaParamLines(
    List<String> lines,
    NaiGenerationParams params,
    List<String> requestedKeys,
  ) {
    if (requestedKeys.contains('quality_preset')) {
      lines.add(
        '• 质量标签: ${params.qualityToggle ? params.qualityPreset : 'Off'}',
      );
    }
    if (requestedKeys.contains('quality_toggle')) {
      lines.add(
        '• 质量开关: ${params.qualityToggle ? '开启' : '关闭'} '
        '(quality_toggle: ${params.qualityToggle})',
      );
    }
    if (requestedKeys.contains('uc_preset')) {
      lines.add(
        params.isMediumEffort
            ? '• UC 预设: Heavy（节约档固定）'
            : '• UC 预设: ${params.ucPresetKey}',
      );
    }
    if (requestedKeys.contains('character_ai_position')) {
      lines.add(
        '• 角色位置模式: '
        '${params.characterAiPosition ? 'AI 自动布局' : '自定义定位'} '
        '(character_ai_position: ${params.characterAiPosition})',
      );
    }
    if (requestedKeys.contains('seed')) {
      lines.add('• 随机种子: ${params.seed == -1 ? '随机 (-1)' : params.seed}');
    }
    if (requestedKeys.contains('opus_free_status')) {
      lines.add('• 点数预估: ${buildCostEstimateStatus(params)}');
    }
    if (requestedKeys.contains('references')) {
      lines.add('• 参考引导:\n${buildReferenceGuidesReport(params)}');
    }
  }
}

/// 工作台生图参数修改工具 (修改生图参数要真正修改 UI 上的参数)
class NovelAiUpdateParamsTool extends AgentTool {
  final CurrentParamsGetter getCurrentParams;
  final OnStudioParamsUpdate onUpdateParams;
  final ParamPermissionChecker? permissionChecker;
  final bool Function()? getDefaultOpusFreeMode;
  final List<ResolutionEntry> Function()? getFavoriteResolutions;
  final Future<ResolutionEntry> Function({
    required int width,
    required int height,
    String? label,
  })?
  onUpsertFavoriteResolution;
  final Future<bool> Function(int width, int height)?
  onRemoveFavoriteResolution;
  final Future<void> Function(int width, int height)? onRecordRecentResolution;

  NovelAiUpdateParamsTool({
    required this.getCurrentParams,
    required this.onUpdateParams,
    this.permissionChecker,
    this.getDefaultOpusFreeMode,
    this.getFavoriteResolutions,
    this.onUpsertFavoriteResolution,
    this.onRemoveFavoriteResolution,
    this.onRecordRecentResolution,
  }) : super(
         name: 'update_studio_parameters',
         label: '修改参数',
         executionMode: ToolExecutionMode.sequential,
         description:
             '增量修改工作台生图参数并实时同步 UI；支持按比例/总像素量求解 64 对齐分辨率及管理收藏分辨率。只需传入要改的字段，未传字段保持不变。',
         parameters: {
           'type': 'object',
           'properties': {
             'prompt': {'type': 'string', 'description': '正向提示词描述'},
             'negative_prompt': {
               'type': 'string',
               'description': '负向提示词 (排除的内容)',
             },
             'model': {
               'type': 'string',
               'enum': _studioModelIds,
               'description': '生图模型 ID',
             },
             'resolution_preset': {
               'type': 'string',
               'enum': [
                 'portrait',
                 'landscape',
                 'square',
                 'wallpaper',
                 'portrait_large',
                 'landscape_large',
               ],
               'description':
                   '分辨率预设：portrait(832x1216), landscape(1216x832), square(1024x1024), wallpaper(1920x1088)',
             },
             'aspect_ratio': {
               'type': 'string',
               'description':
                   '目标宽高比，如 "16:9", "3:4", "2:3", "9:16" 或小数；按 megapixels 自动求解最贴近的 64 对齐尺寸',
             },
             'megapixels': {
               'type': 'number',
               'description':
                   '目标总像素量（单位 MP，如 1.0, 1.5, 2.0）；省略时沿用当前总像素或 Opus 免费上限',
             },
             'keep_opus_free': {
               'type': 'boolean',
               'description':
                   '按比例求解分辨率时是否锁定在 Opus 免费像素上限内 (≤ 1.05MP)；省略时跟随全局设置',
             },
             'favorite_resolution': {
               'type': 'object',
               'description': '使用、添加或移除用户收藏分辨率',
               'properties': {
                 'action': {
                   'type': 'string',
                   'enum': ['use', 'add', 'remove'],
                   'description': 'use=切换到匹配收藏；add=收藏指定或当前尺寸；remove=移除匹配收藏',
                 },
                 'label': {'type': 'string', 'description': '收藏备注名，如 "手机壁纸"'},
                 'width': {'type': 'integer', 'description': '可选宽度 (64 对齐)'},
                 'height': {'type': 'integer', 'description': '可选高度 (64 对齐)'},
               },
               'required': ['action'],
             },
             'width': {
               'type': 'integer',
               'description': '自定义宽度 (自动64对齐，如 832, 1024, 1216)',
             },
             'height': {
               'type': 'integer',
               'description': '自定义高度 (自动64对齐，如 1216, 832, 1024)',
             },
             'steps': {
               'type': 'integer',
               'description': '采样步数 (1~50，Opus 免费生图上限为 28)',
             },
             'scale': {
               'type': 'number',
               'description': 'CFG 提示词引导强度 (1.0~20.0，默认5.0)',
             },
             'cfg_rescale': {
               'type': 'number',
               'description': 'CFG Rescale 抗过曝修正 (0.0~1.0)',
             },
             'sampler': {
               'type': 'string',
               'enum': [
                 'k_euler',
                 'k_euler_ancestral',
                 'k_dpmpp_2m',
                 'k_dpmpp_sde',
               ],
               'description': '采样算法',
             },
             'noise_schedule': {
               'type': 'string',
               'enum': ['karras', 'exponential', 'polyexponential', 'native'],
               'description': '噪声调度算法',
             },
             'quality_preset': {
               'type': 'string',
               'enum': ['Standard', 'Light', 'None', 'Off'],
               'description': '质量标签预设：选择档位时启用，None 或 Off 关闭追加',
             },
             'character_ai_position': {
               'type': 'boolean',
               'description':
                   '全局角色位置模式：默认推荐 true = AI 自动布局 (AI\'s Choice，不发送位置参数，构图更自然)；仅在用户明确要求固定站位、分镜占格或角落文字时才设为 false = 自定义定位',
             },
           },
         },
       );

  bool _isAllowed(String key) {
    final checker = permissionChecker;
    if (checker == null) return true;
    return checker(key);
  }

  ToolResult? _validateRequestedModel(
    String toolCallId,
    Map<String, dynamic> args,
  ) {
    // 执行器也要强制 schema 白名单，不依赖模型侧的参数校验。
    // 在应用任何其他字段前失败，避免无效模型与合法字段混合时部分写入。
    if (!args.containsKey('model') || !_isAllowed(PresetParamKeys.model)) {
      return null;
    }
    final requestedModel = args['model'];
    if (requestedModel is! String ||
        !_studioModelIds.contains(requestedModel)) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：未知模型 ID：${requestedModel ?? '(null)'}。支持的 ID：${_studioModelIds.join(', ')}。',
      );
    }
    return null;
  }

  ({
    NaiGenerationParams params,
    List<String> updatedEntries,
    List<String> blockedEntries,
    String? validationError,
    bool resolutionChanged,
  })
  _applyParamUpdates(NaiGenerationParams current, Map<String, dynamic> args) {
    final draft = _StudioParamUpdateDraft.fromParams(current);

    final mediumV5Locked = _applyPromptAndModelUpdates(draft, current, args);
    final validationError = _applyResolutionUpdates(draft, args);
    if (validationError != null) {
      return (
        params: current,
        updatedEntries: const [],
        blockedEntries: const [],
        validationError: validationError,
        resolutionChanged: false,
      );
    }
    _applySamplingUpdates(draft, args, mediumV5Locked: mediumV5Locked);
    _applyQualityAndCharacterUpdates(draft, args);

    final nextParams = draft.toParams(current);
    final resolutionChanged =
        nextParams.width != current.width ||
        nextParams.height != current.height;
    return (
      params: nextParams,
      updatedEntries: draft.updatedEntries,
      blockedEntries: draft.blockedEntries,
      validationError: null,
      resolutionChanged: resolutionChanged,
    );
  }

  bool _applyPromptAndModelUpdates(
    _StudioParamUpdateDraft draft,
    NaiGenerationParams current,
    Map<String, dynamic> args,
  ) {
    // 1. 正向提示词
    if (args.containsKey('prompt')) {
      if (_isAllowed(PresetParamKeys.prompt)) {
        draft.prompt = parseOptionalStringArg(args['prompt']) ?? '';
        draft.updatedEntries.add('正向提示词: 已更新');
      } else {
        draft.blockedEntries.add('正向提示词');
      }
    }

    // 2. 模型 (先于 negative_prompt 校验，避免同次调用切换模型时仍被旧模型锁定拦截)
    if (args.containsKey('model')) {
      if (_isAllowed(PresetParamKeys.model)) {
        final modelStr = parseOptionalStringArg(args['model']);
        if (modelStr != null) {
          draft.model = NaiModel.values.firstWhere(
            (candidate) => candidate.id == modelStr,
          );
          draft.updatedEntries.add('模型: ${draft.model.label}');
        }
      } else {
        draft.blockedEntries.add('生图模型');
      }
    }

    final mediumV5Locked =
        current.isMediumEffort && draft.model == NaiModel.v5Full;

    // 3. 负向提示词
    if (args.containsKey('negative_prompt')) {
      if (mediumV5Locked) {
        draft.blockedEntries.add('负向提示词（节约档锁定排除词）');
      } else if (_isAllowed(PresetParamKeys.negativePrompt)) {
        draft.negativePrompt =
            parseOptionalStringArg(args['negative_prompt']) ?? '';
        draft.updatedEntries.add('负向提示词: 已更新');
      } else {
        draft.blockedEntries.add('负向提示词');
      }
    }

    return mediumV5Locked;
  }

  String? _applyResolutionUpdates(
    _StudioParamUpdateDraft draft,
    Map<String, dynamic> args,
  ) {
    // 4. 分辨率 / 比例总像素 / 宽高
    final rawFav = args['favorite_resolution'];
    if (rawFav is Map) {
      final action = parseOptionalStringArg(rawFav['action'])?.toLowerCase();
      if (action == 'use') {
        final canModifyResolution =
            _isAllowed(PresetParamKeys.resolution) ||
            (_isAllowed(PresetParamKeys.width) &&
                _isAllowed(PresetParamKeys.height));
        if (!canModifyResolution) {
          draft.blockedEntries.add('分辨率');
          return null;
        }
        final favorites = getFavoriteResolutions?.call() ?? const [];
        final label = parseOptionalStringArg(rawFav['label']);
        final reqW = parseNullableIntArg(rawFav['width']);
        final reqH = parseNullableIntArg(rawFav['height']);
        final matched = _matchFavoriteEntry(
          favorites,
          label: label,
          width: reqW,
          height: reqH,
        );
        if (matched == null) {
          final available = favorites.isEmpty
              ? '当前无收藏分辨率'
              : favorites
                    .map(
                      (e) => e.label.isNotEmpty
                          ? '${e.label}(${e.width}x${e.height})'
                          : '${e.width}x${e.height}',
                    )
                    .join('、');
          return '错误：未找到匹配的收藏分辨率（可用：$available）。';
        }
        draft.width = matched.width;
        draft.height = matched.height;
        final labelPrefix = matched.label.isNotEmpty
            ? '${matched.label} · '
            : '';
        final opusText = matched.isOpusFree ? 'Opus 免费' : '需点数';
        draft.updatedEntries.add(
          '收藏分辨率: $labelPrefix${matched.width}x${matched.height} '
          '(${ResolutionMath.formatAspectAndMp(matched.width, matched.height)} · $opusText)',
        );
        return null;
      }
    }

    if (args.containsKey('resolution_preset')) {
      if (_isAllowed(PresetParamKeys.resolution)) {
        final presetStr = parseOptionalStringArg(args['resolution_preset']);
        if (presetStr != null) {
          final preset = ResolutionPreset.fromKey(presetStr);
          draft.width = preset.width;
          draft.height = preset.height;
          draft.updatedEntries.add(
            '分辨率预设: ${preset.label} (${draft.width}x${draft.height})',
          );
        }
      } else {
        draft.blockedEntries.add('分辨率预设');
      }
      return null;
    }

    final hasAspectRatio = args.containsKey('aspect_ratio');
    final hasMegapixels = args.containsKey('megapixels');
    if (hasAspectRatio || hasMegapixels) {
      final canModifyResolution =
          _isAllowed(PresetParamKeys.resolution) ||
          (_isAllowed(PresetParamKeys.width) &&
              _isAllowed(PresetParamKeys.height));
      if (!canModifyResolution) {
        draft.blockedEntries.add('分辨率');
        return null;
      }

      double ratio = draft.width / draft.height;
      if (hasAspectRatio) {
        final rawRatio = parseOptionalStringArg(args['aspect_ratio']);
        final parsedRatio = rawRatio == null
            ? null
            : ResolutionMath.parseAspectRatio(rawRatio);
        if (parsedRatio == null) {
          return '错误：无法解析宽高比 aspect_ratio="$rawRatio"，请传入如 "16:9"、"3:4" 或正数小数。';
        }
        ratio = parsedRatio;
      }

      final keepOpusFree =
          parseNullableBoolArg(args['keep_opus_free']) ??
          getDefaultOpusFreeMode?.call() ??
          false;

      double targetMp;
      if (hasMegapixels) {
        final parsedMp = parseNullableDoubleArg(args['megapixels']);
        if (parsedMp == null || !parsedMp.isFinite || parsedMp <= 0) {
          return '错误：无效的总像素量 megapixels="${args['megapixels']}"，请传入大于 0 的数字（单位 MP）。';
        }
        targetMp = parsedMp;
      } else {
        final currentMp = (draft.width * draft.height) / 1000000.0;
        targetMp = keepOpusFree
            ? (currentMp > ResolutionMath.opusFreeMaxPixels / 1000000.0
                  ? ResolutionMath.opusFreeMaxPixels / 1000000.0
                  : currentMp)
            : currentMp;
      }

      final solved = ResolutionMath.solve(
        aspectRatio: ratio,
        targetMegapixels: targetMp,
        clampToOpusFree: keepOpusFree,
      );
      draft.width = solved.width;
      draft.height = solved.height;
      final isFree =
          solved.width * solved.height <= ResolutionMath.opusFreeMaxPixels;
      draft.updatedEntries.add(
        '画面尺寸: ${solved.width}x${solved.height} '
        '(${ResolutionMath.formatAspectAndMp(solved.width, solved.height)} · '
        '${isFree ? 'Opus 免费' : '需点数'})',
      );
      return null;
    }

    if (args.containsKey('width')) {
      if (_isAllowed(PresetParamKeys.width)) {
        final w = parseNullableIntArg(args['width']);
        if (w != null) {
          draft.width = ((w ~/ 64) * 64).clamp(64, 2048);
          draft.updatedEntries.add('宽度: ${draft.width}');
        }
      } else {
        draft.blockedEntries.add('宽度');
      }
    }
    if (args.containsKey('height')) {
      if (_isAllowed(PresetParamKeys.height)) {
        final h = parseNullableIntArg(args['height']);
        if (h != null) {
          draft.height = ((h ~/ 64) * 64).clamp(64, 2048);
          draft.updatedEntries.add('高度: ${draft.height}');
        }
      } else {
        draft.blockedEntries.add('高度');
      }
    }
    return null;
  }

  ResolutionEntry? _matchFavoriteEntry(
    List<ResolutionEntry> favorites, {
    String? label,
    int? width,
    int? height,
  }) {
    final trimmed = label?.trim().toLowerCase() ?? '';
    if (trimmed.isNotEmpty) {
      for (final item in favorites) {
        if (item.label.trim().toLowerCase() == trimmed) return item;
      }
      for (final item in favorites) {
        if (item.label.trim().toLowerCase().contains(trimmed) ||
            item.key.toLowerCase() == trimmed) {
          return item;
        }
      }
    }
    if (width != null && height != null && width > 0 && height > 0) {
      final w = ResolutionMath.snapTo64(width);
      final h = ResolutionMath.snapTo64(height);
      for (final item in favorites) {
        if (item.width == w && item.height == h) return item;
      }
    }
    return null;
  }

  void _applySamplingUpdates(
    _StudioParamUpdateDraft draft,
    Map<String, dynamic> args, {
    required bool mediumV5Locked,
  }) {
    // 5. 步数
    if (args.containsKey('steps')) {
      if (mediumV5Locked) {
        draft.blockedEntries.add('采样步数（节约档锁定为 14）');
      } else if (_isAllowed(PresetParamKeys.steps)) {
        final s = parseNullableIntArg(args['steps']);
        if (s != null) {
          draft.steps = s.clamp(1, 50);
          draft.updatedEntries.add('步数: ${draft.steps}');
        }
      } else {
        draft.blockedEntries.add('采样步数');
      }
    }

    // 6. CFG Scale
    if (args.containsKey('scale')) {
      if (_isAllowed(PresetParamKeys.scale)) {
        final sc = parseNullableDoubleArg(args['scale']);
        if (sc != null) {
          draft.scale = sc.clamp(1.0, 20.0);
          draft.updatedEntries.add('CFG Scale: ${draft.scale}');
        }
      } else {
        draft.blockedEntries.add('CFG Scale');
      }
    }

    // 7. CFG Rescale
    if (args.containsKey('cfg_rescale')) {
      if (mediumV5Locked) {
        draft.blockedEntries.add('CFG Rescale（节约档不可用）');
      } else if (_isAllowed(PresetParamKeys.cfgRescale)) {
        final cr = parseNullableDoubleArg(args['cfg_rescale']);
        if (cr != null) {
          draft.cfgRescale = cr.clamp(0.0, 1.0);
          draft.updatedEntries.add('CFG Rescale: ${draft.cfgRescale}');
        }
      } else {
        draft.blockedEntries.add('CFG Rescale');
      }
    }

    // 8. 采样器
    if (args.containsKey('sampler')) {
      if (mediumV5Locked) {
        draft.blockedEntries.add('采样器（节约档锁定为 Euler Ancestral）');
      } else if (_isAllowed(PresetParamKeys.sampler)) {
        final samplerStr = parseOptionalStringArg(args['sampler']);
        if (samplerStr != null) {
          draft.sampler = NaiSampler.fromId(samplerStr);
          draft.updatedEntries.add('采样器: ${draft.sampler.label}');
        }
      } else {
        draft.blockedEntries.add('采样器');
      }
    }

    // 9. 噪声调度
    if (args.containsKey('noise_schedule')) {
      if (_isAllowed(PresetParamKeys.noiseSchedule)) {
        final nsStr = parseOptionalStringArg(args['noise_schedule']);
        if (nsStr != null) {
          draft.noiseSchedule = NoiseSchedule.fromId(nsStr);
          draft.updatedEntries.add('噪声调度: ${draft.noiseSchedule.label}');
        }
      } else {
        draft.blockedEntries.add('噪声调度');
      }
    }
  }

  void _applyQualityAndCharacterUpdates(
    _StudioParamUpdateDraft draft,
    Map<String, dynamic> args,
  ) {
    // 10. 质量预设
    if (args.containsKey('quality_preset')) {
      if (_isAllowed(PresetParamKeys.qualityPreset)) {
        final qpStr = parseOptionalStringArg(args['quality_preset']);
        if (qpStr != null) {
          // 关闭同时影响追加词串与请求元数据，不把 Off 当作未知档位。
          draft.qualityToggle = qpStr != 'Off' && qpStr != 'None';
          if (draft.qualityToggle) {
            // 旧工具曾公开 Heavy；质量词中该值原本按 Standard 处理。
            draft.qualityPreset = qpStr == 'Heavy' ? 'Standard' : qpStr;
          }
          draft.updatedEntries.add(
            '质量预设: ${draft.qualityToggle ? draft.qualityPreset : 'Off'}',
          );
        }
      } else {
        draft.blockedEntries.add('质量预设');
      }
    }

    // 11. 全局角色位置模式
    if (args.containsKey('character_ai_position')) {
      if (_isAllowed(PresetParamKeys.characterAiPosition)) {
        final cap = parseNullableBoolArg(args['character_ai_position']);
        if (cap != null) {
          draft.characterAiPosition = cap;
          draft.updatedEntries.add('角色定位模式: ${cap ? 'AI 自动布局' : '自定义定位'}');
        }
      } else {
        draft.blockedEntries.add('角色定位模式');
      }
    }
  }

  ToolResult _formatUpdateSummary(
    String toolCallId,
    List<String> updatedEntries,
    List<String> blockedEntries,
  ) {
    final buffer = StringBuffer();
    buffer.writeln('已成功同步修改工作台 UI 生图参数：');
    for (final item in updatedEntries) {
      buffer.writeln('• $item');
    }
    if (blockedEntries.isNotEmpty) {
      buffer.writeln('未修改（权限受限）：');
      for (final item in blockedEntries) {
        buffer.writeln('• $item');
      }
    }
    return ToolResult(
      toolCallId: toolCallId,
      content: buffer.toString().trim(),
    );
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final modelError = _validateRequestedModel(toolCallId, args);
    if (modelError != null) return modelError;

    final current = getCurrentParams();
    final outcome = _applyParamUpdates(current, args);
    if (outcome.validationError != null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: outcome.validationError!,
      );
    }

    final updatedEntries = List<String>.from(outcome.updatedEntries);
    final blockedEntries = outcome.blockedEntries;
    final hasParamChanges = updatedEntries.isNotEmpty;

    if (hasParamChanges) {
      onUpdateParams(outcome.params);
      if (outcome.resolutionChanged && onRecordRecentResolution != null) {
        await onRecordRecentResolution!(
          outcome.params.width,
          outcome.params.height,
        );
      }
    }

    // 处理收藏分辨率的 add / remove 操作
    final rawFav = args['favorite_resolution'];
    if (rawFav is Map) {
      final action = parseOptionalStringArg(rawFav['action'])?.toLowerCase();
      final label = parseOptionalStringArg(rawFav['label']);
      final reqW = parseNullableIntArg(rawFav['width']);
      final reqH = parseNullableIntArg(rawFav['height']);

      if (action == 'add') {
        if (onUpsertFavoriteResolution == null) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：当前环境不支持收藏分辨率持久化。',
          );
        }
        final targetW = ResolutionMath.snapTo64(reqW ?? outcome.params.width);
        final targetH = ResolutionMath.snapTo64(reqH ?? outcome.params.height);
        final saved = await onUpsertFavoriteResolution!(
          width: targetW,
          height: targetH,
          label: label,
        );
        final nameText = saved.label.isNotEmpty ? '${saved.label} · ' : '';
        updatedEntries.add(
          '已收藏分辨率: $nameText${saved.width}x${saved.height} '
          '(${ResolutionMath.formatAspectAndMp(saved.width, saved.height)})',
        );
      } else if (action == 'remove') {
        if (onRemoveFavoriteResolution == null) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：当前环境不支持移除收藏分辨率。',
          );
        }
        final favorites = getFavoriteResolutions?.call() ?? const [];
        final matched = _matchFavoriteEntry(
          favorites,
          label: label,
          width: reqW ?? outcome.params.width,
          height: reqH ?? outcome.params.height,
        );
        if (matched == null) {
          return ToolResult.error(
            toolCallId: toolCallId,
            content: '错误：未找到要移除的收藏分辨率。',
          );
        }
        await onRemoveFavoriteResolution!(matched.width, matched.height);
        final nameText = matched.label.isNotEmpty ? '${matched.label} · ' : '';
        updatedEntries.add(
          '已移除收藏分辨率: $nameText${matched.width}x${matched.height}',
        );
      } else if (action != 'use') {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '错误：不支持的 favorite_resolution.action="$action"，支持 use / add / remove。',
        );
      }
    }

    if (updatedEntries.isEmpty) {
      if (blockedEntries.isNotEmpty) {
        final mediumOnly = blockedEntries.every(
          (entry) => entry.contains('节约档'),
        );
        return ToolResult(
          toolCallId: toolCallId,
          content: mediumOnly
              ? '未修改：V5 Full 节约档锁定了以下参数：${blockedEntries.join('，')}。'
              : '错误：权限受限，当前预设禁止修改以下生图参数：${blockedEntries.join(', ')}。',
          isError: !mediumOnly,
        );
      }
      return ToolResult(toolCallId: toolCallId, content: '未修改任何参数（传入参数为空）。');
    }

    return _formatUpdateSummary(toolCallId, updatedEntries, blockedEntries);
  }
}

class _StudioParamUpdateDraft {
  String prompt;
  String negativePrompt;
  NaiModel model;
  int width;
  int height;
  int steps;
  double scale;
  double cfgRescale;
  NaiSampler sampler;
  NoiseSchedule noiseSchedule;
  String qualityPreset;
  bool qualityToggle;
  bool characterAiPosition;
  final List<String> updatedEntries = <String>[];
  final List<String> blockedEntries = <String>[];

  _StudioParamUpdateDraft({
    required this.prompt,
    required this.negativePrompt,
    required this.model,
    required this.width,
    required this.height,
    required this.steps,
    required this.scale,
    required this.cfgRescale,
    required this.sampler,
    required this.noiseSchedule,
    required this.qualityPreset,
    required this.qualityToggle,
    required this.characterAiPosition,
  });

  factory _StudioParamUpdateDraft.fromParams(NaiGenerationParams params) {
    return _StudioParamUpdateDraft(
      prompt: params.prompt,
      negativePrompt: params.negativePrompt,
      model: params.model,
      width: params.width,
      height: params.height,
      steps: params.steps,
      scale: params.scale,
      cfgRescale: params.cfgRescale,
      sampler: params.sampler,
      noiseSchedule: params.noiseSchedule,
      qualityPreset: params.qualityPreset,
      qualityToggle: params.qualityToggle,
      characterAiPosition: params.characterAiPosition,
    );
  }

  NaiGenerationParams toParams(NaiGenerationParams current) {
    return current.copyWith(
      prompt: prompt,
      negativePrompt: negativePrompt,
      model: model,
      width: width,
      height: height,
      steps: steps,
      scale: scale,
      cfgRescale: cfgRescale,
      sampler: sampler,
      noiseSchedule: noiseSchedule,
      qualityPreset: qualityPreset,
      qualityToggle: qualityToggle,
      characterAiPosition: characterAiPosition,
    );
  }
}
