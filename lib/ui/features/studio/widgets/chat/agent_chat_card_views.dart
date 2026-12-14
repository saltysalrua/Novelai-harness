part of '../agent_chat_card.dart';

extension _AgentChatCardViews on AgentChatCardState {
  /// 移动端 Stage B 全出血对话舞台：全出血消息流 + 顶部透明渐变悬浮控制 + 底部悬浮毛玻璃输入胶囊
  Widget _buildCompactChatStage() {
    final colors = context.colors;
    final mediaPadding = MediaQuery.paddingOf(context);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final topReserve = mediaPadding.top + 62.0;
    final bottomReserve = mediaPadding.bottom + (keyboardVisible ? 84.0 : 104.0);

    return ColoredBox(
      color: colors.cardBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _buildChatMessageStage(
              floatingChrome: true,
              listPadding: EdgeInsets.fromLTRB(12, topReserve, 12, bottomReserve),
              scrollButtonBottom:
                  mediaPadding.bottom + (keyboardVisible ? 78.0 : 98.0),
            ),
          ),

          // 顶部柔和渐隐遮罩：让无底色预设/模型标题在消息滚过下方时依然清晰可读，零硬边界
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topReserve + 8,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.72, 1.0],
                    colors: [
                      colors.cardBackground,
                      colors.cardBackground.withValues(alpha: 0.90),
                      colors.cardBackground.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 顶部无背景悬浮控制栏 (会话菜单圆钮 + 无底色预设/模型/上下文 + 回溯/新建胶囊)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: _buildCompactFloatingHeaderBar(),
            ),
          ),

          // 底部毛玻璃悬浮胶囊输入栏 (键盘隐藏时避让底部双圆点指示器)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: keyboardVisible ? 0 : 20),
                child: AgentChatInputBar(
                  viewModel: widget.viewModel,
                  compact: true,
                  onSent: _scrollToBottom,
                ),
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
    final colors = context.colors;
    final l10n = context.l10n;
    final currentPreset = widget.viewModel.chat.currentPreset;
    final activeProvider = widget.viewModel.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    final currentEffort = widget.viewModel.currentThinkingEffort;
    final showThinking =
        activeModel.supportsThinking && currentEffort != ThinkingEffort.none;

    return Padding(
      key: const ValueKey('mobile_chat_floating_header'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 正圆形会话抽屉按钮 (L2 Circle, 36px)
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: EdgeInsets.zero,
            child: AppIconButton(
              key: const ValueKey('chat_sessions_button'),
              icon: Icons.menu_rounded,
              size: 36,
              iconSize: 18,
              radius: AppRadius.pill,
              tooltip: l10n.chatSessionManagementTooltip,
              variant: AppIconButtonVariant.ghost,
              onPressed: () => _switchView(_AgentCardView.sessions),
            ),
          ),
          const SizedBox(width: 8),

          // 中间一体化无底色大按钮：双行清晰展示预设 + 模型/思考，整块点击一站式切换
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Builder(
                builder: (triggerContext) => InkWell(
                  key: const ValueKey('chat_model_selector'),
                  onTap: () => showChatModelThinkingPicker(
                    triggerContext,
                    widget.viewModel,
                    preferAbove: false,
                    showPresets: true,
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                currentPreset.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: colors.textMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 1.5),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                activeModel.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            if (showThinking) ...[
                              Text(
                                ' · ',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.2,
                                  color: colors.textMuted,
                                ),
                              ),
                              Text(
                                localizedThinkingEffortLabel(
                                  l10n,
                                  currentEffort,
                                ),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11.5,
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
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // 右侧：回溯 + 新建会话毛玻璃胶囊 (L1 Pill, 36px)
          AppFloatingDock(
            surface: AppFloatingDockSurface.glassPill,
            radius: AppRadius.pill,
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  key: const ValueKey('chat_rewind_button'),
                  icon: Icons.history_rounded,
                  size: 32,
                  iconSize: 17,
                  radius: AppRadius.pill,
                  tooltip: l10n.rewindTitle,
                  variant: AppIconButtonVariant.ghost,
                  onPressed: openRewindView,
                ),
                AppIconButton(
                  key: const ValueKey('chat_new_session_button'),
                  icon: Icons.add_comment_outlined,
                  size: 32,
                  iconSize: 16.5,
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
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 对话消息流舞台 (消息列表 + 拖拽冻结监听 + 悬浮回到底部按钮)
  Widget _buildChatMessageStage({
    required bool floatingChrome,
    EdgeInsetsGeometry? listPadding,
    double scrollButtonBottom = 12,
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
              _pressedPointers = _pressedPointers > 0 ? _pressedPointers - 1 : 0;
              _thumbHeld = false;
              _maybeUnfreezeExtent();
              _resumeFollowingAtBottom();
            },
            onPointerCancel: (_) {
              _pressedPointers = _pressedPointers > 0 ? _pressedPointers - 1 : 0;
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
          bottom: scrollButtonBottom,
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
                    variant: AppIconButtonVariant.elevated,
                    tooltip:
                        context.maybeL10n?.chatScrollToBottomTooltip ?? '回到底部',
                    onPressed: () => _scrollToBottom(animate: true),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// 顶部预设切换栏 + 显式回溯 + 会话管理入口 (桌面端保持原布局)
  Widget _buildPresetHeaderBar() {
    final colors = context.colors;
    final currentPreset = widget.viewModel.chat.currentPreset;
    final presets = widget.viewModel.presets;

    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.borderSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: AppDropdown<String>(
              value: currentPreset.id,
              danglingLabel: currentPreset.name,
              variant: AppDropdownVariant.inline,
              minHeight: 30,
              menuWidth: 240,
              items: presets
                  .map(
                    (preset) => AppDropdownItem<String>(
                      value: preset.id,
                      label: preset.name,
                      icon: Icons.tune_rounded,
                      tooltip: preset.description,
                    ),
                  )
                  .toList(),
              onChanged: (presetId) {
                final p = presets.firstWhere((e) => e.id == presetId);
                widget.viewModel.selectPreset(p);
              },
            ),
          ),
          const SizedBox(width: 6),
          AppIconButton(
            icon: Icons.add_comment_outlined,
            size: 28,
            iconSize: 16,
            tooltip: context.l10n.sessionNew,
            variant: AppIconButtonVariant.ghost,
            onPressed: widget.viewModel.chat.isChatStreaming
                ? null
                : () async {
                    await widget.viewModel.chat.createNewSession();
                    if (mounted) _scrollToBottom(animate: false);
                  },
          ),
          const SizedBox(width: 4),
          AppIconButton(
            key: const ValueKey('chat_rewind_button'),
            icon: Icons.history_rounded,
            size: 28,
            iconSize: 16,
            tooltip: context.l10n.rewindTitle,
            variant: AppIconButtonVariant.ghost,
            onPressed: openRewindView,
          ),
          const SizedBox(width: 4),
          AppIconButton(
            icon: Icons.forum_outlined,
            size: 28,
            iconSize: 16,
            tooltip: context.l10n.chatSessionManagementTooltip,
            variant: AppIconButtonVariant.ghost,
            onPressed: () => _switchView(_AgentCardView.sessions),
          ),
        ],
      ),
    );
  }

  /// 将相邻的工具调用与结果消息配对，便于合并渲染为单张紧凑步骤卡
  ({
    Map<int, List<AgentMessage?>> pairedByAssistant,
    Set<int> mergedToolIndices,
  })
  _computeToolPairing(List<AgentMessage> messages) {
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

    return (
      pairedByAssistant: pairedByAssistant,
      mergedToolIndices: mergedToolIndices,
    );
  }

  bool _sameToolResults(List<AgentMessage?> a, List<AgentMessage?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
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
        : widget.viewModel.chat.activeQuestionPrompt;
    final thinkingExpanded = frozen
        ? _frozenThinkingExpanded
        : widget.viewModel.chat.isThinkingExpanded;

    final ({
      Map<int, List<AgentMessage?>> pairedByAssistant,
      Set<int> mergedToolIndices,
    }) pairing;
    final Set<String> newMessageIds;
    final lastPaired = _lastPairedMessages;
    final cachedPairing = _cachedPairing;
    if (lastPaired != null &&
        cachedPairing != null &&
        _sameMessageSnapshot(lastPaired, messages)) {
      newMessageIds = const <String>{};
      pairing = cachedPairing;
    } else {
      final liveIds = messages.map((message) => message.id).toSet();
      _messageWidgetCache.removeWhere((id, _) => !liveIds.contains(id));
      final diffIds = _initialMessagesCaptured
          ? liveIds.difference(_knownMessageIds)
          : const <String>{};
      // 批量加载历史消息（超过 3 条）不触发逐条入场动效，仅对运行期实时新入列消息执行轻量淡入
      newMessageIds = diffIds.length <= 3 ? diffIds : const <String>{};
      _knownMessageIds.addAll(liveIds);
      _initialMessagesCaptured = true;
      pairing = _computeToolPairing(messages);
      _lastPairedMessages = List<AgentMessage>.of(messages, growable: false);
      _cachedPairing = pairing;
    }

    final list = ListView.builder(
      key: ValueKey(widget.viewModel.chat.currentSessionId),
      controller: _scrollController,
      padding: padding ?? const EdgeInsets.all(12),
      // 提高预渲染视口，配合 Widget 缓存让快速滚动不逐帧解析 Markdown
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      addAutomaticKeepAlives: true,
      itemCount:
          messages.length +
          (isStreaming ? 1 : 0) +
          (activePrompt != null ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == messages.length && isStreaming) {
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
              _autoScrollOnStream();
              final bubble = StreamingMessageBubble(
                thoughts: widget.viewModel.chat.streamingText.thoughts,
                content: widget.viewModel.chat.streamingText.content,
                thinkingExpanded: thinkingExpanded,
                notice: widget.viewModel.chat.streamingText.notice,
              );
              _frozenStreamingBubble = bubble;
              return bubble;
            },
          );
        }
        if (activePrompt != null &&
            index == messages.length + (isStreaming ? 1 : 0)) {
          return InlineAgentQuestionCard(prompt: activePrompt);
        }

        final message = messages[index];
        final keepAlive = index >= messages.length - AgentChatCardState._maxKeptAliveMessages;
        final hasToolCalls =
            message.toolCalls != null && message.toolCalls!.isNotEmpty;
        final isActiveTool =
            isStreaming && hasToolCalls && index == messages.length - 1;
        final pairedResults =
            pairing.pairedByAssistant[index] ?? const <AgentMessage?>[];
        final isMerged = pairing.mergedToolIndices.contains(index);
        final libraryEntries = widget.viewModel.library.entries;
        final cached = _messageWidgetCache[message.id];
        if (cached != null &&
            identical(cached.message, message) &&
            cached.keepAlive == keepAlive &&
            cached.thinkingExpanded == thinkingExpanded &&
            cached.isMergedToolResult == isMerged &&
            cached.isActiveTool == isActiveTool &&
            (message.role != AgentRole.user ||
                !message.content.contains('@[') ||
                identical(cached.libraryEntries, libraryEntries)) &&
            _sameToolResults(cached.pairedToolResults, pairedResults)) {
          return cached;
        }

        final built = AgentChatMessageItem(
          key: ValueKey(message.id),
          message: message,
          thinkingExpanded: thinkingExpanded,
          keepAlive: keepAlive,
          pairedToolResults: pairedResults,
          isMergedToolResult: isMerged,
          animateEntry: newMessageIds.contains(message.id),
          isActiveTool: isActiveTool,
          libraryEntries: libraryEntries,
          onRewind: _handleRewindMessage,
        );
        if (_messageWidgetCache.length >= AgentChatCardState._maxCachedMessages &&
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
        // 包住列表后，拖出视口会由这个 Scrollable 匀速把选区续到屏外正文。
        // 思考块仍用 SelectableText，展开时不会把尚未布局的段落塞进这个选区容器。
        child: SelectionArea(child: list),
      ),
    );
  }
}

