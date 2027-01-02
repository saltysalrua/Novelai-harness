part of 'tool_call_blocks.dart';

/// 独立工具结果块 (无前序配对调用时的兜底渲染，与工具步骤保持同一单层轻卡片风格)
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
        : sanitizeProcessLine(message.content.split('\n').first);
    final rawName = message.toolName ?? (l10n?.toolFallbackName ?? '工具');
    final displayName = l10n != null
        ? humanizeToolName(rawName, l10n)
        : rawName;
    final accent = message.isError ? colors.error : colors.textPrimary;
    final titleStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      color: accent,
      height: 1.48,
      leadingDistribution: TextLeadingDistribution.even,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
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
              vertical: AppSpacing.xxs,
            ),
            bodyPadding: const EdgeInsets.fromLTRB(
              kChatTimelineContentIndent,
              AppSpacing.xsSm,
              0,
              AppSpacing.xxs,
            ),
            header: SelectionContainer.disabled(
              child: AppIconLabel(
                leading: SizedBox(
                  width: kChatTimelineTrackWidth,
                  height: kChatTimelineNodeBoxHeight,
                  child: Center(
                    child: Icon(
                      message.isError
                          ? Icons.error_outline_rounded
                          : toolSemanticIcon(rawName),
                      size: 16,
                      color: message.isError
                          ? colors.error
                          : colors.textSecondary,
                    ),
                  ),
                ),
                gap: kChatTimelineTrackGap,
                label: displayName,
                style: titleStyle,
                labelWidget: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: displayName, style: titleStyle),
                      if (firstLine.isNotEmpty) ...[
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: SizedBox(width: AppSpacing.sm),
                        ),
                        TextSpan(
                          text:
                              l10n?.chatToolResultSummary(
                                lineCount,
                                firstLine,
                              ) ??
                              '$lineCount 行 · $firstLine',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.textMuted,
                            height: 1.48,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            bodyBuilder: (context) => Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.elevatedBackground.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: message.isError
                      ? colors.error.withValues(alpha: AppOpacity.borderSubtle)
                      : colors.borderSubtle,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _AlignedActionContent(
                      child: BoundedSelectableText(
                        text: message.content,
                        maxHeight: 280,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontFamily: AppTheme.monoFontFamily,
                          fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                          color: message.isError
                              ? colors.error
                              : colors.textSecondary,
                          height: 1.45,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  SelectionContainer.disabled(
                    child: MessageCopyButton(
                      text: message.content,
                      size: 22,
                      iconColor: colors.textMuted,
                      copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                      copiedTooltip: l10n?.commonCopied ?? '已复制',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (message.hasToolImage)
            for (final img in message.resolvedToolImages)
              ToolOutputImagePreview(
                media: img,
                filePath: img.filePath,
                bytes: img.filePath == null ? img.bytes : null,
                loadBytes: img.loadBytes,
                mimeType: img.mimeType,
                caption: img.caption,
                mediaKind: img.mediaKind,
              ),
        ],
      ),
    );
  }
}
