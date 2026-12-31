import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderProxyBox, Selectable, SelectionRegistrar;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/stable_edge_selection.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_chat_message_rows.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_markdown_body.dart';

export 'package:novelai_harness/ui/features/studio/widgets/chat/agent_chat_message_rows.dart';
export 'package:novelai_harness/ui/features/studio/widgets/chat/agent_markdown_body.dart';
export 'package:novelai_harness/ui/features/studio/widgets/chat/tool_argument_summary.dart';

part 'chat/agent_chat_streaming_markdown.dart';

/// 单条对话消息的现代 AI Chat 渲染入口
/// (system 隐藏 / user 右侧气泡 / assistant 左侧消息+合并工具步骤卡 / 未配对 tool 结果兜底)
class AgentChatMessageItem extends StatefulWidget {
  final AgentMessage message;

  /// 思考块全局展开开关 (Ctrl+O)，透传给助手消息的思考块
  final bool thinkingExpanded;

  /// 只保活近期消息，避免长会话无限持有 Markdown 和图片子树。
  final bool keepAlive;

  /// 与 [message.toolCalls] 按下标配对的工具执行结果列表 (兼容直接构造单条消息的场景)
  final List<AgentMessage?> pairedToolResults;

  /// 整轮聚合后的统一过程步骤序列（跨多条中间思考/工具消息合并传入；为空时自动回退至当前消息自身步骤）
  final List<AgentProcessStep> processSteps;

  /// 当前消息是否作为已合并进本轮锚点的中间过程或工具结果 (若是则隐藏重复行)
  final bool isMergedToolResult;

  /// 回溯/编辑该消息的回调
  final ValueChanged<String>? onRewind;

  /// 同一位置的其他版本；为 null 时该消息只有一个版本，不渲染版本切换器
  final SessionBranchInfo? branch;

  /// 切换到指定兄弟版本（条目 ID）
  final ValueChanged<String>? onSwitchBranch;

  /// 从此条消息分叉出独立会话
  final VoidCallback? onFork;

  /// 是否播放新消息入场动效 (仅实时新入列消息开启，历史与滚动复用保持静止)
  final bool animateEntry;

  /// 当前轮次中的未配对工具调用或过程锚点是否处于实时执行/流式处理中
  final bool isActiveTool;

  /// 当前活跃过程锚点尚未落盘的实时流式思考文本（已剥离回复标记）
  final String liveThoughts;

  /// 当前活跃过程锚点尚未落盘的实时流式正文文本（已剥离回复标记）
  final String liveContent;

  /// 当前活跃过程锚点的瞬态重试提示
  final String? liveNotice;

  /// 跳过退避等待并立即重试的回调
  final VoidCallback? onSkipRetryDelay;

  /// 可选实时流式监听源（传入时由助手气泡叶子节点局部刷新）
  final Listenable? streamingListenable;
  final ({String thoughts, String content, String? notice}) Function()?
  streamingSnapshotReader;
  final bool Function()? isExtentFrozen;

  /// 本地词库条目快照（用于用户消息气泡渲染 `@[标题]` / `@[系列:名称]` 的缩略图、分类与悬停摘要）
  final List<PromptComboEntry> libraryEntries;

  /// 预构建词库提及只读索引快照（透传给用户消息气泡做 O(1) 查找）
  final PromptLibraryMentionIndex? mentionIndex;

  const AgentChatMessageItem({
    super.key,
    required this.message,
    this.thinkingExpanded = false,
    this.keepAlive = false,
    this.pairedToolResults = const [],
    this.processSteps = const [],
    this.isMergedToolResult = false,
    this.onRewind,
    this.branch,
    this.onSwitchBranch,
    this.onFork,
    this.animateEntry = false,
    this.isActiveTool = false,
    this.liveThoughts = '',
    this.liveContent = '',
    this.liveNotice,
    this.onSkipRetryDelay,
    this.streamingListenable,
    this.streamingSnapshotReader,
    this.isExtentFrozen,
    this.libraryEntries = const [],
    this.mentionIndex,
  });

  @override
  State<AgentChatMessageItem> createState() => _AgentChatMessageItemState();
}

