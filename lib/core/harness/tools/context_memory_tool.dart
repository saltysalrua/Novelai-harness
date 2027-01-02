import 'dart:convert';

import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/context_export_formatter.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 笔记写入与请求侧释放统一经 Harness 状态入口，原始历史只读。
///
/// 所有写操作都同时接受单数与复数参数 (`text`/`texts`、`id`/`ids`)，
/// 一次调用即可处理多条笔记或复数回复，避免逐条往返；
/// 同时支持将指定上下文片段导出为文件 (`export_file`) 或连同聊天区/画板图片打包为 ZIP (`pack_assets`)。
class ContextMemoryTool extends AgentTool {
  final AgentHarness harness;
  final ContextExportCallback? onExportContext;
  final AssetBundleCallback? onPackAssets;

  ContextMemoryTool(this.harness, {this.onExportContext, this.onPackAssets})
    : super(
        name: 'context_memory',
        label: '上下文与归档',
        executionMode: ToolExecutionMode.sequential,
        description:
            '管理会话记忆与归档导出（笔记≤64条，单条≤2000字）。action：list | add_note(text/texts) | '
            'delete_note(id/ids) | forget_reply(id/ids) | read_reply(id/ids, offset) | '
            'export_file(将选定轮次/回复导出为 md/json 文件) | '
            'pack_assets(将上下文、聊天区图片与画板图片打包为 ZIP)。批量用数组一次处理。',
        parameters: const {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': [
                'list',
                'add_note',
                'delete_note',
                'forget_reply',
                'read_reply',
                'export_file',
                'pack_assets',
              ],
            },
            'text': {'type': 'string', 'description': '单条笔记'},
            'texts': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '批量笔记',
            },
            'id': {
              'type': 'integer',
              'minimum': 1,
              'description': '单个笔记 ID 或回复编号',
            },
            'ids': {
              'type': 'array',
              'items': {'type': 'integer', 'minimum': 1},
              'description': '批量笔记 ID 或回复编号',
            },
            'offset': {'type': 'integer', 'minimum': 0, 'description': '分页起点'},
            'path': {'type': 'string', 'description': '工作区相对导出路径（可选，不填则自动生成）'},
            'format': {
              'type': 'string',
              'enum': ['md', 'json'],
              'description': 'export_file 导出格式（默认 md）',
            },
            'from_turn': {
              'type': 'integer',
              'minimum': 1,
              'description': '起始轮次（1-based，可选）',
            },
            'to_turn': {
              'type': 'integer',
              'minimum': 1,
              'description': '结束轮次（1-based，可选）',
            },
            'last_turns': {
              'type': 'integer',
              'minimum': 1,
              'description': '仅导出最近 N 轮（可选）',
            },
            'include_thoughts': {
              'type': 'boolean',
              'description': '是否包含思考过程（默认 false）',
            },
            'include_tool_calls': {
              'type': 'boolean',
              'description': '是否包含工具调用与结果（默认 true）',
            },
            'include_context': {
              'type': 'boolean',
              'description': 'pack_assets 是否打包 conversation.md（默认 true）',
            },
            'include_chat_images': {
              'type': 'boolean',
              'description': 'pack_assets 是否打包聊天区图片（默认 true）',
            },
            'include_canvas_images': {
              'type': 'boolean',
              'description': 'pack_assets 是否打包画板历史图片（默认 true）',
            },
            'canvas_limit': {
              'type': 'integer',
              'minimum': 1,
              'description': 'pack_assets 最多打包最近多少张画板图片（可选，不填为全部）',
            },
            'title': {'type': 'string', 'description': '导出文档或清单标题（可选）'},
          },
          'required': ['action'],
          'additionalProperties': false,
        },
      );

  ToolResult _error(String toolCallId, String message) => ToolResult.error(
    toolCallId: toolCallId,
    toolName: name,
    content: message,
  );

  @override
  Future<ToolResult> execute(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    if (!harness.currentPreset.isToolEnabled(name)) {
      return _error(toolCallId, '当前预设未开放上下文记忆工具');
    }
    final int offset;
    if (args['offset'] == null) {
      offset = 0;
    } else {
      final parsedOffset = parseExactIntArg(args['offset']);
      if (parsedOffset == null || parsedOffset < 0) {
        return _error(toolCallId, 'offset 必须是非负整数');
      }
      offset = parsedOffset;
    }

    try {
      switch (args['action']) {
        case 'list':
          final replies = harness.messages
              .where((m) => m.replyNumber != null)
              .toList();
          return ToolResult(
            toolCallId: toolCallId,
            toolName: name,
            content: jsonEncode({
              'notes': {
                for (final e in harness.memory.notes.entries)
                  '${e.key}': e.value,
              },
              'contextTokensEstimated': harness.contextUsage.tokens,
              'replies': [
                for (final m in replies.skip(offset).take(50))
                  {
                    'number': m.replyNumber,
                    'forgotten': harness.memory.forgottenReplies.contains(
                      m.replyNumber,
                    ),
                    'preview': m.content.substring(
                      0,
                      m.content.length.clamp(0, 100),
                    ),
                  },
              ],
              'totalReplies': replies.length,
            }),
          );
        case 'add_note':
          return _addNotes(toolCallId, args);
        case 'delete_note':
          return _deleteNotes(toolCallId, args);
        case 'forget_reply':
          final resolved = _resolveIds(args);
          if (resolved.error != null) {
            return _error(toolCallId, resolved.error!);
          }
          if (resolved.ids.isEmpty) {
            return _error(toolCallId, '需要回复编号 id 或 ids');
          }
          return ToolResult(
            toolCallId: toolCallId,
            toolName: name,
            content: harness.forgetReplies(resolved.ids),
          );
        case 'read_reply':
          return _readReplies(toolCallId, args, offset);
        case 'export_file':
          return await _exportFile(toolCallId, args);
        case 'pack_assets':
          return await _packAssets(toolCallId, args);
        default:
          return _error(toolCallId, '未知 action');
      }
    } catch (error) {
      return _error(toolCallId, '$error');
    }
  }

  /// 汇总 `text` 与 `texts` 两个参数并逐条保存，单条失败不影响其余
  ToolResult _addNotes(String toolCallId, Map<String, dynamic> args) {
    final texts = <String>[];
    if (args['text'] != null) {
      final raw = args['text'];
      if (raw is! String) return _error(toolCallId, 'text 必须是字符串');
      texts.add(raw);
    }
    final many = args['texts'];
    if (many != null) {
      if (many is! List) return _error(toolCallId, 'texts 必须是字符串数组');
      for (final item in many) {
        if (item is! String) return _error(toolCallId, 'texts 必须是字符串数组');
        texts.add(item);
      }
    }
    if (texts.isEmpty) return _error(toolCallId, '需要 text 或 texts');

    final saved = <int>[];
    final failed = <String>[];
    for (final text in texts) {
      try {
        saved.add(harness.memory.addNote(text));
      } catch (error) {
        failed.add('$error');
      }
    }
    if (saved.isEmpty) return _error(toolCallId, failed.first);
    harness.memoryChanged();
    final buffer = StringBuffer('已保存笔记 ${saved.map((n) => '#$n').join('、')}');
    if (failed.isNotEmpty) {
      buffer.write('；${failed.length} 条失败：${failed.first}');
    }
    buffer.write('\n\n${harness.memory.prompt}');
    return ToolResult(
      toolCallId: toolCallId,
      toolName: name,
      content: buffer.toString(),
    );
  }

  /// 批量删除笔记，全部不存在时按错误返回
  ToolResult _deleteNotes(String toolCallId, Map<String, dynamic> args) {
    final resolved = _resolveIds(args);
    if (resolved.error != null) return _error(toolCallId, resolved.error!);
    final ids = resolved.ids;
    if (ids.isEmpty) return _error(toolCallId, '需要笔记 id 或 ids');
    final removed = harness.memory.deleteNotes(ids);
    if (removed.isEmpty) {
      return _error(toolCallId, '笔记不存在：${ids.map((i) => '#$i').join('、')}');
    }
    harness.memoryChanged();
    final missing = ids.where((i) => !removed.contains(i)).toList();
    final buffer = StringBuffer('已删除笔记 ${removed.map((i) => '#$i').join('、')}');
    if (missing.isNotEmpty) {
      buffer.write('；未找到 ${missing.map((i) => '#$i').join('、')}');
    }
    if (harness.memory.prompt.isNotEmpty) {
      buffer.write('\n\n${harness.memory.prompt}');
    } else {
      buffer.write('\n\n当前无活跃笔记。');
    }
    return ToolResult(
      toolCallId: toolCallId,
      toolName: name,
      content: buffer.toString(),
    );
  }

  /// 按编号读取回复原文，支持一次读取复数回复
  ToolResult _readReplies(
    String toolCallId,
    Map<String, dynamic> args,
    int offset,
  ) {
    final resolved = _resolveIds(args);
    if (resolved.error != null) return _error(toolCallId, resolved.error!);
    final ids = resolved.ids;
    if (ids.isEmpty) return _error(toolCallId, '需要回复编号 id 或 ids');
    final missing = <int>[];
    final blocks = <String>[];
    for (final id in ids) {
      final text = _replyText(id);
      if (text == null) {
        missing.add(id);
        continue;
      }
      blocks.add(
        ids.length == 1 ? '回复 #$id 原文:\n$text' : '===== 回复 #$id =====\n$text',
      );
    }
    if (blocks.isEmpty) {
      return _error(toolCallId, '回复不存在：${missing.map((i) => '#$i').join('、')}');
    }
    final full = blocks.join('\n\n');
    if (offset > full.length) {
      return _error(toolCallId, 'offset 超出原文长度 ${full.length}');
    }
    final end = (offset + 8000).clamp(0, full.length);
    return ToolResult(
      toolCallId: toolCallId,
      toolName: name,
      content:
          '${full.substring(offset, end)}\n[字符 $offset～$end / ${full.length}]'
          '${missing.isEmpty ? '' : '\n未找到：${missing.map((i) => '#$i').join('、')}'}',
    );
  }

  /// 单条回复的完整原文 (正文 + 工具调用 + 工具结果)，不存在时返回 null
  String? _replyText(int id) {
    final message = harness.messages
        .where((m) => m.replyNumber == id)
        .firstOrNull;
    if (message == null) return null;
    final calls = message.toolCalls ?? const <ToolCall>[];
    final callIds = calls.map((c) => c.id).toSet();
    final results = harness.messages
        .where(
          (m) => m.role == AgentRole.tool && callIds.contains(m.toolCallId),
        )
        .map((m) => m.content)
        .join('\n');
    return [
      message.content,
      ...calls.map((c) => jsonEncode(c.toOpenAiJson())),
      if (results.isNotEmpty) results,
    ].join('\n');
  }

  /// 汇总 `id` 与 `ids` 两个参数为去重升序的正整数列表
  ({List<int> ids, String? error}) _resolveIds(Map<String, dynamic> args) {
    final result = <int>{};
    if (args['id'] != null) {
      final parsed = parseExactIntArg(args['id']);
      if (parsed == null || parsed < 1) {
        return (ids: const [], error: 'id 必须是正整数（或正整数数组）');
      }
      result.add(parsed);
    }
    final many = args['ids'];
    if (many != null) {
      if (many is! List) return (ids: const [], error: 'ids 必须是整数数组');
      for (final item in many) {
        final parsed = parseExactIntArg(item);
        if (parsed == null || parsed < 1) {
          return (ids: const [], error: 'ids 必须是正整数（或正整数数组）');
        }
        result.add(parsed);
      }
    }
    return (ids: result.toList()..sort(), error: null);
  }

  /// 将选定的上下文切片导出为工作区 Markdown 或 JSON 文件。
  Future<ToolResult> _exportFile(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final handler = onExportContext;
    if (handler == null) {
      return _error(toolCallId, '当前运行环境未启用上下文文件导出能力');
    }

    final selection = _resolveMessageSelection(args);
    if (selection.error != null) {
      return _error(toolCallId, selection.error!);
    }
    if (selection.messages.isEmpty) {
      return _error(toolCallId, '没有匹配的可导出上下文消息');
    }

    final rawFormat = args['format'];
    if (rawFormat != null && rawFormat is! String) {
      return _error(toolCallId, 'format 必须是字符串（md 或 json）');
    }
    final format = ContextExportFormat.tryParse(rawFormat as String?);
    if (format == null) {
      return _error(toolCallId, 'format 仅支持 md 或 json');
    }

    final pathRes = _readOptionalString(args, 'path');
    if (pathRes.error != null) return _error(toolCallId, pathRes.error!);
    final titleRes = _readOptionalString(args, 'title');
    if (titleRes.error != null) return _error(toolCallId, titleRes.error!);
    final thoughtsRes = _readOptionalBool(
      args,
      'include_thoughts',
      defaultValue: false,
    );
    if (thoughtsRes.error != null) {
      return _error(toolCallId, thoughtsRes.error!);
    }
    final toolsRes = _readOptionalBool(
      args,
      'include_tool_calls',
      defaultValue: true,
    );
    if (toolsRes.error != null) {
      return _error(toolCallId, toolsRes.error!);
    }

    final result = await handler(
      ContextExportRequest(
        messages: selection.messages,
        format: format,
        relativePath: pathRes.value,
        includeThoughts: thoughtsRes.value,
        includeToolCalls: toolsRes.value,
        title: titleRes.value,
      ),
    );

    return ToolResult(
      toolCallId: toolCallId,
      toolName: name,
      content: jsonEncode({
        'status': 'ok',
        'path': result.relativePath,
        'format': format.extension,
        'messageCount': result.messageCount,
        'bytes': result.byteLength,
      }),
    );
  }

  /// 将选定上下文、聊天区图片与画板图片打包为工作区 ZIP 归档。
  Future<ToolResult> _packAssets(
    String toolCallId,
    Map<String, dynamic> args,
  ) async {
    final handler = onPackAssets;
    if (handler == null) {
      return _error(toolCallId, '当前运行环境未启用资产打包能力');
    }

    final includeContextRes = _readOptionalBool(
      args,
      'include_context',
      defaultValue: true,
    );
    if (includeContextRes.error != null) {
      return _error(toolCallId, includeContextRes.error!);
    }
    final includeChatRes = _readOptionalBool(
      args,
      'include_chat_images',
      defaultValue: true,
    );
    if (includeChatRes.error != null) {
      return _error(toolCallId, includeChatRes.error!);
    }
    final includeCanvasRes = _readOptionalBool(
      args,
      'include_canvas_images',
      defaultValue: true,
    );
    if (includeCanvasRes.error != null) {
      return _error(toolCallId, includeCanvasRes.error!);
    }
    if (!includeContextRes.value &&
        !includeChatRes.value &&
        !includeCanvasRes.value) {
      return _error(toolCallId, '至少需要开启一项打包内容（上下文、聊天区图片或画板图片）');
    }

    final selection = _resolveMessageSelection(args);
    if (selection.error != null) {
      return _error(toolCallId, selection.error!);
    }

    final pathRes = _readOptionalString(args, 'path');
    if (pathRes.error != null) return _error(toolCallId, pathRes.error!);
    final titleRes = _readOptionalString(args, 'title');
    if (titleRes.error != null) return _error(toolCallId, titleRes.error!);
    final thoughtsRes = _readOptionalBool(
      args,
      'include_thoughts',
      defaultValue: false,
    );
    if (thoughtsRes.error != null) {
      return _error(toolCallId, thoughtsRes.error!);
    }
    final toolsRes = _readOptionalBool(
      args,
      'include_tool_calls',
      defaultValue: true,
    );
    if (toolsRes.error != null) {
      return _error(toolCallId, toolsRes.error!);
    }
    final canvasLimitRes = _readOptionalPositiveInt(args, 'canvas_limit');
    if (canvasLimitRes.error != null) {
      return _error(toolCallId, canvasLimitRes.error!);
    }

    final result = await handler(
      AssetBundleRequest(
        messages: selection.messages,
        relativePath: pathRes.value,
        includeContext: includeContextRes.value,
        includeThoughts: thoughtsRes.value,
        includeToolCalls: toolsRes.value,
        includeChatImages: includeChatRes.value,
        includeCanvasImages: includeCanvasRes.value,
        canvasLimit: canvasLimitRes.value,
        title: titleRes.value,
      ),
    );
    if (result.messageCount == 0 &&
        result.chatImageCount == 0 &&
        result.canvasImageCount == 0) {
      return _error(toolCallId, '没有可打包的上下文或图片内容');
    }

    return ToolResult(
      toolCallId: toolCallId,
      toolName: name,
      content: jsonEncode({
        'status': 'ok',
        'path': result.relativePath,
        'messageCount': result.messageCount,
        'chatImageCount': result.chatImageCount,
        'canvasImageCount': result.canvasImageCount,
        'bytes': result.byteLength,
        'entries': result.entryPaths,
      }),
    );
  }

  ({List<AgentMessage> messages, String? error}) _resolveMessageSelection(
    Map<String, dynamic> args,
  ) {
    final idsRes = _resolveIds(args);
    if (idsRes.error != null) {
      return (messages: const [], error: idsRes.error);
    }
    final fromTurnRes = _readOptionalPositiveInt(args, 'from_turn');
    if (fromTurnRes.error != null) {
      return (messages: const [], error: fromTurnRes.error);
    }
    final toTurnRes = _readOptionalPositiveInt(args, 'to_turn');
    if (toTurnRes.error != null) {
      return (messages: const [], error: toTurnRes.error);
    }
    final lastTurnsRes = _readOptionalPositiveInt(args, 'last_turns');
    if (lastTurnsRes.error != null) {
      return (messages: const [], error: lastTurnsRes.error);
    }
    if (fromTurnRes.value != null &&
        toTurnRes.value != null &&
        fromTurnRes.value! > toTurnRes.value!) {
      return (messages: const [], error: 'from_turn 不能大于 to_turn');
    }

    final selected = ContextExportFormatter.selectMessages(
      harness.messages,
      fromTurn: fromTurnRes.value,
      toTurn: toTurnRes.value,
      lastTurns: lastTurnsRes.value,
      replyIds: idsRes.ids.isEmpty ? null : idsRes.ids,
    );
    return (messages: selected, error: null);
  }

  ({String? value, String? error}) _readOptionalString(
    Map<String, dynamic> args,
    String key,
  ) {
    final raw = args[key];
    if (raw == null) return (value: null, error: null);
    if (raw is! String) return (value: null, error: '$key 必须是字符串');
    final trimmed = raw.trim();
    return (value: trimmed.isEmpty ? null : trimmed, error: null);
  }

  ({bool value, String? error}) _readOptionalBool(
    Map<String, dynamic> args,
    String key, {
    required bool defaultValue,
  }) {
    final raw = args[key];
    if (raw == null) return (value: defaultValue, error: null);
    if (raw is! bool) return (value: defaultValue, error: '$key 必须是布尔值');
    return (value: raw, error: null);
  }

  ({int? value, String? error}) _readOptionalPositiveInt(
    Map<String, dynamic> args,
    String key,
  ) {
    final raw = args[key];
    if (raw == null) return (value: null, error: null);
    final parsed = parseExactIntArg(raw);
    if (parsed == null || parsed < 1) {
      return (value: null, error: '$key 必须是正整数');
    }
    return (value: parsed, error: null);
  }
}
