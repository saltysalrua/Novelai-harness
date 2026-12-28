part of '../studio_params_tool.dart';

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
