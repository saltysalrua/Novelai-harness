import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_card.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/features/studio/widgets/prompt_library/prompt_card_primitives.dart';

/// 词库词组合瀑布流卡片：
/// - 图片按原始比例完整呈现 (`BoxFit.contain` + 真实宽高比)，零裁切、零留白边框
/// - 无预览图时自动收起为紧凑文本卡，不占空块
/// - 全卡无内部分隔线、无描边按钮堆砌
class PromptComboCard extends StatelessWidget {
  static const int _previewDecodeMaxSide = 560;

  final PromptComboEntry combo;
  final List<PromptComboEntry> linkedEntries;
  final ValueChanged<PromptComboEntry>? onTapLinkedEntry;
  final VoidCallback? onTapSeries;
  final VoidCallback? onAssignSeries;
  final void Function(bool replace, bool asCharacter) onApply;
  final void Function(bool replace)? onApplyStyle;
  final VoidCallback? onSelectiveApply;
  final VoidCallback? onAddCharacterSelective;
  final VoidCallback? onApplyPreciseRefsOnly;
  final VoidCallback? onApplyVibesOnly;
  final VoidCallback? onSendToAgent;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// 是否挂载图片解码 (瀑布流视口惰性裁剪用，默认为 true)
  final bool loadImage;

  /// 窄屏/多列高密度模式：缩减内边距与字号，将操作区拆分为「应用」与「分类+工具」两行以避免按钮挤压截断。
  final bool compact;

  const PromptComboCard({
    super.key,
    required this.combo,
    this.linkedEntries = const [],
    this.onTapLinkedEntry,
    this.onTapSeries,
    this.onAssignSeries,
    required this.onApply,
    this.onApplyStyle,
    this.onSelectiveApply,
    this.onAddCharacterSelective,
    this.onApplyPreciseRefsOnly,
    this.onApplyVibesOnly,
    this.onSendToAgent,
    required this.onEdit,
    required this.onDelete,
    this.loadImage = true,
    this.compact = false,
  });

