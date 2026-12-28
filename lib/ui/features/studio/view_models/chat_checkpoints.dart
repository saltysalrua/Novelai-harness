import 'package:novelai_harness/core/harness/types.dart';

/// 对话轮次时刻 (由一次 User 提问以及随后的 Assistant/Tool 回复构成)
class ChatCheckpoint {
  final int index;
  final AgentMessage userMessage;
  final int userMessageIndex;
  final AgentMessage? assistantMessage;
  final int? assistantMessageIndex;
  final List<AgentMessage> toolMessages;

  const ChatCheckpoint({
    required this.index,
    required this.userMessage,
    this.userMessageIndex = -1,
    this.assistantMessage,
    this.assistantMessageIndex,
    this.toolMessages = const [],
  });
}

/// 将消息流按“用户提问 -> 助手/工具回复”聚合成轮次时刻列表 (回溯视图使用)。
///
/// 规则：每条 user 消息开启一个新轮次；其后连续的 assistant/tool 消息归入该轮。
/// 连续两条 user 消息 (如中途被中止的轮次) 会各自成轮。
List<ChatCheckpoint> extractChatCheckpoints(List<AgentMessage> messages) {
  final checkpoints = <ChatCheckpoint>[];

  AgentMessage? currentUser;
  var currentUserIndex = -1;
  AgentMessage? currentAssistant;
  int? currentAssistantIndex;
  final currentTools = <AgentMessage>[];

  void flush() {
    if (currentUser == null) return;
    checkpoints.add(
      ChatCheckpoint(
        index: checkpoints.length + 1,
        userMessage: currentUser!,
        userMessageIndex: currentUserIndex,
        assistantMessage: currentAssistant,
        assistantMessageIndex: currentAssistantIndex,
        toolMessages: List.of(currentTools),
      ),
    );
    currentUser = null;
    currentUserIndex = -1;
    currentAssistant = null;
    currentAssistantIndex = null;
    currentTools.clear();
  }

  for (var i = 0; i < messages.length; i++) {
    final msg = messages[i];
    if (msg.role == AgentRole.user) {
      flush();
      currentUser = msg;
      currentUserIndex = i;
    } else if (msg.role == AgentRole.assistant) {
      currentAssistant = msg;
      currentAssistantIndex = i;
    } else if (msg.role == AgentRole.tool) {
      currentTools.add(msg);
    }
  }
  flush();

  return checkpoints;
}
