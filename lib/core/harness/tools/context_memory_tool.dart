import 'dart:convert';

import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_arg_helpers.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 笔记写入与请求侧释放统一经 Harness 状态入口，原始历史只读。
///
/// 所有写操作都同时接受单数与复数参数 (`text`/`texts`、`id`/`ids`)，
/// 一次调用即可处理多条笔记或复数回复，避免逐条往返。
class ContextMemoryTool extends AgentTool {
  final AgentHarness harness;
  ContextMemoryTool(this.harness)
    : super(
        name: 'context_memory',
        label: '上下文与笔记',
        executionMode: ToolExecutionMode.sequential,
        description:
            '管理会话记忆（笔记≤64条，单条≤2000字）。action：list | add_note(text/texts) | '
            'delete_note(id/ids) | forget_reply(id/ids，释放上下文不删历史) | read_reply(id/ids, offset)。批量用数组一次处理。',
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
      final parsedOffset = parseNullableIntArg(args['offset']);
      if (parsedOffset == null || parsedOffset < 0) {
        return _error(toolCallId, 'offset 必须是非负整数');
      }
      offset = parsedOffset;
    }

    try {
      switch (parseTextArg(args['action'])) {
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
      final parsed = parseNullableIntArg(args['id']);
      if (parsed == null || parsed < 1) {
        return (ids: const [], error: 'id 必须是正整数（或正整数数组）');
      }
      result.add(parsed);
    }
    final many = args['ids'];
    if (many != null) {
      if (many is! List) return (ids: const [], error: 'ids 必须是整数数组');
      for (final item in many) {
        final parsed = parseNullableIntArg(item);
        if (parsed == null || parsed < 1) {
          return (ids: const [], error: 'ids 必须是正整数（或正整数数组）');
        }
        result.add(parsed);
      }
    }
    return (ids: result.toList()..sort(), error: null);
  }
}