  void _copyToClipboard(BuildContext context) {
    final String text;
    if (combo.isStyle) {
      final parts = <String>[
        if (combo.prefixPrompt.trim().isNotEmpty)
          'Prefix: ${combo.prefixPrompt.trim()}',
        if (combo.suffixPrompt.trim().isNotEmpty)
          'Suffix: ${combo.suffixPrompt.trim()}',
        if (combo.prompt.trim().isNotEmpty) 'Prompt: ${combo.prompt.trim()}',
        if (combo.negativePrompt.trim().isNotEmpty)
          'Negative: ${combo.negativePrompt.trim()}',
      ];
      text = parts.join('\n');
    } else if (combo.isCharacter && combo.negativePrompt.isNotEmpty) {
      text = 'Prompt: ${combo.prompt}\nNegative: ${combo.negativePrompt}';
    } else {
      text = combo.prompt;
    }
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    showAppToast(
      context,
      message: context.l10n.libraryCardCopiedPrompt(combo.title),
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
        if (combo.hasReferenceGuides && onSelectiveApply != null) ...[
          ContextMenuItem(
            icon: Icons.checklist_rounded,
            label: l10n.libraryMenuSelectiveApply,
            onTap: onSelectiveApply!,
          ),
          if (combo.hasPreciseReferences && onApplyPreciseRefsOnly != null)
            ContextMenuItem(
              icon: Icons.style_outlined,
              label: l10n.libraryMenuApplyPreciseRefsOnly,
              onTap: onApplyPreciseRefsOnly!,
            ),
          if (combo.hasVibeReferences && onApplyVibesOnly != null)
            ContextMenuItem(
              icon: Icons.auto_awesome_motion_outlined,
              label: l10n.libraryMenuApplyVibesOnly,
              onTap: onApplyVibesOnly!,
            ),
          const ContextMenuDivider(),
        ],
        if (combo.isStyle && combo.hasPromptText) ...[
          ContextMenuItem(
            icon: Icons.palette_outlined,
            label: l10n.libraryMenuApplyStyleReplace,
            onTap: () => onApplyStyle != null
                ? onApplyStyle!(true)
                : onApply(true, false),
          ),
          ContextMenuItem(
            icon: Icons.add_outlined,
            label: l10n.libraryMenuApplyStyleAppend,
            onTap: () => onApplyStyle != null
                ? onApplyStyle!(false)
                : onApply(false, false),
          ),
          ContextMenuItem(
            icon: Icons.playlist_add_outlined,
            label: l10n.libraryMenuAppendToPrompt,
            onTap: () => onApply(false, false),
          ),
        ] else if (combo.hasPromptText) ...[
          ContextMenuItem(
            icon: Icons.add_outlined,
            label: l10n.libraryMenuAppendToPrompt,
            onTap: () => onApply(false, false),
          ),
          ContextMenuItem(
            icon: Icons.swap_horiz_outlined,
            label: l10n.libraryMenuReplacePrompt,
            onTap: () => onApply(true, false),
          ),
          if (combo.isCharacter)
            ContextMenuItem(
              icon: Icons.person_add_alt_1_outlined,
              label: l10n.libraryMenuAddAsCharacter,
              onTap: () => onApply(false, true),
            ),
        ],
        if (onSendToAgent != null)
          ContextMenuItem(
            icon: Icons.chat_bubble_outline_rounded,
            label: l10n.libraryMenuSendToAgent,
            onTap: onSendToAgent!,
          ),
        if (onAssignSeries != null)
          ContextMenuItem(
            icon: Icons.layers_outlined,
            label: l10n.libraryMenuAssignSeries,
            onTap: onAssignSeries!,
          ),
        const ContextMenuDivider(),
        ContextMenuItem(
          icon: Icons.copy_outlined,
          label: l10n.canvasActionCopyPrompt,
          onTap: () => _copyToClipboard(context),
        ),
        ContextMenuItem(
          icon: Icons.edit_outlined,
          label: l10n.libraryMenuEdit,
          onTap: onEdit,
        ),
        ContextMenuItem(
          icon: Icons.delete_outline,
          label: l10n.delete,
          onTap: onDelete,
        ),
      ],
    );
  }

  Widget _buildTitle(BuildContext context) {
    final colors = context.colors;
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: combo.title,
      child: Text(
        combo.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 12.5 : 13.5,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        ),
      ),
    );
  }

  Widget _buildPromptSnippet(
    BuildContext context, {
    required bool hasNegative,
  }) {
    final colors = context.colors;
    final summary = combo.displayPromptSummary;
    final tooltipText = !combo.isStyle && hasNegative
        ? '$summary\nUC: ${combo.negativePrompt}'
        : summary;
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: tooltipText,
      child: Text(
        summary,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? 10.5 : 11.5,
          height: compact ? 1.32 : 1.38,
          color: colors.textMuted,
        ),
      ),
    );
  }

  Widget _buildApplyPills(BuildContext context, {required bool isChar}) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasRefs = combo.hasReferenceGuides;

    if (!combo.hasPromptText && hasRefs) {
      return Row(
        children: [
          Flexible(
            child: PromptSoftActionPill(
              icon: Icons.style_outlined,
              label: l10n.libraryCardApplyReference,
              backgroundColor: colors.primaryTint,
              foregroundColor: colors.primary,
              compact: compact,
              onTap: () => onSelectiveApply?.call(),
            ),
          ),
          if (onSendToAgent != null) ...[
            const SizedBox(width: AppSpacing.xs),
            PromptSoftActionPill(
              icon: Icons.chat_bubble_outline_rounded,
              tooltip: l10n.libraryMenuSendToAgent,
              backgroundColor: colors.primaryTint,
              foregroundColor: colors.primary,
              onTap: onSendToAgent!,
            ),
          ],
        ],
      );
    }

    if (combo.isStyle) {
      return Row(
        children: [
          Flexible(
            child: PromptSoftActionPill(
              icon: hasRefs ? Icons.checklist_rounded : Icons.palette_outlined,
              label: l10n.libraryCardApplyStyle,
              backgroundColor: colors.primaryTint,
              foregroundColor: colors.primary,
              compact: compact,
              onTap: () {
                if (hasRefs && onSelectiveApply != null) {
                  onSelectiveApply!();
                } else if (onApplyStyle != null) {
                  onApplyStyle!(true);
                } else {
                  onApply(false, false);
                }
              },
            ),
          ),
          if (onSendToAgent != null) ...[
            const SizedBox(width: AppSpacing.xs),
            PromptSoftActionPill(
              icon: Icons.chat_bubble_outline_rounded,
              tooltip: l10n.libraryMenuSendToAgent,
              backgroundColor: colors.primaryTint,
              foregroundColor: colors.primary,
              onTap: onSendToAgent!,
            ),
          ],
        ],
      );
    }

    return Row(
      children: [
        Flexible(
          flex: 3,
          child: PromptSoftActionPill(
            icon: hasRefs ? Icons.checklist_rounded : Icons.bolt_outlined,
            label: l10n.libraryCardApply,
            backgroundColor: colors.primaryTint,
            foregroundColor: colors.primary,
            compact: compact,
            onTap: () {
              if (hasRefs && onSelectiveApply != null) {
                onSelectiveApply!();
              } else {
                onApply(false, false);
              }
            },
          ),
        ),
        if (isChar) ...[
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            flex: 2,
            child: PromptSoftActionPill(
              icon: Icons.person_add_alt_1_outlined,
              label: l10n.libraryCardAddCharacter,
              tooltip: l10n.libraryCardAddAsCharacterTooltip,
              backgroundColor: colors.errorSurface,
              foregroundColor: colors.error,
              compact: compact,
              onTap: () {
                if (hasRefs && onAddCharacterSelective != null) {
                  onAddCharacterSelective!();
                } else {
                  onApply(false, true);
                }
              },
            ),
          ),
        ],
        if (onSendToAgent != null) ...[
          const SizedBox(width: AppSpacing.xs),
          PromptSoftActionPill(
            icon: Icons.chat_bubble_outline_rounded,
            tooltip: l10n.libraryMenuSendToAgent,
            backgroundColor: colors.primaryTint,
            foregroundColor: colors.primary,
            onTap: onSendToAgent!,
          ),
        ],
      ],
    );
  }

  Widget _buildReferenceBadges(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        if (combo.hasSeries)
          AppTactileSurface(
            tier: AppTactileTier.button,
            enabled: onTapSeries != null,
            onTap: onTapSeries,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            hoverColor: Colors.transparent,
            semanticButton: onTapSeries != null,
            child: PromptQuietBadge(
              icon: Icons.layers_outlined,
              label: combo.series.trim(),
              backgroundColor: colors.primaryTint,
              foregroundColor: colors.primary,
              compact: compact,
            ),
          ),
        if (combo.hasCharacterPrompts)
          PromptQuietBadge(
            icon: Icons.people_outline_rounded,
            label: l10n.libraryCardCharacterPromptBadge(
              combo.characterPrompts.length,
            ),
            backgroundColor: colors.errorSurface,
            foregroundColor: colors.error,
            compact: compact,
          ),
        if (combo.hasPreciseReferences)
          PromptQuietBadge(
            icon: Icons.style_outlined,
            label: l10n.libraryCardPreciseRefBadge(
              combo.preciseReferences.length,
            ),
            backgroundColor: colors.primaryTint.withValues(alpha: 0.7),
            foregroundColor: colors.primary,
            compact: compact,
          ),
        if (combo.hasVibeReferences)
          PromptQuietBadge(
            icon: Icons.auto_awesome_motion_outlined,
            label: l10n.libraryCardVibeBadge(combo.vibeReferences.length),
            backgroundColor: colors.mutedBackground,
            foregroundColor: colors.textSecondary,
            compact: compact,
          ),
        for (final linked in linkedEntries.take(3))
          AppTactileSurface(
            tier: AppTactileTier.button,
            enabled: onTapLinkedEntry != null,
            onTap: onTapLinkedEntry != null
                ? () => onTapLinkedEntry!(linked)
                : null,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            hoverColor: Colors.transparent,
            semanticButton: onTapLinkedEntry != null,
            child: PromptQuietBadge(
              icon: Icons.link_rounded,
              label: linked.title,
              backgroundColor: linked.isCharacter
                  ? colors.errorSurface.withValues(alpha: 0.75)
                  : colors.mutedBackground,
              foregroundColor: linked.isCharacter
                  ? colors.error
                  : colors.textSecondary,
              compact: compact,
            ),
          ),
        if (linkedEntries.length > 3)
          PromptQuietBadge(
            icon: Icons.more_horiz_rounded,
            label: '+${linkedEntries.length - 3}',
            backgroundColor: colors.mutedBackground,
            foregroundColor: colors.textMuted,
            compact: compact,
          ),
      ],
    );
  }

  List<Widget> _buildUtilityActions(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final btnSize = compact ? 26.0 : 28.0;
    final iconSize = compact ? 13.5 : 14.5;
    return [
      PromptCopyIconButton(
        tooltip: l10n.canvasActionCopyPrompt,
        size: btnSize,
        iconSize: iconSize,
        onCopy: () => _copyToClipboard(context),
      ),
      const SizedBox(width: AppSpacing.xxs),
      AppIconButton(
        icon: Icons.edit_outlined,
        tooltip: l10n.libraryMenuEdit,
        size: btnSize,
        iconSize: iconSize,
        radius: AppRadius.sm,
        iconColor: colors.textSecondary,
        variant: AppIconButtonVariant.ghost,
        onPressed: onEdit,
      ),
      const SizedBox(width: AppSpacing.xs),
      AppIconButton(
        icon: Icons.delete_outline,
        tooltip: l10n.delete,
        size: btnSize,
        iconSize: iconSize,
        radius: AppRadius.sm,
        iconColor: colors.error.withValues(alpha: 0.85),
        variant: AppIconButtonVariant.ghost,
        onPressed: onDelete,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isChar = combo.isCharacter;
    final hasNegative = isChar && combo.negativePrompt.trim().isNotEmpty;
    final rawPath = combo.previewImagePath?.trim();
    final hasPreviewPath = rawPath != null && rawPath.isNotEmpty;
    final categoryLabel = _QuietCategoryLabel(
      label: comboCategoryLabelOf(l10n, combo.category),
      isCharacter: isChar,
      compact: compact,
    );

    return AppCard(
      onTap: onEdit,
      onContextMenu: (position) => _showContextMenu(context, position),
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
          if (hasPreviewPath)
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
                if (compact)
                  _buildTitle(context)
                else
                  Row(
                    children: [
                      Expanded(child: _buildTitle(context)),
                      const SizedBox(width: AppSpacing.sm),
                      categoryLabel,
                    ],
                  ),
                SizedBox(height: compact ? 2 : 3),

                // 提示词摘要 (两行更清晰，悬停看完整)
                _buildPromptSnippet(context, hasNegative: hasNegative),
                if (combo.hasSeries ||
                    combo.hasReferenceGuides ||
                    combo.hasCharacterPrompts ||
                    linkedEntries.isNotEmpty) ...[
                  SizedBox(height: compact ? 4 : 6),
                  _buildReferenceBadges(context),
                ],
                SizedBox(height: compact ? 6 : 8),

                // 底部无边框操作区：紧凑或列宽不足以容纳角色多按钮时自动拆为两行，避免挤压截断
                LayoutBuilder(
                  builder: (context, box) {
                    final splitActionRows =
                        compact ||
                        (isChar && box.maxWidth < 310) ||
                        (!isChar && box.maxWidth < 210);
                    if (splitActionRows) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildApplyPills(context, isChar: isChar),
                          const SizedBox(height: AppSpacing.xsSm),
                          Row(
                            children: [
                              Expanded(
                                child: compact
                                    ? Align(
                                        alignment: Alignment.centerLeft,
                                        child: categoryLabel,
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              ..._buildUtilityActions(context),
                            ],
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(
                          child: _buildApplyPills(context, isChar: isChar),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        ..._buildUtilityActions(context),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 极简无框分类文字标识 (仅以小圆点 + 文字呈现，不套外框)
class _QuietCategoryLabel extends StatelessWidget {
  final String label;
  final bool isCharacter;
  final bool compact;

  const _QuietCategoryLabel({
    required this.label,
    required this.isCharacter,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = isCharacter ? colors.error : colors.textMuted;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 74),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 4.5 : 5,
            height: compact ? 4.5 : 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 10.5 : 11,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
