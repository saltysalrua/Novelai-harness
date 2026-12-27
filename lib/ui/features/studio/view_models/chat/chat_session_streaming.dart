part of 'chat_session_controller.dart';

mixin _ChatSessionStreamingMixin on _ChatSessionCore {
  String? _libraryContext(String text, Set<String> suppressedKeys) {
    final index = _host.promptLibraryMentionIndex;
    return resolveLibraryCharactersForMessage(
      text,
      index.entries,
      index: index,
      sanitizeText: _host.params.textForAgent,
      suppressedImplicitKeys: suppressedKeys,
    );
  }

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
    final llmContext = _libraryContext(trimmed, suppressedImplicitLibraryKeys);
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

    if (trimmed.startsWith('/')) {
      await _dispatchSlashCommandSafely(trimmed);
      return;
    }

    await _runAgentChatStream(
      trimmed,
      images: images,
      suppressedImplicitLibraryKeys: suppressedImplicitLibraryKeys,
    );
  }

  Future<void> _dispatchSlashCommandSafely(String command) async {
    try {
      await _host.dispatchSlashCommand(command);
    } catch (e) {
      _host.reportError(
        _host.l10n.vmChatSlashFailed('$e'),
        source: AppNoticeSource.agent,
      );
    }
  }

  Future<void> _runAgentChatStream(
    String trimmed, {
    List<AgentMessageImage>? images,
    required Set<String> suppressedImplicitLibraryKeys,
  }) async {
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
      final llmContext = _libraryContext(
        trimmed,
        suppressedImplicitLibraryKeys,
      );
      final stream = _harness.send(
        trimmed,
        temperature: _host.config.llmTemperature,
        images: images,
        llmContext: llmContext,
      );

      _chatSubscription = stream.listen(
        (event) => _handleHarnessEvent(event, attemptReasons),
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
      await _finalizeChatStream();
    }
  }

  void _handleHarnessEvent(HarnessEvent event, List<String> attemptReasons) {
    if (isDisposed) return;
    if (event is ThoughtDeltaEvent) {
      if (_streamingAssistantMsgId != null) {
        _streamingText.appendThoughts(event.delta);
      }
    } else if (event is ContentDeltaEvent) {
      if (_streamingAssistantMsgId != null) {
        _streamingText.appendContent(event.delta);
      }
    } else if (event is TurnStartEvent) {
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
      _handleHarnessRetryEvent(event, attemptReasons);
    } else if (event is UsageEvent) {
      _recordModelUsage(event.usage);
    } else if (event is CompactionEvent) {
      _host.setStatusMessage(
        _host.l10n.vmChatCompacted(event.tokensBefore, event.tokensAfter),
      );
      _broadcastLocal();
    } else if (event is ToolResultEvent) {
      attemptReasons.clear();
      _resetStreamingIfCommitted();
      _broadcastLocal();
    } else if (event is ErrorEvent) {
      _handleHarnessErrorEvent(event, attemptReasons);
    }
  }

  void _handleHarnessRetryEvent(RetryEvent event, List<String> attemptReasons) {
    final failedAttempt = (event.attempt - 1).clamp(1, event.maxAttempts);
    final reason = event.reason.trim();
    if (reason.isNotEmpty) {
      attemptReasons.add('#$failedAttempt: $reason');
    }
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
  }

  void _handleHarnessErrorEvent(ErrorEvent event, List<String> attemptReasons) {
    final localized = localizeHarnessError(_host.l10n, event);
    var cardMessage = localized;
    if (event.code == HarnessErrorCode.contextWindowInsufficient) {
      final colonIdx = event.error.indexOf(': ');
      if (colonIdx >= 0 && colonIdx + 2 < event.error.length) {
        final providerDetail = event.error.substring(colonIdx + 2).trim();
        if (providerDetail.isNotEmpty && !localized.contains(providerDetail)) {
          cardMessage = '$localized\n$providerDetail';
        }
      }
    }
    _recordModelError(cardMessage, attemptReasons: attemptReasons);
    _host.reportError(localized, source: AppNoticeSource.agent, notify: false);
    _broadcastLocal();
  }

  Future<void> _finalizeChatStream() async {
    _chatSubscription = null;
    _chatCompletion = null;
    _isChatStreaming = false;
    _streamingAssistantMsgId = null;
    if (!isDisposed) {
      _streamingText.reset();
      // 先提交最终气泡与停止键状态，不等会话目录扫描/日志落盘。
      unawaited(_configService.saveActiveSessionId(currentSessionId));
      _broadcastLocal();
      await refreshSessions();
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
    if (completion != null) {
      await completion.future;
    } else {
      _isChatStreaming = false;
    }
    if (isDisposed) return;
    _host.setStatusMessage(_host.l10n.vmChatForceAborted);
    _broadcastLocal();
  }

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
  @override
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
}
