part of '../agent_chat_input_bar.dart';

extension _AgentChatInputSuggestions on _AgentChatInputBarState {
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
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.link_rounded, size: 12, color: colors.textMuted),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      l10n.chatLibraryAutoLinkedLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xsSm),
                  ],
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

  /// 文本或光标变化时重算补全建议 (支持 `/` 斜杠指令与 `@` 词库角色)
  void _updateComposerSuggestions() {
    if (!mounted) return;
    final text = _inputController.text;
    final selection = _inputController.selection;
    final cursor = selection.isValid && selection.isCollapsed
        ? selection.baseOffset
        : -1;

    if (text == _dismissedToken) {
      _hideSuggestions();
      return;
    }

    // 1. 斜杠指令补全 (仅光标位于末尾时展示)
    if (text.startsWith('/') && cursor == text.length) {
      final suggestions = buildSlashSuggestions(
        text: text,
        skills: widget.viewModel.availableSkills,
        presets: widget.viewModel.presets,
        l10n: context.maybeL10n,
      );
      if (suggestions.isNotEmpty) {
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
    if (!_suggestionsVisible && !_overlayController.isShowing) return;
    if (AppMotion.shouldReduceMotion(context) ||
        !_overlayController.isShowing) {
      if (_overlayController.isShowing) _overlayController.hide();
      if (_suggestions.isNotEmpty ||
          _mentionSuggestions.isNotEmpty ||
          _suggestionsVisible) {
        _mutateState(() {
          _suggestions = const [];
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
        _mentionSuggestions.isNotEmpty ||
        _mentionCategoryFilter != null ||
        _expandedMentionSeries != null) {
      _mutateState(() {
        _suggestions = const [];
        _mentionSuggestions = const [];
        _activeMention = null;
        _mentionCategoryFilter = null;
        _expandedMentionSeries = null;
        _selectedIndex = 0;
      });
    }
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
    final activeCount = _suggestions.isNotEmpty
        ? _suggestions.length
        : _mentionSuggestions.length;
    if (activeCount == 0) return KeyEventResult.ignored;

    final key = event.logicalKey;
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
    if (key == LogicalKeyboardKey.arrowRight &&
        _mentionSuggestions.isNotEmpty &&
        _expandedMentionSeries == null) {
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
    if (key == LogicalKeyboardKey.arrowLeft && _expandedMentionSeries != null) {
      _mutateState(() {
        _expandedMentionSeries = null;
        _selectedIndex = 0;
      });
      _updateComposerSuggestions();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab || key == LogicalKeyboardKey.enter) {
      if (_suggestions.isNotEmpty) {
        _applySuggestion(_suggestions[_selectedIndex]);
      } else if (_mentionSuggestions.isNotEmpty) {
        _applyMentionItem(_mentionSuggestions[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _dismissedToken = _inputController.text;
      _hideSuggestions();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 应用斜杠补全: 替换指令名或第一个参数，并在末尾追加空格
  void _applySuggestion(SlashSuggestion suggestion) {
    final text = _inputController.text;
    final spaceIdx = text.indexOf(' ');
    final newText = spaceIdx == -1
        ? '${suggestion.completion} '
        : '${text.substring(0, spaceIdx)} ${suggestion.completion} ';
    _inputController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
    _dismissedToken = '';
    _hideSuggestions();
    _inputFocusNode.requestFocus();
    _scheduleRevealCaret();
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
    if (_suggestions.isEmpty &&
        _mentionSuggestions.isEmpty &&
        _mentionCategoryFilter == null) {
      return const SizedBox.shrink();
    }
    final mentionIndex = widget.viewModel.library.mentionIndex;
    final categories = mentionIndex.categories;
    final hasSeries = mentionIndex.hasMultiEntrySeries;

    final Widget panel = _suggestions.isNotEmpty
        ? SlashSuggestionPanel(
            suggestions: _suggestions,
            selectedIndex: _selectedIndex,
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
