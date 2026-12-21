import 'package:flutter/material.dart';

import 'package:novelai_harness/data/services/session_log_service.dart';
import 'package:novelai_harness/data/services/usage_ledger_service.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_toggle_controls.dart';
import 'package:novelai_harness/ui/core/widgets/context_menu.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_models.dart';

typedef SessionContextMenuCallback =
    void Function(BuildContext anchorContext, Offset position);

/// 会话卡片（纯参数驱动，无 ViewModel 耦合）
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
    final modelId = session.modelId?.trim() ?? '';

    return SessionTileSurface(
      key: ValueKey('session_item_${session.id}'),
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
        children: [
          // 顶部行：可选复选框 + 标题 + 当前徽章 + 时间 + 菜单键
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (selecting)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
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
                          fontSize: compact ? 13.5 : 13,
                          fontWeight: isCurrent
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 6),
                      AppBadge.pill(
                        label: l10n.sessionCurrentBadge,
                        variant: AppBadgeVariant.primary,
                        customBackgroundColor: colors.primary,
                        customForegroundColor: colors.onPrimary,
                        fontSize: 10,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatSessionDateTime(session.lastModified, l10n),
                style: TextStyle(
                  fontSize: 11,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
              if (!selecting) ...[
                const SizedBox(width: 2),
                Builder(
                  builder: (btnCtx) => AppIconButton(
                    icon: Icons.more_horiz_rounded,
                    tooltip: l10n.sessionMoreActions,
                    size: compact ? 30 : 24,
                    iconSize: compact ? 17 : 15,
                    radius: AppRadius.pill,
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

          // 智能去重后的摘要预览
          if (showPreview) ...[
            const SizedBox(height: 4),
            Text(
              preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 12 : 11.5,
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],

          const SizedBox(height: 8),

          // 底部低噪元数据条：消息数 · 模型芯片 · Token 统计 (弹性截断零溢出)
          Row(
            children: [
              AppIconLabel(
                leading: Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 11.5,
                  color: colors.textMuted,
                ),
                label: l10n.sessionMessageCount(session.messageCount),
                gap: 4,
                style: TextStyle(
                  fontSize: 11,
                  color: colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (modelId.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? colors.cardBackground.withValues(alpha: 0.72)
                          : colors.cardBackground,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      modelId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ],
              if (session.totalTokens > 0) ...[
                if (modelId.isEmpty)
                  const Spacer()
                else
                  const SizedBox(width: 8),
                AppIconLabel(
                  leading: Icon(
                    Icons.token_outlined,
                    size: 11.5,
                    color: colors.primary,
                  ),
                  label: UsageLedgerService.formatTokens(session.totalTokens),
                  gap: 3,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: colors.primary,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 会话卡片外框：沉稳柔底表面 + 克制悬停反馈 + 当前/选中态主色描边（零抖动、零暗色外发光）
class SessionTileSurface extends StatefulWidget {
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
  State<SessionTileSurface> createState() => _SessionTileSurfaceState();
}

class _SessionTileSurfaceState extends State<SessionTileSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );
    final highlighted = widget.isCurrent || widget.isBatchSelected;
    final bgColor = highlighted
        ? Color.alphaBlend(
            colors.primaryTint.withValues(alpha: 0.42),
            colors.elevatedBackground,
          )
        : (_hovered
              ? Color.alphaBlend(
                  colors.mutedBackground.withValues(alpha: 0.72),
                  colors.elevatedBackground,
                )
              : colors.elevatedBackground);
    final borderColor = highlighted
        ? colors.primary.withValues(alpha: _hovered ? 0.75 : 0.48)
        : (_hovered ? colors.borderDefault : colors.borderSubtle);
    final radius = widget.compact ? AppRadius.lg : AppRadius.md;

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: StudioContextMenuRegion(
        onShow: widget.onContextMenu,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            borderRadius: BorderRadius.circular(radius),
            child: AnimatedContainer(
              duration: duration,
              curve: AppMotionCurves.smoothOut,
              padding: EdgeInsets.fromLTRB(
                widget.compact ? 13 : 11,
                widget.compact ? 11 : 10,
                widget.compact ? 10 : 10,
                widget.compact ? 11 : 10,
              ),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(
                  color: borderColor,
                  width: highlighted ? 1.2 : 1.0,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
