part of '../agent_chat_input_bar.dart';

const Duration _kImplicitMatchDebounce = AppMotionDurations.searchDebounce;

extension _AgentChatInputDraft on _AgentChatInputBarState {
  void _applyComposerInsertion(ComposerInsertion insertion) {
    final currentText = _inputController.toSerializedText();
    final draft = widget.viewModel.chat.chatDraft;
    final nextText = currentText == draft
        ? currentText
        : (draft.endsWith(insertion.text)
              ? draft
              : '$currentText${insertion.text}');
    _inputController.setSerializedText(nextText);
    widget.viewModel.chat.acknowledgeComposerInsertion(insertion.epoch);
    if (insertion.focus) {
      _scheduleComposerFocus();
    }
    _scheduleRevealCaret();
  }

  void _onPromptLibraryChanged() {
    if (!mounted) return;
    _inputController.upgradeRawMentions();
    _updateComposerSuggestions();
    _refreshImplicitMatches();
  }

  void _applyComposerRestore(ComposerRestore restore) {
    _cancelImplicitMatchDebounce();
    _inputController.setSerializedText(restore.text);
    _mutateState(() {
      _pendingAttachments
        ..clear()
        ..addAll(_attachmentsFrom(restore.images));
      _pendingFiles
        ..clear()
        ..addAll(restore.files.take(kMaxChatFileAttachments));
    });
    _syncComposerNotifiers();
    widget.viewModel.chat.acknowledgeComposerRestore(restore.epoch);
    _scheduleComposerFocus();
    _scheduleRevealCaret();
  }

  List<_PendingAttachment> _attachmentsFrom(List<AgentMessageImage> images) {
    final result = <_PendingAttachment>[];
    for (final image in images) {
      if (image.base64.isEmpty) continue;
      if (result.length >= kMaxChatImageAttachments) break;
      result.add(_PendingAttachment(bytes: image.bytes, image: image));
    }
    return result;
  }

