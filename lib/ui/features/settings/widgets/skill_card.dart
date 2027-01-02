import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/harness_ui_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';

/// 预设配置与技能管理中的单个 Skill 卡片 (复用于 [AppSelectableItemCard])
class SkillCard extends StatelessWidget {
  final Skill skill;
  final bool isEnabled;
  final bool isPinned;
  final bool showToggleCheckbox;
  final bool isOverridden;
  final bool hideActions;
  final ValueChanged<bool>? onToggle;
  final ValueChanged<bool>? onTogglePin;
  final ValueChanged<Skill> onEdit;
  final ValueChanged<Skill>? onExport;
  final VoidCallback? onDelete;
  final VoidCallback? onResetDefault;
  final double? width;

  const SkillCard({
    super.key,
    required this.skill,
    required this.isEnabled,
    this.isPinned = false,
    this.showToggleCheckbox = true,
    this.isOverridden = false,
    this.hideActions = false,
    this.onToggle,
    this.onTogglePin,
    required this.onEdit,
    this.onExport,
    this.onDelete,
    this.onResetDefault,
    this.width = 270,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final VoidCallback? cardTap = showToggleCheckbox
        ? (onToggle == null ? null : () => onToggle!(!isEnabled))
        : () => onEdit(skill);
    final showSubtitle = skill.name.trim() != skill.id.trim();

    final trimmedCategory = skill.category.trim();
    final metaItems = <Widget>[
      if (skill.isBuiltin)
        Text(
          isOverridden ? l10n.skillBadgeModified : l10n.settingsBadgeBuiltin,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isOverridden ? FontWeight.w600 : FontWeight.w500,
            color: isOverridden ? colors.primary : colors.textMuted,
          ),
        ),
      if (trimmedCategory.isNotEmpty)
        AppIconLabel(
          leading: Icon(Icons.folder_outlined, size: 12, color: colors.primary),
          label: trimmedCategory,
          gap: AppSpacing.xxs,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: colors.primary,
          ),
        ),
      if (skill.resourcePaths.isNotEmpty)
        AppIconLabel(
          leading: Icon(
            Icons.folder_zip_outlined,
            size: 12,
            color: colors.textMuted,
          ),
          label: l10n.skillPackageFiles(skill.resourcePaths.length),
          gap: AppSpacing.xxs,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: colors.textMuted,
          ),
        ),
    ];

    final badges = <Widget>[
      for (var i = 0; i < metaItems.length; i++) ...[
        if (i > 0)
          Text('·', style: TextStyle(fontSize: 11, color: colors.textMuted)),
        metaItems[i],
      ],
    ];

    final actions = hideActions
        ? const <Widget>[]
        : <Widget>[
            if (showToggleCheckbox &&
                isEnabled &&
                !skill.disableModelInvocation &&
                onTogglePin != null)
              AppIconButton(
                icon: isPinned
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                size: 30,
                iconSize: 16,
                variant: isPinned
                    ? AppIconButtonVariant.tonal
                    : AppIconButtonVariant.ghost,
                tooltip: isPinned
                    ? l10n.skillTooltipUnpinPrefix
                    : l10n.skillTooltipPinPrefix,
                onPressed: () => onTogglePin!(!isPinned),
              ),
            if (skill.isBuiltin && isOverridden && onResetDefault != null)
              AppIconButton(
                icon: Icons.restart_alt_rounded,
                size: 30,
                iconSize: 16,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.skillResetDefault,
                onPressed: onResetDefault,
              ),
            if (onExport != null)
              AppIconButton(
                icon: Icons.download_rounded,
                size: 30,
                iconSize: 16,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.skillTooltipExport,
                onPressed: () => onExport!(skill),
              ),
            AppIconButton(
              icon: Icons.edit_outlined,
              size: 30,
              iconSize: 16,
              variant: AppIconButtonVariant.ghost,
              tooltip: l10n.skillTooltipEdit,
              onPressed: () => onEdit(skill),
            ),
            if (onDelete != null && !skill.isBuiltin)
              AppIconButton(
                icon: Icons.delete_outline_rounded,
                size: 30,
                iconSize: 16,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.skillTooltipDelete,
                onPressed: onDelete,
              ),
          ];

    return AppSelectableItemCard(
      title: skill.name,
      subtitle: showSubtitle ? skill.id : '',
      description: skill.description.isNotEmpty
          ? skill.description
          : l10n.skillNoDescription,
      isSelected: isEnabled,
      showCheckbox: showToggleCheckbox,
      onTap: cardTap,
      width: width,
      footerLeading: badges,
      footerTrailing: actions,
    );
  }
}
