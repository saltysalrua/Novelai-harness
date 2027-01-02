import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_models.dart';

typedef SessionContextMenuCallback = void Function(
  BuildContext anchorContext,
  Offset position,
);

/// 极简会话项：仅保留用户关心的三要素（标题 / 摘要 / 时间），风格对齐新版回溯列表
class SessionTileCard extends StatelessWidget {
  final SessionInfo session;
  final bool compact;
  final bool isCurrent;
  final bool selecting;
  final bool isSelectedInBatch;
  final bool busy;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onToggleSelect;
  final SessionContextMenuCallback? onShowContextMenu;

  const SessionTileCard({
    super.key,
    required this.session,
    required this.compact,
    required this.isCurrent,
    required this.selecting,
    required this.isSelectedInBatch,
    required this.busy,
    required this.onTap,
    this.onLongPress,
    this.onToggleSelect,
    this.onShowContextMenu,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final preview = session.preview.trim();
    final showPreview = !isRedundantSessionPreview(session.title, preview);

    return SessionTileSurface(
      compact: compact,
      isCurrent: isCurrent,
      isBatchSelected: isSelectedInBatch,
      onContextMenu: onShowContextMenu == null
          ? null
          : (pos) => onShowContextMenu!(context, pos),
      onLongPress: onLongPress,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (selecting)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: AppCheckbox(
                    value: isSelectedInBatch,
                    size: compact ? 18.0 : 16.0,
                    onChanged: busy || onToggleSelect == null
                        ? null
                        : (_) => onToggleSelect!(),
                    semanticLabel: session.title,
                  ),
                ),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        session.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 13.5 : 12.5,
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: colors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: AppSpacing.xs),
                      AppBadge.pill(
                        label: l10n.sessionCurrentBadge,
                        variant: AppBadgeVariant.primary,
                        fontSize: 10,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                formatSessionDateTime(session.lastModified, l10n),
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
              if (!selecting) ...[
                const SizedBox(width: AppSpacing.xs),
                Builder(
                  builder: (btnCtx) => AppIconButton(
                    icon: Icons.more_horiz_rounded,
                    tooltip: l10n.sessionMoreActions,
                    size: compact ? 28 : 22,
                    iconSize: compact ? 16 : 14,
                    radius: AppRadius.pill,
                    iconColor: colors.textMuted,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: busy || onShowContextMenu == null
                        ? null
                        : () {
                            final box = btnCtx.findRenderObject() as RenderBox?;
                            if (box == null) return;
                            final pos = box.localToGlobal(
                              Offset(box.size.width, box.size.height),
                            );
                            onShowContextMenu!(btnCtx, pos);
                          },
                  ),
                ),
              ],
            ],
          ),
          if (showPreview) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 12 : 11.5,
                color: colors.textMuted,
                height: 1.38,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 极简会话行表面：常态无外框融入底面，悬停轻柔着色，当前/选中态柔和主色高亮
class SessionTileSurface extends StatelessWidget {
  final bool compact;
  final bool isCurrent;
  final bool isBatchSelected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<Offset>? onContextMenu;
  final Widget child;

  const SessionTileSurface({
    super.key,
    required this.compact,
    required this.isCurrent,
    required this.isBatchSelected,
    required this.onTap,
    this.onLongPress,
    this.onContextMenu,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highlighted = isCurrent || isBatchSelected;
    final radius = BorderRadius.circular(compact ? AppRadius.lg : AppRadius.md);

    return AppContextMenuRegion(
      onShow: onContextMenu,
      child: AppTactileSurface(
        tier: AppTactileTier.row,
        enabled: onTap != null || onLongPress != null,
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: radius,
        focusBorderRadius: radius,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AppSpacing.md : AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        backgroundColor: highlighted
            ? colors.primaryTint.withValues(alpha: AppOpacity.half)
            : null,
        hoverColor: highlighted
            ? colors.primaryTint.withValues(alpha: AppOpacity.mutedHover)
            : colors.mutedBackground.withValues(alpha: AppOpacity.mutedFill),
        borderColor: highlighted
            ? colors.primary.withValues(alpha: AppOpacity.borderActive)
            : null,
        hoverBorderColor: highlighted
            ? colors.primary.withValues(alpha: AppOpacity.half)
            : null,
        semanticButton: onTap != null ? true : null,
        semanticSelected: highlighted,
        child: child,
      ),
    );
  }
}
