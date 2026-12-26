part of 'chat_session_controller.dart';

mixin _ChatSessionHistoryMixin on _ChatSessionCore {
  /// 刷新会话列表（[notify] 为 false 时由组合调用方在末尾统一触发一次通知）
  @override
  Future<void> refreshSessions({bool notify = true}) async {
    if (isDisposed || !_sessionLog.isInitialized) return;
    _sessions = await _sessionLog.listSessions();
    if (isDisposed) return;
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
}

mixin _ChatSessionBranchMixin on _ChatSessionHistoryMixin {
  /// 活跃路径上第 [messageIndex] 条消息（与 [messages] 下标对齐）的版本分支信息；
  /// 该位置只有一个版本或下标越界时返回 null。
  SessionBranchInfo? messageBranchAt(int messageIndex) {
    final branch = _sessionLog.branchInfoForMessage(messageIndex);
    return branch != null && branch.hasSiblings ? branch : null;
  }

  /// 把第 [messageIndex] 条消息切换到兄弟版本 [siblingEntryId]，其后续记录一并切换到该版本所在的路径。
  Future<void> switchMessageBranch(
    int messageIndex,
    String siblingEntryId,
  ) async {
    if (_isChatStreaming) await abortChat();
    final sessionId = currentSessionId;
    if (_sessionLog.switchLeafToEntry(siblingEntryId) == null ||
        sessionId == null) {
      return;
    }
    final epoch = ++_sessionNavigationEpoch;
    final snapshot = await _sessionLog.loadSessionAsync(sessionId);
    if (epoch != _sessionNavigationEpoch || snapshot == null) return;
    _harness.setMessages(snapshot.messages);
    _harness.restoreContextState(_sessionLog.loadContextState());
    _sessionModelUsage = {
      for (final e in snapshot.sessionUsage.entries)
        _host.displayNameForModelKey(e.key): e.value,
    };
    _paramJournal.reset(_host.params);
    _composerRestore = null;
    _lastModelError = null;
    _host.setStatusMessage(_host.l10n.vmBranchSwitched);
    _broadcastLocal();
  }

  /// 以 [messageId] 为终点分叉出一个独立新会话并切换过去（原会话保持不变）。
  Future<void> forkSessionFromMessage(String messageId) async {
    if (_isChatStreaming) await abortChat();
    final index = _harness.messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    _harness.memoryChanged();
    await _sessionLog.flushWrites();
    final forkedId = await _sessionLog.forkSessionFromMessage(index);
    if (forkedId == null) return;
    await switchSession(forkedId);
    _host.setStatusMessage(_host.l10n.vmSessionForked);
    _broadcastLocal();
  }
}