class _AgentChatMessageItemState extends State<AgentChatMessageItem>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  AnimationController? _entryController;
  CurvedAnimation? _entryCurve;
  Animation<double>? _entryOpacity;
  Animation<Offset>? _entryOffset;

  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  void initState() {
    super.initState();
    if (widget.animateEntry) {
      final controller = AnimationController(
        vsync: this,
        duration: AppMotionDurations.fast,
      );
      final curved = CurvedAnimation(
        parent: controller,
        curve: AppMotionCurves.smoothOut,
      );
      _entryController = controller;
      _entryCurve = curved;
      _entryOpacity = Tween<double>(begin: 0.25, end: 1.0).animate(curved);
      _entryOffset = Tween<Offset>(
        begin: const Offset(0, 0.08),
        end: Offset.zero,
      ).animate(curved);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = _entryController;
    if (controller == null || controller.isCompleted) return;
    // 减弱动态或当前页处于离屏静默态 (TickerMode=false) 时立即落位满不透明，
    // 防止切回助手页时新消息被冻结在 0.25 透明度的半透明白雾态。
    if (AppMotion.shouldReduceMotion(context) ||
        !TickerMode.valuesOf(context).enabled) {
      controller.value = 1.0;
    } else if (!controller.isAnimating && controller.value == 0.0) {
      controller.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(AgentChatMessageItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keepAlive != widget.keepAlive) updateKeepAlive();
  }

  @override
  void dispose() {
    _entryCurve?.dispose();
    _entryController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final message = widget.message;
    final Widget content;
    switch (message.role) {
      case AgentRole.system:
        if (!message.isUserSystemInstruction ||
            message.content.trim().isEmpty) {
          return const SizedBox.shrink();
        }
        content = SystemInstructionRow(
          message: message,
          onRewind: widget.onRewind,
          branch: widget.branch,
          onSwitchBranch: widget.onSwitchBranch,
          onFork: widget.onFork,
        );
      case AgentRole.user:
        content = UserMessageRow(
          message: message,
          onRewind: widget.onRewind,
          libraryEntries: widget.libraryEntries,
          mentionIndex: widget.mentionIndex,
          branch: widget.branch,
          onSwitchBranch: widget.onSwitchBranch,
          onFork: widget.onFork,
        );
      case AgentRole.tool:
        if (widget.isMergedToolResult) return const SizedBox.shrink();
        content = ToolResultBlock(message: message);
      case AgentRole.assistant:
        if (widget.isMergedToolResult) return const SizedBox.shrink();
        content = AssistantMessageItem(
          message: message,
          thinkingExpanded: widget.thinkingExpanded,
          pairedToolResults: widget.pairedToolResults,
          processSteps: widget.processSteps,
          onRewind: widget.onRewind,
          isActiveTool: widget.isActiveTool,
          liveThoughts: widget.liveThoughts,
          liveContent: widget.liveContent,
          liveNotice: widget.liveNotice,
          onSkipRetryDelay: widget.onSkipRetryDelay,
          streamingListenable: widget.streamingListenable,
          streamingSnapshotReader: widget.streamingSnapshotReader,
          isExtentFrozen: widget.isExtentFrozen,
          branch: widget.branch,
          onSwitchBranch: widget.onSwitchBranch,
          onFork: widget.onFork,
        );
    }
    if (_entryController == null) {
      return _KeepAliveSafeSelectionScope(child: content);
    }
    // FadeTransition 在 opacity == 1.0 时底层跳过 OpacityLayer，无需拆树即可实现零常驻 saveLayer。
    return _KeepAliveSafeSelectionScope(
      child: FadeTransition(
        opacity: _entryOpacity!,
        child: SlideTransition(position: _entryOffset!, child: content),
      ),
    );
  }
}

/// 隔离 SliverList 离屏保活节点与外层 SelectionArea 的注册时序：
/// 离屏 _keepAliveBucket 中的消息在依赖刷新时可能重建新 Text，但 SliverList 不会
/// 对其执行 layout。本代理仅在子级实际完成 performLayout 且对应 RenderBox 具备
/// hasSize 后，才将 Selectable 转发给上级 SelectionRegistrar，防止 SelectionArea
/// 在帧末排序时读取未布局 RenderParagraph.size 触发断言。
class _KeepAliveSafeSelectionScope extends StatefulWidget {
  final Widget child;

  const _KeepAliveSafeSelectionScope({required this.child});

  @override
  State<_KeepAliveSafeSelectionScope> createState() =>
      _KeepAliveSafeSelectionScopeState();
}

class _KeepAliveSafeSelectionScopeState
    extends State<_KeepAliveSafeSelectionScope> {
  late final _DeferredSelectionRegistrar _proxyRegistrar =
      _DeferredSelectionRegistrar(onPendingAdded: _scheduleFlushAfterLayout);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _proxyRegistrar.updateParent(
      ZoomSafeScrollableSelection.maybeRegistrarOf(context) ??
          SelectionContainer.maybeOf(context),
    );
    _scheduleFlushAfterLayout();
  }

  @override
  void didUpdateWidget(covariant _KeepAliveSafeSelectionScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleFlushAfterLayout();
  }

  @override
  void activate() {
    super.activate();
    _scheduleFlushAfterLayout();
  }

  @override
  void reassemble() {
    super.reassemble();
    _scheduleFlushAfterLayout();
  }

  @override
  void deactivate() {
    _proxyRegistrar.detachAllForwarded();
    super.deactivate();
  }

  @override
  void dispose() {
    _proxyRegistrar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SelectionRegistrarScope(
      registrar: _proxyRegistrar,
      child: _LayoutFlushProxy(
        onLayout: _scheduleFlushAfterLayout,
        child: widget.child,
      ),
    );
  }

  void _scheduleFlushAfterLayout() {
    if (!mounted || !_proxyRegistrar.hasPending) return;
    _proxyRegistrar.scheduleFlush(() => mounted);
  }
}

