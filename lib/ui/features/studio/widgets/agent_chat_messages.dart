import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderProxyBox, Selectable, SelectionRegistrar;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
// markdown 只作为 flutter_markdown_plus 的传递依赖出现，这里只用它的元素类型。
// ignore: depend_on_referenced_packages
import 'package:markdown/markdown.dart' as md;
import '../../../../core/harness/reply_marker.dart';
import '../../../../core/harness/types.dart';
import '../../../../data/models/prompt_library_models.dart';
import '../../../../data/services/prompt_library_mention.dart';
import '../../../core/context_l10n.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_icon_label.dart';
import '../../../core/widgets/app_transitions.dart';
import '../../../core/widgets/stable_edge_selection.dart';
import 'agent_chat_blocks.dart';
import 'chat_image_attachment.dart';
import 'chat_mention_text_controller.dart';
import 'image_lightbox.dart';

part 'chat/agent_chat_message_rows.dart';
part 'chat/agent_chat_streaming_markdown.dart';

/// 单条对话消息的现代 AI Chat 渲染入口
/// (system 隐藏 / user 右侧气泡 / assistant 左侧消息+合并工具步骤卡 / 未配对 tool 结果兜底)
class AgentChatMessageItem extends StatefulWidget {
  final AgentMessage message;

  /// 思考块全局展开开关 (Ctrl+O)，透传给助手消息的思考块
  final bool thinkingExpanded;

  /// 只保活近期消息，避免长会话无限持有 Markdown 和图片子树。
  final bool keepAlive;

  /// 与 [message.toolCalls] 按下标配对的工具执行结果列表
  final List<AgentMessage?> pairedToolResults;

  /// 当前消息是否作为已合并到前一条助手卡片中的工具结果 (若是则隐藏重复行)
  final bool isMergedToolResult;

  /// 回溯/编辑该消息的回调
  final ValueChanged<String>? onRewind;

  /// 是否播放新消息入场动效 (仅实时新入列消息开启，历史与滚动复用保持静止)
  final bool animateEntry;

  /// 当前消息中的未配对工具调用是否处于实时执行中
  final bool isActiveTool;

  /// 本地词库条目快照（用于用户消息气泡渲染 `@[标题]` / `@[系列:名称]` 的缩略图、分类与悬停摘要）
  final List<PromptComboEntry> libraryEntries;

  const AgentChatMessageItem({
    super.key,
    required this.message,
    this.thinkingExpanded = false,
    this.keepAlive = false,
    this.pairedToolResults = const [],
    this.isMergedToolResult = false,
    this.onRewind,
    this.animateEntry = false,
    this.isActiveTool = false,
    this.libraryEntries = const [],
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
    if (AppMotion.shouldReduceMotion(context)) {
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
        content = _SystemInstructionRow(
          message: message,
          onRewind: widget.onRewind,
        );
      case AgentRole.user:
        content = UserMessageRow(
          message: message,
          onRewind: widget.onRewind,
          libraryEntries: widget.libraryEntries,
        );
      case AgentRole.tool:
        if (widget.isMergedToolResult) return const SizedBox.shrink();
        content = ToolResultBlock(message: message);
      case AgentRole.assistant:
        content = AssistantMessageItem(
          message: message,
          thinkingExpanded: widget.thinkingExpanded,
          pairedToolResults: widget.pairedToolResults,
          onRewind: widget.onRewind,
          isActiveTool: widget.isActiveTool,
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
  final _DeferredSelectionRegistrar _proxyRegistrar =
      _DeferredSelectionRegistrar();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _proxyRegistrar.updateParent(SelectionContainer.maybeOf(context));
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

/// 悬停高亮消息外框 + 固定高度快捷操作栏共享容器：
/// 鼠标悬停仅更新局部 [ValueNotifier]，不重建正文 Markdown / 工具块 / 气泡内容。
class _HoverableMessageActionScope extends StatefulWidget {
  final Widget Function(
    BuildContext context,
    ValueListenable<bool> hoveredListenable,
  )
  builder;

  const _HoverableMessageActionScope({required this.builder});

  @override
  State<_HoverableMessageActionScope> createState() =>
      _HoverableMessageActionScopeState();
}

class _HoverableMessageActionScopeState
    extends State<_HoverableMessageActionScope> {
  final ValueNotifier<bool> _hovered = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        if (!_hovered.value) _hovered.value = true;
      },
      onExit: (_) {
        if (_hovered.value) _hovered.value = false;
      },
      child: widget.builder(context, _hovered),
    );
  }
}

/// 消息底部紧凑操作栏（复制 + 回退）：
/// 通过图标颜色透明通道渐变替代整栏 [AnimatedOpacity]，避免每条消息产生离屏 `saveLayer`。
class _MessageActionBar extends StatelessWidget {
  final ValueListenable<bool> hoveredListenable;
  final String? copyText;
  final Key? copyKey;
  final String copyTooltip;
  final String copiedTooltip;
  final Key? rewindKey;
  final IconData rewindIcon;
  final double rewindIconSize;
  final String? rewindTooltip;
  final VoidCallback? onRewind;

  const _MessageActionBar({
    required this.hoveredListenable,
    required this.copyTooltip,
    required this.copiedTooltip,
    required this.rewindIcon,
    required this.rewindIconSize,
    this.copyText,
    this.copyKey,
    this.rewindKey,
    this.rewindTooltip,
    this.onRewind,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: hoveredListenable,
      builder: (context, hovered, _) {
        final colors = context.colors;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: hovered ? 0.9 : 0.35),
          duration: AppMotion.resolveDuration(context, AppMotionDurations.micro),
          curve: AppMotionCurves.smoothOut,
          builder: (context, alpha, _) {
            final mutedColor = colors.textMuted.withValues(alpha: alpha);
            return SizedBox(
              height: 18,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (copyText != null)
                    _MessageCopyButton(
                      key: copyKey,
                      text: copyText!,
                      iconColor: mutedColor,
                      copyTooltip: copyTooltip,
                      copiedTooltip: copiedTooltip,
                    ),
                  if (onRewind != null)
                    AppIconButton(
                      key: rewindKey,
                      icon: rewindIcon,
                      size: 20,
                      iconSize: rewindIconSize,
                      iconColor: mutedColor,
                      tooltip: rewindTooltip,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onRewind,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// 带即时复制成功反馈的紧凑图标按钮
class _MessageCopyButton extends StatefulWidget {
  final String text;
  final Color iconColor;
  final String copyTooltip;
  final String copiedTooltip;

  const _MessageCopyButton({
    super.key,
    required this.text,
    required this.iconColor,
    required this.copyTooltip,
    required this.copiedTooltip,
  });

  @override
  State<_MessageCopyButton> createState() => _MessageCopyButtonState();
}

class _MessageCopyButtonState extends State<_MessageCopyButton> {
  bool _copied = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tooltip = _copied ? widget.copiedTooltip : widget.copyTooltip;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: _copy,
            child: SizedBox(
              width: 20,
              height: 20,
              child: Center(
                child: AppIconSwap(
                  swapKey: _copied,
                  enableBlur: false,
                  duration: AppMotionDurations.quick,
                  child: _copied
                      ? AppSuccessCheck(
                          key: const ValueKey(true),
                          visible: true,
                          size: 13,
                          strokeWidth: 1.8,
                          color: colors.success,
                          bobDistance: 3.0,
                        )
                      : Icon(
                          Icons.content_copy_rounded,
                          key: const ValueKey(false),
                          size: 12,
                          color: widget.iconColor,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
