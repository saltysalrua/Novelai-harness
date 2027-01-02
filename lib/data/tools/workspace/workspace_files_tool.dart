part of '../workspace_tools.dart';

/// 通用编程工作区文件工具（list / read / write / edit / delete / search）
class WorkspaceFilesTool extends AgentTool {
  WorkspaceFilesTool({
    WorkspaceFileService? fileService,
    this._resolveWorkspaceRoot,
  }) : _fileService = fileService ?? const WorkspaceFileService(),
       super(
         name: 'workspace_files',
         label: '工作区文件',
         description:
             '读写和管理当前激活编程项目目录中的任意文件与代码（路径严格限定在当前项目内，与其他项目隔离）。'
             '约定：临时脚本和中间帧放 tmp/，最终导出产物放 output/，避免污染项目根目录。'
             'action: list | read | write | edit | delete | search。',
         parameters: const {
           'type': 'object',
           'properties': {
             'action': {
               'type': 'string',
               'enum': ['list', 'read', 'write', 'edit', 'delete', 'search'],
               'description': '文件操作类型',
             },
             'path': {
               'type': 'string',
               'description': '相对于工作区根目录的路径（list/search 可省略默认 "."）',
             },
             'content': {'type': 'string', 'description': 'write 时写入的文本内容'},
             'append': {
               'type': 'boolean',
               'description': 'write 时是否追加到文件末尾（默认 false）',
             },
             'old_text': {'type': 'string', 'description': 'edit 时待替换的原始精确文本'},
             'new_text': {'type': 'string', 'description': 'edit 时替换后的新文本'},
             'replace_all': {
               'type': 'boolean',
               'description': 'edit 时是否替换全部匹配项（默认 false）',
             },
             'start_line': {
               'type': 'integer',
               'description': 'read 起始行号（从 1 开始）',
             },
             'end_line': {'type': 'integer', 'description': 'read 结束行号（含）'},
             'recursive': {
               'type': 'boolean',
               'description': 'list/delete 是否递归（默认 false）',
             },
             'query': {'type': 'string', 'description': 'search 关键词或正则表达式'},
             'is_regex': {
               'type': 'boolean',
               'description': 'search 是否按正则表达式匹配（默认 false）',
             },
             'max_results': {
               'type': 'integer',
               'description': 'list/search 最大返回条数',
             },
           },
           'required': ['action'],
         },
       );

  final WorkspaceFileService _fileService;
  final Future<String> Function()? _resolveWorkspaceRoot;

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final action = parseOptionalStringArg(args['action'])?.trim() ?? '';
    final path = parseOptionalStringArg(args['path']) ?? '.';
    try {
      final root = await resolveWorkspaceToolRoot(_resolveWorkspaceRoot);
      final output = switch (action) {
        'list' => await _fileService.listEntries(
          workspaceRoot: root,
          relativePath: path,
          recursive: parseBoolArg(args['recursive'], false),
          maxEntries: parseIntArg(
            args['max_results'],
            WorkspaceFileService.defaultMaxListEntries,
          ),
        ),
        'read' => await _fileService.readTextFile(
          workspaceRoot: root,
          relativePath: path,
          startLine: parseNullableIntArg(args['start_line']),
          endLine: parseNullableIntArg(args['end_line']),
        ),
        'write' => await _fileService.writeTextFile(
          workspaceRoot: root,
          relativePath: path,
          content: parseOptionalStringArg(args['content']) ?? '',
          append: parseBoolArg(args['append'], false),
        ),
        'edit' => await _fileService.editTextFile(
          workspaceRoot: root,
          relativePath: path,
          oldText: parseOptionalStringArg(args['old_text']) ?? '',
          newText: parseOptionalStringArg(args['new_text']) ?? '',
          replaceAll: parseBoolArg(args['replace_all'], false),
        ),
        'delete' => await _fileService.deleteEntry(
          workspaceRoot: root,
          relativePath: path,
          recursive: parseBoolArg(args['recursive'], false),
        ),
        'search' => await _fileService.searchText(
          workspaceRoot: root,
          query: parseOptionalStringArg(args['query']) ?? '',
          relativePath: path,
          isRegex: parseBoolArg(args['is_regex'], false),
          maxMatches: parseIntArg(
            args['max_results'],
            WorkspaceFileService.defaultMaxSearchMatches,
          ),
        ),
        _ => throw FormatException('不支持的 action: "$action"'),
      };
      return ToolResult(toolCallId: toolCallId, content: output);
    } catch (e) {
      return ToolResult.error(toolCallId: toolCallId, content: '工作区文件操作失败: $e');
    }
  }
}
