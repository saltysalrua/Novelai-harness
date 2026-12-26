import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/tools/character_prompt_tools.dart';
import 'package:novelai_harness/core/harness/tools/danbooru_search_tools.dart';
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

    final shouldRunSequential =
        toolCalls.length <= 1 ||
        toolCalls.any(
          (c) =>
              (tools.get(c.name)?.executionMode ??
                  ToolExecutionMode.sequential) ==
              ToolExecutionMode.sequential,
        );

    if (shouldRunSequential) {
      for (var i = 0; i < toolCalls.length; i++) {
        final call = toolCalls[i];
        final result = await _executeSingle(
          call,
          tools: tools,
          allowedToolNames: allowedToolNames,
          getCurrentPreset: getCurrentPreset,
          isCancelled: isCancelled,
          waitCancellable: waitCancellable,
        );
        final toolMsg = _buildToolMessage(i, call, result, sendEpoch);
        onToolMessage(toolMsg);
        if (!isCancelled()) yield ToolResultEvent(result);
      }
    } else {
      final results = await Future.wait([
        for (final call in toolCalls)
          _executeSingle(
            call,
            tools: tools,
            allowedToolNames: allowedToolNames,
            getCurrentPreset: getCurrentPreset,
            isCancelled: isCancelled,
            waitCancellable: waitCancellable,
          ),
      ]);
      for (var i = 0; i < toolCalls.length; i++) {
        final call = toolCalls[i];
        final result = results[i];
        final toolMsg = _buildToolMessage(i, call, result, sendEpoch);
        onToolMessage(toolMsg);
        if (!isCancelled()) yield ToolResultEvent(result);
      }
    }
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
      imageEpoch: sendEpoch,
    );
  }

  static Future<ToolResult> _executeSingle(
    ToolCall call, {
    required ToolRegistry tools,
    required Set<String> allowedToolNames,
    required AgentPreset Function() getCurrentPreset,
    required bool Function() isCancelled,
    required Future<ToolResult?> Function(Future<ToolResult>) waitCancellable,
  }) async {
    var targetName = call.name;
    var effectiveArgs = call.arguments;
    var tool = tools.get(targetName);
    if (tool == null) {
      final danbooruAction = DanbooruTagsTool.legacyActionForToolName(
        targetName,
      );
      final characterAction = CharacterPromptsTool.legacyActionForToolName(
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
      }
    }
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
        return await tool!.execute(call.id, effectiveArgs);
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
