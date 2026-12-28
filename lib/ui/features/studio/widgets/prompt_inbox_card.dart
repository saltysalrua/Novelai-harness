import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library/prompt_card_primitives.dart';

/// 词库待整理区瀑布流卡片：
/// 展示暂存图片（按真实比例无裁切）、主提示词摘要、角色提示词数量与快捷整理入口。
class PromptInboxCard extends StatelessWidget {
  static const int _previewDecodeMaxSide = 560;

  final PromptInboxItem item;
  final VoidCallback onInspect;
  final VoidCallback onOrganizeWithAgent;
  final VoidCallback onManualConvert;
  final VoidCallback onDelete;
  final bool loadImage;
  final bool compact;

  const PromptInboxCard({
    super.key,
    required this.item,
    required this.onInspect,
    required this.onOrganizeWithAgent,
    required this.onManualConvert,
    required this.onDelete,
    this.loadImage = true,
    this.compact = false,
  });

  void _copyToClipboard(BuildContext context) {
    final text = item.toCopyableText();
    if (text.isEmpty) return;
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    showAppToast(
      context,
      message: context.l10n.libraryInboxCopiedPrompt,
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  void _showContextMenu(BuildContext context, Offset position) {
    final l10n = context.l10n;
    showAppContextMenu(
      context,
      position: position,
      actions: [
        ContextMenuItem(
          icon: Icons.auto_awesome_outlined,
          label: l10n.libraryInboxAskAgentOne,
          onTap: onOrganizeWithAgent,
        ),
        ContextMenuItem(
          icon: Icons.library_add_outlined,
          label: l10n.libraryInboxManualConvert,
          onTap: onManualConvert,
        ),
        const ContextMenuDivider(),
        if (item.toCopyableText().isNotEmpty)
          ContextMenuItem(
            icon: Icons.copy_outlined,
            label: l10n.canvasActionCopyPrompt,
            onTap: () => _copyToClipboard(context),
          ),
        ContextMenuItem(
          icon: Icons.delete_outline,
          label: l10n.delete,
          isDestructive: true,
          onTap: onDelete,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final rawPath = item.imagePath?.trim();
    final hasImage = rawPath != null && rawPath.isNotEmpty;
    final timeText = DateFormat('MM-dd HH:mm').format(item.createdAt.toLocal());
    final fullText = item.toCopyableText();
    final summary = item.displaySummary;

    return AppCard(
      onTap: onInspect,
      onContextMenu: (pos) => _showContextMenu(context, pos),
      radius: compact ? AppRadius.md : AppRadius.lg,
      backgroundColor: compact
          ? colors.cardBackground
          : colors.elevatedBackground,
      borderWidth: 0,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasImage)
            PromptNaturalPreviewImage(
              path: rawPath,
              decodeMaxSide: _previewDecodeMaxSide,
              loadImage: loadImage,
            ),
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(AppSpacing.sm, 7, AppSpacing.sm, 7)
                : const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.smMd,
                    AppSpacing.smMd,
                    AppSpacing.smMd,
                  ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: compact ? 11 : 12,
                      color: colors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        timeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 10.5 : 11,
                          fontWeight: FontWeight.w500,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                    if (item.hasCharacters) ...[
                      const SizedBox(width: AppSpacing.xsSm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xsSm,
                          vertical: AppSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: colors.errorSurface,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          l10n.libraryInboxCharacterCount(
                            item.characterPrompts.length,
                          ),
                          style: TextStyle(
                            fontSize: compact ? 9.5 : 10,
                            fontWeight: FontWeight.w600,
                            color: colors.error,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (summary.isNotEmpty) ...[
                  SizedBox(height: compact ? 4 : 6),
                  AppTooltip(
                    triggerMode: TooltipTriggerMode.longPress,
                    message: fullText.isNotEmpty ? fullText : summary,
                    child: Text(
                      summary,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 10.5 : 11.5,
                        height: compact ? 1.32 : 1.38,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
                if (item.hasCharacters) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: compact
                          ? colors.elevatedBackground
                          : colors.cardBackground,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: context.flatFallbackBorder,
                      boxShadow: context.shadowControl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (
                          var i = 0;
                          i < item.characterPrompts.length && i < 2;
                          i++
                        ) ...[
                          if (i > 0) const SizedBox(height: 3),
                          Text(
                            '${item.characterPrompts[i].name.isNotEmpty ? item.characterPrompts[i].name : '#${i + 1}'}: '
                            '${item.characterPrompts[i].prompt}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: compact ? 10 : 10.5,
                              height: 1.3,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                        if (item.characterPrompts.length > 2) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            '+${item.characterPrompts.length - 2}',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                SizedBox(height: compact ? 6 : 8),
                Row(
                  children: [
                    Expanded(
                      child: PromptSoftActionPill(
                        icon: Icons.auto_awesome_outlined,
                        label: l10n.libraryInboxAskAgentOne,
                        backgroundColor: colors.primaryTint,
                        foregroundColor: colors.primary,
                        compact: compact,
                        onTap: onOrganizeWithAgent,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    AppIconButton(
                      icon: Icons.library_add_outlined,
                      tooltip: l10n.libraryInboxManualConvert,
                      size: compact ? 26 : 28,
                      iconSize: compact ? 13.5 : 14.5,
                      radius: AppRadius.sm,
                      iconColor: colors.textSecondary,
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onManualConvert,
                    ),
                    if (fullText.isNotEmpty) ...[
                      const SizedBox(width: AppSpacing.xxs),
                      AppIconButton(
                        icon: Icons.copy_outlined,
                        tooltip: l10n.canvasActionCopyPrompt,
                        size: compact ? 26 : 28,
                        iconSize: compact ? 13.5 : 14.5,
                        radius: AppRadius.sm,
                        iconColor: colors.textSecondary,
                        variant: AppIconButtonVariant.ghost,
                        onPressed: () => _copyToClipboard(context),
                      ),
                    ],
                    const SizedBox(width: AppSpacing.xxs),
                    AppIconButton(
                      icon: Icons.delete_outline,
                      tooltip: l10n.delete,
                      size: compact ? 26 : 28,
                      iconSize: compact ? 13.5 : 14.5,
                      radius: AppRadius.sm,
                      iconColor: colors.error.withValues(alpha: 0.85),
                      variant: AppIconButtonVariant.ghost,
                      onPressed: onDelete,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
