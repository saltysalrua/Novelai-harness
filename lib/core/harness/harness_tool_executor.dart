import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/tool_aliases.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// 单轮工具调用调度与执行协作者（含截断熔断、串行/并行调度、取消与权限校验）
abstract final class HarnessToolExecutor {
  /// 执行本轮 [toolCalls]，按原始调用顺序记录消息并产出 [ToolResultEvent]
  static Stream<ToolResultEvent> executeBatch({
    required List<ToolCall> toolCalls,
    required String? truncatedReason,
    required ToolRegistry tools,
    required Set<String> allowedToolNames,
    required AgentPreset Function() getCurrentPreset,
    required int sendEpoch,
    required bool Function() isCancelled,
    required Future<ToolResult?> Function(Future<ToolResult>) waitCancellable,
    required void Function(AgentMessage) onToolMessage,
  }) async* {
    if (truncatedReason != null) {
      for (var i = 0; i < toolCalls.length; i++) {
        final call = toolCalls[i];
        final result = ToolResult(
          toolCallId: call.id,
          toolName: call.name,
          isError: true,
          content: '工具 "${call.name}" 未执行：模型输出触及最大 Token 上限，参数可能被截断。请重新发起完整调用。',
        );
        final toolMsg = AgentMessage(
          id: 'tool_${DateTime.now().microsecondsSinceEpoch}_${i}_${call.id}',
          role: AgentRole.tool,
          content: result.content,
          toolCallId: call.id,
          toolName: call.name,
          isError: result.isError,
          imageEpoch: sendEpoch,
        );
        onToolMessage(toolMsg);
        if (!isCancelled()) yield ToolResultEvent(result);
      }
      return;
    }

    final prepared = [
      for (var i = 0; i < toolCalls.length; i++)
        _prepareToolCall(i, toolCalls[i], tools),
    ];

    final segments = _partitionPreparedCalls(prepared);
    for (final segment in segments) {
      if (segment.length > 1) {
        final results = await Future.wait([
          for (final entry in segment)
            _executePrepared(
              entry,
              allowedToolNames: allowedToolNames,
              getCurrentPreset: getCurrentPreset,
              isCancelled: isCancelled,
              waitCancellable: waitCancellable,
            ),
        ]);
        for (var i = 0; i < segment.length; i++) {
          final entry = segment[i];
          final result = results[i];
          final toolMsg = _buildToolMessage(
            entry.index,
            entry.call,
            result,
            sendEpoch,
          );
          onToolMessage(toolMsg);
          if (!isCancelled()) yield ToolResultEvent(result);
        }
      } else {
        final entry = segment.first;
        final result = await _executePrepared(
          entry,
          allowedToolNames: allowedToolNames,
          getCurrentPreset: getCurrentPreset,
          isCancelled: isCancelled,
          waitCancellable: waitCancellable,
        );
        final toolMsg = _buildToolMessage(
          entry.index,
          entry.call,
          result,
          sendEpoch,
        );
        onToolMessage(toolMsg);
        if (!isCancelled()) yield ToolResultEvent(result);
      }
    }
  }

  static _PreparedToolCall _prepareToolCall(
    int index,
    ToolCall call,
    ToolRegistry tools,
  ) {
    var targetName = call.name;
    var effectiveArgs = call.arguments;
    var tool = tools.get(targetName);
    if (tool == null) {
      final danbooruAction = legacyDanbooruActionForToolName(targetName);
      final characterAction = legacyCharacterPromptActionForToolName(
        targetName,
      );
      final annotationAction = legacyImageAnnotationActionForToolName(
        targetName,
      );
      if (danbooruAction != null && tools.get('danbooru_tags') != null) {
        targetName = 'danbooru_tags';
        tool = tools.get(targetName);
        effectiveArgs = {...call.arguments, 'action': danbooruAction};
      } else if (characterAction != null &&
          tools.get('character_prompts') != null) {
        targetName = 'character_prompts';
        tool = tools.get(targetName);
        effectiveArgs = {...call.arguments, 'action': characterAction};
      } else if (annotationAction != null &&
          tools.get('image_annotations') != null) {
        targetName = 'image_annotations';
        tool = tools.get(targetName);
        effectiveArgs = {...call.arguments, 'action': annotationAction};
      }
    }
    return _PreparedToolCall(
      index: index,
      call: call,
      targetName: targetName,
      tool: tool,
      effectiveArgs: effectiveArgs,
      isParallel: tool?.executionMode == ToolExecutionMode.parallel,
    );
  }

