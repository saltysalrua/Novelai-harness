import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_models.dart';

/// 会话列表横向条件筛选胶囊条（纯参数驱动）
class SessionFilterChipsBar extends StatelessWidget {
  final List<SessionFilterOption> options;
  final SessionFilter activeFilter;
  final double horizontalPadding;
  final bool disabled;
  final ValueChanged<SessionFilter> onSelectFilter;

  const SessionFilterChipsBar({
    super.key,
    required this.options,
    required this.activeFilter,
    required this.horizontalPadding,
    required this.disabled,
    required this.onSelectFilter,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xsSm),
        itemBuilder: (context, index) {
          final opt = options[index];
          final active = activeFilter == opt.filter;
          final isModel = opt.filter.kind == SessionFilterKind.model;

          final pillRadius = BorderRadius.circular(AppRadius.pill);
          return AppTactileSurface(
            tier: AppTactileTier.button,
            enabled: !disabled,
            onTap: disabled ? null : () => onSelectFilter(opt.filter),
            borderRadius: pillRadius,
            focusBorderRadius: pillRadius,
            backgroundColor: active
                ? colors.primaryTint.withValues(alpha: 0.72)
                : colors.elevatedBackground,
            hoverColor: active
                ? colors.primaryTint.withValues(alpha: 0.85)
                : colors.mutedBackground.withValues(alpha: 0.8),
            borderColor: active
                ? colors.primary.withValues(alpha: 0.55)
                : colors.borderSubtle,
            hoverBorderColor: active
                ? colors.primary.withValues(alpha: 0.7)
                : colors.borderDefault,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
            alignment: Alignment.center,
            semanticButton: true,
            semanticSelected: active,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isModel ? 132 : 96),
                  child: Text(
                    opt.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isModel ? 11 : 11.5,
                      fontFamily: isModel ? AppTheme.monoFontFamily : null,
                      fontFamilyFallback: isModel
                          ? AppTheme.monoFontFamilyFallback
                          : null,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? colors.primary : colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  '${opt.count}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: active
                        ? colors.primary.withValues(alpha: 0.85)
                        : colors.textMuted,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 批量管理控制行（全选 / 已选计数 / 反选 / 删除，纯参数驱动）
class SessionBatchControlsRow extends StatelessWidget {
  final List<SessionInfo> filtered;
  final Set<String> selectedIds;
  final double checkboxSize;
  final bool busy;
  final ValueChanged<bool> onToggleSelectAll;
  final VoidCallback onInvertSelection;
  final VoidCallback onDeleteSelected;

  const SessionBatchControlsRow({
    super.key,
    required this.filtered,
    required this.selectedIds,
    required this.checkboxSize,
    required this.busy,
    required this.onToggleSelectAll,
    required this.onInvertSelection,
    required this.onDeleteSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final allSelected =
        filtered.isNotEmpty &&
        filtered.every((s) => selectedIds.contains(s.id));

    return SizedBox(
      height: 30,
      child: Row(
        children: [
          AppCheckbox(
            value: allSelected,
            size: checkboxSize,
            onChanged: busy || filtered.isEmpty ? null : onToggleSelectAll,
            semanticLabel: l10n.sessionSelectAll,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              l10n.sessionSelectedCount(selectedIds.length),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (filtered.isNotEmpty)
            AppTactileSurface(
              tier: AppTactileTier.button,
              enabled: !busy,
              onTap: busy ? null : onInvertSelection,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              focusBorderRadius: BorderRadius.circular(AppRadius.pill),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              semanticButton: true,
              child: Text(
                l10n.sessionInvertSelection,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                ),
              ),
            ),
          const SizedBox(width: AppSpacing.xxs),
          AppIconButton(
            icon: Icons.delete_outline_rounded,
            size: 28,
            iconSize: 16,
            radius: AppRadius.pill,
            tooltip: l10n.delete,
            iconColor: colors.error,
            variant: AppIconButtonVariant.ghost,
            onPressed: busy || selectedIds.isEmpty ? null : onDeleteSelected,
          ),
        ],
      ),
    );
  }
}

/// 桌面端搜索行右侧紧凑批量管理开关胶囊
class SessionManageTogglePill extends StatelessWidget {
  final bool selecting;
  final String label;
  final VoidCallback? onTap;

  const SessionManageTogglePill({
    super.key,
    required this.selecting,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.lg);

    return AppTactileSurface(
      tier: AppTactileTier.button,
      enabled: onTap != null,
      onTap: onTap,
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
      alignment: Alignment.center,
      borderRadius: radius,
      focusBorderRadius: radius,
      backgroundColor: selecting
          ? colors.primaryTint.withValues(alpha: 0.55)
          : colors.mutedBackground.withValues(alpha: 0.0),
      hoverColor: selecting
          ? colors.primaryTint.withValues(alpha: 0.55)
          : colors.mutedBackground.withValues(alpha: 0.75),
      borderColor: selecting
          ? colors.primary.withValues(alpha: 0.45)
          : colors.borderSubtle,
      hoverBorderColor: selecting
          ? colors.primary.withValues(alpha: 0.45)
          : colors.borderDefault,
      semanticButton: true,
      semanticSelected: selecting,
      builder: (context, hovered) {
        final fgColor = selecting
            ? colors.primary
            : (hovered ? colors.textPrimary : colors.textSecondary);
        return AppIconLabel(
          leading: selecting
              ? null
              : Icon(Icons.checklist_rounded, size: 14, color: fgColor),
          label: label,
          gap: 4,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: fgColor,
          ),
        );
      },
    );
  }
}
