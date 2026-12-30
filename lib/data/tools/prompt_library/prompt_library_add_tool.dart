part of '../prompt_library_tools.dart';

/// 词库条目新增工具
class AddPromptLibraryEntryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryAddEntry addEntry;
  final PromptLibraryAddEntries? addEntries;
  final PromptLibraryInboxGetter? getInboxItems;
  final Set<String>? excludedCategories;
  final PromptLibraryWorkspacePreciseSnapshot? snapshotWorkspacePrecise;
  final PromptLibraryWorkspaceVibeSnapshot? snapshotWorkspaceVibe;

  AddPromptLibraryEntryTool({
    required this.getEntries,
    required this.addEntry,
    this.addEntries,
    this.getInboxItems,
    this.excludedCategories,
    this.snapshotWorkspacePrecise,
    this.snapshotWorkspaceVibe,
  }) : super(
         name: 'add_prompt_library_entry',
         label: '新增词库条目',
         executionMode: ToolExecutionMode.sequential,
         description:
             '向本地词库新增词组合预设。title 必填；分类建议使用标准分类名 '
             '(角色/风格/服装/构图/环境/特效/其他)。「风格」分类支持 prefix_prompt、suffix_prompt 与 negative_prompt '
             '(四项提示词字段至少填一项)；「角色」与「风格」分类支持 negative_prompt，其他分类的负面与前后缀会被自动清空。'
             '新增成功后返回条目 ID。需要一次新增多条时用 entries 数组，不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'title': {
               'type': 'string',
               'description': '条目标题 (如「初音未来」「赛博水彩风」)',
             },
             'prompt': {
               'type': 'string',
               'description': '正向提示词组合 (非风格分类必填；风格分类可留空改用前后缀)',
             },
             'category': {
               'type': 'string',
               'enum': ['角色', '风格', '服装', '构图', '环境', '特效', '其他'],
               'description': '分类 (默认 其他)',
             },
             'series': {
               'type': 'string',
               'description': '可选：所属系列名，用于将同一角色的不同发型/服装形态或主题相关词条收纳到同一系列',
             },
             'prefix_prompt': {
               'type': 'string',
               'description': '前置词 (仅风格分类生效，对应工作台固定前置词缀)',
             },
             'suffix_prompt': {
               'type': 'string',
               'description': '后置词 (仅风格分类生效，对应工作台固定后置词缀)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '负面提示词 (角色与风格分类生效)',
             },
             'style_params': {
               'type': 'object',
               'description':
                   '可选：画风绑定的官方预设与模型参数 (仅风格分类生效，留空字段不修改工作台原值；支持 uc_preset / quality_preset / model / effort / sampler / noise_schedule / steps / scale / cfg_rescale)',
             },
             'tags': {
               'type': 'array',
               'items': {'type': 'string'},
               'description':
                   '检索用标签列表（建议同时填写中英文核心特征与常见别名，如 ["狐娘", "fox girl", "fox ears", "白发"]）',
             },
             'favorite': {'type': 'boolean', 'description': '是否收藏'},
             'allow_duplicate': {
               'type': 'boolean',
               'description': '若与现有同分类条目高度相似，默认会拦截提醒防重；仅在核对后确认是独立新条目时设为 true',
             },
             'preview_inbox_id': {
               'type': 'string',
               'description': '可选：复用指定待整理区条目 (inbox_id) 的图片作为本条目的预览图',
             },
             'entries': {
               'type': 'array',
               'description': '批量新增多个条目：每项字段与顶层同名参数一致 (title 必填)，本次调用内一次全部新增',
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
                   'tags': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'favorite': {'type': 'boolean'},
                   'allow_duplicate': {'type': 'boolean'},
                   'preview_inbox_id': {'type': 'string'},
                 },
                 'required': ['title'],
               },
             },
           },
         },
       );

  ToolResult? _validateSpecsPreflight(
    String toolCallId,
    List<Map<String, dynamic>> specs, {
    required bool topAllowDuplicate,
  }) {
    // 先整体校验，避免批量新增到一半才发现重名、重复建条或字段缺失
    final existingEntries = getEntries();
    final batchPreviewEntries = <PromptComboEntry>[];
    final seen = <String>{};
    for (final spec in specs) {
      final error = _validateSingleSpec(
        toolCallId: toolCallId,
        spec: spec,
        existingEntries: existingEntries,
        batchPreviewEntries: batchPreviewEntries,
        seenTitles: seen,
        topAllowDuplicate: topAllowDuplicate,
      );
      if (error != null) return error;
    }
    return null;
  }

  ToolResult? _validateSingleSpec({
    required String toolCallId,
    required Map<String, dynamic> spec,
    required List<PromptComboEntry> existingEntries,
    required List<PromptComboEntry> batchPreviewEntries,
    required Set<String> seenTitles,
    required bool topAllowDuplicate,
  }) {
    final title = parseTextArg(spec['title']);
    final rawCategory = parseTextArg(spec['category']);
    final category = rawCategory.isNotEmpty
        ? rawCategory
        : PromptComboCategories.other;
    final excluded = excludedCategories;
    if (excluded != null &&
        excluded.isNotEmpty &&
        excluded.any(
          (ex) => ex.trim().toLowerCase() == category.toLowerCase(),
        )) {
      final allowed = PromptComboCategories.defaults
          .where(
            (c) => !excluded.any(
              (ex) => ex.trim().toLowerCase() == c.toLowerCase(),
            ),
          )
          .toList(growable: false);
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '用户已禁用后台整理拆分「$category」分类，请不要创建该分类条目'
            '${allowed.isNotEmpty ? '（当前允许的分类：${allowed.join(' / ')}）' : ''}。',
      );
    }

    final isStyle = PromptComboEntry.isStyleCategory(category);
    final prompt = parseTextArg(spec['prompt']);
    final prefix = parseTextArg(spec['prefix_prompt']);
    final suffix = parseTextArg(spec['suffix_prompt']);
    final negative = parseTextArg(spec['negative_prompt']);
    final styleParams = isStyle
        ? _parseStyleParams(spec['style_params'] ?? spec['styleParams'])
        : null;
    final chars = _parseCharacterPrompts(spec['character_prompts']);
    final hasStyleContent =
        prompt.isNotEmpty ||
        prefix.isNotEmpty ||
        suffix.isNotEmpty ||
        negative.isNotEmpty ||
        styleParams != null ||
        chars.isNotEmpty;
    final willAttachRefs =
        parseBoolArg(spec['attach_workspace_references'], false) ||
        parseBoolArg(spec['attach_workspace_vibes'], false);
    if (title.isEmpty ||
        (!willAttachRefs &&
            (isStyle ? !hasStyleContent : (prompt.isEmpty && chars.isEmpty)))) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: isStyle
            ? '风格分类下 title 为必填项，且 prompt / prefix_prompt / suffix_prompt / negative_prompt 至少需填一项（或附带工作台参考图）。'
            : 'title 与 prompt (或 character_prompts) 为必填项，不能为空（若仅保存参考图可传 attach_workspace_references / attach_workspace_vibes）。',
      );
    }
    if (existingEntries.any((e) => e.title == title) ||
        !seenTitles.add(title)) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content:
            '已存在同名条目「$title」。如需覆盖请先用 prompt_library(action: "search") 查到 ID 后调用更新。',
      );
    }

    final allowDup =
        topAllowDuplicate || parseBoolArg(spec['allow_duplicate'], false);
    if (!allowDup) {
      final duplicates = PromptLibrarySearchService.findPotentialDuplicates(
        title: title,
        category: category,
        prompt: prompt,
        prefixPrompt: isStyle ? prefix : '',
        suffixPrompt: isStyle ? suffix : '',
        characterPrompts: chars,
        existingEntries: [...existingEntries, ...batchPreviewEntries],
      );
      if (duplicates.isNotEmpty) {
        final lines = <String>[
          '检测到待新增的「$title」($category) 与已有词库条目高度相似，已暂停新建以防重复建条：',
          for (final dup in duplicates) ...[
            '• [${dup.entry.id}] ${dup.entry.title} (${dup.entry.category}) — ${dup.reason} (相似度 ${(dup.similarity * 100).round()}%)'
                '${dup.sharedTags.isNotEmpty ? ' | 重合特征: ${dup.sharedTags.take(8).join(', ')}' : ''}',
            if (PromptLibrarySearchService.buildBriefPromptPreview(
              dup.entry,
            ).isNotEmpty)
              '  现有摘要: ${PromptLibrarySearchService.buildBriefPromptPreview(dup.entry)}',
          ],
          '请先调用 prompt_library(action: "get", id: "${duplicates.first.entry.id}") 核对内容：'
              '默认应直接复用或改用 action: "update" 合并补充标签与设定，严禁仅为微调姿势/表情/场景而传 allow_duplicate: true 重复建条；'
              '仅当确属同一角色截然不同的发型/造型形态且必须独立保存时，才传 allow_duplicate: true 重新调用 add（此时可设相同 series）。',
        ];
        return ToolResult.error(
          toolCallId: toolCallId,
          content: lines.join('\n'),
        );
      }
    }

    final previewInboxId = parseTextArg(spec['preview_inbox_id']);
    if (previewInboxId.isNotEmpty) {
      final inboxItems = getInboxItems?.call() ?? const <PromptInboxItem>[];
      if (!inboxItems.any((e) => e.id == previewInboxId)) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '未找到 ID 为 "$previewInboxId" 的待整理区条目，无法复用其图片作为预览图。',
        );
      }
    }

    final placeholderNow = DateTime.now();
    batchPreviewEntries.add(
      PromptComboEntry(
        id: 'pending_$title',
        title: title,
        category: category,
        prompt: prompt,
        prefixPrompt: isStyle ? prefix : '',
        suffixPrompt: isStyle ? suffix : '',
        characterPrompts: chars,
        createdAt: placeholderNow,
        updatedAt: placeholderNow,
        tags: _parseTags(spec['tags']),
      ),
    );
    return null;
  }

  Future<({List<PromptComboEntry>? created, ToolResult? error})>
  _persistEntries(String toolCallId, List<Map<String, dynamic>> specs) async {
    final inboxById = <String, PromptInboxItem>{
      for (final item in getInboxItems?.call() ?? const <PromptInboxItem>[])
        item.id: item,
    };

    final toCreate = <PromptComboEntry>[];
    final createdIdByTitle = <String, String>{};
    final existingEntries = getEntries();
    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final now = DateTime.now();
      final rawCategory = parseTextArg(spec['category']);
      final category = rawCategory.isNotEmpty
          ? rawCategory
          : PromptComboCategories.other;
      final allowNeg = PromptComboEntry.supportsNegativePrompt(category);
      final allowStyle = PromptComboEntry.isStyleCategory(category);
      final attachedPrecise =
          parseBoolArg(spec['attach_workspace_references'], false) &&
              snapshotWorkspacePrecise != null
          ? await snapshotWorkspacePrecise!()
          : const <PromptLibraryPreciseRef>[];
      final attachedVibes =
          parseBoolArg(spec['attach_workspace_vibes'], false) &&
              snapshotWorkspaceVibe != null
          ? await snapshotWorkspaceVibe!()
          : const <PromptLibraryVibeRef>[];
      final promptText = parseTextArg(spec['prompt']);
      final prefixText = allowStyle ? parseTextArg(spec['prefix_prompt']) : '';
      final suffixText = allowStyle ? parseTextArg(spec['suffix_prompt']) : '';
      final negativeText = allowNeg
          ? parseTextArg(spec['negative_prompt'])
          : '';
      final styleParams = allowStyle
          ? _parseStyleParams(spec['style_params'] ?? spec['styleParams'])
          : null;
      final charPrompts = _parseCharacterPrompts(spec['character_prompts']);
      final linkedIds = _resolveLinkedIds(
        rawIds: spec['linked_entry_ids'],
        rawTitles: spec['linked_entry_titles'],
        existingEntries: existingEntries,
        batchIdByTitle: createdIdByTitle,
      );
      final previewInboxId = parseTextArg(spec['preview_inbox_id']);
      String? resolvedPreviewPath;
      if (previewInboxId.isNotEmpty) {
        final candidatePath = inboxById[previewInboxId]?.imagePath?.trim();
        if (candidatePath != null &&
            candidatePath.isNotEmpty &&
            File(candidatePath).existsSync()) {
          resolvedPreviewPath = candidatePath;
        }
      }
      final hasAnyContent =
          promptText.isNotEmpty ||
          prefixText.isNotEmpty ||
          suffixText.isNotEmpty ||
          negativeText.isNotEmpty ||
          styleParams != null ||
          charPrompts.isNotEmpty ||
          attachedPrecise.isNotEmpty ||
          attachedVibes.isNotEmpty;
      if (!hasAnyContent) {
        return (
          created: null,
          error: ToolResult.error(
            toolCallId: toolCallId,
            content: '工作台当前没有可附带的参考图/Vibe，且条目提示词为空，未创建条目。',
          ),
        );
      }
      final entryTitle = parseTextArg(spec['title']);
      final newId =
          'combo_${now.millisecondsSinceEpoch}'
          '${specs.length > 1 ? '_$i' : ''}';
      final candidate = PromptComboEntry(
        id: newId,
        title: entryTitle,
        category: category,
        series: parseTextArg(spec['series']),
        prompt: promptText,
        negativePrompt: negativeText,
        prefixPrompt: prefixText,
        suffixPrompt: suffixText,
        styleParams: styleParams,
        previewImagePath: resolvedPreviewPath,
        characterPrompts: charPrompts,
        linkedEntryIds: linkedIds,
        preciseReferences: attachedPrecise,
        vibeReferences: attachedVibes,
        createdAt: now,
        updatedAt: now,
        isFavorite: parseBoolArg(spec['favorite'], false),
        tags: _parseTags(spec['tags']),
      );
      toCreate.add(candidate);
      createdIdByTitle[entryTitle.toLowerCase()] = candidate.id;
    }

    final batchAdd = addEntries;
    if (batchAdd != null) {
      final created = await batchAdd(toCreate);
      return (created: created, error: null);
    }

    final created = <PromptComboEntry>[];
    for (final candidate in toCreate) {
      created.add(await addEntry(candidate));
    }
    return (created: created, error: null);
  }

  ToolResult _formatCreatedSummary(
    String toolCallId,
    List<PromptComboEntry> created,
    int specCount,
  ) {
    final details = created
        .map(
          (e) =>
              '• ${e.title} (id: ${e.id}) | 分类: ${e.category}'
              '${e.isFavorite ? ' | 已收藏' : ''}',
        )
        .join('\n');
    final buffer = StringBuffer(
      specCount == 1
          ? '已新增词库条目：\n${formatPromptComboEntry(created.first)}'
          : '已新增 ${created.length} 个词库条目：\n$details',
    );
    buffer.write('\n如需为条目配置预览图，可调用 set_prompt_library_preview 工具。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final normalized = _normalizeBatchSpecs(toolCallId, args, 'entries');
    if (normalized.error != null) return normalized.error!;
    final specs = normalized.specs!;

    final validationError = _validateSpecsPreflight(
      toolCallId,
      specs,
      topAllowDuplicate: parseBoolArg(args['allow_duplicate'], false),
    );
    if (validationError != null) return validationError;

    final persisted = await _persistEntries(toolCallId, specs);
    if (persisted.error != null) return persisted.error!;

    return _formatCreatedSummary(toolCallId, persisted.created!, specs.length);
  }
}
