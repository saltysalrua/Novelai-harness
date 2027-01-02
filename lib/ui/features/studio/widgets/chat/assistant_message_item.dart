import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/widgets/agent_chat_blocks.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_markdown_body.dart'
    show AgentMarkdownBody;
import 'package:novelai_harness/ui/features/studio/widgets/chat/agent_process_timeline.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/message_branch_switcher.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/tool_call_blocks.dart';

/// 助手回复单元 (Gemini 极简过程时间线 + 直出附图 + 舒展正文 + 底部操作栏)
class AssistantMessageItem extends StatelessWidget {
  final AgentMessage message;

  /// 思考/过程全局展开开关 (Ctrl+O)
  final bool thinkingExpanded;

  /// 按调用顺序配对的工具执行结果 (当 [processSteps] 未传入时作为单条消息兜底来源)
  final List<AgentMessage?> pairedToolResults;

  /// 整轮聚合后的统一过程步骤序列（跨多条中间思考与工具调用合并）
  final List<AgentProcessStep> processSteps;

  /// 回退到此回复的回调
  final ValueChanged<String>? onRewind;

  /// 同一位置的其他版本（编辑 / 重发产生）；为 null 时该消息只有一个版本
  final SessionBranchInfo? branch;

  /// 切换到指定兄弟版本（条目 ID）
  final ValueChanged<String>? onSwitchBranch;

  /// 从此条消息分叉出独立会话
  final VoidCallback? onFork;

  /// 本轮是否处于实时执行/流式处理中（包含工具运行及工具返回后的下一轮等待/思考）
  final bool isActiveTool;

  /// 本轮尚未落盘的实时流式思考内容（已剥离回复标记）
  final String liveThoughts;

  /// 本轮尚未落盘的实时流式正文内容（已剥离回复标记）
  final String liveContent;

  /// 本轮瞬态重试提示（退避等待期间展示）
  final String? liveNotice;

  /// 跳过退避等待并立即重试的回调
  final VoidCallback? onSkipRetryDelay;

  /// 可选实时流式监听源（传入时仅叶子流式节点随文本增量刷新，已完成工具卡与直出附图不重建）
  final Listenable? streamingListenable;
  final ({String thoughts, String content, String? notice}) Function()?
  streamingSnapshotReader;
  final bool Function()? isExtentFrozen;

  const AssistantMessageItem({
    super.key,
    required this.message,
    this.thinkingExpanded = false,
    this.pairedToolResults = const [],
    this.processSteps = const [],
    this.onRewind,
    this.isActiveTool = false,
    this.liveThoughts = '',
    this.liveContent = '',
    this.liveNotice,
    this.onSkipRetryDelay,
    this.streamingListenable,
    this.streamingSnapshotReader,
    this.isExtentFrozen,
    this.branch,
    this.onSwitchBranch,
    this.onFork,
  });

