part of '../studio_params_tool.dart';

/// 写进 Agent 工具结果前处理一段参数文本。开关关闭时保留原文，包括空白。
String _agentVisibleParamText(NaiGenerationParams params, String text) {
  final shown = params.textForAgent(text);
  return shown.isEmpty ? '(空)' : shown;
}

/// 格式化收藏分辨率的备注名前缀（无备注时返回空串）。
String _formatFavoriteLabelPrefix(ResolutionEntry entry) =>
    entry.label.isNotEmpty ? '${entry.label} · ' : '';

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
      final name = _formatFavoriteLabelPrefix(entry);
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
