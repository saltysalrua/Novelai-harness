part of '../studio_params_tool.dart';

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

  /// 统一校验参数键存在性、V5 节约档锁定与预设权限；通过时执行 [apply]。
  void _guardParamUpdate(
    _StudioParamUpdateDraft draft,
    Map<String, dynamic> args, {
    required String argKey,
    required String permissionKey,
    required String blockedLabel,
    bool locked = false,
    String? lockedLabel,
    required void Function(Object? rawValue) apply,
  }) {
    if (!args.containsKey(argKey)) return;
    if (locked) {
      draft.blockedEntries.add(lockedLabel ?? blockedLabel);
      return;
    }
    if (!_isAllowed(permissionKey)) {
      draft.blockedEntries.add(blockedLabel);
      return;
    }
    apply(args[argKey]);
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
    _guardParamUpdate(
      draft,
      args,
      argKey: 'prompt',
      permissionKey: PresetParamKeys.prompt,
      blockedLabel: '正向提示词',
      apply: (raw) {
        draft.prompt = parseOptionalStringArg(raw) ?? '';
        draft.updatedEntries.add('正向提示词: 已更新');
      },
    );

    // 2. 模型 (先于 negative_prompt 校验，避免同次调用切换模型时仍被旧模型锁定拦截)
    _guardParamUpdate(
      draft,
      args,
      argKey: 'model',
      permissionKey: PresetParamKeys.model,
      blockedLabel: '生图模型',
      apply: (raw) {
        final modelStr = parseOptionalStringArg(raw);
        if (modelStr != null) {
          draft.model = NaiModel.values.firstWhere(
            (candidate) => candidate.id == modelStr,
          );
          draft.updatedEntries.add('模型: ${draft.model.label}');
        }
      },
    );

    final mediumV5Locked =
        current.isMediumEffort && draft.model == NaiModel.v5Full;

    // 3. 负向提示词
    _guardParamUpdate(
      draft,
      args,
      argKey: 'negative_prompt',
      permissionKey: PresetParamKeys.negativePrompt,
      blockedLabel: '负向提示词',
      locked: mediumV5Locked,
      lockedLabel: '负向提示词（节约档锁定排除词）',
      apply: (raw) {
        draft.negativePrompt = parseOptionalStringArg(raw) ?? '';
        draft.updatedEntries.add('负向提示词: 已更新');
      },
    );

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
        final labelPrefix = _formatFavoriteLabelPrefix(matched);
        final opusText = matched.isOpusFree ? 'Opus 免费' : '需点数';
        draft.updatedEntries.add(
          '收藏分辨率: $labelPrefix${matched.width}x${matched.height} '
          '(${ResolutionMath.formatAspectAndMp(matched.width, matched.height)} · $opusText)',
        );
        return null;
      }
    }

    if (args.containsKey('resolution_preset')) {
      _guardParamUpdate(
        draft,
        args,
        argKey: 'resolution_preset',
        permissionKey: PresetParamKeys.resolution,
        blockedLabel: '分辨率预设',
        apply: (raw) {
          final presetStr = parseOptionalStringArg(raw);
          if (presetStr != null) {
            final preset = ResolutionPreset.fromKey(presetStr);
            draft.width = preset.width;
            draft.height = preset.height;
            draft.updatedEntries.add(
              '分辨率预设: ${preset.label} (${draft.width}x${draft.height})',
            );
          }
        },
      );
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

    _guardParamUpdate(
      draft,
      args,
      argKey: 'width',
      permissionKey: PresetParamKeys.width,
      blockedLabel: '宽度',
      apply: (raw) {
        final w = parseNullableIntArg(raw);
        if (w != null) {
          draft.width = ((w ~/ 64) * 64).clamp(64, 2048);
          draft.updatedEntries.add('宽度: ${draft.width}');
        }
      },
    );
    _guardParamUpdate(
      draft,
      args,
      argKey: 'height',
      permissionKey: PresetParamKeys.height,
      blockedLabel: '高度',
      apply: (raw) {
        final h = parseNullableIntArg(raw);
        if (h != null) {
          draft.height = ((h ~/ 64) * 64).clamp(64, 2048);
          draft.updatedEntries.add('高度: ${draft.height}');
        }
      },
    );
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
    _guardParamUpdate(
      draft,
      args,
      argKey: 'steps',
      permissionKey: PresetParamKeys.steps,
      blockedLabel: '采样步数',
      locked: mediumV5Locked,
      lockedLabel: '采样步数（节约档锁定为 14）',
      apply: (raw) {
        final s = parseNullableIntArg(raw);
        if (s != null) {
          draft.steps = s.clamp(1, 50);
          draft.updatedEntries.add('步数: ${draft.steps}');
        }
      },
    );

    // 6. CFG Scale
    _guardParamUpdate(
      draft,
      args,
      argKey: 'scale',
      permissionKey: PresetParamKeys.scale,
      blockedLabel: 'CFG Scale',
      apply: (raw) {
        final sc = parseNullableDoubleArg(raw);
        if (sc != null) {
          draft.scale = sc.clamp(1.0, 20.0);
          draft.updatedEntries.add('CFG Scale: ${draft.scale}');
        }
      },
    );

    // 7. CFG Rescale
    _guardParamUpdate(
      draft,
      args,
      argKey: 'cfg_rescale',
      permissionKey: PresetParamKeys.cfgRescale,
      blockedLabel: 'CFG Rescale',
      locked: mediumV5Locked,
      lockedLabel: 'CFG Rescale（节约档不可用）',
      apply: (raw) {
        final cr = parseNullableDoubleArg(raw);
        if (cr != null) {
          draft.cfgRescale = cr.clamp(0.0, 1.0);
          draft.updatedEntries.add('CFG Rescale: ${draft.cfgRescale}');
        }
      },
    );

    // 8. 采样器
    _guardParamUpdate(
      draft,
      args,
      argKey: 'sampler',
      permissionKey: PresetParamKeys.sampler,
      blockedLabel: '采样器',
      locked: mediumV5Locked,
      lockedLabel: '采样器（节约档锁定为 Euler Ancestral）',
      apply: (raw) {
        final samplerStr = parseOptionalStringArg(raw);
        if (samplerStr != null) {
          draft.sampler = NaiSampler.fromId(samplerStr);
          draft.updatedEntries.add('采样器: ${draft.sampler.label}');
        }
      },
    );

    // 9. 噪声调度
    _guardParamUpdate(
      draft,
      args,
      argKey: 'noise_schedule',
      permissionKey: PresetParamKeys.noiseSchedule,
      blockedLabel: '噪声调度',
      apply: (raw) {
        final nsStr = parseOptionalStringArg(raw);
        if (nsStr != null) {
          draft.noiseSchedule = NoiseSchedule.fromId(nsStr);
          draft.updatedEntries.add('噪声调度: ${draft.noiseSchedule.label}');
        }
      },
    );
  }

  void _applyQualityAndCharacterUpdates(
    _StudioParamUpdateDraft draft,
    Map<String, dynamic> args,
  ) {
    // 10. 质量预设
    _guardParamUpdate(
      draft,
      args,
      argKey: 'quality_preset',
      permissionKey: PresetParamKeys.qualityPreset,
      blockedLabel: '质量预设',
      apply: (raw) {
        final qpStr = parseOptionalStringArg(raw);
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
      },
    );

    // 11. 全局角色位置模式
    _guardParamUpdate(
      draft,
      args,
      argKey: 'character_ai_position',
      permissionKey: PresetParamKeys.characterAiPosition,
      blockedLabel: '角色定位模式',
      apply: (raw) {
        final cap = parseNullableBoolArg(raw);
        if (cap != null) {
          draft.characterAiPosition = cap;
          draft.updatedEntries.add('角色定位模式: ${cap ? 'AI 自动布局' : '自定义定位'}');
        }
      },
    );
  }

  Future<ToolResult?> _handleFavoriteResolutionMutation({
    required String toolCallId,
    required Object? rawFav,
    required NaiGenerationParams resolvedParams,
    required List<String> updatedEntries,
  }) async {
    if (rawFav is! Map) return null;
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
      final targetW = ResolutionMath.snapTo64(reqW ?? resolvedParams.width);
      final targetH = ResolutionMath.snapTo64(reqH ?? resolvedParams.height);
      final saved = await onUpsertFavoriteResolution!(
        width: targetW,
        height: targetH,
        label: label,
      );
      final nameText = _formatFavoriteLabelPrefix(saved);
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
        width: reqW ?? resolvedParams.width,
        height: reqH ?? resolvedParams.height,
      );
      if (matched == null) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '错误：未找到要移除的收藏分辨率。',
        );
      }
      await onRemoveFavoriteResolution!(matched.width, matched.height);
      final nameText = _formatFavoriteLabelPrefix(matched);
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
    return null;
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
    final favError = await _handleFavoriteResolutionMutation(
      toolCallId: toolCallId,
      rawFav: args['favorite_resolution'],
      resolvedParams: outcome.params,
      updatedEntries: updatedEntries,
    );
    if (favError != null) return favError;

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