  List<AgentProcessStep> _resolveEffectiveSteps() {
    if (processSteps.isNotEmpty) return processSteps;
    final steps = <AgentProcessStep>[];
    if (ReplyMarker.strip(message.thoughts).trim().isNotEmpty) {
      steps.add(
        AgentThoughtStep(sourceMessageId: message.id, text: message.thoughts),
      );
    }
    final calls = message.toolCalls;
    if (calls != null && calls.isNotEmpty) {
      for (var i = 0; i < calls.length; i++) {
        steps.add(
          AgentToolStep(
            sourceMessageId: message.id,
            callIndex: i,
            call: calls[i],
            result: i < pairedToolResults.length ? pairedToolResults[i] : null,
          ),
        );
      }
    }
    return steps;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    // 展示层兜底：正文里的 [回复 #N] 标记与残渣一律不上 UI
    final persistedContent = ReplyMarker.strip(message.content).trim();
    final steps = _resolveEffectiveSteps();

    // 仅显式发送到聊天区的媒体（如 send_chat_image）直出在正文区，不随过程时间线折叠；
    // 画板/工作区视觉自检图（view_canvas_image / view_image_annotations / inspect_workspace 等）
    // 保留在对应工具步骤的展开详情内，避免贴在底部把思考链与后续工具调用顶出视口。
    final chatDeliveredImages = <AgentMessageImage>[
      for (final step in steps)
        if (step is AgentToolStep &&
            (step.result?.hasChatDisplayImages ?? false))
          ...step.result!.chatDisplayImages,
    ];
    final hasChatMedia = chatDeliveredImages.isNotEmpty;

    Widget buildNoticeBar(String? notice) {
      final hasNotice = notice != null && notice.isNotEmpty;
      return AppPanelReveal(
        visible: hasNotice,
        alignment: Alignment.topLeft,
        openDuration: AppMotionDurations.fast,
        closeDuration: AppMotionDurations.quick,
        slideOffset: AppMotionDistances.micro,
        enableBlur: false,
        child: Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.xsSm,
            bottom: AppSpacing.xs,
          ),
          child: SelectionContainer.disabled(
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppShimmerText(
                  text: notice ?? '',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  baseColor: colors.textMuted,
                  highlightColor: colors.textPrimary,
                ),
                if (onSkipRetryDelay != null)
                  AppActionButton(
                    key: const ValueKey('chat_streaming_retry_now_button'),
                    icon: Icons.bolt_rounded,
                    label: l10n?.chatRetryNowButton ?? '立即重试',
                    variant: AppActionButtonVariant.outlined,
                    height: 24,
                    radius: AppRadius.pill,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    onPressed: onSkipRetryDelay,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    Widget buildFooterActions({
      required ValueListenable<bool> hoveredListenable,
      required bool showActions,
      required bool hasBody,
      required String content,
    }) {
      return AppPanelReveal(
        visible: showActions,
        alignment: Alignment.topLeft,
        openDuration: AppMotionDurations.fast,
        closeDuration: AppMotionDurations.quick,
        slideOffset: AppMotionDistances.micro,
        enableBlur: false,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xsSm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (branch != null && onSwitchBranch != null)
                MessageBranchSwitcher(
                  branch: branch!,
                  onSwitchTo: onSwitchBranch!,
                ),
              if (hasBody || onRewind != null || onFork != null)
                MessageActionBar(
                  hoveredListenable: hoveredListenable,
                  copyText: hasBody ? content : null,
                  copyKey: ValueKey('assistant_msg_copy_${message.id}'),
                  copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                  copiedTooltip: l10n?.commonCopied ?? '已复制',
                  rewindKey: ValueKey('assistant_msg_rewind_${message.id}'),
                  rewindIcon: Icons.history_rounded,
                  rewindIconSize: 16.5,
                  rewindTooltip: l10n?.chatRewindToHereTooltip ?? '回退到此回复',
                  onRewind: onRewind != null
                      ? () => onRewind!(message.id)
                      : null,
                  forkKey: ValueKey('assistant_msg_fork_${message.id}'),
                  forkTooltip: l10n?.chatForkSessionTooltip ?? '从此分叉新会话',
                  onFork: onFork,
                  restAlpha: 0.85,
                ),
            ],
          ),
        ),
      );
    }

    final streamingListenable = this.streamingListenable;
    final snapshotReader = streamingSnapshotReader;

    if (streamingListenable != null && snapshotReader != null) {
      ({String thoughts, String content, String? notice}) cachedSnapshot = (
        thoughts: liveThoughts,
        content: liveContent,
        notice: liveNotice,
      );

      ({String thoughts, String content, String? notice}) readSnapshot() {
        if (isExtentFrozen?.call() ?? false) {
          return cachedSnapshot;
        }
        cachedSnapshot = snapshotReader();
        return cachedSnapshot;
      }

      final timelineWidget = steps.isNotEmpty
          ? AgentProcessTimeline(
              anchorMessageId: message.id,
              steps: steps,
              hasBody: persistedContent.isNotEmpty,
              isActiveTurn: isActiveTool,
              forceExpanded: thinkingExpanded,
              streamingListenable: streamingListenable,
              liveThoughtsReader: () => readSnapshot().thoughts,
              liveHasBodyReader: () {
                if (persistedContent.isNotEmpty) return true;
                return readSnapshot().content.trim().isNotEmpty;
              },
              liveHasNoticeReader: () {
                final n = readSnapshot().notice;
                return n != null && n.isNotEmpty;
              },
              isExtentFrozen: isExtentFrozen,
            )
          : ListenableBuilder(
              listenable: streamingListenable,
              builder: (context, _) {
                final snap = readSnapshot();
                if (snap.thoughts.trim().isEmpty) {
                  return const SizedBox.shrink();
                }
                return AgentProcessTimeline(
                  anchorMessageId: message.id,
                  steps: steps,
                  hasBody:
                      persistedContent.isNotEmpty ||
                      snap.content.trim().isNotEmpty,
                  isActiveTurn: isActiveTool,
                  forceExpanded: thinkingExpanded,
                  streamingListenable: streamingListenable,
                  liveThoughtsReader: () => readSnapshot().thoughts,
                  liveHasBodyReader: () {
                    if (persistedContent.isNotEmpty) return true;
                    return readSnapshot().content.trim().isNotEmpty;
                  },
                  liveHasNoticeReader: () {
                    final n = readSnapshot().notice;
                    return n != null && n.isNotEmpty;
                  },
                  isExtentFrozen: isExtentFrozen,
                );
              },
            );

      final mediaGallery = hasChatMedia
          ? Padding(
              padding: EdgeInsets.only(
                top: (persistedContent.isNotEmpty || steps.isNotEmpty)
                    ? AppSpacing.sm
                    : 0,
              ),
              child: ChatDeliveredMediaGallery(images: chatDeliveredImages),
            )
          : null;

      return Padding(
        padding: EdgeInsets.only(
          bottom:
              (persistedContent.isEmpty && !hasChatMedia && steps.isNotEmpty)
              ? 10
              : 18,
        ),
        child: HoverableMessageActionScope(
          builder: (context, hoveredListenable) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              timelineWidget,
              _StreamingSliceBuilder<String?>(
                listenable: streamingListenable,
                selector: () => readSnapshot().notice,
                builder: (context, notice) => buildNoticeBar(notice),
              ),
              _StreamingSliceBuilder<({String content, bool hasProcess})>(
                listenable: streamingListenable,
                selector: () {
                  final snap = readSnapshot();
                  final streamingBody = persistedContent.isEmpty
                      ? (_hasNonWhitespace(snap.content)
                            ? snap.content.trim()
                            : '')
                      : '';
                  final content = persistedContent.isNotEmpty
                      ? persistedContent
                      : streamingBody;
                  final hasProcess =
                      steps.isNotEmpty || _hasNonWhitespace(snap.thoughts);
                  return (content: content, hasProcess: hasProcess);
                },
                builder: (context, slice) {
                  final isStreamingBody =
                      persistedContent.isEmpty && slice.content.isNotEmpty;
                  if (slice.content.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: EdgeInsets.only(
                      top: slice.hasProcess ? AppSpacing.md : 0,
                    ),
                    child: AgentMarkdownBody(
                      data: slice.content,
                      isStreaming: isStreamingBody,
                    ),
                  );
                },
              ),
              ?mediaGallery,
              _StreamingSliceBuilder<
                ({bool isStreamingBody, bool showActions, bool hasBody})
              >(
                listenable: streamingListenable,
                selector: () {
                  final snap = readSnapshot();
                  final hasStreamingBody =
                      persistedContent.isEmpty &&
                      _hasNonWhitespace(snap.content);
                  final hasBody =
                      persistedContent.isNotEmpty || hasStreamingBody;
                  final hasProcess =
                      steps.isNotEmpty || _hasNonWhitespace(snap.thoughts);
                  final isProcessOnly = !hasBody && !hasChatMedia && hasProcess;
                  final showActions =
                      !isProcessOnly &&
                      !hasStreamingBody &&
                      (hasBody ||
                          onRewind != null ||
                          (branch != null && onSwitchBranch != null) ||
                          onFork != null);
                  return (
                    isStreamingBody: hasStreamingBody,
                    showActions: showActions,
                    hasBody: hasBody,
                  );
                },
                builder: (context, slice) {
                  final content = persistedContent.isNotEmpty
                      ? persistedContent
                      : readSnapshot().content.trim();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppPanelReveal(
                        visible: slice.isStreamingBody,
                        alignment: Alignment.topLeft,
                        openDuration: AppMotionDurations.fast,
                        closeDuration: AppMotionDurations.quick,
                        slideOffset: AppMotionDistances.micro,
                        enableBlur: false,
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: AppMatrixDotLoader(
                            variant: AppMatrixDotVariant.scan,
                            rounded: true,
                            dotSize: 2.2,
                            gap: 1.8,
                            baseColor: colors.primary.withValues(
                              alpha: AppOpacity.borderSubtle,
                            ),
                            activeColor: colors.primary,
                          ),
                        ),
                      ),
                      buildFooterActions(
                        hoveredListenable: hoveredListenable,
                        showActions: slice.showActions,
                        hasBody: slice.hasBody,
                        content: content,
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    final streamingBody = persistedContent.isEmpty ? liveContent.trim() : '';
    final content = persistedContent.isNotEmpty
        ? persistedContent
        : streamingBody;
    final isStreamingBody =
        persistedContent.isEmpty && streamingBody.isNotEmpty;
    final hasNotice = liveNotice != null && liveNotice!.isNotEmpty;
    final hasBody = content.isNotEmpty;
    final hasProcess = steps.isNotEmpty || liveThoughts.trim().isNotEmpty;
    final isProcessOnly = !hasBody && !hasChatMedia && hasProcess;
    final timelineActive = isActiveTool && !hasBody && !hasNotice;
    final showActions =
        !isProcessOnly &&
        !isStreamingBody &&
        (hasBody ||
            onRewind != null ||
            (branch != null && onSwitchBranch != null) ||
            onFork != null);

    return Padding(
      padding: EdgeInsets.only(bottom: isProcessOnly ? 10 : 18),
      child: HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasProcess)
              AgentProcessTimeline(
                anchorMessageId: message.id,
                steps: steps,
                hasBody: hasBody,
                isActiveTurn: timelineActive,
                forceExpanded: thinkingExpanded,
                liveThoughts: liveThoughts,
              ),
            buildNoticeBar(liveNotice),
            if (hasBody)
              Padding(
                padding: EdgeInsets.only(top: hasProcess ? AppSpacing.md : 0),
                child: AgentMarkdownBody(
                  data: content,
                  isStreaming: isStreamingBody,
                ),
              ),
            if (hasChatMedia)
              Padding(
                padding: EdgeInsets.only(
                  top: (hasBody || hasProcess) ? AppSpacing.sm : 0,
                ),
                child: ChatDeliveredMediaGallery(images: chatDeliveredImages),
              ),
            AppPanelReveal(
              visible: isStreamingBody,
              alignment: Alignment.topLeft,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.micro,
              enableBlur: false,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: AppMatrixDotLoader(
                  variant: AppMatrixDotVariant.scan,
                  rounded: true,
                  dotSize: 2.2,
                  gap: 1.8,
                  baseColor: colors.primary.withValues(
                    alpha: AppOpacity.borderSubtle,
                  ),
                  activeColor: colors.primary,
                ),
              ),
            ),
            buildFooterActions(
              hoveredListenable: hoveredListenable,
              showActions: showActions,
              hasBody: hasBody,
              content: content,
            ),
          ],
        ),
      ),
    );
  }
}

