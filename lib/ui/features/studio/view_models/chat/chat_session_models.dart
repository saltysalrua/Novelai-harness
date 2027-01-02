part of 'chat_session_controller.dart';

/// 回溯后放回输入框的一次草稿 (文本 + 图片/视频附件 + 文本文件附件)。
class ComposerRestore {
  final int epoch;
  final String text;
  final List<AgentMessageImage> images;
  final List<AgentMessageFile> files;

  const ComposerRestore({
    required this.epoch,
    required this.text,
    required this.images,
    this.files = const [],
  });
}

/// 单次回溯操作的结果与撤回快照（供 UI 展示撤回提醒并一键恢复原路径）。
class RewindOutcome {
  final String? sessionId;
  final String? previousLeafEntryId;
  final List<AgentMessage> previousMessages;
  final NaiGenerationParams previousParams;
  final bool paramsRewound;
  final String previousDraft;
  final bool restoredToInput;

  /// 被收起并保留在历史分支中的后续消息条数（不含被放回输入框的该条用户消息本身）
  final int hiddenMessageCount;

  /// 被收起并保留在历史分支中的后续用户轮次数
  final int hiddenTurnCount;

  /// 是否已在会话树中保留为可切换分支
  final bool hasSavedBranch;

  const RewindOutcome({
    required this.sessionId,
    required this.previousLeafEntryId,
    required this.previousMessages,
    required this.previousParams,
    required this.paramsRewound,
    required this.previousDraft,
    required this.restoredToInput,
    required this.hiddenMessageCount,
    required this.hiddenTurnCount,
    required this.hasSavedBranch,
  });
}

/// 词库角色发送到输入框的一次文本插入请求。
class ComposerInsertion {
  final int epoch;
  final String text;
  final bool focus;

  const ComposerInsertion({
    required this.epoch,
    required this.text,
    this.focus = true,
  });
}

/// Agent 对话卡片内嵌展示的模型调用错误记录（仅 UI 展示态，不写入 LLM 对话协议历史）。
class ChatModelError {
  final String message;
  final String? modelLabel;
  final List<String> attemptReasons;
  final DateTime occurredAt;

  const ChatModelError({
    required this.message,
    this.modelLabel,
    this.attemptReasons = const [],
    required this.occurredAt,
  });
}

/// 排队发送的对话输入展示快照（隔离 UI 对 `AgentHarness` 内部 `QueuedAgentInput` 的依赖）。
class QueuedChatInputView {
  final String id;
  final String text;
  final int imageCount;
  final int fileCount;
  final bool isSteering;

  const QueuedChatInputView({
    required this.id,
    required this.text,
    required this.imageCount,
    this.fileCount = 0,
    required this.isSteering,
  });
}

/// 上下文用量展示快照（隔离 UI 对 `context_memory.dart` 的依赖）。
class ChatContextUsageSnapshot {
  final int tokens;
  final int window;
  final int noteCount;
  final bool compacting;
  final String? error;

  const ChatContextUsageSnapshot({
    required this.tokens,
    required this.window,
    required this.noteCount,
    required this.compacting,
    this.error,
  });

  double get fraction => window <= 0 ? 0.0 : (tokens / window).clamp(0.0, 1.0);
}

/// 会话级提示词缓存健康度展示快照（隔离 UI 对 `providers/cache_stats.dart` 的依赖）。
class SessionCacheHealthSnapshot {
  final int activeTurns;
  final double? activeHitRate;
  final int midSessionResets;
  final int missCount;
  final int missedTokens;
  final String? lastMissReason;

  const SessionCacheHealthSnapshot({
    required this.activeTurns,
    required this.activeHitRate,
    required this.midSessionResets,
    required this.missCount,
    required this.missedTokens,
    required this.lastMissReason,
  });
}

/// 交互式提问卡片单个选项展示快照。
class ActiveQuestionOptionView {
  final String label;
  final String? description;

  const ActiveQuestionOptionView({required this.label, this.description});
}

/// 交互式提问卡片单个问题展示快照。
class ActiveQuestionItemView {
  final String question;
  final String? header;
  final bool multiSelect;
  final bool allowCustomInput;
  final List<ActiveQuestionOptionView> options;

  const ActiveQuestionItemView({
    required this.question,
    this.header,
    this.multiSelect = false,
    this.allowCustomInput = true,
    required this.options,
  });
}

/// 当前挂起的交互式提问展示快照（隔离 UI 对 `tools/ask_user_tool.dart` 的依赖）。
class ActiveQuestionView {
  final List<ActiveQuestionItemView> questions;
  final bool isPayment;

  const ActiveQuestionView({required this.questions, this.isPayment = false});
}

/// 只翻译应用内置错误；供应商返回的详情与协议原文保持不变。
String localizeHarnessError(AppLocalizations l10n, ErrorEvent event) =>
    switch (event.code) {
      HarnessErrorCode.providerNotConfigured =>
        l10n.vmChatProviderNotConfigured,
      HarnessErrorCode.apiKeyMissing => l10n.vmChatApiKeyMissing,
      HarnessErrorCode.contextWindowInsufficient =>
        l10n.vmChatContextWindowInsufficient,
      HarnessErrorCode.modelRequestFailed => l10n.vmChatModelRequestFailed,
      null => event.error,
    };

/// 对话与会话领域控制器的宿主最小接口。
abstract interface class ChatSessionHost {
  AppConfig get config;
  NaiGenerationParams get params;
  AppLocalizations get l10n;
  PromptLibraryMentionIndex get promptLibraryMentionIndex;
  ThinkingEffort get currentThinkingEffort;

  void setThinkingEffortQuietly(ThinkingEffort effort);
  void rebuildHarnessAndTools();
  void updateParams(NaiGenerationParams newParams);
  void setStatusMessage(String? message);
  void clearErrorMessage();
  void reportError(
    String message, {
    AppNoticeSource source = AppNoticeSource.agent,
    bool notify = true,
  });
  String displayNameForModelKey(String key);
  Future<void> recordSessionTombstones(Iterable<String> sessionIds);
  Future<SlashDispatchResult> dispatchSlashCommand(String command);
  void requestGlobalNotify();
}
