part of '../agent_chat_card.dart';

extension _AgentChatCardViews on AgentChatCardState {
  /// 移动端 Stage B 全出血对话舞台：全出血消息流 + 顶部透明渐变悬浮控制 + 底部悬浮毛玻璃输入胶囊
  Widget _buildCompactChatStage() {
    final colors = context.colors;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topReserve = mediaPadding.top + 62.0;
    final bottomReserve = mediaPadding.bottom + 104.0;
    final inputBar = AgentChatInputBar(
      viewModel: widget.viewModel,
      compact: true,
      onSent: _scrollToBottom,
      onOpenRewind: openRewindView,
      onOpenSessions: () => _switchView(_AgentCardView.sessions),
      onOpenExport: () =>
          ChatContextExportDialog.show(context, viewModel: widget.viewModel),
    );

    return BackdropGroup(
      backdropKey: _compactBackdropKey,
      child: AppFloatingDockBlurScope(
        suspendBlur: _blurMotionController,
        controller: _blurMotionController,
        child: ColoredBox(
          color: colors.cardBackground,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: _buildChatMessageStage(
                  floatingChrome: true,
                  listPadding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    topReserve,
                    AppSpacing.md,
                    bottomReserve,
                  ),
                  scrollButtonBottom: mediaPadding.bottom + 98.0,
                  compactKeyboardAwareScrollButton: true,
                ),
              ),

              // 顶部柔和渐隐遮罩 + 无框色阶悬浮控制栏
              Positioned.fill(
                child: AppFloatingHeaderScrim(
                  scrimHeight: topReserve + 8,
                  scrimColor: colors.cardBackground,
                  smooth: true,
                  header: _buildCompactFloatingHeaderBar(),
                ),
              ),

              // 底部柔和渐隐遮罩（滚动消息在悬浮输入胶囊与双圆点指示器后方平滑淡出）
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AppEdgeScrim.smooth(
                  side: AppEdgeScrimSide.bottom,
                  height: mediaPadding.bottom + 76,
                  scrimColor: colors.cardBackground,
                ),
              ),

              // 底部无框色阶悬浮胶囊输入栏 (仅此处局部监听 viewInsets，键盘升降动画期间消息流零重建)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Builder(
                    builder: (insetsContext) {
                      final keyboardVisible =
                          MediaQuery.viewInsetsOf(insetsContext).bottom > 0;
                      return AnimatedPadding(
                        duration: AppMotion.resolveDuration(
                          insetsContext,
                          AppMotionDurations.quick,
                        ),
                        curve: AppMotionCurves.smoothOut,
                        padding: EdgeInsets.only(
                          bottom: keyboardVisible ? 0 : AppSpacing.xl,
                        ),
                        child: inputBar,
                      );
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

  /// 移动端与桌面端共享的顶部悬浮控制栏骨架：
  /// 左：正圆会话抽屉按钮；中：可选内容区或占位弹力间距；右：回溯 + 新建会话胶囊。
  Widget _buildChatHeaderRow({
    required Key key,
    required String rewindTooltip,
    Widget? center,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          StudioTourAnchor(
            id: StudioTourAnchorId.chatSessionsButton,
            child: AppIconButton(
              key: const ValueKey('chat_sessions_button'),
              icon: Icons.menu_rounded,
              size: 36,
              iconSize: 18,
              radius: AppRadius.pill,
              tooltip: l10n.sessionTitle,
              variant: AppIconButtonVariant.floating,
              backgroundColor: colors.elevatedBackground,
              onPressed: () => _switchView(_AgentCardView.sessions),
            ),
          ),
          if (center != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: center),
            const SizedBox(width: AppSpacing.sm),
          ] else
            const Spacer(),
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            backgroundColor: colors.elevatedBackground,
            radius: AppRadius.pill,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: SizedBox(
              height: 36,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListenableBuilder(
                    listenable: widget.viewModel.canvas,
                    builder: (context, _) => AppIconButton(
                      key: const ValueKey('chat_export_bundle_button'),
                      icon: Icons.archive_outlined,
                      size: 32,
                      iconSize: 17,
                      radius: AppRadius.pill,
                      tooltip: l10n.chatExportBundleTooltip,
                      variant: AppIconButtonVariant.ghost,
                      onPressed:
                          widget.viewModel.chat.isChatStreaming ||
                              (widget.viewModel.chat.messages.isEmpty &&
                                  widget.viewModel.canvas.gallery.isEmpty)
                          ? null
                          : () => ChatContextExportDialog.show(
                              context,
                              viewModel: widget.viewModel,
                            ),
                    ),
                  ),
                  StudioTourAnchor(
                    id: StudioTourAnchorId.chatRewindButton,
                    child: AppIconButton(
                      key: const ValueKey('chat_rewind_button'),
                      icon: Icons.history_rounded,
                      size: 32,
                      iconSize: 17,
                      radius: AppRadius.pill,
                      tooltip: rewindTooltip,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: openRewindView,
                    ),
                  ),
                  StudioTourAnchor(
                    id: StudioTourAnchorId.chatNewSessionButton,
                    child: AppIconButton(
                      key: const ValueKey('chat_new_session_button'),
                      icon: Icons.maps_ugc_rounded,
                      size: 32,
                      iconSize: 16,
                      radius: AppRadius.pill,
                      tooltip: l10n.sessionNew,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: widget.viewModel.chat.isChatStreaming
                          ? null
                          : () async {
                              await widget.viewModel.chat.createNewSession();
                              if (mounted) _scrollToBottom(animate: false);
                            },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 移动端 Stage B 顶部无背景悬浮控制条：
  /// 左：正圆会话菜单键 + 一体化大按钮 (双行同时显示预设名与模型/思考档位，点开一站式切换)；
  /// 右：回溯 + 新建会话毛玻璃胶囊。
  Widget _buildCompactFloatingHeaderBar() {
    final l10n = context.l10n;
    final currentPreset = widget.viewModel.chat.currentPreset;
    final activeProvider = widget.viewModel.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final currentEffort = widget.viewModel.currentThinkingEffort;
    final showThinking =
        activeModel.supportsThinking && currentEffort != ThinkingEffort.none;
    final effortLabel = showThinking
        ? thinkingEffortLabelOf(l10n, currentEffort)
        : '';

    return _buildChatHeaderRow(
      key: const ValueKey('mobile_chat_floating_header'),
      rewindTooltip: l10n.rewindTitle,
      center: Align(
        alignment: Alignment.centerLeft,
        child: StudioTourAnchor(
          id: StudioTourAnchorId.chatModelPicker,
          child: _MobileModelTriggerButton(
            viewModel: widget.viewModel,
            presetName: currentPreset.name,
            modelName: activeModel.name,
            effortLabel: effortLabel,
          ),
        ),
      ),
    );
  }

  /// 对话消息流舞台 (消息列表 + 拖拽冻结监听 + 悬浮回到底部按钮)
  Widget _buildChatMessageStage({
    required bool floatingChrome,
    EdgeInsetsGeometry? listPadding,
    double scrollButtonBottom = 12,
    bool compactKeyboardAwareScrollButton = false,
  }) {
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            key: _messageListAreaKey,
            onPointerDown: (event) {
              _noteUserScrollIntent();
              _pressedPointers++;
              if (_isScrollbarZonePress(event) && !_thumbHeld) {
                _thumbHeld = true;
                _engageExtentFreeze();
              }
            },
            onPointerUp: (_) {
              _pressedPointers = _pressedPointers > 0
                  ? _pressedPointers - 1
                  : 0;
              _thumbHeld = false;
              _maybeUnfreezeExtent();
              _resumeFollowingAtBottom();
            },
            onPointerCancel: (_) {
              _pressedPointers = _pressedPointers > 0
                  ? _pressedPointers - 1
                  : 0;
              _thumbHeld = false;
              _maybeUnfreezeExtent();
              _resumeFollowingAtBottom();
            },
            onPointerSignal: _onPointerSignal,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: _buildMessageList(padding: listPadding),
            ),
          ),
        ),
        Positioned(
          right: 14,
          bottom: 0,
          child: Builder(
            builder: (btnContext) {
              final keyboardVisible =
                  compactKeyboardAwareScrollButton &&
                  MediaQuery.viewInsetsOf(btnContext).bottom > 0;
              final effectiveBottom = keyboardVisible
                  ? (scrollButtonBottom - 20.0).clamp(0.0, double.infinity)
                  : scrollButtonBottom;
              return AnimatedPadding(
                duration: AppMotion.resolveDuration(
                  btnContext,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                padding: EdgeInsets.only(bottom: effectiveBottom),
                child: ValueListenableBuilder<bool>(
                  valueListenable: _showScrollToBottom,
                  builder: (context, visible, _) {
                    return AppPanelReveal(
                      visible: visible,
                      openDuration: AppMotionDurations.fast,
                      closeDuration: AppMotionDurations.quick,
                      slideOffset: AppMotionDistances.medium,
                      enableBlur: false,
                      animateSize: false,
                      alignment: Alignment.bottomRight,
                      child: IgnorePointer(
                        ignoring: !visible,
                        child: AppIconButton(
                          key: const ValueKey('chat_scroll_to_bottom_button'),
                          icon: Icons.arrow_downward_rounded,
                          size: 34,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.floating,
                          tooltip:
                              context.maybeL10n?.chatScrollToBottomTooltip ??
                              '回到底部',
                          onPressed: () => _scrollToBottom(animate: true),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// 桌面端顶部悬浮操作栏（与窄屏、会话管理、历史回溯统一无框色阶悬浮按钮语言）：
  /// 左：正圆会话管理浮钮；右：回溯 + 新建会话一体化色阶悬浮胶囊。
  Widget _buildDesktopTopHeader() {
    final l10n = context.l10n;
    final isDesktop = context.isDesktopPlatform;

    return _buildChatHeaderRow(
      key: const ValueKey('desktop_chat_top_header'),
      rewindTooltip: isDesktop
          ? l10n.rewindTitleWithShortcut
          : l10n.rewindTitle,
    );
  }

  /// 整轮过程聚合：
  /// 1. 精确配对每条助手消息的工具调用与紧随其后的工具结果；
  /// 2. 将同一轮内连续的无正文中间思考/工具助手消息合并为一个有序 [AgentProcessStep] 列表，
  ///    统一挂到本轮最终正文回复（若无最终正文则挂到本轮末条过程消息），其余中间消息与已配对工具行隐藏。
  ({
    Map<int, List<AgentProcessStep>> processStepsByAnchor,
    Set<int> hiddenIndices,
  })
  _computeTurnLayout(List<AgentMessage> messages) {
    final pairedByAssistant = <int, List<AgentMessage?>>{};
    final mergedToolIndices = <int>{};

    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      final calls = msg.toolCalls;
      if (msg.role != AgentRole.assistant || calls == null || calls.isEmpty) {
        continue;
      }

      var end = i + 1;
      while (end < messages.length && messages[end].role == AgentRole.tool) {
        end++;
      }
      if (end == i + 1) continue;

      final claimed = <int>{};
      final paired = List<AgentMessage?>.filled(calls.length, null);

      for (var cIdx = 0; cIdx < calls.length; cIdx++) {
        final callId = calls[cIdx].id;
        if (callId.isEmpty) continue;
        for (var tIdx = i + 1; tIdx < end; tIdx++) {
          if (claimed.contains(tIdx)) continue;
          if (messages[tIdx].toolCallId == callId) {
            paired[cIdx] = messages[tIdx];
            claimed.add(tIdx);
            break;
          }
        }
      }

      for (var cIdx = 0; cIdx < calls.length; cIdx++) {
        if (paired[cIdx] != null) continue;
        final callName = calls[cIdx].name;
        for (var tIdx = i + 1; tIdx < end; tIdx++) {
          if (claimed.contains(tIdx)) continue;
          final toolMsg = messages[tIdx];
          if ((toolMsg.toolCallId == null || toolMsg.toolCallId!.isEmpty) &&
              toolMsg.toolName == callName) {
            paired[cIdx] = toolMsg;
            claimed.add(tIdx);
            break;
          }
        }
      }

      for (var cIdx = 0; cIdx < calls.length; cIdx++) {
        if (paired[cIdx] != null) continue;
        for (var tIdx = i + 1; tIdx < end; tIdx++) {
          if (claimed.contains(tIdx)) continue;
          final toolMsg = messages[tIdx];
          if (toolMsg.toolCallId == null || toolMsg.toolCallId!.isEmpty) {
            paired[cIdx] = toolMsg;
            claimed.add(tIdx);
            break;
          }
        }
      }

      pairedByAssistant[i] = paired;
      mergedToolIndices.addAll(claimed);
    }

    final processStepsByAnchor = <int, List<AgentProcessStep>>{};
    final hiddenIndices = <int>{...mergedToolIndices};
    final pendingSteps = <AgentProcessStep>[];
    final pendingAssistantIndices = <int>[];

    void flushPendingToLastAssistant() {
      if (pendingAssistantIndices.isEmpty) return;
      final anchor = pendingAssistantIndices.last;
      if (pendingSteps.isNotEmpty) {
        processStepsByAnchor[anchor] = List<AgentProcessStep>.unmodifiable(
          pendingSteps,
        );
      }
      for (var k = 0; k < pendingAssistantIndices.length - 1; k++) {
        hiddenIndices.add(pendingAssistantIndices[k]);
      }
      pendingSteps.clear();
      pendingAssistantIndices.clear();
    }

    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      switch (msg.role) {
        case AgentRole.system:
          if (msg.isUserSystemInstruction && msg.content.trim().isNotEmpty) {
            flushPendingToLastAssistant();
          }
        case AgentRole.user:
          flushPendingToLastAssistant();
        case AgentRole.tool:
          if (!mergedToolIndices.contains(i)) {
            flushPendingToLastAssistant();
          }
        case AgentRole.assistant:
          final mySteps = <AgentProcessStep>[];
          final strippedThoughts = ReplyMarker.strip(msg.thoughts).trim();
          if (strippedThoughts.isNotEmpty) {
            mySteps.add(
              AgentThoughtStep(sourceMessageId: msg.id, text: msg.thoughts),
            );
          }
          final calls = msg.toolCalls;
          if (calls != null && calls.isNotEmpty) {
            final paired = pairedByAssistant[i] ?? const <AgentMessage?>[];
            for (var cIdx = 0; cIdx < calls.length; cIdx++) {
              mySteps.add(
                AgentToolStep(
                  sourceMessageId: msg.id,
                  callIndex: cIdx,
                  call: calls[cIdx],
                  result: cIdx < paired.length ? paired[cIdx] : null,
                ),
              );
            }
          }

          final hasBody = ReplyMarker.strip(msg.content).trim().isNotEmpty;
          if (!hasBody && mySteps.isNotEmpty) {
            pendingSteps.addAll(mySteps);
            pendingAssistantIndices.add(i);
          } else if (hasBody) {
            final combined = <AgentProcessStep>[...pendingSteps, ...mySteps];
            if (combined.isNotEmpty) {
              processStepsByAnchor[i] = List<AgentProcessStep>.unmodifiable(
                combined,
              );
            }
            hiddenIndices.addAll(pendingAssistantIndices);
            pendingSteps.clear();
            pendingAssistantIndices.clear();
          } else {
            flushPendingToLastAssistant();
          }
      }
    }
    flushPendingToLastAssistant();

    return (
      processStepsByAnchor: processStepsByAnchor,
      hiddenIndices: hiddenIndices,
    );
  }

  bool _sameProcessSteps(List<AgentProcessStep> a, List<AgentProcessStep> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final left = a[i];
      final right = b[i];
      if (left is AgentThoughtStep && right is AgentThoughtStep) {
        if (left.sourceMessageId != right.sourceMessageId ||
            left.text != right.text) {
          return false;
        }
      } else if (left is AgentToolStep && right is AgentToolStep) {
        if (left.sourceMessageId != right.sourceMessageId ||
            left.callIndex != right.callIndex ||
            !identical(left.call, right.call) ||
            !identical(left.result, right.result)) {
          return false;
        }
      } else {
        return false;
      }
    }
    return true;
  }

  /// 消息流: 历史消息 + 流式输出占位 + 内嵌提问卡片
  Widget _buildMessageList({EdgeInsetsGeometry? padding}) {
    // 握把/触控拖拽手势期间以冻结快照渲染，延后实时内容增删
    final frozen = _extentFrozen;
    final messages = frozen ? _frozenMessages! : widget.viewModel.chat.messages;
    final isStreaming = frozen
        ? _frozenStreamingActive
        : widget.viewModel.chat.isChatStreaming;
    final activePrompt = frozen
        ? _frozenQuestion
        : widget.viewModel.chat.activeQuestionView;
    final modelError = frozen
        ? _frozenModelError
        : widget.viewModel.chat.lastModelError;
    final thinkingExpanded = frozen
        ? _frozenThinkingExpanded
        : widget.viewModel.chat.isThinkingExpanded;

    final ({
      Map<int, List<AgentProcessStep>> processStepsByAnchor,
      Set<int> hiddenIndices,
    })
    turnLayout;
    final Set<String> newMessageIds;
    final lastPaired = _lastPairedMessages;
    final cachedLayout = _cachedTurnLayout;
    if (lastPaired != null &&
        cachedLayout != null &&
        _sameMessageSnapshot(lastPaired, messages)) {
      newMessageIds = const <String>{};
      turnLayout = cachedLayout;
    } else {
      final liveIds = messages.map((message) => message.id).toSet();
      _messageWidgetCache.removeWhere((id, _) => !liveIds.contains(id));
      final diffIds = _initialMessagesCaptured
          ? liveIds.difference(_knownMessageIds)
          : const <String>{};
      // 批量加载历史消息（超过 3 条）或当前页处于离屏静默态时不触发入场淡入动效，
      // 仅对可见态下实时新入列消息执行轻量淡入，避免离屏落库消息冻结在半透明状态
      final isPageTickerActive = TickerMode.valuesOf(context).enabled;
      newMessageIds = (isPageTickerActive && diffIds.length <= 3)
          ? diffIds
          : const <String>{};
      _knownMessageIds.addAll(liveIds);
      _initialMessagesCaptured = true;
      turnLayout = _computeTurnLayout(messages);
      _lastPairedMessages = List<AgentMessage>.of(messages, growable: false);
      _cachedTurnLayout = turnLayout;
    }

    var lastVisibleIndex = -1;
    for (var i = messages.length - 1; i >= 0; i--) {
      if (!turnLayout.hiddenIndices.contains(i)) {
        lastVisibleIndex = i;
        break;
      }
    }

    // 当最后一条可见消息是尚未产出正文的活跃助手过程锚点（无论工具仍在执行，还是刚返回结果、
    // 模型正在处理中/思考下一轮），都将后续流式状态直接合流进同一条 AgentProcessTimeline 竖线，
    // 彻底消除底部另起脱离竖线的“处理中...”或假“完成”闪烁。
    final lastProcessSteps = lastVisibleIndex >= 0
        ? (turnLayout.processStepsByAnchor[lastVisibleIndex] ??
              const <AgentProcessStep>[])
        : const <AgentProcessStep>[];
    final lastVisibleMessage = lastVisibleIndex >= 0
        ? messages[lastVisibleIndex]
        : null;
    final hasActiveProcessTurn =
        isStreaming &&
        lastVisibleMessage != null &&
        lastVisibleMessage.role == AgentRole.assistant &&
        lastProcessSteps.isNotEmpty &&
        ReplyMarker.strip(lastVisibleMessage.content).trim().isEmpty;
    final showStreamingBubble = isStreaming && !hasActiveProcessTurn;

    final streamingSlot = showStreamingBubble ? 1 : 0;
    final promptSlot = activePrompt != null ? 1 : 0;
    final showModelError = !isStreaming && modelError != null;
    final errorSlot = showModelError ? 1 : 0;
    final continuationBranches = frozen || isStreaming
        ? const <SessionBranchOption>[]
        : widget.viewModel.chat.continuationBranches;
    final tailBranchSlot = continuationBranches.isNotEmpty ? 1 : 0;

    final list = ListView.builder(
      key: ValueKey(widget.viewModel.chat.currentSessionId),
      controller: _scrollController,
      padding: padding ?? const EdgeInsets.all(AppSpacing.md),
      // 提高预渲染视口，配合 Widget 缓存让快速滚动不逐帧解析 Markdown
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      addAutomaticKeepAlives: true,
      itemCount:
          messages.length +
          streamingSlot +
          promptSlot +
          errorSlot +
          tailBranchSlot,
      itemBuilder: (context, index) {
        if (index == messages.length && showStreamingBubble) {
          // 流式增量局部刷新：只重建气泡子树，主工作台与参数面板零重绘；
          // 气泡内容增长时顺带驱动底部跟随滚动判定。
          // 拖拽冻结期间返回最近一次构建的气泡实体，内容高度不动
          return ListenableBuilder(
            listenable: widget.viewModel.chat.streamingText,
            builder: (context, _) {
              final frozenBubble = _frozenStreamingBubble;
              if (_extentFrozen && frozenBubble != null) {
                return frozenBubble;
              }
              final streaming = widget.viewModel.chat.streamingText;
              final bubble = ZoomSafeSelectableItem(
                child: StreamingMessageBubble(
                  thoughts: streaming.strippedThoughts,
                  content: streaming.strippedContent,
                  thinkingExpanded: thinkingExpanded,
                  notice: streaming.notice,
                  onSkipRetryDelay: widget.viewModel.chat.skipRetryDelay,
                  alreadyStripped: true,
                ),
              );
              _frozenStreamingBubble = bubble;
              return bubble;
            },
          );
        }
        if (activePrompt != null && index == messages.length + streamingSlot) {
          return InlineAgentQuestionCard(
            key: ObjectKey(activePrompt),
            prompt: activePrompt,
            onSubmit: widget.viewModel.chat.submitActiveQuestion,
            onCancel: widget.viewModel.chat.cancelActiveQuestion,
          );
        }
        if (showModelError &&
            index == messages.length + streamingSlot + promptSlot) {
          final canRetry = widget.viewModel.chat.canRetryLastTurn;
          return ZoomSafeSelectableItem(
            child: ChatModelErrorCard(
              key: const ValueKey('chat_model_error_card'),
              message: modelError.message,
              modelLabel: modelError.modelLabel,
              attemptReasons: modelError.attemptReasons,
              onDismiss: widget.viewModel.chat.dismissModelError,
              onQuickRetry: canRetry
                  ? () => unawaited(widget.viewModel.chat.retryLastTurn())
                  : null,
              onRetryUntilSuccess: canRetry
                  ? () => unawaited(
                      widget.viewModel.chat.retryLastTurn(untilSuccess: true),
                    )
                  : null,
            ),
          );
        }
        if (tailBranchSlot > 0 &&
            index == messages.length + streamingSlot + promptSlot + errorSlot) {
          return ChatContinuationBranchBanner(
            branches: continuationBranches,
            onSwitchBranch: (entryId) =>
                unawaited(widget.viewModel.chat.switchToBranchEntry(entryId)),
            onOpenRewind: openRewindView,
          );
        }

        final message = messages[index];
        final keepAlive = index >= messages.length - _maxKeptAliveMessages;
        final isHidden = turnLayout.hiddenIndices.contains(index);
        final processSteps =
            turnLayout.processStepsByAnchor[index] ??
            const <AgentProcessStep>[];
        final isActiveTurn = hasActiveProcessTurn && index == lastVisibleIndex;
        final libraryEntries = widget.viewModel.library.entries;
        final mentionIndex = widget.viewModel.library.mentionIndex;
        final chat = widget.viewModel.chat;
        final branch = chat.messageBranchAt(index);

        if (isActiveTurn) {
          return AgentChatMessageItem(
            key: ValueKey(message.id),
            message: message,
            thinkingExpanded: thinkingExpanded,
            keepAlive: keepAlive,
            processSteps: processSteps,
            isMergedToolResult: isHidden,
            animateEntry: false,
            isActiveTool: true,
            streamingListenable: chat.streamingText,
            streamingSnapshotReader: () {
              final streaming = chat.streamingText;
              return (
                thoughts: streaming.strippedThoughts,
                content: streaming.strippedContent,
                notice: streaming.notice,
              );
            },
            isExtentFrozen: () => _extentFrozen,
            onSkipRetryDelay: chat.skipRetryDelay,
            libraryEntries: libraryEntries,
            mentionIndex: mentionIndex,
            onRewind: _handleRewindMessage,
            branch: branch,
            onSwitchBranch: (entryId) =>
                unawaited(chat.switchMessageBranch(index, entryId)),
            onFork: () => unawaited(chat.forkSessionFromMessage(message.id)),
          );
        }
        final cached = _messageWidgetCache[message.id];
        if (cached != null &&
            identical(cached.message, message) &&
            cached.keepAlive == keepAlive &&
            cached.thinkingExpanded == thinkingExpanded &&
            cached.isMergedToolResult == isHidden &&
            cached.isActiveTool == isActiveTurn &&
            cached.branch == branch &&
            (message.role != AgentRole.user ||
                !message.content.contains('@[') ||
                (identical(cached.libraryEntries, libraryEntries) &&
                    identical(cached.mentionIndex, mentionIndex))) &&
            _sameProcessSteps(cached.processSteps, processSteps)) {
          return cached;
        }

        final built = AgentChatMessageItem(
          key: ValueKey(message.id),
          message: message,
          thinkingExpanded: thinkingExpanded,
          keepAlive: keepAlive,
          processSteps: processSteps,
          isMergedToolResult: isHidden,
          animateEntry: newMessageIds.contains(message.id),
          isActiveTool: isActiveTurn,
          libraryEntries: libraryEntries,
          mentionIndex: mentionIndex,
          onRewind: _handleRewindMessage,
          branch: branch,
          onSwitchBranch: (entryId) =>
              unawaited(chat.switchMessageBranch(index, entryId)),
          onFork: () => unawaited(chat.forkSessionFromMessage(message.id)),
        );
        if (_messageWidgetCache.length >= _maxCachedMessages &&
            !_messageWidgetCache.containsKey(message.id)) {
          _messageWidgetCache.remove(_messageWidgetCache.keys.first);
        }
        _messageWidgetCache[message.id] = built;
        return built;
      },
    );
    final theme = ScrollbarTheme.of(context);
    return StableScrollbar(
      controller: _scrollController,
      thumbColor: theme.thumbColor?.resolve({}),
      thickness: theme.thickness?.resolve({}),
      radius: theme.radius,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        // 缩放安全的选区容器：替代原生 _ScrollableSelectionHandler，修复 UI 缩放 (zoom != 1.0)
        // 下列表滚动后拖动多选向下漂移与误触发边缘自动滚动的 Flutter 引擎缺陷。
        child: ZoomSafeScrollableSelection(
          controller: _scrollController,
          onSelectionChanged: widget.onSelectionActiveChanged == null
              ? null
              : (content) {
                  final hasSelection =
                      content != null && content.plainText.isNotEmpty;
                  widget.onSelectionActiveChanged!(hasSelection);
                },
          child: list,
        ),
      ),
    );
  }
}

/// 对话卡覆盖层转场容器：
/// - 底层对话舞台常驻挂载（保持滚轮位置与选区布局有效，杜绝退出瞬间露出外层深底或跳回顶部闪烁）；
/// - 覆盖视图按触发按钮方位方向进出场：
///   - 移动端会话管理按钮在左侧：从左侧滑入并退回左侧；
///   - 回溯历史及桌面端右侧触发按钮：从右侧滑入并退回右侧。
class _AgentCardOverlayStack extends StatefulWidget {
  final _AgentCardView? overlayView;
  final bool compact;
  final Widget baseChild;
  final Widget Function(_AgentCardView view) overlayBuilder;

  const _AgentCardOverlayStack({
    required this.overlayView,
    required this.compact,
    required this.baseChild,
    required this.overlayBuilder,
  });

  @override
  State<_AgentCardOverlayStack> createState() => _AgentCardOverlayStackState();
}

class _AgentCardOverlayStackState extends State<_AgentCardOverlayStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  _AgentCardView? _mountedOverlay;
  bool _overlayCompleted = false;

  @override
  void initState() {
    super.initState();
    _mountedOverlay = widget.overlayView;
    _overlayCompleted = widget.overlayView != null;
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      reverseDuration: AppMotionDurations.quick,
      value: widget.overlayView != null ? 1.0 : 0.0,
    )..addStatusListener(_onAnimationStatus);
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
      reverseCurve: AppMotionCurves.smoothOutReverse,
    );
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (!mounted) return;
    final isCompleted = status == AnimationStatus.completed;
    if (status == AnimationStatus.dismissed && widget.overlayView == null) {
      setState(() {
        _mountedOverlay = null;
        _overlayCompleted = false;
      });
    } else if (_overlayCompleted != isCompleted) {
      setState(() => _overlayCompleted = isCompleted);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) {
      if (widget.overlayView != null) {
        _controller.value = 1.0;
        _overlayCompleted = true;
      } else {
        _controller.value = 0.0;
        _mountedOverlay = null;
        _overlayCompleted = false;
      }
    }
  }

  @override
  void didUpdateWidget(_AgentCardOverlayStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.overlayView;
    final prev = oldWidget.overlayView;
    if (next == prev) return;

    final skipAnimation =
        AppMotion.shouldReduceMotion(context) ||
        !TickerMode.valuesOf(context).enabled;
    if (next != null) {
      _mountedOverlay = next;
      if (skipAnimation) {
        _controller.value = 1.0;
        _overlayCompleted = true;
      } else {
        _controller.forward(from: prev == null ? 0.0 : _controller.value);
        _overlayCompleted = _controller.isCompleted;
      }
    } else {
      if (skipAnimation) {
        _controller.value = 0.0;
        _mountedOverlay = null;
        _overlayCompleted = false;
      } else {
        _overlayCompleted = false;
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onAnimationStatus);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeOverlay = widget.overlayView;
    final hasActiveOverlay = activeOverlay != null;
    final mountedView = activeOverlay ?? _mountedOverlay;

    // 底层对话舞台始终保持在 Stack 槽位 1，入场淡入期间保持可见（避免首帧露底闪烁），
    // 同时立即拦截焦点与指针事件；待覆盖层完全不透明后再 Offstage 隐藏。
    final baseLayer = Offstage(
      offstage: hasActiveOverlay && _controller.isCompleted,
      child: ExcludeFocus(
        excluding: hasActiveOverlay,
        child: IgnorePointer(
          ignoring: hasActiveOverlay,
          child: widget.baseChild,
        ),
      ),
    );

    Widget? overlayLayer;
    if (mountedView != null) {
      final overlayChild = KeyedSubtree(
        key: ValueKey('agent_overlay_${mountedView.name}'),
        child: widget.overlayBuilder(mountedView),
      );
      final isExiting = !hasActiveOverlay;
      // 桌面与移动端会话管理入口均在左上角，统一从左滑入/退回左侧；回溯入口在右上角，从右滑入/退回右侧
      final enterFromLeft = mountedView == _AgentCardView.sessions;
      final sign = enterFromLeft ? -1.0 : 1.0;
      final travel = widget.compact ? 42.0 : 20.0;

      // 保持 FadeTransition + Transform 稳定拓扑，避免动画完成瞬间拆包导致子树重挂载闪烁
      overlayLayer = Positioned.fill(
        child: ExcludeFocus(
          excluding: isExiting,
          child: ExcludeSemantics(
            excluding: isExiting,
            child: IgnorePointer(
              ignoring: isExiting,
              child: ClipRect(
                child: FadeTransition(
                  opacity: _curved,
                  child: AnimatedBuilder(
                    animation: _curved,
                    child: overlayChild,
                    builder: (context, child) {
                      final t = _curved.value.clamp(0.0, 1.0);
                      return Transform.translate(
                        offset: Offset(sign * travel * (1.0 - t), 0),
                        child: child,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (widget.compact) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: context.colors.cardBackground),
          baseLayer,
          ?overlayLayer,
        ],
      );
    }

    return StudioWorkspacePanel(
      color: context.colors.cardBackground,
      child: Stack(fit: StackFit.expand, children: [baseLayer, ?overlayLayer]),
    );
  }
}

class _MobileModelTriggerButton extends StatefulWidget {
  final StudioViewModel viewModel;
  final String presetName;
  final String modelName;
  final String effortLabel;

  const _MobileModelTriggerButton({
    required this.viewModel,
    required this.presetName,
    required this.modelName,
    required this.effortLabel,
  });

  @override
  State<_MobileModelTriggerButton> createState() =>
      _MobileModelTriggerButtonState();
}

class _MobileModelTriggerButtonState extends State<_MobileModelTriggerButton> {
  bool _pickerOpen = false;

  Future<void> _openPicker(BuildContext triggerContext) async {
    if (!mounted) return;
    setState(() => _pickerOpen = true);
    try {
      await showChatModelThinkingPicker(
        triggerContext,
        widget.viewModel,
        preferAbove: false,
        showPresets: true,
      );
    } finally {
      if (mounted) {
        setState(() => _pickerOpen = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Builder(
      builder: (triggerContext) => AppTactileSurface(
        key: const ValueKey('chat_model_selector'),
        tier: AppTactileTier.button,
        onTap: () => unawaited(_openPicker(triggerContext)),
        borderRadius: BorderRadius.circular(AppRadius.md),
        hoverColor: colors.mutedBackground.withValues(
          alpha: AppOpacity.mutedHover,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        semanticLabel: '${widget.presetName} ${widget.modelName}',
        semanticButton: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AppTextSwap(
                    text: widget.presetName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    enableBlur: false,
                    duration: AppMotionDurations.quick,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AnimatedRotation(
                  turns: _pickerOpen ? 0.5 : 0.0,
                  duration: AppMotion.resolveDuration(
                    context,
                    AppMotionDurations.dropdownOpen,
                  ),
                  curve: AppMotionCurves.segmentSnap,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: _pickerOpen ? colors.primary : colors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: AppTextSwap(
                    text: widget.modelName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    enableBlur: false,
                    duration: AppMotionDurations.quick,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                if (widget.effortLabel.isNotEmpty) ...[
                  Text(
                    ' · ',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.2,
                      color: colors.textMuted,
                    ),
                  ),
                  Text(
                    widget.effortLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: colors.primary,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
