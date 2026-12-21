import 'package:flutter/material.dart';

import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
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
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final opt = options[index];
          final active = activeFilter == opt.filter;
          final isModel = opt.filter.kind == SessionFilterKind.model;

          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: disabled ? null : () => onSelectFilter(opt.filter),
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active
                      ? colors.primaryTint.withValues(alpha: 0.72)
                      : colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: active
                        ? colors.primary.withValues(alpha: 0.55)
                        : colors.borderSubtle,
                  ),
                ),
                alignment: Alignment.center,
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
                          fontFamily: isModel ? 'monospace' : null,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: active ? colors.primary : colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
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
              ),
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
          const SizedBox(width: 8),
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
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: busy ? null : onInvertSelection,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    l10n.sessionInvertSelection,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 2),
          AppIconButton(
            icon: Icons.delete_outline_rounded,
            size: 28,
            iconSize: 16,
            radius: AppRadius.pill,
            tooltip: l10n.sessionDeleteAction,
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
class SessionManageTogglePill extends StatefulWidget {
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
  State<SessionManageTogglePill> createState() =>
      _SessionManageTogglePillState();
}

class _SessionManageTogglePillState extends State<SessionManageTogglePill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fgColor = widget.selecting
        ? colors.primary
        : (_hovered ? colors.textPrimary : colors.textSecondary);
    final bgColor = widget.selecting
        ? colors.primaryTint.withValues(alpha: 0.55)
        : (_hovered
              ? colors.mutedBackground.withValues(alpha: 0.75)
              : colors.mutedBackground.withValues(alpha: 0.0));

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: widget.selecting
                  ? colors.primary.withValues(alpha: 0.45)
                  : (_hovered ? colors.borderDefault : colors.borderSubtle),
            ),
          ),
          alignment: Alignment.center,
          child: AppIconLabel(
            leading: widget.selecting
                ? null
                : Icon(Icons.checklist_rounded, size: 14, color: fgColor),
            label: widget.label,
            gap: 4,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}
