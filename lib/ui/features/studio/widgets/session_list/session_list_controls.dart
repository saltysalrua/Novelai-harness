import 'dart:async';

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
import 'package:novelai_harness/ui/core/widgets/app_tooltip.dart';
import 'package:novelai_harness/ui/core/widgets/overlay_anchor.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_models.dart';

/// 单行工具栏中的紧凑筛选触发按钮：
/// - 默认未筛选时仅呈现轻盈图标钮，不占搜索框空间；
/// - 选中具体筛选条件时自动显露当前标签并着色提示；
/// - 点按弹出锚定浮层菜单，一列直选空会话 / 时间段 / 模型。
class SessionFilterButton extends StatelessWidget {
  final List<SessionFilterOption> options;
  final SessionFilter activeFilter;
  final double height;
  final bool disabled;
  final ValueChanged<SessionFilter> onSelectFilter;

  const SessionFilterButton({
    super.key,
    required this.options,
    required this.activeFilter,
    required this.height,
    required this.disabled,
    required this.onSelectFilter,
  });

  SessionFilterOption? _resolveActiveOption() {
    for (final opt in options) {
      if (opt.filter == activeFilter) return opt;
    }
    return null;
  }

  Future<void> _openMenu(BuildContext context) async {
    final selected = await showAnchoredPopover<SessionFilter>(
      context: context,
      preferAbove: false,
      alignRight: true,
      minWidth: 196,
      maxWidth: 264,
      maxHeight: 340,
      builder: (popoverContext) => _SessionFilterPopover(
        options: options,
        activeFilter: activeFilter,
        onSelect: (filter) => Navigator.of(popoverContext).pop(filter),
      ),
    );
    if (selected != null && selected != activeFilter) {
      onSelectFilter(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isFiltered = activeFilter.kind != SessionFilterKind.all;
    final activeOption = isFiltered ? _resolveActiveOption() : null;
    final radius = BorderRadius.circular(AppRadius.pill);

    return AppTooltip(
      message: l10n.sessionFilterTooltip,
      child: Builder(
        builder: (btnContext) => AppTactileSurface(
          key: const ValueKey('session_filter_button'),
          tier: AppTactileTier.button,
          enabled: !disabled,
          onTap: disabled ? null : () => unawaited(_openMenu(btnContext)),
          height: height,
          padding: isFiltered
              ? AppPillMetrics.padding(
                  height: height,
                  normalHorizontal: AppSpacing.sm,
                  leadingIconSize: 15.0,
                )
              : EdgeInsets.zero,
          borderRadius: radius,
          focusBorderRadius: radius,
          backgroundColor: isFiltered
              ? colors.primaryTint.withValues(alpha: AppOpacity.mutedSoft)
              : colors.mutedBackground,
          hoverColor: isFiltered
              ? colors.primaryTint.withValues(
                  alpha: AppOpacity.mutedHoverStrong,
                )
              : colors.borderDefault,
          borderColor: isFiltered
              ? colors.primary.withValues(alpha: AppOpacity.borderActive)
              : null,
          alignment: Alignment.center,
          semanticLabel: l10n.sessionFilterTooltip,
          semanticButton: true,
          semanticSelected: isFiltered,
          child: isFiltered && activeOption != null
              ? AppIconLabel(
                  gap: AppSpacing.xs,
                  leading: Icon(
                    Icons.tune_rounded,
                    size: 15,
                    color: colors.primary,
                  ),
                  label: activeOption.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                  labelWidget: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 84),
                    child: Text(
                      activeOption.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ),
                )
              : SizedBox(
                  width: height,
                  height: height,
                  child: Center(
                    child: Icon(
                      Icons.tune_rounded,
                      size: 17,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _SessionFilterPopover extends StatelessWidget {
  final List<SessionFilterOption> options;
  final SessionFilter activeFilter;
  final ValueChanged<SessionFilter> onSelect;

  const _SessionFilterPopover({
    required this.options,
    required this.activeFilter,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final generalOptions = <SessionFilterOption>[];
    final modelOptions = <SessionFilterOption>[];
    for (final opt in options) {
      if (opt.filter.kind == SessionFilterKind.model) {
        modelOptions.add(opt);
      } else {
        generalOptions.add(opt);
      }
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final opt in generalOptions)
            _SessionFilterOptionTile(
              option: opt,
              selected: opt.filter == activeFilter,
              isModel: false,
              onTap: () => onSelect(opt.filter),
            ),
          if (generalOptions.isNotEmpty && modelOptions.isNotEmpty)
            Divider(height: AppSpacing.sm, color: colors.borderSubtle),
          for (final opt in modelOptions)
            _SessionFilterOptionTile(
              option: opt,
              selected: opt.filter == activeFilter,
              isModel: true,
              onTap: () => onSelect(opt.filter),
            ),
        ],
      ),
    );
  }
}

class _SessionFilterOptionTile extends StatelessWidget {
  final SessionFilterOption option;
  final bool selected;
  final bool isModel;
  final VoidCallback onTap;

  const _SessionFilterOptionTile({
    required this.option,
    required this.selected,
    required this.isModel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);

    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      backgroundColor: selected
          ? colors.primaryTint.withValues(alpha: AppOpacity.disabled)
          : null,
      hoverColor: selected
          ? colors.primaryTint.withValues(alpha: AppOpacity.mutedSoft)
          : colors.mutedBackground.withValues(
              alpha: AppOpacity.mutedHoverStrong,
            ),
      semanticButton: true,
      semanticSelected: selected,
      child: Row(
        children: [
          Expanded(
            child: Text(
              option.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: isModel ? 11.5 : 12.5,
                fontFamily: isModel ? AppTheme.monoFontFamily : null,
                fontFamilyFallback: isModel
                    ? AppTheme.monoFontFamilyFallback
                    : null,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.primary : colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            '${option.count}',
            style: TextStyle(
              fontSize: 11,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: selected ? colors.primary : colors.textMuted,
            ),
          ),
          if (selected) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.check_rounded, size: 14, color: colors.primary),
          ],
        ],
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
              padding: AppPillMetrics.paddingForContent(
                fontSize: 11.5,
                vertical: AppSpacing.xs,
                normalHorizontal: AppSpacing.xsSm,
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
          const SizedBox(width: AppSpacing.xs),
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

/// 单行工具栏右侧的紧凑批量管理图标按钮（与筛选按钮视觉完全对称）
class SessionManageToggleButton extends StatelessWidget {
  final bool selecting;
  final double size;
  final String tooltip;
  final VoidCallback? onTap;

  const SessionManageToggleButton({
    super.key,
    required this.selecting,
    required this.size,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.pill);

    return AppTooltip(
      message: tooltip,
      child: AppTactileSurface(
        key: const ValueKey('session_manage_toggle'),
        tier: AppTactileTier.button,
        enabled: onTap != null,
        onTap: onTap,
        width: size,
        height: size,
        borderRadius: radius,
        focusBorderRadius: radius,
        backgroundColor: selecting
            ? colors.primaryTint.withValues(alpha: AppOpacity.mutedSoft)
            : colors.mutedBackground,
        hoverColor: selecting
            ? colors.primaryTint.withValues(alpha: AppOpacity.mutedHoverStrong)
            : colors.borderDefault,
        borderColor: selecting
            ? colors.primary.withValues(alpha: AppOpacity.borderActive)
            : null,
        alignment: Alignment.center,
        semanticLabel: tooltip,
        semanticButton: true,
        semanticSelected: selecting,
        child: Icon(
          selecting ? Icons.close_rounded : Icons.checklist_rounded,
          size: 17,
          color: selecting ? colors.primary : colors.textSecondary,
        ),
      ),
    );
  }
}