  /// 按原始调用顺序切分为连续分段：相邻并行工具归为一段，串行或未知工具各自形成单调用屏障。
  static List<List<_PreparedToolCall>> _partitionPreparedCalls(
    List<_PreparedToolCall> prepared,
  ) {
    final segments = <List<_PreparedToolCall>>[];
    List<_PreparedToolCall>? currentParallel;
    for (final entry in prepared) {
      if (entry.isParallel) {
        currentParallel ??= <_PreparedToolCall>[];
        currentParallel.add(entry);
      } else {
        if (currentParallel != null) {
          segments.add(currentParallel);
          currentParallel = null;
        }
        segments.add([entry]);
      }
    }
    if (currentParallel != null) {
      segments.add(currentParallel);
    }
    return segments;
  }

  static AgentMessage _buildToolMessage(
    int index,
    ToolCall call,
    ToolResult result,
    int sendEpoch,
  ) {
    return AgentMessage(
      id: 'tool_${DateTime.now().microsecondsSinceEpoch}_${index}_${call.id}',
      role: AgentRole.tool,
      content: result.content,
      toolCallId: call.id,
      toolName: call.name,
      isError: result.isError,
      imageBase64: result.imageBase64,
      imageMimeType: result.imageMimeType,
      images: result.images,
      displayInChat: result.displayInChat,
      sendImageToLlm: result.sendImageToLlm,
      imageEpoch: sendEpoch,
    );
  }

  static Future<ToolResult> _executePrepared(
    _PreparedToolCall entry, {
    required Set<String> allowedToolNames,
    required AgentPreset Function() getCurrentPreset,
    required bool Function() isCancelled,
    required Future<ToolResult?> Function(Future<ToolResult>) waitCancellable,
  }) async {
    final call = entry.call;
    final targetName = entry.targetName;
    final tool = entry.tool;
    final effectiveArgs = entry.effectiveArgs;
    if (isCancelled()) {
      return ToolResult(
        toolCallId: call.id,
        toolName: call.name,
        content: '用户已中断，工具调用未完成。',
        isError: true,
      );
    }
    if (tool == null) {
      return ToolResult(
        toolCallId: call.id,
        toolName: call.name,
        content: '错误：未知工具 "${call.name}"',
        isError: true,
      );
    }
    if (!allowedToolNames.contains(targetName) ||
        !getCurrentPreset().isToolEnabled(targetName)) {
      return ToolResult(
        toolCallId: call.id,
        toolName: call.name,
        content: '错误：当前预设未启用工具 "${call.name}"，未执行。',
        isError: true,
      );
    }
    Future<ToolResult> executeSafely() async {
      try {
        return await tool.execute(call.id, effectiveArgs);
      } catch (e) {
        return ToolResult(
          toolCallId: call.id,
          toolName: call.name,
          content: '工具 "${call.name}" 执行异常: $e',
          isError: true,
        );
      }
    }

    return await waitCancellable(executeSafely()) ??
        ToolResult(
          toolCallId: call.id,
          toolName: call.name,
          content: '用户已中断；已启动的外部操作可能仍在执行。',
          isError: true,
        );
  }
}

class _PreparedToolCall {
  final int index;
  final ToolCall call;
  final String targetName;
  final AgentTool? tool;
  final Map<String, dynamic> effectiveArgs;
  final bool isParallel;

  const _PreparedToolCall({
    required this.index,
    required this.call,
    required this.targetName,
    required this.tool,
    required this.effectiveArgs,
    required this.isParallel,
  });
}
