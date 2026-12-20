part of '../agent_chat_messages.dart';

/// Gemini 风格时间线左侧轨道几何常量：图标中心与思考竖线精确共轴 (x = 9.0)，文字统一左起 x = 28.0
const double _kTimelineTrackWidth = 18.0;
const double _kTimelineTrackGap = 10.0;
const double _kTimelineContentIndent =
    _kTimelineTrackWidth + _kTimelineTrackGap;

/// Agent 卡片内嵌的模型调用错误卡片（纯参数驱动，不写入 LLM 协议历史）
class ChatModelErrorCard extends StatelessWidget {
  final String message;
  final String? modelLabel;
  final List<String> attemptReasons;
  final VoidCallback? onDismiss;

  const ChatModelErrorCard({
    super.key,
    required this.message,
    this.modelLabel,
    this.attemptReasons = const [],
    this.onDismiss,
  });

  String _buildCopyText() {
    final buf = StringBuffer();
    if (modelLabel != null && modelLabel!.trim().isNotEmpty) {
      buf.writeln('[${modelLabel!.trim()}]');
    }
    buf.write(message.trim());
    if (attemptReasons.isNotEmpty) {
      buf.writeln();
      for (final reason in attemptReasons) {
        buf.writeln(reason);
      }
    }
    return buf.toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final title = l10n?.chatModelErrorTitle ?? '模型调用失败';
    final dismissTooltip = l10n?.chatModelErrorDismissTooltip ?? '关闭错误提示';
    final copyTooltip = l10n?.chatCopyMessageTooltip ?? '复制内容';
    final copiedTooltip = l10n?.chatCopiedTooltip ?? '已复制';
    final label = modelLabel?.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: colors.error.withValues(alpha: 0.28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIconLabel(
                        leading: Icon(
                          Icons.error_outline_rounded,
                          size: 15,
                          color: colors.error,
                        ),
                        label: title,
                        gap: 5,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.error,
                        ),
                      ),
                      if (label != null && label.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '· $label',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SelectionContainer.disabled(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MessageCopyButton(
                        key: const ValueKey('chat_model_error_copy_button'),
                        text: _buildCopyText(),
                        size: 26,
                        iconColor: colors.textSecondary,
                        copyTooltip: copyTooltip,
                        copiedTooltip: copiedTooltip,
                      ),
                      if (onDismiss != null)
                        AppIconButton(
                          key: const ValueKey(
                            'chat_model_error_dismiss_button',
                          ),
                          icon: Icons.close_rounded,
                          size: 26,
                          iconSize: 15,
                          radius: AppRadius.pill,
                          iconColor: colors.textSecondary,
                          tooltip: dismissTooltip,
                          variant: AppIconButtonVariant.ghost,
                          onPressed: onDismiss,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 4),
              child: BoundedSelectableText(
                text: message,
                maxHeight: 220,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: colors.textPrimary,
                ),
              ),
            ),
            if (attemptReasons.isNotEmpty) ...[
              const SizedBox(height: 6),
              CollapsibleTile(
                margin: EdgeInsets.zero,
                borderRadius: AppRadius.sm,
                inlineChevron: true,
                rotateChevronRightToDown: true,
                headerPadding: const EdgeInsets.symmetric(
                  horizontal: 0,
                  vertical: 2,
                ),
                bodyPadding: const EdgeInsets.fromLTRB(0, 4, 4, 2),
                header: SelectionContainer.disabled(
                  child: Text(
                    l10n?.chatModelErrorRetryHistory(attemptReasons.length) ??
                        '重试记录（${attemptReasons.length} 次）',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                bodyBuilder: (context) => Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colors.cardBackground.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: colors.borderSubtle.withValues(alpha: 0.7),
                    ),
                  ),
                  child: BoundedSelectableText(
                    text: attemptReasons.join('\n'),
                    maxHeight: 160,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      fontFamilyFallback: const [AppTheme.fontFamily],
                      color: colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 用户通过 `/sys` 注入的中段系统指令卡片
class _SystemInstructionRow extends StatelessWidget {
  final AgentMessage message;
  final ValueChanged<String>? onRewind;

  const _SystemInstructionRow({required this.message, this.onRewind});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final label = l10n?.chatSystemInstructionLabel ?? '系统指令';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconLabel(
                    leading: Icon(
                      Icons.tune_rounded,
                      size: 13,
                      color: colors.textSecondary,
                    ),
                    label: label,
                    gap: 5,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message.content,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: colors.textPrimary,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: _MessageActionBar(
                hoveredListenable: hoveredListenable,
                copyText: message.content,
                copyKey: ValueKey('sys_msg_copy_${message.id}'),
                copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                copiedTooltip: l10n?.chatCopiedTooltip ?? '已复制',
                rewindKey: ValueKey('sys_msg_rewind_${message.id}'),
                rewindIcon: Icons.history_rounded,
                rewindIconSize: 16.5,
                rewindTooltip: l10n?.chatEditAndRewindTooltip ?? '编辑并撤回后续对话',
                onRewind: onRewind != null ? () => onRewind!(message.id) : null,
                restAlpha: 0.65,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 用户消息: 右侧柔和圆角气泡 + 图片附件缩略图 + 底部复制/编辑撤回操作栏
class UserMessageRow extends StatelessWidget {
  final AgentMessage message;
  final ValueChanged<String>? onRewind;
  final List<PromptComboEntry> libraryEntries;

  const UserMessageRow({
    super.key,
    required this.message,
    this.onRewind,
    this.libraryEntries = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final images = message.images;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14, left: 36),
      child: _HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colors.mutedBackground.withValues(alpha: 0.85),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(6),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (images.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final img in images)
                          ChatImageThumbnail(
                            filePath: img.filePath,
                            bytes: img.filePath == null ? img.bytes : null,
                            size: 72,
                            onTap: () {
                              if (img.filePath != null &&
                                  img.filePath!.isNotEmpty) {
                                showImageLightboxLoader(
                                  context,
                                  bytes: img.cachedBytes,
                                  loader: img.loadBytes,
                                );
                              } else {
                                showImageLightboxBytes(context, img.bytes);
                              }
                            },
                          ),
                      ],
                    ),
                  if (images.isNotEmpty && message.content.isNotEmpty)
                    const SizedBox(height: 6),
                  if (message.content.isNotEmpty)
                    _buildUserContent(
                      context,
                      message.content,
                      TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: colors.textPrimary,
                        height: 1.5,
                      ),
                    ),
                ],
              ),
            ),
            if (message.content.isNotEmpty || onRewind != null) ...[
              const SizedBox(height: 4),
              _MessageActionBar(
                hoveredListenable: hoveredListenable,
                copyText: message.content.isNotEmpty ? message.content : null,
                copyKey: ValueKey('user_msg_copy_${message.id}'),
                copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                copiedTooltip: l10n?.chatCopiedTooltip ?? '已复制',
                rewindKey: ValueKey('user_msg_rewind_${message.id}'),
                rewindIcon: Icons.edit_outlined,
                rewindIconSize: 16,
                rewindTooltip: l10n?.chatEditAndRewindTooltip ?? '编辑并撤回后续对话',
                onRewind: onRewind != null ? () => onRewind!(message.id) : null,
                restAlpha: 0.68,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildUserContent(
    BuildContext context,
    String content,
    TextStyle baseStyle,
  ) {
    final matches = bracketMentionRegex.allMatches(content).toList();
    if (matches.isEmpty) {
      return SelectableText(content, style: baseStyle);
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: content.substring(cursor, match.start)));
      }
      final rawToken = match.group(1)?.trim() ?? '';
      if (rawToken.isNotEmpty) {
        final seriesGroup = findSeriesGroupByMentionToken(
          rawToken,
          libraryEntries,
        );
        final entry = seriesGroup == null
            ? findCharacterByMentionToken(rawToken, libraryEntries)
            : null;
        final fallbackSeries = extractSeriesNameFromMentionToken(rawToken);
        final isSeries = seriesGroup != null || fallbackSeries != null;
        final displayTitle =
            seriesGroup?.name ?? fallbackSeries ?? entry?.title ?? rawToken;
        final tip = buildLibraryMentionTooltip(
          context,
          entry: entry,
          series: seriesGroup,
        );
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: CharacterMentionChip(
              title: displayTitle,
              category: entry?.category,
              previewImagePath:
                  seriesGroup?.coverImagePath ?? entry?.previewImagePath,
              isSeries: isSeries,
              seriesCount: seriesGroup?.count,
              tooltip: tip.isNotEmpty ? tip : null,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: match.group(0)));
      }
      cursor = match.end;
    }
    if (cursor < content.length) {
      spans.add(TextSpan(text: content.substring(cursor)));
    }
    return SelectableText.rich(TextSpan(style: baseStyle, children: spans));
  }
}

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

