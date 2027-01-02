import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:novelai_harness/core/harness/agent_harness.dart';
import 'package:novelai_harness/core/harness/context_memory.dart';
import 'package:novelai_harness/core/harness/presets/agent_preset.dart';
import 'package:novelai_harness/core/harness/providers/cache_stats.dart';
import 'package:novelai_harness/core/harness/tools/ask_user_tool.dart'
    show AgentQuestion, AgentQuestionOption, AgentQuestionPrompt;
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/core/utils/debounced_action.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/services/config_service.dart';
import 'package:novelai_harness/data/services/notification_history_service.dart';
import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/session_turn_graph_builder.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/data/services/workspace/workspace_command_policy.dart';
import 'package:novelai_harness/data/tools/novelai_tools.dart'
    show buildPaidGenerationReasons;
import 'package:novelai_harness/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:novelai_harness/ui/core/async_request_guard.dart';
import 'package:novelai_harness/ui/core/safe_change_notifier_mixin.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart'
    show kMaxChatFileAttachments, kMaxChatImageAttachments;
import 'package:novelai_harness/ui/features/studio/view_models/param_snapshot_journal.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_catalog.dart';
import 'package:novelai_harness/ui/features/studio/view_models/slash_command_dispatcher.dart';
import 'package:novelai_harness/ui/features/studio/view_models/streaming_controllers.dart';
import 'package:novelai_harness/ui/features/studio/view_models/sync/sync_change_bus.dart';

part 'chat_session_history.dart';
part 'chat_session_models.dart';
part 'chat_session_prompts.dart';
part 'chat_session_streaming.dart';

/// Agent 对话流、输入框草稿、会话管理与消息树回溯独立领域控制器。
///
/// 通知隔离策略：
/// - 高频思考链/正文增量交由 [streamingText] 局部刷新；
/// - 消息结构变化、会话切换/刷新/回溯、提问卡片、思考块展开与草稿插入仅触发本控制器
///   [notifyListeners]，不广播根 `StudioViewModel`，避免左栏与中间画板无关重建。
class ChatSessionController extends ChangeNotifier
    with
        SafeChangeNotifierMixin,
        _ChatSessionCore,
        _ChatSessionStreamingMixin,
        _ChatSessionPromptsMixin,
        _ChatSessionHistoryMixin,
        _ChatSessionBranchMixin {
  ChatSessionController({
    required ChatSessionHost host,
    required AgentHarness harness,
    required SessionLogService sessionLog,
    required UsageLedgerService usageLedger,
    required ConfigService configService,
    SyncChangeBus? syncChangeBus,
  }) {
    _host = host;
    _harness = harness;
    _sessionLog = sessionLog;
    _usageLedger = usageLedger;
    _configService = configService;
    _syncChangeBus = syncChangeBus;
  }

  @override
  void dispose() {
    markDisposed();
    // 先释放挂起的交互式等待 Completer，防止工具调用栈永久悬挂
    final queued = _questionQueue.toList(growable: false);
    _questionQueue.clear();
    _activeQuestionPrompt = null;
    _activeQuestionView = null;
    for (final entry in queued) {
      entry.timeoutTimer?.cancel();
      entry.timeoutTimer = null;
      if (!entry.prompt.completer.isCompleted) {
        entry.prompt.completer.complete(null);
      }
    }
    final chatCompletion = _chatCompletion;
    _chatCompletion = null;
    if (chatCompletion != null && !chatCompletion.isCompleted) {
      chatCompletion.complete();
    }
    _chatDraftSaveDebounce.dispose();
    unawaited(_chatSubscription?.cancel());
    _streamingText.dispose();
    super.dispose();
  }
}

