import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/context_memory.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/tools/ask_user_tool.dart'
    show AgentQuestion, AgentQuestionOption, AgentQuestionPrompt;
import 'package:novelai_harness/core/harness/tools/novelai_tools.dart'
    show buildPaidGenerationReasons;
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/prompt_library_mention.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:novelai_harness/ui/features/studio/view_models/param_snapshot_journal.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/sync_change_bus.dart';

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

/// Agent 对话流、输入框草稿、会话管理与消息树回溯独立领域控制器。
///
/// 通知隔离策略：
/// - 高频思考链/正文增量交由 [streamingText] 局部刷新；
/// - 消息结构变化、会话切换/刷新/回溯、提问卡片、思考块展开与草稿插入仅触发本控制器
///   [notifyListeners]，不广播根 `StudioViewModel`，避免左栏与中间画板无关重建。
class ChatSessionController extends ChangeNotifier {
  ChatSessionController({
    required this._host,
    required this._harness,
    required this._sessionLog,
    required this._usageLedger,
    required this._configService,
    this._syncChangeBus,
  });

  final ChatSessionHost _host;
  final AgentHarness _harness;
  final SessionLogService _sessionLog;
  final UsageLedgerService _usageLedger;
  final ConfigService _configService;
  final SyncChangeBus? _syncChangeBus;

  /// 工作台参数时间轴快照账本 (回溯历史时刻时一并回滚生图参数)
  final ParamSnapshotJournal _paramJournal = ParamSnapshotJournal();

  /// 流式对话瞬态文本控制器：思考链/正文/重试提示增量只驱动对话气泡局部刷新
  final StreamingTextController _streamingText = StreamingTextController();

  /// 已保存的会话列表
  List<SessionInfo> _sessions = [];

  /// 本会话内各模型 (provider/model) 的累计 Token 用量 (悬停模型选择器时展示)
  Map<String, TokenUsage> _sessionModelUsage = {};

  /// 当前正在进行的对话流订阅 (支持 ESC 强行终止)
  StreamSubscription<HarnessEvent>? _chatSubscription;
  Completer<void>? _chatCompletion;
  bool _isChatStreaming = false;
  bool _isThinkingExpanded = false;

  /// 当前 `_streamingText` 正在累积的助手消息 ID；
  /// 一旦该消息写入 `_harness.messages`（如进入工具执行或回复落库），立即清零流式缓冲避免重复渲染。
  String? _streamingAssistantMsgId;

  /// Agent 对话草稿输入文本
  String _chatDraft = '';
  Timer? _chatDraftSaveTimer;

  /// 回溯后待放回输入框的草稿。输入栏消费后清空，避免会话切换后重复套用。
  ComposerRestore? _composerRestore;
  int _composerRestoreEpoch = 0;

  /// 词库角色快捷插入到输入框的一次文本插入事件。
  ComposerInsertion? _composerInsertion;
  int _composerInsertionEpoch = 0;

  AgentQuestionPrompt? _activeQuestionPrompt;
  ChatModelError? _lastModelError;
  int _sessionNavigationEpoch = 0;
  bool _disposed = false;

  // ------------------------- Getters -------------------------

  bool get isChatStreaming => _isChatStreaming;

  int get queuedSteeringCount => _harness.steeringQueueLength;
  int get queuedFollowUpCount => _harness.followUpQueueLength;
  List<QueuedAgentInput> get queuedSteeringInputs =>
      _harness.queuedSteeringInputs;
  List<QueuedAgentInput> get queuedFollowUpInputs =>
      _harness.queuedFollowUpInputs;

  /// 流式对话瞬态文本控制器 (视图局部监听用)
  StreamingTextController get streamingText => _streamingText;

  String get currentStreamingThoughts => _streamingText.thoughts;
  String get currentStreamingContent => _streamingText.content;

  /// 流式请求重试提示 (流式气泡顶部展示)
  String? get streamingRetryNotice => _streamingText.notice;

  /// 对话卡思考块全局展开开关 (Ctrl+O 切换)
  bool get isThinkingExpanded => _isThinkingExpanded;

