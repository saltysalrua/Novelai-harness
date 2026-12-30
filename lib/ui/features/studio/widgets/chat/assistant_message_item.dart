import 'package:flutter/material.dart';

import 'package:novelai_harness/core/harness/reply_marker.dart';
import 'package:novelai_harness/core/harness/types.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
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
    final streamingBody = persistedContent.isEmpty ? liveContent.trim() : '';
    final content = persistedContent.isNotEmpty
        ? persistedContent
        : streamingBody;
    final isStreamingBody =
        persistedContent.isEmpty && streamingBody.isNotEmpty;
    final hasNotice = liveNotice != null && liveNotice!.isNotEmpty;
    final steps = _resolveEffectiveSteps();
    final hasBody = content.isNotEmpty;
    final hasProcess = steps.isNotEmpty || liveThoughts.trim().isNotEmpty;
    final isProcessOnly = !hasBody && hasProcess;
    final timelineActive = isActiveTool && !hasBody && !hasNotice;

    // 工具附图不随过程折叠隐藏，始终直出在过程条下方
    final toolImages = <AgentMessage>[
      for (final step in steps)
        if (step is AgentToolStep && (step.result?.hasToolImage ?? false))
          step.result!,
    ];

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
            if (hasNotice)
              Padding(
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
                        text: liveNotice!,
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
                          key: const ValueKey(
                            'chat_streaming_retry_now_button',
                          ),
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
            if (toolImages.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: hasProcess ? AppSpacing.sm : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final imgMsg in toolImages)
                      ToolOutputImagePreview(
                        filePath: imgMsg.imageFilePath,
                        bytes: imgMsg.imageFilePath == null
                            ? imgMsg.imageBytes
                            : null,
                        loadBytes: imgMsg.loadImageBytes,
                      ),
                  ],
                ),
              ),
            if (hasBody)
              Padding(
                padding: EdgeInsets.only(
                  top: (hasProcess || toolImages.isNotEmpty)
                      ? AppSpacing.md
                      : 0,
                ),
                child: AgentMarkdownBody(
                  data: content,
                  isStreaming: isStreamingBody,
                ),
              ),
            if (isStreamingBody)
              Padding(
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
            if (!isProcessOnly &&
                !isStreamingBody &&
                (hasBody ||
                    onRewind != null ||
                    (branch != null && onSwitchBranch != null) ||
                    onFork != null)) ...[
              const SizedBox(height: AppSpacing.xsSm),
              Row(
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
            ],
          ],
        ),
      ),
    );
  }
}
