part of 'chat_session_controller.dart';

mixin _ChatSessionHistoryMixin on _ChatSessionCore {
  /// 刷新会话列表（[notify] 为 false 时由组合调用方在末尾统一触发一次通知）
  @override
  Future<void> refreshSessions({bool notify = true}) async {
    if (!isAlive || !_sessionLog.isInitialized) return;
    _sessions = await _sessionLog.listSessions();
    if (!isAlive) return;
    if (notify) {
      _broadcastLocal();
    }
  }

  /// 切换至指定会话
  Future<void> switchSession(String sessionId) async {
    final token = _sessionNavigationGuard.next();
    if (_isChatStreaming) {
      await abortChat();
    }
    _harness.memoryChanged();
    await _sessionLog.flushWrites();
    if (!isAlive || !_sessionNavigationGuard.isCurrent(token)) return;
    final snapshot = await _sessionLog.loadSessionAsync(sessionId);
    if (!isAlive || !_sessionNavigationGuard.isCurrent(token)) return;
    final thinkingEffortChanged = _restoreHistory(snapshot);
    if (snapshot != null) {
      _host.setStatusMessage(
        _host.l10n.vmSessionSwitched(snapshot.sessionTitle ?? sessionId),
      );
    }
    unawaited(_configService.saveActiveSessionId(currentSessionId));
    await refreshSessions(notify: false);
    _broadcastLocal();
    if (thinkingEffortChanged) {
      _host.requestGlobalNotify();
    }
  }

  /// 会话与分支切换共用恢复流程，返回思考强度是否发生变化。
  bool _restoreHistory(SessionSnapshot? snapshot) {
    _harness.setMessages(snapshot?.messages ?? const []);
    _harness.restoreContextState(_sessionLog.loadContextState());
    _sessionModelUsage = {
      if (snapshot != null)
        for (final e in snapshot.sessionUsage.entries)
          _host.displayNameForModelKey(e.key): e.value,
    };
    _paramJournal.reset(_host.params);
    _composerRestore = null;
    _lastModelError = null;

    final level = snapshot?.thinkingLevel;
    if (level == null) return false;
    final effort = _host.config.activeLlmProvider.activeModel
        .normalizeThinkingEffort(ThinkingEffort.fromId(level));
    if (effort == _host.currentThinkingEffort) return false;
    _host.setThinkingEffortQuietly(effort);
    _host.rebuildHarnessAndTools();
    return true;
  }

  /// 创建全新会话
  Future<void> createNewSession({String? title}) async {
    final token = _sessionNavigationGuard.next();
    if (_isChatStreaming) {
      await abortChat();
    }
    _harness.memoryChanged();
    if (!isAlive || !_sessionNavigationGuard.isCurrent(token)) return;
    await _sessionLog.createSession(title: title);
    if (!isAlive || !_sessionNavigationGuard.isCurrent(token)) return;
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

  /// 软删除单个会话（供撤回弹窗使用；到期后由 [commitSoftDeletedSession] 真删）
  Future<({bool wasCurrent})?> softDeleteSession(String sessionId) async {
    if (!_sessions.any((s) => s.id == sessionId) ||
        _softDeletedSessionIds.contains(sessionId)) {
      return null;
    }
    final wasCurrent = sessionId == currentSessionId;
    if (wasCurrent && _isChatStreaming) {
      await abortChat();
    }
    _softDeletedSessionIds.add(sessionId);
    final remaining = sessions;
    if (wasCurrent && remaining.isNotEmpty) {
      await switchSession(remaining.first.id);
    } else {
      _broadcastLocal();
    }
    return (wasCurrent: wasCurrent);
  }

  /// 撤回软删除的单个会话
  Future<void> restoreSoftDeletedSession(
    String sessionId, {
    bool restoreActive = false,
  }) async {
    if (!_softDeletedSessionIds.remove(sessionId)) return;
    if (restoreActive) {
      await switchSession(sessionId);
    } else {
      _broadcastLocal();
    }
  }

  /// 提交软删除的单个会话（真正删除磁盘记录并写入云同步 tombstone）
  Future<void> commitSoftDeletedSession(String sessionId) async {
    if (!_softDeletedSessionIds.remove(sessionId)) return;
    await deleteSession(sessionId);
  }

  /// 删除指定会话
  Future<void> deleteSession(String sessionId) => deleteSessions([sessionId]);

  /// 批量删除只扫描并刷新一次；先中止当前会话，避免删除后又被流式记录重新写回。
  Future<void> deleteSessions(Iterable<String> sessionIds) async {
    final ids = sessionIds.toSet();
    if (ids.isEmpty) return;
    _sessionNavigationGuard.invalidate();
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
    _composerRestore = ComposerRestore(
      epoch: _composerRestoreGuard.next(),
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
    final token = _sessionNavigationGuard.next();
    if (_isChatStreaming) await abortChat();
    if (!isAlive || !_sessionNavigationGuard.isCurrent(token)) return;
    final branch = messageBranchAt(messageIndex);
    if (branch == null || !branch.siblingEntryIds.contains(siblingEntryId)) {
      return;
    }
    _harness.memoryChanged();
    final snapshot = await _sessionLog.loadBranchAsync(siblingEntryId);
    if (!isAlive ||
        !_sessionNavigationGuard.isCurrent(token) ||
        snapshot == null) {
      return;
    }
    if (_restoreHistory(snapshot)) _host.requestGlobalNotify();
    _host.setStatusMessage(_host.l10n.vmBranchSwitched);
    _broadcastLocal();
  }

  /// 以 [messageId] 为终点分叉出一个独立新会话并切换过去（原会话保持不变）。
  Future<void> forkSessionFromMessage(String messageId) async {
    final token = _sessionNavigationGuard.next();
    if (_isChatStreaming) await abortChat();
    if (!isAlive || !_sessionNavigationGuard.isCurrent(token)) return;
    final index = _harness.messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    _harness.memoryChanged();
    // 切换前 Harness 仍属于来源会话，不能将它的完整检查点写到分叉文件。
    final forkedId = await _sessionLog.forkSessionFromMessage(
      index,
      activate: false,
    );
    if (forkedId == null ||
        !isAlive ||
        !_sessionNavigationGuard.isCurrent(token)) {
      return;
    }
    await switchSession(forkedId);
    if (currentSessionId != forkedId || !isAlive) return;
    _host.setStatusMessage(_host.l10n.vmSessionForked);
    _broadcastLocal();
  }
}