  void _scheduleComposerFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocusNode.requestFocus();
    });
  }

  void _cancelImplicitMatchDebounce() {
    _implicitMatchDebounceTimer?.cancel();
    _implicitMatchDebounceTimer = null;
  }

  void _syncComposerNotifiers({String? serialized}) {
    final draftText =
        serialized ??
        _lastSerializedDraft ??
        _inputController.toSerializedText();
    final hasDraft =
        draftText.trim().isNotEmpty ||
        _pendingAttachments.isNotEmpty ||
        _pendingFiles.isNotEmpty ||
        _stagedSkills.isNotEmpty ||
        _stagedSessions.isNotEmpty;
    if (_hasDraftNotifier.value != hasDraft) {
      _hasDraftNotifier.value = hasDraft;
    }

    final rawText = _inputController.text;
    final hasExtraRows =
        _pendingAttachments.isNotEmpty ||
        _pendingFiles.isNotEmpty ||
        _processingImage ||
        _implicitMatches.isNotEmpty ||
        _stagedSkills.isNotEmpty ||
        _stagedSessions.isNotEmpty;
    final isExpanded =
        hasExtraRows || rawText.contains('\n') || rawText.runes.length >= 16;
    if (_compactExpandedNotifier.value != isExpanded) {
      _compactExpandedNotifier.value = isExpanded;
    }
  }

  void _handleDraftChanged() {
    final serialized = _inputController.toSerializedText();
    // 仅在文本内容真正变化时同步草稿并调度防抖隐式匹配，移动光标零扫描
    if (serialized == _lastSerializedDraft) return;
    _lastSerializedDraft = serialized;
    widget.viewModel.chat.updateChatDraft(serialized);
    _syncComposerNotifiers(serialized: serialized);
    _scheduleImplicitMatchRefresh(serialized);
  }

  void _scheduleImplicitMatchRefresh(String serialized) {
    _implicitMatchDebounceTimer?.cancel();
    if (serialized.trim().isEmpty) {
      _implicitMatchDebounceTimer = null;
      _refreshImplicitMatches(serializedText: serialized);
      return;
    }
    _implicitMatchDebounceTimer = Timer(_kImplicitMatchDebounce, () {
      _implicitMatchDebounceTimer = null;
      if (!mounted) return;
      _refreshImplicitMatches(serializedText: serialized);
    });
  }

  void _refreshImplicitMatches({bool notify = true, String? serializedText}) {
    _cancelImplicitMatchDebounce();
    final serialized = serializedText ?? _inputController.toSerializedText();
    final mentionIndex = widget.viewModel.library.mentionIndex;
    final next = previewImplicitLibraryMatches(
      serialized,
      mentionIndex.entries,
      suppressedKeys: _suppressedImplicitKeys,
      index: mentionIndex,
    );
    var changed = next.length != _implicitMatches.length;
    if (!changed) {
      for (var i = 0; i < next.length; i++) {
        if (next[i].key != _implicitMatches[i].key) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) return;
    if (notify && mounted) {
      _mutateState(() => _implicitMatches = next);
    } else {
      _implicitMatches = next;
    }
    _syncComposerNotifiers(serialized: serialized);
  }

  Future<void> _handleMentionChipTap(
    int tokenIndex,
    String rawToken,
    BuildContext chipContext,
  ) async {
    if (!mounted) return;
    await showAnchoredPopover<void>(
      context: chipContext,
      preferAbove: true,
      minWidth: widget.compact ? 280 : 260,
      maxWidth: widget.compact ? 380 : 320,
      maxHeight: 380,
      builder: (_) => MentionChipPopoverSheet(
        rawToken: rawToken,
        allEntries: widget.viewModel.library.entries,
        onSwapToken: (nextToken) {
          _inputController.replaceTokenAt(tokenIndex, nextToken);
          _inputFocusNode.requestFocus();
          _scheduleRevealCaret();
        },
        onAppendToken: (token) {
          _inputController.appendMentionAtCursor(token);
          _inputFocusNode.requestFocus();
          _scheduleRevealCaret();
        },
        onRemove: () {
          _inputController.removeTokenAt(tokenIndex);
          _inputFocusNode.requestFocus();
        },
      ),
    );
  }

  Future<void> _openLibraryMentionPicker(BuildContext anchorContext) async {
    if (!mounted) return;
    _mutateState(() => _libraryPickerOpen = true);
    final viewportSize = MediaQuery.sizeOf(context);
    final viewportPadding = MediaQuery.paddingOf(context);
    final safeCompactWidth =
        (viewportSize.width -
                viewportPadding.left -
                viewportPadding.right -
                AppSpacing.md * 2)
            .clamp(260.0, 440.0)
            .toDouble();
    final minWidth = widget.compact ? safeCompactWidth : 320.0;
    final maxWidth = widget.compact ? safeCompactWidth : 380.0;
    try {
      await showAnchoredPopover<void>(
        context: anchorContext,
        preferAbove: true,
        minWidth: minWidth,
        maxWidth: maxWidth,
        maxHeight: 440,
        builder: (_) => ListenableBuilder(
          listenable: widget.viewModel.promptLibraryNotifier,
          builder: (context, _) => LibraryMentionPickerSheet(
            entries: widget.viewModel.library.entries,
            referencedTokensProvider: () =>
                _inputController.referencedNormalizedTokens(),
            onToggleToken: (token) {
              final ref = _inputController.referencedNormalizedTokens();
              if (ref.contains(token.trim().toLowerCase())) {
                _inputController.removeMentionByToken(token);
              } else {
                _inputController.appendMentionAtCursor(token);
              }
            },
          ),
        ),
      );
    } finally {
      if (mounted) {
        _mutateState(() => _libraryPickerOpen = false);
        _inputFocusNode.requestFocus();
        _scheduleRevealCaret();
      }
    }
  }

  /// `+` 三合一工具浮层（桌面/窄屏共用）：收纳图片附件、@词库与 /指令
  Future<void> _openToolsPopover(BuildContext anchorContext) async {
    if (!mounted) return;
    final action = await showChatToolsPopover(anchorContext);

    if (!mounted || action == null) return;
    switch (action) {
      case 'attachment':
        await _pickAttachmentFiles();
      case 'library':
        if (anchorContext.mounted) {
          await _openLibraryMentionPicker(anchorContext);
        }
      case 'slash':
        _inputFocusNode.requestFocus();
        _dismissedToken = '';
        if (_inputController.text.trim().isEmpty) {
          _inputController.value = const TextEditingValue(
            text: '/',
            selection: TextSelection.collapsed(offset: 1),
          );
          _forceSlashPaletteOpen = false;
        } else if (!_inputController.text.startsWith('/')) {
          // 输入框已有草稿时不强行插入 `/` 破坏内容，直接唤起指令面板
          _forceSlashPaletteOpen = true;
        }
        _expandedSlashCommand = null;
        _slashCategoryFilter = null;
        _updateComposerSuggestions();
    }
  }

  /// 失焦时收起补全面板，重新聚焦时按当前文本重算
  void _handleInputFocusChanged() {
    final focused = _inputFocusNode.hasFocus;
    if (_hasFocusNotifier.value != focused) {
      _hasFocusNotifier.value = focused;
    }
    if (focused) {
      _updateComposerSuggestions();
    } else {
      _hideSuggestions();
    }
  }

  bool get _isComposing {
    final range = _inputController.value.composing;
    return range.isValid && !range.isCollapsed;
  }
}
