import 'package:flutter/material.dart';
import 'package:novelai_harness/core/harness/tools/agent_tool.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/features/settings/widgets/settings_shared.dart';

/// 预设配置中的单个 Tool 小卡片 (复用于 [SettingsSelectableItemCard])
class ToolCard extends StatelessWidget {
  final AgentTool tool;
  final bool isEnabled;
  final ValueChanged<bool>? onToggle;
  final ValueChanged<AgentTool> onInspectSchema;
  final ValueChanged<CustomAgentTool>? onEditCustomTool;
  final VoidCallback? onDelete;
  final double? width;

  const ToolCard({
    super.key,
    required this.tool,
    required this.isEnabled,
    this.onToggle,
    required this.onInspectSchema,
    this.onEditCustomTool,
    this.onDelete,
    this.width = 270,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isCustom = tool is CustomAgentTool;

    return SettingsSelectableItemCard(
      title: tool.label,
      subtitle: tool.name,
      description: tool.description.isNotEmpty
          ? tool.description
          : l10n.toolNoDescription,
      descriptionLineHeight: 1.3,
      isSelected: isEnabled,
      onTap: onToggle == null ? null : () => onToggle!(!isEnabled),
      width: width,
      headerTrailing: [
        AppBadge(
          label: tool.isBuiltin
              ? l10n.settingsBadgeBuiltin
              : l10n.settingsBadgeCustom,
          variant: tool.isBuiltin
              ? AppBadgeVariant.neutral
              : AppBadgeVariant.success,
          fontSize: 10,
        ),
        const SizedBox(width: AppSpacing.xs),
        AppIconButton(
          icon: isCustom ? Icons.edit_outlined : Icons.code_rounded,
          variant: AppIconButtonVariant.ghost,
          size: 26,
          iconSize: 14,
          tooltip: isCustom
              ? l10n.toolTooltipEdit
              : l10n.toolTooltipInspectSchema,
          onPressed: () {
            if (tool is CustomAgentTool && onEditCustomTool != null) {
              onEditCustomTool!(tool as CustomAgentTool);
            } else {
              onInspectSchema(tool);
            }
          },
        ),
        if (onDelete != null && !tool.isBuiltin)
          AppIconButton(
            icon: Icons.close_rounded,
            variant: AppIconButtonVariant.ghost,
            size: 26,
            iconSize: 14,
            tooltip: l10n.toolTooltipDelete,
            onPressed: onDelete,
          ),
      ],
    );
  }
}
