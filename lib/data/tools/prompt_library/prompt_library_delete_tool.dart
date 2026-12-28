part of '../prompt_library_tools.dart';

/// 词库条目删除工具
class DeletePromptLibraryEntryTool extends AgentTool {
  final PromptLibraryEntriesGetter getEntries;
  final PromptLibraryDeleteEntry deleteEntry;
  final PromptLibraryDeleteEntries? deleteEntries;

  DeletePromptLibraryEntryTool({
    required this.getEntries,
    required this.deleteEntry,
    this.deleteEntries,
  }) : super(
         name: 'delete_prompt_library_entry',
         label: '删除词库条目',
         executionMode: ToolExecutionMode.sequential,
         description:
             '按 ID 删除本地词库中的词组合条目 (不可恢复)。ID 可先用 search_prompt_library 查询获取；'
             '删除复数条目时用 ids 数组一次完成，不要逐条多次调用。',
         parameters: const {
           'type': 'object',
           'properties': {
             'id': {'type': 'string', 'description': '要删除的单个条目 ID'},
             'ids': {
               'type': 'array',
               'items': {'type': 'string'},
               'description': '批量删除的条目 ID 列表 (与 id 可并用)',
             },
           },
         },
       );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final ids = <String>{};
    final single = parseTextArg(args['id']);
    if (single.isNotEmpty) ids.add(single);
    final many = args['ids'];
    if (many != null) {
      if (many is! List || many.isEmpty) {
        return ToolResult.error(
          toolCallId: toolCallId,
          content: 'ids 必须是非空字符串数组。',
        );
      }
      for (final item in many) {
        final value = '$item'.trim();
        if (value.isNotEmpty) ids.add(value);
      }
    }
    if (ids.isEmpty) {
      return ToolResult.error(toolCallId: toolCallId, content: 'id 为必填项。');
    }

    final entries = getEntries();
    final targets = entries.where((e) => ids.contains(e.id)).toList();
    if (targets.isEmpty) {
      return ToolResult.error(
        toolCallId: toolCallId,
        content: '未找到 ID 为 ${ids.join('、')} 的词库条目。',
      );
    }

    final batchDelete = deleteEntries;
    if (batchDelete != null) {
      await batchDelete(targets.map((e) => e.id));
    } else {
      for (final target in targets) {
        await deleteEntry(target.id);
      }
    }

    final missing = ids.where((id) => !targets.any((e) => e.id == id)).toList();
    final buffer = StringBuffer(
      targets.length == 1
          ? '已删除词库条目「${targets.first.title}」(${targets.first.id})。'
          : '已删除 ${targets.length} 个词库条目：'
                '${targets.map((e) => '“${e.title}”(${e.id})').join('、')}。',
    );
    if (missing.isNotEmpty) buffer.write('未找到 ${missing.join('、')}。');
    return ToolResult(toolCallId: toolCallId, content: buffer.toString());
  }
}