  /// 本轮是否处于实时工具执行中
  final bool isActiveTool;

  const AssistantMessageItem({
    super.key,
    required this.message,
    this.thinkingExpanded = false,
    this.pairedToolResults = const [],
    this.processSteps = const [],
    this.onRewind,
    this.isActiveTool = false,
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
    final l10n = context.maybeL10n;
    // 展示层兜底：正文里的 [回复 #N] 标记与残渣一律不上 UI
    final content = ReplyMarker.strip(message.content).trim();
    final steps = _resolveEffectiveSteps();
    final hasBody = content.isNotEmpty;
    final hasProcess = steps.isNotEmpty;
    final isProcessOnly = !hasBody && hasProcess;

    // 工具附图不随过程折叠隐藏，始终直出在过程条下方
    final toolImages = <AgentMessage>[
      for (final step in steps)
        if (step is AgentToolStep && (step.result?.hasToolImage ?? false))
          step.result!,
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: isProcessOnly ? 10 : 18),
      child: _HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasProcess)
              AgentProcessTimeline(
                anchorMessageId: message.id,
                steps: steps,
                hasBody: hasBody,
                isActiveTurn: isActiveTool,
                forceExpanded: thinkingExpanded,
              ),
            if (toolImages.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: hasProcess ? 8 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final imgMsg in toolImages)
                      _ToolOutputImagePreview(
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
                  top: (hasProcess || toolImages.isNotEmpty) ? 12 : 0,
                ),
                child: AgentMarkdownBody(data: content),
              ),
            if (!isProcessOnly && (hasBody || onRewind != null)) ...[
              const SizedBox(height: 6),
              _MessageActionBar(
                hoveredListenable: hoveredListenable,
                copyText: hasBody ? content : null,
                copyKey: ValueKey('assistant_msg_copy_${message.id}'),
                copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                copiedTooltip: l10n?.chatCopiedTooltip ?? '已复制',
                rewindKey: ValueKey('assistant_msg_rewind_${message.id}'),
                rewindIcon: Icons.history_rounded,
                rewindIconSize: 16.5,
                rewindTooltip: l10n?.chatRewindToHereTooltip ?? '回退到此回复',
                onRewind: onRewind != null ? () => onRewind!(message.id) : null,
                restAlpha: 0.85,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Gemini 风格整轮可折叠过程时间线：
/// - 有最终正文时默认折叠为一行清爽摘要 (`<摘要> ›`)；
/// - 尚无正文（运行中或纯工具轮次）时默认展开，点击顶部依然可随时收起；
/// - 展开后呈现共轴纵向时间线：左侧细竖线引导的思考段 + 单色细线图标工具节点 + 底部完成态。
class AgentProcessTimeline extends StatefulWidget {
  final String anchorMessageId;
  final List<AgentProcessStep> steps;
  final bool hasBody;
  final bool isActiveTurn;
  final bool forceExpanded;

  const AgentProcessTimeline({
    super.key,
    required this.anchorMessageId,
    required this.steps,
    required this.hasBody,
    this.isActiveTurn = false,
    this.forceExpanded = false,
  });

  @override
  State<AgentProcessTimeline> createState() => _AgentProcessTimelineState();
}

class _AgentProcessTimelineState extends State<AgentProcessTimeline> {
  late bool _expanded;
  bool _animateNext = true;

  @override
  void initState() {
    super.initState();
    // 有正文回复的完成轮次默认收起成一行；纯过程/执行中轮次默认展开方便实时查看
    _expanded = !widget.hasBody || widget.isActiveTurn;
  }

  @override
  void didUpdateWidget(covariant AgentProcessTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.forceExpanded != widget.forceExpanded) {
      // Ctrl+O 全局切换会同步触发视口锚点补偿，必须无动画即时生效避免漂移
      _animateNext = false;
    }
    if (!oldWidget.hasBody && widget.hasBody && !widget.isActiveTurn) {
      // 从无正文过程步演进为带正文的最终回复时，自动轻柔收起
      _animateNext = true;
      _expanded = false;
    }
  }

  String _buildSummaryLabel(BuildContext context, bool isZh) {
    final toolSteps = widget.steps.whereType<AgentToolStep>().toList();
    final thoughtSteps = widget.steps.whereType<AgentThoughtStep>().toList();

    if (widget.isActiveTurn) {
      final running = toolSteps.cast<AgentToolStep?>().lastWhere(
        (step) => step!.result == null,
        orElse: () => null,
      );
      if (running != null) {
        final meta = _describeToolStep(running.call, null, isZh);
        return isZh ? '正在${meta.title}...' : '${meta.title}...';
      }
    }

    if (toolSteps.isNotEmpty) {
      final errorCount = toolSteps
          .where((s) => s.result?.isError ?? false)
          .length;
      final lastTool = toolSteps.last;
      final lastMeta = _describeToolStep(lastTool.call, lastTool.result, isZh);

      if (errorCount > 0) {
        return isZh
            ? '已执行 ${toolSteps.length} 项操作（$errorCount 项异常）'
            : 'Ran ${toolSteps.length} actions ($errorCount failed)';
      }
      if (toolSteps.length == 1) {
        return isZh
            ? '已完成 · ${lastMeta.title}'
            : 'Completed · ${lastMeta.title}';
      }
      return isZh
          ? '已执行 ${toolSteps.length} 项操作 · ${lastMeta.title}'
          : 'Ran ${toolSteps.length} actions · ${lastMeta.title}';
    }

    if (thoughtSteps.isNotEmpty) {
      for (final step in thoughtSteps) {
        final line = firstCleanProcessLine(step.text);
        if (line.isNotEmpty) return line;
      }
    }

    return context.maybeL10n?.chatThinkingProcess ??
        (isZh ? '思考过程' : 'Thinking');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final effectiveExpanded = _expanded || widget.forceExpanded;
    final summaryText = _buildSummaryLabel(context, isZh);
    final toolSteps = widget.steps.whereType<AgentToolStep>().toList();
    final hasPendingTool = toolSteps.any((s) => s.result == null);
    final errorCount = toolSteps
        .where((s) => s.result?.isError ?? false)
        .length;
    final shimmerHeader = widget.isActiveTurn && !effectiveExpanded;

    return CollapsibleTile(
      key: ValueKey('agent_process_timeline_${widget.anchorMessageId}'),
      margin: EdgeInsets.zero,
      borderRadius: AppRadius.md,
      inlineChevron: true,
      rotateChevronRightToDown: true,
      headerPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      bodyPadding: const EdgeInsets.only(top: 10, bottom: 2),
      isExpanded: effectiveExpanded,
      animate: _animateNext,
      onToggle: () => setState(() {
        _animateNext = true;
        _expanded = !_expanded;
      }),
      header: SelectionContainer.disabled(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (shimmerHeader) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: Center(
                  child: AppMatrixDotLoader(
                    variant: AppMatrixDotVariant.orbit,
                    rounded: true,
                    dotSize: 1.9,
                    gap: 1.4,
                    baseColor: colors.primary.withValues(alpha: 0.25),
                    activeColor: colors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: shimmerHeader
                  ? AppShimmerText(
                      text: summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      baseColor: colors.textSecondary,
                      highlightColor: colors.textPrimary,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    )
                  : Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                        color: colors.textSecondary,
                      ),
                    ),
            ),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < widget.steps.length; i++)
            Padding(
              // Key 必须挂在 Column 的直接子级 Padding 上，前插思考步骤或追加工具时才能保活各节点折叠态
              key: _stepKey(widget.steps[i], i),
              padding: EdgeInsets.only(
                bottom: i == widget.steps.length - 1 ? 0 : 10,
              ),
              child: _buildStepNode(context, widget.steps[i]),
            ),
          if (toolSteps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _TimelineFooterNode(
                isRunning: widget.isActiveTurn && hasPendingTool,
                errorCount: errorCount,
                isZh: isZh,
              ),
            ),
        ],
      ),
    );
  }

  Key _stepKey(AgentProcessStep step, int stepIndex) {
    return switch (step) {
      AgentThoughtStep() => ValueKey(
        'thought_${step.sourceMessageId}_$stepIndex',
      ),
      // 协议 ID 在旧历史中可能重复或为空，消息 + 原始 ID + 调用下标保证唯一且保活折叠态
      AgentToolStep() => ValueKey((
        step.sourceMessageId,
        step.call.id,
        step.callIndex,
      )),
    };
  }

  Widget _buildStepNode(BuildContext context, AgentProcessStep step) {
    return switch (step) {
      AgentThoughtStep() => _TimelineThoughtNode(
        text: step.text,
        forceFullText: widget.forceExpanded,
      ),
      AgentToolStep() => ToolCallBlock(
        call: step.call,
        result: step.result,
        isActive: widget.isActiveTurn && step.result == null,
        showInlineImage: false,
      ),
    };
  }
}

