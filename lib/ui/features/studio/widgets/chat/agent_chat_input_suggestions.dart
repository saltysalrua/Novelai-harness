part of '../agent_chat_input_bar.dart';

extension _AgentChatInputSuggestions on _AgentChatInputBarState {
  String? _resolveTypedDrillDownCommand(String text) {
    if (!text.startsWith('/')) return null;
    final wsMatch = RegExp(r'[\s\u3000]').firstMatch(text);
    if (wsMatch == null) return null;
    final def = findSlashCommand(text.substring(0, wsMatch.start));
    if (def == null) return null;
    final after = text.substring(wsMatch.end);
    if (after.contains('\n')) return null;
    if (def.name == '/nai') {
      final hasFlag = RegExp(r'(?:^|\s)--[a-zA-Z-]*$')
          .hasMatch(after.trimLeft());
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
