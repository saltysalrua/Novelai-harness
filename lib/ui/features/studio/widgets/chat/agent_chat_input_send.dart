part of '../agent_chat_input_bar.dart';

extension _AgentChatInputSend on _AgentChatInputBarState {
  KeyEventResult _handleMessageKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.enter ||
        _isComposing) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final isPrimary = context.platform == TargetPlatform.macOS
        ? keyboard.isMetaPressed
        : keyboard.isControlPressed;
    if (widget.viewModel.chat.isChatStreaming &&
        isPrimary &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed) {
      _handleSend(steeringOverride: true);
      return KeyEventResult.handled;
    }
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (keyboard.isShiftPressed) {
      _insertTextAtSelection('\n');
      return KeyEventResult.handled;
    }
    // 生成中 Enter 默认按当前队列模式投递（顺延 / 插话），停止仍用停止键或 Esc
    _handleSend();
    return KeyEventResult.handled;
  }

  void _handleSend({bool? steeringOverride}) {
    if (_isComposing) return;
    final isStreaming = widget.viewModel.chat.isChatStreaming;
    final text = _inputController.toSerializedText().trim();
    final attachments = List<_PendingAttachment>.of(_pendingAttachments);
    final files = List<AgentMessageFile>.of(_pendingFiles);
    final stagedSkills = List<SlashSkillChipInfo>.of(_stagedSkills);
    final stagedSessions = List<SlashSessionChipInfo>.of(_stagedSessions);
    if (text.isEmpty &&
        attachments.isEmpty &&
        files.isEmpty &&
        stagedSkills.isEmpty &&
        stagedSessions.isEmpty) {
      return;
    }

    final parsedSlash = parseSlashCommandInput(text);
    final stagedSkillContext = stagedSkills.isNotEmpty
        ? formatSkillContextBlockByIds(
            stagedSkills.map((s) => s.id),
            widget.viewModel.availableSkills,
          )
        : null;
    final stagedSessionContext = stagedSessions.isNotEmpty
        ? formatSessionReferenceContextBlock(stagedSessions)
        : null;
    final combinedStagedParts = <String>[
      if (stagedSkillContext != null && stagedSkillContext.trim().isNotEmpty)
        stagedSkillContext.trim(),
      if (stagedSessionContext != null &&
          stagedSessionContext.trim().isNotEmpty)
        stagedSessionContext.trim(),
    ];
    final combinedStagedContext = combinedStagedParts.isEmpty
        ? null
        : combinedStagedParts.join('\n\n');

    if (parsedSlash != null) {
      if (isStreaming && !parsedSlash.command.allowedWhileStreaming) {
        _showNotice(context.l10n.vmChatSlashBusy);
        return;
      }
      if ((attachments.isNotEmpty || files.isNotEmpty) &&
          !parsedSlash.command.supportsTrailingPrompt) {
        _showNotice(context.l10n.vmChatSlashNoImage);
        return;
      }

      final suppressed = Set<String>.from(_suppressedImplicitKeys);
      final imagesPayload = attachments.isEmpty
          ? null
          : [for (final a in attachments) a.image];
      final filesPayload = files.isEmpty ? null : files;

      _cancelImplicitMatchDebounce();
      _lastSerializedDraft = '';
      _inputController.clearAll();
      widget.viewModel.chat.updateChatDraft('');
      _hideSuggestions();
      _syncComposerNotifiers(serialized: '');
      unawaited(
        _runSlashSend(
          text: text,
          imagesPayload: imagesPayload,
          filesPayload: filesPayload,
          suppressed: suppressed,
          extraLlmContext: combinedStagedContext,
          steeringOverride: steeringOverride,
        ),
      );
      return;
    }

    // 仅图片/动图/视频视觉附件需要多模态模型；纯文本/代码文件附件所有模型均可发送
    if (attachments.isNotEmpty && !_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionNotice);
      return;
    }

    final String effectiveText;
    if (text.isNotEmpty || attachments.isNotEmpty || files.isNotEmpty) {
      effectiveText = text;
    } else if (stagedSessions.isNotEmpty) {
      effectiveText = context.l10n.slashSessionSendDefaultPrompt(
        stagedSessions.map((s) => s.title).join('、'),
      );
    } else if (stagedSkills.isNotEmpty) {
      effectiveText = context.l10n.slashSkillSendDefaultPrompt(
        stagedSkills.map((s) => s.name).join('、'),
      );
    } else {
      effectiveText = text;
    }

    final suppressed = Set<String>.from(_suppressedImplicitKeys);
    final imagesPayload = attachments.isEmpty
        ? null
        : [for (final a in attachments) a.image];
    final filesPayload = files.isEmpty ? null : files;

    if (isStreaming) {
      final enqueued = widget.viewModel.chat.enqueueChatMessage(
        effectiveText,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: combinedStagedContext,
        steering: steeringOverride ?? false,
      );
      if (!enqueued) return;
      _clearComposerAfterSend();
      return;
    }

    _clearComposerAfterSend();
    unawaited(
      widget.viewModel.chat.sendChatMessage(
        effectiveText,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: combinedStagedContext,
      ),
    );
    widget.onSent?.call();
  }

  void _clearComposerAfterSend() {
    _cancelImplicitMatchDebounce();
    _lastSerializedDraft = '';
    _inputController.clearAll();
    widget.viewModel.chat.updateChatDraft('');
    _mutateState(() {
      _pendingAttachments.clear();
      _pendingFiles.clear();
      _stagedSkills.clear();
      _stagedSessions.clear();
      _suppressedImplicitKeys.clear();
      _implicitMatches = const [];
    });
    _syncComposerNotifiers(serialized: '');
  }

  Future<void> _runSlashSend({
    required String text,
    required List<AgentMessageImage>? imagesPayload,
    required List<AgentMessageFile>? filesPayload,
    required Set<String> suppressed,
    required String? extraLlmContext,
    bool? steeringOverride,
  }) async {
    final result = await widget.viewModel.chat.executeSlashCommand(text);
    if (!mounted) return;

    if (result.mountedSkill case final skill?) {
      _mountStagedSkill(skill);
    }
    if (result.mountedSession case final session?) {
      _mountStagedSession(session);
    }
    if (result.toastMessage case final msg? when msg.trim().isNotEmpty) {
      _showSlashToast(msg, warning: result.isWarningToast);
    }
    if (result.uiAction case final action?) {
      _handleSlashUiAction(action);
    }

    final forwarded = result.forwardPrompt?.trim();
    if (forwarded == null || forwarded.isEmpty) return;

    // 切换模型后实时校验新激活模型的视觉能力
    if (imagesPayload != null &&
        imagesPayload.isNotEmpty &&
        !_isActiveModelMultimodal()) {
      _showNotice(context.l10n.chatModelNoVisionNotice);
      return;
    }

    final combinedExtra = [
      if (extraLlmContext != null && extraLlmContext.trim().isNotEmpty)
        extraLlmContext.trim(),
      if (result.forwardLlmContext != null &&
          result.forwardLlmContext!.trim().isNotEmpty)
        result.forwardLlmContext!.trim(),
    ].join('\n\n');
    final resolvedExtra = combinedExtra.isEmpty ? null : combinedExtra;

    _mutateState(() {
      _pendingAttachments.clear();
      _pendingFiles.clear();
      _stagedSkills.clear();
      _stagedSessions.clear();
      _suppressedImplicitKeys.clear();
      _implicitMatches = const [];
    });
    _syncComposerNotifiers(serialized: '');

    if (widget.viewModel.chat.isChatStreaming) {
      widget.viewModel.chat.enqueueChatMessage(
        forwarded,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: resolvedExtra,
        steering: steeringOverride ?? false,
      );
      return;
    }

    unawaited(
      widget.viewModel.chat.sendChatMessage(
        forwarded,
        images: imagesPayload,
        files: filesPayload,
        suppressedImplicitLibraryKeys: suppressed,
        extraLlmContext: resolvedExtra,
      ),
    );
    widget.onSent?.call();
  }

  void _consumeSlashDispatchResult(SlashDispatchResult result) {
    if (result.mountedSkill case final skill?) {
      _mountStagedSkill(skill);
    }
    if (result.mountedSession case final session?) {
      _mountStagedSession(session);
    }
    if (result.toastMessage case final msg? when msg.trim().isNotEmpty) {
      _showSlashToast(msg, warning: result.isWarningToast);
    }
    if (result.uiAction case final action?) {
      _handleSlashUiAction(action);
    }
  }

  void _handleSlashUiAction(SlashUiAction action) {
    switch (action) {
      case SlashUiAction.openRewind:
        widget.onOpenRewind?.call();
      case SlashUiAction.openSessions:
        widget.onOpenSessions?.call();
      case SlashUiAction.openExport:
        widget.onOpenExport?.call();
    }
  }

  void _mountStagedSkill(SlashSkillChipInfo skill) {
    if (_stagedSkills.any((s) => s.id == skill.id)) return;
    _mutateState(() => _stagedSkills.add(skill));
    _syncComposerNotifiers();
  }

  void _toggleStagedSkill(SlashSkillChipInfo skill) {
    final existingIdx = _stagedSkills.indexWhere((s) => s.id == skill.id);
    _mutateState(() {
      if (existingIdx >= 0) {
        _stagedSkills.removeAt(existingIdx);
      } else {
        _stagedSkills.add(skill);
      }
    });
    _syncComposerNotifiers();
  }

  void _mountStagedSession(SlashSessionChipInfo session) {
    if (_stagedSessions.any((s) => s.id == session.id)) return;
    _mutateState(() => _stagedSessions.add(session));
    _syncComposerNotifiers();
  }

  void _toggleStagedSession(SlashSessionChipInfo session) {
    final existingIdx = _stagedSessions.indexWhere((s) => s.id == session.id);
    if (existingIdx >= 0) {
      _mutateState(() => _stagedSessions.removeAt(existingIdx));
      widget.viewModel.chat.revokeSessionReference(session.id);
    } else {
      _mutateState(() => _stagedSessions.add(session));
      widget.viewModel.chat.grantSessionReference(session.id, session.title);
    }
    _syncComposerNotifiers();
  }

  void _showSlashToast(String message, {bool warning = false}) {
    showAppToast(
      context,
      message: message,
      tone: warning ? AppToastTone.warning : AppToastTone.info,
      duration: AppToastDurations.short,
      enableBlur: false,
    );
  }

  /// 当前激活模型是否支持图片输入
  bool _isActiveModelMultimodal() =>
      widget.viewModel.config.activeLlmProvider.activeModel.isMultimodal;

  void _showNotice(String message) {
    showAppToast(
      context,
      message: message,
      tone: AppToastTone.warning,
      duration: AppToastDurations.short,
      enableBlur: false,
    );
  }
}
