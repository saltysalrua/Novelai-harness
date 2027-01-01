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

  String? _buildUserLlmContext(
    String text,
    Set<String> suppressedKeys,
    List<AgentMessageImage>? images,
  ) {
    final libraryCtx = _libraryContext(text, suppressedKeys);
    final mediaCtx = _chatMediaWorkspaceHint(images);
    if (libraryCtx == null || libraryCtx.isEmpty) return mediaCtx;
    if (mediaCtx == null || mediaCtx.isEmpty) return libraryCtx;
    return '$libraryCtx\n$mediaCtx';
  }

  String? _chatMediaWorkspaceHint(List<AgentMessageImage>? images) {
    if (images == null || images.isEmpty) return null;
    final items = <String>[];
    for (var i = 0; i < images.length; i++) {
      // 倒序编号与 workspace_media_bridge(import_from_chat) 约定一致（0=本条消息最后一张）
      final reverseIdx = images.length - 1 - i;
      final img = images[i];
      final label = img.fileName?.trim().isNotEmpty == true
          ? img.fileName!.trim()
          : (img.isVideo || img.isVideoStoryboard
                ? 'video_$reverseIdx'
                : 'image_$reverseIdx');
      items.add('#$reverseIdx: $label');
    }
    return '[对话媒体附件: ${items.join(', ')}。'
        '如需在工作区代码中读取原始文件，请调用 workspace_media_bridge(action="import_from_chat", chat_image_index=N) 导入至工作区。]';
  }

  /// 在对话流运行中排入纠偏（steering）或顺延（follow-up）输入。
  /// 未在运行时返回 false，调用方可退回常规 [sendChatMessage]。
  bool enqueueChatMessage(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    Set<String> suppressedImplicitLibraryKeys = const {},
    bool steering = false,
  }) {
    if (!_isChatStreaming || !_harness.isRunning) return false;
    final trimmed = text.trim();
    final hasImages = images != null && images.isNotEmpty;
    final hasFiles = files != null && files.isNotEmpty;
    if (trimmed.isEmpty && !hasImages && !hasFiles) return false;
    if (trimmed.startsWith('/')) {
      _host.reportError(
        _host.l10n.vmChatSlashNoImage,
        source: AppNoticeSource.agent,
      );
      return false;
    }
    final llmContext = _buildUserLlmContext(
      trimmed,
      suppressedImplicitLibraryKeys,
      images,
    );
    if (steering) {
      _harness.enqueueSteering(
        trimmed,
        images: images,
        files: files,
        llmContext: llmContext,
      );
    } else {
      _harness.enqueueFollowUp(
        trimmed,
        images: images,
        files: files,
        llmContext: llmContext,
      );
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

  /// 发送对话消息 (支持 Slash 命令行；[images]/[files] 为用户粘贴/上传的媒体与文本文件附件，
  /// 仅普通对话路径生效，斜杠指令不支持附带附件)
  Future<void> sendChatMessage(
    String text, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    Set<String> suppressedImplicitLibraryKeys = const {},
  }) async {
    final trimmed = text.trim();
    final hasImages = images != null && images.isNotEmpty;
    final hasFiles = files != null && files.isNotEmpty;
    if (trimmed.isEmpty && !hasImages && !hasFiles) return;

    if (trimmed.startsWith('/') && (hasImages || hasFiles)) {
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
    _chatDraftSaveDebounce.cancel();
    unawaited(_configService.saveChatDraft(''));

    if (trimmed.startsWith('/')) {
      await _dispatchSlashCommandSafely(trimmed);
      return;
    }

    await _runAgentChatStream(
      trimmed,
      images: images,
      files: files,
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

  /// 是否可以对当前未完成的最后一条请求发起快速重试 / 持续重试
  bool get canRetryLastTurn =>
      !_isChatStreaming &&
      _harness.messages.isNotEmpty &&
      _harness.messages.last.role != AgentRole.assistant;

  /// 快速重试或持续重试当前未完成的请求（不重复追加用户消息）。
  /// [untilSuccess] 为 true 时将持续自动重试直到成功或用户点停止/ESC 取消。
  Future<void> retryLastTurn({bool untilSuccess = false}) async {
    if (!canRetryLastTurn) return;
    await _runHarnessStream(
      () => _harness.retryLastTurn(
        temperature: _host.config.llmTemperature,
        retryUntilSuccess: untilSuccess,
      ),
    );
  }

  /// 在自动重试退避等待期间跳过倒计时，立即发起下一次请求
  void skipRetryDelay() {
    if (!_isChatStreaming) return;
    _streamingText.setNotice(null);
    _harness.skipRetryDelay();
  }

  Future<void> _runAgentChatStream(
    String trimmed, {
    List<AgentMessageImage>? images,
    List<AgentMessageFile>? files,
    required Set<String> suppressedImplicitLibraryKeys,
  }) async {
    final llmContext = _buildUserLlmContext(
      trimmed,
      suppressedImplicitLibraryKeys,
      images,
    );
    await _runHarnessStream(
      () => _harness.send(
        trimmed,
        temperature: _host.config.llmTemperature,
        images: images,
        files: files,
        llmContext: llmContext,
      ),
    );
  }

  Future<void> _runHarnessStream(Stream<HarnessEvent> Function() start) async {
    _isChatStreaming = true;
    _abortedCurrentStream = false;
    _streamingAssistantMsgId = null;
    _lastModelError = null;
    _streamingText.reset();
    _host.clearErrorMessage();
    _paramJournal.record(_host.params);
    _broadcastLocal();

    final completer = Completer<void>();
    _chatCompletion = completer;
    final attemptReasons = <String>[];
    String? pendingCardError;
    String? pendingToastError;
    var pendingReasons = const <String>[];
    var completedSuccessfully = false;

    void stageError(String cardMsg, String toastMsg) {
      completedSuccessfully = false;
      pendingCardError = cardMsg;
      pendingToastError = toastMsg;
      pendingReasons = List<String>.unmodifiable(attemptReasons);
    }

    try {
      final stream = start();

      _chatSubscription = stream.listen(
        (event) {
          if (!isAlive) return;
          if (event is TurnStartEvent) {
            completedSuccessfully = false;
          } else if (event is TurnEndEvent) {
            completedSuccessfully = true;
            pendingCardError = null;
            pendingToastError = null;
            pendingReasons = const [];
            _lastModelError = null;
            _host.clearErrorMessage();
          } else if (event is ErrorEvent) {
            final resolved = _formatHarnessError(event);
            stageError(resolved.cardMessage, resolved.toastMessage);
            return;
          }
          _handleHarnessEvent(event, attemptReasons);
        },
        onError: (Object e) {
          final msg = _host.l10n.vmChatError('$e');
          stageError(msg, msg);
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
      stageError(msg, msg);
    } finally {
      // 仅在真正失败且未被用户中止时才展示错误卡片；若最终成功则彻底丢弃任何中途报错。
      if (completedSuccessfully || _abortedCurrentStream) {
        _lastModelError = null;
        _host.clearErrorMessage();
      } else if (pendingCardError != null) {
        _recordModelError(pendingCardError!, attemptReasons: pendingReasons);
        _host.reportError(
          pendingToastError ?? pendingCardError!,
          source: AppNoticeSource.agent,
          notify: false,
        );
      }
      await _finalizeChatStream();
    }
  }

  void _handleHarnessEvent(HarnessEvent event, List<String> attemptReasons) {
    if (!isAlive) return;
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
    }
  }

  void _handleHarnessRetryEvent(RetryEvent event, List<String> attemptReasons) {
    final failedAttempt = event.unlimited
        ? (event.attempt - 1).clamp(1, 9999)
        : (event.attempt - 1).clamp(1, event.maxAttempts);
    final reason = event.reason.trim();
    if (reason.isNotEmpty) {
      attemptReasons.add('#$failedAttempt: $reason');
      if (attemptReasons.length > 20) {
        attemptReasons.removeAt(0);
      }
    }
    _streamingText.setCountdownNotice(event.delay, (remainingSeconds) {
      final delayText = remainingSeconds > 0
          ? _host.l10n.vmChatRetryDelayed(remainingSeconds)
          : _host.l10n.vmChatRetrySoon;
      return event.unlimited
          ? _host.l10n.vmChatRetryUnlimitedNotice(
              event.attempt,
              event.reason,
              delayText,
            )
          : _host.l10n.vmChatRetryNotice(
              event.attempt,
              event.maxAttempts,
              event.reason,
              delayText,
            );
    });
  }

  ({String cardMessage, String toastMessage}) _formatHarnessError(
    ErrorEvent event,
  ) {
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
    return (cardMessage: cardMessage, toastMessage: localized);
  }

  Future<void> _finalizeChatStream() async {
    _chatSubscription = null;
    _chatCompletion = null;
    _isChatStreaming = false;
    _abortedCurrentStream = false;
    _streamingAssistantMsgId = null;
    if (isAlive) {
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
    _abortedCurrentStream = true;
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
      _abortedCurrentStream = false;
    }
    if (!isAlive) return;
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
