part of '../prompt_library_tools.dart';

/// 统一本地词组合预设库管理工具（合并 search / add / update / delete / set_preview / apply / 待整理区管理 为单工具）
class PromptLibraryTool extends AgentTool {
  final SearchPromptLibraryTool _searchTool;
  final AddPromptLibraryEntryTool _addTool;
  final UpdatePromptLibraryEntryTool _updateTool;
  final DeletePromptLibraryEntryTool _deleteTool;
  final SetPromptLibraryPreviewTool _previewTool;
  final PromptLibraryEntriesGetter _getEntries;
  final PromptLibraryInboxGetter? _getInboxItems;
  final PromptLibraryInboxDelete? deleteInboxItems;
  final PromptLibraryVisionChecker? isModelMultimodal;
  final PromptLibraryApplyEntryCallback? applyEntry;

  PromptLibraryTool({
    required PromptLibraryEntriesGetter getEntries,
    required PromptLibraryAddEntry addEntry,
    PromptLibraryAddEntries? addEntries,
    required PromptLibraryUpdateEntry updateEntry,
    PromptLibraryUpdateEntries? updateEntries,
    required PromptLibraryDeleteEntry deleteEntry,
    PromptLibraryDeleteEntries? deleteEntries,
    PromptLibraryInboxGetter? getInboxItems,
    this.deleteInboxItems,
    this.isModelMultimodal,
    Set<String>? excludedCategories,
    required PromptLibraryHistoryGetter getHistory,
    required PromptLibraryImageBytesLoader loadImageBytes,
    PromptLibraryPreviewBytesSaver? savePreviewBytes,
    PromptLibraryPreviewDownscaler? downscalePreview,
    PromptLibraryPreviewPathCopier? copyPreviewFromPath,
    FutureOr<List<String>> Function()? getAllowedImageDirs,
    PromptLibraryWorkspacePreciseSnapshot? snapshotWorkspacePrecise,
    PromptLibraryWorkspaceVibeSnapshot? snapshotWorkspaceVibe,
    this.applyEntry,
    PromptTagTranslator? translateTag,
    PromptLibraryHybridSearcher? hybridSearch,
  }) : _getEntries = getEntries,
       _getInboxItems = getInboxItems,
       _searchTool = SearchPromptLibraryTool(
         getEntries: getEntries,
         translateTag: translateTag,
         hybridSearch: hybridSearch,
       ),
       _addTool = AddPromptLibraryEntryTool(
         getEntries: getEntries,
         addEntry: addEntry,
         addEntries: addEntries,
         getInboxItems: getInboxItems,
         excludedCategories: excludedCategories,
         snapshotWorkspacePrecise: snapshotWorkspacePrecise,
         snapshotWorkspaceVibe: snapshotWorkspaceVibe,
       ),
       _updateTool = UpdatePromptLibraryEntryTool(
         getEntries: getEntries,
         updateEntry: updateEntry,
         updateEntries: updateEntries,
       ),
       _deleteTool = DeletePromptLibraryEntryTool(
         getEntries: getEntries,
         deleteEntry: deleteEntry,
         deleteEntries: deleteEntries,
       ),
       _previewTool = SetPromptLibraryPreviewTool(
         getEntries: getEntries,
         updateEntry: updateEntry,
         getInboxItems: getInboxItems,
         getHistory: getHistory,
         loadImageBytes: loadImageBytes,
         savePreviewBytes: savePreviewBytes,
         downscalePreview: downscalePreview,
         copyPreviewFromPath: copyPreviewFromPath,
         getAllowedImageDirs: getAllowedImageDirs,
       ),
       super(
         name: 'prompt_library',
         label: '本地词库管理',
         executionMode: ToolExecutionMode.sequential,
         description:
             '本地词组合库与待整理区管理。action：\n'
             '- search/get: 按 query/category/series 检索或 id/ids/title 读详情（include_prompt_preview 看摘要）；\n'
             '- add/update/delete: 增删改条目（支持 entries/updates/ids 批量；add 可带 preview_inbox_id 或 attach_workspace_references/vibes，防重拦截可传 allow_duplicate=true）；\n'
             '- set_preview: 设预览图（image_index/inbox_id/image_path）；\n'
             '- apply: 按 id 应用到工作台；\n'
             '- list_inbox/read_inbox/delete_inbox: 管理待整理区。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': [
                 'search',
                 'get',
                 'add',
                 'update',
                 'delete',
                 'set_preview',
                 'apply',
                 'list_inbox',
                 'read_inbox',
                 'delete_inbox',
               ],
               'description': '操作类型',
             },
             'query': {'type': 'string', 'description': '搜索关键词 (search)'},
             'category': {
               'type': 'string',
               'description': '分类 (search/add/update)',
             },
             'series': {
               'type': 'string',
               'description': '所属系列名，空串移出 (search/add/update)',
             },
             'include_prompt_preview': {
               'type': 'boolean',
               'description': '附核心词摘要 (search)',
             },
             'allow_duplicate': {
               'type': 'boolean',
               'description': '跳过防重拦截 (add)',
             },
             'offset': {
               'type': 'integer',
               'description': '分页偏移 (search/list_inbox)',
             },
             'limit': {
               'type': 'integer',
               'description': '数量上限 (search/list_inbox)',
             },
             'id': {
               'type': 'string',
               'description':
                   '条目 ID (search/get/update/delete/set_preview/apply)',
             },
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量条目 ID (get/search/delete/delete_inbox)',
             },
             'inbox_id': {
               'type': 'string',
               'description': '待整理项 ID (read_inbox/delete_inbox/set_preview)',
             },
             'inbox_ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量待整理项 ID (delete_inbox)',
             },
             'include_image': {
               'type': 'boolean',
               'description': '附带图片（默认 true，read_inbox）',
             },
             'preview_inbox_id': {
               'type': 'string',
               'description': '复用待整理项图片作预览图 (add)',
             },
             'title': {
               'type': 'string',
               'description': '标题 (get/search/add/update)',
             },
             'prompt': {'type': 'string', 'description': '正向词 (add/update)'},
             'prefix_prompt': {
               'type': 'string',
               'description': '前置词，仅风格分类 (add/update)',
             },
             'suffix_prompt': {
               'type': 'string',
               'description': '后置词，仅风格分类 (add/update)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '负向词 (add/update)',
             },
             'style_params': {
               'type': 'object',
               'description':
                   '画风模型参数与官方预设对象，仅风格分类 (add/update；含 uc_preset / quality_preset / model / effort / sampler / noise_schedule / steps / scale / cfg_rescale)',
             },
             'character_prompts': {
               'type': 'array',
               'items': {
                 'type': 'object',
                 'properties': {
                   'name': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'style_params': {'type': 'object'},
                 },
                 'required': ['prompt'],
               },
               'description':
                   '多角色提示词数组 [{name, prompt, negative_prompt}]，用于同时含主提示词和角色提示词的条目 (add / update)',
             },
             'linked_entry_ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description':
                   '关联的其他词库条目 ID 列表（默认留空；仅在存在专属强绑定时单向关联，如角色专属服装指向角色，通用服装/环境/构图勿乱关联）(add / update)',
             },
             'linked_entry_titles': {
               'type': 'array',
               'items': {'type': 'string'},
               'description':
                   '按标题单向关联词库条目（默认留空；仅限专属强绑定，支持引用同一批 entries 中先创建的角色标题）(add / update)',
             },
             'tags': {'description': '标签数组或逗号分隔字符串 (add / update)'},
             'favorite': {
               'type': 'boolean',
               'description': '是否收藏 (add / update)',
             },
             'attach_workspace_references': {
               'type': 'boolean',
               'description': '新增条目时一并保存当前工作台精准参考图 (add)',
             },
             'attach_workspace_vibes': {
               'type': 'boolean',
               'description': '新增条目时一并保存当前工作台 Vibe Transfer (add)',
             },
             'apply_prompt': {
               'type': 'boolean',
               'description': '应用条目时是否应用提示词，默认 true (apply)',
             },
             'replace_prompt': {
               'type': 'boolean',
               'description': '应用提示词时是否替换而非追加，默认 false (apply)',
             },
             'as_character': {
               'type': 'boolean',
               'description': '角色条目是否作为多角色卡添加，默认 false (apply)',
             },
             'as_style': {
               'type': 'boolean',
               'description': '风格条目是否应用到固定前后缀，默认风格条目为 true (apply)',
             },
             'apply_style_params': {
               'type': 'boolean',
               'description': '是否应用风格条目保存的模型参数与官方预设，默认 true (apply)',
             },
             'apply_precise_references': {
               'type': 'boolean',
               'description': '是否应用条目保存的精准参考图，默认 true (apply)',
             },
             'apply_vibe_references': {
               'type': 'boolean',
               'description': '是否应用条目保存的 Vibe Transfer，默认 true (apply)',
             },
             'replace_references': {
               'type': 'boolean',
               'description': '应用参考图/Vibe 时是否先清空同类型已有项，默认 false (apply)',
             },
             'entries': {
               'type': 'array',
               'items': {
                 'type': 'object',
                 'properties': {
                   'title': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'category': {'type': 'string'},
                   'series': {'type': 'string'},
                   'prefix_prompt': {'type': 'string'},
                   'suffix_prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'style_params': {'type': 'object'},
                   'character_prompts': {
                     'type': 'array',
                     'items': {
                       'type': 'object',
                       'properties': {
                         'name': {'type': 'string'},
                         'prompt': {'type': 'string'},
                         'negative_prompt': {'type': 'string'},
                         'style_params': {'type': 'object'},
                       },
                       'required': ['prompt'],
                     },
                   },
                   'linked_entry_ids': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'linked_entry_titles': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'tags': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'favorite': {'type': 'boolean'},
                   'allow_duplicate': {'type': 'boolean'},
                   'attach_workspace_references': {'type': 'boolean'},
                   'attach_workspace_vibes': {'type': 'boolean'},
                   'preview_inbox_id': {'type': 'string'},
                 },
                 'required': ['title'],
               },
               'description': '批量新增的条目数组，每项可含 preview_inbox_id (add)',
             },
             'updates': {
               'type': 'array',
               'items': {
                 'type': 'object',
                 'properties': {
                   'id': {'type': 'string'},
                   'title': {'type': 'string'},
                   'prompt': {'type': 'string'},
                   'category': {'type': 'string'},
                   'series': {'type': 'string'},
                   'prefix_prompt': {'type': 'string'},
                   'suffix_prompt': {'type': 'string'},
                   'negative_prompt': {'type': 'string'},
                   'style_params': {'type': 'object'},
                   'character_prompts': {
                     'type': 'array',
                     'items': {
                       'type': 'object',
                       'properties': {
                         'name': {'type': 'string'},
                         'prompt': {'type': 'string'},
                         'negative_prompt': {'type': 'string'},
                         'style_params': {'type': 'object'},
                       },
                       'required': ['prompt'],
                     },
                   },
                   'linked_entry_ids': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'linked_entry_titles': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'tags': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'favorite': {'type': 'boolean'},
                 },
                 'required': ['id'],
               },
               'description': '批量修改的条目数组，每项需含 id (update)',
             },
             'image_index': {
               'type': 'integer',
               'description': '画板历史图索引，0 表示最新图 (set_preview)',
             },
             'image_path': {
               'type': 'string',
               'description': '本地图片绝对路径 (set_preview)',
             },
             'clear_preview': {
               'type': 'boolean',
               'description': '是否清除预览图 (set_preview)',
             },
           },
           'required': ['action'],
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = parseTextArg(args['action']).toLowerCase();
    return switch (action) {
      'search' ||
      'get' ||
      'list' ||
      'read' ||
      'view' ||
      'detail' ||
      'details' ||
      'find' ||
      'query' ||
      'fetch' => _searchTool.execute(toolCallId, args),
      'add' => _addTool.execute(toolCallId, args),
      'update' => _updateTool.execute(toolCallId, args),
      'delete' || 'remove' => _deleteTool.execute(toolCallId, args),
      'set_preview' || 'preview' => _previewTool.execute(toolCallId, args),
      'apply' => _executeApply(toolCallId, args),
      'list_inbox' || 'inbox' => _executeListInbox(toolCallId, args),
      'read_inbox' ||
      'inspect_inbox' ||
      'get_inbox' => _executeReadInbox(toolCallId, args),
      'delete_inbox' || 'remove_inbox' => _executeDeleteInbox(toolCallId, args),
      _ => ToolResult.error(
        toolCallId: toolCallId,
        content:
            '错误：prompt_library 的 action 必须是 search / get / add / update / delete / set_preview / apply / list_inbox / read_inbox / delete_inbox。',
      ),
    };
  }

  Future<ToolResult> _executeListInbox(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final getter = _getInboxItems;
    if (getter == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '当前环境未接入词库待整理区。',
      );
    }

    final singleId = parseTextArg(args['inbox_id'] ?? args['id']);
    if (singleId.isNotEmpty) {
      return _executeReadInbox(toolCallId, {...args, 'inbox_id': singleId});
    }

    final items = getter();
    if (items.isEmpty) {
      return ToolResult(toolCallId: toolCallId, content: '词库待整理区当前为空。');
    }

    final offset = parseIntArg(args['offset'], 0).clamp(0, items.length);
    final limit = parseIntArg(args['limit'], 10).clamp(1, 50);
    final page = items.skip(offset).take(limit).toList(growable: false);

    final buf = StringBuffer('词库待整理区 (共 ${items.length} 条)：\n');
    for (final item in page) {
      final ts = item.createdAt
          .toLocal()
          .toIso8601String()
          .replaceAll('T', ' ')
          .split('.')
          .first;
      final summary = item.displaySummary.replaceAll('\n', ' ');
      final preview = summary.length > 140
          ? '${summary.substring(0, 140)}…'
          : summary;
      final tags = <String>[
        if (item.hasImage) '有图',
        if (item.characterPrompts.isNotEmpty)
          '角色×${item.characterPrompts.length}',
      ];
      final badge = tags.isNotEmpty ? ' [${tags.join(', ')}]' : '';
      buf.writeln('• [${item.id}] $ts$badge');
      if (preview.isNotEmpty) {
        buf.writeln('  摘要: $preview');
      }
    }
    final next = offset + page.length;
    if (next < items.length) {
      buf.writeln('本页 ${page.length} 条；下一页 offset: $next');
    }
    return ToolResult(toolCallId: toolCallId, content: buf.toString().trim());
  }

  Future<ToolResult> _executeReadInbox(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final getter = _getInboxItems;
    if (getter == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '当前环境未接入词库待整理区。',
      );
    }

    final inboxId = parseTextArg(args['inbox_id'] ?? args['id']);
    if (inboxId.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: 'read_inbox 操作必须提供 inbox_id。',
      );
    }

    final item = getter().where((e) => e.id == inboxId).firstOrNull;
    if (item == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到 ID 为 "$inboxId" 的待整理区条目。可先调用 list_inbox 查看列表。',
      );
    }

    final includeImage = parseBoolArg(args['include_image'], true);
    final multimodal = isModelMultimodal?.call() ?? false;

    String? imageBase64;
    String imageMimeType = 'image/png';
    String? imageNote;

    if (item.hasImage && includeImage) {
      if (!multimodal) {
        imageNote =
            '提示：当前对话模型不支持视觉输入，本次仅返回文本提示词（整理入库仍可用 preview_inbox_id 复用该图片）。';
      } else {
        final file = File(item.imagePath!.trim());
        if (file.existsSync()) {
          try {
            final rawBytes = await file.readAsBytes();
            if (rawBytes.isNotEmpty) {
              final compressed = await compressVisionImage(rawBytes);
              imageBase64 = await base64EncodeIsolated(compressed.bytes);
              imageMimeType = compressed.mimeType;
              imageNote = '对应图片已作为视觉附件返回（最长边 ≤ 1024px）。';
            }
          } catch (_) {
            imageNote = '对应图片读取失败，本次仅返回文本提示词。';
          }
        } else {
          imageNote = '对应图片文件已丢失，本次仅返回文本提示词。';
        }
      }
    }

    final buf = StringBuffer('待整理区条目详情：\n')
      ..writeln(formatPromptInboxItem(item));
    if (imageNote != null) {
      buf.writeln(imageNote);
    }
    buf.write(
      '整理建议：可将可复用的角色、风格、服装、构图、环境或特效拆解后用 action: "add" 存入正式词库'
      '（传 preview_inbox_id: "${item.id}" 即可直接复用此图作为预览图），整理完毕后用 action: "delete_inbox" 移除本项。',
    );

    return ToolResult(
      toolCallId: toolCallId,
      content: buf.toString(),
      imageBase64: imageBase64,
      imageMimeType: imageMimeType,
    );
  }

  Future<ToolResult> _executeDeleteInbox(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final getter = _getInboxItems;
    final deleter = deleteInboxItems;
    if (getter == null || deleter == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '当前环境未接入词库待整理区删除能力。',
      );
    }

    final ids = <String>{};
    final single = parseTextArg(args['inbox_id'] ?? args['id']);
    if (single.isNotEmpty) ids.add(single);

    final rawList = args['inbox_ids'] ?? args['ids'];
    if (rawList != null) {
      if (rawList is! List || rawList.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: 'inbox_ids 必须是非空字符串数组。',
        );
      }
      for (final item in rawList) {
        final v = '$item'.trim();
        if (v.isNotEmpty) ids.add(v);
      }
    }

    if (ids.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: 'delete_inbox 必须提供 inbox_id 或 inbox_ids。',
      );
    }

    final existingIds = getter().map((e) => e.id).toSet();
    final found = ids.where(existingIds.contains).toList(growable: false);
    if (found.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到待整理区条目：${ids.join('、')}。',
      );
    }

    final removed = await deleter(found);
    final missing = ids
        .where((id) => !existingIds.contains(id))
        .toList(growable: false);
    final buf = StringBuffer('已从待整理区删除 $removed 项：${found.join('、')}。');
    if (missing.isNotEmpty) {
      buf.write('未找到：${missing.join('、')}。');
    }
    return ToolResult(toolCallId: toolCallId, content: buf.toString());
  }

  Future<ToolResult> _executeApply(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final applier = applyEntry;
    if (applier == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '当前环境不支持直接应用词库条目。',
      );
    }
    final id = parseTextArg(args['id']);
    if (id.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: 'apply 操作必须提供条目 id。',
      );
    }
    final entry = _getEntries().where((e) => e.id == id).firstOrNull;
    if (entry == null) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到 ID 为 "$id" 的词库条目。',
      );
    }
    final applyPrompt = parseBoolArg(args['apply_prompt'], true);
    final replacePrompt = parseBoolArg(args['replace_prompt'], false);
    final asCharacter = parseBoolArg(args['as_character'], false);
    final asStyle = parseBoolArg(args['as_style'], entry.isStyle);
    final applyStyleParams = parseBoolArg(args['apply_style_params'], true);
    final applyPrecise = parseBoolArg(args['apply_precise_references'], true);
    final applyVibe = parseBoolArg(args['apply_vibe_references'], true);
    final replaceRefs = parseBoolArg(args['replace_references'], false);

    final outcome = await applier(
      entry,
      applyPrompt: applyPrompt,
      replacePrompt: replacePrompt,
      asCharacter: asCharacter,
      asStyle: asStyle,
      applyStyleParams: applyStyleParams,
      applyPreciseReferences: applyPrecise,
      applyVibeReferences: applyVibe,
      replaceReferences: replaceRefs,
    );
    final parts = <String>[
      if (outcome.appliedPrompt) '提示词',
      if (outcome.appliedStyleParams) '模型参数与预设',
      if (outcome.appliedPreciseCount > 0)
        '精准参考 ${outcome.appliedPreciseCount} 张',
      if (outcome.appliedVibeCount > 0) 'Vibe ${outcome.appliedVibeCount} 条',
    ];
    if (parts.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '词库条目「${entry.title}」没有符合条件的可应用内容。',
      );
    }
    return ToolResult(
      toolCallId: toolCallId,
      content: '已应用词库条目「${entry.title}」到工作台：${parts.join(' + ')}。',
    );
  }
}
