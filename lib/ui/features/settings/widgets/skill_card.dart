import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/skills/skills.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_form_chrome.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';

/// 预设配置与技能管理中的单个 Skill 卡片 (复用于 [AppSelectableItemCard])
class SkillCard extends StatelessWidget {
  final Skill skill;
  final bool isEnabled;
  final bool isPinned;
  final bool showToggleCheckbox;
  final bool isOverridden;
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

    final badges = <Widget>[
      if (skill.isBuiltin)
        AppBadge(
          label: isOverridden
              ? l10n.skillBadgeModified
              : l10n.settingsBadgeBuiltin,
          variant: isOverridden
              ? AppBadgeVariant.primary
              : AppBadgeVariant.neutral,
          fontSize: 10.5,
          animate: false,
        ),
      if (showToggleCheckbox && isEnabled && isPinned)
        AppBadge(
          label: l10n.skillBadgePinned,
          variant: AppBadgeVariant.primary,
          fontSize: 10.5,
          animate: false,
        ),
      if (skill.resourcePaths.isNotEmpty)
        AppBadge(
          icon: Icons.folder_zip_outlined,
          label: l10n.skillPackageFiles(skill.resourcePaths.length),
          variant: AppBadgeVariant.neutral,
          fontSize: 10.5,
          iconSize: 11.5,
          animate: false,
        ),
    ];

    final actions = <Widget>[
      if (showToggleCheckbox &&
          isEnabled &&
          !skill.disableModelInvocation &&
          onTogglePin != null)
        AppIconButton(
          icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
          size: 30,
          iconSize: 16,
          variant: isPinned
              ? AppIconButtonVariant.tonal
              : AppIconButtonVariant.ghost,
          backgroundColor: isPinned ? colors.primaryTint : null,
          iconColor: isPinned ? colors.primary : null,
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
