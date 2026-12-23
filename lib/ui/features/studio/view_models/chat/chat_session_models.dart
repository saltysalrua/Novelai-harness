part of 'chat_session_controller.dart';

/// 回溯后放回输入框的一次草稿 (文本 + 图片附件)。
class ComposerRestore {
  final int epoch;
  final String text;
  final List<AgentMessageImage> images;

  const ComposerRestore({
    required this.epoch,
    required this.text,
    required this.images,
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
  List<PromptComboEntry> get promptLibraryEntries;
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
  Future<void> dispatchSlashCommand(String command);
  void requestGlobalNotify();
}