  List<AgentMessage> get messages => _harness.messages;
  ContextUsage get contextUsage => _harness.contextUsage;
  AgentPreset get currentPreset => _harness.currentPreset;

  /// 已保存的全部会话列表
  List<SessionInfo> get sessions => List.unmodifiable(_sessions);

  /// 当前活跃会话 ID
  String? get currentSessionId => _sessionLog.currentSessionId;

  /// 当前活跃会话元数据
  SessionInfo? get currentSessionInfo {
    final id = currentSessionId;
    if (id == null) return null;
    for (final s in _sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  AgentQuestionPrompt? get activeQuestionPrompt => _activeQuestionPrompt;

  /// 最近一次模型调用失败的卡片内联错误（新发消息 / 切换会话 / 手动关闭时自动清空）
  ChatModelError? get lastModelError => _lastModelError;

  /// 关闭当前 Agent 卡片内的模型错误提示
  void dismissModelError() {
    if (_lastModelError == null) return;
    _lastModelError = null;
    _broadcastLocal();
  }

  String? _resolveCurrentModelLabel() {
    final provider = _harness.providerLabel?.trim();
    final model = _harness.provider?.modelId.trim();
    if (provider != null &&
        provider.isNotEmpty &&
        model != null &&
        model.isNotEmpty) {
      return _host.displayNameForModelKey('$provider/$model');
    }
    if (model != null && model.isNotEmpty) return model;
    if (provider != null && provider.isNotEmpty) return provider;
    final activeProvider = _host.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final providerName = activeProvider.name.trim().isNotEmpty
        ? activeProvider.name.trim()
        : activeProvider.id.trim();
    final modelName = activeModel.name.trim().isNotEmpty
        ? activeModel.name.trim()
        : activeModel.id.trim();
    if (providerName.isNotEmpty && modelName.isNotEmpty) {
      return '$providerName / $modelName';
    }
    if (modelName.isNotEmpty) return modelName;
    if (providerName.isNotEmpty) return providerName;
    return null;
  }

  void _recordModelError(
    String message, {
    List<String> attemptReasons = const [],
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    _lastModelError = ChatModelError(
      message: trimmed,
      modelLabel: _resolveCurrentModelLabel(),
      attemptReasons: List<String>.unmodifiable(attemptReasons),
      occurredAt: DateTime.now(),
    );
  }

  /// 本会话内各模型 (provider/model) 的累计 Token 用量
  Map<String, TokenUsage> get sessionModelUsage =>
      Map.unmodifiable(_sessionModelUsage);

  /// 当前 Agent 对话草稿输入文本
  String get chatDraft => _chatDraft;

  /// 回溯后待输入栏套用的草稿；没有待套用内容时为 null。
  ComposerRestore? get composerRestore => _composerRestore;

  /// 待插入输入框的词库角色文本事件；没有待插入内容时为 null。
  ComposerInsertion? get composerInsertion => _composerInsertion;

  // ------------------------- 内部广播 -------------------------

  void _broadcastLocal() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// 宿主或斜杠指令写入系统/信息消息或变更上下文状态时通知对话视图刷新。
  void notifyMessagesChanged() {
    _resetStreamingIfCommitted();
    _broadcastLocal();
  }

  bool _isMessageCommitted(String messageId) {
    final list = _harness.messages;
    for (var i = list.length - 1; i >= 0; i--) {
      if (list[i].id == messageId) return true;
    }
    return false;
  }

  void _resetStreamingIfCommitted() {
    final id = _streamingAssistantMsgId;
    if (id == null) return;
    if (_isMessageCommitted(id)) {
      _streamingAssistantMsgId = null;
      _streamingText.reset();
    }
  }

  // ------------------------- 初始化与草稿生命周期 -------------------------

  /// 启动阶段恢复持久化草稿（不触发落盘）
  void restoreChatDraft(String draft) {
    _chatDraft = draft;
  }

  /// 重置参数回溯时间轴基线
  void resetParamJournal(NaiGenerationParams params) {
    _paramJournal.reset(params);
  }

  /// 启动阶段恢复最近会话快照与用量
  void restoreSessionSnapshot(
    SessionSnapshot snapshot,
    Map<String, Object?> contextState,
  ) {
    _lastModelError = null;
    if (snapshot.messages.isNotEmpty) {
      _harness.setMessages(snapshot.messages);
      _harness.restoreContextState(contextState);
      _sessionModelUsage = {
        for (final e in snapshot.sessionUsage.entries)
          _host.displayNameForModelKey(e.key): e.value,
      };
    }
    _broadcastLocal();
  }

  /// `/clear` 斜杠指令清空当前会话消息与用量
  void clearChatState() {
    _lastModelError = null;
    _harness.clearMessages();
    _sessionModelUsage = {};
    _paramJournal.reset(_host.params);
    unawaited(_configService.saveActiveSessionId(currentSessionId));
    _broadcastLocal();
  }

  /// 关闭窗口前冲刷未落盘的对话草稿
  Future<void> flushChatDraftIfDirty() async {
    final draftTimer = _chatDraftSaveTimer;
    if (draftTimer != null && draftTimer.isActive) {
      draftTimer.cancel();
      _chatDraftSaveTimer = null;
      await _configService.saveChatDraft(_chatDraft);
    }
  }

  // ------------------------- 输入框草稿与思考展开 -------------------------

  /// Ctrl+O: 切换对话卡思考块全局展开/折叠
  void toggleThinkingExpanded() {
    _isThinkingExpanded = !_isThinkingExpanded;
    _broadcastLocal();
  }

  /// 输入栏已把该次回溯草稿放进输入框后调用，避免重复套用。
  void acknowledgeComposerRestore(int epoch) {
    if (_composerRestore?.epoch == epoch) {
      _composerRestore = null;
    }
  }

  /// 输入栏已把该次文本插入到输入框后调用，避免重复插入。
  void acknowledgeComposerInsertion(int epoch) {
    if (_composerInsertion?.epoch == epoch) {
      _composerInsertion = null;
    }
  }

  /// 将任意词库条目引用 `@[标题] ` 插入到 Agent 输入框草稿并请求聚焦。
  void insertComboToChatInput(PromptComboEntry combo) {
    final mention = '${formatCharacterMention(combo.title)} ';
    final current = _chatDraft;
    final needsSpace = current.isNotEmpty && !RegExp(r'\s$').hasMatch(current);
    final inserted = needsSpace ? ' $mention' : mention;
    updateChatDraft('$current$inserted');
    _composerInsertionEpoch++;
    _composerInsertion = ComposerInsertion(
      epoch: _composerInsertionEpoch,
      text: inserted,
      focus: true,
    );
    _broadcastLocal();
  }

  /// 将整个词库系列引用 `@[系列:名称] ` 插入到 Agent 输入框草稿并请求聚焦。
  void insertSeriesToChatInput(String seriesName) {
    final trimmed = seriesName.trim();
    if (trimmed.isEmpty) return;
    final mention = '${formatSeriesMention(trimmed)} ';
    final current = _chatDraft;
    final needsSpace = current.isNotEmpty && !RegExp(r'\s$').hasMatch(current);
    final inserted = needsSpace ? ' $mention' : mention;
    updateChatDraft('$current$inserted');
    _composerInsertionEpoch++;
    _composerInsertion = ComposerInsertion(
      epoch: _composerInsertionEpoch,
      text: inserted,
      focus: true,
    );
    _broadcastLocal();
  }

  /// 兼容旧名：将词库角色引用 `@[标题] ` 插入到 Agent 输入框草稿。
  void insertCharacterToChatInput(PromptComboEntry combo) =>
      insertComboToChatInput(combo);

  /// 更新 Agent 对话草稿输入文本 (300ms 防抖落盘)
  void updateChatDraft(String draft) {
    if (_chatDraft == draft) return;
    _chatDraft = draft;
    _chatDraftSaveTimer?.cancel();
    _chatDraftSaveTimer = Timer(const Duration(milliseconds: 300), () {
      _configService.saveChatDraft(_chatDraft);
    });
  }

  // ------------------------- 对话流 -------------------------

  /// 在对话流运行中排入纠偏（steering）或顺延（follow-up）输入。
  /// 未在运行时返回 false，调用方可退回常规 [sendChatMessage]。
  bool enqueueChatMessage(
    String text, {
    List<AgentMessageImage>? images,
    Set<String> suppressedImplicitLibraryKeys = const {},
    bool steering = false,
  }) {
    if (!_isChatStreaming || !_harness.isRunning) return false;
    final trimmed = text.trim();
    final hasImages = images != null && images.isNotEmpty;
    if (trimmed.isEmpty && !hasImages) return false;
    if (trimmed.startsWith('/')) {
      _host.reportError(
        _host.l10n.vmChatSlashNoImage,
        source: AppNoticeSource.agent,
      );
      return false;
    }
    final llmContext = resolveLibraryCharactersForMessage(
      trimmed,
      _host.promptLibraryEntries,
      sanitizeText: _host.params.textForAgent,
      suppressedImplicitKeys: suppressedImplicitLibraryKeys,
    );
    if (steering) {
      _harness.enqueueSteering(trimmed, images: images, llmContext: llmContext);
    } else {
      _harness.enqueueFollowUp(trimmed, images: images, llmContext: llmContext);
    }
    _broadcastLocal();
    return true;
  }

  /// 将等待回复结束后发送的队列消息提前至「下一次工具调用结束后立即发送」
  bool promoteQueuedMessageToSteering(String id) {
    final ok = _harness.promoteFollowUpToSteering(id);
    if (ok) _broadcastLocal();
    return ok;
  }

  /// 取消并移除指定排队消息
  bool removeQueuedMessage(String id) {
    final ok = _harness.removeQueuedInput(id);
    if (ok) _broadcastLocal();
    return ok;
  }

  /// 发送对话消息 (支持 Slash 命令行；[images] 为用户粘贴/上传的图片附件，
  /// 仅普通对话路径生效，斜杠指令不支持附带图片)
  Future<void> sendChatMessage(
    String text, {
    List<AgentMessageImage>? images,
    Set<String> suppressedImplicitLibraryKeys = const {},
  }) async {
    final trimmed = text.trim();
    final hasImages = images != null && images.isNotEmpty;
    if (trimmed.isEmpty && !hasImages) return;

    // 斜杠指令不支持附带图片
    if (trimmed.startsWith('/') && hasImages) {
      _host.reportError(
        _host.l10n.vmChatSlashNoImage,
        source: AppNoticeSource.agent,
      );
      return;
    }

    // 流式进行中禁止重入：并发监听会往同一流式缓冲写入，造成重复文本
    if (_isChatStreaming) return;

    // 发送消息后清空草稿
    _chatDraft = '';
    _chatDraftSaveTimer?.cancel();
    unawaited(_configService.saveChatDraft(''));

    // 1. 处理 Slash 指令 (指令内部可能发起网络请求，统一兜底避免未捕获异常)
    if (trimmed.startsWith('/')) {
      try {
        await _host.dispatchSlashCommand(trimmed);
      } catch (e) {
        _host.reportError(
          _host.l10n.vmChatSlashFailed('$e'),
          source: AppNoticeSource.agent,
        );
      }
      return;
    }

    // 2. 正常 Agent 对话循环 (发出前记录参数快照，供回溯时回滚)
    _isChatStreaming = true;
    _streamingAssistantMsgId = null;
    _lastModelError = null;
    _streamingText.reset();
    _host.clearErrorMessage();
    _paramJournal.record(_host.params);
    _broadcastLocal();

    final completer = Completer<void>();
    _chatCompletion = completer;
    final attemptReasons = <String>[];

    try {
      final llmContext = resolveLibraryCharactersForMessage(
        trimmed,
        _host.promptLibraryEntries,
        sanitizeText: _host.params.textForAgent,
        suppressedImplicitKeys: suppressedImplicitLibraryKeys,
      );
      final stream = _harness.send(
        trimmed,
        temperature: _host.config.llmTemperature,
        images: images,
        llmContext: llmContext,
      );

      _chatSubscription = stream.listen(
        (event) {
          if (_disposed) return;
          if (event is ThoughtDeltaEvent) {
            // 高频增量：只驱动对话气泡局部刷新 (40ms 批量)；
            // 若本轮消息已落库（如进入工具调用），忽略迟到微任务尾部避免污染流式缓冲
            if (_streamingAssistantMsgId != null) {
              _streamingText.appendThoughts(event.delta);
            }
          } else if (event is ContentDeltaEvent) {
            if (_streamingAssistantMsgId != null) {
              _streamingText.appendContent(event.delta);
            }
          } else if (event is TurnStartEvent) {
            // 工具循环每轮开始：记录本轮目标消息 ID 并复位流式气泡；
            // 若极速同步流下该消息已落库，则保持空态避免重复渲染
            _streamingAssistantMsgId = _isMessageCommitted(event.messageId)
                ? null
                : event.messageId;
            _streamingText.reset();
            _broadcastLocal();
          } else if (event is TurnEndEvent) {
            attemptReasons.clear();
            _lastModelError = null;
            if (_streamingAssistantMsgId == event.finalMessage.id) {
              _streamingAssistantMsgId = null;
              _streamingText.reset();
            }
            _broadcastLocal();
          } else if (event is RetryEvent) {
            final failedAttempt = (event.attempt - 1).clamp(
              1,
              event.maxAttempts,
            );
            final reason = event.reason.trim();
            if (reason.isNotEmpty) {
              attemptReasons.add('#$failedAttempt: $reason');
            }
            // 瞬态错误自动重试：在流式气泡顶部提示用户，等待退避后重发
            _streamingText.setNotice(
              _host.l10n.vmChatRetryNotice(
                event.attempt,
                event.maxAttempts,
                event.reason,
                event.delay.inSeconds > 0
                    ? _host.l10n.vmChatRetryDelayed(event.delay.inSeconds)
                    : _host.l10n.vmChatRetrySoon,
              ),
            );
          } else if (event is UsageEvent) {
            _recordModelUsage(event.usage);
          } else if (event is CompactionEvent) {
            // 上下文自动压缩完成：状态栏提示 (原始消息仍完整保留在对话流中)
            _host.setStatusMessage(
              _host.l10n.vmChatCompacted(event.tokensBefore, event.tokensAfter),
            );
            _broadcastLocal();
          } else if (event is ToolResultEvent) {
            attemptReasons.clear();
            _resetStreamingIfCommitted();
            _broadcastLocal();
          } else if (event is ErrorEvent) {
            final localized = localizeHarnessError(_host.l10n, event);
            var cardMessage = localized;
            if (event.code == HarnessErrorCode.contextWindowInsufficient) {
              final colonIdx = event.error.indexOf(': ');
              if (colonIdx >= 0 && colonIdx + 2 < event.error.length) {
                final providerDetail = event.error
                    .substring(colonIdx + 2)
                    .trim();
                if (providerDetail.isNotEmpty &&
                    !localized.contains(providerDetail)) {
                  cardMessage = '$localized\n$providerDetail';
                }
              }
            }
            _recordModelError(cardMessage, attemptReasons: attemptReasons);
            _host.reportError(
              localized,
              source: AppNoticeSource.agent,
              notify: false,
            );
            _broadcastLocal();
          }
        },
        onError: (Object e) {
          final msg = _host.l10n.vmChatError('$e');
          _recordModelError(msg, attemptReasons: attemptReasons);
          _host.reportError(msg, source: AppNoticeSource.agent, notify: false);
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      await completer.future;
    } catch (e) {
      final msg = _host.l10n.vmChatError('$e');
      _recordModelError(msg, attemptReasons: attemptReasons);
      _host.reportError(msg, source: AppNoticeSource.agent, notify: false);
    } finally {
      _chatSubscription = null;
      _chatCompletion = null;
      _isChatStreaming = false;
      _streamingAssistantMsgId = null;
      if (!_disposed) {
        _streamingText.reset();
        // 先提交最终气泡与停止键状态，不等会话目录扫描/日志落盘。
        unawaited(_configService.saveActiveSessionId(currentSessionId));
        _broadcastLocal();
        await refreshSessions();
      }
    }
  }

  /// 强行中止当前对话生成与工具执行 (ESC 触发)
  Future<void> abortChat() async {
    if (!_isChatStreaming) return;
    final completion = _chatCompletion;
    _harness.abort();
    final question = _activeQuestionPrompt;
    if (question != null && !question.completer.isCompleted) {
      question.completer.complete(null);
    }
    // 由正常 onDone 收尾，避免 cancel() 等待网络、且不再令 send 的 Future 永久挂起。
    if (completion != null) {
      await completion.future;
    } else {
      _isChatStreaming = false;
    }
    if (_disposed) return;
    _host.setStatusMessage(_host.l10n.vmChatForceAborted);
    _broadcastLocal();
  }

  // ------------------------- ask_user 与付费确认 -------------------------

  /// 呈现 AI 提问卡片 (内嵌于 AgentCard 对话流中)
  Future<List<String>?> presentQuestionsToUser(
    List<AgentQuestion> questions, {
    bool isPayment = false,
  }) async {
    final completer = Completer<List<String>?>();
    _activeQuestionPrompt = AgentQuestionPrompt(
      questions: questions,
      completer: completer,
      isPayment: isPayment,
    );
    _broadcastLocal();

    try {
      final answers = await completer.future;
      return answers;
    } finally {
      _activeQuestionPrompt = null;
      if (!_disposed) _broadcastLocal();
    }
  }

  /// 付费生图申请确认 (内嵌于对话流，纯选择按钮，禁止自定义文本框)
  Future<bool> confirmPaidGeneration({
    required NaiGenerationParams params,
    required int estimatedCost,
  }) async {
    final reasons = buildPaidGenerationReasons(params);
    final reasonText = reasons.isEmpty
        ? _host.l10n.vmCostNoOpusQuota
        : reasons.join('、');
    final costText = estimatedCost > 0
        ? _host.l10n.vmCostEstimate(estimatedCost)
        : _host.l10n.vmCostWillCost;
    final answer = await presentQuestionsToUser([
      AgentQuestion(
        header: _host.l10n.vmCostTitle,
        question: _host.l10n.vmCostGenQuestion(reasonText, costText),
        allowCustomInput: false,
        options: [
          AgentQuestionOption(
            label: _host.l10n.vmCostGenConfirm,
            description: _host.l10n.vmCostGenConfirmDesc,
          ),
          AgentQuestionOption(
            label: _host.l10n.vmCostGenCancel,
            description: _host.l10n.vmCostGenCancelDesc,
          ),
        ],
      ),
    ], isPayment: true);

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(_host.l10n.vmCostGenConfirm);
  }

  /// 付费超分确认 (内嵌于对话流，纯选择按钮)
  Future<bool> confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
  }) async {
    final answer = await presentQuestionsToUser([
      AgentQuestion(
        header: _host.l10n.vmCostTitle,
        question: _host.l10n.vmCostUpscaleQuestion(
          inputWidth,
          inputHeight,
          estimatedCost,
        ),
        allowCustomInput: false,
        options: [
          AgentQuestionOption(
            label: _host.l10n.vmCostUpscaleConfirm,
            description: _host.l10n.vmCostUpscaleConfirmDesc,
          ),
          AgentQuestionOption(
            label: _host.l10n.vmCostUpscaleCancel,
            description: _host.l10n.vmCostUpscaleCancelDesc,
          ),
        ],
      ),
    ], isPayment: true);

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(_host.l10n.vmCostUpscaleConfirm);
  }

  // ------------------------- Token 用量 -------------------------

  /// 记录一次模型响应的 Token 用量: 会话内聚合 + 持久化账本
  void _recordModelUsage(TokenUsage usage) {
    final providerId = _harness.providerLabel ?? 'unknown';
    final modelId = _harness.provider?.modelId ?? 'unknown';
    final key = '$providerId/$modelId';
    _sessionModelUsage[key] = (_sessionModelUsage[key] ?? const TokenUsage())
        .add(usage);
    _usageLedger.record(
      key: 'usage_${DateTime.now().microsecondsSinceEpoch}',
      provider: providerId,
      model: modelId,
      usage: usage,
    );
    _broadcastLocal();
  }

  /// 从剩余消息中重新聚合本会话各模型用量 (回溯/清空后调用)
  void _recomputeSessionUsage() {
    final updatedUsage = <String, TokenUsage>{};
    for (final msg in _harness.messages) {
      if (msg.role == AgentRole.assistant &&
          msg.providerModelKey != null &&
          (msg.usage?.total ?? 0) > 0) {
        final key = _host.displayNameForModelKey(msg.providerModelKey!);
        updatedUsage[key] = (updatedUsage[key] ?? const TokenUsage()).add(
          msg.usage!,
        );
      }
    }
    _sessionModelUsage = updatedUsage;
  }

  // ------------------------- 会话列表 / 切换 / 新建 / 删除 / 回溯 -------------------------

  /// 刷新会话列表（[notify] 为 false 时由组合调用方在末尾统一触发一次通知）
  Future<void> refreshSessions({bool notify = true}) async {
    if (_disposed || !_sessionLog.isInitialized) return;
    _sessions = await _sessionLog.listSessions();
    if (_disposed) return;
    if (notify) {
      _broadcastLocal();
    }
  }

  /// 切换至指定会话
  Future<void> switchSession(String sessionId) async {
    final epoch = ++_sessionNavigationEpoch;
    if (_isChatStreaming) {
      await abortChat();
    }
    _harness.memoryChanged();
    await _sessionLog.flushWrites();
    if (epoch != _sessionNavigationEpoch) return;
    final snapshot = await _sessionLog.loadSessionAsync(sessionId);
    if (epoch != _sessionNavigationEpoch) return;
    var thinkingEffortChanged = false;
    if (snapshot != null) {
      _harness.setMessages(snapshot.messages);
      _harness.restoreContextState(_sessionLog.loadContextState());
      _sessionModelUsage = {
        for (final e in snapshot.sessionUsage.entries)
          _host.displayNameForModelKey(e.key): e.value,
      };
      if (snapshot.thinkingLevel != null) {
        final effort = _host.config.activeLlmProvider.activeModel
            .normalizeThinkingEffort(
              ThinkingEffort.fromId(snapshot.thinkingLevel),
            );
        if (effort != _host.currentThinkingEffort) {
          _host.setThinkingEffortQuietly(effort);
          // 恢复的思考强度必须重建 Provider，否则只刷新 UI 不生效
          _host.rebuildHarnessAndTools();
          thinkingEffortChanged = true;
        }
      }
      _host.setStatusMessage(
        _host.l10n.vmSessionSwitched(snapshot.sessionTitle ?? sessionId),
      );
    } else {
      _harness.setMessages([]);
      _harness.restoreContextState(_sessionLog.loadContextState());
      _sessionModelUsage = {};
    }
    unawaited(_configService.saveActiveSessionId(currentSessionId));
    // 新时间线：以当前工作台参数为基线重新起算
    _paramJournal.reset(_host.params);
    _composerRestore = null;
    _lastModelError = null;
    await refreshSessions(notify: false);
    _broadcastLocal();
    if (thinkingEffortChanged) {
      _host.requestGlobalNotify();
    }
  }

  /// 创建全新会话
  Future<void> createNewSession({String? title}) async {
    final epoch = ++_sessionNavigationEpoch;
    if (_isChatStreaming) {
      await abortChat();
    }
    _harness.memoryChanged();
    if (epoch != _sessionNavigationEpoch) return;
    await _sessionLog.createSession(title: title);
    if (epoch != _sessionNavigationEpoch) return;
    _harness.setMessages([]);
    _sessionModelUsage = {};
    _paramJournal.reset(_host.params);
    _composerRestore = null;
    _lastModelError = null;
    unawaited(_configService.saveActiveSessionId(currentSessionId));
    _host.setStatusMessage(_host.l10n.vmSessionCreated);
    await refreshSessions(notify: false);
    _broadcastLocal();
  }

  /// 删除指定会话
  Future<void> deleteSession(String sessionId) => deleteSessions([sessionId]);

  /// 批量删除只扫描并刷新一次；先中止当前会话，避免删除后又被流式记录重新写回。
  Future<void> deleteSessions(Iterable<String> sessionIds) async {
    final ids = sessionIds.toSet();
    if (ids.isEmpty) return;
    _sessionNavigationEpoch++;
    final isCurrent = ids.contains(currentSessionId);
    if (isCurrent && _isChatStreaming) await abortChat();
    if (isCurrent) _harness.memoryChanged();
    await _sessionLog.deleteSessions(ids);
    await _host.recordSessionTombstones(ids);
    _syncChangeBus?.markDirty(SyncChangeSource.sessions);
    if (isCurrent) {
      final remaining = await _sessionLog.listSessions();
      if (remaining.isNotEmpty) {
        await switchSession(remaining.first.id);
      } else {
        await createNewSession();
      }
    } else {
      await refreshSessions(notify: false);
    }
    _host.setStatusMessage(_host.l10n.vmSessionDeleted);
    _broadcastLocal();
  }

  /// 重命名指定会话
  Future<void> renameSession(String sessionId, String newTitle) async {
    await _sessionLog.renameSession(sessionId, newTitle);
    await refreshSessions();
  }

  /// 回退到指定历史消息。
  ///
  /// 用户消息：截断该条及之后的对话，文本和图片放回输入框，不发送。
  /// 其他消息：保留该条，只丢弃其后的内容。
  Future<void> rewindToMessage(String messageId) async {
    if (_isChatStreaming) {
      await abortChat();
    }

    AgentMessage? target;
    for (final msg in _harness.messages) {
      if (msg.id == messageId) {
        target = msg;
        break;
      }
    }
    if (target == null) return;

    final targetTime = target.createdAt;
    final restoreToInput =
        target.role == AgentRole.user || target.isUserSystemInstruction;
    final removed = restoreToInput
        ? _harness.rewindBeforeMessage(messageId)
        : null;
    final truncated = restoreToInput
        ? removed != null
        : _harness.rewindToMessage(messageId);
    if (!truncated) return;

    final restoredParams = _paramJournal.stateAt(targetTime);
    if (restoredParams != null) {
      _paramJournal.truncateAfter(targetTime);
    }
    if (removed != null) {
      final restoredText = removed.isUserSystemInstruction
          ? '/sys ${removed.content}'
          : removed.content;
      _publishComposerRestore(restoredText, removed.images);
    }
    var paramsRewound = false;
    if (restoredParams != null) {
      _host.updateParams(restoredParams);
      paramsRewound = true;
    }
    _recomputeSessionUsage();
    _lastModelError = null;
    _host.setStatusMessage(
      restoreToInput
          ? (paramsRewound
                ? _host.l10n.vmRewindToInputWithParams
                : _host.l10n.vmRewindToInput)
          : (paramsRewound
                ? _host.l10n.vmRewindChatAndParams
                : _host.l10n.vmRewindChatOnly),
    );
    // 先把截断结果交回界面，会话目录刷新放后台，避免确认回溯时停在回溯页。
    _broadcastLocal();
    unawaited(refreshSessions());
  }

  void _publishComposerRestore(String text, List<AgentMessageImage> images) {
    _composerRestoreEpoch++;
    _composerRestore = ComposerRestore(
      epoch: _composerRestoreEpoch,
      text: text,
      images: List<AgentMessageImage>.unmodifiable(images),
    );
    _chatDraft = text;
    _chatDraftSaveTimer?.cancel();
    unawaited(_configService.saveChatDraft(text));
  }

  @visibleForTesting
  void setMessagesForTesting(List<AgentMessage> messages) {
    _harness.setMessages(messages);
    _broadcastLocal();
  }

  @visibleForTesting
  void setChatStreamingForTesting(bool streaming) {
    _isChatStreaming = streaming;
    _broadcastLocal();
  }

  @override
  void dispose() {
    _disposed = true;
    // 先释放挂起的交互式等待 Completer，防止工具调用栈永久悬挂
    final activeQuestion = _activeQuestionPrompt;
    _activeQuestionPrompt = null;
    if (activeQuestion != null && !activeQuestion.completer.isCompleted) {
      activeQuestion.completer.complete(null);
    }
    final chatCompletion = _chatCompletion;
    _chatCompletion = null;
    if (chatCompletion != null && !chatCompletion.isCompleted) {
      chatCompletion.complete();
    }
    _chatDraftSaveTimer?.cancel();
    _chatSubscription?.cancel();
    _streamingText.dispose();
    super.dispose();
  }
}
