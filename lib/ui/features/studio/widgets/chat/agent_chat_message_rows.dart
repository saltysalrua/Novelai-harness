part of '../agent_chat_messages.dart';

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
            const SizedBox(height: 2),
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
                rewindIconSize: 13,
                rewindTooltip: l10n?.chatEditAndRewindTooltip ?? '编辑并撤回后续对话',
                onRewind: onRewind != null ? () => onRewind!(message.id) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 用户消息: 右侧圆角气泡 + 图片附件缩略图 + 底部复制/编辑撤回操作栏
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
      padding: const EdgeInsets.only(bottom: 10, left: 36),
      child: _HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: colors.borderSubtle),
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
                            onTap: () =>
                                showImageLightboxBytes(context, img.bytes),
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
              const SizedBox(height: 2),
              _MessageActionBar(
                hoveredListenable: hoveredListenable,
                copyText: message.content.isNotEmpty ? message.content : null,
                copyKey: ValueKey('user_msg_copy_${message.id}'),
                copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                copiedTooltip: l10n?.chatCopiedTooltip ?? '已复制',
                rewindKey: ValueKey('user_msg_rewind_${message.id}'),
                rewindIcon: Icons.edit_note_rounded,
                rewindIconSize: 13,
                rewindTooltip: l10n?.chatEditAndRewindTooltip ?? '编辑并撤回后续对话',
                onRewind: onRewind != null ? () => onRewind!(message.id) : null,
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

/// 助手消息: 思考块 + 合并工具步骤卡 + Markdown 正文 + 紧凑底部操作栏
class AssistantMessageItem extends StatelessWidget {
  final AgentMessage message;

  /// 思考块全局展开开关 (Ctrl+O)
  final bool thinkingExpanded;

  /// 按调用顺序配对的工具执行结果
  final List<AgentMessage?> pairedToolResults;

  /// 回退到此回复的回调
  final ValueChanged<String>? onRewind;

  /// 是否正在进行本轮流式执行（未配对的工具调用将显示激活态动画）
  final bool isActiveTool;

  const AssistantMessageItem({
    super.key,
    required this.message,
    this.thinkingExpanded = false,
    this.pairedToolResults = const [],
    this.onRewind,
    this.isActiveTool = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    // 展示层兜底：正文里的 [回复 #N] 标记与残渣一律不上 UI
    // (历史会话、陈旧落盘数据也一并洗干净)
    final content = ReplyMarker.strip(message.content);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.replyNumber != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: SelectableText(
                  '#${message.replyNumber}',
                  style: TextStyle(fontSize: 11, color: colors.textMuted),
                ),
              ),
            if (message.thoughts.isNotEmpty)
              ThinkingBlock(
                thoughts: message.thoughts,
                forceExpanded: thinkingExpanded,
              ),
            if (message.toolCalls != null)
              for (final (index, call) in message.toolCalls!.indexed)
                Padding(
                  // 协议 ID 在旧历史中可能重复或为空，不能直接当组件身份。
                  // 消息 + 调用位置保证唯一，追加调用/思考块时保留各自折叠状态。
                  key: ValueKey((message.id, call.id, index)),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ToolCallBlock(
                    call: call,
                    result: index < pairedToolResults.length
                        ? pairedToolResults[index]
                        : null,
                    isActive:
                        isActiveTool &&
                        (index >= pairedToolResults.length ||
                            pairedToolResults[index] == null),
                  ),
                ),
            if (content.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AgentMarkdownBody(data: content),
              ),
            if (content.isNotEmpty || onRewind != null) ...[
              const SizedBox(height: 3),
              _MessageActionBar(
                hoveredListenable: hoveredListenable,
                copyText: content.isNotEmpty ? content : null,
                copyKey: ValueKey('assistant_msg_copy_${message.id}'),
                copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                copiedTooltip: l10n?.chatCopiedTooltip ?? '已复制',
                rewindKey: ValueKey('assistant_msg_rewind_${message.id}'),
                rewindIcon: Icons.history_rounded,
                rewindIconSize: 12,
                rewindTooltip: l10n?.chatRewindToHereTooltip ?? '回退到此回复',
                onRewind: onRewind != null ? () => onRewind!(message.id) : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 工具步骤卡: 合并展示调用入参与配对结果 (无配对结果时仅显示调用态)，附图直出
class ToolCallBlock extends StatelessWidget {
  final ToolCall call;
  final AgentMessage? result;
  final bool isActive;

  const ToolCallBlock({
    super.key,
    required this.call,
    this.result,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pairedResult = result;
    final running = pairedResult == null && isActive;
    final statusColor = pairedResult == null
        ? colors.primary
        : (pairedResult.isError ? colors.error : colors.success);
    final statusIcon = pairedResult == null
        ? Icons.build_circle_outlined
        : (pairedResult.isError
              ? Icons.error_outline_rounded
              : Icons.check_circle_outline_rounded);

    final resultSummary =
        pairedResult != null && pairedResult.content.trim().isNotEmpty
        ? firstNonEmptyLine(pairedResult.content)
        : '';
    final summary = resultSummary.isNotEmpty
        ? resultSummary
        : summarizeToolArguments(call.arguments);

    final leadingIndicator = AppIconSwap(
      swapKey: running
          ? 'running'
          : (pairedResult == null ? 'pending' : pairedResult.isError),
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
                  dotSize: 2.0,
                  gap: 1.5,
                  baseColor: colors.primary.withValues(alpha: 0.25),
                  activeColor: colors.primary,
                ),
              ),
            )
          : Icon(
              statusIcon,
              key: ValueKey(
                pairedResult == null ? 'pending' : pairedResult.isError,
              ),
              size: 14,
              color: statusColor,
            ),
    );

    final nameStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: colors.textPrimary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CollapsibleTile(
          margin: EdgeInsets.zero,
          backgroundColor: colors.mutedBackground.withValues(alpha: 0.4),
          borderColor: colors.borderSubtle,
          borderRadius: AppRadius.md,
          headerPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          header: Row(
            children: [
              leadingIndicator,
              const SizedBox(width: 6),
              Flexible(
                child: SelectionContainer.disabled(
                  child: running
                      ? AppShimmerText(
                          text: call.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          baseColor: colors.textPrimary,
                          highlightColor: colors.primary,
                          style: nameStyle,
                        )
                      : Text(
                          call.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: nameStyle,
                        ),
                ),
              ),
              if (summary.isNotEmpty) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: SelectionContainer.disabled(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                    ),
                  ),
                ),
              ],
            ],
          ),
          bodyBuilder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                const JsonEncoder.withIndent('  ').convert(call.arguments),
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: colors.textSecondary,
                  height: 1.45,
                ),
              ),
              if (pairedResult != null && pairedResult.content.isNotEmpty) ...[
                Divider(height: 12, color: colors.borderSubtle),
                BoundedSelectableText(
                  text: pairedResult.content,
                  maxHeight: 280,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: colors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (pairedResult?.hasToolImage ?? false)
          _ToolOutputImagePreview(
            filePath: pairedResult!.imageFilePath,
            bytes: pairedResult.imageFilePath == null
                ? pairedResult.imageBytes
                : null,
            loadBytes: () => pairedResult.imageBytes,
          ),
      ],
    );
  }
}