class _DeferredSelectionRegistrar implements SelectionRegistrar {
  final VoidCallback onPendingAdded;

  _DeferredSelectionRegistrar({required this.onPendingAdded});

  SelectionRegistrar? _parent;
  final Set<Selectable> _pending = <Selectable>{};
  final Set<Selectable> _forwarded = <Selectable>{};
  bool _flushScheduled = false;

  bool get hasPending => _pending.isNotEmpty;

  void updateParent(SelectionRegistrar? nextParent) {
    if (identical(_parent, nextParent)) return;
    detachAllForwarded();
    _parent = nextParent;
  }

  void detachAllForwarded() {
    final parent = _parent;
    if (parent != null && _forwarded.isNotEmpty) {
      for (final s in _forwarded) {
        parent.remove(s);
      }
      _pending.addAll(_forwarded);
      _forwarded.clear();
    }
  }

  @override
  void add(Selectable selectable) {
    if (_forwarded.contains(selectable)) return;
    _pending.add(selectable);
    onPendingAdded();
  }

  @override
  void remove(Selectable selectable) {
    _pending.remove(selectable);
    if (_forwarded.remove(selectable)) {
      _parent?.remove(selectable);
    }
  }

  void scheduleFlush(bool Function() isScopeMounted) {
    if (_flushScheduled || _pending.isEmpty || _parent == null) return;
    _flushScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _flushScheduled = false;
      if (!isScopeMounted()) return;
      flushLaidOut();
    });
  }

  void flushLaidOut() {
    final parent = _parent;
    if (parent == null || _pending.isEmpty) return;
    final ready = <Selectable>[];
    for (final s in _pending) {
      if (_isSelectableLaidOut(s)) {
        ready.add(s);
      }
    }
    for (final s in ready) {
      _pending.remove(s);
      if (_forwarded.add(s)) {
        parent.add(s);
      }
    }
  }

  bool _isSelectableLaidOut(Selectable s) {
    if (s is RenderBox) {
      final box = s as RenderBox;
      return box.attached && box.hasSize;
    }
    if (s is State) {
      final state = s as State;
      if (!state.mounted) return false;
      final ctx = state.context;
      if (ctx is Element && !ctx.mounted) return false;
      final ro = ctx.findRenderObject();
      return ro is RenderBox && ro.attached && ro.hasSize;
    }
    return true;
  }

  void dispose() {
    detachAllForwarded();
    _forwarded.clear();
    _pending.clear();
    _parent = null;
  }
}

class _LayoutFlushProxy extends SingleChildRenderObjectWidget {
  final VoidCallback onLayout;

  const _LayoutFlushProxy({required this.onLayout, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLayoutFlushProxy(onLayout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLayoutFlushProxy renderObject,
  ) {
    renderObject.onLayout = onLayout;
  }
}

class _RenderLayoutFlushProxy extends RenderProxyBox {
  VoidCallback onLayout;

  _RenderLayoutFlushProxy(this.onLayout);

  @override
  void performLayout() {
    super.performLayout();
    onLayout();
  }
}