mixin _ChatSessionCore on SafeChangeNotifierMixin {
  late final ChatSessionHost _host;
  late final AgentHarness _harness;
  late final SessionLogService _sessionLog;
  late final UsageLedgerService _usageLedger;
  late final ConfigService _configService;
  late final SyncChangeBus? _syncChangeBus;

  Future<void> abortChat({bool discardQueuedInputs = false});
  Future<void> refreshSessions({bool notify = true});
  void _recomputeSessionUsage();
  void _publishComposerRestore(
    String text,
    List<AgentMessageImage> images, [
    List<AgentMessageFile> files = const [],
  ]);

  /// 工作台参数时间轴快照账本 (回溯历史时刻时一并回滚生图参数)
  final ParamSnapshotJournal _paramJournal = ParamSnapshotJournal();

  /// 流式对话瞬态文本控制器：思考链/正文/重试提示增量只驱动对话气泡局部刷新
  final StreamingTextController _streamingText = StreamingTextController();

  /// 已保存的会话列表
  List<SessionInfo> _sessions = [];
  final Set<String> _softDeletedSessionIds = <String>{};

  /// 本会话内各模型 (provider/model) 的累计 Token 用量 (悬停模型选择器时展示)
  Map<String, TokenUsage> _sessionModelUsage = {};

  /// 当前正在进行的对话流订阅 (支持 ESC 强行终止)
  StreamSubscription<HarnessEvent>? _chatSubscription;
  Completer<void>? _chatCompletion;
  bool _isChatStreaming = false;
  bool _abortedCurrentStream = false;
  bool _discardQueuedInputsOnFinalize = false;
  bool _isThinkingExpanded = false;

  /// 当前 `_streamingText` 正在累积的助手消息 ID；
  /// 一旦该消息写入 `_harness.messages`（如进入工具执行或回复落库），立即清零流式缓冲避免重复渲染。
  String? _streamingAssistantMsgId;

  /// Agent 对话草稿输入文本
  String _chatDraft = '';
  late final DebouncedAction _chatDraftSaveDebounce = DebouncedAction(
    delay: const Duration(milliseconds: 300),
    isAlive: () => isAlive,
  );

  /// 回溯后待放回输入框的草稿。输入栏消费后清空，避免会话切换后重复套用。
  ComposerRestore? _composerRestore;
  final AsyncRequestGuard _composerRestoreGuard = AsyncRequestGuard();

  /// 词库角色快捷插入到输入框的一次文本插入事件。
  ComposerInsertion? _composerInsertion;
  final AsyncRequestGuard _composerInsertionGuard = AsyncRequestGuard();

  final Queue<_QueuedQuestionPrompt> _questionQueue =
      Queue<_QueuedQuestionPrompt>();
  AgentQuestionPrompt? _activeQuestionPrompt;
  ActiveQuestionView? _activeQuestionView;

  void _syncActiveQuestionFromQueue() {
    final head = _questionQueue.isEmpty ? null : _questionQueue.first;
    _activeQuestionPrompt = head?.prompt;
    _activeQuestionView = head?.view;
  }

  void _cancelChatAbortableQuestions() {
    if (_questionQueue.isEmpty) return;
    final toCancel = _questionQueue
        .where((entry) => entry.cancelOnChatAbort)
        .toList(growable: false);
    if (toCancel.isEmpty) return;
    for (final entry in toCancel) {
      entry.timeoutTimer?.cancel();
      entry.timeoutTimer = null;
      _questionQueue.remove(entry);
      if (!entry.prompt.completer.isCompleted) {
        entry.prompt.completer.complete(null);
      }
    }
    _syncActiveQuestionFromQueue();
  }

  ChatModelError? _lastModelError;
  final AsyncRequestGuard _sessionNavigationGuard = AsyncRequestGuard();

  // 导览演示会话覆盖层（纯内存只读展示，退出导览即彻底清除，绝不写入磁盘或污染真实会话）
  List<AgentMessage>? _tourDemoMessages;
  SessionInfo? _tourDemoSessionInfo;
  ChatContextUsageSnapshot? _tourDemoContextUsage;
  Map<String, TokenUsage>? _tourDemoModelUsage;

  bool get isTourDemoActive => _tourDemoMessages != null;

  /// 开启工作台导览预设对话演示（纯内存，不持久化，退出后无痕还原）。
  void startTourDemoSession(AppLocalizations l10n) {
    final now = DateTime.now();
    final activeProvider = _host.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final providerName = activeProvider.name.trim().isNotEmpty
        ? activeProvider.name.trim()
        : 'AI';
    final modelId = activeModel.id.trim().isNotEmpty
        ? activeModel.id.trim()
        : 'demo-model';
    final modelKey = '$providerName/$modelId';
    const turn1Usage = TokenUsage(
      input: 4200,
      output: 380,
      cacheRead: 7600,
      cacheReadReported: true,
    );
    const turn2Usage = TokenUsage(
      input: 2100,
      output: 240,
      cacheRead: 11800,
      cacheReadReported: true,
    );

    final demoMessages = <AgentMessage>[
      AgentMessage(
        id: 'tour_demo_user_1',
        role: AgentRole.user,
        content: l10n.studioTourDemoUser1,
        createdAt: now.subtract(const Duration(minutes: 4)),
      ),
      AgentMessage(
        id: 'tour_demo_assistant_1_tool',
        role: AgentRole.assistant,
        thoughts: l10n.studioTourDemoThought1,
        toolCalls: const <ToolCall>[
          ToolCall(
            id: 'tour_demo_call_1',
            name: 'update_studio_parameters',
            arguments: <String, dynamic>{
              'width': 832,
              'height': 1216,
              'steps': 28,
            },
          ),
        ],
        provider: providerName,
        model: modelId,
        createdAt: now.subtract(const Duration(minutes: 3, seconds: 50)),
      ),
      AgentMessage(
        id: 'tour_demo_tool_1',
        role: AgentRole.tool,
        toolCallId: 'tour_demo_call_1',
        toolName: 'update_studio_parameters',
        content: '{"ok":true,"width":832,"height":1216,"steps":28}',
        createdAt: now.subtract(const Duration(minutes: 3, seconds: 48)),
      ),
      AgentMessage(
        id: 'tour_demo_assistant_1_reply',
        role: AgentRole.assistant,
        content: l10n.studioTourDemoAssistant1,
        usage: turn1Usage,
        provider: providerName,
        model: modelId,
        createdAt: now.subtract(const Duration(minutes: 3, seconds: 40)),
      ),
      AgentMessage(
        id: 'tour_demo_user_2',
        role: AgentRole.user,
        content: l10n.studioTourDemoUser2,
        createdAt: now.subtract(const Duration(minutes: 1, seconds: 20)),
      ),
      AgentMessage(
        id: 'tour_demo_assistant_2_reply',
        role: AgentRole.assistant,
        content: l10n.studioTourDemoAssistant2,
        usage: turn2Usage,
        provider: providerName,
        model: modelId,
        createdAt: now.subtract(const Duration(minutes: 1, seconds: 5)),
      ),
    ];

    final demoSessionInfo = SessionInfo(
      id: '__studio_tour_demo__',
      filePath: '',
      title: l10n.studioTourDemoSessionTitle,
      createdAt: now.subtract(const Duration(minutes: 4)),
      lastModified: now,
      messageCount: 4,
      preview: l10n.studioTourDemoUser1,
      provider: providerName,
      modelId: modelId,
      totalTokens: turn1Usage.total + turn2Usage.total,
      isActive: true,
    );

    const demoContextUsage = ChatContextUsageSnapshot(
      tokens: 18400,
      window: 128000,
      noteCount: 2,
      compacting: false,
    );

    final demoModelUsage = <String, TokenUsage>{
      modelKey: turn1Usage.add(turn2Usage),
    };

    _tourDemoMessages = List<AgentMessage>.unmodifiable(demoMessages);
    _tourDemoSessionInfo = demoSessionInfo;
    _tourDemoContextUsage = demoContextUsage;
    _tourDemoModelUsage = Map<String, TokenUsage>.unmodifiable(demoModelUsage);
    _broadcastLocal();
  }

  /// 结束工作台导览预设对话演示并无痕还原真实会话视图。
  void endTourDemoSession() {
    if (_tourDemoMessages == null &&
        _tourDemoSessionInfo == null &&
        _tourDemoContextUsage == null &&
        _tourDemoModelUsage == null) {
      return;
    }
    _tourDemoMessages = null;
    _tourDemoSessionInfo = null;
    _tourDemoContextUsage = null;
    _tourDemoModelUsage = null;
    _broadcastLocal();
  }

  // ------------------------- Getters -------------------------

  bool get isChatStreaming => _isChatStreaming;

  List<QueuedAgentInput> get queuedSteeringInputs =>
      _harness.queuedSteeringInputs;
  List<QueuedAgentInput> get queuedFollowUpInputs =>
      _harness.queuedFollowUpInputs;

  /// 排队发送的消息展示快照（先插队项、后顺延项）。
  List<QueuedChatInputView> get queuedInputViews => [
    for (final item in _harness.queuedSteeringInputs)
      QueuedChatInputView(
        id: item.id,
        text: item.text,
        imageCount: item.images?.length ?? 0,
        fileCount: item.files?.length ?? 0,
        isSteering: true,
      ),
    for (final item in _harness.queuedFollowUpInputs)
      QueuedChatInputView(
        id: item.id,
        text: item.text,
        imageCount: item.images?.length ?? 0,
        fileCount: item.files?.length ?? 0,
        isSteering: false,
      ),
  ];

  /// 流式对话瞬态文本控制器 (视图局部监听用)
  StreamingTextController get streamingText => _streamingText;

  String get currentStreamingContent => _streamingText.content;

  /// 对话卡思考块全局展开开关 (Ctrl+O 切换)
  bool get isThinkingExpanded => _isThinkingExpanded;

  List<AgentMessage> get messages => _tourDemoMessages ?? _harness.messages;
  ContextUsage get contextUsage => _harness.contextUsage;

  /// 上下文用量展示快照（供 UI 胶囊渲染，隔离 `context_memory.dart`）。
  ChatContextUsageSnapshot get contextUsageSnapshot {
    final demoUsage = _tourDemoContextUsage;
    if (demoUsage != null) return demoUsage;
    final u = _harness.contextUsage;
    return ChatContextUsageSnapshot(
      tokens: u.tokens,
      window: u.window,
      noteCount: u.noteCount,
      compacting: u.compacting,
      error: u.error,
    );
  }

  /// 分析当前会话消息的提示词缓存健康度（供 UI 悬浮提示渲染，隔离 `cache_stats.dart`）。
  SessionCacheHealthSnapshot analyzeSessionCacheHealth() {
    final source = _tourDemoMessages ?? _harness.messages;
    final health = SessionCacheHealth.analyze(source);
    return SessionCacheHealthSnapshot(
      activeTurns: health.activeTurns,
      activeHitRate: health.activeHitRate,
      midSessionResets: health.midSessionResets,
      missCount: health.missCount,
      missedTokens: health.missedTokens,
      lastMissReason: health.lastMissReason,
    );
  }

  AgentPreset get currentPreset => _harness.currentPreset;

  /// 已保存的全部会话列表
  List<SessionInfo> get sessions {
    final base = _softDeletedSessionIds.isEmpty
        ? _sessions
        : _sessions.where((s) => !_softDeletedSessionIds.contains(s.id));
    final demo = _tourDemoSessionInfo;
    if (demo == null) {
      return List.unmodifiable(base);
    }
    return List.unmodifiable(<SessionInfo>[
      demo,
      ...base.where((s) => s.id != demo.id),
    ]);
  }

  /// 当前会话已授权 Agent 只读访问的历史会话集合（sessionId -> 标题）
  Map<String, String> get referencedSessions =>
      _harness.memory.referencedSessions;

  /// 授权 Agent 只读访问指定历史会话，并按需挂载二级 `context_memory` 工具与持久化上下文。
  void grantSessionReference(String sessionId, String title) {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty) return;
    _harness.memory.grantSessionAccess(trimmed, title);
    _harness.mountSecondaryTools(const ['context_memory']);
    _harness.memoryChanged();
    _broadcastLocal();
  }

  /// 撤销对指定历史会话的只读访问授权。
  void revokeSessionReference(String sessionId) {
    if (_harness.memory.revokeSessionAccess(sessionId)) {
      _harness.memoryChanged();
      _broadcastLocal();
    }
  }

  /// 当前活跃会话 ID
  String? get currentSessionId =>
      _tourDemoSessionInfo?.id ?? _sessionLog.currentSessionId;

  AgentQuestionPrompt? get activeQuestionPrompt => _activeQuestionPrompt;
  ActiveQuestionView? get activeQuestionView => _activeQuestionView;

  /// 提交当前挂起的交互式提问答案。
  void submitActiveQuestion(List<String> answers) {
    _activeQuestionPrompt?.submit(answers);
  }

  /// 取消当前挂起的交互式提问。
  void cancelActiveQuestion() {
    _activeQuestionPrompt?.cancel();
  }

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
      Map.unmodifiable(_tourDemoModelUsage ?? _sessionModelUsage);

  /// 当前 Agent 对话草稿输入文本
  String get chatDraft => _chatDraft;

  /// 回溯后待输入栏套用的草稿；没有待套用内容时为 null。
  ComposerRestore? get composerRestore => _composerRestore;

  /// 待插入输入框的词库角色文本事件；没有待插入内容时为 null。
  ComposerInsertion? get composerInsertion => _composerInsertion;

  // ------------------------- 内部广播 -------------------------

  void _broadcastLocal() {
    notifyListeners();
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
    if (_chatDraftSaveDebounce.isActive) {
      _chatDraftSaveDebounce.cancel();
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
    _composerInsertion = ComposerInsertion(
      epoch: _composerInsertionGuard.next(),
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
    _composerInsertion = ComposerInsertion(
      epoch: _composerInsertionGuard.next(),
      text: inserted,
      focus: true,
    );
    _broadcastLocal();
  }

  /// 更新 Agent 对话草稿输入文本 (300ms 防抖落盘)
  void updateChatDraft(String draft) {
    if (_chatDraft == draft) return;
    _chatDraft = draft;
    _chatDraftSaveDebounce.schedule(() {
      unawaited(_configService.saveChatDraft(_chatDraft));
    });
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
}
