import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_dialog_scaffold.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/features/studio/view_models/chat/chat_image_attachment_processor.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_media_action_scope.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/chat_message_action_bar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat/message_branch_switcher.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_image_thumbnail.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';
import 'package:novelai_harness/ui/features/studio/widgets/image_lightbox_dialog.dart';

/// 用户通过 `/sys` 注入的中段系统指令卡片
class SystemInstructionRow extends StatelessWidget {
  final AgentMessage message;
  final ValueChanged<String>? onRewind;

  /// 同一位置的其他版本（编辑 / 重发产生）；为 null 时该消息只有一个版本
  final SessionBranchInfo? branch;

  /// 切换到指定兄弟版本（条目 ID）
  final ValueChanged<String>? onSwitchBranch;

  /// 从此条消息分叉出独立会话
  final VoidCallback? onFork;

  const SystemInstructionRow({
    super.key,
    required this.message,
    this.onRewind,
    this.branch,
    this.onSwitchBranch,
    this.onFork,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final label = l10n?.chatSystemInstructionLabel ?? '系统指令';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
      child: HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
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
                  const SizedBox(height: AppSpacing.xs),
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
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (branch != null && onSwitchBranch != null)
                    MessageBranchSwitcher(
                      branch: branch!,
                      onSwitchTo: onSwitchBranch!,
                    ),
                  MessageActionBar(
                    hoveredListenable: hoveredListenable,
                    copyText: message.content,
                    copyKey: ValueKey('sys_msg_copy_${message.id}'),
                    copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                    copiedTooltip: l10n?.commonCopied ?? '已复制',
                    rewindKey: ValueKey('sys_msg_rewind_${message.id}'),
                    rewindIcon: Icons.history_rounded,
                    rewindIconSize: 16.5,
                    rewindTooltip:
                        l10n?.chatEditAndRewindTooltip ?? '编辑并撤回后续对话',
                    onRewind: onRewind != null
                        ? () => onRewind!(message.id)
                        : null,
                    forkKey: ValueKey('sys_msg_fork_${message.id}'),
                    forkTooltip: l10n?.chatForkSessionTooltip ?? '从此分叉新会话',
                    onFork: onFork,
                    restAlpha: 0.65,
                  ),
                ],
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
  final PromptLibraryMentionIndex? mentionIndex;

  /// 同一位置的其他版本（编辑 / 重发产生）；为 null 时该消息只有一个版本
  final SessionBranchInfo? branch;

  /// 切换到指定兄弟版本（条目 ID）
  final ValueChanged<String>? onSwitchBranch;

  /// 从此条消息分叉出独立会话
  final VoidCallback? onFork;

  const UserMessageRow({
    super.key,
    required this.message,
    this.onRewind,
    this.libraryEntries = const [],
    this.mentionIndex,
    this.branch,
    this.onSwitchBranch,
    this.onFork,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.maybeL10n;
    final images = message.images;
    final files = message.files;

    return Padding(
      padding: const EdgeInsets.only(
        bottom: AppSpacing.mdLg,
        left: AppSpacing.xl + AppSpacing.lg,
      ),
      child: HoverableMessageActionScope(
        builder: (context, hoveredListenable) => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.mdLg,
                vertical: AppSpacing.smMd,
              ),
              decoration: BoxDecoration(
                color: colors.mutedBackground.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                ),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppRadius.bubble),
                  topRight: Radius.circular(AppRadius.smMd),
                  bottomLeft: Radius.circular(AppRadius.bubble),
                  bottomRight: Radius.circular(AppRadius.bubble),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (images.isNotEmpty)
                    SelectionContainer.disabled(
                      child: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final img in images)
                            _buildUserImageThumb(context, img),
                        ],
                      ),
                    ),
                  if (images.isNotEmpty && files.isNotEmpty)
                    const SizedBox(height: AppSpacing.xsSm),
                  if (files.isNotEmpty)
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final file in files)
                          ChatFileAttachmentChip(
                            fileName: file.name,
                            sizeLabel: formatChatAttachmentSize(file.sizeBytes),
                            onTap: () =>
                                showChatFilePreviewDialog(context, file),
                          ),
                      ],
                    ),
                  if ((images.isNotEmpty || files.isNotEmpty) &&
                      message.content.isNotEmpty)
                    const SizedBox(height: AppSpacing.xsSm),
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
            if (message.content.isNotEmpty ||
                onRewind != null ||
                (branch != null && onSwitchBranch != null) ||
                onFork != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (branch != null && onSwitchBranch != null)
                    MessageBranchSwitcher(
                      branch: branch!,
                      onSwitchTo: onSwitchBranch!,
                    ),
                  if (message.content.isNotEmpty ||
                      onRewind != null ||
                      onFork != null)
                    MessageActionBar(
                      hoveredListenable: hoveredListenable,
                      copyText: message.content.isNotEmpty
                          ? message.content
                          : null,
                      copyKey: ValueKey('user_msg_copy_${message.id}'),
                      copyTooltip: l10n?.chatCopyMessageTooltip ?? '复制内容',
                      copiedTooltip: l10n?.commonCopied ?? '已复制',
                      rewindKey: ValueKey('user_msg_rewind_${message.id}'),
                      rewindIcon: Icons.edit_outlined,
                      rewindIconSize: 16,
                      rewindTooltip:
                          l10n?.chatEditAndRewindTooltip ?? '编辑并撤回后续对话',
                      onRewind: onRewind != null
                          ? () => onRewind!(message.id)
                          : null,
                      forkKey: ValueKey('user_msg_fork_${message.id}'),
                      forkTooltip: l10n?.chatForkSessionTooltip ?? '从此分叉新会话',
                      onFork: onFork,
                      restAlpha: 0.68,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildUserImageThumb(BuildContext context, AgentMessageImage img) {
    final hasActionScope = ChatMediaActionScope.readOf(context) != null;
    final descriptor = ChatMediaDescriptor(
      mimeType: img.mimeType,
      filePath: img.filePath,
      fileName: img.fileName,
      mediaKind: img.mediaKind,
      sourceFilePath: img.sourceFilePath,
      loadBytes: img.loadBytes,
    );
    final canPlayVideo =
        hasActionScope &&
        descriptor.hasSourceFile &&
        (descriptor.isVideo || descriptor.isVideoStoryboard);
    void openLightbox() {
      final Future<void> Function()? saveCallback = hasActionScope
          ? () => triggerChatMediaSave(context, descriptor)
          : null;
      if (img.filePath != null && img.filePath!.isNotEmpty) {
        showImageLightboxLoader(
          context,
          bytes: img.cachedBytes,
          loader: img.loadBytes,
          onSave: saveCallback,
        );
      } else {
        showImageLightboxBytes(context, img.bytes, onSave: saveCallback);
      }
    }

    final thumb = ChatImageThumbnail(
      filePath: img.filePath,
      bytes: img.filePath == null ? img.bytes : null,
      size: 72,
      badgeLabel: img.isGif
          ? 'GIF'
          : ((img.isVideo || img.isVideoStoryboard) ? 'VIDEO' : null),
      onTap: canPlayVideo
          ? () => unawaited(triggerChatMediaPlayVideo(context, descriptor))
          : openLightbox,
    );

    if (!hasActionScope) return thumb;
    return AppContextMenuRegion(
      onShow: (pos) => showChatMediaContextMenu(
        context,
        position: pos,
        media: descriptor,
        onPreviewLightbox: openLightbox,
      ),
      child: thumb,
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
          index: mentionIndex,
        );
        final entry = seriesGroup == null
            ? findCharacterByMentionToken(
                rawToken,
                libraryEntries,
                index: mentionIndex,
              )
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

/// 预览聊天文本/代码附件内容的统一弹窗（用户消息历史与待发送附件条共用）
void showChatFilePreviewDialog(BuildContext context, AgentMessageFile file) {
  final colors = context.colors;
  final l10n = context.maybeL10n;
  unawaited(
    showAppModalDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => AppDialogScaffold(
        minimalChrome: true,
        title: file.name,
        subtitle:
            '${file.mimeType} · ${formatChatAttachmentSize(file.sizeBytes)}',
        width: 560,
        maxHeight: 520,
        body: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              file.content,
              style: TextStyle(
                fontSize: 12,
                fontFamily: AppTheme.monoFontFamily,
                fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                color: colors.textPrimary,
                height: 1.5,
              ),
            ),
          ),
        ),
        actions: [
          AppActionButton(
            label: l10n?.close ?? '关闭',
            variant: AppActionButtonVariant.outlined,
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    ),
  );
}