/// 独立工具结果块 (无前序配对调用时的兜底渲染): 状态图标 + 工具名 + 行数摘要，附图直出
class ToolResultBlock extends StatelessWidget {
  final AgentMessage message;

  const ToolResultBlock({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final lineCount = message.content.isEmpty
        ? 0
        : message.content.split('\n').length;
    final firstLine = message.content.isEmpty
        ? (l10n?.chatToolNoOutput ?? '(无输出)')
        : message.content.split('\n').first.trim();
    final accent = message.isError ? colors.error : colors.success;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CollapsibleTile(
            margin: EdgeInsets.zero,
            backgroundColor: colors.mutedBackground.withValues(alpha: 0.4),
            borderColor: colors.borderSubtle,
            borderRadius: AppRadius.md,
            headerPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 6,
            ),
            header: Row(
              children: [
                Icon(
                  message.isError
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 14,
                  color: accent,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    message.toolName ?? (l10n?.toolFallbackName ?? '工具'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n?.chatToolResultSummary(lineCount, firstLine) ??
                        '$lineCount 行 · $firstLine',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                ),
              ],
            ),
            bodyBuilder: (context) => BoundedSelectableText(
              text: message.content,
              maxHeight: 320,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: colors.textSecondary,
                height: 1.45,
              ),
            ),
          ),
          if (message.hasToolImage)
            _ToolOutputImagePreview(
              filePath: message.imageFilePath,
              bytes: message.imageFilePath == null ? message.imageBytes : null,
              loadBytes: () => message.imageBytes,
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
  final Uint8List? Function()? loadBytes;

  const _ToolOutputImagePreview({
    this.bytes,
    this.filePath,
    this.loadBytes,
  });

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
              final raw = memBytes ?? loadBytes?.call();
              if (raw != null && raw.isNotEmpty) {
                showImageLightboxBytes(context, raw);
              }
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.zoomIn,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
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
