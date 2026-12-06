part of 'studio_view_model.dart';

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

/// 对话流 / ask_user 提问 / 付费确认 / Token 用量记录
mixin _StudioChatMixin on _StudioCore {
  Completer<void>? _chatCompletion;

  /// 立即全局刷新：仅用于低频结构变化 (消息列表变更 / 流开始结束 / 错误等)。
  /// 思考链与正文的高频增量由 [streamingText] 控制器局部刷新，
  /// 不再触发全工作台 notifyListeners()。
  void _notifyNow() => notifyListeners();

  /// 当前 Agent 对话草稿输入文本
  String get chatDraft => _chatDraft;

  /// 回溯后待输入栏套用的草稿；没有待套用内容时为 null。
  ComposerRestore? get composerRestore => _composerRestore;

  /// 输入栏已把该次回溯草稿放进输入框后调用，避免重复套用。
  void acknowledgeComposerRestore(int epoch) {
    if (_composerRestore?.epoch == epoch) {
      _composerRestore = null;
    }
  }

  /// 待插入输入框的词库角色文本事件；没有待插入内容时为 null。
  ComposerInsertion? get composerInsertion => _composerInsertion;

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
    final needsSpace =
        current.isNotEmpty && !RegExp(r'\s$').hasMatch(current);
    final inserted = needsSpace ? ' $mention' : mention;
    updateChatDraft('$current$inserted');
    _composerInsertionEpoch++;
    _composerInsertion = ComposerInsertion(
      epoch: _composerInsertionEpoch,
      text: inserted,
      focus: true,
    );
    notifyListeners();
  }

  /// 将整个词库系列引用 `@[系列:名称] ` 插入到 Agent 输入框草稿并请求聚焦。
  void insertSeriesToChatInput(String seriesName) {
    final trimmed = seriesName.trim();
    if (trimmed.isEmpty) return;
    final mention = '${formatSeriesMention(trimmed)} ';
    final current = _chatDraft;
    final needsSpace =
        current.isNotEmpty && !RegExp(r'\s$').hasMatch(current);
    final inserted = needsSpace ? ' $mention' : mention;
    updateChatDraft('$current$inserted');
    _composerInsertionEpoch++;
    _composerInsertion = ComposerInsertion(
      epoch: _composerInsertionEpoch,
      text: inserted,
      focus: true,
    );
    notifyListeners();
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

  /// 发送对话消息 (支持 Slash 命令行；[images] 为用户粘贴/上传的图片附件，
  /// 仅普通对话路径生效，斜杠指令不支持附带图片)
  @override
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
      reportError(vmL10n.vmChatSlashNoImage, source: AppNoticeSource.agent);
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
        await _handleSlashCommand(trimmed);
      } catch (e) {
        reportError(
          vmL10n.vmChatSlashFailed('$e'),
          source: AppNoticeSource.agent,
        );
      }
      return;
    }

    // 2. 正常 Agent 对话循环 (发出前记录参数快照，供回溯时回滚)
    _isChatStreaming = true;
    _streamingText.reset();
    _errorMessage = null;
    _paramJournal.record(_params);
    notifyListeners();

    final completer = Completer<void>();
    _chatCompletion = completer;

    try {
      final llmContext = resolveLibraryCharactersForMessage(
        trimmed,
        library.entries,
        sanitizeText: _params.textForAgent,
        suppressedImplicitKeys: suppressedImplicitLibraryKeys,
      );
      final stream = _harness.send(
        trimmed,
        temperature: _config.llmTemperature,
        images: images,
        llmContext: llmContext,
      );

      _chatSubscription = stream.listen(
        (event) {
          if (_disposed) return;
          if (event is ThoughtDeltaEvent) {
            // 高频增量：只驱动对话气泡局部刷新 (40ms 批量)
            _streamingText.appendThoughts(event.delta);
          } else if (event is ContentDeltaEvent) {
            _streamingText.appendContent(event.delta);
          } else if (event is TurnStartEvent) {
            // 工具循环每轮开始：清空流式气泡，上一轮正文已作为独立消息
            // 落入列表，若不清会把上一轮文本残留拼进本轮造成“重复语句”
            _streamingText.reset();
            // 上一轮消息已定稿入列，消息列表结构变化需全局通知
            notifyListeners();
          } else if (event is RetryEvent) {
            // 瞬态错误自动重试：在流式气泡顶部提示用户，等待退避后重发
            // (低频但即时可见，局部立即刷新)
            _streamingText.setNotice(
              vmL10n.vmChatRetryNotice(
                event.attempt,
                event.maxAttempts,
                event.reason,
                event.delay.inSeconds > 0
                    ? vmL10n.vmChatRetryDelayed(event.delay.inSeconds)
                    : vmL10n.vmChatRetrySoon,
              ),
            );
          } else if (event is UsageEvent) {
            _recordModelUsage(event.usage);
          } else if (event is CompactionEvent) {
            // 上下文自动压缩完成：状态栏提示 (原始消息仍完整保留在对话流中)
            _statusMessage = vmL10n.vmChatCompacted(
              event.tokensBefore,
              event.tokensAfter,
            );
            _notifyNow();
          } else if (event is ToolResultEvent) {
            _notifyNow();
          } else if (event is ErrorEvent) {
            reportError(
              localizeHarnessError(vmL10n, event),
              source: AppNoticeSource.agent,
              notify: false,
            );
            _notifyNow();
          }
        },
        onError: (e) {
          reportError(
            vmL10n.vmChatError('$e'),
            source: AppNoticeSource.agent,
            notify: false,
          );
          if (!completer.isCompleted) completer.complete();
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      await completer.future;
    } catch (e) {
      reportError(
        vmL10n.vmChatError('$e'),
        source: AppNoticeSource.agent,
        notify: false,
      );
    } finally {
      _chatSubscription = null;
      _chatCompletion = null;
      _isChatStreaming = false;
      if (!_disposed) {
        _streamingText.reset();
        // 先提交最终气泡与停止键状态，不等会话目录扫描/日志落盘。
        _notifyNow();
        await refreshSessions();
      }
    }
  }

  /// 强行中止当前对话生成与工具执行 (ESC 触发)
  @override
  Future<void> abortChat() async {
    if (!_isChatStreaming) return;
    final completion = _chatCompletion;
    _harness.abort();
    final question = _activeQuestionPrompt;
    if (question != null && !question.completer.isCompleted) {
      question.completer.complete(null);
    }
    // 由正常 onDone 收尾，避免 cancel() 等待网络、且不再令 send 的 Future 永久挂起。
    await completion?.future;
    if (_disposed) return;
    _statusMessage = vmL10n.vmChatForceAborted;
    _notifyNow();
  }

  // ------------------------- ask_user 与付费确认 -------------------------

  /// 呈现 AI 提问卡片 (内嵌于 AgentCard 对话流中)
  Future<List<String>?> _presentQuestionsToUser(
    List<AgentQuestion> questions,
  ) async {
    final completer = Completer<List<String>?>();
    _activeQuestionPrompt = AgentQuestionPrompt(
      questions: questions,
      completer: completer,
    );
    notifyListeners();

    try {
      final answers = await completer.future;
      return answers;
    } finally {
      _activeQuestionPrompt = null;
      if (!_disposed) notifyListeners();
    }
  }

  /// 付费生图申请确认 (内嵌于对话流，纯选择按钮，禁止自定义文本框)
  Future<bool> _confirmPaidGeneration({
    required NaiGenerationParams params,
    required int estimatedCost,
  }) async {
    final reasons = buildPaidGenerationReasons(params);
    final reasonText = reasons.isEmpty
        ? vmL10n.vmCostNoOpusQuota
        : reasons.join('、');
    final costText = estimatedCost > 0
        ? vmL10n.vmCostEstimate(estimatedCost)
        : vmL10n.vmCostWillCost;
    final answer = await _presentQuestionsToUser([
      AgentQuestion(
        header: vmL10n.vmCostTitle,
        question: vmL10n.vmCostGenQuestion(reasonText, costText),
        allowCustomInput: false,
        options: [
          AgentQuestionOption(
            label: vmL10n.vmCostGenConfirm,
            description: vmL10n.vmCostGenConfirmDesc,
          ),
          AgentQuestionOption(
            label: vmL10n.vmCostGenCancel,
            description: vmL10n.vmCostGenCancelDesc,
          ),
        ],
      ),
    ]);

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(vmL10n.vmCostGenConfirm);
  }

  /// 付费超分确认 (内嵌于对话流，纯选择按钮)
  Future<bool> _confirmPaidUpscale({
    required int estimatedCost,
    required int inputWidth,
    required int inputHeight,
  }) async {
    final answer = await _presentQuestionsToUser([
      AgentQuestion(
        header: vmL10n.vmCostTitle,
        question: vmL10n.vmCostUpscaleQuestion(
          inputWidth,
          inputHeight,
          estimatedCost,
        ),
        allowCustomInput: false,
        options: [
          AgentQuestionOption(
            label: vmL10n.vmCostUpscaleConfirm,
            description: vmL10n.vmCostUpscaleConfirmDesc,
          ),
          AgentQuestionOption(
            label: vmL10n.vmCostUpscaleCancel,
            description: vmL10n.vmCostUpscaleCancelDesc,
          ),
        ],
      ),
    ]);

    if (answer == null || answer.isEmpty) return false;
    return answer.first.contains(vmL10n.vmCostUpscaleConfirm);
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
    notifyListeners();
  }

  /// 从剩余消息中重新聚合本会话各模型用量 (回溯/清空后调用)
  @override
  void _recomputeSessionUsage() {
    final updatedUsage = <String, TokenUsage>{};
    for (final msg in _harness.messages) {
      if (msg.role == AgentRole.assistant &&
          msg.providerModelKey != null &&
          (msg.usage?.total ?? 0) > 0) {
        final key = displayNameForModelKey(msg.providerModelKey!);
        updatedUsage[key] = (updatedUsage[key] ?? const TokenUsage()).add(
          msg.usage!,
        );
      }
    }
    _sessionModelUsage = updatedUsage;
  }
}