/// 无分配检测字符串是否包含非空白字符，避免高频流式切片选择器重复 `trim()` 拷贝长文本。
bool _hasNonWhitespace(String text) {
  for (var i = 0; i < text.length; i++) {
    final cu = text.codeUnitAt(i);
    if (cu > 0x20 && cu != 0x00A0 && cu != 0x3000) return true;
  }
  return false;
}

/// 流式状态切片监听器：仅当 [selector] 选出的局部值发生变化时才触发重建，
/// 避免思考阶段频繁重建正文/底栏，或正文输出期间频繁重建重试提示栏与操作按钮栏。
class _StreamingSliceBuilder<T> extends StatefulWidget {
  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T value) builder;

  const _StreamingSliceBuilder({
    required this.listenable,
    required this.selector,
    required this.builder,
  });

  @override
  State<_StreamingSliceBuilder<T>> createState() =>
      _StreamingSliceBuilderState<T>();
}

class _StreamingSliceBuilderState<T> extends State<_StreamingSliceBuilder<T>> {
  late T _value;

  @override
  void initState() {
    super.initState();
    _value = widget.selector();
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _StreamingSliceBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listenable, widget.listenable)) {
      oldWidget.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
    }
    _value = widget.selector();
  }

  void _onChanged() {
    final next = widget.selector();
    if (next == _value || !mounted) return;
    setState(() => _value = next);
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