/// 时间线内的思考节点：严格与工具图标共轴 (x = 9.0) 的 1px 细竖线 + 清洗后的自然段落
class _TimelineThoughtNode extends StatefulWidget {
  final String text;
  final bool forceFullText;

  const _TimelineThoughtNode({required this.text, this.forceFullText = false});

  @override
  State<_TimelineThoughtNode> createState() => _TimelineThoughtNodeState();
}

class _TimelineThoughtNodeState extends State<_TimelineThoughtNode> {
  static const int _collapseCharThreshold = 420;
  static const int _collapsedMaxLines = 6;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final cleaned = sanitizeThoughtParagraphs(widget.text);
    if (cleaned.isEmpty) return const SizedBox.shrink();

    final lineCount = '\n'.allMatches(cleaned).length + 1;
    final needsTruncate =
        !widget.forceFullText &&
        !_showAll &&
        (cleaned.length > _collapseCharThreshold ||
            lineCount > _collapsedMaxLines);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(left: 8.5, top: 2, bottom: 2),
      padding: const EdgeInsets.only(left: _kTimelineContentIndent - 9.5),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: colors.borderDefault.withValues(alpha: 0.85),
            width: 1.0,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            cleaned,
            maxLines: needsTruncate ? _collapsedMaxLines : null,
            style: TextStyle(
              fontSize: 13,
              color: colors.textSecondary,
              height: 1.65,
            ),
          ),
          if (needsTruncate)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InkWell(
                onTap: () => setState(() => _showAll = true),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 2,
                  ),
                  child: Text(
                    isZh ? '展开全部思考' : 'Show full reasoning',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 时间线底部收尾状态节点 (`⊙ 已完成` / `正在执行...` / 错误提示)
class _TimelineFooterNode extends StatelessWidget {
  final bool isRunning;
  final int errorCount;
  final bool isZh;

  const _TimelineFooterNode({
    required this.isRunning,
    required this.errorCount,
    required this.isZh,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasError = !isRunning && errorCount > 0;
    final label = isRunning
        ? (isZh ? '正在执行...' : 'Running...')
        : hasError
        ? (isZh ? '有 $errorCount 项执行异常' : '$errorCount action(s) failed')
        : (isZh ? '已完成' : 'Completed');
    final textColor = hasError ? colors.error : colors.textSecondary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: _kTimelineTrackWidth,
          height: 20,
          child: Center(
            child: isRunning
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: Center(
                      child: AppMatrixDotLoader(
                        variant: AppMatrixDotVariant.orbit,
                        rounded: true,
                        dotSize: 1.9,
                        gap: 1.4,
                        baseColor: colors.primary.withValues(alpha: 0.25),
                        activeColor: colors.primary,
                      ),
                    ),
                  )
                : Icon(
                    hasError
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 15,
                    color: hasError ? colors.error : colors.textMuted,
                  ),
          ),
        ),
        const SizedBox(width: _kTimelineTrackGap),
        Flexible(
          child: SelectionContainer.disabled(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: textColor,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

typedef _ToolDisplayMeta = ({String title, String subtitle});

/// 将内部工具名映射为简洁自然的人类可读标题 (中英双语)
String _humanizeToolName(String toolName, bool isZh) {
  return switch (toolName) {
    'novelai_generate' => isZh ? '生成图片' : 'Generate image',
    'novelai_upscale' => isZh ? '放大图片' : 'Upscale image',
    'novelai_inpaint' => isZh ? '局部修复' : 'Inpaint image',
    'get_inpaint_geometry' => isZh ? '读取修复区域' : 'Read inpaint region',
    'ai_edit_image' => isZh ? 'AI 编辑图片' : 'AI edit image',
    'novelai_suggest_tags' => isZh ? '联想标签' : 'Suggest tags',
    'novelai_account_info' => isZh ? '查询账号额度' : 'Check account quota',
    'get_studio_parameters' => isZh ? '读取工作台参数' : 'Read studio parameters',
    'update_studio_parameters' => isZh ? '修改工作台参数' : 'Update studio parameters',
    'run_pipeline' => isZh ? '执行批处理流水线' : 'Run pipeline',
    'view_canvas_image' => isZh ? '查看画布图片' : 'View canvas image',
    'view_image_annotations' => isZh ? '查看画布批注' : 'View annotations',
    'add_image_annotation' => isZh ? '添加画布批注' : 'Add annotation',
    'update_image_annotation' => isZh ? '更新画布批注' : 'Update annotation',
    'remove_image_annotation' => isZh ? '删除画布批注' : 'Remove annotation',
    'clear_image_annotations' => isZh ? '清空画布批注' : 'Clear annotations',
    'image_annotations' => isZh ? '管理画布批注' : 'Manage annotations',
    'list_character_prompts' => isZh ? '读取角色提示词' : 'List character prompts',
    'add_character_prompt' => isZh ? '添加角色提示词' : 'Add character prompt',
    'update_character_prompt' => isZh ? '修改角色提示词' : 'Update character prompt',
    'remove_character_prompt' => isZh ? '删除角色提示词' : 'Remove character prompt',
    'character_prompts' => isZh ? '调整角色提示词' : 'Manage character prompts',
    'reference_guides' => isZh ? '调整参考图引导' : 'Manage reference guides',
    'danbooru_search_tags' ||
    'search_danbooru_tags' => isZh ? '搜索标签词库' : 'Search Danbooru tags',
    'danbooru_related_tags' => isZh ? '查询关联标签' : 'Find related tags',
    'danbooru_recommend_artists' => isZh ? '推荐画师标签' : 'Recommend artists',
    'danbooru_tags' => isZh ? '检索标签词库' : 'Query Danbooru tags',
    'search_prompt_library' => isZh ? '搜索本地词库' : 'Search prompt library',
    'add_prompt_library_entry' => isZh ? '新增词库条目' : 'Add library entry',
    'update_prompt_library_entry' => isZh ? '更新词库条目' : 'Update library entry',
    'delete_prompt_library_entry' => isZh ? '删除词库条目' : 'Delete library entry',
    'set_prompt_library_preview' => isZh ? '设置词库预览图' : 'Set library preview',
    'generate_library_preview' => isZh ? '生成词库预览图' : 'Generate library preview',
    'prompt_library' => isZh ? '操作本地词库' : 'Prompt library',
    'web_search' => isZh ? '联网搜索' : 'Web search',
    'web_extract' => isZh ? '提取网页内容' : 'Extract web page',
    'web_research' => isZh ? '联网调研' : 'Web research',
    'get_search_domains' => isZh ? '查看搜索来源' : 'Check search domains',
    'load_skill' => isZh ? '加载技能' : 'Load skill',
    'context_memory' => isZh ? '更新会话记忆' : 'Update session memory',
    'describe_tools' => isZh ? '查看工具说明' : 'Inspect tools',
    'ask_user' => isZh ? '向用户确认' : 'Ask user',
    _ => toolName,
  };
}

/// 生成干净的工具步骤标题与副标题，剥离冗长前缀、重复套话与工程噪声
_ToolDisplayMeta _describeToolStep(
  ToolCall call,
  AgentMessage? result,
  bool isZh,
) {
  final isError = result?.isError ?? false;

  // 特殊处理 run_pipeline：按子步骤提取清晰的人类可读动作，不再暴露 "[params] get_studio_parameters:"
  if (call.name == 'run_pipeline') {
    final rawSteps = call.arguments['steps'];
    if (rawSteps is List && rawSteps.isNotEmpty) {
      final subLabels = <String>[];
      for (final item in rawSteps) {
        if (item is Map) {
          final subTool = item['tool']?.toString().trim() ?? '';
          if (subTool.isNotEmpty) {
            subLabels.add(_humanizeToolName(subTool, isZh));
          }
        }
      }
      if (subLabels.length == 1) {
        return (
          title: subLabels.first,
          subtitle: isError ? firstCleanProcessLine(result?.content ?? '') : '',
        );
      }
      if (subLabels.length > 1) {
        return (
          title: isZh
              ? '批处理操作（${subLabels.length} 步）'
              : 'Pipeline (${subLabels.length} steps)',
          subtitle: isError
              ? firstCleanProcessLine(result?.content ?? '')
              : subLabels.take(3).join(' → ') +
                    (subLabels.length > 3 ? '…' : ''),
        );
      }
    }
  }

  final title = _humanizeToolName(call.name, isZh);
  final isKnownTool = title != call.name;

  if (isError) {
    final errLine = firstCleanProcessLine(result?.content ?? '');
    return (title: title, subtitle: errLine);
  }

  // 搜索 / 技能类工具提取最核心的检索词或技能名，信息密度高且无废话
  final queryArg =
      call.arguments['query'] ??
      call.arguments['keyword'] ??
      call.arguments['tag'] ??
      call.arguments['skill_name'] ??
      call.arguments['name'];
  if (isKnownTool && queryArg is String && queryArg.trim().isNotEmpty) {
    return (title: title, subtitle: sanitizeProcessLine(queryArg));
  }

  // 已知内置工具在正常完成时标题已自解释（如“生成图片”、“修改工作台参数”），
  // 除非有非冗余的短信息，否则不重复拼接冗长模板输出
  if (isKnownTool) {
    return (title: title, subtitle: '');
  }

  // 未知/第三方工具：保留清洗后的结果摘要或参数摘要
  final resultLine = result != null && result.content.trim().isNotEmpty
      ? firstCleanProcessLine(result.content)
      : '';
  return (
    title: title,
    subtitle: resultLine.isNotEmpty
        ? resultLine
        : summarizeToolArguments(call.arguments),
  );
}

/// 按工具名匹配轻盈的单色细线语义图标 (对齐 Gemini 极简时间线风格)
IconData _toolSemanticIcon(String toolName) {
  final lower = toolName.toLowerCase();
  if (lower.contains('generate') || lower.contains('upscale')) {
    return Icons.auto_awesome_outlined;
  }
  if (lower.contains('inpaint') || lower.contains('edit')) {
    return Icons.auto_fix_high_outlined;
  }
  if (lower.contains('annotation') || lower.contains('canvas')) {
    return Icons.draw_outlined;
  }
  if (lower.contains('search') ||
      lower.contains('danbooru') ||
      lower.contains('web')) {
    return Icons.search_rounded;
  }
  if (lower.contains('library') || lower.contains('prompt_combo')) {
    return Icons.collections_bookmark_outlined;
  }
  if (lower.contains('pipeline')) {
    return Icons.terminal_rounded;
  }
  if (lower.contains('param') ||
      lower.contains('character') ||
      lower.contains('reference')) {
    return Icons.tune_rounded;
  }
  if (lower.contains('skill') ||
      lower.contains('memory') ||
      lower.contains('describe')) {
    return Icons.description_outlined;
  }
  return Icons.build_outlined;
}

/// 时间线工具步骤行 (Gemini 极简去框时间线风格):
/// 左侧 18px 轨道居中放置 15px 细线语义图标，文字精准对齐 x = 28.0，无吵闹右侧箭头；
/// 点击整行平滑展开下方缩进对齐的 JSON 入参与完整输出面板。
class ToolCallBlock extends StatelessWidget {
  final ToolCall call;
  final AgentMessage? result;
  final bool isActive;

  /// 是否在本块内部直出工具结果附图 (在 [AgentProcessTimeline] 内为 false，由外层统一置顶直出)
  final bool showInlineImage;

  const ToolCallBlock({
    super.key,
    required this.call,
    this.result,
    this.isActive = false,
    this.showInlineImage = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final pairedResult = result;
    final running = pairedResult == null && isActive;
    final isError = pairedResult?.isError ?? false;
    final meta = _describeToolStep(call, pairedResult, isZh);

    // 针对 run_pipeline 单步场景也自动匹配子步骤的语义图标
    var effectiveIconTool = call.name;
    if (call.name == 'run_pipeline') {
      final rawSteps = call.arguments['steps'];
      if (rawSteps is List && rawSteps.length == 1 && rawSteps.first is Map) {
        final sub = (rawSteps.first as Map)['tool']?.toString().trim() ?? '';
        if (sub.isNotEmpty) effectiveIconTool = sub;
      }
    }

    final iconColor = isError
        ? colors.error
        : (running ? colors.primary : colors.textSecondary);
    final statusIcon = isError
        ? Icons.error_outline_rounded
        : _toolSemanticIcon(effectiveIconTool);

    final leadingIndicator = SizedBox(
      width: _kTimelineTrackWidth,
      height: 20,
      child: Center(
        child: AppIconSwap(
          swapKey: running
              ? 'running'
              : (pairedResult == null ? 'pending' : isError),
          enableBlur: false,
          duration: AppMotionDurations.quick,
          child: running
              ? SizedBox(
                  key: const ValueKey('running'),
                  width: 14,
                  height: 14,
                  child: Center(
                    child: AppMatrixDotLoader(
                      variant: AppMatrixDotVariant.orbit,
                      rounded: true,
                      dotSize: 1.9,
                      gap: 1.4,
                      baseColor: colors.primary.withValues(alpha: 0.25),
                      activeColor: colors.primary,
                    ),
                  ),
                )
              : Icon(
                  statusIcon,
                  key: ValueKey(pairedResult == null ? 'pending' : isError),
                  size: 15,
                  color: iconColor,
                ),
        ),
      ),
    );

    final titleStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      color: isError
          ? colors.error
          : colors.textPrimary.withValues(alpha: 0.85),
      height: 1.4,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CollapsibleTile(
          margin: EdgeInsets.zero,
          borderRadius: AppRadius.md,
          showChevron: false,
          headerPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 3),
          bodyPadding: const EdgeInsets.fromLTRB(
            _kTimelineContentIndent,
            6,
            4,
            4,
          ),
          header: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              leadingIndicator,
              const SizedBox(width: _kTimelineTrackGap),
              Flexible(
                child: SelectionContainer.disabled(
                  child: running
                      ? AppShimmerText(
                          text: meta.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          baseColor: colors.textSecondary,
                          highlightColor: colors.textPrimary,
                          style: titleStyle,
                        )
                      : Text(
                          meta.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                ),
              ),
              if (meta.subtitle.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: SelectionContainer.disabled(
                    child: Text(
                      meta.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isError
                            ? colors.error.withValues(alpha: 0.85)
                            : colors.textMuted,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          bodyBuilder: (context) => Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.elevatedBackground.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (call.name != meta.title)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      call.name,
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        fontFamilyFallback: const [AppTheme.fontFamily],
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(call.arguments),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    fontFamilyFallback: const [AppTheme.fontFamily],
                    color: colors.textSecondary,
                    height: 1.45,
                  ),
                ),
                if (pairedResult != null &&
                    pairedResult.content.isNotEmpty) ...[
                  Divider(height: 14, color: colors.borderSubtle),
                  BoundedSelectableText(
                    text: pairedResult.content,
                    maxHeight: 280,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      fontFamilyFallback: const [AppTheme.fontFamily],
                      color: isError ? colors.error : colors.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (showInlineImage && (pairedResult?.hasToolImage ?? false))
          _ToolOutputImagePreview(
            filePath: pairedResult!.imageFilePath,
            bytes: pairedResult.imageFilePath == null
                ? pairedResult.imageBytes
                : null,
            loadBytes: pairedResult.loadImageBytes,
          ),
      ],
    );
  }
}

/// 独立工具结果块 (无前序配对调用时的兜底渲染，同样采用极简去框时间线风格)
class ToolResultBlock extends StatelessWidget {
  final AgentMessage message;

  const ToolResultBlock({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final isZh = Localizations.maybeLocaleOf(context)?.languageCode != 'en';
    final lineCount = message.content.isEmpty
        ? 0
        : message.content.split('\n').length;
    final firstLine = message.content.isEmpty
        ? (l10n?.chatToolNoOutput ?? '(无输出)')
        : sanitizeProcessLine(message.content.split('\n').first);
    final rawName = message.toolName ?? (l10n?.toolFallbackName ?? '工具');
    final displayName = _humanizeToolName(rawName, isZh);
    final accent = message.isError
        ? colors.error
        : colors.textPrimary.withValues(alpha: 0.85);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CollapsibleTile(
            margin: EdgeInsets.zero,
            borderRadius: AppRadius.md,
            inlineChevron: true,
            rotateChevronRightToDown: true,
            headerPadding: const EdgeInsets.symmetric(
              horizontal: 0,
              vertical: 4,
            ),
            bodyPadding: const EdgeInsets.fromLTRB(
              _kTimelineContentIndent,
              6,
              4,
              4,
            ),
            header: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: _kTimelineTrackWidth,
                  height: 20,
                  child: Center(
                    child: Icon(
                      message.isError
                          ? Icons.error_outline_rounded
                          : _toolSemanticIcon(rawName),
                      size: 15,
                      color: message.isError
                          ? colors.error
                          : colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: _kTimelineTrackGap),
                Flexible(
                  child: Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: accent,
                    ),
                  ),
                ),
                if (firstLine.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: Text(
                      l10n?.chatToolResultSummary(lineCount, firstLine) ??
                          '$lineCount 行 · $firstLine',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                    ),
                  ),
                ],
              ],
            ),
            bodyBuilder: (context) => Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.elevatedBackground.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: BoundedSelectableText(
                text: message.content,
                maxHeight: 320,
                style: TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  fontFamilyFallback: const [AppTheme.fontFamily],
                  color: message.isError ? colors.error : colors.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
          ),
          if (message.hasToolImage)
            _ToolOutputImagePreview(
              filePath: message.imageFilePath,
              bytes: message.imageFilePath == null ? message.imageBytes : null,
              loadBytes: message.loadImageBytes,
            ),
        ],
      ),
    );
  }
}

/// 工具结果附带的图片预览：优先走外置文件 Image.file 零 RAM 驻留，按面板宽度量化解码尺寸。
class _ToolOutputImagePreview extends StatelessWidget {
  final Uint8List? bytes;
  final String? filePath;
  final Future<Uint8List?> Function()? loadBytes;

  const _ToolOutputImagePreview({this.bytes, this.filePath, this.loadBytes});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final path = filePath;
    final hasFile = path != null && path.isNotEmpty;
    final memBytes = bytes;
    if (!hasFile && (memBytes == null || memBytes.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final panelWidth = constraints.maxWidth;
          final dpr = MediaQuery.devicePixelRatioOf(context);
          // 按 128px 档位量化解码缓存宽度，拖拽分栏/缩放窗口时不逐像素触发重解码
          final rawCacheWidth = (panelWidth * dpr).round();
          final cacheWidth = (((rawCacheWidth + 127) ~/ 128) * 128).clamp(
            320,
            1600,
          );
          final imageWidget = hasFile
              ? Image.file(
                  File(path),
                  fit: BoxFit.contain,
                  cacheWidth: cacheWidth,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                )
              : Image.memory(
                  memBytes!,
                  fit: BoxFit.contain,
                  cacheWidth: cacheWidth,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                );
          final image = GestureDetector(
            onTap: () {
              if (memBytes != null && memBytes.isNotEmpty) {
                showImageLightboxBytes(context, memBytes);
              } else if (loadBytes != null) {
                showImageLightboxLoader(context, loader: loadBytes);
              }
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.zoomIn,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                child: imageWidget,
              ),
            ),
          );
          final probed = memBytes != null
              ? probeImageHeaderSize(memBytes)
              : null;
          if (probed == null) {
            return SizedBox(width: double.infinity, child: image);
          }
          return ColoredBox(
            color: colors.canvasBackground,
            child: AspectRatio(
              aspectRatio: probed.width / probed.height,
              child: image,
            ),
          );
        },
      ),
    );
  }
}
