part of '../agent_chat_input_bar.dart';

extension _AgentChatInputSuggestionActions on _AgentChatInputBarState {
  void _exitSlashDrillDown() {
    final text = _inputController.text;
    _mutateState(() {
      _expandedSlashCommand = null;
      _selectedIndex = 0;
    });
    if (text.startsWith('/')) {
      _inputController.value = const TextEditingValue(
        text: '/',
        selection: TextSelection.collapsed(offset: 1),
      );
    }
    _updateComposerSuggestions();
    _inputFocusNode.requestFocus();
  }

  /// 补全面板打开时拦截方向键/Tab/Enter/Esc
  KeyEventResult _handleComposerSuggestionKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _isComposing) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final isSlashMode = _isSlashPanelActive;
    final activeCount = isSlashMode
        ? _suggestions.length
        : _mentionSuggestions.length;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape && _suggestionsVisible) {
      final activeExpanded =
          _expandedSlashCommand ??
          _resolveTypedDrillDownCommand(_inputController.text);
      if (isSlashMode && activeExpanded != null) {
        _exitSlashDrillDown();
        return KeyEventResult.handled;
      }
      _dismissedToken = _inputController.text;
      _hideSuggestions();
      return KeyEventResult.handled;
    }

    if (isSlashMode &&
        key == LogicalKeyboardKey.arrowLeft &&
        (_expandedSlashCommand != null ||
            _resolveTypedDrillDownCommand(_inputController.text) != null)) {
      _exitSlashDrillDown();
      return KeyEventResult.handled;
    }

    if (activeCount == 0) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowDown) {
      _mutateState(() {
        _selectedIndex = (_selectedIndex + 1) % activeCount;
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _mutateState(() {
        _selectedIndex = (_selectedIndex - 1 + activeCount) % activeCount;
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (isSlashMode && _suggestions[_selectedIndex].isDrillDown) {
        _drillIntoSlashCommand(_suggestions[_selectedIndex].completion);
        return KeyEventResult.handled;
      }
      if (_mentionSuggestions.isNotEmpty && _expandedMentionSeries == null) {
        final current = _mentionSuggestions[_selectedIndex];
        if (current.isSeries) {
          _mutateState(() {
            _expandedMentionSeries = current.series;
            _selectedIndex = 0;
          });
          _updateComposerSuggestions();
          return KeyEventResult.handled;
        }
      }
    }
    if (key == LogicalKeyboardKey.arrowLeft && _expandedMentionSeries != null) {
      _mutateState(() {
        _expandedMentionSeries = null;
        _selectedIndex = 0;
      });
      _updateComposerSuggestions();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      if (isSlashMode) {
        _applySuggestion(_suggestions[_selectedIndex], fillOnly: true);
      } else if (_mentionSuggestions.isNotEmpty) {
        _applyMentionItem(_mentionSuggestions[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      if (isSlashMode) {
        _applySuggestion(_suggestions[_selectedIndex], fillOnly: false);
      } else if (_mentionSuggestions.isNotEmpty) {
        _applyMentionItem(_mentionSuggestions[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _drillIntoSlashCommand(String commandName) {
    final text = _inputController.text;
    _dismissedToken = '';
    if (commandName == '/session') {
      unawaited(
        widget.viewModel.chat.refreshSessions().then((_) {
          if (mounted) _updateComposerSuggestions();
        }),
      );
    }
    _mutateState(() {
      _expandedSlashCommand = commandName;
      _selectedIndex = 0;
    });
    // 若当前已在输入 `/` 指令则同步回填 `/cmd ` 便于继续键入筛选词；
    // 若是从 `+` 按钮在已有普通草稿上唤起则不破坏原草稿文本。
    if (text.startsWith('/') || text.trim().isEmpty) {
      final filled = '$commandName ';
      _inputController.value = TextEditingValue(
        text: filled,
        selection: TextSelection.collapsed(offset: filled.length),
      );
    }
    _updateComposerSuggestions();
    _inputFocusNode.requestFocus();
    _scheduleRevealCaret();
  }

  void _clearSlashTextIfActive() {
    if (_inputController.text.startsWith('/')) {
      _cancelImplicitMatchDebounce();
      _lastSerializedDraft = '';
      _inputController.clearAll();
      widget.viewModel.chat.updateChatDraft('');
      _syncComposerNotifiers(serialized: '');
    }
  }

  Future<void> _executeSlashFromPanel(String commandText) async {
    final parsed = parseSlashCommandInput(commandText);
    if (parsed != null &&
        widget.viewModel.chat.isChatStreaming &&
        !parsed.command.allowedWhileStreaming) {
      _showSlashToast(context.l10n.vmChatSlashBusy, warning: true);
      return;
    }
    final result = await widget.viewModel.chat.executeSlashCommand(commandText);
    if (!mounted) return;
    _consumeSlashDispatchResult(result);
  }

  /// 应用斜杠指令或二级参数建议：
  /// - 顶层钻入项 (`isDrillDown`)：点击/回车直接展开二级列表；
  /// - 顶层即时动作 (`executesImmediately`)：点击/回车立即执行并清理 `/` 前缀；
  /// - 二级技能 (`/skill`)：挂载为输入框顶部可移除胶囊，后续可自由输入正文与附带图片；
  /// - 二级切换项 (`/model`/`/think`/`/preset`/`/size`/`/upscale`)：回车立即生效，Tab 回填便于追写正文；
  /// - `/nai --flag`：原地替换末尾标志并继续输入提示词。
  void _applySuggestion(SlashSuggestion suggestion, {bool fillOnly = false}) {
    final text = _inputController.text;
    _dismissedToken = '';

    // 1. 顶层指令
    if (suggestion.kind == SlashSuggestionKind.command) {
      if (suggestion.isDrillDown) {
        _drillIntoSlashCommand(suggestion.completion);
        return;
      }
      if (suggestion.executesImmediately && !fillOnly) {
        _clearSlashTextIfActive();
        _hideSuggestions();
        _inputFocusNode.requestFocus();
        unawaited(_executeSlashFromPanel(suggestion.completion));
        return;
      }
      final filled = text.startsWith('/') || text.trim().isEmpty
          ? '${suggestion.completion} '
          : '${suggestion.completion} $text';
      _forceSlashPaletteOpen = false;
      _expandedSlashCommand = null;
      _inputController.value = TextEditingValue(
        text: filled,
        selection: TextSelection.collapsed(
          offset: text.startsWith('/') || text.trim().isEmpty
              ? filled.length
              : suggestion.completion.length + 1,
        ),
      );
      _hideSuggestions();
      _inputFocusNode.requestFocus();
      _scheduleRevealCaret();
      return;
    }

    // 2. `/nai --flag` 标志补全
    if (suggestion.kind == SlashSuggestionKind.naiFlag) {
      final replaced = text.replaceFirst(
        RegExp(r'--[a-zA-Z-]*$'),
        '${suggestion.completion} ',
      );
      _inputController.value = TextEditingValue(
        text: replaced,
        selection: TextSelection.collapsed(offset: replaced.length),
      );
      _hideSuggestions();
      _inputFocusNode.requestFocus();
      _scheduleRevealCaret();
      return;
    }

    final parentCmd = suggestion.commandName ?? '/skill';

    // Tab 键统一回填 `/cmd <arg> `，便于紧接着写消息或附带正文
    if (fillOnly) {
      final filled = '$parentCmd ${suggestion.completion} ';
      _forceSlashPaletteOpen = false;
      _expandedSlashCommand = null;
      _inputController.value = TextEditingValue(
        text: filled,
        selection: TextSelection.collapsed(offset: filled.length),
      );
      _hideSuggestions();
      _inputFocusNode.requestFocus();
      _scheduleRevealCaret();
      return;
    }

    // 3. `/skill` 二级项：挂载为输入框顶部技能胶囊并清空 `/skill ...` 前缀
    if (suggestion.kind == SlashSuggestionKind.skill) {
      final skillId = suggestion.payloadId ?? suggestion.completion;
      final info = SlashSkillChipInfo(
        id: skillId,
        name: suggestion.title,
        description: suggestion.detail ?? suggestion.description,
      );
      final alreadyMounted = _stagedSkills.any((s) => s.id == info.id);
      _toggleStagedSkill(info);
      if (!alreadyMounted) {
        _showSlashToast(context.l10n.slashSkillApplied(info.name));
      }
      _clearSlashTextIfActive();
      _hideSuggestions();
      _inputFocusNode.requestFocus();
      _scheduleRevealCaret();
      return;
    }

    // 3.5. `/session` 二级项：授权并挂载为输入框顶部历史会话胶囊
    if (suggestion.kind == SlashSuggestionKind.session) {
      final sessionId = suggestion.payloadId ?? suggestion.completion;
      final msgCount = int.tryParse(suggestion.detail ?? '') ?? 0;
      final info = SlashSessionChipInfo(
        id: sessionId,
        title: suggestion.title,
        messageCount: msgCount,
      );
      final alreadyMounted = _stagedSessions.any((s) => s.id == info.id);
      _toggleStagedSession(info);
      if (!alreadyMounted) {
        _showSlashToast(context.l10n.slashSessionAttached(info.title));
      }
      _clearSlashTextIfActive();
      _hideSuggestions();
      _inputFocusNode.requestFocus();
      _scheduleRevealCaret();
      return;
    }

    // 4. 其余二级选项 (`/model`, `/think`, `/preset`, `/size`, `/upscale`)：立即生效并清理 `/...`
    final commandText = '$parentCmd ${suggestion.completion}';
    _clearSlashTextIfActive();
    _hideSuggestions();
    _inputFocusNode.requestFocus();
    unawaited(_executeSlashFromPanel(commandText));
  }

  /// 应用 `@` 词库条目或系列补全:
  /// - 若在顶层列表点击/回车选中一个系列行，直接钻入该系列查看全部形态（首项为「引用整个系列」）；
  /// - 否则将 `@查询` 替换为行内原子卡片并附带空格。
  void _applyMentionItem(MentionSuggestionItem item) {
    if (item.isSeries && _expandedMentionSeries == null) {
      _mutateState(() {
        _expandedMentionSeries = item.series;
        _selectedIndex = 0;
      });
      _updateComposerSuggestions();
      _inputFocusNode.requestFocus();
      return;
    }

    final text = _inputController.text;
    final cursor = _inputController.selection.isValid
        ? _inputController.selection.baseOffset
        : text.length;
    final mention =
        _activeMention ?? extractActiveCharacterMention(text, cursor);
    if (mention == null) return;

    _inputController.insertMention(
      item.mentionToken,
      replaceStart: mention.atIndex,
      replaceEnd: mention.cursorOffset,
    );
    _dismissedToken = '';
    _expandedMentionSeries = null;
    _mentionCategoryFilter = null;
    _hideSuggestions();
    _inputFocusNode.requestFocus();
    _scheduleRevealCaret();
  }
}
