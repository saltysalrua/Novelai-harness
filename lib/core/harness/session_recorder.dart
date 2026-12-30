import 'package:novelai_harness/core/harness/types.dart';

/// 消息附件完成外置落盘后的绝对文件路径映射。
class ExternalizedMessageAttachments {
  /// 消息 `images[index]` (0-based，用户消息图片或工具结果多图) -> 已落盘的外置文件绝对路径
  final Map<int, String> userImagePaths;

  /// 工具结果主单图已落盘的外置文件绝对路径
  final String? toolImagePath;

  const ExternalizedMessageAttachments({
    this.userImagePaths = const {},
    this.toolImagePath,
  });

  bool get isEmpty =>
      userImagePaths.isEmpty &&
      (toolImagePath == null || toolImagePath!.isEmpty);
}

/// 支持按当前路径恢复会话检查点的记录器。回溯时只读内存中的快照。
abstract interface class SessionCheckpointReader {
  Map<String, Object?> loadContextState();
}

/// 会话记录器抽象接口。
///
/// 由数据层实现 (SessionLogService)，按 Pi 官方会话格式将对话历史
/// 落盘为 JSONL。核心 Harness 只依赖此抽象，不感知任何 IO 细节。
abstract class SessionRecorder {
  /// 当前活跃会话的稳定标识。
  ///
  /// 同一会话内保持不变 (跨重启续接时沿用旧 ID)，/clear 后更换。
  /// 核心层将其作为 OpenAI 兼容端点的 `prompt_cache_key` 传给 LLM，
  /// 帮助供应商把同一会话的请求路由到同一 KV Cache 分片，提升缓存命中。
  String? get sessionId => null;

  /// 记录一条对话消息 (user / assistant / toolResult)。
  ///
  /// [provider] 与 [model] 仅对 assistant 消息有意义，用于 Pi 格式的
  /// AssistantMessage 元数据字段。
  /// 当消息中的图片被外置到磁盘文件后，记录器在写盘完成后通过
  /// [onAttachmentsExternalized] 回调通知核心层释放内存中的内联 base64。
  void recordMessage(
    AgentMessage message, {
    String? provider,
    String? model,
    void Function(ExternalizedMessageAttachments)? onAttachmentsExternalized,
  });

  /// 记录一次模型切换 (对应 Pi 的 model_change 条目)。
  void recordModelChange(String provider, String modelId);

  /// 记录一次思考强度切换 (对应 Pi 的 thinking_level_change 条目)。
  void recordThinkingLevelChange(String level);

  /// 结束当前会话文件，开启新的空会话 (/clear 时调用)。
  void startNewSession();

  /// 将会话记录的活跃位置回溯到第 [keepCount] 条消息处 (保留前 [keepCount] 条消息)。
  ///
  /// 非破坏性：已落盘的条目不会被删除，之后记录的消息挂到该位置形成兄弟分支，
  /// 旧版本仍可切换回来 (Pi 会话树的 id/parentId 分支语义)。
  void rewindToMessageCount(int keepCount);
}