/// 单实例方向感知切页动效 (`08-page-side-by-side` 轻量单树版):
/// 每次仅保留当前激活视图，避免双树叠放导致 GlobalKey 冲突或控件重复；
/// 切入时按方向滑入 8px 并淡入，静止后自动卸载透明/变换包裹。
class _ViewSwitchEntrance extends StatefulWidget {
  final int viewIndex;
  final Widget child;

  const _ViewSwitchEntrance({
    required this.viewIndex,
    required this.child,
  });

  @override
  State<_ViewSwitchEntrance> createState() => _ViewSwitchEntranceState();
}

class _ViewSwitchEntranceState extends State<_ViewSwitchEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  late final Animation<double> _opacityAnim;
  double _direction = 1.0;
  GlobalKey _childKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.fast,
      value: 1.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {});
        }
      });
    _curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.smoothOut,
    );
    _opacityAnim = Tween<double>(begin: 0.4, end: 1.0).animate(_curved);
  }

  @override
  void didUpdateWidget(_ViewSwitchEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewIndex != widget.viewIndex) {
      _childKey = GlobalKey();
      _direction = widget.viewIndex > oldWidget.viewIndex ? 1.0 : -1.0;
      if (AppMotion.shouldReduceMotion(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyedChild = KeyedSubtree(key: _childKey, child: widget.child);
    if (_controller.isCompleted) return keyedChild;
    return ClipRect(
      child: FadeTransition(
        opacity: _opacityAnim,
        child: AnimatedBuilder(
          animation: _curved,
          child: keyedChild,
          builder: (context, child) {
            final t = _curved.value.clamp(0.0, 1.0);
            return Transform.translate(
              offset: Offset(_direction * AppMotionDistances.base * (1.0 - t), 0),
              child: child,
            );
          },
        ),
      ),
    );
  }
}
