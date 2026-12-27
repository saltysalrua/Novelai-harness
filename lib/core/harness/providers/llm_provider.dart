import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/core/harness/types.dart';

/// LLM 流式响应协议异常（如提示词工具调用响应流提前截断）。
class LlmStreamException implements Exception {
  final String message;

  const LlmStreamException(this.message);

  @override
  String toString() => message;
}

/// 供应商额外注入的协议文本，供无 usage 锚点时估算上下文。
abstract interface class LlmRequestOverhead {
  String get requestProtocolPrompt;
}

/// 支持中段 `system_input` 指令、动态工具差量与保缓存禁用工具调用的协议能力接口。
abstract interface class LlmMidConversationCapable {
  /// 当前协议与模型是否原生支持中段 `system_input` 与 `added_tools` / `removed_tools`。
  bool get supportsMidConversationSystemInput;

  /// 发起流式对话，支持在不改写顶层 `tools` 前缀的前提下通过 `tool_choice: "none"` 禁用本轮工具调用。
  Stream<HarnessEvent> streamChatWithOptions({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
    bool disableToolCalling = false,
  });
}

/// LLM 提供商通用接口
abstract class LlmProvider {
  /// 当前使用的模型 ID (用于会话记录元数据)
  String get modelId;

  /// 发起流式对话并生成 Harness 事件流。
  ///
  /// [promptCacheKey] 为会话级稳定缓存路由键 (可为空)：供应商支持时
  /// 用于把同一会话的请求路由到同一 KV Cache 分片 (OpenAI `prompt_cache_key`)。
  Stream<HarnessEvent> streamChat({
    required List<AgentMessage> messages,
    required List<AgentTool> tools,
    double temperature = 0.7,
    String? promptCacheKey,
  });

  /// 释放底层 HTTP 连接池等资源 (注入外部共享 client 时可不关闭)。
  void close() {}
}
