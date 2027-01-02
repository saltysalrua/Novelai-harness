part of '../agent_chat_input_bar.dart';

extension _AgentChatInputSuggestions on _AgentChatInputBarState {
  /// 输入框顶部已引用的 `/session` 历史会话胶囊条（授权 Agent 只读查阅对应历史会话）
  Widget _buildStagedSessionsPreview() {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppPanelReveal(
      visible: _stagedSessions.isNotEmpty,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                  child: AppIconLabel(
                    gap: AppSpacing.xs,
                    leading: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 12,
                      color: colors.primary,
                    ),
                    label: l10n.slashSessionChipLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              for (final session in _stagedSessions)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Center(
                    child: _StagedSessionChip(
                      session: session,
                      removeTooltip: l10n.slashSessionChipRemoveTooltip,
                      onRemove: () {
                        _mutateState(
                          () => _stagedSessions.removeWhere(
                            (s) => s.id == session.id,
                          ),
                        );
                        widget.viewModel.chat.revokeSessionReference(
                          session.id,
                        );
                        _syncComposerNotifiers();
                        _inputFocusNode.requestFocus();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 输入框顶部已挂载的 `/skill` 技能胶囊条（可一键移除，发送时自动注入 LLM 上下文）
  Widget _buildStagedSkillsPreview() {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppPanelReveal(
      visible: _stagedSkills.isNotEmpty,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                  child: AppIconLabel(
                    gap: AppSpacing.xs,
                    leading: Icon(
                      Icons.extension_outlined,
                      size: 12,
                      color: colors.primary,
                    ),
                    label: l10n.slashSkillMountedChipLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              for (final skill in _stagedSkills)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Center(
                    child: _StagedSkillChip(
                      skill: skill,
                      removeTooltip: l10n.slashSkillChipRemoveTooltip,
                      onRemove: () {
                        _mutateState(
                          () => _stagedSkills.removeWhere(
                            (s) => s.id == skill.id,
                          ),
                        );
                        _syncComposerNotifiers();
                        _inputFocusNode.requestFocus();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 输入框顶部轻量自动关联提示条（仅在正文隐式命中角色或系列时显示，支持一键移除或展开选形态）
  Widget _buildImplicitAutoLinksPreview() {
    final colors = context.colors;
    final l10n = context.l10n;
    return AppPanelReveal(
      visible: _implicitMatches.isNotEmpty,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          0,
        ),
        child: SizedBox(
          height: 26,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xsSm),
                  child: AppIconLabel(
                    gap: AppSpacing.xs,
                    leading: Icon(
                      Icons.link_rounded,
                      size: 12,
                      color: colors.textMuted,
                    ),
                    label: l10n.chatLibraryAutoLinkedLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              for (final match in _implicitMatches)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Center(
                    child: Builder(
                      builder: (chipCtx) => CharacterMentionChip(
                        title: match.displayTitle,
                        category: match.entry?.category,
                        previewImagePath:
                            match.series?.coverImagePath ??
                            match.entry?.previewImagePath,
                        isSeries: match.isSeries,
                        seriesCount: match.series?.count,
                        hasVariants:
                            match.isSeries ||
                            (match.entry != null &&
                                match.entry!.hasSeries &&
                                widget.viewModel.library.mentionIndex
                                    .hasSeriesSiblings(match.entry!)),
                        tooltip: buildLibraryMentionTooltip(
                          context,
                          entry: match.entry,
                          series: match.series,
                        ),
                        removeTooltip: l10n.chatLibraryAutoLinkDismissTooltip,
                        onTap: () {
                          final token = match.isSeries
                              ? formatSeriesMentionToken(match.series!.name)
                              : match.entry!.title;
                          unawaited(
                            showAnchoredPopover<void>(
                              context: chipCtx,
                              preferAbove: true,
                              minWidth: widget.compact ? 280 : 260,
                              maxWidth: widget.compact ? 380 : 320,
                              maxHeight: 380,
                              builder: (_) => MentionChipPopoverSheet(
                                rawToken: token,
                                allEntries: widget.viewModel.library.entries,
                                onSwapToken: (selectedToken) {
                                  _inputController.appendMentionAtCursor(
                                    selectedToken,
                                  );
                                  _inputFocusNode.requestFocus();
                                },
                                onAppendToken: (extraToken) {
                                  _inputController.appendMentionAtCursor(
                                    extraToken,
                                  );
                                  _inputFocusNode.requestFocus();
                                },
                                onRemove: () {
                                  _mutateState(() {
                                    _suppressedImplicitKeys.add(match.key);
                                  });
                                  _refreshImplicitMatches();
                                },
                              ),
                            ),
                          );
                        },
                        onRemove: () {
                          _mutateState(() {
                            _suppressedImplicitKeys.add(match.key);
                          });
                          _refreshImplicitMatches();
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 待发送附件预览栏 (输入框内部顶部，有图片/动图/视频分帧或文本文件或处理中时平滑展开)
  Widget _buildAttachmentPreview() {
    final colors = context.colors;
    final hasContent =
        _pendingAttachments.isNotEmpty ||
        _pendingFiles.isNotEmpty ||
        _processingImage;
    return AppPanelReveal(
      visible: hasContent,
      openDuration: AppMotionDurations.fast,
      closeDuration: AppMotionDurations.quick,
      slideOffset: AppMotionDistances.base,
      enableBlur: false,
      animateSize: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xs,
        ),
        child: SizedBox(
          height: 78,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(
              top: AppSpacing.xsSm,
              right: AppSpacing.xsSm,
            ),
            children: [
              for (final attachment in _pendingAttachments)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.md),
                  child: ChatImageThumbnail(
                    bytes: attachment.bytes,
                    badgeLabel: attachment.image.isGif
                        ? 'GIF'
                        : (attachment.image.isVideoStoryboard ? 'VIDEO' : null),
                    onTap: () =>
                        showImageLightboxBytes(context, attachment.bytes),
                    onRemove: () {
                      _mutateState(
                        () => _pendingAttachments.remove(attachment),
                      );
                      _syncComposerNotifiers();
                    },
                  ),
                ),
              for (final file in _pendingFiles)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.md),
                  child: Center(
                    child: ChatFileAttachmentChip(
                      fileName: file.name,
                      sizeLabel: formatChatAttachmentSize(file.sizeBytes),
                      onTap: () => showChatFilePreviewDialog(context, file),
                      onRemove: () {
                        _mutateState(() => _pendingFiles.remove(file));
                        _syncComposerNotifiers();
                      },
                    ),
                  ),
                ),
              if (_processingImage)
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Center(
                    child: AppMatrixDotLoader(
                      variant: AppMatrixDotVariant.pulse,
                      rounded: true,
                      dotSize: 2.5,
                      gap: 2.0,
                      baseColor: colors.primary.withValues(
                        alpha: AppOpacity.borderSubtle,
                      ),
                      activeColor: colors.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------ 斜杠指令与 @ 角色自动补全 ------------------

  String? _resolveTypedDrillDownCommand(String text) {
    if (!text.startsWith('/')) return null;
    final wsMatch = RegExp(r'[\s\u3000]').firstMatch(text);
    if (wsMatch == null) return null;
    final def = findSlashCommand(text.substring(0, wsMatch.start));
    if (def == null) return null;
    final after = text.substring(wsMatch.end);
    if (after.contains('\n')) return null;
    if (def.name == '/nai') {
      final hasFlag = RegExp(
        r'(?:^|\s)--[a-zA-Z-]*$',
      ).hasMatch(after.trimLeft());
      return hasFlag ? '/nai' : null;
    }
    if (after.contains(RegExp(r'[\s\u3000]'))) return null;
    if (def.behavior == SlashCommandBehavior.picker ||
        (def.name == '/upscale' && widget.viewModel.supportsRtxUpscale)) {
      return def.name;
    }
    return null;
  }

  /// 文本或光标变化时重算补全建议 (支持 `/` 斜杠指令与 `@` 词库角色)
  void _updateComposerSuggestions() {
    if (!mounted) return;
    final text = _inputController.text;
    final selection = _inputController.selection;
    final cursor = selection.isValid && selection.isCollapsed
        ? selection.baseOffset
        : -1;

    if (!_forceSlashPaletteOpen && text == _dismissedToken) {
      _hideSuggestions();
      return;
    }

    // 1. 斜杠指令补全（文本以 `/` 开头且光标在末尾，或由 `+ -> /指令` 显式打开）
    final isSlashTrigger =
        _forceSlashPaletteOpen ||
        (text.startsWith('/') && cursor == text.length);
    if (isSlashTrigger) {
      final vm = widget.viewModel;
      final activeProvider = vm.config.activeLlmProvider;
      final activeModel = activeProvider.activeModel;
      final typedExpanded = _resolveTypedDrillDownCommand(text);
      final effectiveExpanded = _expandedSlashCommand ?? typedExpanded;
      final hasSlashFilterBar =
          effectiveExpanded == null && (_forceSlashPaletteOpen || text == '/');

      final suggestions = buildSlashSuggestions(
        text: text,
        skills: vm.availableSkills,
        presets: vm.presets,
        sessions: vm.chat.sessions,
        currentSessionId: vm.chat.currentSessionId,
        referencedSessionIds: {
          ...vm.chat.referencedSessions.keys,
          for (final s in _stagedSessions) s.id,
        },
        llmProviders: vm.config.llmProviders,
        activeProviderId: activeProvider.id,
        activeModelId: activeModel.id,
        currentThinkingEffort: vm.currentThinkingEffort,
        activePresetId: vm.chat.currentPreset.id,
        currentWidth: vm.params.width,
        currentHeight: vm.params.height,
        supportsRtxUpscale: vm.supportsRtxUpscale,
        stagedSkillIds: {for (final s in _stagedSkills) s.id},
        categoryFilter: hasSlashFilterBar ? _slashCategoryFilter : null,
        expandedCommand: effectiveExpanded,
        forceShowAllCommands: _forceSlashPaletteOpen,
        l10n: context.maybeL10n,
      );

      final keepOpenForEmpty =
          hasSlashFilterBar && _slashCategoryFilter != null ||
          effectiveExpanded != null;
      if (suggestions.isNotEmpty || keepOpenForEmpty) {
        final width =
            _composerShellKey.currentContext?.size?.width ??
            _inputFieldKey.currentContext?.size?.width;
        _mutateState(() {
          _suggestions = suggestions;
          _mentionSuggestions = const [];
          _activeMention = null;
          _suggestionsVisible = true;
          if (width != null && width > 0) {
            _fieldWidth = width;
          }
          if (_selectedIndex >= suggestions.length) _selectedIndex = 0;
        });
        _measureFieldWidth();
        if (!_overlayController.isShowing) _overlayController.show();
        return;
      }
    } else if (_expandedSlashCommand != null || _slashCategoryFilter != null) {
      _expandedSlashCommand = null;
      _slashCategoryFilter = null;
    }

    // 2. `@` 词库条目与系列补全
    if (cursor >= 1) {
      final mention = extractActiveCharacterMention(text, cursor);
      if (mention != null) {
        final mentionIndex = widget.viewModel.library.mentionIndex;
        final entries = mentionIndex.entries;
        final List<MentionSuggestionItem> matched;
        if (_expandedMentionSeries != null) {
          final freshMembers = resolveSeriesEntries(
            _expandedMentionSeries!.name,
            entries,
            index: mentionIndex,
          );
          if (freshMembers.isEmpty) {
            _expandedMentionSeries = null;
            matched = matchMentionSuggestions(
              mention.query,
              entries,
              categoryFilter: _mentionCategoryFilter,
              index: mentionIndex,
            );
          } else {
            final freshGroup = PromptLibrarySeriesGroup(
              name: _expandedMentionSeries!.name,
              entries: freshMembers,
            );
            _expandedMentionSeries = freshGroup;
            final q = mention.query.trim().toLowerCase();
            matched = [
              MentionSuggestionItem.series(freshGroup),
              for (final member in freshMembers)
                if (q.isEmpty ||
                    member.title.toLowerCase().contains(q) ||
                    member.tags.any((t) => t.toLowerCase().contains(q)) ||
                    freshGroup.name.toLowerCase().contains(q))
                  MentionSuggestionItem.entry(member),
            ];
          }
        } else {
          matched = matchMentionSuggestions(
            mention.query,
            entries,
            categoryFilter: _mentionCategoryFilter,
            index: mentionIndex,
          );
        }

        if (matched.isNotEmpty || _mentionCategoryFilter != null) {
          final width =
              _composerShellKey.currentContext?.size?.width ??
              _inputFieldKey.currentContext?.size?.width;
          _mutateState(() {
            _suggestions = const [];
            _mentionSuggestions = matched;
            _activeMention = mention;
            _suggestionsVisible = true;
            if (width != null && width > 0) {
              _fieldWidth = width;
            }
            if (_selectedIndex >= matched.length) _selectedIndex = 0;
          });
          _measureFieldWidth();
          if (!_overlayController.isShowing) _overlayController.show();
          return;
        }
      }
    }

    _hideSuggestions();
  }

  /// 帧后回调里测量输入栏外框宽度并缓存 (size 只能在布局完成后读取)
  void _measureFieldWidth() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final width =
          _composerShellKey.currentContext?.size?.width ??
          _inputFieldKey.currentContext?.size?.width;
      if (width != null && width > 0 && width != _fieldWidth) {
        _mutateState(() => _fieldWidth = width);
      }
    });
  }

  void _hideSuggestions() {
    if (!mounted) return;
    _forceSlashPaletteOpen = false;
    if (!_suggestionsVisible && !_overlayController.isShowing) return;
    if (AppMotion.shouldReduceMotion(context) ||
        !_overlayController.isShowing) {
      if (_overlayController.isShowing) _overlayController.hide();
      if (_suggestions.isNotEmpty ||
          _mentionSuggestions.isNotEmpty ||
          _slashCategoryFilter != null ||
          _expandedSlashCommand != null ||
          _suggestionsVisible) {
        _mutateState(() {
          _suggestions = const [];
          _slashCategoryFilter = null;
          _expandedSlashCommand = null;
          _mentionSuggestions = const [];
          _activeMention = null;
          _mentionCategoryFilter = null;
          _expandedMentionSeries = null;
          _suggestionsVisible = false;
          _selectedIndex = 0;
        });
      }
      return;
    }
    _mutateState(() => _suggestionsVisible = false);
  }

  void _handleSlashOverlayDismissed() {
    if (!mounted || _suggestionsVisible) return;
    if (_overlayController.isShowing) _overlayController.hide();
    if (_suggestions.isNotEmpty ||
        _slashCategoryFilter != null ||
        _expandedSlashCommand != null ||
        _mentionSuggestions.isNotEmpty ||
        _mentionCategoryFilter != null ||
        _expandedMentionSeries != null) {
      _mutateState(() {
        _suggestions = const [];
        _slashCategoryFilter = null;
        _expandedSlashCommand = null;
        _mentionSuggestions = const [];
        _activeMention = null;
        _mentionCategoryFilter = null;
        _expandedMentionSeries = null;
        _selectedIndex = 0;
      });
    }
  }

  bool get _isSlashPanelActive =>
      _suggestionsVisible &&
      (_suggestions.isNotEmpty ||
          _slashCategoryFilter != null ||
          _expandedSlashCommand != null ||
          _forceSlashPaletteOpen);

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

  /// 悬浮于输入框上方的补全面板 (Overlay + Follower 锚定)
  Widget _buildSlashOverlay(BuildContext overlayContext) {
    final showSlashPanel =
        _suggestions.isNotEmpty ||
        _slashCategoryFilter != null ||
        _expandedSlashCommand != null ||
        _forceSlashPaletteOpen;
    if (!showSlashPanel &&
        _mentionSuggestions.isEmpty &&
        _mentionCategoryFilter == null) {
      return const SizedBox.shrink();
    }
    final mentionIndex = widget.viewModel.library.mentionIndex;
    final categories = mentionIndex.categories;
    final hasSeries = mentionIndex.hasMultiEntrySeries;
    final effectiveExpanded =
        _expandedSlashCommand ??
        _resolveTypedDrillDownCommand(_inputController.text);
    final showCategoryBar =
        effectiveExpanded == null &&
        (_forceSlashPaletteOpen || _inputController.text == '/');

    final Widget panel = showSlashPanel
        ? SlashSuggestionPanel(
            suggestions: _suggestions,
            selectedIndex: _selectedIndex,
            activeCategory: _slashCategoryFilter,
            showCategoryBar: showCategoryBar,
            expandedCommand: effectiveExpanded,
            onCategoryChanged: (cat) {
              _mutateState(() {
                _slashCategoryFilter = cat;
                _selectedIndex = 0;
              });
              _updateComposerSuggestions();
              _inputFocusNode.requestFocus();
            },
            onBack: _exitSlashDrillDown,
            onSelected: (index) => _applySuggestion(_suggestions[index]),
            onHovered: (index) {
              if (index != _selectedIndex) {
                _mutateState(() => _selectedIndex = index);
              }
            },
          )
        : CharacterMentionPanel(
            items: _mentionSuggestions,
            selectedIndex: _selectedIndex,
            activeFilter: _mentionCategoryFilter,
            availableCategories: categories,
            hasSeries: hasSeries,
            expandedSeries: _expandedMentionSeries,
            referencedTokens: _inputController.referencedNormalizedTokens(),
            onFilterChanged: (filter) {
              _mutateState(() {
                _mentionCategoryFilter = filter;
                _expandedMentionSeries = null;
                _selectedIndex = 0;
              });
              _updateComposerSuggestions();
              _inputFocusNode.requestFocus();
            },
            onExpandSeries: (series) {
              _mutateState(() {
                _expandedMentionSeries = series;
                _selectedIndex = 0;
              });
              _updateComposerSuggestions();
              _inputFocusNode.requestFocus();
            },
            onSelected: (index) =>
                _applyMentionItem(_mentionSuggestions[index]),
            onHovered: (index) {
              if (index != _selectedIndex) {
                _mutateState(() => _selectedIndex = index);
              }
            },
          );

    final viewportSize = MediaQuery.sizeOf(overlayContext);
    final viewportPadding = MediaQuery.paddingOf(overlayContext);
    final safeViewportWidth =
        (viewportSize.width -
                viewportPadding.left -
                viewportPadding.right -
                AppSpacing.md * 2)
            .clamp(240.0, 560.0)
            .toDouble();
    final panelWidth = widget.compact
        ? math
              .max(_fieldWidth, safeViewportWidth)
              .clamp(240.0, safeViewportWidth)
              .toDouble()
        : _fieldWidth.clamp(260.0, safeViewportWidth).toDouble();

    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _composerLayerLink,
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomLeft,
        offset: const Offset(0, -6),
        showWhenUnlinked: false,
        child: SizedBox(
          width: panelWidth,
          child: TapRegion(
            groupId: _composerTapRegionGroupId,
            child: AppOverlayTransitionShell(
              visible: _suggestionsVisible,
              alignment: Alignment.bottomLeft,
              onDismissComplete: _handleSlashOverlayDismissed,
              child: panel,
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入框顶部已引用的历史会话胶囊
class _StagedSessionChip extends StatelessWidget {
  final SlashSessionChipInfo session;
  final String removeTooltip;
  final VoidCallback onRemove;

  const _StagedSessionChip({
    required this.session,
    required this.removeTooltip,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tip = session.messageCount > 0
        ? '${session.title} (${context.l10n.slashSessionMsgCount(session.messageCount)})'
        : session.title;

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: tip,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xsSm,
          AppSpacing.xxs,
          AppSpacing.xs,
          AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: colors.primaryTint,
          borderRadius: BorderRadius.circular(AppRadius.smMd),
          border: Border.all(
            color: colors.primary.withValues(alpha: AppOpacity.borderSubtle),
          ),
        ),
        child: AppIconLabel(
          gap: AppSpacing.xs,
          trailingGap: AppSpacing.xs,
          leading: Icon(
            Icons.chat_bubble_outline_rounded,
            size: 11.5,
            color: colors.primary,
          ),
          label: session.title,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.1,
            fontWeight: FontWeight.w500,
            color: colors.primary,
          ),
          labelWidget: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              session.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.1,
                fontWeight: FontWeight.w500,
                color: colors.primary,
              ),
            ),
          ),
          trailing: AppTactilePressable(
            tier: AppTactileTier.micro,
            onTap: onRemove,
            semanticLabel: removeTooltip,
            semanticButton: true,
            child: AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
              message: removeTooltip,
              child: Icon(
                Icons.close_rounded,
                size: 12,
                color: colors.primary.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入框顶部已挂载技能胶囊（视觉对齐 `CharacterMentionChip`）
class _StagedSkillChip extends StatelessWidget {
  final SlashSkillChipInfo skill;
  final String removeTooltip;
  final VoidCallback onRemove;

  const _StagedSkillChip({
    required this.skill,
    required this.removeTooltip,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tip = skill.description.trim().isNotEmpty
        ? '${skill.name}\n${skill.description.trim()}'
        : skill.name;

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: tip,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xsSm,
          AppSpacing.xxs,
          AppSpacing.xs,
          AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: colors.primaryTint,
          borderRadius: BorderRadius.circular(AppRadius.smMd),
          border: Border.all(
            color: colors.primary.withValues(alpha: AppOpacity.borderSubtle),
          ),
        ),
        child: AppIconLabel(
          gap: AppSpacing.xs,
          trailingGap: AppSpacing.xs,
          leading: Icon(
            Icons.extension_outlined,
            size: 11.5,
            color: colors.primary,
          ),
          label: skill.name,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.1,
            fontWeight: FontWeight.w500,
            color: colors.primary,
          ),
          labelWidget: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 168),
            child: Text(
              skill.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.1,
                fontWeight: FontWeight.w500,
                color: colors.primary,
              ),
            ),
          ),
          trailing: AppTactilePressable(
            tier: AppTactileTier.micro,
            onTap: onRemove,
            semanticLabel: removeTooltip,
            semanticButton: true,
            child: AppTooltip(
              triggerMode: TooltipTriggerMode.longPress,
              message: removeTooltip,
              child: Icon(
                Icons.close_rounded,
                size: 12,
                color: colors.primary.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
