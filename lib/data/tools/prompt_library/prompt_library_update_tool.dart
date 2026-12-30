part of '../prompt_library_tools.dart';

/// 词库条目更新工具
class UpdatePromptLibraryEntryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryUpdateEntry updateEntry;
  final PromptLibraryUpdateEntries? updateEntries;

  UpdatePromptLibraryEntryTool({
    required this.getEntries,
    required this.updateEntry,
    this.updateEntries,
  }) : super(
         name: 'update_prompt_library_entry',
         label: '修改词库条目',
         executionMode: ToolExecutionMode.sequential,
         description:
             '按 ID 修改本地词库中的词组合条目。只需传入要修改的字段，未传入的字段保持原值。'
             'ID 可先用 search_prompt_library 查询获取；一次修改复数条目时用 updates 数组，'
             '不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'id': {'type': 'string', 'description': '要修改的条目 ID'},
             'title': {'type': 'string', 'description': '新标题'},
             'prompt': {'type': 'string', 'description': '新正向提示词'},
             'category': {
               'type': 'string',
               'enum': ['角色', '风格', '服装', '构图', '环境', '特效', '其他'],
               'description': '新分类',
             },
             'series': {'type': 'string', 'description': '新所属系列名（传入空字符串可移出系列）'},
             'prefix_prompt': {
               'type': 'string',
               'description': '新前置词 (仅风格分类保留，传入空字符串可清除)',
             },
             'suffix_prompt': {
               'type': 'string',
               'description': '新后置词 (仅风格分类保留，传入空字符串可清除)',
             },
             'negative_prompt': {
               'type': 'string',
               'description': '新负面提示词 (角色与风格分类保留，传入空字符串可清除)',
             },
             'style_params': {
               'type': 'object',
               'description': '新画风模型参数与官方预设对象 (仅风格分类保留，传入空对象 {} 或 null 可清除)',
             },
             'tags': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '新标签列表 (整体替换)',
             },
             'favorite': {'type': 'boolean', 'description': '是否收藏'},
             'updates': {
               'type': 'array',
               'description':
                   '批量修改多个条目：每项含 id 与要修改的字段 (字段名与顶层同名参数一致)，本次调用内一次全部应用',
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
                   'tags': {
                     'type': 'array',
                     'items': {'type': 'string'},
                   },
                   'favorite': {'type': 'boolean'},
                 },
                 'required': ['id'],
               },
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final batch = args['updates'] != null;
    final normalized = _normalizeBatchSpecs(toolCallId, args, 'updates');
    if (normalized.error != null) return normalized.error!;
    final specs = normalized.specs!;

    if (!batch) {
      final id = parseTextArg(args['id']);
      if (id.isEmpty) {
        return ToolResult.error(toolCallId: toolCallId, content: 'id 为必填项。');
      }
      if (!getEntries().any((e) => e.id == id)) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content:
              '未找到 ID 为 "$id" 的词库条目。可先调用 prompt_library(action: "search") 查询。',
        );
      }
    }

    final applied = <String>[];
    final failed = <String>[];
    final batchUpdate = updateEntries;
    if (batchUpdate != null) {
      final workingEntries = List<PromptComboEntry>.of(getEntries());
      final pendingById = <String, PromptComboEntry>{};
      for (final spec in specs) {
        final result = _buildSingleUpdate(spec, workingEntries);
        if (result.updated != null) {
          final updated = result.updated!;
          final idx = workingEntries.indexWhere((e) => e.id == updated.id);
          if (idx != -1) {
            workingEntries[idx] = updated;
          }
          pendingById[updated.id] = updated;
          applied.add('已修改词库条目：\n${formatPromptComboEntry(updated)}');
        } else if (result.failureReason != null) {
          failed.add(result.failureReason!);
        }
      }
      if (pendingById.isNotEmpty) {
        await batchUpdate(pendingById.values.toList(growable: false));
      }
    } else {
      for (final spec in specs) {
        final result = await _applySingleUpdate(spec);
        if (result.appliedSummary != null) {
          applied.add(result.appliedSummary!);
        } else if (result.failureReason != null) {
          failed.add(result.failureReason!);
        }
      }
    }

    if (applied.isEmpty) {
      if (batch) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: '未修改任何条目：${failed.join('；')}。',
        );
      }
      return ToolResult(
        toolCallId: toolCallId,
        content: '未修改任何字段 (没有传入有效的更新内容)。',
      );
    }

    final buffer = StringBuffer(applied.join('\n'));
    if (failed.isNotEmpty) buffer.write('\n未修改：${failed.join('；')}。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }

  Future<({String? appliedSummary, String? failureReason})> _applySingleUpdate(
    Map<String, dynamic> spec,
  ) async {
    // 每次重新读取，保证同一批次内对同一条目的多次修改依次生效
    final built = _buildSingleUpdate(spec, getEntries());
    if (built.updated == null) {
      return (appliedSummary: null, failureReason: built.failureReason);
    }
    final updated = built.updated!;
    await updateEntry(updated);
    return (
      appliedSummary: '已修改词库条目：\n${formatPromptComboEntry(updated)}',
      failureReason: null,
    );
  }

  ({PromptComboEntry? updated, String? failureReason}) _buildSingleUpdate(
    Map<String, dynamic> spec,
    List<PromptComboEntry> entries,
  ) {
    final id = parseTextArg(spec['id']);
    if (id.isEmpty) {
      return (updated: null, failureReason: '缺少条目 id');
    }
    final current = entries.where((e) => e.id == id).firstOrNull;
    if (current == null) {
      return (updated: null, failureReason: '未找到 ID 为 $id 的词库条目');
    }

    final hasLinkedField =
        spec.containsKey('linked_entry_ids') ||
        spec.containsKey('linked_entry_titles');
    final resolvedLinked = hasLinkedField
        ? _resolveLinkedIds(
            rawIds: spec['linked_entry_ids'],
            rawTitles: spec['linked_entry_titles'],
            existingEntries: entries,
            excludeId: current.id,
          )
        : null;

    final title = parseTextArg(spec['title']);
    final category = parseTextArg(spec['category']);
    final hasStyleParamsKey =
        spec.containsKey('style_params') || spec.containsKey('styleParams');
    final parsedStyleParams = hasStyleParamsKey
        ? _parseStyleParams(spec['style_params'] ?? spec['styleParams'])
        : null;
    final updated = current.copyWith(
      title: title.isNotEmpty ? title : null,
      prompt: spec.containsKey('prompt') ? parseTextArg(spec['prompt']) : null,
      category: category.isNotEmpty ? category : null,
      series: spec.containsKey('series') ? parseTextArg(spec['series']) : null,
      prefixPrompt: spec.containsKey('prefix_prompt')
          ? parseTextArg(spec['prefix_prompt'])
          : null,
      suffixPrompt: spec.containsKey('suffix_prompt')
          ? parseTextArg(spec['suffix_prompt'])
          : null,
      negativePrompt: spec.containsKey('negative_prompt')
          ? parseTextArg(spec['negative_prompt'])
          : null,
      styleParams: parsedStyleParams,
      clearStyleParams: hasStyleParamsKey && parsedStyleParams == null,
      characterPrompts: spec.containsKey('character_prompts')
          ? _parseCharacterPrompts(spec['character_prompts'])
          : null,
      linkedEntryIds: resolvedLinked,
      isFavorite: spec['favorite'] is bool ? spec['favorite'] as bool : null,
      tags: spec.containsKey('tags') ? _parseTags(spec['tags']) : null,
      updatedAt: DateTime.now(),
    );

    return (updated: updated, failureReason: null);
  }
}
